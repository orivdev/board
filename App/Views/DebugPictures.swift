#if DEBUG && os(macOS)
import ScreenCaptureKit
import SwiftUI

/// Draws like the window in front without taking the keyboard from anyone.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// Draws each screen to a picture without touching the keyboard, mouse or the screen in front of you.
/// ORIV_BOARD_PICTURES=<name of a folder in the app's temporary files> ORIV_BOARD_PAIR=<address>|<code>
@MainActor enum DebugPictures {
    private static func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

    /// Takes the finished picture from the system, so glass shows as people see it. An app may always do this with its own windows.
    private static func capture(_ window: NSWindow) async -> CGImage? {
        do {
            let content = try await SCShareableContent.currentProcess
            guard let mine = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { say("window not listed"); return nil }
            let setup = SCStreamConfiguration()
            setup.width = Int(window.frame.width * 2)
            setup.height = Int(window.frame.height * 2)
            setup.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: mine), configuration: setup)
        } catch { say("\(error.localizedDescription)"); return nil }
    }

    static func run(_ model: BoardModel) async {
        let environment = ProcessInfo.processInfo.environment
        guard let name = environment["ORIV_BOARD_PICTURES"] else { return }
        // RootView connects with ORIV_BOARD_PAIR; wait until there is something to draw.
        for _ in 0..<60 where model.link == nil || model.board.projects.isEmpty { try? await Task.sleep(for: .seconds(0.25)) }
        NSApp.setActivationPolicy(.accessory)
        let folder = URL.temporaryDirectory.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = model.board.projects.first { $0.summary != nil } ?? model.board.projects.first
        let design = model.board.projects.first { $0.design != nil } ?? first
        func place(_ spot: Spot) -> AnyView { AnyView(RootView(spot: spot)) }
        var screens: [(String, AnyView)] = [
            ("today", place(.today)), ("tasks", place(.tasks)), ("projects", place(.projects)), ("library", place(.library)), ("machines", place(.machines)), ("chat", place(.chat)),
            ("new", AnyView(NewProjectView())), ("connect", AnyView(ConnectView())), ("settings", AnyView(SettingsView())),
        ]
        if let first { screens.append(("project", place(.project(first.id)))) }
        if let design { screens.append(("design", AnyView(NavigationStack { ProjectView(id: design.id, part: .design) }))) }
        for (name, view) in screens {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let sheet = ["new", "settings"].contains(name)
                let size = sheet ? NSSize(width: 540, height: 760) : NSSize(width: 1280, height: 900)
                let window = ActiveWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: 0), size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: view.environment(model).tint(Look.brand).background(Look.canvas))
                host.sceneBridgingOptions = .all
                window.contentView = host
                window.setContentSize(size)
                window.orderBack(nil)
                try? await Task.sleep(for: .seconds(name == "chat" ? 3 : 0.8))
                if let picture = await capture(window) { try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(look).png")) } else { say("no picture of \(name)") }
                window.close()
                say("drew \(name) \(look)")
            }
        }
        say("PICTURES \(folder.path())")
        exit(0)
    }
}
#endif
