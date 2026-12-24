import PrepKit
import SwiftUI

/// The whole window: every drive in a row, and a toolbar for the ticked ones.
struct MainView: View {
    @Bindable var list: DriveList
    @State private var isFormatting = false
    @State private var isAddingFolders = false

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
        // Back from System Settings, perhaps with access.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if list.drives.contains(where: \.isDenied) { list.lookSoon() }
        }
        .sheet(isPresented: $isFormatting) { FormatSheet(list: list, items: list.free) }
    }

    private var subtitle: String {
        let count = list.drives.count
        if count == 0 { return "" }
        let ticked = list.targets.count
        return ticked == 0 ? (count == 1 ? "1 drive" : "\(count) drives") : "\(ticked) of \(count) selected"
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Format", systemImage: "eraser.fill") { isFormatting = true }
                .buttonStyle(.glassProminent)
                .labelStyle(.titleAndIcon)
                .disabled(list.free.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Spotlight Off", systemImage: "magnifyingglass") { list.turnOffSpotlight() }
                .labelStyle(.titleAndIcon)
                .disabled(list.usable.isEmpty)
            Button("Folders", systemImage: "folder.badge.plus") { isAddingFolders = true }
                .labelStyle(.titleAndIcon)
                .disabled(list.usable.isEmpty)
                .popover(isPresented: $isAddingFolders, arrowEdge: .bottom) {
                    FoldersPanel(list: list) { isAddingFolders = false }
                }
            Menu("Speed Test", systemImage: "gauge.with.needle") {
                ForEach(DriveList.testSizes, id: \.self) { size in
                    Button("\(size) GB") { for item in list.usable { list.testSpeed(item, gigabytes: size) } }
                }
            }
            .labelStyle(.titleAndIcon)
            .disabled(list.usable.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Eject", systemImage: "eject.fill") { for item in list.ejectable { list.eject(item) } }
                .labelStyle(.titleAndIcon)
                .keyboardShortcut("e")
                .disabled(list.ejectable.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Protect", systemImage: "lock.fill") { list.protect() }
                .labelStyle(.titleAndIcon)
                .disabled(list.free.isEmpty)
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
                Label(list.usable.count == 1 ? "Add to \(list.usable[0].title)" : "Add to \(list.usable.count) Drives",
                      systemImage: "folder.badge.plus")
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
