import PrepKit
import SwiftUI

/// The ticked drives with their new names, how to format them, and one red button.
struct FormatSheet: View {
    @Bindable var list: DriveList
    @State private var items: [DriveItem]
    @State private var names: [DriveItem.ID: String]
    /// The drives were read again since this opened, so the amounts are from now.
    @State private var isFresh = false
    @Environment(\.dismiss) private var dismiss

    init(list: DriveList, items: [DriveItem]) {
        self.list = list
        _items = State(initialValue: items)
        _names = State(initialValue: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.name) }))
    }

    /// A drive that was pulled out while this is open drops off the list.
    private var here: [DriveItem] { items.filter { item in list.drives.contains { $0 === item } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(here.count == 1 ? "Format" : "Format \(here.count) Drives", systemImage: "eraser.fill")
                    .font(.title2.weight(.semibold))
                Spacer()
                if here.count > 1 {
                    Button("Number", systemImage: "number") { number() }
                        .help("Number them all from the first name")
                        .disabled(here.first.map { (names[$0.id] ?? "").isEmpty } ?? true)
                }
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(here) { item in
                        row(item)
                        if item.id != here.last?.id { Divider() }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))

            HStack(spacing: 24) {
                Picker(selection: $list.recipe.format) {
                    ForEach(formats) { Text($0.label).tag($0) }
                } label: {
                    Label("Format", systemImage: "internaldrive")
                }
                .fixedSize()
                Toggle(isOn: $list.recipe.stopsSpotlight) { Label("Spotlight off", systemImage: "magnifyingglass") }
                Toggle(isOn: $list.recipe.addsFolders) { Label("Folders", systemImage: "folder") }
            }
            if list.recipe.addsFolders { FolderList(list: list) }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) {
                    for item in here { list.erase(item, name: names[item.id] ?? "") }
                    dismiss()
                } label: {
                    Label(here.count == 1 ? "Erase \(here[0].eraseTitle)" : "Erase \(here.count) Drives", systemImage: "eraser.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.erase)
                .disabled(!isFresh || here.isEmpty || here.contains { problem(for: $0) != nil })
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 620)
        .task {
            await list.findFormats()
            await list.look()
            isFresh = true
        }
        .onChange(of: here.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }

    private func row(_ item: DriveItem) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                let volumes = ([item.volumeName] + item.otherVolumes).filter { !$0.isEmpty }.joined(separator: ", ")
                Text(volumes.isEmpty ? "No name" : volumes)
                    .fontWeight(.semibold)
                    .foregroundStyle(volumes.isEmpty ? Color.detail : .primary)
                Text("\(item.modelWords), \(byteText(item.drive.size))").font(.callout).foregroundStyle(Color.detail)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(contents(of: item))
                .fontWeight(item.isEmpty || holdsNoVolumes(item) ? .regular : .semibold)
                .foregroundStyle(item.isEmpty || holdsNoVolumes(item) ? Color.detail : .bad)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 92, alignment: .trailing)
            Image(systemName: "arrow.right").foregroundStyle(Color.detail).accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                TextField("New name", text: Binding { names[item.id] ?? "" } set: { names[item.id] = $0 })
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14, weight: .medium))
                    .accessibilityLabel("New name for \(item.title)")
                    .accessibilityHint(problem(for: item) ?? "")
                if let problem = problem(for: item) {
                    Text(problem).font(.callout).foregroundStyle(Color.warning)
                }
            }
            .frame(width: 170)
        }
        .padding(.vertical, 11)
    }

    private func contents(of item: DriveItem) -> String {
        if item.hasFiles { return byteText(item.usedBytes) + (item.hasUnread ? "\n+ unread" : "") }
        if item.isEmpty { return "Empty" }
        return holdsNoVolumes(item) ? "No volumes" : "Unread"
    }

    /// Until the Mac has answered, the remembered format stays in the menu.
    private var formats: [DiskFormat] { DiskFormat.allCases.filter { list.formats.contains($0) || !isFresh && $0 == list.recipe.format } }

    private func holdsNoVolumes(_ item: DriveItem) -> Bool { item.drive.volumes.isEmpty && item.drive.isFullyRead }

    private func problem(for item: DriveItem) -> String? {
        let name = (names[item.id] ?? "").trimmingCharacters(in: .whitespaces)
        return DriveList.problem(with: name, format: list.recipe.format)
    }

    private func number() {
        guard let first = here.first else { return }
        for (item, name) in zip(here, DriveList.numbered(from: names[first.id] ?? "", count: here.count)) {
            names[item.id] = name
        }
    }
}

/// The folders to add, edited in place.
struct FolderList: View {
    @Bindable var list: DriveList
    @FocusState private var typingIn: Folder.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    FolderRows(folders: $list.folders, depth: 0, typingIn: $typingIn)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            Button("New Folder", systemImage: "plus") {
                let new = Folder(name: "")
                list.folders.append(new)
                typingIn = new.id
            }
            if list.foldersCannotBeSaved {
                Label("Won’t be saved", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.warning)
                    .help("The saved folders file can’t be read, so it is left alone")
            }
        }
        // Opening it would otherwise put the cursor in the first name, where a stray key replaces it.
        .onAppear { Task { typingIn = nil } }
    }
}

struct FolderRows: View {
    @Binding var folders: [Folder]
    let depth: Int
    let typingIn: FocusState<Folder.ID?>.Binding

    var body: some View {
        ForEach($folders) { $folder in
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(.tint)
                    TextField("Name", text: $folder.name)
                        .textFieldStyle(.plain)
                        .focused(typingIn, equals: folder.id)
                    SmallButton("Add a folder inside", "plus", for: folder.name) {
                        let new = Folder(name: "")
                        folder.children.append(new)
                        typingIn.wrappedValue = new.id
                    }
                    SmallButton("Remove", "trash", for: folder.name) {
                        let id = folder.id
                        typingIn.wrappedValue = nil
                        // After this click is over, so the row being removed isn't still in use.
                        Task { folders.removeAll { $0.id == id } }
                    }
                }
                .padding(.leading, CGFloat(depth) * 22)
                FolderRows(folders: $folder.children, depth: depth + 1, typingIn: typingIn)
            }
        }
    }
}
