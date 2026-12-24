import Foundation
import Testing
@testable import PrepKit

@Suite struct PrepperTests {
    let mount = temporaryFolder()
    let protected = ProtectedDrives(file: temporaryFolder().appendingPathComponent("protected.json"))

    func setUp(volumeName: String = "MASTER_01", writable: Bool = true) async throws -> (FakeDisks, Prepper, Drive) {
        let disks = FakeDisks(mount: mount.path, volumeName: volumeName, writable: writable)
        let drive = try #require(try await DriveReader(runner: disks, links: FakeLinks()).drives().first)
        disks.calls = []
        return (disks, Prepper(protected: protected, runner: disks, links: FakeLinks(), settle: .zero), drive)
    }

    func options(format: DiskFormat? = nil, name: String? = nil, tune: Bool = false,
                 folders: [String] = [], speed: Int64? = nil) -> PrepOptions {
        PrepOptions(format: format, name: name, tune: tune, folders: folders, speedTestBytes: speed)
    }

    @Test func eraseRunsOneExactCommandOnTheTickedDisk() async throws {
        let (disks, prepper, drive) = try await setUp()
        let result = try await prepper.prepare(drive, options: options(format: .exfat, name: "PROD_01")) { _ in }
        #expect(disks.changes == ["diskutil eraseDisk ExFAT PROD_01 GPT /dev/disk11"])
        #expect(result.volumeName == "PROD_01")
    }

    @Test func eraseKeepsTheCurrentNameWhenNoneIsGiven() async throws {
        let (disks, prepper, drive) = try await setUp()
        _ = try await prepper.prepare(drive, options: options(format: .apfs)) { _ in }
        #expect(disks.changes == ["diskutil eraseDisk APFS MASTER_01 GPT /dev/disk11"])
    }

    @Test func keepAsIsErasesNothing() async throws {
        let (disks, prepper, drive) = try await setUp()
        _ = try await prepper.prepare(drive, options: options(tune: true, folders: ["Footage/A_Cam"])) { _ in }
        #expect(!disks.commands.contains { $0.contains("erase") })
        #expect(disks.changes == ["mdutil -i off -d \(mount.path)"])
        #expect(FileManager.default.fileExists(atPath: mount.appendingPathComponent(".fseventsd/no_log").path))
        #expect(FileManager.default.fileExists(atPath: mount.appendingPathComponent("Footage/A_Cam").path))
    }

    @Test func renameOnlyWhenTheNameDiffers() async throws {
        let (disks, prepper, drive) = try await setUp()
        _ = try await prepper.prepare(drive, options: options(name: "MASTER_01")) { _ in }
        #expect(disks.changes.isEmpty)
        _ = try await prepper.prepare(drive, options: options(name: "DAY_02")) { _ in }
        #expect(disks.changes == ["diskutil rename disk11s2 DAY_02"])
    }

    @Test func refusesADiskThatIsNoLongerExternal() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.external = []
        await #expect(throws: PrepError.self) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    @Test func refusesAnInternalDisk() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11"]?["Internal"] = true
        await #expect(throws: PrepError.refused("internal disk")) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    @Test func refusesWhenAnotherDriveTookTheSameSlot() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11"]?["Size"] = 2_000_398_934_016
        await #expect(throws: PrepError.driveChanged) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    @Test func refusesADriveHoldingASystemVolume() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11s2"]?["MountPoint"] = "/"
        await #expect(throws: PrepError.self) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    @Test func badNameStopsBeforeErasing() async throws {
        let (disks, prepper, drive) = try await setUp()
        await #expect(throws: PrepError.self) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "TWELVE_CHARS")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    /// What the person agreed to erase is what they were shown.
    @Test func filesThatArrivedSinceAreNotErased() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11s2"]?["FreeSpace"] = 700_000_000_000   // 100 GB copied on after the look
        await #expect(throws: PrepError.moreThanShown) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
        // Without a format nothing is lost, so it doesn't matter.
        _ = try await prepper.prepare(drive, options: options(name: "DAY_02")) { _ in }
        disks.info["disk11s2"]?["FreeSpace"] = 799_990_000_000   // the Mac's own few megabytes
        _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
    }

    @Test func freeSpaceComesFromMountedVolumesOnly() async throws {
        let (_, _, drive) = try await setUp()
        #expect(try #require(DriveReader.freeSpace(on: [drive])["disk11s2"]) > 0)
        var away = drive
        away.volumes[0].mountPoint = nil
        #expect(DriveReader.freeSpace(on: [away]).isEmpty)
    }

    // MARK: NTFS, which needs Paragon's driver

    @Test func ntfsIsOfferedOnlyWithItsDriver() async throws {
        let (disks, prepper, _) = try await setUp()
        #expect(await prepper.reader.formats() == [.exfat, .apfs, .hfs])
        disks.hasParagon = true
        #expect(await prepper.reader.formats() == [.exfat, .apfs, .hfs, .ntfs])
        disks.listsFormats = false
        #expect(await prepper.reader.formats() == [.exfat, .apfs, .hfs])
    }

    @Test func withoutTheDriverNothingIsErased() async throws {
        let (disks, prepper, drive) = try await setUp()
        await #expect(throws: PrepError.cannotCreate(.ntfs)) {
            _ = try await prepper.prepare(drive, options: options(format: .ntfs, name: "X")) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    /// The name Paragon's volumes report isn't known yet. Both likely ones count.
    @Test(arguments: ["UFSD_NTFS", "NTFS"]) func ntfsIsRecognisedAfterwards(reported: String) async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.hasParagon = true
        disks.afterErase = ["FilesystemName": reported]
        let result = try await prepper.prepare(drive, options: options(format: .ntfs, name: "A_LONGER_NAME")) { _ in }
        #expect(disks.changes.contains("diskutil eraseDisk UFSD_NTFS A_LONGER_NAME GPT /dev/disk11"))
        #expect(result.warnings.isEmpty)
    }

    @Test func failedEraseStopsEverythingAfterIt() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.eraseStatus = 1
        let log = "diskutil eraseDisk ExFAT X GPT /dev/disk11\nExit 1\nError: -69877: Couldn't open device"
        await #expect(throws: PrepError.commandFailed("Error: -69877: Couldn't open device", log: log)) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X", tune: true, folders: ["A"])) { _ in }
        }
        #expect(!disks.changes.contains { $0.hasPrefix("mdutil") })
        #expect(!FileManager.default.fileExists(atPath: mount.appendingPathComponent("A").path))
    }

    @Test func aFailureAfterTheEraseKeepsItsLog() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.afterErase = ["WritableVolume": false]
        do {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X", tune: true)) { _ in }
            Issue.record("It should have failed")
        } catch { #expect(error as? PrepError == .notFinished("Volume is read-only")) }
        #expect(PrepError.notFinished("a", log: "b").log == "b")
    }

    // MARK: A volume the app may not look into

    /// A folder nobody may open stands in for access that was not allowed.
    private func locked<T>(_ work: () async throws -> T) async throws -> T {
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: mount.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mount.path) }
        return try await work()
    }

    @Test func aDeniedVolumeSaysSoInsteadOfGuessing() async throws {
        let (disks, _, open) = try await setUp()
        #expect(open.volumes[0].isDenied == false)
        #expect(open.volumes[0].fileLogOff == false)
        let drive = try await locked { try await DriveReader(runner: disks, links: FakeLinks()).drive("disk11") }
        #expect(drive.volumes[0].isDenied)
        #expect(drive.volumes[0].fileLogOff == nil)
        #expect(drive.volumes[0].leftoverBytes == nil)
    }

    @Test func nothingIsWrittenToADeniedVolume() async throws {
        let (disks, prepper, drive) = try await setUp()
        try await locked {
            await #expect(throws: PrepError.noAccess) {
                _ = try await prepper.prepare(drive, options: options(tune: true, folders: ["A"])) { _ in }
            }
            await #expect(throws: PrepError.noAccess) { _ = try await prepper.speedTest(drive, bytes: 1) { _ in } }
            #expect(disks.changes.isEmpty)
            // The erase itself needs no access. What comes after it does, and must not be called ready.
            await #expect(throws: PrepError.notFinished(PrepError.noAccess.localizedDescription)) {
                _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X", tune: true)) { _ in }
            }
        }
    }

    @Test func readOnlyVolumeIsNotWrittenTo() async throws {
        let (disks, prepper, drive) = try await setUp(writable: false)
        await #expect(throws: PrepError.readOnly) {
            _ = try await prepper.prepare(drive, options: options(tune: true)) { _ in }
        }
        #expect(disks.changes.isEmpty)
    }

    @Test func warnsWhenSpotlightStaysOn() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.mdutilWorks = false
        let result = try await prepper.prepare(drive, options: options(tune: true)) { _ in }
        #expect(result.warnings == ["Spotlight is still on"])
    }

    // MARK: The check after a prep

    @Test func everyPrepEndsWithACheckOfTheDrive() async throws {
        let (_, prepper, drive) = try await setUp()
        for order in [options(format: .exfat, name: "PROD_01", tune: true, folders: ["Footage/A_Cam"]), options(name: "DAY_02"),
                      options(tune: true), options(folders: ["Audio"])] {
            let steps = Steps()
            let result = try await prepper.prepare(drive, options: order) { steps.add($0) }
            #expect(steps.all.last == .verifying)
            #expect(result.warnings.isEmpty)
        }
    }

    @Test func theCheckFindsAWrongNameAndFormat() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.afterErase = ["VolumeName": "UNTITLED", "FilesystemName": "MS-DOS FAT32", "FilesystemUserVisibleName": "MS-DOS FAT32"]
        let result = try await prepper.prepare(drive, options: options(format: .exfat, name: "PROD_01")) { _ in }
        #expect(result.warnings == ["Format is MS-DOS FAT32", "Name is UNTITLED"])
    }

    @Test func theCheckAllowsExFATToChangeCase() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.afterErase = ["VolumeName": "PROD_01"]
        #expect(try await prepper.prepare(drive, options: options(format: .exfat, name: "prod_01")) { _ in }.warnings.isEmpty)
    }

    @Test func theCheckFindsMissingFoldersAndSpotlightBackOn() async throws {
        let (disks, prepper, drive) = try await setUp()
        let folder = mount.appendingPathComponent("Footage")
        let result = try await prepper.prepare(drive, options: options(tune: true, folders: ["Footage"])) { step in
            guard step == .verifying else { return }
            try? FileManager.default.removeItem(at: folder)
            disks.spotlight = "Indexing enabled."
        }
        #expect(result.warnings == ["Spotlight is still on", "A folder is missing"])
    }

    @Test func aDriveThatCannotBeCheckedIsNotCalledReady() async throws {
        let (disks, prepper, drive) = try await setUp()
        let result = try await prepper.prepare(drive, options: options(folders: ["Footage"])) { step in
            if step == .verifying { disks.external = [] }
        }
        #expect(result.warnings == ["Couldn’t check the drive"])
    }

    @Test func aDriveSwappedDuringTheEraseIsNotWrittenTo() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.driveAfterErase = ["Size": 2_000_398_934_016]
        await #expect(throws: PrepError.notFinished("Drive changed since it was ticked")) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X", tune: true, folders: ["A"])) { _ in }
        }
        #expect(!disks.changes.contains { $0.hasPrefix("mdutil") })
        #expect(try FileManager.default.contentsOfDirectory(atPath: mount.path).isEmpty)
    }

    @Test func aDriveThatDoesNotComeBackAfterAnEraseIsNotFinished() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.afterErase = ["MountPoint": ""]
        await #expect(throws: PrepError.notFinished("No mounted volume")) {
            _ = try await prepper.prepare(drive, options: options(format: .exfat, name: "X")) { _ in }
        }
    }

    // MARK: A test file left behind

    @Test func lookingAtALeftoverNeverDeletesIt() async throws {
        let (_, prepper, _) = try await setUp()
        let file = mount.appendingPathComponent(SpeedTest.fileName)
        try Data(count: 7).write(to: file)
        let drive = try await prepper.reader.drive("disk11")
        #expect(drive.mainVolume?.leftoverBytes == 7)
        _ = try await prepper.prepare(drive, options: options(tune: true, folders: ["A"])) { _ in }
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func removingALeftoverDeletesThatOneFile() async throws {
        let (disks, prepper, _) = try await setUp()
        let others = ["A001.mov", ".driveprep-speedtest2", ".driveprep-speedtest.mov", "driveprep-speedtest", "Footage/.driveprep-speedtest"]
        try FileManager.default.createDirectory(at: mount.appendingPathComponent("Footage"), withIntermediateDirectories: true)
        for name in others + [SpeedTest.fileName] { try Data(count: 3).write(to: mount.appendingPathComponent(name)) }
        try await prepper.removeLeftover(try await prepper.reader.drive("disk11"))
        #expect(!FileManager.default.fileExists(atPath: mount.appendingPathComponent(SpeedTest.fileName).path))
        for name in others { #expect(FileManager.default.fileExists(atPath: mount.appendingPathComponent(name).path), "\(name)") }
        #expect(disks.changes.isEmpty)
    }

    @Test func aFolderOrLinkWithThatNameIsLeftAlone() async throws {
        let (_, prepper, _) = try await setUp()
        let place = mount.appendingPathComponent(SpeedTest.fileName)
        let clip = mount.appendingPathComponent("A001.mov")
        try Data(count: 3).write(to: clip)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        var drive = try await prepper.reader.drive("disk11")
        #expect(drive.mainVolume?.leftoverBytes == nil)
        try await prepper.removeLeftover(drive)
        #expect(FileManager.default.fileExists(atPath: place.path))
        try FileManager.default.removeItem(at: place)
        try FileManager.default.createSymbolicLink(at: place, withDestinationURL: clip)
        drive = try await prepper.reader.drive("disk11")
        #expect(drive.mainVolume?.leftoverBytes == nil)
        try await prepper.removeLeftover(drive)
        #expect(FileManager.default.fileExists(atPath: clip.path))
    }

    @Test func aLeftoverOnAProtectedDriveIsLeftAlone() async throws {
        let (_, prepper, _) = try await setUp()
        let file = mount.appendingPathComponent(SpeedTest.fileName)
        try Data(count: 3).write(to: file)
        let drive = try await prepper.reader.drive("disk11")
        try protected.protect(drive)
        await #expect(throws: PrepError.protected) { try await prepper.removeLeftover(drive) }
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func ejectRunsOneExactCommand() async throws {
        let (disks, prepper, drive) = try await setUp()
        try await prepper.eject(drive)
        #expect(disks.changes == ["diskutil eject /dev/disk11"])
    }

    @Test func mountRunsOneExactCommandPerVolume() async throws {
        let (disks, prepper, _) = try await setUp()
        disks.info["disk11s2"]?["MountPoint"] = ""
        let drive = try await prepper.reader.drive("disk11")
        #expect(!drive.isMounted)
        try await prepper.mount(drive)
        #expect(disks.changes == ["diskutil mount disk11s2"])
        #expect(try await prepper.reader.drive("disk11").isMounted)
    }

    @Test func mountLeavesTheOtherVolumesAlone() async throws {
        let (disks, prepper, _) = try await setUp()
        disks.info["disk11s2"]?["MountPoint"] = ""
        try await prepper.mount(try await prepper.reader.drive("disk11"), only: "disk11s9")
        #expect(disks.changes.isEmpty)
    }

    @Test func mountSaysWhenItFails() async throws {
        let (disks, prepper, _) = try await setUp()
        disks.info["disk11s2"]?["MountPoint"] = ""
        disks.mountWorks = false
        let drive = try await prepper.reader.drive("disk11")
        await #expect(throws: PrepError.self) { try await prepper.mount(drive) }
    }

    @Test func mountRefusesAnInternalDisk() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11"]?["Internal"] = true
        await #expect(throws: PrepError.self) { try await prepper.mount(drive) }
        #expect(disks.changes.isEmpty)
    }

    @Test func mountLeavesAMountedDriveAlone() async throws {
        let (disks, prepper, drive) = try await setUp()
        try await prepper.mount(drive)
        #expect(disks.changes.isEmpty)
    }

    @Test func ejectSaysWhenTheDriveIsInUse() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.isInUse = true
        await #expect(throws: PrepError.inUse) { try await prepper.eject(drive) }
    }

    @Test func ejectRefusesAnInternalDisk() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11"]?["Internal"] = true
        await #expect(throws: PrepError.self) { try await prepper.eject(drive) }
        #expect(disks.changes.isEmpty)
    }

    @Test func speedTestAloneChangesNothingElse() async throws {
        let (disks, prepper, drive) = try await setUp()
        let speed = try await prepper.speedTest(drive, bytes: 2 << 20) { _ in }
        #expect(speed.writeMBps > 0 && speed.readMBps > 0)
        #expect(!speed.writeSamples.isEmpty && speed.writeSamples.allSatisfy { $0 > 0 })
        #expect(disks.changes.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: mount.path).isEmpty)
    }

    @Test func speedTestAloneRefusesAnInternalDisk() async throws {
        let (disks, prepper, drive) = try await setUp()
        disks.info["disk11"]?["Internal"] = true
        await #expect(throws: PrepError.self) { _ = try await prepper.speedTest(drive, bytes: 1 << 20) { _ in } }
        #expect(try FileManager.default.contentsOfDirectory(atPath: mount.path).isEmpty)
    }

    @Test func speedTestReportsAndCleansUp() async throws {
        let (_, prepper, drive) = try await setUp()
        let result = try await prepper.prepare(drive, options: options(speed: 4 << 20)) { _ in }
        #expect((result.speed?.writeMBps ?? 0) > 0)
        #expect((result.speed?.readMBps ?? 0) > 0)
        #expect(!FileManager.default.fileExists(atPath: mount.appendingPathComponent(SpeedTest.fileName).path))
    }
}

final class Steps: @unchecked Sendable {
    private let lock = NSLock()
    private var steps: [PrepStep] = []
    func add(_ step: PrepStep) { lock.withLock { steps.append(step) } }
    var all: [PrepStep] { lock.withLock { steps } }
}

@Suite struct DriveReaderTests {
    @Test func listsTheExternalDriveAndSkipsEFI() async throws {
        let drives = try await DriveReader(runner: FakeDisks(mount: "/Volumes/MASTER_01"), links: FakeLinks()).drives()
        #expect(drives.count == 1)
        #expect(drives[0].model == "CT1000P5 PSSD8")
        #expect(drives[0].connection == "USB 3.2, 10 Gb/s")
        #expect(drives[0].link?.serial == "012938000AA4")
        #expect(!drives[0].isSlowLink)
        #expect(drives[0].mainVolume?.spotlightOff == false)
        #expect(drives[0].volumes.map(\.id) == ["disk11s2"])
        #expect(drives[0].mainVolume?.filesystem == "ExFAT")
        #expect(drives[0].mainVolume?.usedBytes == 199_993_376_768)
    }

    @Test func leavesOutAnythingItCannotVouchFor() async throws {
        for (key, value) in [("Internal", true as Any), ("WholeDisk", false), ("VirtualOrPhysical", "Virtual"),
                             ("BusProtocol", "Disk Image"), ("Size", 0)] {
            let disks = FakeDisks(mount: "/Volumes/X")
            disks.info["disk11"]?[key] = value
            #expect(try await DriveReader(runner: disks, links: FakeLinks()).drives().isEmpty, "\(key)")
        }
        let disks = FakeDisks(mount: "/Volumes/X")
        disks.info["disk11"]?["Internal"] = nil    // a missing answer is a refusal
        #expect(try await DriveReader(runner: disks, links: FakeLinks()).drives().isEmpty)
    }

    @Test func findsAPFSVolumesThroughTheirContainer() async throws {
        let disks = FakeDisks(mount: "/Volumes/X")
        disks.listing = [
            ["DeviceIdentifier": "disk11", "Partitions": [["DeviceIdentifier": "disk11s2", "Content": "Apple_APFS"]]],
            ["DeviceIdentifier": "disk12", "APFSPhysicalStores": [["DeviceIdentifier": "disk11s2"]],
             "APFSVolumes": [["DeviceIdentifier": "disk12s1"]]],
        ]
        disks.info["disk12s1"] = ["FilesystemUserVisibleName": "APFS", "VolumeName": "PROD_A",
                                  "MountPoint": "/Volumes/PROD_A", "Size": 1000, "WritableVolume": true]
        let drive = try #require(try await DriveReader(runner: disks, links: FakeLinks()).drives().first)
        #expect(drive.volumes.map(\.name) == ["PROD_A"])
        #expect(DiskFormat.apfs.matches(filesystem: drive.volumes[0].filesystem))
    }
}

@Suite struct SmallPartsTests {
    @Test func slowdownIsFoundOnlyWhenTheDriveReallyDrops() {
        let gb: Int64 = 1_000_000_000
        let steady = SpeedResult(writeMBps: 900, readMBps: 950, writeSamples: Array(repeating: 900, count: 100), sampleBytes: gb)
        #expect(steady.slowdown == nil)
        let noisy = SpeedResult(writeMBps: 880, readMBps: 950,
                                writeSamples: (0..<100).map { $0 % 7 == 0 ? 700 : 910 }, sampleBytes: gb)
        #expect(noisy.slowdown == nil)
        let cliff = SpeedResult(writeMBps: 560, readMBps: 950,
                                writeSamples: Array(repeating: 950, count: 48) + Array(repeating: 195, count: 52), sampleBytes: gb)
        #expect(cliff.slowdown?.afterBytes == 48 * gb)
        #expect(cliff.slowdown?.toMBps == 195)
    }

    @Test func connectionLabels() {
        func drive(_ link: Link?, bus: String = "USB") -> Drive {
            Drive(id: "d", model: "m", mediaName: "m", size: 1, bus: bus, link: link, volumes: [])
        }
        #expect(drive(Link(usbBitsPerSecond: 480_000_000)).connection == "USB 2, 480 Mb/s")
        #expect(drive(Link(usbBitsPerSecond: 480_000_000)).isSlowLink)
        #expect(drive(Link(usbBitsPerSecond: 5_000_000_000)).connection == "USB 3, 5 Gb/s")
        #expect(drive(Link(usbBitsPerSecond: 40_000_000_000)).connection == "USB4, 40 Gb/s")
        #expect(drive(Link(thunderbolt: true), bus: "PCI-Express").connection == "Thunderbolt")
        #expect(drive(nil, bus: "SATA").connection == "SATA")
    }

    @Test func folderTreeFromIndentedText() {
        let text = "Footage\n  A_Cam\n  B_Cam\n    Proxies\nAudio\n\n  ../escape\n"
        #expect(FolderTree.paths(from: text) ==
                ["Footage", "Footage/A_Cam", "Footage/B_Cam", "Footage/B_Cam/Proxies", "Audio", "Audio/..-escape"])
    }

    @Test func foldersCannotLandOutsideTheDrive() {
        let root = temporaryFolder()
        #expect(throws: PrepError.self) { try FolderTree.create(["../outside"], in: root) }
    }

    @Test func names() {
        #expect(VolumeName.problem("PROD_01", format: .exfat) == nil)
        #expect(VolumeName.problem("TWELVE_CHARS", format: .exfat) != nil)
        #expect(VolumeName.problem("TWELVE_CHARS", format: .apfs) == nil)
        #expect(VolumeName.problem("ELEVEN_CHAR", format: .exfat) == nil)
        #expect(VolumeName.problem(String(repeating: "א", count: 11), format: .exfat) == nil)
        #expect(VolumeName.problem(String(repeating: "🎬", count: 5), format: .exfat) == nil)
        #expect(VolumeName.problem(String(repeating: "🎬", count: 6), format: .exfat) != nil)
        #expect(VolumeName.problem("A/B", format: .apfs) != nil)
        #expect(VolumeName.problem(String(repeating: "א", count: 32), format: .ntfs) == nil)
        #expect(VolumeName.problem(String(repeating: "A", count: 33), format: .ntfs) != nil)
        #expect(VolumeName.problem("A?B", format: .ntfs) != nil)
        #expect(VolumeName.problem("", format: nil) != nil)
        #expect(VolumeName.numbered("PROD", index: 1, count: 3) == "PROD_02")
        #expect(VolumeName.numbered("PROD", index: 0, count: 1) == "PROD")
    }

    @Test func unreadableTemplatesFileIsNeverOverwritten() throws {
        let file = temporaryFolder().appendingPathComponent("templates.json")
        try Data("not json".utf8).write(to: file)
        let store = TemplateStore(file: file)
        #expect(store.load().isEmpty)
        #expect(throws: PrepError.self) { try store.save(TemplateStore.starter) }
        #expect(try String(contentsOf: file, encoding: .utf8) == "not json")
    }

    @Test func templatesRoundTrip() throws {
        let store = TemplateStore(file: temporaryFolder().appendingPathComponent("t.json"))
        #expect(store.load() == TemplateStore.starter)
        let mine = [FolderTemplate(name: "Feature", text: "Footage\n  Day_01")]
        try store.save(mine)
        #expect(store.load() == mine)
    }
}
