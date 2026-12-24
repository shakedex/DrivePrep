import os
import SwiftUI

@main
struct DrivePrepApp: App {
    @NSApplicationDelegateAdaptor(QuitGuard.self) private var quitGuard
    @State private var list: DriveList
    @State private var updater: Updater

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        Logger(subsystem: "com.shakedex.DrivePrep", category: "app")
            .notice("DrivePrep \(version, privacy: .public), macOS \(ProcessInfo.processInfo.operatingSystemVersionString, privacy: .public)")
        let list = DriveList.standard()
        _list = State(initialValue: list)
        _updater = State(initialValue: Updater { list.isUnfinished })
    }

    var body: some Scene {
        Window("DrivePrep", id: "main") {
            MainView(list: list)
                .frame(minWidth: 1080, minHeight: 360)
                .onAppear { quitGuard.list = list }
        }
        .defaultSize(width: 1160, height: 520)
        .commands { DriveCommands(list: list, updater: updater) }

        // Opened from the Drive menu, where everything else is.
        Window(list.isDemo ? "Activity Demo" : "Activity", id: ActivityView.windowID) {
            ActivityView(log: list.activity)
                .frame(minWidth: 900, minHeight: 300)
        }
        .defaultSize(width: 1060, height: 520)
        .commandsRemoved()   // no second entry in the Window menu
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

/// Quitting in the middle of a job would leave a half-made drive or a huge test file behind.
@MainActor
final class QuitGuard: NSObject, NSApplicationDelegate {
    var list: DriveList?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let list, list.isUnfinished else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A drive is still busy"
        alert.addButton(withTitle: "Keep Going")
        alert.addButton(withTitle: "Finish Up and Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Task {
            await list.windDown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
