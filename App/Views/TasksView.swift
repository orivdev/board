import OrivDesign
import SwiftUI

/// Every project's tasks in one place.
struct TasksView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(BoardModel.self) private var model
    @State private var only: String?
    @State private var adding = false

    var body: some View {
        let projects = model.board.projects.filter { !$0.tasks.isEmpty && (only == nil || only == $0.id) }
        let all = projects.flatMap(\.tasks)
        let open = all.count { $0.state != "done" }
        Screen(
            title: all.isEmpty ? "No tasks yet" : "\(all.count - open) of \(all.count) done",
            lede: all.isEmpty ? "Your agents fill this in as they work. You can add your own." : "Your agents keep this up to date. You can add or change anything.",
            barTitle: "Tasks"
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
        #if os(iOS)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add task", systemImage: "plus") { adding = true } } }
        #endif
        .sheet(isPresented: $adding) { AddTaskView(project: only ?? model.board.projects.first?.id ?? "") }
    }

    private var filter: some View {
        ScrollView(.horizontal) {
            HStack(spacing: OrivSpacing.small) {
                pill("All", nil)
                ForEach(model.board.projects.filter { !$0.tasks.isEmpty }) { pill($0.name, $0.id) }
            }
            .padding(.vertical, OrivSpacing.xs)
        }
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
    }

    private func pill(_ name: String, _ id: String?) -> some View {
        let on = only == id
        return Button { withAnimation(reduceMotion ? nil : .snappy) { only = id } } label: {
            HStack(spacing: 6) {
                if id != nil { ProjectDot(name: name, size: 8) }
                Text(name).font(Look.secondary.weight(.semibold)).foregroundStyle(on ? .white : Look.ink)
            }
            .padding(.horizontal, 14).padding(.vertical, 8).contentShape(.capsule)
            #if os(macOS)
            .background(on ? Look.brandFill : Look.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(on ? .clear : Look.lineStrong) }
            #endif
        }
        .buttonStyle(.plain)
        #if os(iOS)
        .glassEffect(on ? .regular.tint(Look.brandFill).interactive() : .regular.interactive(), in: .capsule)
        #endif
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct TaskGroups: View {
    var projects: [Project]
    var showsProject = false
    var split = true

    private struct Row: Identifiable { var id: String { project.id + item.id }; var project: Project; var item: WorkItem }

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
                FocusSheet { ForEach(waitingYou) { TaskRow(project: $0.project, item: $0.item, showsProject: showsProject, raised: true) } }
            }
        }

        if split && (!doing.isEmpty || !next.isEmpty || !waiting.isEmpty) && !done.isEmpty {
            SplitColumns {
                leftGroups(doing: doing, next: next, waiting: waiting)
            } right: {
                group("Done this week", done)
            }
        } else {
            leftGroups(doing: doing, next: next, waiting: waiting)
            if !done.isEmpty { group("Done this week", done) }
        }
    }

    @ViewBuilder private func leftGroups(doing: [Row], next: [Row], waiting: [Row]) -> some View {
        if !doing.isEmpty { group("Doing now", doing) }
        if !next.isEmpty { group("Next", next) }
        if !waiting.isEmpty { group("Waiting", waiting) }
    }

    private func group(_ name: String, _ rows: [Row]) -> some View {
        OpenSection(name) {
            OpenList { ForEach(rows) { TaskRow(project: $0.project, item: $0.item, showsProject: showsProject) } }
        } trailing: {
            Text("\(rows.count)").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
        }
    }
}

struct TaskRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(BoardModel.self) private var model
    var project: Project
    var item: WorkItem
    var showsProject = false
    var raised = false

    private var noteLabel: String {
        let clean = item.note.prefix(1).uppercased() + item.note.dropFirst()
        #if os(iOS)
        return item.you && clean.lowercased().hasPrefix("waiting for your answer") ? "Needs answer" : clean
        #else
        return clean
        #endif
    }

    var body: some View {
        let done = item.state == "done"
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { withAnimation(reduceMotion ? nil : .snappy) { model.change(project, "state", item, state: done ? "next" : "done") } } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(done ? Look.ok : Look.ink3)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace)).frame(width: 24).contentShape(.rect.inset(by: -9))
            }
            .buttonStyle(.plain).accessibilityLabel(done ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(raised ? Look.name : Look.body)
                    .foregroundStyle(done ? Look.ink3 : Look.ink)
                    .strikethrough(done, color: Look.ink3.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                if showsProject || !item.note.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            if showsProject { projectLabel }
                            if !item.note.isEmpty { Text(noteLabel).font(Look.secondary).foregroundStyle(item.you ? Look.warn : Look.ink3).lineLimit(1) }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            if showsProject { projectLabel }
                            if !item.note.isEmpty { Text(noteLabel).font(Look.secondary).foregroundStyle(item.you ? Look.warn : Look.ink3) }
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            #if os(macOS)
            if raised, project.hasChat { NavigationLink("Open chat") { ChatScreen(target: .board(project.id), title: project.name) }.secondaryButton() }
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

    private var projectLabel: some View {
        HStack(spacing: 5) {
            ProjectDot(name: project.name, size: 7)
            Text(project.name).font(Look.secondary).foregroundStyle(Look.ink3).lineLimit(1)
        }
        .fixedSize()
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
