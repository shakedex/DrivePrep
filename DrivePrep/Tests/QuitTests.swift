import Foundation
import PrepKit
import Testing
@testable import DrivePrep

/// Every job takes a moment, and notes how it ended.
private actor SlowMac: Backend {
    let protected = ProtectedDrives(file: FileManager.default.temporaryDirectory
        .appendingPathComponent("driveprep-tests-\(UUID().uuidString)/protected.json"))
    var plugged: [Drive]
    var finished: [String] = []
    var failure: PrepError?
    init(_ drives: [Drive]) { plugged = drives }
    func fail(_ error: PrepError) { failure = error }

    private func work(_ name: String) async throws {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { finished.append("cut short: " + name); throw error }
        finished.append(name)
    }
    func drives() async -> [Drive]? { plugged }
    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        progress(options.format == nil ? .renaming : .erasing)
        try await work(options.format == nil ? "rename" : "format")
        if let failure { throw failure }
        if options.format != nil { plugged[0].uuids = ["NEW"] }
        return PrepResult(volumeName: options.name ?? "", speed: nil, warnings: [])
    }
    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        progress(.writing(0))
        try await work("speed test")
        return SpeedResult(writeMBps: 1, readMBps: 1)
    }
    func removeLeftover(_ drive: Drive) async throws { try await work("remove") }
    func mount(_ drive: Drive, only volume: Volume.ID?) async throws { try await work("mount") }
    func eject(_ drive: Drive) async throws { try await work("eject") }
}

@MainActor @Suite struct QuitTests {
    private func setUp() async -> (SlowMac, DriveList, DriveItem) {
        let mac = SlowMac([Drive(id: "disk9", model: "Test", mediaName: "Test", size: 1_000_000_000_000, bus: "USB",
                                 link: Link(serial: "A"),
                                 volumes: [Volume(id: "disk9s1", name: "A", mountPoint: "/nowhere/A", filesystem: "ExFAT",
                                                  size: 1_000_000_000_000, usedBytes: 0, writable: true)],
                                 uuids: ["OLD"])])
        let list = DriveList(demo: mac)
        await list.look()
        return (mac, list, list.drives[0])
    }

    @Test func quittingLetsAFormatFinish() async {
        let (mac, list, item) = await setUp()
        list.ticked = [item.id]
        list.erase(item, name: "NEW")
        #expect(list.isUnfinished)
        #expect(list.keepsMacAwake)
        await list.windDown()
        #expect(await mac.finished == ["format"])
        #expect(item.stage == .done("Ready", warnings: []))
        #expect(!list.keepsMacAwake)
        // Every ID on it changed, and it is still the same line.
        #expect(list.drives.map(\.id) == [item.id])
        #expect(list.ticked == [item.id])
    }

    @Test func quittingStopsASpeedTest() async {
        let (mac, list, item) = await setUp()
        list.testSpeed(item, gigabytes: 5)
        await list.windDown()
        #expect(await !mac.finished.contains("speed test"))
        #expect(!item.isBusy)
        #expect(!list.keepsMacAwake)
    }

    @Test func quittingWaitsForARenameAndAnEject() async {
        let (mac, list, item) = await setUp()
        list.rename(item, to: "B")
        await list.windDown()
        list.eject(item)
        await list.windDown()
        #expect(await mac.finished == ["rename", "eject"])
    }

    @Test func aProblemAfterTheEraseIsNotCalledAFailedErase() async {
        for (error, title) in [(PrepError.notFinished("No mounted volume"), "Not finished"),
                               (.commandFailed("busy"), "Couldn’t erase")] {
            let (mac, list, item) = await setUp()
            await mac.fail(error)
            list.erase(item, name: "NEW")
            await list.windDown()
            #expect(item.trouble?.title == title)
            #expect(!list.keepsMacAwake)
        }
    }

    @Test func updatesWaitWhileADriveIsBusy() async throws {
        let (_, list, item) = await setUp()
        let updater = Updater { list.isUnfinished }
        try updater.allowCheck()
        list.erase(item, name: "NEW")
        #expect(throws: (any Error).self) { try updater.allowCheck() }
        await list.windDown()
        try updater.allowCheck()
    }

    @Test func onlyReleasesOfferUpdates() {
        #expect(Updater.isOffered(version: "2026.12.0", environment: [:]))
        #expect(!Updater.isOffered(version: "2026.12.0", environment: ["DRIVEPREP_DEMO": "1"]))
        #expect(!Updater.isOffered(version: "0.0.0", environment: [:]))
        #expect(!Updater.isOffered(version: nil, environment: [:]))
    }

    @Test func aDriveFormattedElsewhereIsANewLineAndNotSelected() async {
        let (mac, list, item) = await setUp()
        list.ticked = [item.id]
        await mac.swap()
        await list.look()
        #expect(list.drives.count == 1)
        #expect(list.drives[0].id != item.id)
        #expect(list.ticked.isEmpty)
    }
}

private extension SlowMac {
    func swap() { plugged[0].uuids = ["OTHER"] }
}
