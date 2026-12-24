import Foundation
@testable import PrepKit

/// Stands in for diskutil and mdutil. Nothing here reaches a device.
final class FakeDisks: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    var external = ["disk11"]
    var info: [String: [String: Any]] = [:]
    var listing: [[String: Any]] = []
    var calls: [[String]] = []
    var eraseStatus: Int32 = 0
    var isInUse = false
    var mountWorks = true
    var spotlight = "Indexing enabled."
    var mdutilWorks = true
    var hasParagon = false
    var listsFormats = true
    /// What the drive turns out to hold after an erase, whatever was ordered.
    var afterErase: [String: Any] = [:]
    var partitionAfterErase: [String: Any]?
    /// The drive itself, after an erase. For a swap at the wrong moment.
    var driveAfterErase: [String: Any] = [:]

    /// One external 1 TB USB drive with an EFI partition and an exFAT volume mounted at `mount`.
    init(mount: String, volumeName: String = "MASTER_01", writable: Bool = true) {
        info["disk11"] = [
            "WholeDisk": true, "Internal": false, "VirtualOrPhysical": "Physical", "BusProtocol": "USB",
            "Size": 1_000_204_886_016, "MediaName": "PSSD8", "IORegistryEntryName": "CT1000P5 PSSD8 Media",
        ]
        info["disk11s2"] = [
            "FilesystemName": "ExFAT", "FilesystemUserVisibleName": "ExFAT", "VolumeName": volumeName,
            "MountPoint": mount, "Size": 999_993_376_768, "FreeSpace": 800_000_000_000, "WritableVolume": writable,
        ]
        listing = [[
            "DeviceIdentifier": "disk11", "Size": 1_000_204_886_016,
            "Partitions": [
                ["DeviceIdentifier": "disk11s1", "Content": "EFI", "VolumeName": "EFI"],
                ["DeviceIdentifier": "disk11s2", "Content": "Microsoft Basic Data", "VolumeName": volumeName,
                 "MountPoint": mount],
            ],
        ]]
    }

    var commands: [String] { lock.withLock { calls.map { $0.joined(separator: " ") } } }
    var changes: [String] { commands.filter { !$0.hasPrefix("diskutil list") && !$0.hasPrefix("diskutil info") && !$0.hasPrefix("mdutil -s") } }

    func run(_ tool: String, _ arguments: [String]) async throws -> CommandOutput {
        lock.withLock {
            let name = URL(fileURLWithPath: tool).lastPathComponent
            calls.append([name] + arguments)
            if name == "mdutil" {
                if arguments.first == "-i", mdutilWorks { spotlight = "Indexing and searching disabled." }
                return CommandOutput(status: 0, stdout: Data(spotlight.utf8))
            }
            switch arguments.first {
            case "listFilesystems":
                let names = ["APFS", "ExFAT", "Journaled HFS+"] + (hasParagon ? ["UFSD_NTFS"] : [])
                let data = try! PropertyListSerialization.data(fromPropertyList: names.map { ["Personality": $0] }, format: .xml, options: 0)
                return CommandOutput(status: listsFormats ? 0 : 1, stdout: listsFormats ? data : Data())
            case "list":
                if arguments.contains("external") { return plist(["WholeDisks": external]) }
                return plist(["AllDisksAndPartitions": listing])
            case "info":
                guard let dictionary = info[arguments[2]] else { return CommandOutput(status: 1, stdout: Data()) }
                return plist(dictionary)
            case "eraseDisk":
                if eraseStatus != 0 { return CommandOutput(status: eraseStatus, stdout: Data(), stderr: "Error: -69877: Couldn't open device") }
                info["disk11s2"]?["FilesystemName"] = arguments[1]
                info["disk11s2"]?["FilesystemUserVisibleName"] = arguments[1]
                info["disk11s2"]?["VolumeName"] = arguments[2]
                info["disk11s2"]?.merge(afterErase) { $1 }
                if let partitionAfterErase { listing = [["DeviceIdentifier": "disk11", "Partitions": [partitionAfterErase]]] }
                info["disk11"]?.merge(driveAfterErase) { $1 }
                return CommandOutput(status: 0, stdout: Data())
            case "mount":
                guard mountWorks else { return CommandOutput(status: 1, stdout: Data(), stderr: "Volume on disk11s2 failed to mount") }
                info[arguments[1]]?["MountPoint"] = "/nowhere/mounted"
                return CommandOutput(status: 0, stdout: Data())
            case "eject":
                if isInUse { return CommandOutput(status: 1, stdout: Data(), stderr: """
                    Unmount of disk11 failed: at least one volume could not be unmounted
                    Unmount was dissented by PID 78518 (/Applications/Player.app/Contents/MacOS/Player)
                    Dissenter parent PPID 1 (/sbin/launchd)
                    """) }
                external = []
                return CommandOutput(status: 0, stdout: Data())
            case "rename":
                info[arguments[1]]?["VolumeName"] = arguments[2]
                return CommandOutput(status: 0, stdout: Data())
            default:
                return CommandOutput(status: 1, stdout: Data(), stderr: "unexpected command")
            }
        }
    }

    private func plist(_ dictionary: [String: Any]) -> CommandOutput {
        let data = try! PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        return CommandOutput(status: 0, stdout: data)
    }
}

/// A fixed answer in place of the I/O registry.
struct FakeLinks: LinkReader {
    var answer: Link? = Link(usbBitsPerSecond: 10_000_000_000, product: "Ugreen Storage Device", serial: "012938000AA4")
    func link(forDisk id: String) -> Link? { answer }
}

func temporaryFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("driveprep-tests-" + UUID().uuidString)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
