import Foundation

/// Lists external physical drives. Reads only.
public struct DriveReader: Sendable {
    static let diskutil = "/usr/sbin/diskutil"
    let runner: CommandRunner
    let links: LinkReader

    public init(runner: CommandRunner = LiveCommandRunner(), links: LinkReader = IOKitLinkReader()) {
        self.runner = runner
        self.links = links
    }

    public func drives() async throws -> [Drive] {
        let external = try await plist(["list", "-plist", "external", "physical"])
        let everything = try await plist(["list", "-plist"])
        let ids = external["WholeDisks"] as? [String] ?? []
        var result: [Drive] = []
        for id in ids {
            // A drive that vanishes or cannot be read mid-scan is simply left out.
            if let drive = try? await drive(id, listing: everything) { result.append(drive) }
        }
        return result
    }

    /// The formats this Mac can create. If the list can't be read, only the ones every Mac has.
    public func formats() async -> [DiskFormat] {
        guard let output = try? await runner.run(Self.diskutil, ["listFilesystems", "-plist"]), output.status == 0,
              let list = try? PropertyListSerialization.propertyList(from: output.stdout, format: nil) as? [[String: Any]]
        else { return DiskFormat.builtIn }
        let hasDriver = list.contains { $0["Personality"] as? String == DiskFormat.ntfs.diskutilName }
        return DiskFormat.builtIn + (hasDriver ? [.ntfs] : [])
    }

    /// Reads one drive again, fresh. Throws when it is not a drive we may touch.
    public func drive(_ id: String) async throws -> Drive {
        let external = try await plist(["list", "-plist", "external", "physical"])
        guard (external["WholeDisks"] as? [String] ?? []).contains(id) else {
            throw PrepError.refused("Not an external drive")
        }
        return try await drive(id, listing: try await plist(["list", "-plist"]))
    }

    /// Why this disk must not be touched, or nil when it may. Anything missing or odd refuses.
    static func refusal(info: [String: Any]) -> String? {
        guard info["WholeDisk"] as? Bool == true else { return "Not a whole drive" }
        guard info["Internal"] as? Bool == false else { return "An internal drive" }
        if info["VirtualOrPhysical"] as? String == "Virtual" { return "Not a physical drive" }
        if info["BusProtocol"] as? String == "Disk Image" { return "A disk image" }
        guard let size = info["Size"] as? Int64 ?? (info["Size"] as? Int).map(Int64.init), size > 0 else {
            return "Its size can’t be read"
        }
        return nil
    }

    // MARK: -

    func plist(_ arguments: [String]) async throws -> [String: Any] {
        let output = try await runner.run(Self.diskutil, arguments)
        guard output.status == 0,
              let object = try? PropertyListSerialization.propertyList(from: output.stdout, format: nil),
              let dictionary = object as? [String: Any] else {
            throw PrepError.commandFailed("Can’t read the drive")
        }
        return dictionary
    }

    private func drive(_ id: String, listing: [String: Any]) async throws -> Drive {
        let info = try await plist(["info", "-plist", id])
        if let why = Self.refusal(info: info) { throw PrepError.refused(why) }

        let all = listing["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        let entry = all.first { $0["DeviceIdentifier"] as? String == id } ?? [:]

        var volumeIDs: [String] = []
        var uuids: Set<String> = []
        func note(_ part: [String: Any], _ keys: [String]) {
            for key in keys { if let uuid = part[key] as? String, !uuid.isEmpty { uuids.insert(uuid.uppercased()) } }
        }
        let partitions = entry["Partitions"] as? [[String: Any]] ?? []
        let skipped: Set<String> = ["EFI", "Microsoft Reserved", "Apple_Boot", "Apple_partition_map", "Apple_Free"]
        for partition in partitions {
            guard let partitionID = partition["DeviceIdentifier"] as? String else { continue }
            let content = partition["Content"] as? String ?? ""
            // Not the volume UUID here: every EFI partition a Mac makes has the same one.
            note(partition, ["DiskUUID"])
            if skipped.contains(content) { continue }
            if content == "Apple_APFS" {
                // The volumes live in a container that names this partition as its store.
                for container in all {
                    let stores = container["APFSPhysicalStores"] as? [[String: Any]] ?? []
                    guard stores.contains(where: { $0["DeviceIdentifier"] as? String == partitionID }) else { continue }
                    for volume in container["APFSVolumes"] as? [[String: Any]] ?? [] {
                        if let volumeID = volume["DeviceIdentifier"] as? String { volumeIDs.append(volumeID) }
                        note(volume, ["VolumeUUID"])
                    }
                }
            } else {
                volumeIDs.append(partitionID)
            }
        }
        if partitions.isEmpty, let type = info["FilesystemType"] as? String, !type.isEmpty {
            volumeIDs.append(id)   // a filesystem straight on the disk, no partition map
        }

        var volumes: [Volume] = []
        var isFullyRead = !entry.isEmpty
        for volumeID in volumeIDs {
            guard let volumeInfo = try? await plist(["info", "-plist", volumeID]) else {
                isFullyRead = false
                continue
            }
            note(volumeInfo, ["VolumeUUID"])
            var volume = Self.volume(volumeID, info: volumeInfo)
            if let mount = volume.mountPoint {
                // Is the Mac's background activity already off on this volume?
                if let status = try? await runner.run("/usr/bin/mdutil", ["-s", mount]) {
                    let text = (status.text + status.stderr).lowercased()
                    volume.spotlightOff = text.contains("disabled") ? true : text.contains("enabled") ? false : nil
                }
                volume.isDenied = Self.isDenied(mount)
                if !volume.isDenied {
                    volume.fileLogOff = FileManager.default.fileExists(atPath: mount + "/.fseventsd/no_log")
                    volume.leftoverBytes = SpeedTest.leftover(in: mount)
                }
            }
            volumes.append(volume)
        }

        let media = info["MediaName"] as? String ?? ""
        var model = info["IORegistryEntryName"] as? String ?? media
        if model.hasSuffix(" Media") { model.removeLast(6) }
        if model.isEmpty { model = "External drive" }
        return Drive(id: id, model: model, mediaName: media, size: Self.int(info["Size"]) ?? 0,
                     bus: info["BusProtocol"] as? String ?? "", link: links.link(forDisk: id), volumes: volumes,
                     uuids: uuids, isFullyRead: isFullyRead)
    }

    /// Free space on every mounted volume. Quick, and wakes nothing.
    public static func freeSpace(on drives: [Drive]) -> [Volume.ID: Int64] {
        var free: [Volume.ID: Int64] = [:]
        for volume in drives.flatMap(\.volumes) {
            var facts = statfs()
            guard let mount = volume.mountPoint, statfs(mount, &facts) == 0 else { continue }
            free[volume.id] = Int64(facts.f_bfree) * Int64(facts.f_bsize)
        }
        return free
    }

    /// Opening the top folder is what macOS asks the person about. It waits for their answer.
    static func isDenied(_ mount: String) -> Bool {
        let folder = open(mount, O_RDONLY | O_DIRECTORY)
        if folder >= 0 { close(folder); return false }
        return errno == EPERM || errno == EACCES
    }

    static func volume(_ id: String, info: [String: Any]) -> Volume {
        let mount = (info["MountPoint"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let filesystem = [info["FilesystemUserVisibleName"], info["FilesystemName"]]
            .compactMap { $0 as? String }.first { !$0.isEmpty } ?? "Unformatted"
        let size = int(info["Size"]) ?? int(info["TotalSize"]) ?? 0
        var used: Int64?
        if let containerSize = int(info["APFSContainerSize"]), let containerFree = int(info["APFSContainerFree"]) {
            used = containerSize - containerFree
        } else if mount != nil, let free = int(info["FreeSpace"]) {
            used = size - free
        }
        return Volume(id: id, name: info["VolumeName"] as? String ?? "", mountPoint: mount,
                      filesystem: filesystem, size: size, usedBytes: used,
                      writable: info["WritableVolume"] as? Bool ?? false)
    }

    static func int(_ value: Any?) -> Int64? {
        (value as? Int64) ?? (value as? Int).map(Int64.init) ?? (value as? NSNumber)?.int64Value
    }
}
