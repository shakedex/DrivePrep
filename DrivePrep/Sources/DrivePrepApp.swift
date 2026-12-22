import SwiftUI

@main
struct DrivePrepApp: App {
    @NSApplicationDelegateAdaptor(QuitGuard.self) private var quitGuard
    @State private var list = DriveList.standard()

    var body: some Scene {
        Window("DrivePrep", id: "main") {
            MainView(list: list)
                .frame(minWidth: 1080, minHeight: 360)
                .onAppear { quitGuard.list = list }
        }
        .defaultSize(width: 1160, height: 520)
    }
}

/// Quitting in the middle of a job would leave a half-made drive or a huge test file behind.
@MainActor
final class QuitGuard: NSObject, NSApplicationDelegate {
    var list: DriveList?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let list, list.isWorking else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A drive is still being prepped"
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
