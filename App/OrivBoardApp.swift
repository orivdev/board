import SwiftUI

@main
struct OrivBoardApp: App {
    @State private var model = BoardModel()
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Oriv Board", id: "board") {
            RootView().environment(model).frame(minWidth: 760, minHeight: 520).onAppear { delegate.model = model }
                #if DEBUG
                .task { await DebugPictures.run(model) }
                #endif
        }
        .defaultSize(width: 1120, height: 780)
        .commands { BoardCommands() }
        #else
        WindowGroup { AppLock { RootView() }.environment(model) }
        #endif
    }
}

#if os(macOS)
/// Keeps passing messages on when the window is closed, and listens for iCloud's nudges.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: BoardModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Cloud.container != nil { NSApplication.shared.registerForRemoteNotifications() }
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { await model?.relay?.wake() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { model?.relaying != true }
}

struct BoardCommands: Commands {
    @FocusedBinding(\.place) private var place

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            ForEach(Array(Spot.main.enumerated()), id: \.element) { index, item in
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
