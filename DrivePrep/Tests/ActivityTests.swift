import Foundation
import PrepKit
import Testing
@testable import DrivePrep

/// Formats at once: one volume, with the name that was asked for.
private actor QuickMac: Backend {
    let protected = ProtectedDrives(file: FileManager.default.temporaryDirectory
        .appendingPathComponent("driveprep-tests-\(UUID().uuidString)/protected.json"))
    var drive: Drive
    init(_ drive: Drive) { self.drive = drive }

    func drives() async -> [Drive]? { [drive] }
    func prepare(_ drive: Drive, options: PrepOptions,
                 progress: @escaping @Sendable (PrepStep) -> Void) async throws -> PrepResult {
        self.drive.volumes = [drive.volumes[0]]
        self.drive.volumes[0].name = options.name ?? ""
        return PrepResult(volumeName: options.name ?? "", speed: nil, warnings: [])
    }
    func speedTest(_ drive: Drive, bytes: Int64,
                   progress: @escaping @Sendable (PrepStep) -> Void) async throws -> SpeedResult {
        SpeedResult(writeMBps: 1, readMBps: 1)
    }
    func removeLeftover(_ drive: Drive) async throws {}
    func mount(_ drive: Drive, only volume: Volume.ID?) async throws {}
    func eject(_ drive: Drive) async throws {}
}

@MainActor @Suite struct ActivityTests {
    private func place() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("driveprep-tests-\(UUID().uuidString)/activity.jsonl")
    }
    private func entry(_ drive: String, reason: String? = nil) -> Activity {
        Activity(drive: drive, model: "Test SSD", size: 1_000_000_000_000, serial: "SERIAL9", job: "Eject",
                 result: reason == nil ? "Ejected" : "Couldn’t eject", outcome: reason == nil ? .good : .bad, reason: reason)
    }

    // MARK: The file

    @Test func jobsAreThereAfterARelaunch() {
        let file = place()
        let log = ActivityLog(file: file)
        log.add(entry("A"))
        log.add(entry("B", reason: "Still in use\nby Finder"))
        #expect(!log.cannotSave)
        let again = ActivityLog(file: file)
        #expect(again.entries.map(\.drive) == ["B", "A"])
        #expect(again.entries[0].reason == "Still in use\nby Finder")
        #expect(!again.cannotRead)
    }

    /// Damaged lines stay where they are, and so does everything around them.
    @Test func whatCannotBeReadIsKept() throws {
        let file = place()
        ActivityLog(file: file).add(entry("A"))
        var text = try String(contentsOf: file, encoding: .utf8)
        text += "{\"drive\":\"cut o"   // the Mac lost power here
        try text.write(to: file, atomically: true, encoding: .utf8)
        let log = ActivityLog(file: file)
        #expect(log.cannotRead)
        log.add(entry("B"))
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix(text + "\n"))
        #expect(ActivityLog(file: file).entries.map(\.drive) == ["B", "A"])
    }

    @Test func aFileThatCannotBeWrittenIsSaid() throws {
        let file = place()
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)   // a folder in its place
        let log = ActivityLog(file: file)
        log.add(entry("A"))
        #expect(log.cannotSave)
        #expect(log.entries.count == 1)
    }

    // MARK: What is noted

    private func list(_ mac: FakeMac) async -> DriveList {
        let list = DriveList(demo: mac)
        await list.look()
        return list
    }
    private func drive() -> Drive {
        Drive(id: "disk9", model: "Test SSD", mediaName: "Test", size: 1_000_000_000_000, bus: "USB", link: Link(serial: "SERIAL9"),
              volumes: [Volume(id: "disk9s1", name: "A", mountPoint: "/nowhere/A", filesystem: "ExFAT",
                               size: 1_000_000_000_000, usedBytes: 0, writable: true)])
    }
    private func settle(_ list: DriveList) async {
        for _ in 0..<300 where list.isUnfinished { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aFailureKeepsItsReasonAndFullError() async throws {
        let mac = FakeMac([drive()])
        let list = await list(mac)
        await mac.refuseEject()
        list.eject(list.drives[0]); await settle(list)
        list.erase(list.drives[0], name: "B"); await settle(list)
        #expect(list.activity.entries.map(\.job) == ["Format, exFAT", "Eject"])
        try #require(list.activity.entries.count == 2)
        let eject = list.activity.entries[1], format = list.activity.entries[0]
        #expect(eject.result == "Couldn’t eject")
        #expect(eject.reason == "Still in use")
        #expect(format.result == "Couldn’t erase")
        #expect(format.outcome == .bad)
        #expect(try #require(format.report).contains("Couldn't open device"))
        #expect(!format.report!.contains("SERIAL9"))
    }

    @Test func aFormatSaysWhatTheDriveWasCalled() async throws {
        var two = drive()
        two.volumes.append(Volume(id: "disk9s2", name: "BACKUP", mountPoint: nil, filesystem: "NTFS", size: 1, usedBytes: nil, writable: false))
        let list = DriveList(demo: QuickMac(two))
        await list.look()
        list.erase(list.drives[0], name: "PROD_01"); await settle(list)
        try #require(list.activity.entries.count == 1)
        let entry = list.activity.entries[0]
        #expect(entry.drive == "PROD_01")
        #expect(entry.was == "A, BACKUP")
        #expect(entry.result == "Ready")
        #expect(entry.report == nil)
    }

    @Test func aStoppedSpeedTestSaysSo() async throws {
        let list = DriveList(demo: DemoBackend())
        await list.look()
        list.testSpeed(list.drives[0], gigabytes: 100)
        try? await Task.sleep(for: .milliseconds(300))
        list.drives[0].work?.cancel(); await settle(list)
        try #require(list.activity.entries.map(\.result) == ["Stopped"])
        #expect(list.activity.entries[0].job == "Speed Test, 100 GB")
    }

    @Test func protectingIsNotedToo() async {
        let list = await list(FakeMac([drive()]))
        list.ticked = [list.drives[0].id]
        list.protect()
        list.unprotect(list.drives[0])
        #expect(list.activity.entries.map(\.result) == ["Unprotected", "Protected"])
    }

    @Test func copyDetailsTakesTheTickedDrivesWithErrors() async {
        let mac = FakeMac([drive()])
        let list = await list(mac)
        list.ticked = [list.drives[0].id]
        #expect(list.reports == nil)
        await mac.refuseEject()
        list.eject(list.drives[0]); await settle(list)
        #expect(list.reports?.contains("Still in use") == true)
        list.ticked = []
        #expect(list.reports == nil)
    }

    // MARK: Finding and exporting

    @Test func searchFindsNameSerialAndReason() {
        let entry = entry("PROD_01", reason: "Still in use")
        #expect(entry.matches("") && entry.matches("prod") && entry.matches("serial9") && entry.matches("in use"))
        #expect(!entry.matches("SHUTTLE"))
    }

    @Test func theSpreadsheetSurvivesCommasQuotesAndLines() {
        var entry = entry("A, \"B\"", reason: "One\nTwo")
        entry.writeMBps = 371.6
        let lines = ActivityTable(entries: [entry]).text.components(separatedBy: "\r\n")
        #expect(lines[0].hasPrefix("\u{FEFF}Date,Drive,Was,"))
        #expect(lines[1].contains(",\"A, \"\"B\"\"\",,Test SSD,1000,SERIAL9,Eject,Couldn’t eject,\"One\nTwo\",372,,"))
        #expect(lines.count == 3)
    }
}
