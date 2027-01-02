import SwiftUI
#if os(macOS)
import AppKit

enum MacLaunch {
    static let testing = ProcessInfo.processInfo.environment["ORIV_BOARD_HEADLESS_TEST"] == "1"
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil

    @MainActor static func prohibitActivation() {
        guard Bundle.main.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool == true else {
            FileHandle.standardError.write(Data("Use a background-only build for pictures or hosted tests.\n".utf8))
            exit(1)
        }
        let app = NSApplication.shared
        if app.activationPolicy() != .prohibited { _ = app.setActivationPolicy(.prohibited) }
        guard app.activationPolicy() == .prohibited else {
            FileHandle.standardError.write(Data("Could not start Oriv Board in background mode.\n".utf8))
            exit(1)
        }
    }
}
#endif

@main
@MainActor enum BoardEntry {
    static func main() {
        #if os(macOS)
        #if DEBUG
        if !MacLaunch.testing, let name = ProcessInfo.processInfo.environment["ORIV_BOARD_PICTURES"] {
            MacLaunch.prohibitActivation()
            Task {
                await DebugPictures.run(name: name)
                exit(0)
            }
            NSApplication.shared.run()
            return
        }
        #endif
        if MacLaunch.testing {
            MacLaunch.prohibitActivation()
            // The hosted test bundle needs the event loop, but no SwiftUI scene.
            NSApplication.shared.run()
            return
        }
        #endif
        OrivBoardApp.main()
    }
}

struct OrivBoardApp: App {
    @State private var model = BoardModel()
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    #else
    @Environment(\.scenePhase) private var phase
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Oriv Board", id: "board") {
            RootView().environment(model).frame(minWidth: 760, minHeight: 520).onAppear { delegate.model = model }
        }
        .defaultSize(width: 1120, height: 780)
        .commands { BoardCommands(model: model) }
        #else
        WindowGroup {
            AppLock { RootView() }.environment(model)
                .onChange(of: phase) { _, now in
                    guard now == .background, model.hasActiveAnswers else { return }
                    // Quick answers keep the rest of their Undo time. If iOS ends the time early, they go at once.
                    let guardTask = BackgroundTaskGuard()
                    guardTask.begin { model.sendPendingAnswersNow() }
                    Task {
                        await model.finishPendingAnswers()
                        guardTask.end()
                    }
                }
        }
        #endif
    }
}

#if os(iOS)
@MainActor private final class BackgroundTaskGuard {
    private var id: UIBackgroundTaskIdentifier = .invalid

    func begin(running out: @escaping @MainActor () -> Void) {
        id = UIApplication.shared.beginBackgroundTask(withName: "SendPendingAnswers") { [weak self] in
            MainActor.assumeIsolated {
                out()
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif

#if os(macOS)
/// Keeps passing messages on when the window is closed, and listens for iCloud's nudges.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: BoardModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !MacLaunch.testing, Cloud.container != nil { NSApplication.shared.registerForRemoteNotifications() }
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { await model?.relay?.wake() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { model?.relaying != true }

    /// Lets the app end once queued quick answers are on their way. Tests replace it.
    var replyToQuit: @MainActor (Bool) -> Void = { NSApplication.shared.reply(toApplicationShouldTerminate: $0) }

    /// Quitting, or closing the window on a Mac that doesn't pass messages on, sends queued quick answers
    /// first, waiting at most 10 seconds. One still on its way keeps its "may have been sent" mark.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.hasActiveAnswers else { return .terminateNow }
        model.sendPendingAnswersNow()
        Task {
            await model.finishPendingAnswers(within: .seconds(10))
            replyToQuit(true)
        }
        return .terminateLater
    }
}

struct BoardCommands: Commands {
    var model: BoardModel
    @FocusedBinding(\.place) private var place

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            ForEach(Array(Spot.commands(hasChief: model.board.chief != nil).enumerated()), id: \.element) { index, item in
                Button(item.title) { place = item }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
        }
    }
}

extension FocusedValues {
    @Entry var place: Binding<Spot?>?
}
#endif
