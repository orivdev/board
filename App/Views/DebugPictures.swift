#if DEBUG && os(macOS)
import SwiftUI

/// Draws each screen to a picture without touching the keyboard, mouse or the screen in front of you.
/// ORIV_BOARD_PICTURES=<name of a folder in the app's temporary files> ORIV_BOARD_PAIR=<address>|<code>
@MainActor enum DebugPictures {
    private static func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

    static func run(_ model: BoardModel) async {
        let environment = ProcessInfo.processInfo.environment
        guard let name = environment["ORIV_BOARD_PICTURES"] else { return }
        if let pair = environment["ORIV_BOARD_PAIR"]?.split(separator: "|"), pair.count == 2 {
            do { try await model.pair(address: String(pair[0]), code: String(pair[1]), name: "Pictures") } catch { say("PAIR FAILED \(error.localizedDescription)") }
        }
        NSApp.setActivationPolicy(.accessory)
        let folder = URL.temporaryDirectory.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = model.board.projects.first { $0.summary != nil } ?? model.board.projects.first
        let design = model.board.projects.first { $0.design != nil } ?? first
        var screens: [(String, AnyView)] = [
            ("today", AnyView(TodayView())), ("projects", AnyView(ProjectsView())), ("library", AnyView(LibraryView())), ("machines", AnyView(MachinesView())),
            ("chat", AnyView(ChatScreen(target: .board("main"), title: "All projects"))), ("new", AnyView(NewProjectView())), ("connect", AnyView(ConnectView())), ("settings", AnyView(SettingsView())),
        ]
        if let first { screens.append(("project", AnyView(ProjectView(id: first.id)))) }
        if let design { screens.append(("design", AnyView(ProjectView(id: design.id, part: .design)))) }
        for (name, view) in screens {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let sheet = ["new", "settings"].contains(name)
                let size = sheet ? NSSize(width: 540, height: 760) : NSSize(width: 900, height: 1000)
                let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: 0), size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: Group { if sheet { view } else { NavigationStack { view } } }.environment(model).tint(Look.brand))
                window.contentView = host
                window.orderBack(nil)
                try? await Task.sleep(for: .seconds(name == "chat" ? 3 : 0.6))
                if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    window.appearance?.performAsCurrentDrawingAppearance { host.cacheDisplay(in: host.bounds, to: bitmap) }
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-\(look).png"))
                }
                window.close()
                say("drew \(name) \(look)")
            }
        }
        say("PICTURES \(folder.path())")
        exit(0)
    }
}
#endif
