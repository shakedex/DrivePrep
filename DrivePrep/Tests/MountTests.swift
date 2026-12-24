import Foundation
import PrepKit
import Testing
@testable import DrivePrep

/// A made-up Mac. Like the real one, it keeps listing an ejected drive until the cable is pulled.
actor FakeMac: Backend {
    let protected = ProtectedDrives(file: FileManager.default.temporaryDirectory
        .appendingPathComponent("driveprep-tests-\(UUID().uuidString)/protected.json"))
    var touched = 0
    var plugged: [Drive]
    var ejectWorks = true
    var mountWorks = true
    init(_ drives: [Drive]) { plugged = drives }

    func drives() async -> [Drive]? { plugged }
    func set(_ drives: [Drive]) { plugged = drives }
    func refuseEject() { ejectWorks = false }
    func refuseMount() { mountWorks = false }
    func unmountAll() {
        for drive in plugged.indices {
            for volume in plugged[drive].volumes.indices { plugged[drive].volumes[volume].mountPoint = nil }
        }
    }

    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        touched += 1
        unmountAll()
        throw PrepError.commandFailed("Couldn't open device")
    }
    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        touched += 1
        return SpeedResult(writeMBps: 1, readMBps: 1)
    }
    func mount(_ drive: Drive, only volume: Volume.ID?) async throws {
        touched += 1
        if !mountWorks { throw PrepError.commandFailed("failed to mount") }
        for index in plugged.indices where plugged[index].id == drive.id {
            for v in plugged[index].volumes.indices where volume == nil || plugged[index].volumes[v].id == volume {
                plugged[index].volumes[v].mountPoint = "/nowhere/" + plugged[index].volumes[v].name
            }
        }
    }
    func removeLeftover(_ drive: Drive) async throws {
        touched += 1
        for v in plugged[0].volumes.indices { plugged[0].volumes[v].leftoverBytes = nil }
    }
    func eject(_ drive: Drive) async throws {
        touched += 1
        if !ejectWorks { throw PrepError.inUse }
        unmountAll()
    }
}

@MainActor @Suite struct MountTests {
    private func drive(_ id: String, mounted: Bool = true) -> Drive {
        Drive(id: id, model: "Test", mediaName: "Test", size: 1_000_000_000_000, bus: "USB", link: Link(serial: id),
              volumes: [Volume(id: id + "s1", name: "A", mountPoint: mounted ? "/nowhere/A" : nil, filesystem: "ExFAT",
                               size: 1_000_000_000_000, usedBytes: mounted ? 0 : nil, writable: true)])
    }

    private func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// However it got that way: ejected here, ejected in the Finder, or never mounted. Also after a relaunch.
    @Test func aConnectedDriveThatIsNotMountedIsShownAndCanBeMounted() async {
        let mac = FakeMac([drive("disk9")])
        let list = DriveList(demo: mac)
        await list.look()
        let item = list.drives[0]
        list.ticked = [item.id]
        #expect(!item.canMount)
        list.eject(item)
        await settle { item.canMount && !item.isEjecting }
        #expect(list.drives.count == 1)
        #expect(item.canMount)
        #expect(list.ticked.isEmpty)

        let relaunched = DriveList(demo: mac)
        await relaunched.look()
        let again = relaunched.drives[0]
        #expect(again.canMount)
        relaunched.mount(again)
        await settle { again.isMounted && !again.isMounting }
        #expect(again.isMounted)
        #expect(again.trouble == nil)
    }

    @Test func aBlankDriveHasNothingToMount() async {
        var blank = drive("disk9")
        blank.volumes = []
        let list = DriveList(demo: FakeMac([blank]))
        await list.look()
        #expect(!list.drives[0].canMount)
    }

    @Test func everyVolumeKeepsItsLineBeforeAndAfterMounting() async {
        var two = drive("disk9")
        for name in ["BACKUP", "SPARE"] {
            two.volumes.append(Volume(id: "disk9" + name, name: name, mountPoint: nil, filesystem: "ExFAT", size: 1,
                                      usedBytes: nil, writable: false))
        }
        let list = DriveList(demo: FakeMac([two]))
        await list.look()
        let item = list.drives[0]
        #expect(item.volumeLines.map(\.name) == ["A", "BACKUP", "SPARE"])
        list.mount(item, only: "disk9BACKUP")
        await settle { item.volumeLines[1].mountPoint != nil && !item.isMounting }
        #expect(item.volumeLines.map(\.name) == ["A", "BACKUP", "SPARE"])
        #expect(item.volumeLines.map { $0.mountPoint != nil } == [true, true, false])
    }

    @Test func aDriveWithOneVolumeHasNoExtraLines() async {
        let list = DriveList(demo: FakeMac([drive("disk9")]))
        await list.look()
        #expect(list.drives[0].volumeLines.isEmpty)
    }

    @Test func aFailedMountSaysSo() async {
        let mac = FakeMac([drive("disk9", mounted: false)])
        await mac.refuseMount()
        let list = DriveList(demo: mac)
        await list.look()
        let item = list.drives[0]
        list.mount(item)
        await settle { item.trouble != nil && !item.isMounting }
        #expect(item.trouble?.title == "Couldn’t mount")
        #expect(item.canMount)
    }

    @Test func theAppNeverTicksADrive() async {
        let mac = FakeMac([drive("disk9")])
        let list = DriveList(demo: mac)
        await list.look()
        #expect(list.ticked.isEmpty)
        await mac.set([drive("disk9"), drive("disk10")])
        await list.look()
        await mac.set([drive("disk10")])
        await list.look()
        #expect(list.ticked.isEmpty)
    }

    @Test func aFailedEjectStaysAndSaysSo() async {
        let mac = FakeMac([drive("disk9")])
        await mac.refuseEject()
        let list = DriveList(demo: mac)
        await list.look()
        let item = list.drives[0]
        list.eject(item)
        await settle { item.trouble != nil && !item.isEjecting }
        await list.look()
        #expect(list.drives.count == 1)
        #expect(item.trouble?.title == "Couldn’t eject")
        #expect(item.trouble?.detail == "Still in use")
    }

    @Test func aLeftoverTestFileStaysUntilItsButtonIsPressed() async {
        var left = drive("disk9")
        left.volumes[0].leftoverBytes = 5
        let mac = FakeMac([left])
        let list = DriveList(demo: mac)
        await list.look()
        await list.look()
        let item = list.drives[0]
        #expect(item.leftoverBytes == 5)
        #expect(await mac.touched == 0)
        list.removeLeftover(item)
        await settle { item.leftoverBytes == nil && !item.isBusy }
        #expect(item.leftoverBytes == nil)
        #expect(item.trouble == nil)
    }

    @Test func aFailedEraseStaysAndSaysSo() async {
        let list = DriveList(demo: FakeMac([drive("disk9")]))
        await list.look()
        let item = list.drives[0]
        list.erase(item, name: "NEW")
        await settle { item.trouble != nil && !item.isWorking }
        await list.look()
        #expect(list.drives.count == 1)
        #expect(item.trouble?.title == "Couldn’t erase")
    }
}
