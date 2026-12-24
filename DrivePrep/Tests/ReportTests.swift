import Foundation
import PrepKit
import Testing
@testable import DrivePrep

@MainActor @Suite struct ReportTests {
    private func item(denied: Bool = false) -> DriveItem {
        var volume = Volume(id: "disk9s1", name: "A", mountPoint: "/nowhere/A", filesystem: "ExFAT",
                            size: 2_000_000_000_000, usedBytes: 0, writable: true)
        volume.isDenied = denied
        return DriveItem(Drive(id: "disk9", model: "Test SSD", mediaName: "Test", size: 2_000_000_000_000, bus: "USB",
                               link: Link(usbBitsPerSecond: 10_000_000_000, serial: "SERIAL9"), volumes: [volume]))
    }

    @Test func aFailedEraseGivesTheCommandAndItsFullError() throws {
        let item = item()
        item.trouble = Trouble("Couldn’t erase", PrepError.commandFailed(
            "Error: -69877: Couldn't open device",
            log: "diskutil eraseDisk ExFAT X GPT /dev/disk9\nExit 1\nStarted erase on disk9\nError: -69877: Couldn't open device"))
        let text = try #require(item.report(app: "2026.12.0", system: "27.0.1"))
        #expect(text == """
            DrivePrep 2026.12.0, macOS 27.0.1
            Test SSD, 2 TB, exFAT, USB 3.2, 10 Gb/s
            Couldn’t erase
            Couldn't open device

            diskutil eraseDisk ExFAT X GPT /dev/disk9
            Exit 1
            Started erase on disk9
            Error: -69877: Couldn't open device
            """)
    }

    @Test func serialsAndIDsAreLeftOut() throws {
        let item = item()
        item.trouble = Trouble("Couldn’t erase", PrepError.commandFailed(
            "x", log: "SERIAL9 and 0A1B2C3D-1111-2222-3333-0123456789AB"))
        let text = try #require(item.report(app: "1", system: "1"))
        #expect(!text.contains("SERIAL9"))
        #expect(!text.contains("0A1B2C3D"))
    }

    @Test func warningsCanBeCopiedAndSuccessCannot() {
        let item = item()
        #expect(item.report(app: "1", system: "1") == nil)
        item.stage = .done("Ready", warnings: [])
        #expect(item.report(app: "1", system: "1") == nil)
        item.stage = .done("Ready", warnings: ["Spotlight is still on"])
        #expect(item.report(app: "1", system: "1")?.contains("Spotlight is still on") == true)
    }

    @Test func aDeniedDriveIsNeverEmptyAndCannotBeWorkedOn() {
        #expect(item().isEmpty)
        #expect(item().isUsable)
        #expect(!item(denied: true).isEmpty)
        #expect(!item(denied: true).isUsable)
    }
}
