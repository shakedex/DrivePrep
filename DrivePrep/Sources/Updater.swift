import Foundation
import Observation
import Sparkle

/// Updates from the GitHub releases. Sparkle shows its own windows and always asks before it installs.
/// Quitting for an update goes through `QuitGuard`, like any other quit.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate {
    private(set) var canCheck = false
    @ObservationIgnored private let isBusy: @MainActor () -> Bool
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var watching: NSKeyValueObservation?

    /// An update opens the real app, so the demo gets none. Neither does a build that is not a release.
    nonisolated static func isOffered(version: String?, environment: [String: String]) -> Bool {
        guard let version, version != "0.0.0" else { return false }
        return environment["DRIVEPREP_DEMO"] == nil || environment["DRIVEPREP_TEST_UPDATES"] != nil
    }

    init(isBusy: @escaping @MainActor () -> Bool) {
        self.isBusy = isBusy
        super.init()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard Self.isOffered(version: version, environment: ProcessInfo.processInfo.environment) else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        watching = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            MainActor.assumeIsolated { self?.canCheck = change.newValue ?? false }
        }
    }

    func check() { controller?.checkForUpdates(nil) }

    /// No window about updates in the middle of a job. Sparkle tries again later.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws { try allowCheck() }

    func allowCheck() throws {
        if isBusy() {
            throw NSError(domain: "DrivePrep", code: 1, userInfo: [NSLocalizedDescriptionKey: "A drive is still busy"])
        }
    }
}
