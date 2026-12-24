import OrivDesign
import SwiftUI

/// The places in the app.
enum Spot: Hashable {
    case today, chat, projects, library, machines, project(String)

    static let main: [Spot] = [.today, .chat, .projects, .library, .machines]

    var title: String {
        switch self {
        case .today: "Today"
        case .chat: "Chat"
        case .projects, .project: "Projects"
        case .library: "Library"
        case .machines: "Machines"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .chat: "bubble.left.and.text.bubble.right"
        case .projects, .project: "square.stack"
        case .library: "swatchpalette"
        case .machines: "desktopcomputer"
        }
    }
}

struct RootView: View {
    @Environment(BoardModel.self) private var model
    @State private var spot: Spot? = .today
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
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.canvas)
            case .ready: places
            }
        }
        .tint(Look.brand)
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
                    ForEach(Spot.main, id: \.self) { item in
                        Label(item.title, systemImage: item.symbol).badge(item == .today ? model.board.needs.count : 0).tag(item)
                    }
                }
                Section("Projects") {
                    ForEach(model.board.projects.filter { $0.state != "quiet" }) { project in
                        HStack(spacing: OrivSpacing.small) {
                            ProjectTile(name: project.name, size: 20)
                            Text(project.name).lineLimit(1)
                            Spacer()
                            if project.state == "running" { Circle().fill(Look.brand).frame(width: 7, height: 7).accessibilityLabel("Running") }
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
            .font(OrivType.detail).foregroundStyle(Look.warn)
            .padding(OrivSpacing.medium).background(Look.warnSoft, in: .rect(cornerRadius: OrivRadius.control))
        }
    }
}
