import PrepKit
import SwiftUI

/// The whole window: every drive in a row, and a toolbar for the ticked ones.
struct MainView: View {
    @Bindable var list: DriveList

    var body: some View {
        Group {
            if !list.hasLooked {
                ProgressView()
            } else if list.drives.isEmpty {
                ContentUnavailableView {
                    Label(list.cannotRead ? "Can’t read the drives" : "No drives",
                          systemImage: list.cannotRead ? "exclamationmark.triangle" : "externaldrive")
                } actions: {
                    if list.cannotRead { Button("Try Again") { list.lookSoon() } }
                }
            } else {
                DriveTable(list: list)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(list.isDemo ? "DrivePrep Demo" : "DrivePrep")
        .navigationSubtitle(subtitle)
        .toolbar { tools }
        // Files may have been copied, or access allowed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            list.lookSoon()
        }
        .sheet(isPresented: $list.isFormatting) { FormatSheet(list: list, items: list.free) }
    }

    private var subtitle: String {
        let count = list.drives.count
        if count == 0 { return "" }
        let ticked = list.targets.count
        return ticked == 0 ? (count == 1 ? "1 drive" : "\(count) drives") : "\(ticked) of \(count) selected"
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            // Prominent only when it would do something: greyed out, the blue one is the brightest thing here.
            let format = Button("Format", systemImage: "eraser.fill") { list.isFormatting = true }.labelStyle(.titleAndIcon)
            if list.free.isEmpty { format.disabled(true) } else { format.buttonStyle(.glassProminent) }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Spotlight Off", systemImage: "magnifyingglass") { list.turnOffSpotlight() }
                .labelStyle(.titleAndIcon)
                .disabled(list.usable.isEmpty)
            Button("Folders", systemImage: "folder.badge.plus") { list.isAddingFolders = true }
                .labelStyle(.titleAndIcon)
                .disabled(list.usable.isEmpty)
                .popover(isPresented: $list.isAddingFolders, arrowEdge: .bottom) {
                    FoldersPanel(list: list) { list.isAddingFolders = false }
                }
            Menu("Speed Test", systemImage: "gauge.with.needle.fill") {
                SpeedTestSizes(list: list)
            }
            .labelStyle(.titleAndIcon)
            .disabled(list.usable.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Eject", systemImage: "eject.fill") { list.ejectTicked() }
                .labelStyle(.titleAndIcon)
                .disabled(list.ejectable.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            if let locked = list.unlockable {
                Button("Unprotect", systemImage: "lock.open.fill") { list.unlocking = locked }
                    .labelStyle(.titleAndIcon)
            } else {
                Button("Protect", systemImage: "lock.fill") { list.protect() }
                    .labelStyle(.titleAndIcon)
                    .disabled(list.free.isEmpty)
            }
        }
    }
}

/// The folders, and a button to put them on the ticked drives.
struct FoldersPanel: View {
    let list: DriveList
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            FolderList(list: list)
            Button {
                list.addFolders()
                close()
            } label: {
                Text(list.usable.count == 1 ? "Add to \(list.usable[0].title)" : "Add to \(list.usable.count) Drives")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(list.folderPaths.isEmpty || list.usable.isEmpty)
        }
        .padding(18)
        .frame(width: 300)
    }
}
