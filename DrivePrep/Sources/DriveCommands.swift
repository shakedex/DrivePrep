import SwiftUI

/// The menu bar. The same actions as the toolbar, on the same drives. Off while the Format sheet is open.
struct DriveCommands: Commands {
    let list: DriveList
    let updater: Updater
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.check() }
                .disabled(!updater.canCheck || list.isUnfinished)
        }
        CommandMenu("Drive") {
            Group {
                Button("Format…", systemImage: "eraser") { list.isFormatting = true }
                    .disabled(list.free.isEmpty)
                Divider()
                Button("Spotlight Off", systemImage: "magnifyingglass") { list.turnOffSpotlight() }
                    .disabled(list.usable.isEmpty)
                Button("Folders…", systemImage: "folder.badge.plus") { list.isAddingFolders = true }
                    .disabled(list.usable.isEmpty)
                Menu("Speed Test", systemImage: "gauge.with.needle") { SpeedTestSizes(list: list) }
                    .disabled(list.usable.isEmpty)
                Divider()
                Button("Mount", systemImage: "externaldrive") { list.mountTicked() }
                    .disabled(list.mountable.isEmpty)
                Button("Eject", systemImage: "eject") { list.ejectTicked() }
                    .keyboardShortcut("e")
                    .disabled(list.ejectable.isEmpty)
                Divider()
                Button("Protect", systemImage: "lock") { list.protect() }
                    .disabled(list.free.isEmpty)
                Button("Unprotect…", systemImage: "lock.open") { list.unlocking = list.unlockable }
                    .disabled(list.unlockable == nil)
                Divider()
                Button("Copy Details", systemImage: "doc.on.doc") { if let reports = list.reports { copy(reports) } }
                    .disabled(list.reports == nil)
            }
            .disabled(list.isFormatting)
            Button("Activity", systemImage: "clock") { openWindow(id: ActivityView.windowID) }
                .keyboardShortcut("l", modifiers: [.command, .option])
        }
        // Activity is in the Drive menu. The way back to a closed main window stays here.
        CommandGroup(replacing: .singleWindowList) {
            Button("DrivePrep") { openWindow(id: "main") }
        }
        CommandGroup(replacing: .help) {
            Link("DrivePrep Help", destination: URL(string: "https://github.com/shakedex/DrivePrep#readme")!)
        }
    }
}

struct SpeedTestSizes: View {
    let list: DriveList

    var body: some View {
        ForEach(DriveList.testSizes, id: \.self) { size in
            Button("\(size) GB") { for item in list.usable { list.testSpeed(item, gigabytes: size) } }
        }
    }
}
