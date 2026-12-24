import Foundation
import PrepKit
import Testing
@testable import DrivePrep

/// Drives that fill up, look alike or can't be read. Nobody should be told less than what an erase would take.
private actor CopyMac: Backend {
    let protected = ProtectedDrives(file: FileManager.default.temporaryDirectory
        .appendingPathComponent("driveprep-tests-\(UUID().uuidString)/protected.json"))
    var plugged: [Drive]
    var known = DiskFormat.builtIn
    init(_ drives: [Drive]) { plugged = drives }

    func copy(_ bytes: Int64) { plugged[0].volumes[0].usedBytes! += bytes }
    func drives() async -> [Drive]? { plugged }
    func formats() async -> [DiskFormat] { known }
    func know(_ formats: [DiskFormat]) { known = formats }
    func freeSpace(on drives: [Drive]) async -> [Volume.ID: Int64] {
        Dictionary(uniqueKeysWithValues: plugged.flatMap(\.volumes).map { ($0.id, $0.size - ($0.usedBytes ?? 0)) })
    }
    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        PrepResult(volumeName: options.name ?? "", speed: nil, warnings: [])
    }
    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        SpeedResult(writeMBps: 1, readMBps: 1)
    }
    func removeLeftover(_ drive: Drive) async throws {}
    func mount(_ drive: Drive, only volume: Volume.ID?) async throws {}
    func eject(_ drive: Drive) async throws {}
}

@MainActor @Suite struct EraseSafetyTests {
    private let terabyte: Int64 = 1_000_000_000_000

    private func drive(_ id: String, serial: String, used: Int64? = 0, read: Bool = true) -> Drive {
        Drive(id: id, model: "Test", mediaName: "Test", size: terabyte, bus: "USB", link: Link(serial: serial),
              volumes: [Volume(id: id + "s1", name: "A", mountPoint: used == nil ? nil : "/nowhere/A", filesystem: "ExFAT",
                               size: terabyte, usedBytes: used, writable: true)], isFullyRead: read)
    }

    private func list(_ drives: Drive...) async -> (CopyMac, DriveList) {
        let mac = CopyMac(drives)
        let list = DriveList(demo: mac)
        await list.look()
        return (mac, list)
    }

    @Test func copiedFilesShowUpWithoutReplugging() async {
        let (mac, list) = await list(drive("disk9", serial: "A"))
        #expect(list.drives[0].isEmpty)
        await mac.copy(500_000_000_000)
        await list.lookIfFilesMoved()
        #expect(list.drives[0].usedWords == "500 GB of 1 TB")
    }

    /// The remembered format may need a driver that has since been removed.
    @Test func aFormatThisMacCannotCreateIsNotKept() async {
        let (mac, list) = await list(drive("disk9", serial: "A"))
        list.recipe.format = .ntfs
        list.erase(list.drives[0], name: "B")
        #expect(!list.drives[0].isWorking)
        await mac.know(DiskFormat.builtIn + [.ntfs])
        await list.findFormats()
        #expect(list.recipe.format == .ntfs)
        await mac.know(DiskFormat.builtIn)
        await list.findFormats()
        #expect(list.recipe.format == .exfat)
    }

    @Test func readyEndsWhenFootageArrives() async {
        let (mac, list) = await list(drive("disk9", serial: "A"))
        let item = list.drives[0]
        list.ticked = [item.id]
        list.erase(item, name: "B")
        #expect(list.ticked.isEmpty)   // or the next format would take it along
        await item.work?.value
        #expect(item.statusWords == "Ready")
        await mac.copy(500_000_000_000)
        await list.look()
        #expect(item.statusWords == nil)
    }

    @Test func emptyNeedsEveryPartToAnswer() {
        #expect(DriveItem(drive("disk9", serial: "A")).usedWords == "Empty, 1 TB")
        #expect(DriveItem(drive("disk9", serial: "A", read: false)).usedWords == "Unread, 1 TB")
        #expect(DriveItem(drive("disk9", serial: "A", used: nil)).usedWords == "Unread, 1 TB")
        #expect(DriveItem(drive("disk9", serial: "A", used: 500_000_000_000, read: false)).usedWords == "500 GB + unread")
        var bare = drive("disk9", serial: "A")
        bare.volumes = []
        #expect(DriveItem(bare).usedWords == "No volumes, 1 TB")
        bare.isFullyRead = false
        #expect(DriveItem(bare).usedWords == "Unread, 1 TB")
    }

    @Test func theEraseButtonNamesTheWholeDrive() {
        var two = drive("disk9", serial: "A")
        #expect(DriveItem(two).eraseTitle == "A")
        two.volumes.append(Volume(id: "disk9s2", name: "BACKUP", mountPoint: nil, filesystem: "NTFS", size: 1, usedBytes: nil, writable: false))
        #expect(DriveItem(two).eraseTitle == "Test")
        #expect(DriveItem(two).hasUnread)
    }

    @Test func twinsShowEnoughOfTheirSerial() async {
        let (_, one) = await list(drive("disk9", serial: "XX1234"))
        #expect(one.drives[0].modelWords == "Test")
        let (_, two) = await list(drive("disk8", serial: "XX1234"), drive("disk9", serial: "XX1235"))
        #expect(two.drives.map(\.modelWords) == ["Test …1234", "Test …1235"])
        let (_, close) = await list(drive("disk8", serial: "XA1234"), drive("disk9", serial: "XB1234"))
        #expect(close.drives.map(\.modelWords) == ["Test …A1234", "Test …B1234"])
        // Some cheap ones share a serial, or have none. Better no mark than a false one.
        let (_, same) = await list(drive("disk8", serial: "1234"), drive("disk9", serial: "1234"))
        #expect(same.drives.map(\.mark) == [nil, nil])
    }
}
