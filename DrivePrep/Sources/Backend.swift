import Foundation
import PrepKit

/// What the window needs from the outside world.
protocol Backend: Sendable {
    /// The drives never to touch. The same list the engine checks.
    var protected: ProtectedDrives { get }
    func drives() async -> [Drive]?   // nil: the drives could not be read
    func formats() async -> [DiskFormat]
    /// Changes as files are copied, which macOS doesn't tell anyone about.
    func freeSpace(on drives: [Drive]) async -> [Volume.ID: Int64]
    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult
    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult
    func removeLeftover(_ drive: Drive) async throws
    /// One volume, or everything on the drive that isn't mounted.
    func mount(_ drive: Drive, only volume: Volume.ID?) async throws
    func eject(_ drive: Drive) async throws
}

extension Backend {
    func formats() async -> [DiskFormat] { DiskFormat.builtIn }
    func freeSpace(on drives: [Drive]) async -> [Volume.ID: Int64] { [:] }
}

/// The real thing: every change to a drive goes through PrepKit.
struct LiveBackend: Backend {
    let protected: ProtectedDrives
    let reader = DriveReader()
    let prepper: Prepper

    init(protected: ProtectedDrives = .standard) {
        self.protected = protected
        prepper = Prepper(protected: protected)
    }

    func drives() async -> [Drive]? { try? await reader.drives() }

    func formats() async -> [DiskFormat] { await reader.formats() }

    func freeSpace(on drives: [Drive]) async -> [Volume.ID: Int64] { DriveReader.freeSpace(on: drives) }

    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        try await prepper.prepare(drive, options: options, progress: progress)
    }

    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        try await prepper.speedTest(drive, bytes: bytes, progress: progress)
    }

    func removeLeftover(_ drive: Drive) async throws { try await prepper.removeLeftover(drive) }

    func mount(_ drive: Drive, only volume: Volume.ID?) async throws { try await prepper.mount(drive, only: volume) }

    func eject(_ drive: Drive) async throws { try await prepper.eject(drive) }
}

/// Made-up drives for looking at the window safely. Started with DRIVEPREP_DEMO=1; touches nothing.
actor DemoBackend: Backend {
    /// A throwaway list of its own, never the real one.
    let protected = ProtectedDrives(file: FileManager.default.temporaryDirectory
        .appendingPathComponent("driveprep-demo-\(UUID().uuidString)/protected-drives.json"))

    init() {
        try? protected.protect(list[list.count - 1])   // so there is one to look at
    }

    private var list: [Drive] = [
        Drive(id: "demo1", model: "SanDisk Extreme 55AE", mediaName: "Extreme", size: 2_000_398_934_016, bus: "USB",
              link: Link(usbBitsPerSecond: 10_000_000_000, product: "Extreme 55AE", serial: "323234394C30"),
              volumes: [Volume(id: "demo1s1", name: "Untitled", mountPoint: "/Volumes/Untitled", filesystem: "ExFAT",
                               size: 2_000_398_934_016, usedBytes: 4_000_000, writable: true,
                               spotlightOff: false, fileLogOff: false)]),
        Drive(id: "demo2", model: "Samsung PSSD T7 Shield", mediaName: "T7", size: 4_000_787_030_016, bus: "USB",
              link: Link(usbBitsPerSecond: 480_000_000, product: "PSSD T7 Shield"),
              volumes: [Volume(id: "demo2s1", name: "PROD_A", mountPoint: "/Volumes/PROD_A", filesystem: "APFS",
                               size: 4_000_787_030_016, usedBytes: 812_000_000_000, writable: true,
                               spotlightOff: false, fileLogOff: false)]),
        Drive(id: "demo3", model: "LaCie Rugged SSD Pro", mediaName: "Rugged", size: 1_000_204_886_016, bus: "PCI-Express",
              link: Link(thunderbolt: true),
              volumes: [Volume(id: "demo3s1", name: "MASTER_B", mountPoint: "/Volumes/MASTER_B", filesystem: "ExFAT",
                               size: 1_000_204_886_016, usedBytes: 20_000_000_000, writable: true,
                               spotlightOff: true, fileLogOff: true, leftoverBytes: 20_000_000_000)]),
        Drive(id: "demo4", model: "Crucial X9 Pro", mediaName: "X9", size: 2_000_398_934_016, bus: "USB",
              link: Link(usbBitsPerSecond: 10_000_000_000), volumes: []),
        // The awkward one: a second volume that isn't mounted, and something keeps it from being ejected.
        Drive(id: "demo5", model: "G-DRIVE SSD", mediaName: "G", size: 2_000_398_934_016, bus: "USB",
              link: Link(usbBitsPerSecond: 5_000_000_000),
              volumes: [Volume(id: "demo5s1", name: "SHUTTLE", mountPoint: "/Volumes/SHUTTLE", filesystem: "ExFAT",
                               size: 1_500_000_000_000, usedBytes: 640_000_000_000, writable: true,
                               spotlightOff: false, fileLogOff: false),
                        Volume(id: "demo5s2", name: "BACKUP", mountPoint: nil, filesystem: "NTFS",
                               size: 500_000_000_000, usedBytes: nil, writable: false)]),
        // Connected, but macOS didn't mount it.
        Drive(id: "demo6", model: "Samsung Portable SSD T9", mediaName: "T9", size: 4_000_787_030_016, bus: "USB",
              link: Link(usbBitsPerSecond: 20_000_000_000),
              volumes: [Volume(id: "demo6s1", name: "ARCHIVE_4", mountPoint: nil, filesystem: "ExFAT",
                               size: 4_000_787_030_016, usedBytes: nil, writable: false)]),
        Drive(id: "demo7", model: "Samsung PSSD T7 Shield", mediaName: "T7", size: 4_000_787_030_016, bus: "USB",
              link: Link(usbBitsPerSecond: 10_000_000_000, product: "PSSD T7 Shield"),
              volumes: [Volume(id: "demo7s1", name: "MY_FILES", mountPoint: "/Volumes/MY_FILES", filesystem: "APFS",
                               size: 4_000_787_030_016, usedBytes: 2_700_000_000_000, writable: true,
                               spotlightOff: false, fileLogOff: false)]),
    ].map { drive in
        var drive = drive
        drive.link?.serial = "S6WZNS0T10" + (["demo2": "4417P", "demo7": "2093K"][drive.id] ?? "38" + drive.id.suffix(1) + "0" + drive.id.suffix(1))
        return drive
    }
    /// What was on a drive when it was ejected, for mounting it again.
    private var ejected: [String: [Volume]] = [
        "demo5": [Volume(id: "demo5s1", name: "SHUTTLE", mountPoint: "/Volumes/SHUTTLE", filesystem: "ExFAT",
                         size: 1_500_000_000_000, usedBytes: 640_000_000_000, writable: true,
                         spotlightOff: false, fileLogOff: false),
                  Volume(id: "demo5s2", name: "BACKUP", mountPoint: "/Volumes/BACKUP", filesystem: "NTFS",
                         size: 500_000_000_000, usedBytes: 120_000_000_000, writable: false)],
        "demo6": [Volume(id: "demo6s1", name: "ARCHIVE_4", mountPoint: "/Volumes/ARCHIVE_4", filesystem: "ExFAT",
                         size: 4_000_787_030_016, usedBytes: 1_900_000_000_000, writable: true,
                         spotlightOff: false, fileLogOff: false)],
    ]

    func drives() async -> [Drive]? { list }

    /// The Mac's own answer, so NTFS shows up in the demo exactly where it would in the app. Reaches no drive.
    func formats() async -> [DiskFormat] { await DriveReader().formats() }

    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        let name = try Prepper.plannedName(for: drive, options: options)
        progress(.checking)
        try await Task.sleep(for: .milliseconds(400))
        if let format = options.format {
            progress(.erasing)
            try await Task.sleep(for: .seconds(2))
            if let index = list.firstIndex(where: { $0.id == drive.id }) {
                list[index].volumes = [Volume(id: drive.id + "s1", name: name, mountPoint: "/Volumes/" + name,
                                              filesystem: format == .exfat ? "ExFAT" : format.label, size: drive.size,
                                              usedBytes: 0, writable: true, spotlightOff: false, fileLogOff: false)]
            }
        }
        update(drive.id) { $0.name = name }
        if options.tune {
            progress(.tuning)
            try await Task.sleep(for: .milliseconds(500))
            update(drive.id) { $0.spotlightOff = true; $0.fileLogOff = true }
        }
        if !options.folders.isEmpty { progress(.folders); try await Task.sleep(for: .milliseconds(400)) }
        progress(.verifying)
        try await Task.sleep(for: .milliseconds(700))
        var speed: SpeedResult?
        if let bytes = options.speedTestBytes {
            speed = try await speedTest(drive, bytes: bytes, progress: progress)
        }
        return PrepResult(volumeName: name, speed: speed, warnings: [])
    }

    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        for percent in stride(from: 0, through: 100, by: 2) {
            progress(.writing(Double(percent) / 100)); try await Task.sleep(for: .milliseconds(drive.isSlowLink ? 300 : 108))
        }
        for percent in stride(from: 0, through: 100, by: 2) {
            progress(.reading(Double(percent) / 100)); try await Task.sleep(for: .milliseconds(drive.isSlowLink ? 280 : 100))
        }
        let slice = bytes / 100
        func steady(_ pace: Double) -> [Double] { (0..<100).map { pace + Double(($0 * 37) % 23) - 11 } }
        if drive.isSlowLink { return SpeedResult(writeMBps: 38, readMBps: 41, writeSamples: steady(38), sampleBytes: slice) }
        if drive.link?.thunderbolt == true {
            return SpeedResult(writeMBps: 2140, readMBps: 2480, writeSamples: steady(2140), sampleBytes: slice)
        }
        // A long test on the made-up SanDisk shows the drop a real portable SSD has once its cache is full.
        if bytes >= 100_000_000_000 {
            let samples = Array(steady(930).prefix(46)) + steady(240).suffix(54)
            return SpeedResult(writeMBps: 372, readMBps: 987, writeSamples: samples, sampleBytes: slice)
        }
        return SpeedResult(writeMBps: 912, readMBps: 987, writeSamples: steady(912), sampleBytes: slice)
    }

    func removeLeftover(_ drive: Drive) async throws {
        try await Task.sleep(for: .milliseconds(400))
        update(drive.id) { $0.usedBytes = max(0, ($0.usedBytes ?? 0) - ($0.leftoverBytes ?? 0)); $0.leftoverBytes = nil }
    }

    func eject(_ drive: Drive) async throws {
        try await Task.sleep(for: .milliseconds(500))
        if drive.id == "demo5" { throw PrepError.inUse }
        // Like many real drives, it stays connected until the cable is pulled.
        guard let index = list.firstIndex(where: { $0.id == drive.id }) else { return }
        for volume in list[index].volumes where volume.mountPoint != nil {
            ejected[drive.id, default: []].removeAll { $0.id == volume.id }
            ejected[drive.id, default: []].append(volume)
        }
        for volume in list[index].volumes.indices {
            list[index].volumes[volume].mountPoint = nil
            list[index].volumes[volume].usedBytes = nil
            list[index].volumes[volume].spotlightOff = nil
        }
    }

    func mount(_ drive: Drive, only volume: Volume.ID?) async throws {
        try await Task.sleep(for: .milliseconds(900))
        guard let index = list.firstIndex(where: { $0.id == drive.id }), let volumes = ejected[drive.id] else { return }
        list[index].volumes = list[index].volumes.map { now in
            guard now.mountPoint == nil, volume == nil || volume == now.id else { return now }
            return volumes.first { $0.id == now.id && $0.mountPoint != nil } ?? now
        }
    }

    private func update(_ id: String, _ change: (inout Volume) -> Void) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index].volumes[0])
    }
}
