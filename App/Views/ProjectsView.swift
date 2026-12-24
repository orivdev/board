import OrivDesign
import SwiftUI

struct ProjectRow: View {
    var project: Project
    var body: some View {
        NavigationLink(value: Spot.project(project.id)) {
            HStack(spacing: OrivSpacing.medium) {
                ProjectTile(name: project.name, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(project.name).font(Look.name).foregroundStyle(Look.ink)
                        Spacer(minLength: OrivSpacing.small)
                        if project.updatedAt > 0 { Ago(at: project.updatedAt) }
                    }
                    if !project.line.isEmpty { Text(project.line).font(.subheadline).foregroundStyle(Look.ink3).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Chevron()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// What a project is doing and how far along it is, short enough to read twelve of them.
struct ProjectCard: View {
    @Environment(BoardModel.self) private var model
    var project: Project

    var body: some View {
        NavigationLink(value: Spot.project(project.id)) {
            VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                HStack(spacing: OrivSpacing.medium) {
                    ProjectTile(name: project.name, size: 32)
                    Text(project.name).font(Look.name).foregroundStyle(Look.ink).lineLimit(1)
                    Spacer(minLength: OrivSpacing.small)
                    Standing(project: project)
                }
                VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                    Text(project.line).font(.body).foregroundStyle(Look.ink).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    LiveStep(text: project.doing, color: Look.hue(project.name))
                }
                if let layer = model.board.layer { ForEach(Array(layer.jobs.filter { belongs($0.project, to: project) }.enumerated()), id: \.offset) { JobLine(job: $0.element) } }
                Spacer(minLength: 0)
                HStack { TaskCount(project: project); Spacer(minLength: OrivSpacing.small); Ago(at: project.updatedAt) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .solidCard().contentShape(.rect(cornerRadius: Look.card))
        }
        .buttonStyle(.plain)
    }
}

/// Where a project stands, in the same words everywhere.
struct Standing: View {
    @Environment(BoardModel.self) private var model
    var project: Project
    var body: some View {
        if project.state != "running", model.board.needs.contains(where: { $0.project == project.id }) { Tag("Needs you", symbol: "exclamationmark.circle.fill", tone: .warn) } else {
            switch project.state {
            case "running": Tag("Working", symbol: "circle.fill", tone: .brand)
            case "waiting": Tag("Waiting", symbol: "hourglass")
            default: Tag("Idle")
            }
        }
    }
}

/// Cards in rows of equal height.
struct CardGrid: View {
    var projects: [Project]
    var columns: Int
    var body: some View {
        Grid(horizontalSpacing: OrivSpacing.medium, verticalSpacing: OrivSpacing.medium) {
            ForEach(Array(stride(from: 0, to: projects.count, by: columns)), id: \.self) { row in
                GridRow(alignment: .top) {
                    ForEach(0..<columns, id: \.self) { column in
                        if row + column < projects.count { ProjectCard(project: projects[row + column]) } else { Color.clear.gridCellUnsizedAxes(.vertical) }
                    }
                }
            }
        }
    }
}

struct ProjectsView: View {
    @Environment(BoardModel.self) private var model
    @State private var starting = false
    @State private var width: CGFloat = 0

    var body: some View {
        let quiet = model.board.projects.filter { $0.state == "quiet" }
        let active = model.board.projects.filter { $0.state != "quiet" }
        Screen(title: "\(model.board.projects.count) projects", lede: "\(active.count) active in the last 3 days, on \(model.board.machines.count) \(model.board.machines.count == 1 ? "computer" : "computers")") {
            ProblemBar()
            ForEach(model.board.busy.filter { $0.hasPrefix("new:") }, id: \.self) { name in
                HStack { ProgressView().controlSize(.small); Text("Creating \(name.dropFirst(4))…").foregroundStyle(Look.ink2) }.solidCard()
            }
            ForEach(model.board.failed.filter { $0.name.hasPrefix("new:") }, id: \.self) { Text("\($0.name.dropFirst(4)) was not created. \($0.value)").foregroundStyle(Look.bad).solidCard() }
            if !active.isEmpty { CardGrid(projects: active, columns: max(1, min(3, Int(width / 300)))).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 } }
            if !quiet.isEmpty { SectionBox("Quiet", note: "Nothing in the last 3 days") { Panel { ForEach(quiet) { ProjectRow(project: $0) } } } }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Projects").toolbarTitleDisplayModeInline()
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) { NavigationLink("Library", value: Spot.library) }
            #endif
            ToolbarItem(placement: .primaryAction) { Button("New project", systemImage: "plus") { starting = true }.keyboardShortcut("n") }
        }
        .sheet(isPresented: $starting) { NewProjectView() }
    }
}

struct ProjectView: View {
    enum Part: String, CaseIterable { case overview = "Overview", tasks = "Tasks", chat = "Chat", design = "Design" }

    @Environment(BoardModel.self) private var model
    var id: String
    @State var part: Part = .overview
    @State private var adding = false

    var body: some View {
        if let project = model.project(id) {
            Group {
                switch part {
                case .overview: overview(project)
                case .tasks: tasks(project)
                case .chat: ChatScreen(target: .board(project.id), title: project.name)
                case .design: design(project)
                }
            }
            #if os(macOS)
            .toolbar { ToolbarItem(placement: .principal) { parts } }
            #else
            .toolbar(removing: part == .overview ? .title : nil)
            .safeAreaBar(edge: .top) { parts.padding(.horizontal, OrivSpacing.large).padding(.bottom, OrivSpacing.small) }
            #endif
            .toolbar { if part == .tasks { ToolbarItem(placement: .primaryAction) { Button("Add task", systemImage: "plus") { adding = true } } } }
            .sheet(isPresented: $adding) { AddTaskView(project: project.id) }
            .navigationTitle(project.name).toolbarTitleDisplayModeInline()
        } else {
            ContentUnavailableView("This project is not on the Board", systemImage: "square.stack", description: Text("It may have been archived in T3 Code."))
        }
    }

    #if os(iOS)
    private let phone = true
    #else
    private let phone = false
    #endif

    private var parts: some View {
        Picker("Part", selection: $part.animation(.snappy)) { ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden()
    }

    private func overview(_ project: Project) -> some View {
        Screen(title: "", tint: Look.hue(project.name), barred: phone) {
            header(project)
            ProblemBar()
            Columns {
                let mine = model.board.needs.filter { $0.project == project.id }
                if !mine.isEmpty { SectionBox("Needs you") { ForEach(mine) { NeedRow(need: $0, showsProject: false).askCard() } } }
                if let layer = model.board.layer, layer.jobs.contains(where: { belongs($0.project, to: project) }) {
                    SectionBox("Heavy jobs", note: "Taking turns through Oriv Layer") { LayerJobs(layer: layer, only: project) }
                }
            } lead: {
                sessions(project)
            } main: {
                let updates = model.board.updates.filter { $0.project == project.id }.prefix(5)
                if !updates.isEmpty {
                    SectionBox("What the agents said") {
                        Panel {
                            ForEach(updates) { update in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack { Text(agentName(update.agent)).font(.caption).foregroundStyle(Look.ink3); Spacer(); Ago(at: update.at) }
                                    Text(update.text).font(.subheadline).foregroundStyle(Look.ink2).textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            } side: {
                if !project.pulls.isEmpty { pulls(project) }
                if !project.shipped.isEmpty { SectionBox("Shipped this week") { ShippedList(items: project.shipped.map { (project, $0) }, showsProject: false, limit: 5) } }
            }
        }
        .refreshable { await model.refresh() }
    }

    private func header(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.large) {
            HStack(spacing: OrivSpacing.large) {
                ProjectTile(name: project.name, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    let machines = Set(project.places.map(\.machine)).sorted().joined(separator: ", ")
                    Text("On \(machines)").font(.subheadline).foregroundStyle(Look.ink3)
                }
            }
            VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                if let summary = project.summary {
                    Text(summary.status).font(.title3).foregroundStyle(Look.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 720, alignment: .leading)
                    LiveStep(text: project.doing, color: Look.hue(project.name), lines: nil)
                    if !project.tasks.isEmpty {
                        Button { withAnimation(.snappy) { part = .tasks } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                (phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                                    Text(summary.goal.isEmpty ? "Tasks" : "Goal: \(summary.goal)").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink2).multilineTextAlignment(.leading)
                                    if !phone { Spacer() }
                                    HStack { Text("\(project.done) of \(project.tasks.count) tasks done").font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit(); if phone { Spacer() }; Chevron() }
                                }
                                Bar(part: project.progress, color: Look.hue(project.name))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        Text("Written by \(agentName(summary.agent)) \(summary.at.date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(Look.ink3)
                        Spacer()
                        WorkButton(title: "Refresh", name: "summary:\(project.id)") { try await model.summarise(project) }
                    }
                } else {
                    Text(project.now.isEmpty ? "No recent activity" : project.now).font(.title3).foregroundStyle(Look.ink2)
                    LiveStep(text: project.doing, color: Look.hue(project.name))
                    if project.sessions.isEmpty { Button("Start in Chat", systemImage: "bubble.left.and.text.bubble.right") { withAnimation(.snappy) { part = .chat } }.buttonStyle(.glass) } else {
                        WorkButton(title: "Write a summary and its tasks", name: "summary:\(project.id)") { try await model.summarise(project) }
                    }
                }
                WorkNote(name: "summary:\(project.id)")
            }
            .solidCard()
        }
    }

    private func tasks(_ project: Project) -> some View {
        Screen(title: project.tasks.isEmpty ? "No tasks yet" : "\(project.done) of \(project.tasks.count) done", lede: project.tasks.isEmpty ? "Tasks appear here once an agent has read the sessions, or when you add one." : project.summary?.goal, tint: Look.hue(project.name), width: 760, barred: phone) {
            if !project.tasks.isEmpty { Bar(part: project.progress, color: Look.hue(project.name)) }
            TaskGroups(projects: [project])
            if project.tasks.isEmpty, !project.sessions.isEmpty { WorkButton(title: "Read the tasks from the sessions", name: "summary:\(project.id)") { try await model.summarise(project) } }
            WorkNote(name: "summary:\(project.id)")
            if project.tasks.isEmpty { Button("Add task", systemImage: "plus") { adding = true }.buttonStyle(.glass) }
        }
        .refreshable { await model.refresh() }
    }

    private func pulls(_ project: Project) -> some View {
        SectionBox("Changes being checked") {
            Panel {
                ForEach(project.pulls) { pull in
                    HStack(alignment: .firstTextBaseline) {
                        if let url = URL(string: pull.url), url.scheme == "https" { Link(destination: url) { Text(Shipped(kind: "", title: pull.title, url: "", at: 0).words).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.leading) } }
                        Spacer()
                        Tag(checks: pull.checks)
                        Away()
                    }
                }
            }
        }
    }

    @ViewBuilder private func sessions(_ project: Project) -> some View {
        if !project.sessions.isEmpty { SectionBox("Who is doing what") {
            Panel {
                ForEach(project.sessions) { session in
                    NavigationLink(value: session) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) { Text(session.title).font(Look.name).foregroundStyle(Look.ink).multilineTextAlignment(.leading); Spacer(); Tag(state: session.state) }
                            let text = session.about.isEmpty ? session.last : session.about
                            if !text.isEmpty { Text(text).font(.subheadline).foregroundStyle(Look.ink2).lineLimit(3).multilineTextAlignment(.leading) }
                            LiveStep(text: session.doing, color: Look.hue(project.name))
                            HStack(spacing: OrivSpacing.small) {
                                Text("\(agentName(session.agent)) on \(session.machine)")
                                if session.helpers > 0 { Text("with \(session.helpers) \(session.helpers == 1 ? "helper" : "helpers")") }
                                Spacer()
                                Ago(at: session.updatedAt)
                                Chevron()
                            }
                            .font(.caption).foregroundStyle(Look.ink3)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        } }
    }

    private func design(_ project: Project) -> some View {
        Screen(title: "Design and tools", tint: Look.hue(project.name), width: 760, barred: phone) {
            SectionBox("Design system") {
                if let design = project.design { DesignCard(design: design) } else {
                    Panel { Text("Not read yet. An agent reads the design files on GitHub and describes the colours, type and parts.").foregroundStyle(Look.ink2) }
                }
                WorkNote(name: "design:\(project.id)")
            } trailing: {
                WorkButton(title: project.design == nil ? "Read it" : "Read again", name: "design:\(project.id)") { try await model.readDesign(project) }
            }
            SectionBox("Tools and technologies", note: "Read from the code") {
                if project.stack.isEmpty { Panel { Text("Nothing found yet.").foregroundStyle(Look.ink3) } } else { FactsPanel(facts: project.stack) }
            }
            if !project.stack.isEmpty || project.design != nil {
                Button("Save for new projects", systemImage: "square.and.arrow.down") {
                    var library = model.board.library
                    if !project.stack.isEmpty {
                        library.stacks.removeAll { $0.id == project.id }
                        library.stacks.insert(Stack(id: project.id, name: "Like \(project.name)", parts: project.stack), at: 0)
                    }
                    if let design = project.design {
                        library.designs.removeAll { $0.id == project.id }
                        library.designs.insert(SavedDesign(id: project.id, name: project.name, design: design), at: 0)
                    }
                    Task { _ = await model.attempt { try await model.save(library) } }
                }
                .buttonStyle(.glass)
            }
        }
    }
}

/// Oriv Layer names a project by its folder.
func belongs(_ folder: String, to project: Project) -> Bool {
    let names = project.places.map { URL(filePath: $0.path).lastPathComponent } + [project.name, project.repo.split(separator: "/").last.map(String.init) ?? ""]
    return names.contains { $0.localizedCaseInsensitiveCompare(folder) == .orderedSame }
}

struct FactsPanel: View {
    var facts: [Fact]
    var body: some View {
        Panel {
            ForEach(facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.large) {
                    Text(fact.name).foregroundStyle(Look.ink3).frame(width: 92, alignment: .leading)
                    Text(fact.value).foregroundStyle(Look.ink).textSelection(.enabled)
                }
                .font(.body).accessibilityElement(children: .combine)
            }
        }
    }
}

struct DesignCard: View {
    var design: Design
    var body: some View {
        Panel {
            Text(design.summary).font(.body).foregroundStyle(Look.ink).frame(maxWidth: 680, alignment: .leading)
            if !design.colors.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .topLeading)], alignment: .leading, spacing: OrivSpacing.medium) {
                    ForEach(design.colors, id: \.self) { swatch in
                        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                            RoundedRectangle(cornerRadius: 8).fill(Color(text: swatch.hex) ?? .clear).frame(height: 40).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.line) }
                            Text(swatch.name).font(.caption).foregroundStyle(Look.ink)
                            Text(swatch.hex).font(.caption.monospaced()).foregroundStyle(Look.ink3).textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ForEach([("Type", design.typography), ("Spacing", design.spacing), ("Parts", design.components.joined(separator: "\n"))].filter { !$0.1.isEmpty }, id: \.0) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.0).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink3)
                    Text(row.1).font(.body).foregroundStyle(Look.ink)
                }
            }
        }
    }
}

/// A button for work the Board does in the background.
struct WorkButton: View {
    @Environment(BoardModel.self) private var model
    var title: String
    var name: String
    var work: () async throws -> Void

    var body: some View {
        if model.board.busy.contains(name) {
            HStack(spacing: OrivSpacing.small) { ProgressView().controlSize(.small); Text("Working…").font(.subheadline).foregroundStyle(Look.ink3) }
        } else {
            Button(title) { Task { _ = await model.attempt(work) } }.buttonStyle(.glass)
        }
    }
}

struct WorkNote: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var body: some View {
        if let failed = model.board.failed.first(where: { $0.name == name }) { Text("That didn't work. \(failed.value)").font(.subheadline).foregroundStyle(Look.bad) }
    }
}

/// One heavy job, with how far it is through its usual time.
struct JobLine: View {
    var job: Layer.Job
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: job.state == "running" ? "hammer.fill" : "hourglass").imageScale(.small).foregroundStyle(Look.ink3).accessibilityHidden(true)
                Text(job.state == "running" ? "\(job.label), \(job.ranMs.span)\(job.usualMs > 0 ? " of about \(job.usualMs.span)" : "")" : "\(job.label) waits for its turn, \(job.waitedMs.span)")
                    .font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit()
            }
            if job.state == "running", job.usualMs > 0 { Bar(part: job.ranMs / job.usualMs) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SessionView: View {
    var session: Session
    var body: some View { ChatScreen(target: .thread(session.at), title: session.title) }
}
