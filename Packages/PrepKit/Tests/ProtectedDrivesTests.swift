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
}
