import OrivDesign
import SwiftUI

struct Standing: View {
    @Environment(BoardModel.self) private var model
    var project: Project

    var body: some View {
        if project.state != "running", model.visibleNeeds.contains(where: { $0.project == project.id }) {
            Tag("Needs you", tone: .warn)
        } else {
            switch project.state {
            case "running": Tag("Working", tone: .brand)
            case "waiting": Tag("Waiting")
            default: Tag("Idle")
            }
        }
    }
}

struct ProjectsView: View {
    @Environment(BoardModel.self) private var model
    @State private var starting = false
    @State private var width: CGFloat = 0

    var body: some View {
        let needingIds = Set(model.visibleNeeds.compactMap { $0.project.isEmpty ? nil : $0.project })
        let needing = model.board.projects.filter { needingIds.contains($0.id) }
        let quiet = model.board.projects.filter { $0.state == "quiet" && !needingIds.contains($0.id) }
        let active = model.board.projects.filter { $0.state != "quiet" && !needingIds.contains($0.id) }
        let activeTotal = needing.count + active.count
        let machineCount = model.board.machines.count
        let workingCount = active.count { $0.state == "running" }
        let waitingCount = active.count { $0.state == "waiting" }

        Screen(
            title: "\(model.board.projects.count) projects",
            lede: "\(activeTotal) active in the last 3 days, on \(machineCount) \(machineCount == 1 ? "machine" : "machines").",
            barTitle: "Projects"
        ) {
            ProblemBar()
            #if os(iOS)
            phoneQuickLinks
            #endif
            ForEach(model.board.busy.filter { $0.hasPrefix("new:") }, id: \.self) { name in
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Creating \(name.dropFirst(4))…").font(Look.body).foregroundStyle(Look.ink2) }.tonalBand()
            }
            ForEach(model.board.failed.filter { $0.name.hasPrefix("new:") }, id: \.self) {
                AlertBanner(text: "\($0.name.dropFirst(4)) was not created. \($0.value)")
            }

            if !needing.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("Needs you").font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                        Tag("\(needing.count)", tone: .warn)
                    }
                    FocusSheet {
                        ForEach(needing) { project in
                            NavigationLink(value: Spot.project(project.id)) { neededRow(project) }.buttonStyle(.plain)
                        }
                    }
                }
            }

            if !active.isEmpty {
                let note = [workingCount > 0 ? "\(workingCount) working" : nil, waitingCount > 0 ? "\(waitingCount) waiting" : nil].compactMap { $0 }.joined(separator: ", ")
                OpenSection("Active") { activeGrid(active) } trailing: {
                    if !note.isEmpty { Text(note).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit() }
                }
            }

            if !quiet.isEmpty {
                OpenSection("Quiet") { quietGrid(quiet) } trailing: {
                    Text("\(quiet.count) \(quiet.count == 1 ? "project" : "projects")").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                }
            }
        } trailing: {
            #if os(macOS)
            Button("New project", systemImage: "plus") { starting = true }.mainButton().keyboardShortcut("n")
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .refreshable { await model.refresh() }
        #if os(iOS)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("New project", systemImage: "plus") { starting = true }.keyboardShortcut("n") } }
        #endif
        .sheet(isPresented: $starting) { NewProjectView() }
    }

    #if os(iOS)
    private var phoneQuickLinks: some View {
        let machineAlert = model.board.machines.contains { $0.state == "low" || $0.state == "away" }
        return HStack(spacing: 10) {
            quickLink("Library", symbol: "book.closed", spot: .library, alert: false)
            quickLink("Machines", symbol: "desktopcomputer", spot: .machines, alert: machineAlert)
        }
    }

    private func quickLink(_ title: String, symbol: String, spot: Spot, alert: Bool) -> some View {
        NavigationLink(value: spot) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(Look.brand)
                Text(title).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.ink)
                if alert { Circle().fill(Look.warn).frame(width: 7, height: 7).accessibilityLabel("Needs attention") }
                Spacer(minLength: 4)
                Chevron()
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Look.band, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
    #endif

    private func neededRow(_ project: Project) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    ProjectDot(name: project.name, size: 8)
                    Text(project.name).font(Look.name).foregroundStyle(Look.ink)
                    Tag("Needs you", tone: .warn)
                }
                if !project.line.isEmpty {
                    Text(project.line).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(2).multilineTextAlignment(.leading)
                }
                #if os(iOS)
                if !project.tasks.isEmpty { TaskCount(project: project).padding(.top, 2) }
                #endif
            }
            Spacer(minLength: 8)
            #if os(macOS)
            if !project.tasks.isEmpty { Text("\(project.done) of \(project.tasks.count) tasks").font(Look.secondary).foregroundStyle(Look.ink3).monospacedDigit() }
            #endif
            Chevron()
        }
        .contentShape(.rect)
    }

    private func activeGrid(_ projects: [Project]) -> some View {
        let cols: Int = {
            #if os(iOS)
            1
            #else
            width >= 1120 ? 3 : width >= 660 ? 2 : 1
            #endif
        }()
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 36, alignment: .top), count: cols), alignment: .leading, spacing: 0) {
            ForEach(projects) { project in
                NavigationLink(value: Spot.project(project.id)) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            ProjectDot(name: project.name, size: 8, hollow: project.state == "waiting")
                            Text(project.name).font(Look.name).foregroundStyle(Look.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Standing(project: project)
                        }
                        if !project.line.isEmpty {
                            Text(project.line).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        if !project.doing.isEmpty, project.doing != project.line {
                            LiveStep(text: project.doing, color: Look.hue(project.name), lines: 1)
                        }
                        HStack(spacing: 8) {
                            TaskCount(project: project)
                            Spacer(minLength: 8)
                            if project.updatedAt > 0 { Ago(at: project.updatedAt) }
                        }
                        Rectangle().fill(Look.line).frame(height: 0.5).padding(.top, 6)
                    }
                    .padding(.top, 12).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func quietGrid(_ projects: [Project]) -> some View {
        let cols: Int = {
            #if os(iOS)
            1
            #else
            width >= 720 ? 3 : width >= 480 ? 2 : 1
            #endif
        }()
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 28, alignment: .top), count: cols), alignment: .leading, spacing: 0) {
            ForEach(projects) { project in
                NavigationLink(value: Spot.project(project.id)) {
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            ProjectDot(name: project.name, size: 7)
                            Text(project.name).font(Look.body.weight(.medium)).foregroundStyle(Look.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            if project.updatedAt > 0 { Ago(at: project.updatedAt) }
                        }
                        .padding(.vertical, 10)
                        Rectangle().fill(Look.line).frame(height: 0.5)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ProjectView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    enum Part: String, CaseIterable { case overview = "Overview", tasks = "Tasks", chat = "Chat", design = "Design" }

    @Environment(BoardModel.self) private var model
    @Environment(\.openURL) private var openURL
    var id: String
    @State var part: Part = .overview
    @State private var adding = false
    @State private var width: CGFloat = 0

    #if os(iOS)
    private let phone = true
    #else
    private let phone = false
    #endif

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
            .toolbar { if part != .overview { ToolbarItem(placement: .principal) { parts } } }
            #else
            .safeAreaBar(edge: .top) { parts.padding(.horizontal, 18).padding(.bottom, 8) }
            #endif
            .toolbar { if part == .tasks { ToolbarItem(placement: .primaryAction) { Button("Add task", systemImage: "plus") { adding = true } } } }
            .sheet(isPresented: $adding) { AddTaskView(project: project.id) }
        } else {
            ContentUnavailableView("This project is not on the Board", systemImage: "square.3.layers.3d", description: Text("It may have been archived in T3 Code."))
        }
    }

    private var parts: some View {
        Picker("Part", selection: $part.animation(reduceMotion ? nil : .snappy)) {
            ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden()
        #if os(macOS)
        .frame(maxWidth: 320)
        #endif
    }

    private func overview(_ project: Project) -> some View {
        let mine = model.visibleNeeds.filter { $0.project == project.id }
        let updates = Array(model.board.updates.filter { $0.project == project.id }.prefix(5))
        return Screen(title: "", barTitle: project.name, backTitle: "Projects", barred: phone) {
            header(project)
            ProblemBar()
            if !mine.isEmpty { FocusSheet { ForEach(mine, id: \.identity) { NeedRow(need: $0, showsProject: false) } } }
            summaryBand(project)
            if let layer = model.board.layer, layer.jobs.contains(where: { belongs($0.project, to: project) }) {
                OpenSection("Heavy jobs", note: "Taking turns through Oriv Layer") { LayerJobs(layer: layer, only: project) }
            }
            SplitColumns {
                sessions(project)
                if !updates.isEmpty { agentUpdates(updates) }
            } right: {
                if !project.shipped.isEmpty {
                    OpenSection("Shipped this week") {
                        ShippedList(items: project.shipped.map { (project, $0) }, showsProject: false, limit: 5)
                    } trailing: { Text("\(project.shipped.count)").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit() }
                }
                if !project.pulls.isEmpty || project.design != nil { designAndChecks(project) }
            }
        }
        .refreshable { await model.refresh() }
    }

    private func header(_ project: Project) -> some View {
        let machines = Set(project.places.map(\.machine)).sorted().joined(separator: " and ")
        let titleBlock = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                ProjectDot(name: project.name, size: 12)
                Text(project.name).font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
            }
            if !machines.isEmpty { Text("On \(machines)").font(Look.secondary).foregroundStyle(Look.ink3) }
        }
        return Group {
            #if os(macOS)
            if width > 0 && width < 600 {
                VStack(alignment: .leading, spacing: 12) { parts; titleBlock }
            } else {
                HStack(alignment: .top, spacing: 16) { titleBlock; Spacer(minLength: 8); parts }
            }
            #else
            titleBlock
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func summaryBand(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let summary = project.summary {
                Text(summary.status).font(Look.body).foregroundStyle(Look.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 700, alignment: .leading)
                LiveStep(text: project.doing, color: Look.hue(project.name), lines: nil)
                if !project.tasks.isEmpty {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { part = .tasks } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            (phone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))) {
                                Text(summary.goal.isEmpty ? "Tasks" : "Goal: \(summary.goal)")
                                    .font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink2).multilineTextAlignment(.leading)
                                if !phone { Spacer() }
                                HStack(spacing: 4) {
                                    Text("\(project.done) of \(project.tasks.count) tasks done")
                                        .font(Look.secondary.weight(.medium)).foregroundStyle(Look.brand).monospacedDigit()
                                    if phone { Spacer() }
                                    Chevron()
                                }
                            }
                            Bar(part: project.progress, color: Look.hue(project.name), height: 6)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                HStack(alignment: .center) {
                    Text("Written by \(agentName(summary.agent)), \(summary.at.date.formatted(.relative(presentation: .named)))")
                        .font(Look.small).foregroundStyle(Look.ink3)
                    Spacer()
                    WorkButton(title: "Refresh", name: "summary:\(project.id)") { try await model.summarise(project) }
                }
            } else {
                Text(project.now.isEmpty ? "No recent activity" : project.now).font(Look.body).foregroundStyle(Look.ink2)
                LiveStep(text: project.doing, color: Look.hue(project.name))
                if project.sessions.isEmpty {
                    Button("Start in Chat", systemImage: "bubble.left.and.text.bubble.right") { withAnimation(reduceMotion ? nil : .snappy) { part = .chat } }.secondaryButton()
                } else {
                    WorkButton(title: "Write a summary and its tasks", name: "summary:\(project.id)") { try await model.summarise(project) }
                }
            }
            WorkNote(name: "summary:\(project.id)")
        }
        .tonalBand(padding: 18)
    }

    @ViewBuilder private func sessions(_ project: Project) -> some View {
        if !project.sessions.isEmpty {
            OpenSection("Who is doing what") {
                OpenList {
                    ForEach(project.sessions) { session in
                        NavigationLink(value: session) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(session.title).font(Look.name).foregroundStyle(Look.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    Tag(state: session.state)
                                }
                                let text = session.about.isEmpty ? session.last : session.about
                                if !text.isEmpty { Text(text).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(3).multilineTextAlignment(.leading) }
                                LiveStep(text: session.doing, color: Look.hue(project.name))
                                HStack(spacing: 8) {
                                    Text("\(agentName(session.agent)) on \(session.machine)")
                                    if session.helpers > 0 { Text("with \(session.helpers) \(session.helpers == 1 ? "helper" : "helpers")") }
                                    Spacer()
                                    Ago(at: session.updatedAt)
                                    Chevron()
                                }
                                .font(Look.small).foregroundStyle(Look.ink3)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } trailing: {
                Text("\(project.sessions.count) \(project.sessions.count == 1 ? "session" : "sessions")").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
            }
        }
    }

    private func agentUpdates(_ updates: [Update]) -> some View {
        OpenSection("What the agents said") {
            OpenList {
                ForEach(updates) { update in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(agentName(update.agent)).font(Look.small).foregroundStyle(Look.ink3); Spacer(); Ago(at: update.at) }
                        Text(update.text).font(Look.secondary).foregroundStyle(Look.ink2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func designAndChecks(_ project: Project) -> some View {
        OpenSection("Design and checks") {
            OpenList {
                ForEach(project.pulls) { pull in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let url = URL(string: pull.url), url.scheme == "https" {
                            Button { openURL(url) } label: {
                                Text(Shipped(kind: "", title: pull.title, url: "", at: 0).words)
                                    .font(Look.body.weight(.medium)).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(.isLink)
                        } else {
                            Text(Shipped(kind: "", title: pull.title, url: "", at: 0).words).font(Look.body.weight(.medium)).foregroundStyle(Look.ink)
                        }
                        Spacer()
                        Tag(checks: pull.checks)
                        if URL(string: pull.url)?.scheme == "https" { Away() }
                    }
                }
                if let design = project.design {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { part = .design } } label: {
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                ForEach(design.colors.prefix(4), id: \.self) { swatch in
                                    RoundedRectangle(cornerRadius: 4).fill(Color(text: swatch.hex) ?? .clear)
                                        .frame(width: 16, height: 16).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Look.lineStrong) }
                                }
                            }
                            Text("Design system saved").font(Look.secondary).foregroundStyle(Look.ink2)
                            Spacer()
                            Chevron()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func tasks(_ project: Project) -> some View {
        Screen(
            title: project.tasks.isEmpty ? "No tasks yet" : "\(project.done) of \(project.tasks.count) done",
            lede: project.tasks.isEmpty ? "Tasks appear here once an agent has read the sessions, or when you add one." : project.summary?.goal,
            barTitle: project.name, backTitle: "Projects", width: 760, wideCap: false, barred: phone
        ) {
            if !project.tasks.isEmpty { Bar(part: project.progress, color: Look.hue(project.name)) }
            TaskGroups(projects: [project], split: false)
            if project.tasks.isEmpty, !project.sessions.isEmpty { WorkButton(title: "Read the tasks from the sessions", name: "summary:\(project.id)") { try await model.summarise(project) } }
            WorkNote(name: "summary:\(project.id)")
            if project.tasks.isEmpty { Button("Add task", systemImage: "plus") { adding = true }.secondaryButton() }
        }
        .refreshable { await model.refresh() }
    }

    private func design(_ project: Project) -> some View {
        Screen(title: "Design and tools", barTitle: project.name, backTitle: "Projects", width: 760, wideCap: false, barred: phone) {
            OpenSection("Design system") {
                if let design = project.design { DesignCard(design: design) } else {
                    Text("Not read yet. An agent reads the design files on GitHub and describes the colours, type and parts.")
                        .font(Look.body).foregroundStyle(Look.ink2).tonalBand()
                }
                WorkNote(name: "design:\(project.id)")
            } trailing: {
                WorkButton(title: project.design == nil ? "Read it" : "Read again", name: "design:\(project.id)") { try await model.readDesign(project) }
            }
            OpenSection("Tools and technologies", note: "Read from the code") {
                if project.stack.isEmpty { Text("Nothing found yet.").font(Look.secondary).foregroundStyle(Look.ink3) } else { FactsPanel(facts: project.stack) }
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
                .secondaryButton()
            }
        }
    }
}

func belongs(_ folder: String, to project: Project) -> Bool {
    let names = project.places.map { URL(filePath: $0.path).lastPathComponent } + [project.name, project.repo.split(separator: "/").last.map(String.init) ?? ""]
    return names.contains { $0.localizedCaseInsensitiveCompare(folder) == .orderedSame }
}

struct FactsPanel: View {
    var facts: [Fact]
    var body: some View {
        OpenList(rowPadding: 8) {
            ForEach(facts, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(fact.name).foregroundStyle(Look.ink3).frame(width: 96, alignment: .leading)
                    Text(fact.value).foregroundStyle(Look.ink).textSelection(.enabled)
                }
                .font(Look.secondary).accessibilityElement(children: .combine)
            }
        }
    }
}

struct DesignCard: View {
    var design: Design; var title: String?; var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(Look.name).foregroundStyle(Look.ink)
                    Spacer()
                    if let remove { Button("Remove", role: .destructive, action: remove).buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.bad) }
                }
            }
            Text(design.summary).font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
            if !design.colors.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), alignment: .topLeading)], alignment: .leading, spacing: 10) {
                    ForEach(design.colors, id: \.self) { swatch in
                        VStack(alignment: .leading, spacing: 4) {
                            RoundedRectangle(cornerRadius: 8).fill(Color(text: swatch.hex) ?? .clear)
                                .frame(height: 36).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.lineStrong) }
                            Text(swatch.name).font(Look.small.weight(.medium)).foregroundStyle(Look.ink).lineLimit(1)
                            Text(swatch.hex).font(Look.small.monospaced()).foregroundStyle(Look.ink3).textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ForEach([("Type", design.typography), ("Spacing", design.spacing), ("Parts", design.components.joined(separator: ", "))].filter { !$0.1.isEmpty }, id: \.0) { row in
                Text("\(Text("\(row.0): ").foregroundStyle(Look.ink3))\(Text(row.1).foregroundStyle(Look.ink2))")
                    .font(Look.small).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tonalBand(padding: 16)
    }
}

struct WorkButton: View {
    @Environment(BoardModel.self) private var model
    var title: String; var name: String; var work: () async throws -> Void
    var body: some View {
        if model.board.busy.contains(name) {
            HStack(spacing: OrivSpacing.small) { ProgressView().controlSize(.small); Text("Working…").font(Look.secondary).foregroundStyle(Look.ink3) }
        } else {
            Button(title) { Task { _ = await model.attempt(work) } }.secondaryButton()
        }
    }
}

struct WorkNote: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var body: some View {
        if let failed = model.board.failed.first(where: { $0.name == name }) { Text("That didn't work. \(failed.value)").font(Look.secondary).foregroundStyle(Look.bad) }
    }
}

struct JobLine: View {
    var job: Layer.Job; var color = Look.brandFill
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: job.state == "running" ? "hammer" : "hourglass").imageScale(.small).foregroundStyle(Look.ink3).accessibilityHidden(true)
                Text(job.state == "running" ? "\(job.label), \(job.ranMs.span)\(job.usualMs > 0 ? " of about \(job.usualMs.span)" : "")" : "\(job.label), waits for its turn, \(job.waitedMs.span)")
                    .font(Look.secondary).foregroundStyle(Look.ink3).monospacedDigit()
            }
            if job.state == "running", job.usualMs > 0 { Bar(part: job.ranMs / job.usualMs, color: color) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SessionView: View {
    var session: Session
    var body: some View { ChatScreen(target: .thread(session.at), title: session.title) }
}
