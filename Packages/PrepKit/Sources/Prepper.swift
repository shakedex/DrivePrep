import Foundation

/// Prepares one drive: erase or rename, tune, folders, speed test.
/// This file is the only place in the project that erases.
public final class Prepper: Sendable {
    let runner: CommandRunner
    let reader: DriveReader
    let settle: Duration
    let protected: ProtectedDrives
    private let speedGate = Gate()

    public init(protected: ProtectedDrives, runner: CommandRunner = LiveCommandRunner(),
                links: LinkReader = IOKitLinkReader(), settle: Duration = .seconds(1)) {
        self.protected = protected
        self.runner = runner
        self.reader = DriveReader(runner: runner, links: links)
        self.settle = settle
    }

    /// The name the drive's volume will carry afterwards. Throws when that name cannot be used.
    public static func plannedName(for drive: Drive, options: PrepOptions) throws -> String {
        let current = drive.mainVolume?.name ?? ""
        guard let wanted = options.name else {
            guard options.format != nil else { return current }
            if let why = VolumeName.problem(current, format: options.format) {
                throw PrepError.badName(why)
            }
            return current
        }
        if let why = VolumeName.problem(wanted, format: options.format ?? Self.format(of: drive)) {
            throw PrepError.badName(why)
        }
        return wanted
    }

    static func format(of drive: Drive) -> DiskFormat? {
        guard let filesystem = drive.mainVolume?.filesystem else { return nil }
        return DiskFormat.allCases.first { $0.matches(filesystem: filesystem) }
    }

    /// An error after the erase comes back as `notFinished`, so nobody is told the drive wasn't erased.
    public func prepare(_ ticked: Drive, options: PrepOptions,
                        progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        let erased = Flag()
        do {
            return try await prepare(ticked, options: options, erased: erased, progress: progress)
        } catch where erased.isSet {
            throw PrepError.notFinished(error is CancellationError ? "Stopped" : error.localizedDescription,
                                        log: (error as? PrepError)?.log ?? "")
        }
    }

    private func prepare(_ ticked: Drive, options: PrepOptions, erased: Flag,
                         progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        progress(.checking)
        let drive = try await verified(ticked)
        // The person agreed to lose what they were shown, not what was copied on since.
        if options.format != nil, drive.usedBytes > ticked.usedBytes + Drive.emptyLimit { throw PrepError.moreThanShown }
        let name = try Self.plannedName(for: drive, options: options)
        var tuning: [String] = []

        // 2. Erase, or rename, or leave alone.
        var volume: Volume
        if let format = options.format {
            guard await reader.formats().contains(format) else { throw PrepError.cannotCreate(format) }
            progress(.erasing)
            try await diskutil(["eraseDisk", format.diskutilName, name, "GPT", "/dev/" + drive.id])
            erased.set()
            volume = try await mountedVolume(of: drive)
        } else {
            guard let current = drive.mainVolume, current.mountPoint != nil else { throw PrepError.notMounted }
            volume = current
            if name != current.name {
                progress(.renaming)
                try await diskutil(["rename", current.id, name])
                volume = try await mountedVolume(of: drive)
            }
        }
        guard let mount = volume.mountPoint else { throw PrepError.notMounted }
        let root = URL(fileURLWithPath: mount, isDirectory: true)
        let needsWriting = options.tune || !options.folders.isEmpty || options.speedTestBytes != nil
        if needsWriting, volume.isDenied { throw PrepError.noAccess }
        if needsWriting, !volume.writable { throw PrepError.readOnly }
        try Task.checkCancellation()

        // 3. Turn off the Mac's background activity on this volume.
        if options.tune {
            progress(.tuning)
            tuning = try await tune(mount: mount)
        }

        // 4. Folder tree.
        if !options.folders.isEmpty {
            progress(.folders)
            try FolderTree.create(options.folders, in: root)
        }
        try Task.checkCancellation()

        // 5. Read the drive again. What it says now is the answer, not what the steps above reported.
        progress(.verifying)
        let warnings = try await problems(on: drive, volume: volume.id, name: name, options: options)
            ?? tuning + ["Couldn’t check the drive"]
        try Task.checkCancellation()

        // 6. Speed test.
        var speed: SpeedResult?
        if let bytes = options.speedTestBytes {
            progress(.waitingForSpeedTest)
            speed = try await gatedSpeedTest(in: root, bytes: bytes, progress: progress)
        }
        return PrepResult(volumeName: volume.name, speed: speed, warnings: warnings)
    }

    /// Only the speed test: one large file written and read back on the drive's volume, then removed.
    public func speedTest(_ ticked: Drive, bytes: Int64,
                          progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        progress(.checking)
        let drive = try await verified(ticked)
        guard let volume = drive.mainVolume, let mount = volume.mountPoint else { throw PrepError.notMounted }
        guard !volume.isDenied else { throw PrepError.noAccess }
        guard volume.writable else { throw PrepError.readOnly }
        progress(.waitingForSpeedTest)
        return try await gatedSpeedTest(in: URL(fileURLWithPath: mount, isDirectory: true), bytes: bytes, progress: progress)
    }

    /// Deletes a test file that an interrupted speed test left behind. Only ever on the person's say-so.
    public func removeLeftover(_ ticked: Drive) async throws {
        let drive = try await verified(ticked)
        for volume in drive.volumes where volume.leftoverBytes != nil {
            guard let mount = volume.mountPoint else { continue }
            guard volume.writable else { throw PrepError.readOnly }
            try SpeedTest.removeLeftover(in: mount)
        }
    }

    /// Mounts one volume, or whatever on the drive isn't mounted yet. Changes nothing else.
    /// Fails only when nothing could be mounted.
    public func mount(_ ticked: Drive, only volumeID: Volume.ID? = nil) async throws {
        let drive = try await verified(ticked)
        var failure: Error?
        var mountedSome = false
        for volume in drive.mountableVolumes
            where volume.mountPoint == nil && (volumeID == nil || volume.id == volumeID) {
            do {
                try await diskutil(["mount", volume.id])
                mountedSome = true
            } catch { failure = error }
        }
        if let failure, !mountedSome { throw failure }
    }

    /// Ejects the whole drive so it can be unplugged safely.
    public func eject(_ ticked: Drive) async throws {
        let drive = try await verified(ticked)
        do {
            try await diskutil(["eject", "/dev/" + drive.id])
        } catch PrepError.commandFailed(_, let log) where log.contains("unmount") {
            throw PrepError.inUse   // an open file or app is holding on to the drive
        }
    }

    /// One drive at a time, so tests do not skew each other.
    private func gatedSpeedTest(in root: URL, bytes: Int64,
                                progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        try await speedGate.run {
            try await SpeedTest.run(in: root, bytes: bytes) { phase, fraction in
                progress(phase == .write ? .writing(fraction) : .reading(fraction))
            }
        }
    }

    /// Reads the drive again and makes sure it is still the one that was picked, and one we may touch.
    private func verified(_ ticked: Drive) async throws -> Drive {
        let drive = try await reader.drive(ticked.id)
        guard drive.size == ticked.size, drive.mediaName == ticked.mediaName, drive.model == ticked.model else {
            throw PrepError.driveChanged
        }
        // Two drives of the same model look alike, and some even share a serial. Their volumes still differ.
        switch ticked.identity.match(drive.identity) {
        case .different: throw PrepError.driveChanged
        case .sameSerial where !ticked.uuids.isEmpty && !drive.uuids.isEmpty: throw PrepError.driveChanged
        default: break
        }
        // Read from disk every time, so nothing the window believes can get past it.
        let list = protected.now()
        if list.isUnreadable { throw PrepError.protectedListUnreadable }
        if list.covers(drive) { throw PrepError.protected }
        for volume in drive.volumes {
            if let mount = volume.mountPoint, mount == "/" || mount.hasPrefix("/System") {
                throw PrepError.refused("macOS is on this drive")
            }
        }
        return drive
    }

    // MARK: -

    private func diskutil(_ arguments: [String]) async throws {
        let output = try await runner.run(DriveReader.diskutil, arguments)
        guard output.status == 0 else {
            let message = (output.stderr + "\n" + output.text)
                .split(separator: "\n").map(String.init).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            // "Error: -69877: Couldn't open device": the number is for Copy Details, the words are for people.
            let words = message?.replacing(#/^\s*Error: (-?\d+: )?/#, with: "")
            throw PrepError.commandFailed(words ?? "macOS gave no reason", log: output.log(DriveReader.diskutil, arguments))
        }
    }

    /// Waits for the drive's volume to be mounted after an erase or rename.
    private func mountedVolume(of drive: Drive) async throws -> Volume {
        for attempt in 0..<15 {
            if attempt > 0 { try await Task.sleep(for: settle) }
            guard let now = try? await reader.drive(drive.id) else { continue }
            guard Self.isSameHardware(now, drive) else { throw PrepError.driveChanged }
            if let volume = now.mainVolume, volume.mountPoint != nil {
                try? protected.follow(drive, to: now)   // if this fails the drive is only locked again
                return volume
            }
        }
        throw PrepError.notMounted
    }

    /// An erase gives a drive new IDs, so only what the hardware says counts here.
    private static func isSameHardware(_ a: Drive, _ b: Drive) -> Bool {
        if let one = a.link?.serial, let other = b.link?.serial, one != other { return false }
        return a.size == b.size && a.model == b.model && a.mediaName == b.mediaName
    }

    /// What is not as ordered, read fresh from the drive. Nil when the drive could not be read.
    private func problems(on drive: Drive, volume id: Volume.ID, name: String, options: PrepOptions) async throws -> [String]? {
        guard let now = try? await reader.drive(drive.id) else { return nil }
        guard Self.isSameHardware(now, drive) else { throw PrepError.driveChanged }
        guard let volume = now.volumes.first(where: { $0.id == id }), let mount = volume.mountPoint else { return nil }
        var problems: [String] = []
        if let format = options.format, !format.matches(filesystem: volume.filesystem) {
            problems.append("Format is \(volume.filesystem)")
        }
        if options.format != nil || options.name != nil {
            // exFAT may change the case of a name.
            let isRight = Self.format(of: now) == .exfat ? volume.name.caseInsensitiveCompare(name) == .orderedSame : volume.name == name
            if !isRight { problems.append("Name is \(volume.name.isEmpty ? "missing" : volume.name)") }
        }
        if options.tune {
            if volume.spotlightOff != true { problems.append("Spotlight is still on") }
            if volume.fileLogOff != true { problems.append("Spotlight Off didn’t finish") }
        }
        let missing = options.folders.filter { path in
            var isFolder: ObjCBool = false
            return !(FileManager.default.fileExists(atPath: mount + "/" + path, isDirectory: &isFolder) && isFolder.boolValue)
        }
        if !missing.isEmpty { problems.append(missing.count == 1 ? "A folder is missing" : "\(missing.count) folders are missing") }
        return problems
    }

    /// Spotlight indexing and searching off, file-event log off. No admin rights needed.
    func tune(mount: String) async throws -> [String] {
        var warnings: [String] = []
        var spotlightOff = false
        for attempt in 0..<3 {   // Spotlight can be busy for a moment right after a format
            if attempt > 0 { try await Task.sleep(for: settle) }
            _ = try await runner.run("/usr/bin/mdutil", ["-i", "off", "-d", mount])
            let status = try await runner.run("/usr/bin/mdutil", ["-s", mount])
            if (status.text + status.stderr).lowercased().contains("disabled") { spotlightOff = true; break }
        }
        if !spotlightOff { warnings.append("Spotlight is still on") }

        let log = URL(fileURLWithPath: mount).appendingPathComponent(".fseventsd", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: log, withIntermediateDirectories: true)
            let marker = log.appendingPathComponent("no_log")
            if !FileManager.default.fileExists(atPath: marker.path) {
                try Data().write(to: marker)
            }
        } catch {
            warnings.append("Spotlight Off didn’t finish")
        }
        return warnings
    }
}

/// Lets one piece of work through at a time.
actor Gate {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func run<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        if busy { await withCheckedContinuation { waiting.append($0) } }
        busy = true
        defer {
            if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
        }
        try Task.checkCancellation()
        return try await work()
    }
}
