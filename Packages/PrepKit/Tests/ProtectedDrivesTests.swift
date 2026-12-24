import Foundation
import Testing
@testable import PrepKit

@Suite struct ProtectedDrivesTests {
    let mount = temporaryFolder()
    let list = ProtectedDrives(file: temporaryFolder().appendingPathComponent("protected.json"))

    func disks(serial: String? = "S1", volumeUUID: String? = "V1", partitionUUID: String? = "P1") -> (FakeDisks, FakeLinks) {
        let disks = FakeDisks(mount: mount.path)
        disks.info["disk11s2"]?["VolumeUUID"] = volumeUUID
        var part: [String: Any] = ["DeviceIdentifier": "disk11s2", "Content": "Microsoft Basic Data"]
        part["DiskUUID"] = partitionUUID
        disks.listing = [["DeviceIdentifier": "disk11", "Partitions": [part]]]
        return (disks, FakeLinks(answer: Link(serial: serial)))
    }

    func read(_ fake: (FakeDisks, FakeLinks)) async throws -> Drive {
        try await DriveReader(runner: fake.0, links: fake.1).drive("disk11")
    }

    /// Tries everything the app can do to a drive. Every one must be refused before any command runs.
    func expectUntouchable(_ fake: (FakeDisks, FakeLinks), _ why: PrepError) async throws {
        let drive = try await read(fake)
        let prepper = Prepper(protected: list, runner: fake.0, links: fake.1, settle: .zero)
        func order(_ format: DiskFormat?, _ name: String?, tune: Bool = false, folders: [String] = []) -> PrepOptions {
            PrepOptions(format: format, name: name, tune: tune, folders: folders, speedTestBytes: nil)
        }
        for options in [order(.exfat, "X"), order(.apfs, "X"), order(.hfs, "X"), order(nil, "X"),
                        order(nil, nil, tune: true), order(nil, nil, folders: ["A"])] {
            await #expect(throws: why) { _ = try await prepper.prepare(drive, options: options) { _ in } }
        }
        await #expect(throws: why) { _ = try await prepper.speedTest(drive, bytes: 1_000_000) { _ in } }
        await #expect(throws: why) { try await prepper.mount(drive) }
        await #expect(throws: why) { try await prepper.eject(drive) }
        #expect(fake.0.changes.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: mount.path).isEmpty)
    }

    @Test func nothingCanTouchAProtectedDrive() async throws {
        try list.protect(try await read(disks()))
        try await expectUntouchable(disks(), .protected)
    }

    @Test func aRenamedDriveStaysProtected() async throws {
        try list.protect(try await read(disks()))
        let fake = disks()
        fake.0.info["disk11s2"]?["VolumeName"] = "OTHER"
        try await expectUntouchable(fake, .protected)
    }

    @Test func aReformattedDriveStaysProtectedByItsSerial() async throws {
        try list.protect(try await read(disks()))
        try await expectUntouchable(disks(volumeUUID: "V2", partitionUUID: "P2"), .protected)
    }

    @Test func aDriveInAnotherEnclosureStaysProtectedByItsVolumes() async throws {
        try list.protect(try await read(disks()))
        try await expectUntouchable(disks(serial: "S2"), .protected)
        try await expectUntouchable(disks(serial: nil), .protected)
    }

    @Test func anotherDriveOfTheSameModelIsNotProtected() async throws {
        try list.protect(try await read(disks()))
        let other = try await read(disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2"))
        #expect(!list.now().covers(other))
    }

    @Test func aDriveThatCannotBeToldApartCountsAsProtected() async throws {
        try list.protect(try await read(disks(volumeUUID: nil, partitionUUID: nil)))   // known by serial only
        try await expectUntouchable(disks(serial: nil), .protected)
        let fake = disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2")
        fake.0.info["disk11s2"] = nil   // one part gives no answer
        #expect(list.now().covers(try await read(fake)))
    }

    @Test func aBrokenListProtectsEveryDriveAndIsLeftAlone() async throws {
        for broken in ["", "{", "[{\"name\": \"A\"}]"] {
            try Data(broken.utf8).write(to: list.file)
            try await expectUntouchable(disks(), .protectedListUnreadable)
            let drive = try await read(disks())
            #expect(list.now().covers(drive))
            #expect(throws: PrepError.protectedListUnreadable) { try list.protect(drive) }
            #expect(throws: PrepError.protectedListUnreadable) { try list.unprotect(drive) }
            #expect(try Data(contentsOf: list.file) == Data(broken.utf8))
        }
    }

    @Test func aListWithoutPermissionProtectsEveryDrive() async throws {
        try list.protect(try await read(disks()))
        let folder = list.file.deletingLastPathComponent().path
        for path in [list.file.path, folder] {
            let before = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]!
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: before], ofItemAtPath: path) }
            try await expectUntouchable(disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2"), .protectedListUnreadable)
        }
    }

    @Test func unprotectingLetsItBeUsedAgainAndKeepsTheOthers() async throws {
        let first = try await read(disks())
        let second = try await read(disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2"))
        try list.protect(first)
        try list.protect(second)
        try list.unprotect(first)
        #expect(!list.now().covers(first))
        #expect(list.now().covers(second))
    }

    @Test func aDriveWithNothingToRecogniseItByCannotBeProtected() async throws {
        let blank = try await read(disks(serial: nil, volumeUUID: nil, partitionUUID: nil))
        #expect(throws: PrepError.cannotIdentify) { try list.protect(blank) }
    }

    @Test func theSharedEFIVolumeIsNotUsedToRecogniseADrive() async throws {
        let fake = disks()
        fake.0.listing = [["DeviceIdentifier": "disk11", "Partitions": [
            ["DeviceIdentifier": "disk11s1", "Content": "EFI", "VolumeUUID": "SAME-ON-EVERY-MAC", "DiskUUID": "P0"],
            ["DeviceIdentifier": "disk11s2", "Content": "Microsoft Basic Data", "DiskUUID": "P1"]]]]
        #expect(try await read(fake).uuids == ["P0", "P1", "V1"])
    }

    @Test func aTwinSwappedInAfterItWasPickedIsRefused() async throws {
        let picked = try await read(disks())
        let twin = disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2")
        let prepper = Prepper(protected: list, runner: twin.0, links: twin.1, settle: .zero)
        await #expect(throws: PrepError.driveChanged) {
            _ = try await prepper.prepare(picked, options: PrepOptions(format: .exfat, name: "X", tune: false,
                                                                      folders: [], speedTestBytes: nil)) { _ in }
        }
        #expect(twin.0.changes.isEmpty)
    }

    // MARK: Drives that look like a protected one

    @Test func unprotectingATwinWithTheSameSerialKeepsTheOther() async throws {
        let mine = try await read(disks())
        let twin = try await read(disks(volumeUUID: "V2", partitionUUID: "P2"))
        try list.protect(mine)
        #expect(list.now().covers(twin))
        try list.unprotect(twin)
        #expect(!list.now().covers(twin))
        #expect(list.now().covers(mine))
        try await expectUntouchable(disks(), .protected)
        #expect(list.now().covers(try await read(disks(volumeUUID: "V3", partitionUUID: "P3"))))   // mine, formatted elsewhere
        try list.protect(twin)
        #expect(list.now().covers(twin))
        try list.unprotect(twin)
        #expect(!list.now().covers(twin))
        try list.unprotect(mine)
        #expect(try list.load().isEmpty)
    }

    @Test func unprotectingAPartlyReadDriveKeepsTheOther() async throws {
        let mine = try await read(disks())
        try list.protect(mine)
        let fake = disks(serial: "S2", volumeUUID: "V2", partitionUUID: "P2")
        fake.0.info["disk11s2"] = nil
        let other = try await read(fake)
        #expect(list.now().covers(other))
        try list.unprotect(other)
        #expect(!list.now().covers(other))
        #expect(list.now().covers(mine))
    }

    @Test func aDriveThatCannotBeToldApartStaysProtected() async throws {
        let mine = try await read(disks())
        try list.protect(mine)
        let unread = disks(partitionUUID: nil)
        unread.0.info["disk11s2"] = nil   // could be mine, with nothing but its serial to see
        await #expect(throws: PrepError.notFullyRead) { try list.unprotect(try await read(unread)) }
        let nameless = disks(serial: nil, volumeUUID: nil, partitionUUID: nil)
        await #expect(throws: PrepError.cannotIdentify) { try list.unprotect(try await read(nameless)) }
        #expect(list.now().covers(mine))
        #expect(list.now().covers(try await read(unread)))
    }

    @Test func aBlankTwinCanBeUnprotectedButAnUnreadDriveIsNotTakenForIt() async throws {
        let mine = try await read(disks())
        try list.protect(mine)
        let blank = try await read(disks(volumeUUID: nil, partitionUUID: nil))
        try list.unprotect(blank)
        #expect(!list.now().covers(blank))
        #expect(list.now().covers(mine))
        let unread = disks(partitionUUID: nil)
        unread.0.info["disk11s2"] = nil
        #expect(list.now().covers(try await read(unread)))
    }

    /// Unprotected by hand, then formatted here: it must not lock itself again, and the other must stay locked.
    @Test func anUnprotectedDriveStaysSoAfterAFormat() async throws {
        let mine = try await read(disks())
        try list.protect(mine)
        for (volume, partition) in [("V2", "P2"), (nil, nil)] as [(String?, String?)] {
            let twin = disks(volumeUUID: volume, partitionUUID: partition)
            let before = try await read(twin)
            try list.unprotect(before)
            twin.0.afterErase = ["VolumeUUID": "V9"]
            twin.0.partitionAfterErase = ["DeviceIdentifier": "disk11s2", "Content": "Microsoft Basic Data", "DiskUUID": "P9"]
            let prepper = Prepper(protected: list, runner: twin.0, links: twin.1, settle: .zero)
            _ = try await prepper.prepare(before, options: PrepOptions(format: .exfat, name: "X", tune: false, folders: [],
                                                                      speedTestBytes: nil)) { _ in }
            let after = try await read(twin)
            #expect(after.uuids == ["V9", "P9"])
            #expect(!list.now().covers(after))
            #expect(list.now().covers(mine))
        }
    }

    @Test func aTwinWithTheSameSerialSwappedInIsRefused() async throws {
        let picked = try await read(disks())
        let twin = disks(volumeUUID: "V2", partitionUUID: "P2")
        let prepper = Prepper(protected: list, runner: twin.0, links: twin.1, settle: .zero)
        await #expect(throws: PrepError.driveChanged) { try await prepper.eject(picked) }
        #expect(twin.0.changes.isEmpty)
    }

    @Test func aListSavedByTheFirstVersionStillLoads() async throws {
        let old = #"[{"identity":{"serial":"S1","size":1000204886016,"uuids":["P1","V1"]},"model":"T7","name":"A"}]"#
        try Data(old.utf8).write(to: list.file)
        #expect(list.now().covers(try await read(disks())))
    }

    @Test func protectingManyAtOnceLosesNone() async throws {
        let list = list
        await withTaskGroup(of: Void.self) { group in
            for n in 0..<40 {
                group.addTask {
                    try? list.protect(Drive(id: "d\(n)", model: "T", mediaName: "T", size: 1, bus: "USB", link: Link(serial: "\(n)"), volumes: []))
                }
            }
        }
        #expect(try list.load().count == 40)
    }
}
