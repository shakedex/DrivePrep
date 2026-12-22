import Foundation

/// What tells one drive from another, whatever it is called and wherever it is plugged in.
public struct DriveIdentity: Codable, Hashable, Sendable {
    public var size: Int64
    public var serial: String?
    public var uuids: Set<String>    // of its partitions and volumes

    public init(size: Int64, serial: String?, uuids: Set<String>) {
        self.size = size; self.serial = serial; self.uuids = uuids
    }

    enum Match { case same, different, unclear }

    func match(_ other: DriveIdentity) -> Match {
        if !uuids.isDisjoint(with: other.uuids) { return .same }
        // Some cheap enclosures all carry the same serial, so the size has to agree as well.
        if let serial, serial == other.serial, size == other.size { return .same }
        let bothHaveSerials = serial != nil && other.serial != nil
        let bothHaveUUIDs = !uuids.isEmpty && !other.uuids.isEmpty
        if bothHaveSerials || bothHaveUUIDs { return .different }
        return size == other.size ? .unclear : .different
    }
}

public struct ProtectedDrive: Codable, Hashable, Sendable {
    public var name: String
    public var model: String
    public var identity: DriveIdentity

    /// When a drive can't be told apart from this one, it counts as this one.
    func covers(_ drive: Drive) -> Bool {
        switch identity.match(drive.identity) {
        case .same, .unclear: true
        case .different: !drive.isFullyRead && identity.size == drive.size
        }
    }
}

/// The drives the app must never touch. `Prepper` asks this file before every action.
/// A list that cannot be read protects every drive, and is never overwritten.
public struct ProtectedDrives: Sendable {
    public let file: URL

    public init(file: URL) { self.file = file }

    public static var standard: ProtectedDrives {
        ProtectedDrives(file: URL.applicationSupportDirectory.appendingPathComponent("DrivePrep/protected-drives.json"))
    }

    /// Only a file that isn't there counts as an empty list.
    public func load() throws -> [ProtectedDrive] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            throw PrepError.protectedListUnreadable
        }
        guard let drives = try? JSONDecoder().decode([ProtectedDrive].self, from: data) else {
            throw PrepError.protectedListUnreadable
        }
        return drives
    }

    /// The list as it is now, to check several drives against.
    public func now() -> Snapshot { Snapshot(drives: try? load()) }

    public struct Snapshot: Sendable {
        let drives: [ProtectedDrive]?
        public var isUnreadable: Bool { drives == nil }

        public func covers(_ drive: Drive) -> Bool {
            guard let drives else { return true }
            return drives.contains { $0.covers(drive) }
        }
    }

    public func protect(_ drive: Drive) throws {
        var drives = try load()
        guard drive.identity.serial != nil || !drive.identity.uuids.isEmpty else { throw PrepError.cannotIdentify }
        drives.removeAll { $0.identity == drive.identity }
        drives.append(ProtectedDrive(name: drive.mainVolume?.name ?? "", model: drive.model, identity: drive.identity))
        try save(drives)
    }

    public func unprotect(_ drive: Drive) throws {
        var drives = try load()
        drives.removeAll { $0.covers(drive) }
        try save(drives)
    }

    private func save(_ drives: [ProtectedDrive]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(drives).write(to: file, options: .atomic)
    }
}
