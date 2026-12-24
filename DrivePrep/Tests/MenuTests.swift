import AppKit
import SwiftUI
import Testing
@testable import DrivePrep

/// The menu bar works on the ticked drives by the same rules as the toolbar. Only the made-up drives.
@MainActor @Suite struct MenuTests {
    private func setUp() async -> DriveList {
        let list = DriveList(demo: DemoBackend())
        await list.look()
        return list
    }
    private func tick(_ list: DriveList, _ names: String...) {
        list.ticked = Set(list.drives.filter { names.contains($0.name) }.map(\.id))
    }

    @Test func mountTakesOnlyWhatIsNotMounted() async {
        let list = await setUp()
        tick(list, "Untitled", "ARCHIVE_4", "MY_FILES")
        #expect(list.mountable.map(\.name) == ["ARCHIVE_4"])
        list.mountTicked()
        #expect(list.drives.filter(\.isMounting).map(\.name) == ["ARCHIVE_4"])
    }

    @Test func ejectSkipsProtectedAndUnmounted() async {
        let list = await setUp()
        tick(list, "PROD_A", "ARCHIVE_4", "MY_FILES")
        list.ejectTicked()
        #expect(list.drives.filter(\.isEjecting).map(\.name) == ["PROD_A"])
    }

    @Test func unprotectNeedsExactlyOneProtectedDrive() async {
        let list = await setUp()
        #expect(list.unlockable == nil)
        tick(list, "PROD_A")
        #expect(list.unlockable == nil)
        tick(list, "PROD_A", "MY_FILES")
        #expect(list.unlockable == nil)
        tick(list, "MY_FILES")
        #expect(list.unlockable?.name == "MY_FILES")
        list.protectedUnreadable = true
        #expect(list.unlockable == nil)
    }

    /// 4.5 to 1 is the accessibility minimum for small text. Sunlight on a set is worse than an office.
    @Test func wordsStandOutInLightAndDark() throws {
        func light(_ colour: Color, _ name: NSAppearance.Name) throws -> Double {
            var parts: [Double] = []
            try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                let c = NSColor(colour).usingColorSpace(.sRGB)!
                parts = [c.redComponent, c.greenComponent, c.blueComponent].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        for colour in [Color.warning, .bad, .good, .live, .detail] {
            #expect(contrast(try light(colour, .aqua), 1) >= 4.5)
            #expect(contrast(try light(colour, .darkAqua), try light(Color(white: 0.17), .darkAqua)) >= 4.5)
        }
        #expect(contrast(try light(.erase, .aqua), 1) >= 4.5)
    }

    @Test func everyRowSaysWhatItShows() async {
        let list = await setUp()
        #expect(list.drives.map(\.spoken) == [
            "Untitled, SanDisk Extreme 55AE, Empty, 2 TB, USB 3.2, 10 Gb/s",
            "PROD_A, Samsung PSSD T7 Shield …417P, 812 GB of 4 TB, USB 2, 480 Mb/s",
            "MASTER_B, LaCie Rugged SSD Pro, 20 GB of 1 TB, Thunderbolt, 20 GB test file",
            "No name, Crucial X9 Pro, No volumes, 2 TB, USB 3.2, 10 Gb/s",
            "SHUTTLE, G-DRIVE SSD, 640 GB of 2 TB, USB 3, 5 Gb/s",
            "ARCHIVE_4, Samsung Portable SSD T9, Unread, 4 TB, USB 3.2, 20 Gb/s, Not mounted",
            "MY_FILES, Samsung PSSD T7 Shield …093K, 2.7 TB of 4 TB, USB 3.2, 10 Gb/s, Protected",
        ])
    }
}
