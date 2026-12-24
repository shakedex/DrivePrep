import SwiftUI
import UniformTypeIdentifiers

/// The Activity window: every job, newest first, and the full error of the selected one.
struct ActivityView: View {
    let log: ActivityLog
    static let windowID = "activity"
    @State private var search = ""
    @State private var selected: Activity.ID?
    @State private var isExporting = false

    private var shown: [Activity] { log.entries.filter { $0.matches(search) } }

    var body: some View {
        let shown = shown
        VStack(spacing: 0) {
            table(shown)
            if let report = shown.first(where: { $0.id == selected })?.report {
                Divider()
                ReportPane(report: report)
            }
        }
        .searchable(text: $search, prompt: "Name, serial or job")
        .navigationSubtitle(log.cannotRead ? "Some entries can’t be read" : log.cannotSave ? "Not being saved" : "")
        .toolbar {
            Button("Export", systemImage: "square.and.arrow.up") { isExporting = true }
                .labelStyle(.titleAndIcon)
                .help("Saves the jobs shown here as a spreadsheet")
                .disabled(shown.isEmpty)
        }
        .fileExporter(isPresented: $isExporting, item: ActivityTable(entries: shown),
                      contentTypes: [.commaSeparatedText], defaultFilename: "DrivePrep Activity") { result in
            if case .failure(let error) = result { NSAlert(error: error).runModal() }
        }
    }

    private func table(_ shown: [Activity]) -> some View {
        Table(shown, selection: $selected) {
            TableColumn("When") { entry in
                Text(entry.date, format: .dateTime.day().month(.abbreviated).hour().minute()).monospacedDigit()
                    .help(entry.date.formatted(date: .complete, time: .standard))
            }
            .width(min: 110, ideal: 120)
            TableColumn("Drive") { entry in
                TwoLines(first: entry.drive, second: entry.driveWords, isStrong: true)
                    .help(entry.serial.map { "Serial \($0)" } ?? "")
            }
            .width(min: 190, ideal: 250)
            TableColumn("Job", value: \.job).width(min: 120, ideal: 136)
            TableColumn("Result") { ResultCell(entry: $0) }.width(min: 150, ideal: 180)
            TableColumn("Write MB/s") { SpeedCell(value: $0.writeMBps) }.width(76).alignment(.trailing)
            TableColumn("Read MB/s") { SpeedCell(value: $0.readMBps) }.width(76).alignment(.trailing)
        }
        .contextMenu(forSelectionType: Activity.ID.self) { ids in
            if let report = shown.first(where: { ids.contains($0.id) })?.report {
                Button("Copy Details", systemImage: "doc.on.doc") { copy(report) }
            }
        }
        .overlay {
            if log.entries.isEmpty {
                ContentUnavailableView("No activity", systemImage: "clock")
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }
}

private struct TwoLines: View {
    let first: String
    let second: String
    let isStrong: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(first).fontWeight(isStrong ? .semibold : .regular)
            if !second.isEmpty { Text(second).font(.callout).foregroundStyle(Signal(.detail)) }
        }
        .lineLimit(1)
        .padding(.vertical, 3)
    }
}

private struct ResultCell: View {
    let entry: Activity

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(Signal(colour)).frame(width: 16).accessibilityHidden(true)
            TwoLines(first: entry.result, second: entry.reason ?? "", isStrong: false)
        }
        .help(entry.reason ?? "")
    }

    private var symbol: String {
        switch entry.outcome {
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .bad: "xmark.octagon.fill"
        case .stopped: "stop.circle"
        }
    }
    private var colour: Color {
        switch entry.outcome {
        case .good: .good
        case .warning: .warning
        case .bad: .bad
        case .stopped: .detail
        }
    }
}

private struct SpeedCell: View {
    let value: Double?

    var body: some View {
        if let value { Text("\(Int(value.rounded()))").monospacedDigit() }
    }
}

private struct ReportPane: View {
    let report: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ScrollView {
                Text(report)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Copy Details", systemImage: "doc.on.doc") { copy(report) }
        }
        .padding(16)
        .frame(height: 184)
    }
}

@MainActor func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
