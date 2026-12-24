import OrivDesign
import SwiftUI

struct ProjectRow: View {
    var project: Project
    var body: some View {
        NavigationLink(value: Spot.project(project.id)) {
            HStack(spacing: OrivSpacing.medium) {
                ProjectTile(name: project.name, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(OrivType.headline).foregroundStyle(Look.ink)
                    if !project.now.isEmpty { Text(project.now).font(OrivType.detail).foregroundStyle(Look.ink3).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: OrivSpacing.small)
                if project.state != "quiet" { Tag(state: project.state) }
                Image(systemName: "chevron.right").font(OrivType.caption).foregroundStyle(Look.ink3).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct ProjectsView: View {
    @Environment(BoardModel.self) private var model
    @State private var starting = false

    var body: some View {
        let quiet = model.board.projects.filter { $0.state == "quiet" }
        let active = model.board.projects.filter { $0.state != "quiet" }
        Screen(title: "Projects", lede: "Found automatically from T3 Code on \(model.board.machines.count) machines.") {
            ProblemBar()
            ForEach(model.board.busy.filter { $0.hasPrefix("new:") }, id: \.self) { name in
                HStack { ProgressView().controlSize(.small); Text("Creating \(name.dropFirst(4))…").foregroundStyle(Look.ink2) }
            }
            ForEach(model.board.failed.filter { $0.name.hasPrefix("new:") }, id: \.self) { Text("\($0.name.dropFirst(4)) was not created. \($0.value)").foregroundStyle(Look.bad) }
            if !active.isEmpty { SectionBox("Active") { Panel { ForEach(active) { ProjectRow(project: $0) } } } }
            if !quiet.isEmpty { SectionBox("Quiet", note: "Nothing in the last 3 days") { Panel { ForEach(quiet) { ProjectRow(project: $0) } } } }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Projects").toolbarTitleDisplayModeInline()
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("New project", systemImage: "plus") { starting = true }.keyboardShortcut("n") } }
        .sheet(isPresented: $starting) { NewProjectView() }
    }
}

struct ProjectView: View {
    enum Part: String, CaseIterable { case overview = "Overview", chat = "Chat", sessions = "Sessions", design = "Design and stack" }

    @Environment(BoardModel.self) private var model
    var id: String
    @State var part: Part = .overview

    var body: some View {
        if let project = model.project(id) {
            VStack(spacing: 0) {
                Picker("Part", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0 == .design ? "Design" : $0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 520).padding(.horizontal, OrivSpacing.large).padding(.vertical, OrivSpacing.small)
                switch part {
                case .overview: overview(project)
                case .chat: ChatScreen(target: .board(project.id), title: project.name)
                case .sessions: sessions(project)
                case .design: design(project)
                }
            }
            .background(Look.canvas)
            .navigationTitle(project.name).toolbarTitleDisplayModeInline()
        } else {
            ContentUnavailableView("This project is not on the Board", systemImage: "square.stack", description: Text("It may have been archived in T3 Code."))
        }
    }

    private func overview(_ project: Project) -> some View {
        Screen(title: project.name, lede: project.repo.isEmpty ? project.places.map(\.machine).joined(separator: ", ") : "\(project.repo) on \(Set(project.places.map(\.machine)).sorted().joined(separator: ", "))") {
            ProblemBar()
            let mine = model.board.needs.filter { $0.project == project.id }
            if !mine.isEmpty { SectionBox("Needs you") { Panel { ForEach(mine) { NeedRow(need: $0) } } } }
            SectionBox("Where it stands") {
                Panel {
                    if let summary = project.summary {
                        Text(summary.status).font(OrivType.body).foregroundStyle(Look.ink).textSelection(.enabled)
                        list("Recently done", summary.done, "checkmark")
                        list("Next", summary.next, "arrow.right")
                        list("Blocked", summary.blocked, "pause")
                        Text("Written by \(agentName(summary.agent)) \(summary.at.date.formatted(.relative(presentation: .named)))").font(OrivType.caption).foregroundStyle(Look.ink3)
                    } else {
                        Text(project.now.isEmpty ? "Nothing has happened here lately." : project.now).foregroundStyle(Look.ink2)
                    }
                }
                WorkNote(name: "summary:\(project.id)")
            } trailing: {
                WorkButton(title: project.summary == nil ? "Write a summary" : "Refresh", name: "summary:\(project.id)") { try await model.summarise(project) }
            }
            if let jobs = model.board.layer?.jobs.filter({ belongs($0.project, to: project) }), !jobs.isEmpty, let layer = model.board.layer {
                SectionBox("Heavy jobs", note: "Oriv Layer on \(layer.machine)") { LayerJobs(layer: layer, only: project) }
            }
            if !project.pulls.isEmpty {
                SectionBox("Open pull requests") {
                    Panel {
                        ForEach(project.pulls) { pull in
                            HStack(alignment: .firstTextBaseline) {
                                if let url = URL(string: pull.url), url.scheme == "https" { Link(destination: url) { Text("#\(pull.number) \(pull.title)").lineLimit(2).multilineTextAlignment(.leading) } }
                                Spacer()
                                Tag(checks: pull.checks)
                            }
                        }
                    }
                }
            }
            let updates = model.board.updates.filter { $0.project == project.id }.prefix(6)
            if !updates.isEmpty {
                SectionBox("Updates") {
                    Panel {
                        ForEach(updates) { update in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack { Text(agentName(update.agent)).font(OrivType.caption).foregroundStyle(Look.ink3); Spacer(); Ago(at: update.at) }
                                Text(update.text).font(OrivType.body).foregroundStyle(Look.ink2).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func list(_ title: String, _ items: [String], _ symbol: String) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                Text(title).font(OrivType.sectionLabel).foregroundStyle(Look.ink3)
                ForEach(items, id: \.self) { item in
                    Label { Text(item).foregroundStyle(Look.ink) } icon: { Image(systemName: symbol).foregroundStyle(Look.brand).imageScale(.small) }.font(OrivType.body)
                }
            }
        }
    }

    private func sessions(_ project: Project) -> some View {
        Screen(title: "Sessions", lede: "Each one is a thread in T3 Code. Open one to read it or send it a message.") {
            if project.sessions.isEmpty { Text("No recent sessions.").foregroundStyle(Look.ink3) } else {
                Panel {
                    ForEach(project.sessions) { session in
                        NavigationLink(value: session) {
                            VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                                HStack(alignment: .firstTextBaseline) { Text(session.title).font(OrivType.headline).foregroundStyle(Look.ink); Spacer(); Tag(state: session.state) }
                                if !session.last.isEmpty { Text(session.last).font(OrivType.detail).foregroundStyle(Look.ink2).lineLimit(3).multilineTextAlignment(.leading) }
                                HStack(spacing: OrivSpacing.small) {
                                    Text("\(agentName(session.agent)) on \(session.machine)")
                                    if session.helpers > 0 { Text("\(session.helpers) \(session.helpers == 1 ? "helper" : "helpers") working") }
                                    Spacer()
                                    Ago(at: session.updatedAt)
                                }
                                .font(OrivType.caption).foregroundStyle(Look.ink3)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func design(_ project: Project) -> some View {
        Screen(title: "Design and stack") {
            SectionBox("Design system") {
                if let design = project.design { DesignCard(design: design) } else {
                    Panel { Text("Not read yet. An agent reads the design files on GitHub and describes the colours, type and parts.").foregroundStyle(Look.ink2) }
                }
                WorkNote(name: "design:\(project.id)")
            } trailing: {
                WorkButton(title: project.design == nil ? "Read it" : "Read again", name: "design:\(project.id)") { try await model.readDesign(project) }
            }
            SectionBox("Tech stack", note: "Read from the code") {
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
                    Task { if await model.attempt({ try await model.save(library) }) { model.notice = nil } }
                }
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
                .font(OrivType.body).accessibilityElement(children: .combine)
            }
        }
    }
}

struct DesignCard: View {
    var design: Design
    var body: some View {
        Panel {
            Text(design.summary).font(OrivType.body).foregroundStyle(Look.ink)
            if !design.colors.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .topLeading)], alignment: .leading, spacing: OrivSpacing.medium) {
                    ForEach(design.colors, id: \.self) { swatch in
                        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                            RoundedRectangle(cornerRadius: OrivRadius.badge).fill(Color(text: swatch.hex) ?? .clear).frame(height: 40).overlay { RoundedRectangle(cornerRadius: OrivRadius.badge).strokeBorder(Look.line) }
                            Text(swatch.name).font(OrivType.caption).foregroundStyle(Look.ink)
                            Text(swatch.hex).font(OrivType.caption.monospaced()).foregroundStyle(Look.ink3).textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ForEach([("Type", design.typography), ("Spacing", design.spacing), ("Parts", design.components.joined(separator: ", "))].filter { !$0.1.isEmpty }, id: \.0) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.0).font(OrivType.sectionLabel).foregroundStyle(Look.ink3)
                    Text(row.1).font(OrivType.body).foregroundStyle(Look.ink)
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
            HStack(spacing: OrivSpacing.small) { ProgressView().controlSize(.small); Text("Working…").font(OrivType.detail).foregroundStyle(Look.ink3) }
        } else {
            Button(title) { Task { _ = await model.attempt(work) } }
        }
    }
}

struct WorkNote: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var body: some View {
        if let failed = model.board.failed.first(where: { $0.name == name }) { Text("That didn't work. \(failed.value)").font(OrivType.detail).foregroundStyle(Look.bad) }
    }
}

struct SessionView: View {
    var session: Session
    var body: some View { ChatScreen(target: .thread(session.at), title: session.title) }
}
