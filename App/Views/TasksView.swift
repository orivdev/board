import OrivDesign
import SwiftUI

/// Every project's tasks in one place.
struct TasksView: View {
    @Environment(BoardModel.self) private var model
    @State private var only: String?
    @State private var adding = false
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    #endif

    var body: some View {
        let projects = model.board.projects.filter { !$0.tasks.isEmpty && (only == nil || only == $0.id) }
        let all = projects.flatMap(\.tasks)
        let open = all.count { $0.state != "done" }
        Screen(
            title: all.isEmpty ? "No tasks yet" : "\(all.count - open) of \(all.count) done",
            lede: all.isEmpty ? "Your agents fill this in as they work. You can add your own." : "Your agents keep this up to date. You can add or change anything."
        ) {
            ProblemBar()
            if model.board.projects.count(where: { !$0.tasks.isEmpty }) > 1 { filter }
            TaskGroups(projects: projects, showsProject: only == nil)
        } trailing: {
            #if os(macOS)
            Button("Add task", systemImage: "plus") { adding = true }.mainButton()
            #endif
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Tasks").toolbarTitleDisplayModeInline()
        #if os(iOS)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add task", systemImage: "plus") { adding = true } } }
        #endif
        .sheet(isPresented: $adding) { AddTaskView(project: only ?? model.board.projects.first?.id ?? "") }
    }

    private var filter: some View {
        let allProjects = model.board.projects.filter { !$0.tasks.isEmpty }
        return Group {
            #if DEBUG && os(macOS)
            if offscreen {
                HStack(spacing: OrivSpacing.small) {
                    pill("All", nil).fixedSize()
                    ForEach(allProjects.prefix(5)) { pill($0.name, $0.id).fixedSize() }
                }
                .padding(.vertical, OrivSpacing.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
            } else {
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: OrivSpacing.small) {
                        HStack(spacing: OrivSpacing.small) {
                            pill("All", nil)
                            ForEach(allProjects) { pill($0.name, $0.id) }
                        }
                        .padding(.vertical, OrivSpacing.xs)
                    }
                }
                .scrollIndicators(.hidden).scrollClipDisabled()
            }
            #else
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: OrivSpacing.small) {
                    HStack(spacing: OrivSpacing.small) {
                        pill("All", nil)
                        ForEach(allProjects) { pill($0.name, $0.id) }
                    }
                    .padding(.vertical, OrivSpacing.xs)
                }
            }
            .scrollIndicators(.hidden).scrollClipDisabled()
            #endif
        }
    }

    private func pill(_ name: String, _ id: String?) -> some View {
        let on = only == id
        let label = HStack(spacing: 6) {
            if id != nil { ProjectDot(name: name, size: 8) }
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : Look.ink)
        }
        .padding(.horizontal, 14).padding(.vertical, 8).contentShape(.capsule)
        return Group {
            #if DEBUG && os(macOS)
            if offscreen {
                Button { withAnimation(.snappy) { only = id } } label: {
                    label
                        .background(on ? Look.brandFill : Look.surface, in: .capsule)
                        .overlay { Capsule().strokeBorder(on ? .clear : Look.lineStrong, lineWidth: 1) }
                }
                .buttonStyle(.plain)
            } else {
                Button { withAnimation(.snappy) { only = id } } label: { label }
                    .buttonStyle(.plain)
                    .glassEffect(on ? .regular.tint(Look.brandFill).interactive() : .regular.interactive(), in: .capsule)
            }
            #else
            Button { withAnimation(.snappy) { only = id } } label: { label }
                .buttonStyle(.plain)
                .glassEffect(on ? .regular.tint(Look.brandFill).interactive() : .regular.interactive(), in: .capsule)
            #endif
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Tasks by where they are, with items waiting for you raised at top.
struct TaskGroups: View {
    var projects: [Project]
    var showsProject = false
    var split = true

    private struct Row: Identifiable {
        var id: String { project.id + item.id }
        var project: Project
        var item: WorkItem
    }

    var body: some View {
        let rows = projects.flatMap { p in p.tasks.map { Row(project: p, item: $0) } }
        let waitingYou = rows.filter { $0.item.you && $0.item.state == "waiting" }
        let doing = rows.filter { $0.item.state == "doing" }
        let next = rows.filter { $0.item.state == "next" }
        let waiting = rows.filter { !$0.item.you && $0.item.state == "waiting" }
        let done = rows.filter { $0.item.state == "done" }.sorted { $0.item.at > $1.item.at }

        if !waitingYou.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Waiting for you").font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    Tag("\(waitingYou.count)", tone: .warn)
                }
                FocusSheet {
                    ForEach(waitingYou) { TaskRow(project: $0.project, item: $0.item, showsProject: showsProject, raised: true) }
                }
            }
        }

        if split && (!doing.isEmpty || !next.isEmpty || !waiting.isEmpty) && !done.isEmpty {
            SplitColumns {
                leftGroups(doing: doing, next: next, waiting: waiting)
            } right: {
                doneGroup(done)
            }
        } else {
            leftGroups(doing: doing, next: next, waiting: waiting)
            if !done.isEmpty { doneGroup(done) }
        }
    }

    @ViewBuilder private func leftGroups(doing: [Row], next: [Row], waiting: [Row]) -> some View {
        if !doing.isEmpty { group("Doing now", doing) }
        if !next.isEmpty { group("Next", next) }
        if !waiting.isEmpty { group("Waiting", waiting) }
    }

    private func doneGroup(_ rows: [Row]) -> some View { group("Done this week", rows) }

    private func group(_ name: String, _ rows: [Row]) -> some View {
        OpenSection(name) {
            OpenList { ForEach(rows) { TaskRow(project: $0.project, item: $0.item, showsProject: showsProject) } }
        } trailing: {
            Text("\(rows.count)").font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit()
        }
    }
}

struct TaskRow: View {
    @Environment(BoardModel.self) private var model
    var project: Project
    var item: WorkItem
    var showsProject = false
    var raised = false

    var body: some View {
        let done = item.state == "done"
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { withAnimation(.snappy) { model.change(project, "state", item, state: done ? "next" : "done") } } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(done ? Look.ok : Look.ink3)
                    .contentTransition(.symbolEffect(.replace)).frame(width: 24).contentShape(.rect.inset(by: -9))
            }
            .buttonStyle(.plain).accessibilityLabel(done ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(raised ? Look.name : .body)
                    .foregroundStyle(done ? Look.ink3 : Look.ink)
                    .strikethrough(done, color: Look.ink3.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                if showsProject || !item.note.isEmpty {
                    let noteText = Text(item.note.prefix(1).uppercased() + item.note.dropFirst())
                        .foregroundStyle(item.you ? Look.warn : Look.ink3)
                    let projectText = Text("\(Text(Image(systemName: "circle.fill")).font(.system(size: 7)).foregroundStyle(Look.hue(project.name)).baselineOffset(1.5))  \(project.name)")
                    (showsProject && !item.note.isEmpty ? Text("\(projectText)   \(noteText)") : showsProject ? projectText : noteText)
                        .font(.subheadline).foregroundStyle(Look.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            #if os(macOS)
            if raised, project.hasChat {
                NavigationLink(value: Spot.project(project.id)) {
                    Text("Open chat")
                }
                .glassButton().controlSize(.small)
            }
            #endif
            if done { Ago(at: item.at) }
            Menu { actions } label: {
                Image(systemName: "ellipsis").foregroundStyle(Look.ink3).frame(width: 28, height: 28).contentShape(.rect.inset(by: -8))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More for \(item.title)")
        }
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        if item.state != "done" { Button("Ask the agent to do this", systemImage: "paperplane") { model.handOver(item, in: project) } }
        ForEach([("doing", "Move to Doing now", "circle.lefthalf.filled"), ("next", "Move to Next", "circle"), ("done", "Mark as done", "checkmark.circle")].filter { $0.0 != item.state }, id: \.0) { state, name, symbol in
            Button(name, systemImage: symbol) { model.change(project, "state", item, state: state) }
        }
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) { model.change(project, "remove", item) }
    }
}

struct AddTaskView: View {
    @Environment(BoardModel.self) private var model
    @State var project: String
    @State private var title = ""
    @State private var send = false

    var body: some View {
        EditorSheet(title: "New task", action: "Add", ready: !title.trimmingCharacters(in: .whitespaces).isEmpty && model.project(project) != nil) {
            guard let project = model.project(project) else { return false }
            let item = WorkItem(id: UUID().uuidString, title: title.trimmingCharacters(in: .whitespacesAndNewlines), note: "", state: "next", at: Date.now.timeIntervalSince1970 * 1000, you: false, mine: true)
            model.change(project, "add", item)
            if send { model.handOver(item, in: project) }
            return true
        } content: {
            Section {
                TextField("What should happen?", text: $title, axis: .vertical).lineLimit(2...5)
                Picker("Project", selection: $project) { ForEach(model.board.projects) { Text($0.name).tag($0.id) } }
            }
            Section { Toggle("Ask the agent to do it now", isOn: $send) } footer: { Text("It goes to the project's own chat. No new thread is opened if that chat already exists.") }
        }
    }
}
