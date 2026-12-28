#if DEBUG && os(macOS)
import AppKit
import SwiftUI

/// Renders only offscreen. BoardEntry calls this without creating a SwiftUI scene.
@MainActor enum DebugPictures {
    private static func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

    static func run(_ model: BoardModel, name: String) async {
        guard NSApplication.shared.activationPolicy() == .prohibited, NSApplication.shared.windows.isEmpty else {
            say("Pictures require background mode with no windows.")
            return
        }
        if ProcessInfo.processInfo.environment["ORIV_BOARD_PICTURES_CHIEF"] == "1" {
            await chiefPictures(name)
            return
        }
        await model.pairFromLaunch()
        let folder = URL.temporaryDirectory.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = model.board.projects.first { $0.summary != nil } ?? model.board.projects.first
        let design = model.board.projects.first { $0.design != nil } ?? first
        func place(_ spot: Spot) -> AnyView { AnyView(RootView(spot: spot)) }
        var screens: [(String, AnyView)] = [
            ("today", place(.today)), ("tasks", place(.tasks)), ("projects", place(.projects)), ("library", place(.library)), ("machines", place(.machines)),
            ("chat", place(.chat)), ("new", AnyView(NewProjectView())), ("connect", AnyView(ConnectView())), ("settings", AnyView(SettingsView())),
        ]
        if let first { screens.append(("project", place(.project(first.id)))) }
        if let design { screens.append(("design", AnyView(NavigationStack { ProjectView(id: design.id, part: .design) }))) }
        for (name, view) in screens {
            for (look, scheme) in [("light", ColorScheme.light), ("dark", .dark)] {
                let sheet = ["new", "settings"].contains(name)
                let size = sheet ? NSSize(width: 540, height: 760) : NSSize(width: 1280, height: 900)
                await draw("\(name)-\(look)", view: AnyView(view.environment(model)), size: size, scheme: scheme, folder: folder)
            }
        }
        say("PICTURES \(folder.path())")
    }

    private static func draw(_ label: String, view: AnyView, size: NSSize, scheme: ColorScheme, folder: URL, native: Bool = true) async {
        let content = view.frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped().environment(\.offscreenBoardPicture, true)
            .environment(\.colorScheme, scheme).tint(Look.brand).buttonBorderShape(.capsule).background(Look.canvas)
        let path = folder.appending(path: "\(label).png")
        if !native {
            let renderer = ImageRenderer(content: content)
            renderer.proposedSize = ProposedViewSize(size)
            renderer.scale = 2
            let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            var bitmap: CGImage?
            if let appearance { appearance.performAsCurrentDrawingAppearance { bitmap = renderer.cgImage } }
            else { bitmap = renderer.cgImage }
            if let bitmap {
                try? NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:])?.write(to: path)
                say("drew \(label)")
            } else { say("no picture of \(label)") }
            return
        }
        let host = NSHostingView(rootView: content)
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // Let view tasks provide made-up data before asking AppKit to paint.
        try? await Task.sleep(for: .milliseconds(180))
        host.layoutSubtreeIfNeeded()
        guard host.window == nil, NSApplication.shared.windows.isEmpty,
              let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            say("no picture of \(label)")
            return
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: path)
        say(FileManager.default.fileExists(atPath: path.path()) ? "drew \(label)" : "no picture of \(label)")
    }

    private static func chiefPictures(_ name: String) async {
        let folder = URL.temporaryDirectory.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let normal = NSSize(width: 1100, height: 1000)
        let narrow = NSSize(width: 760, height: 900)
        let phoneWidth = NSSize(width: 390, height: 844)
        func root(_ state: String, _ spot: Spot = .chief) -> AnyView {
            let model = BoardModel(picture: ChiefPictures.snapshot(state))
            if spot == .today { return AnyView(TodayView().environment(model)) }
            return AnyView(ChiefView().environment(model))
        }
        let ready = BoardModel(picture: ChiefPictures.snapshot())
        let credits = BoardModel(picture: ChiefPictures.snapshot("credits"))
        let pictures: [(String, AnyView, NSSize, ColorScheme)] = [
            ("chief-light", root("watching"), normal, .light),
            ("chief-dark-narrow", root("watching"), narrow, .dark),
            ("chief-large-text", AnyView(ChiefView().environment(ready).dynamicTypeSize(.accessibility2)), phoneWidth, .dark),
            ("chief-today", root("watching", .today), narrow, .light),
            ("chief-off", root("off"), narrow, .light),
            ("chief-today-off", root("off", .today), narrow, .light),
            ("chief-working", root("working"), narrow, .light),
            ("chief-new", root("new"), narrow, .light),
            ("chief-empty", root("empty"), narrow, .light),
            ("chief-limit", root("limited"), narrow, .dark),
            ("chief-failure", root("failed"), narrow, .light),
            ("chief-offline", AnyView(ChiefView().environment(BoardModel(picture: ChiefPictures.snapshot(), problem: "The Board isn't answering"))), narrow, .light),
            ("chief-older-hub", root("older", .today), narrow, .light),
            ("chief-settings", AnyView(NavigationStack { ChiefSettingsView(sample: ChiefPictures.settings) }.environment(ready)), NSSize(width: 800, height: 1300), .light),
            ("chief-settings-credits", AnyView(NavigationStack {
                ChiefSettingsView(sample: ChiefPictures.settings)
            }.environment(credits)), NSSize(width: 800, height: 1300), .light),
            ("chief-decisions", AnyView(Screen(title: "Suggestions") { OpenList {
                ForEach(ready.board.chief?.suggestions ?? []) { suggestion in ChiefSuggestionRow(suggestion: suggestion) { _ in } }
            } }.environment(ready)), NSSize(width: 620, height: 820), .dark),
            ("chief-answers", AnyView(Screen(title: "Chief of staff") {
                ChiefAskView(answers: ready.board.chief?.recentAsks ?? [])
            }.environment(ready)), NSSize(width: 620, height: 520), .light),
            ("chief-memory", AnyView(ChiefBrainView(sample: ChiefPictures.brain).environment(ready)), narrow, .dark),
            ("chief-history", AnyView(ChiefHistoryView(sample: ChiefPictures.history, sampleEstimate: ChiefPictures.estimate).environment(ready)), NSSize(width: 760, height: 1100), .light),
            ("chief-notes", AnyView(Screen(title: "Notes to check") {
                ChiefNotesGroup(name: "Lessons", notes: ready.board.chief?.notesToCheck.filter { $0.scope == "lessons" } ?? [])
            }.environment(ready)), NSSize(width: 600, height: 600), .light),
        ]
        for (label, view, size, scheme) in pictures {
            await draw(label, view: view, size: size, scheme: scheme, folder: folder, native: ["chief-settings", "chief-settings-credits"].contains(label))
        }
        say("PICTURES \(folder.path())")
    }

}
#endif
