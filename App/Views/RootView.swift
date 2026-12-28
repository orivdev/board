import OrivDesign
import SwiftUI

enum Spot: Hashable {
    case today, chief, chiefSettings, chiefBrain, chiefHistory, tasks, chat, projects, library, machines, settings, project(String)

    #if os(macOS)
    static func main(hasChief: Bool) -> [Spot] {
        [.today] + (hasChief ? [.chief] : []) + [.tasks, .chat, .projects, .library, .machines]
    }

    static func commands(hasChief: Bool) -> [Spot] {
        main(hasChief: false) + (hasChief ? [.chief] : [])
    }
    #else
    static func phoneTabs(hasChief: Bool) -> [Spot] {
        hasChief ? [.today, .chief, .tasks, .chat, .projects] : [.today, .tasks, .chat, .projects]
    }
    #endif

    var title: String {
        switch self {
        case .today: "Today"
        case .chief: "Chief of staff"
        case .chiefSettings: "Chief settings"
        case .chiefBrain: "What the Chief knows"
        case .chiefHistory: "Learn from history"
        case .tasks: "Tasks"
        case .chat: "Chat"
        case .projects, .project: "Projects"
        case .library: "Library"
        case .machines: "Machines"
        case .settings: "Settings"
        }
    }

    #if os(iOS)
    var tabTitle: String { self == .chief ? "Chief" : title }
    #endif

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .chief, .chiefSettings, .chiefBrain, .chiefHistory: "list.bullet.rectangle"
        case .tasks: "checklist"
        case .chat: "bubble.left.and.text.bubble.right"
        case .projects, .project: "square.3.layers.3d"
        case .library: "book.closed"
        case .machines: "desktopcomputer"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    @Environment(BoardModel.self) private var model
    @State var spot: Spot? = .today
    @State private var paths: [Spot: NavigationPath] = [:]
    @State private var showSettings = false
    @State private var leavingFor: Spot?
    @State private var confirmingLeave = false

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .unpaired: ConnectView()
            case .connecting:
                VStack(spacing: 16) {
                    ProgressView()
                    Text(model.problem ?? "Reaching the Board…").font(Look.body).foregroundStyle(Look.ink2)
                    if model.problem != nil { Button("Disconnect") { model.disconnect() }.secondaryButton() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.canvas.ignoresSafeArea())
            case .ready: places
            }
        }
        .buttonBorderShape(.capsule)
        .task {
            #if os(macOS)
            await model.pairFromLaunch()
            #endif
            await model.follow()
        }
        .onChange(of: model.phase) { _, phase in
            guard phase == .unpaired else { return }
            paths.removeAll()
            spot = .today
            showSettings = false
            leavingFor = nil
            confirmingLeave = false
        }
        .alert("That didn't work", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }) {} message: { Text(model.notice ?? "") }
        .confirmationDialog("Discard unsaved Chief settings?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) {
                paths[spot ?? .today] = NavigationPath()
                model.chiefSettingsDirty = false
                spot = leavingFor
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showSettings) { SettingsView(isSheet: true).interactiveDismissDisabled(model.chiefSettingsDirty) }
        #endif
    }

    @ViewBuilder private var places: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: selection) {
                Section("Now") {
                    Label(Spot.today.title, systemImage: Spot.today.symbol).symbolVariant(.none)
                        .badge(model.visibleNeeds.count).tag(Spot.today)
                    if let chief = model.board.chief {
                        Label(Spot.chief.title, systemImage: Spot.chief.symbol).symbolVariant(.none)
                            .badge(chief.on ? chief.waiting : 0).tag(Spot.chief)
                    }
                }
                Section("Workspace") {
                    Label(Spot.tasks.title, systemImage: Spot.tasks.symbol).symbolVariant(.none).tag(Spot.tasks)
                    Label(Spot.chat.title, systemImage: Spot.chat.symbol).symbolVariant(.none).tag(Spot.chat)
                    Label(Spot.projects.title, systemImage: Spot.projects.symbol).symbolVariant(.none)
                        .badge(model.board.projects.count).tag(Spot.projects)
                    Label(Spot.library.title, systemImage: Spot.library.symbol).symbolVariant(.none).tag(Spot.library)
                    Label(Spot.machines.title, systemImage: Spot.machines.symbol).symbolVariant(.none)
                        .badge(model.board.machines.count).tag(Spot.machines)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Rectangle().fill(Look.line).frame(height: 0.5).padding(.horizontal, 12)
                    Button { selection.wrappedValue = .settings } label: {
                        Label("Settings", systemImage: "gearshape").symbolVariant(.none)
                            .font(Look.secondary.weight(spot == .settings ? .semibold : .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(spot == .settings ? Look.sidebarPick : .clear, in: .rect(cornerRadius: 9))
                            .foregroundStyle(spot == .settings ? Look.ink : Look.ink2)
                    }
                    .buttonStyle(.plain).padding(12).keyboardShortcut(",")
                }
            }
        } detail: {
            NavigationStack(path: path(spot ?? .today)) {
                root(spot ?? .today)
                    .navigationDestination(for: Spot.self) { root($0) }
                    .navigationDestination(for: Session.self) { SessionView(session: $0) }
            }
            .id(spot)
        }
        .focusedSceneValue(\.place, selection)
        .onChange(of: model.board.chief != nil) { _, supported in
            if !supported, spot == .chief { spot = .today }
        }
        #else
        TabView(selection: Binding { spot ?? .today } set: { selection.wrappedValue = $0 }) {
            ForEach(Spot.phoneTabs(hasChief: model.board.chief != nil), id: \.self) { item in
                Tab(item.tabTitle, systemImage: item.symbol, value: item) {
                    NavigationStack(path: path(item)) {
                        root(item)
                            .navigationDestination(for: Spot.self) { root($0) }
                            .navigationDestination(for: Session.self) { SessionView(session: $0) }
                            .toolbar {
                                if item == .today {
                                    ToolbarItem(placement: .primaryAction) {
                                        Button("Settings", systemImage: "gearshape") { showSettings = true }
                                    }
                                }
                            }
                    }
                }
                .badge(item == .today ? model.visibleNeeds.count : item == .chief ? (model.board.chief?.on == true ? model.board.chief?.waiting ?? 0 : 0) : 0)
            }
        }
        .tint(Look.brand)
        .onChange(of: model.board.chief != nil) { _, supported in
            if !supported, spot == .chief { spot = .today }
        }
        #endif
    }

    private var selection: Binding<Spot?> {
        Binding { spot } set: { target in
            guard target != spot else { return }
            if model.chiefSettingsDirty { leavingFor = target; confirmingLeave = true }
            else { spot = target }
        }
    }

    private func path(_ spot: Spot) -> Binding<NavigationPath> {
        Binding { paths[spot] ?? NavigationPath() } set: { paths[spot] = $0 }
    }

    @ViewBuilder private func root(_ spot: Spot) -> some View {
        switch spot {
        case .today: TodayView()
        case .chief: ChiefView()
        case .chiefSettings: ChiefSettingsView()
        case .chiefBrain: ChiefBrainView()
        case .chiefHistory:
            #if os(macOS)
            ChiefHistoryView()
            #else
            EmptyView()
            #endif
        case .tasks: TasksView()
        case .chat: ChatScreen(target: .board("main"), title: "All projects").id("main")
        case .projects: ProjectsView()
        case .library: LibraryView()
        case .machines: MachinesView()
        case .settings: SettingsView(isSheet: false)
        case .project(let id): ProjectView(id: id)
        }
    }
}

extension Session: Hashable {
    static func == (a: Self, b: Self) -> Bool { a.at == b.at }
    func hash(into hasher: inout Hasher) { hasher.combine(at) }
}

struct ProblemBar: View {
    @Environment(BoardModel.self) private var model
    var body: some View {
        if let problem = model.problem {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Look.warn).accessibilityHidden(true)
                Text(problem).font(Look.secondary).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if model.board.at > 0 { Ago(at: model.board.at) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Look.warnSoft, in: .rect(cornerRadius: 16))
        }
    }
}
