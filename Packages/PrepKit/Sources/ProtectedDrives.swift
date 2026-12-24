import Foundation

/// What tells one drive from another, whatever it is called and wherever it is plugged in.
public struct DriveIdentity: Codable, Hashable, Sendable {
    public var size: Int64
    public var serial: String?
    public var uuids: Set<String>    // of its partitions and volumes

    public init(size: Int64, serial: String?, uuids: Set<String>) {
        self.size = size; self.serial = serial; self.uuids = uuids
    }

    /// `sameSerial`: the same drive after a format elsewhere, or another one whose enclosure has the same serial.
    enum Match { case same, sameSerial, different, unclear }

    func match(_ other: DriveIdentity) -> Match {
        if !uuids.isDisjoint(with: other.uuids) { return .same }
        // Some cheap enclosures all carry the same serial, so the size has to agree as well.
        if let serial, serial == other.serial, size == other.size { return .sameSerial }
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
    /// Drives that look like this one but were unprotected by hand. Missing in older files.
    var exceptions: [DriveIdentity]?

    /// When a drive can't be told apart from this one, it counts as this one.
    func covers(_ drive: Drive) -> Bool {
        let match = identity.match(drive.identity)
        if match == .same { return true }
        if excepts(drive) { return false }
        return match != .different || (!drive.isFullyRead && identity.size == drive.size)
    }

    func excepts(_ drive: Drive) -> Bool { exceptions?.contains { Self.isException($0, for: drive) } == true }

    /// By its volumes, or for a blank drive by its serial. A drive that was only partly read is not taken for a blank one.
    private static func isException(_ exception: DriveIdentity, for drive: Drive) -> Bool {
        if !exception.uuids.isEmpty || !drive.uuids.isEmpty { return !exception.uuids.isDisjoint(with: drive.uuids) }
        return drive.isFullyRead && exception.match(drive.identity) == .sameSerial
    }

    mutating func addException(_ drive: Drive) throws {
        guard !drive.uuids.isEmpty || drive.isFullyRead else { throw PrepError.notFullyRead }
        guard !drive.uuids.isEmpty || drive.identity.serial != nil else { throw PrepError.cannotIdentify }
        exceptions = (exceptions ?? []) + [drive.identity]
    }

    mutating func moveException(from old: Drive, to new: Drive) {
        exceptions?.removeAll { Self.isException($0, for: old) }
        exceptions = (exceptions ?? []) + [new.identity]
    }
}

/// The drives the app must never touch. `Prepper` asks this file before every action.
/// A list that cannot be read protects every drive, and is never overwritten.
public struct ProtectedDrives: Sendable {
    public let file: URL
    /// Changes read the list, edit it and write it back. Two at once could lose a drive.
    private static let changing = NSLock()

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
        Self.changing.lock()
        defer { Self.changing.unlock() }
        var drives = try load()
        guard drive.identity.serial != nil || !drive.identity.uuids.isEmpty else { throw PrepError.cannotIdentify }
        drives.removeAll { $0.identity == drive.identity }
        drives.append(ProtectedDrive(name: drive.mainVolume?.name ?? "", model: drive.model, identity: drive.identity))
        try save(drives)
    }

    /// Lets this one drive go. An entry that may belong to another drive stays, with an exception for this one.
    public func unprotect(_ drive: Drive) throws {
        Self.changing.lock()
        defer { Self.changing.unlock() }
        var kept: [ProtectedDrive] = []
        for var entry in try load() {
            if entry.covers(drive) {
                let match = entry.identity.match(drive.identity)
                let bothBlank = entry.identity.uuids.isEmpty && drive.uuids.isEmpty && drive.isFullyRead
                if match == .same || (match == .sameSerial && bothBlank) { continue }
                try entry.addException(drive)
            }
            kept.append(entry)
        }
        try save(kept)
    }

    /// A format gives a drive new IDs. One that was unprotected by hand stays unprotected.
    func follow(_ old: Drive, to new: Drive) throws {
        guard !new.uuids.isEmpty else { return }
        Self.changing.lock()
        defer { Self.changing.unlock() }
        var drives = try load()
        let affected = drives.indices.filter { drives[$0].excepts(old) && !drives[$0].covers(old) }
        if affected.isEmpty { return }
        for index in affected { drives[index].moveException(from: old, to: new) }
        try save(drives)
    }

    private func save(_ drives: [ProtectedDrive]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(drives).write(to: file, options: .atomic)
    }
}
