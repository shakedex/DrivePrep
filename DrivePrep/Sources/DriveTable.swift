import PrepKit
import SwiftUI

/// Column widths, shared by the header and the rows so everything lines up.
enum Column {
    static let tick: CGFloat = 22
    static let used: CGFloat = 130
    static let format: CGFloat = 84
    static let connection: CGFloat = 112
    static let spotlight: CGFloat = 64
    static let speed: CGFloat = 70
    static let status: CGFloat = 140
    static let gap: CGFloat = 14
    static let margin: CGFloat = 20
    /// The list insets its rows by this much on its own.
    static let listInset: CGFloat = 8
}

struct DriveTable: View {
    @Bindable var list: DriveList
    @FocusState private var hasKeys: Bool
    @State private var unlocking: DriveItem?

    var body: some View {
        VStack(spacing: 0) {
            if list.protectedUnreadable {
                HStack(spacing: 10) {
                    Label("Can’t read the protected list. All drives are locked.", systemImage: "exclamationmark.triangle.fill")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.warning)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([list.protectedFile]) }
                }
                .padding(.horizontal, Column.margin)
                .padding(.vertical, 10)
                Divider()
            }
            header
            Divider()
            // The Mac's own selection: click for one, ⌘ or ⇧ for more, arrows, ⌘A.
            List(list.drives, selection: $list.ticked) { item in
                DriveRow(list: list, item: item) { unlocking = item }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .focused($hasKeys)   // so ⌘A and the arrows work from the start
            .onAppear { hasKeys = true }
            .onChange(of: list.ticked) { hasKeys = true }
            .environment(\.defaultMinListRowHeight, 64)
            .scrollBounceBehavior(.basedOnSize)
        }
        .confirmationDialog("Unprotect \(unlocking?.title ?? "")?", isPresented: Binding { unlocking != nil } set: { if !$0 { unlocking = nil } },
                            presenting: unlocking) { item in
            Button("Unprotect", role: .destructive) { list.unprotect(item) }   // so Return doesn't do it
        } message: { _ in
            Text("It can be erased again.")
        }
    }

    private var header: some View {
        HStack(spacing: Column.gap) {
            Toggle("Select all", isOn: Binding {
                !list.open.isEmpty && list.open.allSatisfy { list.ticked.contains($0.id) }
            } set: { all in
                list.ticked = all ? Set(list.open.map(\.id)) : []
            })
            .disabled(list.open.isEmpty)
            .toggleStyle(.checkbox)
            .labelsHidden()
            .frame(width: Column.tick)
            Text("Name").frame(maxWidth: .infinity, alignment: .leading)
            Text("Used").frame(width: Column.used, alignment: .leading)
            Text("Format").frame(width: Column.format, alignment: .leading)
            Text("Connection").frame(width: Column.connection, alignment: .leading)
            Text("Spotlight").frame(width: Column.spotlight, alignment: .leading)
            Text("Write MB/s").frame(width: Column.speed, alignment: .trailing)
            Text("Read MB/s").frame(width: Column.speed, alignment: .trailing)
            Text("Status").frame(width: Column.status, alignment: .leading)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Column.margin)
        .frame(height: 32)
    }
}

private extension DriveItem {
    var report: String? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return report(app: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
                      system: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
    }
}

struct DriveRow: View {
    @Bindable var list: DriveList
    let item: DriveItem
    let unlock: () -> Void

    private var isTicked: Binding<Bool> {
        Binding { list.ticked.contains(item.id) } set: { on in
            if on { list.ticked.insert(item.id) } else { list.ticked.remove(item.id) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            main
            ForEach(item.volumeLines) { volume in
                VolumeLine(item: item, volume: volume) { list.rename(item, to: $0) } mount: {
                    list.mount(item, only: volume.id)
                }
            }
            if !item.volumeLines.isEmpty { Spacer().frame(height: 8) }
        }
        .font(.system(size: 14))
        .padding(.trailing, Column.margin - Column.listInset)
        .contentShape(.rect)
        .contextMenu {
            if let report = item.report {
                Button("Copy Details", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                }
            }
        }
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, Column.margin - Column.listInset + Column.tick + Column.gap)
        }
    }

    private var box: some View {
        // A button, so the list leaves the click alone. The whole corner counts as the box:
        // a near miss would drop the rest of the selection.
        Button { isTicked.wrappedValue.toggle() } label: {
            Toggle(item.title, isOn: isTicked)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .controlSize(.large)
                .allowsHitTesting(false)
                .frame(width: Column.tick)
                .padding(.leading, Column.margin - Column.listInset)
                .padding(.trailing, Column.gap / 2)
                .frame(height: 64)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityRepresentation { Toggle(item.title, isOn: isTicked) }
        .padding(.trailing, -Column.gap / 2)
    }

    /// In place of the box: a protected drive can be selected, but nothing is done to it.
    private var lock: some View {
        Button(action: unlock) {
            Label("Unprotect", systemImage: "lock.fill")
                .labelStyle(.iconOnly)
                .font(.system(size: 16))
                .frame(width: Column.tick)
                .padding(.leading, Column.margin - Column.listInset)
                .padding(.trailing, Column.gap / 2)
                .frame(height: 64)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(list.protectedUnreadable)
        .help("Unprotect")
        .padding(.trailing, -Column.gap / 2)
    }

    private var main: some View {
        HStack(spacing: Column.gap) {
            if item.isProtected { lock } else { box }
            NameCell(item: item) { list.rename(item, to: $0) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(item.isMounted || item.volume == nil ? 1 : 0.6)
            UsedCell(item: item).frame(width: Column.used, alignment: .leading)
            // With several volumes, format and Spotlight belong to each of them.
            Text(!item.volumeLines.isEmpty ? "" : item.format.isEmpty ? "None" : item.format)
                .foregroundStyle(item.format.isEmpty ? .secondary : .primary)
                .lineLimit(2)
                .frame(width: Column.format, alignment: .leading)
            ConnectionCell(drive: item.drive).frame(width: Column.connection, alignment: .leading)
            ZStack(alignment: .leading) { Color.clear; if item.volumeLines.isEmpty { SpotlightCell(volume: item.volume) } }
                .frame(width: Column.spotlight)
            WriteCell(item: item).frame(width: Column.speed, alignment: .trailing)
            ReadCell(item: item).frame(width: Column.speed, alignment: .trailing)
            // Kept in a stack so the column holds its width when there is nothing to say.
            ZStack(alignment: .leading) { Color.clear; StatusCell(item: item) { list.mount(item) } removeLeftover: { list.removeLeftover(item) } }.frame(width: Column.status)
        }
        .frame(height: 64)
    }
}

// MARK: - Cells

struct NameCell: View {
    let item: DriveItem
    let rename: (String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.fill")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if item.volumeLines.isEmpty {
                    EditableName(name: item.name, canRename: item.isUsable && !item.isWorking, rename: rename)
                        .font(.system(size: 16, weight: .semibold))
                    detail(item.drive.model)
                } else {
                    Text(item.drive.model).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    detail("\(item.volumeLines.count) volumes")
                }
            }
        }
    }

    private func detail(_ words: String) -> some View {
        Text(words)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(item.drive.link?.serial.map { "Serial \($0)" } ?? "")
    }
}

/// A name with a pencil.
struct EditableName: View {
    let name: String
    let canRename: Bool
    let rename: (String) -> Void
    @State private var isTyping = false
    @State private var typed = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isTyping {
            TextField("Name", text: $typed)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 14))
                .focused($isFocused)
                .onSubmit { finish(keeping: true) }
                .onExitCommand { finish(keeping: false) }
                .onChange(of: isFocused) { _, focused in if !focused { finish(keeping: true) } }
        } else {
            HStack(spacing: 6) {
                Text(name.isEmpty ? "No name" : name)
                    .foregroundStyle(name.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                if canRename {
                    Button("Rename", systemImage: "pencil") {
                        typed = name
                        isTyping = true
                        isFocused = true
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .fontWeight(.regular)
                    .help("Rename")
                }
            }
        }
    }

    private func finish(keeping: Bool) {
        guard isTyping else { return }
        isTyping = false
        if keeping { rename(typed) }
    }
}

/// One volume of a drive that has several, in the same columns as the drive.
struct VolumeLine: View {
    let item: DriveItem
    let volume: Volume
    let rename: (String) -> Void
    let mount: () -> Void

    private var isMounted: Bool { volume.mountPoint != nil }
    /// The one the toolbar works on.
    private var isMain: Bool { volume.id == item.volume?.id }

    var body: some View {
        HStack(spacing: Column.gap) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                EditableName(name: isMain ? item.name : volume.name, canRename: isMain && item.isUsable && !item.isWorking,
                             rename: rename)
                    .fontWeight(.medium)
            }
            .padding(.leading, Column.margin - Column.listInset + Column.tick + Column.gap + 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(used).monospacedDigit().lineLimit(1).frame(width: Column.used, alignment: .leading)
            Text(volume.format).lineLimit(1).frame(width: Column.format, alignment: .leading)
            Color.clear.frame(width: Column.connection)
            ZStack(alignment: .leading) { Color.clear; SpotlightCell(volume: volume) }.frame(width: Column.spotlight)
            Color.clear.frame(width: Column.speed)
            Color.clear.frame(width: Column.speed)
            ZStack(alignment: .leading) { Color.clear; status }.frame(width: Column.status)
        }
        .foregroundStyle(isMounted ? .primary : .secondary)
        .frame(height: 30)
    }

    private var used: String {
        let size = byteText(volume.size)
        guard isMounted else { return size }
        guard let bytes = volume.usedBytes else { return "Unreadable, \(size)" }
        if bytes > 100_000_000 { return "\(byteText(bytes)) of \(size)" }
        return volume.isDenied ? "Unreadable, \(size)" : "Empty, \(size)"
    }

    @ViewBuilder private var status: some View {
        if volume.isDenied {
            Label("No access", systemImage: "hand.raised.fill").foregroundStyle(Signal(.warning))
        } else if isMounted {
            Label("Mounted", systemImage: "checkmark").foregroundStyle(.secondary)
        } else if item.isMounting, item.mountingVolume == nil || item.mountingVolume == volume.id {
            Text("Mounting").foregroundStyle(.secondary)
        } else if item.isMounted, !item.isProtected {
            Button("Mount", action: mount).controlSize(.small).disabled(item.isBusy)
        } else {
            Text("Not mounted").foregroundStyle(.secondary)
        }
    }
}

struct UsedCell: View {
    let item: DriveItem

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(words)
                .fontWeight(item.hasFiles ? .semibold : .regular)
                .monospacedDigit()
                .lineLimit(1)
            if item.isMounted {
                Capsule().fill(.quaternary)
                    .overlay(alignment: .leading) {
                        GeometryReader { space in
                            Capsule().fill(.primary).frame(width: max(space.size.width * item.fullness, 2))
                        }
                    }
                    .frame(height: 5)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Never "Empty" unless all of the drive was seen.
    private var words: String {
        let size = byteText(item.drive.size)
        if item.hasFiles { return "\(byteText(item.usedBytes)) of \(size)" }
        if item.isEmpty { return "Empty, \(size)" }
        return item.isMounted ? "Unreadable, \(size)" : size
    }
}

struct ConnectionCell: View {
    let drive: Drive

    var body: some View {
        let parts = drive.connection.components(separatedBy: ", ")
        HStack(spacing: 8) {
            Image(systemName: drive.isSlowLink ? "tortoise.fill" : drive.link?.thunderbolt == true ? "bolt.fill" : "cable.connector")
                .foregroundStyle(drive.isSlowLink ? AnyShapeStyle(Signal(.warning)) : AnyShapeStyle(.secondary))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(parts[0])
                if parts.count > 1 { Text(parts[1]).font(.system(size: 12)).opacity(0.75) }
            }
            .foregroundStyle(Signal(drive.isSlowLink ? .warning : .primary))
        }
        .fontWeight(drive.isSlowLink ? .semibold : .regular)
        .accessibilityElement(children: .combine)
    }
}

struct SpotlightCell: View {
    let volume: Volume?

    var body: some View {
        if volume?.spotlightIsOff == true {
            Label("Off", systemImage: "checkmark").foregroundStyle(Signal(.good))
        } else if volume?.isDenied != true, volume?.spotlightOff == false || volume?.fileLogOff == false {
            Text("On")
        } else {
            Text("–").foregroundStyle(.tertiary).accessibilityLabel("Unknown")
        }
    }
}

struct WriteCell: View {
    let item: DriveItem

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            SpeedNumber(value: item.trace.map { $0.isReading ? $0.write.average : $0.now } ?? item.speed?.writeMBps,
                        isLive: item.trace?.isReading == false && item.trace?.now != nil)
            if item.trace == nil, let drop = item.speed?.slowdown {
                Label("\(Int(drop.toMBps.rounded()))", systemImage: "arrow.down")
                    .font(.system(size: 12, weight: .semibold))
                    .labelStyle(TightLabel())
                    .foregroundStyle(Signal(.warning))
                    .help("Drops to \(Int(drop.toMBps.rounded())) MB/s after \(byteText(drop.afterBytes))")
            }
        }
    }
}

struct ReadCell: View {
    let item: DriveItem

    var body: some View {
        SpeedNumber(value: item.trace.map { $0.isReading ? $0.now : nil } ?? item.speed?.readMBps,
                    isLive: item.trace?.isReading == true)
    }
}

struct SpeedNumber: View {
    let value: Double?
    let isLive: Bool

    var body: some View {
        if let value {
            Text("\(Int(value.rounded()))")
                .font(.system(size: 18, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Signal(isLive ? .accentColor : .primary))
        } else {
            Text("–").foregroundStyle(.tertiary).accessibilityLabel("Not tested")
        }
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) { configuration.icon; configuration.title }
    }
}

struct StatusCell: View {
    let item: DriveItem
    let mount: () -> Void
    let removeLeftover: () -> Void
    private static let accessSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        if item.isProtected {
            Label(item.trouble?.title ?? "Protected", systemImage: "lock.fill")
                .fontWeight(.semibold)
                .foregroundStyle(Color.primary)
                .help(item.trouble?.detail ?? "")
        } else if item.isMounting, item.mountingVolume == nil {
            Label("Mounting", systemImage: "externaldrive").foregroundStyle(.secondary)
        } else if item.isEjecting {
            Label("Ejecting", systemImage: "eject.fill").foregroundStyle(.secondary)
        } else if case .working(let step) = item.stage {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(words(for: step)).fontWeight(.medium)
                        Spacer(minLength: 4)
                        if let left = item.trace?.secondsLeft, left > 5 {
                            Text(timeText(left)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .lineLimit(1)
                    if step != .waitingForSpeedTest {
                        ProgressView(value: item.progress).progressViewStyle(.linear).controlSize(.small)
                            .tint(prominence == .increased ? .white : .accentColor)
                    }
                }
                if item.canStop {
                    Button("Stop", systemImage: "xmark.circle.fill") { item.work?.cancel() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Stop")
                }
            }
        } else if item.canMount, !item.isMounted {
            VStack(alignment: .leading, spacing: 5) {
                if let trouble = item.trouble {
                    message(trouble.title, "xmark.octagon.fill", .red).help(trouble.detail)
                } else {
                    Text("Not mounted").foregroundStyle(.secondary)
                }
                Button("Mount", action: mount).controlSize(.small)
            }
        } else if item.isDenied {
            VStack(alignment: .leading, spacing: 5) {
                if item.trouble == nil, item.stage == .resting {
                    message("No access", "hand.raised.fill", .warning)
                } else {
                    outcome.lineLimit(1)
                }
                Button("Allow Access") { NSWorkspace.shared.open(Self.accessSettings) }.controlSize(.small)
                    .help("Opens Privacy & Security, Files & Folders")
            }
        } else if item.isRemovingLeftover {
            Label("Removing", systemImage: "trash").foregroundStyle(.secondary)
        } else if let bytes = item.leftoverBytes {
            VStack(alignment: .leading, spacing: 5) {
                if item.trouble == nil, item.stage == .resting {
                    Text("\(byteText(bytes)) test file").foregroundStyle(.secondary)
                } else {
                    outcome.lineLimit(1)
                }
                Button("Remove Test File", action: removeLeftover).controlSize(.small)
                    .help("Left by an interrupted speed test, \(byteText(bytes))")
            }
        } else {
            outcome
        }
    }

    /// How the last job ended.
    @ViewBuilder private var outcome: some View {
        if let trouble = item.trouble {
            message(trouble.title, "xmark.octagon.fill", .red).help(trouble.detail)
        } else if case .done(let what, let warnings) = item.stage {
            if let warning = warnings.first {
                message(warning, "exclamationmark.triangle.fill", .warning).help(warnings.joined(separator: "\n"))
            } else {
                message(what, "checkmark.circle.fill", .good)
            }
        }
    }

    private func message(_ words: String, _ symbol: String, _ colour: Color) -> some View {
        Label(words, systemImage: symbol)
            .fontWeight(.semibold)
            .foregroundStyle(Signal(colour))
            .lineLimit(2)
    }

    private func words(for step: PrepStep) -> String {
        switch step {
        case .checking: "Starting"
        case .erasing: "Erasing"
        case .renaming: "Renaming"
        case .tuning: "Spotlight off"
        case .folders: "Folders"
        case .verifying: "Checking"
        case .waitingForSpeedTest: "Waiting"
        case .writing: "Writing"
        case .reading: "Reading"
        }
    }
}

// MARK: -

private extension [SpeedTrace.Point] {
    var average: Double? { isEmpty ? nil : map(\.speed).reduce(0, +) / Double(count) }
}

/// A colour that carries meaning. On the blue of a selected row it turns white so it can still be read;
/// the icon and words next to it say the same thing.
struct Signal: ShapeStyle {
    let colour: Color
    init(_ colour: Color) { self.colour = colour }

    func resolve(in environment: EnvironmentValues) -> Color {
        environment.backgroundProminence == .increased ? .white : colour
    }
}

extension Color {
    static let warning = Color(light: Color(red: 0.72, green: 0.36, blue: 0), dark: Color(red: 1, green: 0.68, blue: 0.25))
    static let good = Color(light: Color(red: 0.08, green: 0.50, blue: 0.20), dark: Color(red: 0.32, green: 0.85, blue: 0.45))

    init(light: Color, dark: Color) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

/// "12 sec", "4 min", "1 hr, 20 min"
func timeText(_ seconds: Double) -> String {
    let unit: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.hours, .minutes]
    return Duration.seconds(seconds.rounded()).formatted(.units(allowed: unit, width: .abbreviated))
}
