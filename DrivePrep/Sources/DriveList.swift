import AppKit
import Foundation
import Observation
import PrepKit
import SwiftUI
import UserNotifications

/// The drives plugged in right now.
@MainActor @Observable
final class DriveList {
    let backend: Backend
    let isDemo: Bool
    var drives: [DriveItem] = []
    /// The drives the toolbar acts on. Only the person ticks a drive, never the app.
    var ticked: Set<DriveItem.ID> = []
    /// The list of protected drives is there but can't be read, so every drive counts as protected.
    var protectedUnreadable = false
    var cannotRead = false
    /// What is open in the window. Here, so that the toolbar and the menu bar can both open it.
    var isFormatting = false
    var isAddingFolders = false
    var unlocking: DriveItem?
    /// The first answer is in. Before that, "No drives" would only be a guess.
    private(set) var hasLooked = false
    var recipe: Recipe { didSet { if recipe != oldValue { saveRecipe() } } }
    /// What this Mac can create. Asked each time the Format sheet opens, as a driver can come and go.
    private(set) var formats = DiskFormat.builtIn
    var folders: [Folder] { didSet { if folders != oldValue { saveFoldersSoon() } } }
    var foldersCannotBeSaved = false
    let activity: ActivityLog
    @ObservationIgnored private let shelf: TemplateStore?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var watcher: DriveWatcher?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var savingFolders: Task<Void, Never>?
    @ObservationIgnored private var askedToNotify = false
    @ObservationIgnored private var currentLook: Task<Void, Never>?
    /// Held while a drive is being worked on, so the Mac doesn't go to sleep in the middle.
    @ObservationIgnored private var awake: NSObjectProtocol?
    /// Free space when the drives were last read. A difference means files came or went.
    @ObservationIgnored private var seenFree: [Volume.ID: Int64] = [:]
    var keepsMacAwake: Bool { awake != nil }
    /// Speed tests run one at a time so they don't slow each other down.
    private var testLine: [DriveItem.ID] = []

    static func standard() -> DriveList {
        if ProcessInfo.processInfo.environment["DRIVEPREP_DEMO"] == "1" { return DriveList(demo: DemoBackend()) }
        return DriveList(backend: LiveBackend(), shelf: TemplateStore(file: TemplateStore.standardFile), defaults: .standard)
    }

    /// Made-up drives. Reads and saves nothing.
    init(demo: Backend) {
        backend = demo
        activity = ActivityLog(file: nil)
        isDemo = true
        shelf = nil
        defaults = nil
        recipe = Recipe()
        folders = Folder.parse(TemplateStore.starter[0].text)
        looking = Task { [weak self] in   // made-up drives set off no events, so keep looking
            while !Task.isCancelled, let self {
                await self.look()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private init(backend: Backend, shelf: TemplateStore, defaults: UserDefaults) {
        self.backend = backend
        activity = ActivityLog(file: ActivityLog.standardFile)
        self.shelf = shelf
        self.defaults = defaults
        isDemo = false
        recipe = defaults.data(forKey: "recipe").flatMap { try? JSONDecoder().decode(Recipe.self, from: $0) } ?? Recipe()
        folders = Folder.parse(shelf.load().first?.text ?? "")
        foldersCannotBeSaved = shelf.unreadable
        watcher = DriveWatcher { [weak self] in
            Task { @MainActor in self?.lookSoon() }
        }
        lookSoon()
        Task { [weak self] in
            while let self {
                await self.lookIfFilesMoved()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    // MARK: Which drives are here

    func lookSoon() {
        looking?.cancel()
        looking = Task {
            try? await Task.sleep(for: .milliseconds(400))   // plugging in sets off a burst of events
            if Task.isCancelled { return }
            await look()
        }
    }

    /// Looks again. One at a time and in order, so an old answer never lands on top of a new one.
    func look() async {
        let previous = currentLook
        let mine = Task {
            await previous?.value
            await lookNow()
        }
        currentLook = mine
        await mine.value
    }

    func findFormats() async {
        formats = await backend.formats()
        if !formats.contains(recipe.format) { recipe.format = .exfat }
    }

    /// macOS says nothing while files are copied, so the free space is watched instead.
    func lookIfFilesMoved() async {
        let resting = drives.filter { !$0.isBusy }.map(\.drive)   // a speed test fills the drive by itself
        let free = await backend.freeSpace(on: resting)
        if free.contains(where: { id, bytes in abs(bytes - (seenFree[id] ?? bytes)) > 10_000_000 }) { await look() }
    }

    private func lookNow() async {
        // Free space from before the reading, so a file that lands in between is noticed next time.
        let before = await backend.freeSpace(on: drives.map(\.drive))
        let found = await backend.drives()
        seenFree = await backend.freeSpace(on: found ?? []).merging(before) { $1 }
        cannotRead = found == nil
        hasLooked = true
        var rest = found ?? []
        var next: [DriveItem] = []
        for item in drives {
            if let index = rest.firstIndex(where: { item.isSame(as: $0) }) {
                item.drive = rest.remove(at: index)
                next.append(item)
            } else if item.isWorking {
                // Mid-erase a drive can drop out of the list for a moment. It is still being worked on.
                rest.removeAll { $0.id == item.drive.id }
                next.append(item)
            }
        }
        next += rest.map(DriveItem.init)
        markProtected(next)
        markTwins(next)
        for item in next where item.hasFiles {
            // Ready means ready for footage. With files on it, it no longer is.
            if case .done(Self.ready, _) = item.stage { item.stage = .resting }
        }
        if next.map(\.id) != drives.map(\.id) { drives = next }
        ticked.formIntersection(next.map(\.id))
    }

    /// Two of the same model and size are told apart by the end of the serial number, as short as will do.
    private func markTwins(_ items: [DriveItem]) {
        for item in items {
            let serials = items.filter { $0.drive.model == item.drive.model && $0.drive.size == item.drive.size }
                .map { $0.drive.link?.serial ?? "" }
            let own = item.drive.link?.serial ?? ""
            item.mark = serials.count < 2 || own.isEmpty ? nil : (4...max(4, own.count)).lazy
                .map { String(own.suffix($0)) }
                .first { end in serials.filter { $0.hasSuffix(end) }.count == 1 }
        }
    }

    // MARK: Protected drives

    private func markProtected(_ items: [DriveItem]) {
        let now = backend.protected.now()
        protectedUnreadable = now.isUnreadable
        for item in items { item.isProtected = now.covers(item.drive) }
    }

    /// From here on the app does nothing at all to the ticked drives.
    func protect() {
        for item in free {
            item.trouble = nil
            do {
                try backend.protected.protect(item.drive)
                ticked.remove(item.id)
            } catch {
                item.trouble = Trouble("Couldn’t protect", error)
            }
            record("Protect", on: item, done: "Protected")
        }
        markProtected(drives)
    }

    func unprotect(_ item: DriveItem) {
        item.trouble = nil
        do {
            try backend.protected.unprotect(item.drive)
        } catch {
            item.trouble = Trouble("Still protected", error)
        }
        record("Unprotect", on: item, done: "Unprotected")
        markProtected(drives)
    }

    var protectedFile: URL { backend.protected.file }
    /// Those the app may work on.
    var open: [DriveItem] { drives.filter { !$0.isProtected } }

    /// The ticked drives, top to bottom.
    var targets: [DriveItem] { drives.filter { ticked.contains($0.id) } }
    /// Ticked, not protected and not already doing something. Every action starts from these.
    var free: [DriveItem] { targets.filter { !$0.isProtected && !$0.isBusy } }
    var ejectable: [DriveItem] { free.filter(\.isMounted) }
    var mountable: [DriveItem] { free.filter(\.canMount) }
    /// The one ticked drive, when it is a protected one that can be let go.
    var unlockable: DriveItem? {
        protectedUnreadable || targets.count != 1 ? nil : targets.first(where: \.isProtected)
    }
    /// Those whose volume can be worked on without formatting.
    var usable: [DriveItem] { free.filter(\.isUsable) }

    // MARK: Names

    func rename(_ item: DriveItem, to typed: String) {
        let name = typed.trimmingCharacters(in: .whitespaces)
        guard item.isUsable, !item.isWorking, !name.isEmpty, name != item.volumeName else { return }
        item.trouble = nil
        let current = DiskFormat.allCases.first { $0.label == item.format }
        if let problem = Self.problem(with: name, format: current) {
            item.trouble = Trouble(problem)
            return
        }
        item.draft = name
        let order = PrepOptions(format: nil, name: name, tune: false, folders: [], speedTestBytes: nil)
        let drive = item.drive
        let previous = item.renaming
        item.renaming = Task {
            await previous?.value
            do {
                _ = try await backend.prepare(drive, options: order) { _ in }
            } catch {
                item.trouble = Trouble("Couldn’t rename", error)
            }
            await look()
            item.draft = nil
            record("Rename", on: item, before: drive, done: "Renamed")
            item.renaming = nil
        }
    }

    /// What is wrong with a name, in a few words.
    static func problem(with name: String, format: DiskFormat?) -> String? {
        if name.isEmpty { return "Needs a name" }
        return VolumeName.problem(name, format: format)
    }

    /// Continues from the first name: PROD_01 gives PROD_02, PROD_03. A name without a number gets one.
    static func numbered(from first: String, count: Int) -> [String] {
        let name = first.trimmingCharacters(in: .whitespaces)
        let digits = String(name.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        let stem = digits.isEmpty ? name + "_" : String(name.dropLast(digits.count))
        guard let start = digits.isEmpty ? 1 : Int(digits), start < Int.max - count else {
            return Array(repeating: name, count: count)
        }
        let width = max(digits.count, digits.isEmpty ? 2 : 1)
        return (0..<count).map { index in
            let number = String(start + index)
            return stem + String(repeating: "0", count: max(0, width - number.count)) + number
        }
    }

    // MARK: Work on the ticked drives

    static let ready = "Ready"

    var folderPaths: [String] { FolderTree.paths(from: Folder.text(folders)) }

    /// Erases one drive. Only the red button in the format sheet calls this.
    func erase(_ item: DriveItem, name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard open.contains(where: { $0 === item }), !item.isBusy, formats.contains(recipe.format),
              Self.problem(with: name, format: recipe.format) == nil else { return }
        item.draft = name
        run(item, PrepOptions(format: recipe.format, name: name, tune: recipe.stopsSpotlight,
                              folders: recipe.addsFolders ? folderPaths : [], speedTestBytes: nil), done: Self.ready)
        ticked.remove(item.id)   // so the next format doesn't take it along
    }

    func turnOffSpotlight() {
        for item in usable {
            run(item, PrepOptions(format: nil, name: nil, tune: true, folders: [], speedTestBytes: nil), done: "Spotlight off")
        }
    }

    func addFolders() {
        let paths = folderPaths
        guard !paths.isEmpty else { return }
        for item in usable {
            run(item, PrepOptions(format: nil, name: nil, tune: false, folders: paths, speedTestBytes: nil), done: "Folders added")
        }
    }

    private func run(_ item: DriveItem, _ order: PrepOptions, done: String) {
        let drive = item.drive
        let job = order.format.map { "Format, \($0.label)" } ?? (order.tune ? "Spotlight Off" : "Folders")
        begin(item)
        item.work = Task {
            await item.renaming?.value
            do {
                let result = try await backend.prepare(drive, options: order, progress: reporter(for: item))
                await look()   // while it still counts as working: a format changes every ID on it
                if order.format != nil { item.speed = nil }
                item.draft = nil
                finish(item, .done(done, warnings: result.warnings))
                record(job, on: item, before: drive, done: done, warnings: result.warnings)
                await look()
                announce(order.format == nil ? "\(item.title): \(done)" : "\(item.title) is ready", sound: "Glass")
            } catch {
                var title = order.format == nil ? "Didn’t work" : "Couldn’t erase"
                if case PrepError.notFinished? = error as? PrepError { title = "Not finished" }
                await look()
                item.trouble = Trouble(title, error)
                item.draft = nil
                finish(item, .resting)
                record(job, on: item, before: drive, done: "")
                await look()
                announce("\(item.title): \(title)", sound: "Basso")
            }
        }
    }

    // MARK: Speed

    static let testSizes = [5, 20, 100]   // GB

    func testSpeed(_ item: DriveItem, gigabytes: Int) {
        guard !item.isWorking, item.isUsable else { return }
        let before = item.stage
        begin(item)
        item.work = Task {
            await item.renaming?.value
            await measure(item, bytes: Int64(gigabytes) * 1_000_000_000)
            await look()   // the test file is gone again
            finish(item, before)
            record("Speed Test, \(gigabytes) GB", on: item, done: item.speed == nil ? nil : "Done", speed: item.speed)
            await look()   // and the drive may be too, now that nothing holds its line
            if let speed = item.speed, item.trouble == nil {
                announce("\(item.title) writes at \(Int(speed.writeMBps.rounded())) MB/s", sound: "Glass")
            }
        }
    }

    private func measure(_ item: DriveItem, bytes: Int64) async {
        item.speed = nil
        item.trace = SpeedTrace(bytes: bytes)
        item.stage = .working(.waitingForSpeedTest)
        testLine.append(item.id)
        defer {
            testLine.removeAll { $0 == item.id }
            item.trace = nil
        }
        do {
            while testLine.first != item.id { try await Task.sleep(for: .milliseconds(200)) }
            item.speed = try await backend.speedTest(item.drive, bytes: bytes, progress: reporter(for: item))
        } catch is CancellationError {
            // Stopped on purpose; nothing to say.
        } catch {
            item.trouble = Trouble("Speed test failed", error)
        }
    }

    /// The file an interrupted test left behind. Only the button next to it calls this.
    func removeLeftover(_ item: DriveItem) {
        guard !item.isProtected, item.leftoverBytes != nil, !item.isBusy else { return }
        item.trouble = nil
        item.isRemovingLeftover = true
        Task {
            do {
                try await backend.removeLeftover(item.drive)
            } catch {
                item.trouble = Trouble("Couldn’t remove", error)
            }
            await look()
            record("Remove Test File", on: item, done: "Removed")
            item.isRemovingLeftover = false
        }
    }

    // MARK: Mount and eject

    /// One volume, or everything on the drive that isn't mounted.
    func mount(_ item: DriveItem, only volume: Volume.ID? = nil) {
        guard !item.isProtected, item.canMount, !item.isBusy else { return }
        item.trouble = nil
        item.isMounting = true
        item.mountingVolume = volume
        Task {
            do {
                try await backend.mount(item.drive, only: volume)
            } catch {
                item.trouble = Trouble("Couldn’t mount", error)
            }
            await look()
            record("Mount", on: item, done: "Mounted")
            item.isMounting = false
            item.mountingVolume = nil
        }
    }

    func mountTicked() { for item in mountable { mount(item) } }
    func ejectTicked() { for item in ejectable { eject(item) } }

    func eject(_ item: DriveItem) {
        guard !item.isProtected, item.isMounted, !item.isBusy else { return }
        item.trouble = nil
        item.isEjecting = true
        Task {
            await item.renaming?.value
            do {
                try await backend.eject(item.drive)
                ticked.remove(item.id)
            } catch {
                item.trouble = Trouble("Couldn’t eject", error)
            }
            await look()
            record("Eject", on: item, done: "Ejected")
            item.isEjecting = false
        }
    }

    // MARK: Working

    var isUnfinished: Bool { drives.contains(where: \.isUnfinished) }

    /// Stops the speed tests, lets everything else finish, and returns when every drive is at rest.
    func windDown() async {
        while isUnfinished {
            for item in drives where item.canStop { item.work?.cancel() }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func begin(_ item: DriveItem) {
        askToNotifyOnce()
        item.trouble = nil
        item.stage = .working(.checking)
        stayAwakeWhileWorking()
    }

    private func finish(_ item: DriveItem, _ end: DriveItem.Stage) {
        item.finish(end)
        stayAwakeWhileWorking()
    }

    private func stayAwakeWhileWorking() {
        let isWorking = drives.contains(where: \.isWorking)
        if isWorking, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Preparing drives")
        } else if !isWorking, let activity = awake {
            ProcessInfo.processInfo.endActivity(activity)
            awake = nil
        }
    }

    private func reporter(for item: DriveItem) -> @Sendable (PrepStep) -> Void {
        { step in
            let now = Date()
            Task { @MainActor in item.advance(to: step, at: now) }
        }
    }

    // MARK: Activity

    /// Notes how a job ended. Called the moment it did, while `trouble` is still about this job. No result: stopped.
    private func record(_ job: String, on item: DriveItem, before: Drive? = nil, done: String?,
                        warnings: [String] = [], speed: SpeedResult? = nil) {
        let trouble = item.trouble
        let slowed = speed?.slowdown?.toMBps
        let names = before?.mountableVolumes.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ") ?? ""
        activity.add(Activity(
            drive: item.name.isEmpty ? "No name" : item.name,
            was: names.isEmpty || names == item.name ? nil : names,
            model: item.drive.model, size: item.drive.size, serial: item.drive.link?.serial,
            job: job,
            result: trouble?.title ?? warnings.first ?? slowed.map { "Slowed to \(Int($0.rounded())) MB/s" } ?? done ?? "Stopped",
            outcome: trouble != nil ? .bad : !warnings.isEmpty || slowed != nil ? .warning : done == nil ? .stopped : .good,
            reason: trouble.flatMap { $0.detail.isEmpty ? nil : $0.detail }
                ?? (warnings.count > 1 ? warnings.dropFirst().joined(separator: ", ") : nil),
            report: trouble != nil || !warnings.isEmpty ? item.report : nil,
            writeMBps: speed?.writeMBps, readMBps: speed?.readMBps, slowedToMBps: slowed))
    }

    /// The errors on the ticked drives, ready to paste.
    var reports: String? {
        let all = targets.compactMap(\.report)
        return all.isEmpty ? nil : all.joined(separator: "\n\n")
    }

    // MARK: Telling the person it's done

    private func askToNotifyOnce() {
        guard !isDemo, !askedToNotify, Bundle.main.bundleIdentifier != nil else { return }
        askedToNotify = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func announce(_ text: String, sound: String) {
        guard !isDemo else { return }
        NSSound(named: sound)?.play()
        AccessibilityNotification.Announcement(text).post()
        guard Bundle.main.bundleIdentifier != nil, !NSApp.isActive else { return }
        let note = UNMutableNotificationContent()
        note.title = text
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: note, trigger: nil))
    }

    // MARK: Remembering

    private func saveRecipe() {
        guard let defaults, let data = try? JSONEncoder().encode(recipe) else { return }
        defaults.set(data, forKey: "recipe")
    }

    private func saveFoldersSoon() {
        guard let shelf else { return }
        savingFolders?.cancel()
        savingFolders = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if Task.isCancelled { return }
            do {
                try shelf.save([FolderTemplate(name: "Folders", text: Folder.text(folders))])
            } catch {
                foldersCannotBeSaved = true
            }
        }
    }
}
