import Foundation

/// One volume on a drive.
public struct Volume: Identifiable, Hashable, Sendable {
    public var id: String            // disk4s2
    public var name: String
    public var mountPoint: String?
    public var filesystem: String    // "ExFAT", "APFS", "Mac OS Extended (Journaled)", ...
    public var size: Int64
    public var usedBytes: Int64?
    public var writable: Bool
    public var spotlightOff: Bool?   // nil: unknown
    public var fileLogOff: Bool?
    /// macOS or the volume itself doesn't let this app look inside.
    public var isDenied = false
    /// Size of a speed test file that a crash or a pulled cable left here.
    public var leftoverBytes: Int64?

    public init(id: String, name: String, mountPoint: String?, filesystem: String,
                size: Int64, usedBytes: Int64?, writable: Bool,
                spotlightOff: Bool? = nil, fileLogOff: Bool? = nil, leftoverBytes: Int64? = nil) {
        self.id = id; self.name = name; self.mountPoint = mountPoint; self.filesystem = filesystem
        self.size = size; self.usedBytes = usedBytes; self.writable = writable
        self.spotlightOff = spotlightOff; self.fileLogOff = fileLogOff; self.leftoverBytes = leftoverBytes
    }
}

/// One external physical drive.
public struct Drive: Identifiable, Hashable, Sendable {
    public var id: String            // disk4
    public var model: String
    public var mediaName: String
    public var size: Int64
    public var bus: String           // what diskutil calls it: "USB", "PCI-Express", ...
    public var link: Link?           // what the cable is really doing
    public var volumes: [Volume]
    public var uuids: Set<String>    // of its partitions and volumes
    public var isFullyRead: Bool     // false when some part of it gave no answer

    public init(id: String, model: String, mediaName: String, size: Int64, bus: String,
                link: Link? = nil, volumes: [Volume], uuids: Set<String> = [], isFullyRead: Bool = true) {
        self.id = id; self.model = model; self.mediaName = mediaName
        self.size = size; self.bus = bus; self.link = link; self.volumes = volumes
        self.uuids = uuids; self.isFullyRead = isFullyRead
    }

    /// Everything on the drive that could be read. APFS volumes that share a container each report the whole container.
    public var usedBytes: Int64 {
        var total: Int64 = 0
        var containers: [String: Int64] = [:]
        for volume in volumes {
            let used = volume.usedBytes ?? 0
            if volume.filesystem.lowercased().hasPrefix("apfs"), let end = volume.id.lastIndex(of: "s") {
                let container = String(volume.id[..<end])
                containers[container] = max(containers[container] ?? 0, used)
            } else {
                total += used
            }
        }
        return total + containers.values.reduce(0, +)
    }

    /// Below this it holds no files: an empty volume still takes a few megabytes.
    public static let emptyLimit: Int64 = 100_000_000

    public var identity: DriveIdentity { DriveIdentity(size: size, serial: link?.serial, uuids: uuids) }

    /// "USB 3.2, 10 Gb/s", "Thunderbolt", "USB 2, 480 Mb/s"
    public var connection: String {
        if let bits = link?.usbBitsPerSecond {
            switch bits {
            case ..<400_000_000: return "USB 1.1, 12 Mb/s"
            case ..<4_000_000_000: return "USB 2, 480 Mb/s"
            case ..<9_000_000_000: return "USB 3, 5 Gb/s"
            case ..<19_000_000_000: return "USB 3.2, 10 Gb/s"
            case ..<39_000_000_000: return "USB 3.2, 20 Gb/s"
            default: return "USB4, \(bits / 1_000_000_000) Gb/s"
            }
        }
        if link?.thunderbolt == true { return "Thunderbolt" }
        return bus.isEmpty ? "Unknown" : bus
    }

    /// Connected at USB 2 speed or slower: a wrong cable, port or hub.
    public var isSlowLink: Bool {
        guard let bits = link?.usbBitsPerSecond else { return false }
        return bits < 4_000_000_000
    }

    public var isMounted: Bool { volumes.contains { $0.mountPoint != nil } }

    /// Volumes a person would want to mount. macOS keeps a few of its own on some APFS drives.
    public var mountableVolumes: [Volume] {
        let own: Set<String> = ["Preboot", "Recovery", "VM", "Update"]
        return volumes.filter { !own.contains($0.name) }
    }

    /// The volume that gets tuned, foldered and tested when the drive is not erased:
    /// the largest mounted one.
    public var mainVolume: Volume? {
        volumes.filter { $0.mountPoint != nil }.max { $0.size < $1.size }
            ?? volumes.max { $0.size < $1.size }
    }
}

/// How the drive is attached right now.
public struct Link: Hashable, Sendable {
    public var usbBitsPerSecond: Int64?
    public var thunderbolt: Bool
    public var product: String?      // the enclosure's own name, e.g. "Ugreen Storage Device"
    public var serial: String?
    public init(usbBitsPerSecond: Int64? = nil, thunderbolt: Bool = false, product: String? = nil, serial: String? = nil) {
        self.usbBitsPerSecond = usbBitsPerSecond; self.thunderbolt = thunderbolt; self.product = product
        self.serial = serial
    }
}

public enum DiskFormat: String, CaseIterable, Sendable, Codable, Identifiable {
    case exfat, apfs, hfs
    /// Only on a Mac with Paragon's driver. macOS by itself can't create or write it.
    case ntfs
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .exfat: "exFAT"
        case .apfs: "APFS"
        case .hfs: "Mac OS Extended"
        case .ntfs: "NTFS"
        }
    }

    /// What every Mac can create.
    public static let builtIn: [DiskFormat] = [.exfat, .apfs, .hfs]

    var diskutilName: String {
        switch self {
        case .exfat: "ExFAT"
        case .apfs: "APFS"
        case .hfs: "JHFS+"
        case .ntfs: "UFSD_NTFS"
        }
    }

    /// Does a volume that reports this filesystem name already have this format?
    public func matches(filesystem: String) -> Bool {
        let f = filesystem.lowercased()
        switch self {
        case .exfat: return f == "exfat"
        case .apfs: return f.hasPrefix("apfs")
        case .hfs: return f.contains("mac os extended") || f.hasPrefix("hfs")
        case .ntfs: return f.contains("ntfs")   // "NTFS" from macOS, "UFSD_NTFS" from Paragon
        }
    }
}

/// What to do to each ticked drive.
public struct PrepOptions: Sendable, Equatable {
    public var format: DiskFormat?        // nil: keep as is, nothing is erased
    public var name: String?              // nil: keep the current name
    public var tune: Bool                 // Spotlight and file-event log off
    public var folders: [String]          // relative paths to create
    public var speedTestBytes: Int64?     // nil: no speed test

    public init(format: DiskFormat?, name: String?, tune: Bool, folders: [String], speedTestBytes: Int64?) {
        self.format = format; self.name = name; self.tune = tune
        self.folders = folders; self.speedTestBytes = speedTestBytes
    }
}

public enum PrepStep: Sendable, Equatable {
    case checking, erasing, renaming, tuning, folders, verifying, waitingForSpeedTest
    case writing(Double), reading(Double)   // 0...1
}

public struct SpeedResult: Sendable, Equatable {
    public var writeMBps: Double
    public var readMBps: Double
    /// Write speed across the test, one reading per equal slice of the file, in MB/s.
    public var writeSamples: [Double]
    /// How much of the file each reading covers.
    public var sampleBytes: Int64

    public init(writeMBps: Double, readMBps: Double, writeSamples: [Double] = [], sampleBytes: Int64 = 0) {
        self.writeMBps = writeMBps; self.readMBps = readMBps
        self.writeSamples = writeSamples; self.sampleBytes = sampleBytes
    }

    /// Where the drive stopped keeping its opening pace, if it did: many portable SSDs write fast
    /// until their cache fills and then drop to a fraction of that.
    public var slowdown: (afterBytes: Int64, toMBps: Double)? {
        let n = writeSamples.count
        guard n >= 10 else { return nil }
        let opening = writeSamples.prefix(max(n / 5, 2)).sorted()
        let pace = opening[opening.count / 2]
        guard pace > 0 else { return nil }
        for index in (n / 5)..<(n - 1) {
            let rest = writeSamples[index...]
            let average = rest.reduce(0, +) / Double(rest.count)
            if writeSamples[index] < pace * 0.7, average < pace * 0.7 {
                return (Int64(index) * sampleBytes, average)
            }
        }
        return nil
    }
}

public struct PrepResult: Sendable, Equatable {
    public var volumeName: String
    public var speed: SpeedResult?
    public var warnings: [String]
    public init(volumeName: String, speed: SpeedResult?, warnings: [String]) {
        self.volumeName = volumeName; self.speed = speed; self.warnings = warnings
    }
}

public enum PrepError: LocalizedError, Equatable {
    case refused(String)          // the drive is not one we may touch
    case driveChanged             // not the drive that was ticked
    case badName(String)
    case notMounted
    case noAccess
    case readOnly
    case notEnoughSpace
    case moreThanShown            // files arrived after the person looked
    case inUse
    case protected                // on the list of drives never to touch
    case protectedListUnreadable
    case cannotIdentify
    case notFullyRead
    case cannotCreate(DiskFormat) // its driver isn't on this Mac
    case notFinished(String, log: String = "")   // erased, but something after that failed
    case commandFailed(String, log: String = "") // log: the command and all it said

    public var errorDescription: String? {
        switch self {
        case .refused(let why): "Refused: \(why)"
        case .driveChanged: "Drive changed since it was ticked"
        case .badName(let why): why
        case .notMounted: "No mounted volume"
        case .noAccess: "macOS doesn’t let DrivePrep use this volume"
        case .moreThanShown: "New files on it"
        case .readOnly: "Volume is read-only"
        case .notEnoughSpace: "Not enough free space for the speed test"
        case .inUse: "Still in use"
        case .protected: "This drive is protected"
        case .protectedListUnreadable: "The list of protected drives can’t be read"
        case .cannotIdentify: "It has no serial number and no volume to recognise it by"
        case .notFullyRead: "Part of it can’t be read"
        case .cannotCreate(let format): "This Mac can’t create \(format.label)"
        case .notFinished(let why, _): why
        case .commandFailed(let why, _): why
        }
    }

    /// The failed command, its exit status and its full output. Empty when no command failed.
    public var log: String {
        switch self {
        case .notFinished(_, let log), .commandFailed(_, let log): log
        default: ""
        }
    }
}
