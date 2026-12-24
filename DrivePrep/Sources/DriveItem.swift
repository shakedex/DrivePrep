import Foundation
import Observation
import PrepKit

struct Trouble: Equatable {
    var title: String
    var detail: String
    /// The failed command and everything it said.
    var log = ""

    init(_ title: String) {
        self.title = title
        detail = ""
    }

    init(_ title: String, _ error: Error) {
        self.title = title
        log = (error as? PrepError)?.log ?? ""
        // "Error: -69877: Couldn't open device" reads better without the number.
        detail = error.localizedDescription.replacing(#/^Error: -?\d+: /#, with: "")
    }
}

/// One plugged-in drive and what is happening to it.
@MainActor @Observable
final class DriveItem: Identifiable {
    enum Stage: Equatable {
        case resting
        case working(PrepStep)
        case done(String, warnings: [String])
    }

    let id = UUID()
    var drive: Drive
    /// The name on its way to the drive.
    var draft: String?
    var stage = Stage.resting
    var trouble: Trouble?
    var speed: SpeedResult?
    /// The speed test as it happens.
    var trace: SpeedTrace?
    /// On the list of drives never to touch.
    var isProtected = false
    var isEjecting = false
    var isMounting = false
    var isRemovingLeftover = false
    /// The one being mounted, when it isn't the whole drive.
    var mountingVolume: Volume.ID?
    var renaming: Task<Void, Never>?
    @ObservationIgnored var work: Task<Void, Never>?

    init(_ drive: Drive) { self.drive = drive }

    /// Volumes that all changed mean another drive, or one formatted elsewhere: a new line, not selected.
    /// Unless the format is ours.
    func isSame(as other: Drive) -> Bool {
        guard drive.isSameDevice(as: other) else { return false }
        return isWorking || drive.uuids.isEmpty || other.uuids.isEmpty || !drive.uuids.isDisjoint(with: other.uuids)
    }

    var volume: Volume? { drive.mainVolume }
    var volumeName: String { volume?.name ?? "" }
    var isMounted: Bool { drive.isMounted }
    /// Something on it could be mounted and isn't.
    var canMount: Bool { drive.mountableVolumes.contains { $0.mountPoint == nil } }
    /// Every volume, when there is more than one. Mounted or not, each keeps its own line.
    var volumeLines: [Volume] { drive.mountableVolumes.count > 1 ? drive.mountableVolumes : [] }
    /// Mounted, writable and not protected, so it can be worked on as it is.
    var isUsable: Bool { !isProtected && isMounted && volume?.writable == true && !isDenied }
    /// macOS doesn't let the app look inside.
    var isDenied: Bool { drive.volumes.contains(where: \.isDenied) }
    /// What an interrupted speed test left on it.
    var leftoverBytes: Int64? {
        let sizes = drive.volumes.compactMap(\.leftoverBytes)
        return sizes.isEmpty ? nil : sizes.reduce(0, +)
    }
    var name: String { draft ?? volumeName }
    var title: String { name.isEmpty ? drive.model : name }
    /// An erase takes the whole drive, so one volume's name would say too little.
    var eraseTitle: String { volumeLines.isEmpty ? title : drive.model }
    /// The end of the serial number, while another drive of the same model and size is connected.
    var mark: String?
    var modelWords: String { mark.map { "\(drive.model) …\($0)" } ?? drive.model }

    var format: String {
        volume?.format ?? ""
    }

    var usedBytes: Int64 { drive.usedBytes }
    var hasFiles: Bool { usedBytes > Drive.emptyLimit }
    /// Some of it gave no answer or isn't mounted, so there may be more on it.
    var hasUnread: Bool { !drive.isFullyRead || drive.volumes.contains { $0.usedBytes == nil } }
    /// Only when every part of the drive could be looked at.
    var isEmpty: Bool { !drive.volumes.isEmpty && !isDenied && !hasUnread && !hasFiles }
    var fullness: Double { min(Double(usedBytes) / Double(max(drive.size, 1)), 1) }

    /// Other volumes on the same drive. An erase takes them all.
    var otherVolumes: [String] {
        drive.mountableVolumes.filter { $0.id != volume?.id }
            .map { $0.name.isEmpty ? "Untitled" : $0.name }
    }
    var spotlightIsOff: Bool { volume?.spotlightIsOff == true }

    var isWorking: Bool {
        if case .working = stage { return true }
        return false
    }

    /// Quitting now would cut something short.
    var isUnfinished: Bool { isBusy || renaming != nil }
    var isBusy: Bool { isWorking || isEjecting || isMounting || isRemovingLeftover }

    /// An erase can't be interrupted; a speed test can.
    var canStop: Bool {
        switch stage {
        case .working(.waitingForSpeedTest), .working(.writing), .working(.reading): true
        default: false
        }
    }

    /// How far a speed test is, writing and reading together.
    var progress: Double? {
        switch stage {
        case .working(.writing(let fraction)): fraction / 2
        case .working(.reading(let fraction)): 0.5 + fraction / 2
        default: nil
        }
    }

    func finish(_ end: Stage) {
        stage = end
        work = nil
    }

    func advance(to step: PrepStep, at time: Date) {
        guard isWorking else { return }
        // The engine reports its own start of a test; the drive may still be waiting its turn here.
        if trace != nil, step == .checking { return }
        switch step {
        case .writing(let fraction): trace?.add(fraction, at: time, reading: false)
        case .reading(let fraction): trace?.add(fraction, at: time, reading: true)
        default: break
        }
        stage = .working(step)
    }
}

extension DriveItem {
    /// Never "Empty" unless all of the drive was seen.
    var usedWords: String {
        let size = byteText(drive.size)
        // With several volumes, each unread one says so on its own line.
        if hasFiles { return hasUnread && volumeLines.isEmpty ? "\(byteText(usedBytes)) + unread" : "\(byteText(usedBytes)) of \(size)" }
        if isEmpty { return "Empty, \(size)" }
        return drive.volumes.isEmpty && drive.isFullyRead ? "No volumes, \(size)" : "Unread, \(size)"
    }

    /// The Status column in words.
    var statusWords: String? {
        if isProtected { return trouble?.title ?? "Protected" }
        if isMounting { return "Mounting" }
        if isEjecting { return "Ejecting" }
        if isRemovingLeftover { return "Removing" }
        if case .working(let step) = stage { return step.words }
        if let trouble { return trouble.title }
        if canMount, !isMounted { return "Not mounted" }
        if case .done(let what, let warnings) = stage { return warnings.first ?? what }
        if isDenied { return "No access" }
        return leftoverBytes.map { "\(byteText($0)) test file" }
    }

    /// The row as VoiceOver reads it.
    var spoken: String {
        [name.isEmpty ? "No name" : name, modelWords, usedWords, drive.connection, statusWords]
            .compactMap(\.self).joined(separator: ", ")
    }

    var report: String? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return report(app: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
                      system: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
    }

    /// What went wrong, for sending to someone. Nil when nothing did. No serial number and no IDs.
    func report(app: String, system: String) -> String? {
        var what: [String] = []
        var log = ""
        if let trouble {
            what = [trouble.title, trouble.detail]
            log = trouble.log
        } else if case .done(_, let warnings) = stage {
            what = warnings
        }
        what.removeAll(where: \.isEmpty)
        if what.isEmpty { return nil }
        var text = """
            DrivePrep \(app), macOS \(system)
            \(drive.model), \(byteText(drive.size)), \(format.isEmpty ? "no format" : format), \(drive.connection)
            \(what.joined(separator: "\n"))
            """

        if !log.isEmpty { text += "\n\n" + log }
        if let serial = drive.link?.serial, !serial.isEmpty { text = text.replacing(serial, with: "…") }
        return text.replacing(#/[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}/#, with: "…")
    }
}

extension PrepStep {
    var words: String {
        switch self {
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

extension Volume {
    var format: String { DiskFormat.allCases.first { $0.matches(filesystem: filesystem) }?.label ?? filesystem }
    var spotlightIsOff: Bool { spotlightOff == true && fileLogOff == true }
}

extension Drive {
    /// Never true for a different drive that happens to land on the same port.
    func isSameDevice(as other: Drive) -> Bool {
        id == other.id && size == other.size && model == other.model
            && mediaName == other.mediaName && link?.serial == other.link?.serial
    }
}

/// Speed along the test file while it is being written and read back.
struct SpeedTrace: Equatable {
    struct Point: Equatable {
        var fraction: Double
        var speed: Double   // MB/s
    }

    let bytes: Int64
    private(set) var write: [Point] = []
    private(set) var read: [Point] = []
    private(set) var isReading = false
    private var marks: [(fraction: Double, time: Date)] = []

    init(bytes: Int64) { self.bytes = bytes }

    static func == (a: SpeedTrace, b: SpeedTrace) -> Bool {
        a.write == b.write && a.read == b.read && a.isReading == b.isReading
    }

    mutating func add(_ fraction: Double, at time: Date, reading: Bool) {
        if reading != isReading { isReading = reading; marks = []; now = nil }
        if let last = marks.last, fraction <= last.fraction { return }
        marks.append((fraction, time))
        guard marks.count > 1 else { return }
        // Averaged over the last few steps, so the number can be read.
        let from = marks[max(0, marks.count - 5)]
        let seconds = time.timeIntervalSince(from.time)
        guard seconds > 0 else { return }
        let point = Point(fraction: fraction, speed: (fraction - from.fraction) * Double(bytes) / 1_000_000 / seconds)
        if reading { read.append(point) } else { write.append(point) }
        if now == nil || time.timeIntervalSince(nowChanged) > 0.4 { now = point.speed; nowChanged = time }
    }

    /// The speed to show. Changes a few times a second, slowly enough to read.
    private(set) var now: Double?
    private var nowChanged = Date.distantPast

    /// Time left in this pass.
    var secondsLeft: Double? {
        guard let first = marks.first, let last = marks.last, last.fraction - first.fraction > 0.03 else { return nil }
        return last.time.timeIntervalSince(first.time) / (last.fraction - first.fraction) * (1 - last.fraction)
    }
}

func byteText(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
}
