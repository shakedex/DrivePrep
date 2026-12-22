import Foundation
import PrepKit
import Testing
@testable import DrivePrep

/// What the window says about a drive, and what it would do. Only made-up drives.
@MainActor @Suite struct DriveListTests {
    private let terabyte: Int64 = 1_000_000_000_000

    private func volume(_ id: String, _ name: String, _ filesystem: String = "ExFAT", used: Int64?,
                        spotlightOff: Bool = false) -> Volume {
        Volume(id: id, name: name, mountPoint: used == nil ? nil : "/nowhere/\(name)", filesystem: filesystem,
               size: terabyte, usedBytes: used, writable: true, spotlightOff: spotlightOff, fileLogOff: spotlightOff)
    }

    private func item(_ volumes: Volume..., serial: String = "A") -> DriveItem {
        DriveItem(Drive(id: "disk9", model: "Test", mediaName: "Test", size: 2 * terabyte, bus: "USB",
                          link: Link(serial: serial), volumes: volumes))
    }

    // MARK: Never call a drive empty unless all of it was seen

    @Test func emptyOnlyWhenEveryVolumeWasRead() {
        #expect(item(volume("disk9s1", "A", used: 0)).isEmpty)
        #expect(!item(volume("disk9s1", "A", used: 0), volume("disk9s2", "B", used: nil)).isEmpty)
        #expect(!item(volume("disk9s1", "A", used: nil)).isEmpty)
        #expect(!item().isEmpty)
        #expect(!item(volume("disk9s1", "A", used: 0), volume("disk9s2", "B", used: terabyte / 2)).isEmpty)
    }

    @Test func usedSpaceAddsPartitionsButNotVolumesInOneContainer() {
        #expect(item(volume("disk9s1", "A", used: 3), volume("disk9s2", "B", used: 4)).usedBytes == 7)
        #expect(item(volume("disk10s1", "A", "APFS", used: 5), volume("disk10s2", "B", "APFS", used: 5)).usedBytes == 5)
    }

    @Test func otherVolumesAreNamed() {
        #expect(item(volume("disk9s1", "A", used: 9), volume("disk9s2", "BACKUP", used: nil)).otherVolumes == ["BACKUP"])
    }

    @Test func aDifferentDriveOnTheSamePortIsNotTheSame() {
        let first = item(volume("disk9s1", "A", used: 0), serial: "A")
        let second = item(volume("disk9s1", "A", used: 0), serial: "B")
        #expect(!first.isSame(as: second.drive))
        #expect(first.isSame(as: first.drive))
    }

    // MARK: Prepping

    private func list(with drive: DriveItem) -> DriveList {
        let list = DriveList(demo: DemoBackend())
        list.drives = [drive]
        return list
    }

    @Test func aBadNameIsNeverErased() {
        let drive = item(volume("disk9s1", "OLD", used: 0))
        let list = list(with: drive)
        for name in ["", "  ", "TWELVE_CHARS", "A/B"] {
            list.erase(drive, name: name)
            #expect(!drive.isWorking)
        }
        list.erase(drive, name: "NEW")
        #expect(drive.isWorking)
    }

    @Test func aDriveThatLeftIsNotErased() {
        let drive = item(volume("disk9s1", "A", used: 0))
        let list = list(with: drive)
        list.drives = []
        list.erase(drive, name: "NEW")
        #expect(!drive.isWorking)
    }

    @Test func toolsOnlyReachTickedDrivesThatCanTakeIt() {
        let list = DriveList(demo: DemoBackend())
        let ticked = item(volume("disk9s1", "A", used: 0))
        let other = item(volume("disk9s1", "B", used: 0), serial: "B")
        let unmounted = item(volume("disk9s1", "C", used: nil), serial: "C")
        list.drives = [ticked, other, unmounted]
        list.ticked = [ticked.id, unmounted.id]
        list.turnOffSpotlight()
        #expect(ticked.isWorking)
        #expect(!other.isWorking)
        #expect(!unmounted.isWorking)
        #expect(list.free.map(\.id) == [unmounted.id])
    }

    @Test func aNameTheDriveCannotTakeIsRefused() {
        let drive = item(volume("disk9s1", "A", used: 0))
        let list = list(with: drive)
        list.rename(drive, to: "MUCH_TOO_LONG")
        #expect(drive.name == "A")
        #expect(drive.trouble?.title == "11 characters max")
    }

    @Test func numbering() {
        #expect(DriveList.numbered(from: "PROD_01", count: 3) == ["PROD_01", "PROD_02", "PROD_03"])
        #expect(DriveList.numbered(from: "PROD", count: 2) == ["PROD_01", "PROD_02"])
        #expect(DriveList.numbered(from: "A009", count: 2) == ["A009", "A010"])
        #expect(DriveList.numbered(from: "99999999999999999999", count: 2) == Array(repeating: "99999999999999999999", count: 2))
    }

    // MARK: Folders

    @Test func foldersSurviveSaving() {
        let text = "Footage\n  A_CAM\n    Proxies\n  B_CAM\nAudio"
        #expect(Folder.text(Folder.parse(text)) == text)
        #expect(Folder.text([Folder(name: " ", children: [Folder(name: "Lost")]), Folder(name: "Kept")]) == "Kept")
    }
}
