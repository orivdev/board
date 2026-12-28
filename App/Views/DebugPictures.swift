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
        let env = ProcessInfo.processInfo.environment
        if env["ORIV_BOARD_PICTURES_SAMPLE"] == "1" {
            let folder = URL.temporaryDirectory.appending(path: name)
            await samplePictures(folder: folder)
            return
        }
        if env["ORIV_BOARD_PICTURES_CHIEF"] == "1" {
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

    private static func sampleModel(_ state: SampleBoard.State = .normal) -> BoardModel {
        let board = SampleBoard.snapshot(state)
        let pending = state == .answers ? SampleBoard.pendingAnswer(for: board) : nil
        return BoardModel(picture: board, pendingAnswer: pending, sampleAddress: SampleBoard.address)
    }

    private static func macFrame<Content: View>(model: BoardModel, spot: Spot, height: CGFloat = 860, @ViewBuilder content: () -> Content) -> AnyView {
        AnyView(
            HStack(alignment: .top, spacing: 0) {
                PictureSidebar(spot: spot).frame(height: height, alignment: .top)
                Rectangle().fill(Look.line).frame(width: 1, height: height)
                NavigationStack { content() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .environment(model)
        )
    }

    private static func phoneFrame<Content: View>(model: BoardModel, @ViewBuilder content: () -> Content) -> AnyView {
        AnyView(
            NavigationStack { content() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(model)
        )
    }

    private static func samplePictures(folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let normal = sampleModel(.normal)
        let busy = sampleModel(.busy)
        let clear = sampleModel(.clear)
        let answers = sampleModel(.answers)
        let chiefOff = sampleModel(.chiefOff)
        let chiefProblem = sampleModel(.chiefProblem)

        let macSize = NSSize(width: 1280, height: 860)
        let phoneSize = NSSize(width: 402, height: 874)

        struct Job {
            let label: String
            let view: AnyView
            let size: NSSize
            let scheme: ColorScheme
            let fullHeight: Bool
            let native: Bool

            init(_ label: String, _ view: AnyView, _ size: NSSize, _ scheme: ColorScheme = .light, fullHeight: Bool = false, native: Bool = false) {
                self.label = label
                self.view = view
                self.size = size
                self.scheme = scheme
                self.fullHeight = fullHeight
                self.native = native
            }
        }

        let connectView = AnyView(ConnectView(address: SampleBoard.address, code: "K7PM-4WQX").environment(normal))
        let chatView = ChatScreen(target: .board("main"), title: "All projects", sample: SampleBoard.chat)
        let settingsView = SettingsView(isSheet: false, sampleSettings: normal.board.settings, sampleDevices: SampleBoard.devices)
        let settingsSheetView = SettingsView(isSheet: true, sampleSettings: normal.board.settings, sampleDevices: SampleBoard.devices)
        let chiefSettingsView = ChiefSettingsView(sample: SampleBoard.chiefSettings)
        let chiefBrainView = ChiefBrainView(sample: SampleBoard.chiefBrain)
        let chiefHistoryView = ChiefHistoryView(sample: SampleBoard.chiefHistory, sampleEstimate: SampleBoard.chiefEstimate)
        let newProjectView = NewProjectView(new: SampleBoard.newProject)

        let jobs: [Job] = [
            // Today (normal, busy, clear, answers)
            Job("today-mac-light", macFrame(model: normal, spot: .today) { TodayView() }, macSize, .light),
            Job("today-mac-dark", macFrame(model: normal, spot: .today) { TodayView() }, macSize, .dark),
            Job("today-phone-light", phoneFrame(model: normal) { TodayView() }, phoneSize, .light),
            Job("today-phone-light-full", phoneFrame(model: normal) { TodayView() }, phoneSize, .light, fullHeight: true),
            Job("today-phone-dark", phoneFrame(model: normal) { TodayView() }, phoneSize, .dark),

            Job("today-busy-mac-light", macFrame(model: busy, spot: .today) { TodayView() }, macSize, .light),
            Job("today-busy-phone-light", phoneFrame(model: busy) { TodayView() }, phoneSize, .light),
            Job("today-busy-phone-light-full", phoneFrame(model: busy) { TodayView() }, phoneSize, .light, fullHeight: true),

            Job("today-clear-mac-light", macFrame(model: clear, spot: .today) { TodayView() }, macSize, .light),
            Job("today-clear-phone-light", phoneFrame(model: clear) { TodayView() }, phoneSize, .light),
            Job("today-clear-phone-light-full", phoneFrame(model: clear) { TodayView() }, phoneSize, .light, fullHeight: true),

            Job("today-answers-mac-light", macFrame(model: answers, spot: .today) { TodayView(allNeeds: true) }, macSize, .light),
            Job("today-answers-phone-light", phoneFrame(model: answers) { TodayView(allNeeds: true) }, phoneSize, .light),
            Job("today-answers-phone-light-full", phoneFrame(model: answers) { TodayView(allNeeds: true) }, phoneSize, .light, fullHeight: true),
            Job("today-answers-phone-dark", phoneFrame(model: answers) { TodayView(allNeeds: true) }, phoneSize, .dark),

            // Chief (normal, off, problem, settings, knows, history)
            Job("chief-mac-light", macFrame(model: normal, spot: .chief) { ChiefView() }, macSize, .light),
            Job("chief-mac-dark", macFrame(model: normal, spot: .chief) { ChiefView() }, macSize, .dark),
            Job("chief-phone-light", phoneFrame(model: normal) { ChiefView() }, phoneSize, .light),
            Job("chief-phone-light-full", phoneFrame(model: normal) { ChiefView() }, phoneSize, .light, fullHeight: true),
            Job("chief-phone-dark", phoneFrame(model: normal) { ChiefView() }, phoneSize, .dark),

            Job("chief-off-mac-light", macFrame(model: chiefOff, spot: .chief) { ChiefView() }, macSize, .light),
            Job("chief-off-phone-light", phoneFrame(model: chiefOff) { ChiefView() }, phoneSize, .light),

            Job("chief-problem-mac-light", macFrame(model: chiefProblem, spot: .chief) { ChiefView() }, macSize, .light),
            Job("chief-problem-phone-light", phoneFrame(model: chiefProblem) { ChiefView() }, phoneSize, .light),
            Job("chief-problem-phone-light-full", phoneFrame(model: chiefProblem) { ChiefView() }, phoneSize, .light, fullHeight: true),

            Job("chief-settings-mac-light", macFrame(model: normal, spot: .chief) { chiefSettingsView }, macSize, .light),
            Job("chief-settings-phone-light", phoneFrame(model: normal) { chiefSettingsView }, phoneSize, .light),
            Job("chief-settings-phone-light-full", phoneFrame(model: normal) { chiefSettingsView }, phoneSize, .light, fullHeight: true),

            Job("chief-knows-mac-light", macFrame(model: normal, spot: .chief) { chiefBrainView }, macSize, .light),
            Job("chief-knows-phone-light", phoneFrame(model: normal) { chiefBrainView }, phoneSize, .light),
            Job("chief-knows-phone-light-full", phoneFrame(model: normal) { chiefBrainView }, phoneSize, .light, fullHeight: true),

            Job("chief-history-mac-light", macFrame(model: normal, spot: .chief) { chiefHistoryView }, macSize, .light),

            // Tasks
            Job("tasks-mac-light", macFrame(model: normal, spot: .tasks) { TasksView() }, macSize, .light),
            Job("tasks-mac-dark", macFrame(model: normal, spot: .tasks) { TasksView() }, macSize, .dark),
            Job("tasks-phone-light", phoneFrame(model: normal) { TasksView() }, phoneSize, .light),
            Job("tasks-phone-light-full", phoneFrame(model: normal) { TasksView() }, phoneSize, .light, fullHeight: true),
            Job("tasks-phone-dark", phoneFrame(model: normal) { TasksView() }, phoneSize, .dark),

            // Chat
            Job("chat-mac-light", macFrame(model: normal, spot: .chat) { chatView }, macSize, .light),
            Job("chat-mac-dark", macFrame(model: normal, spot: .chat) { chatView }, macSize, .dark),
            Job("chat-phone-light", phoneFrame(model: normal) { chatView }, phoneSize, .light),
            Job("chat-phone-dark", phoneFrame(model: normal) { chatView }, phoneSize, .dark),

            // Projects & Project detail & New project
            Job("projects-mac-light", macFrame(model: normal, spot: .projects) { ProjectsView() }, macSize, .light),
            Job("projects-phone-light", phoneFrame(model: normal) { ProjectsView() }, phoneSize, .light),
            Job("projects-phone-light-full", phoneFrame(model: normal) { ProjectsView() }, phoneSize, .light, fullHeight: true),

            Job("project-mac-light", macFrame(model: normal, spot: .projects) { ProjectView(id: "catalog") }, macSize, .light),
            Job("project-mac-dark", macFrame(model: normal, spot: .projects) { ProjectView(id: "catalog") }, macSize, .dark),
            Job("project-phone-light", phoneFrame(model: normal) { ProjectView(id: "catalog") }, phoneSize, .light),
            Job("project-phone-light-full", phoneFrame(model: normal) { ProjectView(id: "catalog") }, phoneSize, .light, fullHeight: true),
            Job("project-phone-dark", phoneFrame(model: normal) { ProjectView(id: "catalog") }, phoneSize, .dark),

            Job("new-project-mac-light", macFrame(model: normal, spot: .projects) { newProjectView }, macSize, .light),
            Job("new-project-phone-light", phoneFrame(model: normal) { newProjectView }, phoneSize, .light),
            Job("new-project-phone-light-full", phoneFrame(model: normal) { newProjectView }, phoneSize, .light, fullHeight: true),

            // Library
            Job("library-mac-light", macFrame(model: normal, spot: .library) { LibraryView() }, macSize, .light),
            Job("library-phone-light", phoneFrame(model: normal) { LibraryView() }, phoneSize, .light),
            Job("library-phone-light-full", phoneFrame(model: normal) { LibraryView() }, phoneSize, .light, fullHeight: true),

            // Machines
            Job("machines-mac-light", macFrame(model: normal, spot: .machines) { MachinesView() }, macSize, .light),
            Job("machines-mac-dark", macFrame(model: normal, spot: .machines) { MachinesView() }, macSize, .dark),
            Job("machines-phone-light", phoneFrame(model: normal) { MachinesView() }, phoneSize, .light),
            Job("machines-phone-light-full", phoneFrame(model: normal) { MachinesView() }, phoneSize, .light, fullHeight: true),
            Job("machines-phone-dark", phoneFrame(model: normal) { MachinesView() }, phoneSize, .dark),

            // Settings & Connect
            Job("settings-mac-light", macFrame(model: normal, spot: .settings) { settingsView }, macSize, .light),
            Job("settings-phone-light", phoneFrame(model: normal) { settingsSheetView }, phoneSize, .light),
            Job("settings-phone-light-full", phoneFrame(model: normal) { settingsSheetView }, phoneSize, .light, fullHeight: true),

            Job("connect-mac-light", connectView, macSize, .light),
            Job("connect-phone-light", connectView, phoneSize, .light),
        ]

        for job in jobs {
            await draw(job.label, view: job.view, size: job.size, scheme: job.scheme, folder: folder, native: job.native, fullHeight: job.fullHeight)
        }
        say("PICTURES \(folder.path()) (\(jobs.count))")
    }

    private static func draw(_ label: String, view: AnyView, size: NSSize, scheme: ColorScheme, folder: URL, native: Bool = true, fullHeight: Bool = false) async {
        let path = folder.appending(path: "\(label).png")
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)

        if !native {
            let detailWidth = size.width >= 900 ? size.width - 221 : size.width
            let content = Group {
                if fullHeight {
                    view.frame(width: size.width, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    view.frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
                }
            }
            .environment(\.offscreenBoardPicture, true)
            .environment(\.offscreenBoardWidth, detailWidth)
            .environment(\.colorScheme, scheme)
            .buttonBorderShape(.capsule)
            .background(Look.canvas)

            let renderer = ImageRenderer(content: content)
            renderer.proposedSize = fullHeight ? ProposedViewSize(width: size.width, height: nil) : ProposedViewSize(size)
            renderer.scale = 2
            var bitmap: CGImage?
            if let appearance { appearance.performAsCurrentDrawingAppearance { bitmap = renderer.cgImage } }
            else { bitmap = renderer.cgImage }
            if let bitmap {
                try? NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:])?.write(to: path)
                say("drew \(label)")
            } else { say("no picture of \(label)") }
            return
        }

        let detailWidth = size.width >= 900 ? size.width - 221 : size.width
        let content = view.frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped().environment(\.offscreenBoardPicture, true)
            .environment(\.offscreenBoardWidth, detailWidth)
            .environment(\.colorScheme, scheme).buttonBorderShape(.capsule).background(Look.canvas)
        let host = NSHostingView(rootView: content)
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(160))
        host.layoutSubtreeIfNeeded()
        guard host.window == nil, NSApplication.shared.windows.isEmpty,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int(size.width * 2),
                  pixelsHigh: Int(size.height * 2),
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              ) else {
            say("no picture of \(label)")
            return
        }
        bitmap.size = size
        if let ctx = NSGraphicsContext(bitmapImageRep: bitmap) {
            if let appearance {
                appearance.performAsCurrentDrawingAppearance { host.displayIgnoringOpacity(host.bounds, in: ctx) }
            } else {
                host.displayIgnoringOpacity(host.bounds, in: ctx)
            }
        }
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
            ("chief-settings-credits", AnyView(NavigationStack { ChiefSettingsView(sample: ChiefPictures.settings) }.environment(credits)), NSSize(width: 800, height: 1300), .light),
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

/// Compact offscreen sidebar chrome matching RootView's macOS NavigationSplitView sidebar.
private struct PictureSidebar: View {
    @Environment(BoardModel.self) private var model
    var spot: Spot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                section("Now")
                row(.today, badge: model.board.needs.count, tone: .warn)
                if let chief = model.board.chief {
                    row(.chief, badge: chief.on ? chief.waiting : 0, tone: .brand)
                }
                section("Workspace").padding(.top, 14)
                row(.tasks)
                row(.chat)
                row(.projects, badge: model.board.projects.count, tone: .plain)
                row(.library)
                row(.machines, badge: model.board.machines.count, tone: .plain)
            }
            .padding(.horizontal, 12).padding(.top, 26)
            Spacer(minLength: 0)
            Rectangle().fill(Look.line).frame(height: 0.5).padding(.horizontal, 12)
            row(.settings).padding(12)
        }
        .frame(width: 220, alignment: .topLeading)
        .frame(maxHeight: .infinity)
        .background(Look.sidebar)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(Look.ink3).padding(.horizontal, 10).padding(.bottom, 2)
    }

    private func row(_ item: Spot, badge: Int = 0, tone: Tag.Tone = .plain) -> some View {
        let active = spot == item
        return HStack(spacing: 8) {
            Image(systemName: item.symbol).frame(width: 18)
                .foregroundStyle(active ? Look.brand : Look.ink2)
            Text(item.title).font(.subheadline.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Look.ink : Look.ink2)
            Spacer(minLength: 4)
            if badge > 0 {
                if tone == .plain {
                    Text("\(badge)").font(.caption).foregroundStyle(Look.ink3).monospacedDigit()
                } else {
                    Tag("\(badge)", tone: tone)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(active ? Look.brandSoft : .clear, in: .rect(cornerRadius: 9))
    }
}
#endif
