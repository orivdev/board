import OrivDesign
import SwiftUI

/// Every project's tasks in one place.
struct TasksView: View {
    @Environment(BoardModel.self) private var model
    @State private var only: String?
    @State private var adding = false

    var body: some View {
        let projects = model.board.projects.filter { !$0.tasks.isEmpty && (only == nil || only == $0.id) }
        let all = projects.flatMap(\.tasks)
        let open = all.count { $0.state != "done" }
        Screen(title: all.isEmpty ? "No tasks yet" : "\(all.count - open) of \(all.count) done", lede: all.isEmpty ? "Your agents fill this in as they work. You can add your own." : "Your agents keep this up to date. You can change it too.") {
            ProblemBar()
            if model.board.projects.count(where: { !$0.tasks.isEmpty }) > 1 { filter }
            TaskGroups(projects: projects, showsProject: only == nil)
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Tasks").toolbarTitleDisplayModeInline()
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add task", systemImage: "plus") { adding = true } } }
        .sheet(isPresented: $adding) { AddTaskView(project: only ?? model.board.projects.first?.id ?? "") }
    }

    private var filter: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: OrivSpacing.small) {
                HStack(spacing: OrivSpacing.small) {
                    pill("All", nil)
                    ForEach(model.board.projects.filter { !$0.tasks.isEmpty }) { pill($0.name, $0.id) }
                }
                .padding(.vertical, OrivSpacing.xs)
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
    }

    private func pill(_ name: String, _ id: String?) -> some View {
        let on = only == id
        return Button { withAnimation(.snappy) { only = id } } label: {
            HStack(spacing: 6) {
                if id != nil { Circle().fill(Look.hue(name)).frame(width: 9, height: 9) }
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : Look.ink)
            }
            .padding(.horizontal, 14).padding(.vertical, 9).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(Look.brandFill).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Tasks by where they are, the ones that wait for you first.
struct TaskGroups: View {
    var projects: [Project]
    var showsProject = false

    private struct Row: Identifiable {
        var id: String { project.id + item.id }
        var project: Project
        var item: WorkItem
    }

    var body: some View {
        let rows = projects.flatMap { p in p.tasks.map { Row(project: p, item: $0) } }
        let groups: [(String, [Row])] = [
            ("Waiting for you", rows.filter { $0.item.you && $0.item.state == "waiting" }),
            ("Doing now", rows.filter { $0.item.state == "doing" }),
            ("Next", rows.filter { $0.item.state == "next" }),
            ("Waiting", rows.filter { !$0.item.you && $0.item.state == "waiting" }),
            ("Done this week", rows.filter { $0.item.state == "done" }.sorted { $0.item.at > $1.item.at }),
        ]
        ForEach(groups.filter { !$0.1.isEmpty }, id: \.0) { name, rows in
            SectionBox(name) { Panel { ForEach(rows) { TaskRow(project: $0.project, item: $0.item, showsProject: showsProject) } } } trailing: { Text("\(rows.count)").font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit() }
        }
    }
}

struct TaskRow: View {
    @Environment(BoardModel.self) private var model
    var project: Project
    var item: WorkItem
    var showsProject = false

    var body: some View {
        let done = item.state == "done"
        HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.medium) {
            Button { withAnimation(.snappy) { model.change(project, "state", item, state: done ? "next" : "done") } } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(done ? Look.ok : Look.ink3)
                    .contentTransition(.symbolEffect(.replace)).frame(width: 26).contentShape(.rect.inset(by: -9))
            }
            .buttonStyle(.plain).accessibilityLabel(done ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body).foregroundStyle(done ? Look.ink3 : Look.ink).strikethrough(done, color: Look.ink3.opacity(0.6))
                if showsProject || !item.note.isEmpty {
                    let note = Text(item.note.prefix(1).uppercased() + item.note.dropFirst()).foregroundStyle(item.you ? Look.warn : Look.ink3)
                    let name = Text("\(Text(Image(systemName: "circle.fill")).font(.system(size: 7)).foregroundStyle(Look.hue(project.name)).baselineOffset(1.5))  \(project.name)")
                    (showsProject && !item.note.isEmpty ? Text("\(name)   \(note)") : showsProject ? name : note).font(.subheadline).foregroundStyle(Look.ink3)
                }
            }
            Spacer(minLength: 0)
            if done { Ago(at: item.at) }
            Menu { actions } label: { Image(systemName: "ellipsis").foregroundStyle(Look.ink3).frame(width: 28, height: 28).contentShape(.rect.inset(by: -8)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(item.title)")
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
