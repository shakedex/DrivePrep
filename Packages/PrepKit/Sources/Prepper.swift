import Foundation

/// Prepares one drive: erase or rename, tune, folders, speed test.
/// This file is the only place in the project that erases.
public final class Prepper: Sendable {
    let runner: CommandRunner
    let reader: DriveReader
    let settle: Duration
    private let speedGate = Gate()

    public init(runner: CommandRunner = LiveCommandRunner(), links: LinkReader = IOKitLinkReader(),
                settle: Duration = .seconds(1)) {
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
                throw PrepError.badName("Current name cannot be kept: \(why)")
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

    public func prepare(_ ticked: Drive, options: PrepOptions,
                        progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        progress(.checking)
        let drive = try await verified(ticked)
        let name = try Self.plannedName(for: drive, options: options)
        var warnings: [String] = []

        // 2. Erase, or rename, or leave alone.
        var volume: Volume
        if let format = options.format {
            progress(.erasing)
            try await diskutil(["eraseDisk", format.diskutilName, name, "GPT", "/dev/" + drive.id])
            volume = try await mountedVolume(of: drive.id)
        } else {
            guard let current = drive.mainVolume, current.mountPoint != nil else { throw PrepError.notMounted }
            volume = current
            if name != current.name {
                progress(.renaming)
                try await diskutil(["rename", current.id, name])
                volume = try await mountedVolume(of: drive.id)
            }
        }
        guard let mount = volume.mountPoint else { throw PrepError.notMounted }
        let root = URL(fileURLWithPath: mount, isDirectory: true)
        let needsWriting = options.tune || !options.folders.isEmpty || options.speedTestBytes != nil
        if needsWriting, !volume.writable { throw PrepError.readOnly }
        try Task.checkCancellation()

        // 3. Turn off the Mac's background activity on this volume.
        if options.tune {
            progress(.tuning)
            warnings += try await tune(mount: mount)
        }

        // 4. Folder tree.
        if !options.folders.isEmpty {
            progress(.folders)
            try FolderTree.create(options.folders, in: root)
        }
        try Task.checkCancellation()

        // 5. Speed test.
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
        guard volume.writable else { throw PrepError.readOnly }
        progress(.waitingForSpeedTest)
        return try await gatedSpeedTest(in: URL(fileURLWithPath: mount, isDirectory: true), bytes: bytes, progress: progress)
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
        } catch PrepError.commandFailed(let why) where why.contains("unmount") {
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
        for volume in drive.volumes {
            if let mount = volume.mountPoint, mount == "/" || mount.hasPrefix("/System") {
                throw PrepError.refused("holds a system volume")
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
            throw PrepError.commandFailed(message ?? "diskutil failed")
        }
    }

    /// Waits for the drive's volume to be mounted after an erase or rename.
    private func mountedVolume(of id: String) async throws -> Volume {
        for attempt in 0..<15 {
            if attempt > 0 { try await Task.sleep(for: settle) }
            if let volume = try? await reader.drive(id).mainVolume, volume.mountPoint != nil { return volume }
        }
        throw PrepError.notMounted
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
            warnings.append("File-event log is still on")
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
