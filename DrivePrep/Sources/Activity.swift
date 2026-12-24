import CoreTransferable
import Foundation
import Observation
import PrepKit
import UniformTypeIdentifiers

/// One thing the app did to a drive, and how it ended.
struct Activity: Codable, Identifiable, Equatable {
    enum Outcome: String, Codable { case good, warning, bad, stopped }

    var id = UUID()
    var date = Date()
    var drive: String
    /// The names it had before, when the job changed them.
    var was: String?
    var model: String
    var size: Int64
    var serial: String?
    var job: String
    var result: String
    var outcome: Outcome
    /// Why it failed, in one line.
    var reason: String?
    /// What Copy Details gives.
    var report: String?
    var writeMBps: Double?
    var readMBps: Double?
    var slowedToMBps: Double?

    var driveWords: String {
        let end = serial.flatMap { $0.isEmpty ? nil : " …" + $0.suffix(4) } ?? ""
        return model + end + (was.map { ", was " + $0 } ?? "")
    }

    func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty || [drive, was, model, serial, job, result, reason].contains { $0?.localizedStandardContains(search) == true }
    }
}

/// Everything the app did, newest first. Kept on this Mac, one line of JSON each.
/// Lines are only ever added, so nothing that is already there can be lost, readable or not.
@MainActor @Observable
final class ActivityLog {
    private(set) var entries: [Activity] = []
    private(set) var cannotRead = false
    private(set) var cannotSave = false
    @ObservationIgnored private let file: URL?   // nil: the demo, which saves nothing

    static var standardFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("DrivePrep/activity.jsonl")
    }

    init(file: URL?) {
        self.file = file
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        guard let data = try? Data(contentsOf: file) else { cannotRead = true; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let lines = data.split(separator: UInt8(ascii: "\n"))
        entries = lines.compactMap { try? decoder.decode(Activity.self, from: $0) }.reversed()
        cannotRead = entries.count < lines.count
    }

    func add(_ entry: Activity) {
        entries.insert(entry, at: 0)
        guard let file else { return }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let line = try encoder.encode(entry) + Data("\n".utf8)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Opened for adding only. The file is made here if there is none.
            let descriptor = open(file.path, O_RDWR | O_APPEND | O_CREAT, 0o600)
            guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            let end = try handle.seekToEnd()
            var cutOff = false   // a crash in the middle of a line: start on a new one
            if end > 0 {
                try handle.seek(toOffset: end - 1)
                cutOff = try handle.read(upToCount: 1) != Data("\n".utf8)
            }
            try handle.write(contentsOf: (cutOff ? Data("\n".utf8) : Data()) + line)
            cannotSave = false
        } catch {
            cannotSave = true
        }
    }
}

/// The list as a spreadsheet.
struct ActivityTable: Transferable {
    let entries: [Activity]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
    }

    /// Starts with the mark that makes Excel read Hebrew and other letters correctly.
    var text: String {
        let titles = ["Date", "Drive", "Was", "Model", "Size (GB)", "Serial", "Job", "Result", "Reason", "Write MB/s", "Read MB/s", "Slowed to MB/s"]
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let rows = entries.map { entry in
            [day.string(from: entry.date),
             entry.drive, entry.was ?? "", entry.model, String(entry.size / 1_000_000_000), entry.serial ?? "", entry.job, entry.result,
             entry.reason ?? "", number(entry.writeMBps), number(entry.readMBps), number(entry.slowedToMBps)]
        }
        return "\u{FEFF}" + ([titles] + rows).map { $0.map(Self.cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    private func number(_ value: Double?) -> String { value.map { String(Int($0.rounded())) } ?? "" }

    private static func cell(_ text: String) -> String {
        guard text.contains(where: { "\",".contains($0) || $0.isNewline }) else { return text }
        return "\"" + text.replacing("\"", with: "\"\"") + "\""
    }
}
