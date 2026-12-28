import OrivDesign
import SwiftUI

/// The places in the app.
enum Spot: Hashable {
    case today, chief, chiefSettings, chiefBrain, chiefHistory, tasks, chat, projects, library, machines, project(String)

    #if os(macOS)
    static func main(hasChief: Bool) -> [Spot] {
        [.today] + (hasChief ? [.chief] : []) + [.tasks, .chat, .projects, .library, .machines]
    }

    static func commands(hasChief: Bool) -> [Spot] {
        main(hasChief: false) + (hasChief ? [.chief] : [])
    }
    #else
    /// A phone has room for five tabs. The library opens from Projects, where it's used.
    static let main: [Spot] = [.today, .tasks, .chat, .projects, .machines]
    #endif

    var title: String {
        switch self {
        case .today: "Today"
        case .chief: "Chief of staff"
        case .chiefSettings: "Chief settings"
        case .chiefBrain: "What it knows"
        case .chiefHistory: "Learn from history"
        case .tasks: "Tasks"
        case .chat: "Chat"
        case .projects, .project: "Projects"
        case .library: "Library"
        case .machines: "Machines"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .chief, .chiefSettings, .chiefBrain, .chiefHistory: "list.bullet.rectangle"
        case .tasks: "checklist"
        case .chat: "bubble.left.and.text.bubble.right"
        case .projects, .project: "square.stack"
        case .library: "swatchpalette"
        case .machines: "desktopcomputer"
        }
    }
}

struct RootView: View {
    @Environment(BoardModel.self) private var model
    @State var spot: Spot? = .today
    @State private var paths: [Spot: NavigationPath] = [:]
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .unpaired: ConnectView()
            case .connecting:
                VStack(spacing: OrivSpacing.large) {
                    ProgressView()
                    Text(model.problem ?? "Reaching the Board…").foregroundStyle(Look.ink2)
                    if model.problem != nil { Button("Disconnect") { model.disconnect() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background { Backdrop() }
            case .ready: places
            }
        }
        .tint(Look.brand).buttonBorderShape(.capsule)
        .task {
            #if os(macOS)
            await model.pairFromLaunch()
            #endif
            await model.follow()
        }
        .alert("That didn't work", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }) {} message: { Text(model.notice ?? "") }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private var places: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $spot) {
                Section {
                    ForEach(Spot.main(hasChief: model.board.chief != nil), id: \.self) { item in
                        Label(item.title, systemImage: item.symbol).badge(item == .today ? model.board.needs.count : 0).tag(item)
                    }
                }
                Section("Projects") {
                    ForEach(model.board.projects.filter { $0.state != "quiet" }) { project in
                        HStack(spacing: OrivSpacing.small) {
                            ProjectTile(name: project.name, size: 20)
                            Text(project.name).lineLimit(1)
                            Spacer()
                            if project.state == "running" { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(Look.hue(project.name)).accessibilityLabel("Working") } else if project.state == "waiting" { Image(systemName: "hourglass").font(.caption2).foregroundStyle(.tertiary).accessibilityLabel("Waiting") }
                        }
                        .tag(Spot.project(project.id))
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
            .safeAreaInset(edge: .bottom) {
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(Look.ink2).padding(OrivSpacing.large).keyboardShortcut(",")
            }
        } detail: {
            NavigationStack(path: path(spot ?? .today)) {
                root(spot ?? .today).navigationDestination(for: Spot.self) { root($0) }.navigationDestination(for: Session.self) { SessionView(session: $0) }
            }
            .id(spot)
        }
        .focusedSceneValue(\.place, $spot)
        .onChange(of: model.board.chief != nil) { _, supported in
            if !supported, spot == .chief { spot = .today }
        }
        #else
        TabView(selection: Binding { spot ?? .today } set: { spot = $0 }) {
            ForEach(Spot.main, id: \.self) { item in
                Tab(item.title, systemImage: item.symbol, value: item) {
                    NavigationStack(path: path(item)) {
                        root(item)
                            .navigationDestination(for: Spot.self) { root($0) }
                            .navigationDestination(for: Session.self) { SessionView(session: $0) }
                            .toolbar { if item == .today { ToolbarItem { Button("Settings", systemImage: "gearshape") { showSettings = true } } } }
                    }
                }
                .badge(item == .today ? model.board.needs.count : 0)
            }
        }
        #endif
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
        case .project(let id): ProjectView(id: id)
        }
    }
}

extension Session: Hashable {
    static func == (a: Self, b: Self) -> Bool { a.at == b.at }
    func hash(into hasher: inout Hasher) { hasher.combine(at) }
}

/// Says when the picture may be old.
struct ProblemBar: View {
    @Environment(BoardModel.self) private var model
    var body: some View {
        if let problem = model.problem {
            HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.small) {
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                Text(problem)
                Spacer(minLength: 0)
                if model.board.at > 0 { Ago(at: model.board.at) }
            }
            .font(.subheadline).foregroundStyle(Look.warn)
            .padding(OrivSpacing.medium).background(Look.warnSoft, in: .rect(cornerRadius: Look.inner))
        }
    }
}
