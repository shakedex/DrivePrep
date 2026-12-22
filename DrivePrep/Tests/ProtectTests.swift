import Foundation
import PrepKit
import Testing
@testable import DrivePrep

@MainActor @Suite struct ProtectTests {
    private func drive(_ id: String, mounted: Bool = true) -> Drive {
        Drive(id: id, model: "Test", mediaName: "Test", size: 1_000_000_000_000, bus: "USB", link: Link(serial: id),
              volumes: [Volume(id: id + "s1", name: "A", mountPoint: mounted ? "/nowhere/A" : nil, filesystem: "ExFAT",
                               size: 1_000_000_000_000, usedBytes: 0, writable: true, leftoverBytes: 5)])
    }

    /// Everything the window can ask for, on every drive.
    private func tryEverything(_ list: DriveList) async {
        list.ticked = Set(list.drives.map(\.id))
        list.turnOffSpotlight()
        list.addFolders()
        for item in list.drives {
            list.erase(item, name: "NEW")
            list.rename(item, to: "NEW")
            list.testSpeed(item, gigabytes: 5)
            list.removeLeftover(item)
            list.mount(item)
            list.eject(item)
        }
        try? await Task.sleep(for: .milliseconds(100))
    }

    @Test func aProtectedDriveIsLeftAloneAlsoAfterARelaunch() async {
        for mounted in [true, false] {
            let mac = FakeMac([drive("disk9", mounted: mounted)])
            let list = DriveList(demo: mac)
            await list.look()
            list.ticked = [list.drives[0].id]
            list.protect()
            #expect(list.drives[0].isProtected)
            #expect(list.ticked.isEmpty)
            await tryEverything(list)
            let relaunched = DriveList(demo: mac)
            await relaunched.look()
            #expect(relaunched.drives[0].isProtected)
            await tryEverything(relaunched)
            #expect(await mac.touched == 0)
        }
    }

    @Test func onlyTheTickedDriveIsProtected() async {
        let list = DriveList(demo: FakeMac([drive("disk9"), drive("disk10")]))
        await list.look()
        list.ticked = [list.drives[0].id]
        list.protect()
        #expect(list.drives.map(\.isProtected) == [true, false])
        list.ticked = Set(list.drives.map(\.id))
        #expect(list.free.map(\.id) == [list.drives[1].id])
        list.unprotect(list.drives[0])
        #expect(!list.drives[0].isProtected)
    }

    @Test func aBrokenListLocksEveryDrive() async throws {
        let mac = FakeMac([drive("disk9"), drive("disk10")])
        try FileManager.default.createDirectory(at: mac.protected.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: mac.protected.file)
        let list = DriveList(demo: mac)
        await list.look()
        #expect(list.protectedUnreadable)
        await tryEverything(list)
        list.unprotect(list.drives[0])
        #expect(list.open.isEmpty)
        #expect(await mac.touched == 0)
    }
}
