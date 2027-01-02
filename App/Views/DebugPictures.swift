#if DEBUG && os(macOS)
import AppKit
import SwiftUI

/// Renders offscreen in an un-ordered NSWindow. BoardEntry calls this in background-only mode.
@MainActor enum DebugPictures {
    private static func say(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

    static func run(name: String) async {
        guard NSApplication.shared.activationPolicy() == .prohibited,
              !NSApplication.shared.windows.contains(where: \.isVisible) else {
            say("Pictures require background mode with no visible windows.")
            return
        }
        await samplePictures(folder: URL.temporaryDirectory.appending(path: name))
    }

    private static func sampleModel(_ state: SampleBoard.State = .normal) -> BoardModel {
        let board = SampleBoard.snapshot(state)
        let pending = state == .answers ? SampleBoard.pendingAnswer(for: board) : nil
        return BoardModel(picture: board, pendingAnswer: pending, sampleAddress: SampleBoard.address)
    }

    /// A saved picture that isn't current: still checking, or from yesterday while the Board can't be reached.
    private static func olderModel(offline: Bool) -> BoardModel {
        var board = SampleBoard.snapshot(.clear)
        if offline { board.at -= 86_400_000 }
        return BoardModel(picture: board, problem: offline ? "You're offline" : nil, sampleAddress: SampleBoard.address, upToDate: false)
    }

    /// One question in the list could not be read.
    private static func unreadableModel() -> BoardModel {
        var board = SampleBoard.snapshot(.normal)
        let session = board.projects.first { !$0.sessions.isEmpty }?.sessions.first
        board.needs.insert(Need(id: "unreadable:sample", kind: "question", title: session?.title ?? "A question", detail: Need.unreadable,
                                project: board.projects.first?.id ?? "", thread: session?.at, questions: [], request: ""), at: 1)
        return BoardModel(picture: board, sampleAddress: SampleBoard.address)
    }

    private static func macFrame<Content: View>(model: BoardModel, spot: Spot, @ViewBuilder content: () -> Content) -> AnyView {
        AnyView(
            HStack(alignment: .top, spacing: 0) {
                PictureSidebar(spot: spot)
                Rectangle().fill(Look.line).frame(width: 1)
                NavigationStack { content() }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .environment(model)
        )
    }

    private static func samplePictures(folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let normal = sampleModel(.normal)
        let busy = sampleModel(.busy)
        let clear = sampleModel(.clear)
        let chiefOff = sampleModel(.chiefOff)
        let chiefProblem = sampleModel(.chiefProblem)

        let mac = NSSize(width: 1280, height: 860)
        let connectView = AnyView(ConnectView(address: SampleBoard.address, code: "K7PM-4WQX").environment(normal))
        let chatView = ChatScreen(target: .board("main"), title: "All projects", sample: SampleBoard.chat)
        let typedChat = ChatScreen(target: .board("main"), title: "All projects", sample: SampleBoard.chat, draft: "Publish the winter page now")
        let settingsView = SettingsView(isSheet: false, sampleDevices: SampleBoard.devices)
        let chiefSettings = ChiefSettingsView(sample: SampleBoard.chiefSettings)
        let chiefBrain = ChiefBrainView(sample: SampleBoard.chiefBrain)
        let chiefHistory = ChiefHistoryView(sample: SampleBoard.chiefHistory, sampleEstimate: SampleBoard.chiefEstimate)
        let newProject = NewProjectView(new: SampleBoard.newProject)

        let jobs: [(String, () -> AnyView, ColorScheme)] = [
            ("today-mac-light", { macFrame(model: normal, spot: .today) { TodayView() } }, .light),
            ("today-mac-dark", { macFrame(model: normal, spot: .today) { TodayView() } }, .dark),
            ("today-busy-mac-light", { macFrame(model: busy, spot: .today) { TodayView() } }, .light),
            ("today-clear-mac-light", { macFrame(model: clear, spot: .today) { TodayView() } }, .light),
            ("today-checking-mac-light", { macFrame(model: olderModel(offline: false), spot: .today) { TodayView() } }, .light),
            ("today-older-mac-light", { macFrame(model: olderModel(offline: true), spot: .today) { TodayView() } }, .light),
            ("today-older-mac-dark", { macFrame(model: olderModel(offline: true), spot: .today) { TodayView() } }, .dark),
            ("today-unreadable-mac-light", { macFrame(model: unreadableModel(), spot: .today) { TodayView(allNeeds: true) } }, .light),
            ("today-unreadable-mac-dark", { macFrame(model: unreadableModel(), spot: .today) { TodayView(allNeeds: true) } }, .dark),
            ("today-answers-mac-light", { macFrame(model: sampleModel(.answers), spot: .today) { TodayView(allNeeds: true) } }, .light),
            ("chief-mac-light", { macFrame(model: normal, spot: .chief) { ChiefView() } }, .light),
            ("chief-mac-dark", { macFrame(model: normal, spot: .chief) { ChiefView() } }, .dark),
            ("chief-off-mac-light", { macFrame(model: chiefOff, spot: .chief) { ChiefView() } }, .light),
            ("chief-problem-mac-light", { macFrame(model: chiefProblem, spot: .chief) { ChiefView() } }, .light),
            ("chief-settings-mac-light", { macFrame(model: normal, spot: .chief) { chiefSettings } }, .light),
            ("chief-knows-mac-light", { macFrame(model: normal, spot: .chief) { chiefBrain } }, .light),
            ("chief-history-mac-light", { macFrame(model: normal, spot: .chief) { chiefHistory } }, .light),
            ("tasks-mac-light", { macFrame(model: normal, spot: .tasks) { TasksView() } }, .light),
            ("tasks-mac-dark", { macFrame(model: normal, spot: .tasks) { TasksView() } }, .dark),
            ("chat-mac-light", { macFrame(model: normal, spot: .chat) { chatView } }, .light),
            ("chat-mac-dark", { macFrame(model: normal, spot: .chat) { chatView } }, .dark),
            ("chat-typed-mac-light", { macFrame(model: normal, spot: .chat) { typedChat } }, .light),
            ("chat-typed-mac-dark", { macFrame(model: normal, spot: .chat) { typedChat } }, .dark),
            ("projects-mac-light", { macFrame(model: normal, spot: .projects) { ProjectsView() } }, .light),
            ("project-mac-light", { macFrame(model: normal, spot: .projects) { ProjectView(id: "catalog") } }, .light),
            ("project-mac-dark", { macFrame(model: normal, spot: .projects) { ProjectView(id: "catalog") } }, .dark),
            ("new-project-mac-light", { macFrame(model: normal, spot: .projects) { newProject } }, .light),
            ("library-mac-light", { macFrame(model: normal, spot: .library) { LibraryView() } }, .light),
            ("machines-mac-light", { macFrame(model: normal, spot: .machines) { MachinesView() } }, .light),
            ("machines-mac-dark", { macFrame(model: normal, spot: .machines) { MachinesView() } }, .dark),
            ("settings-mac-light", { macFrame(model: normal, spot: .settings) { settingsView } }, .light),
            ("connect-mac-light", { connectView }, .light),
        ]

        for (label, makeView, scheme) in jobs {
            await draw(label, view: makeView(), size: mac, scheme: scheme, folder: folder)
        }
        say("PICTURES \(folder.path()) (\(jobs.count))")
    }

    private static func draw(_ label: String, view: AnyView, size: NSSize, scheme: ColorScheme, folder: URL) async {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let root = view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .environment(\.colorScheme, scheme)
            .buttonBorderShape(.capsule)
            .background(Look.canvas)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.backgroundColor = NSColor(Look.canvas)

        let host = NSHostingView(rootView: root)
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Never order the window in: keep it strictly invisible offscreen.
        try? await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()

        guard !NSApplication.shared.windows.contains(where: \.isVisible),
              let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            window.close()
            say("no picture of \(label)")
            return
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.close()
        let path = folder.appending(path: "\(label).png")
        try? bitmap.representation(using: .png, properties: [:])?.write(to: path)
        say(FileManager.default.fileExists(atPath: path.path()) ? "drew \(label)" : "no picture of \(label)")
    }
}

private struct PictureSidebar: View {
    @Environment(BoardModel.self) private var model
    var spot: Spot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                section("Now")
                row(.today, badge: model.visibleNeeds.count, tone: .warn)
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
        Text(title).font(Look.small.weight(.semibold)).foregroundStyle(Look.ink3).padding(.horizontal, 10).padding(.bottom, 2)
    }

    private func row(_ item: Spot, badge: Int = 0, tone: Tag.Tone = .plain) -> some View {
        let active = spot == item
        return HStack(spacing: 8) {
            Image(systemName: item.symbol).symbolVariant(.none).font(.system(size: 14)).frame(width: 18)
                .foregroundStyle(active ? Look.brand : Look.ink2)
            Text(item.title).font(Look.secondary.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? Look.ink : Look.ink2)
            Spacer(minLength: 4)
            if badge > 0 {
                if tone == .plain {
                    Text("\(badge)").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                } else {
                    Tag("\(badge)", tone: tone)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(active ? Look.sidebarPick : .clear, in: .rect(cornerRadius: 9))
    }
}
#endif
