import OrivDesign
import SwiftUI

struct LibraryView: View {
    @Environment(BoardModel.self) private var model
    @State private var editing: Decision?
    @State private var stack: Stack?

    var body: some View {
        let library = model.board.library
        Screen(title: "Library", lede: "New projects start from these choices, and your agents follow them.") {
            ProblemBar()
            SplitColumns {
                OpenSection("How you work") {
                    OpenList {
                        ForEach(library.decisions) { decision in
                            HStack(alignment: .top, spacing: 12) {
                                #if os(macOS)
                                Toggle(isOn: chosen(decision)) { words(decision) }.toggleStyle(.checkbox).tint(Look.brandFill)
                                Spacer(minLength: 8)
                                Button("Edit") { editing = decision }.buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink2)
                                #else
                                Button { editing = decision } label: { words(decision).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                                    .buttonStyle(.plain).accessibilityHint("Edit")
                                Toggle(decision.title, isOn: chosen(decision)).labelsHidden().tint(Look.brandFill)
                                #endif
                            }
                        }
                    }
                } trailing: {
                    Button("Add", systemImage: "plus") { editing = Decision(id: UUID().uuidString, title: "", text: "", on: true) }.secondaryButton()
                }
            } right: {
                OpenSection("Design systems") {
                    if library.designs.isEmpty {
                        Text("None saved yet. Open a project, choose Design, and save its design for new projects.")
                            .font(Look.secondary).foregroundStyle(Look.ink2).tonalBand()
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(library.designs) { saved in
                                DesignCard(design: saved.design, title: saved.name) { change { $0.designs.removeAll { $0.id == saved.id } } }
                            }
                        }
                    }
                } trailing: {
                    if !library.designs.isEmpty { Text("\(library.designs.count) saved").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit() }
                }

                OpenSection("Tools and technologies") {
                    if library.stacks.isEmpty {
                        Text("No stacks saved yet.").font(Look.secondary).foregroundStyle(Look.ink3)
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(library.stacks) { item in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(item.name).font(Look.name).foregroundStyle(Look.ink)
                                        Spacer()
                                        Button("Edit") { stack = item }.buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink2)
                                    }
                                    Rectangle().fill(Look.line).frame(height: 0.5)
                                    FactsPanel(facts: item.parts)
                                }
                            }
                        }
                    }
                } trailing: {
                    Button("Add", systemImage: "plus") { stack = Stack(id: UUID().uuidString, name: "", parts: [Fact(name: "Language", value: "")]) }.secondaryButton()
                }
            }
        }
        .sheet(item: $editing) { DecisionEditor(decision: $0) }
        .sheet(item: $stack) { StackEditor(stack: $0) }
    }

    private func words(_ decision: Decision) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(decision.title).font(Look.name).foregroundStyle(Look.ink)
            Text(decision.text).font(Look.secondary).foregroundStyle(Look.ink3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chosen(_ decision: Decision) -> Binding<Bool> {
        Binding { decision.on } set: { on in change { $0.decisions = $0.decisions.map { d in var d = d; if d.id == decision.id { d.on = on }; return d } } }
    }

    private func change(_ edit: (inout Library) -> Void) {
        var library = model.board.library; edit(&library)
        Task { _ = await model.attempt { try await model.save(library) } }
    }
}

struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String; var action = "Save"; var tall = false; var ready: Bool
    var remove: (() async -> Bool)?; var save: () async -> Bool
    @ViewBuilder var content: Content
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                content
                if let remove { Section { Button("Remove", role: .destructive) { run(remove) } } }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas).navigationTitle(title).toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(action) { run(save) }.disabled(!ready || working) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 480, idealHeight: tall ? 780 : 460)
        #endif
        .interactiveDismissDisabled(working)
    }

    private func run(_ work: @escaping () async -> Bool) {
        working = true
        Task { if await work() { dismiss() }; working = false }
    }
}

private struct DecisionEditor: View {
    @Environment(BoardModel.self) private var model
    @State var decision: Decision

    var body: some View {
        let known = model.board.library.decisions.contains { $0.id == decision.id }
        EditorSheet(title: known ? "Edit" : "New agreement", ready: !decision.title.isEmpty && !decision.text.isEmpty, remove: known ? { await save { $0.decisions.removeAll { $0.id == decision.id } } } : nil) {
            await save { library in
                if let index = library.decisions.firstIndex(where: { $0.id == decision.id }) { library.decisions[index] = decision } else { library.decisions.append(decision) }
            }
        } content: {
            TextField("Name", text: $decision.title)
            TextField("What agents should do", text: $decision.text, axis: .vertical).lineLimit(3...8)
            Toggle("Choose it for new projects", isOn: $decision.on)
        }
    }

    private func save(_ edit: (inout Library) -> Void) async -> Bool {
        var library = model.board.library; edit(&library)
        return await model.attempt { try await model.save(library) }
    }
}

private struct StackEditor: View {
    @Environment(BoardModel.self) private var model
    @State var stack: Stack

    var body: some View {
        let known = model.board.library.stacks.contains { $0.id == stack.id }
        EditorSheet(title: known ? "Edit tech stack" : "New tech stack", ready: !stack.name.isEmpty && stack.parts.contains { !$0.value.isEmpty }, remove: known ? { await save { $0.stacks.removeAll { $0.id == stack.id } } } : nil) {
            stack.parts.removeAll { $0.name.isEmpty || $0.value.isEmpty }
            return await save { library in
                if let index = library.stacks.firstIndex(where: { $0.id == stack.id }) { library.stacks[index] = stack } else { library.stacks.append(stack) }
            }
        } content: {
            TextField("Name", text: $stack.name)
            Section("Parts") {
                ForEach(stack.parts.indices, id: \.self) { index in
                    HStack {
                        TextField("Part", text: $stack.parts[index].name).frame(maxWidth: 140)
                        TextField("Tools", text: $stack.parts[index].value)
                    }
                    .labelsHidden()
                }
                Button("Add a part", systemImage: "plus") { stack.parts.append(Fact(name: "", value: "")) }
            }
        }
    }

    private func save(_ edit: (inout Library) -> Void) async -> Bool {
        var library = model.board.library; edit(&library)
        return await model.attempt { try await model.save(library) }
    }
}

struct NewProjectView: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var new = NewProject()
    @State private var filled = false
    @State private var working = false

    private var ready: Bool { !new.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let library = model.board.library
        NavigationStack {
            Screen(title: "New project", lede: "Starts from your Library choices and opens in T3 Code.", backTitle: "Projects") {
                VStack(alignment: .leading, spacing: 14) {
                    InputField(title: "Name", label: "Name", placeholder: "Budget tracker", text: $new.name)
                    InputField(title: "What is it for?", label: "What is it for?", placeholder: "One or two sentences", text: $new.goal, lines: 3...6)
                }
                .focusCard(padding: 20)

                SplitColumns {
                    OpenSection("Setup") {
                        OpenList(rowPadding: 10) {
                            LabeledRow("Tools and technologies") {
                                Picker("Tools and technologies", selection: $new.stack) {
                                    Text("Decide later").tag(Stack?.none)
                                    ForEach(library.stacks) { Text($0.name).tag(Optional($0)) }
                                }.labelsHidden().tint(Look.ink).fixedSize()
                            }
                            LabeledRow("Design system") {
                                Picker("Design system", selection: $new.design) {
                                    Text("Decide later").tag(SavedDesign?.none)
                                    ForEach(library.designs) { Text($0.name).tag(Optional($0)) }
                                }.labelsHidden().tint(Look.ink).fixedSize()
                            }
                            LabeledRow("Machine") {
                                Picker("Machine", selection: $new.environment) {
                                    ForEach(model.board.machines.filter { $0.state != "away" }) { Text($0.name).tag($0.environment) }
                                }.labelsHidden().tint(Look.ink).fixedSize()
                            }
                            LabeledRow("Agent") {
                                Picker("Agent", selection: $new.agent) {
                                    ForEach(model.board.agents) { choice in
                                        #if os(iOS)
                                        ForEach(choice.models) { Text("\(shortAgentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                                        #else
                                        ForEach(choice.models) { Text("\(agentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                                        #endif
                                    }
                                }.labelsHidden().tint(Look.ink).fixedSize()
                            }
                            SwitchRow(title: "Start building straight away", note: "Opens a first session from your goal", isOn: $new.start, disabled: new.goal.isEmpty)
                        }
                        Text("Saved to docs/project-setup.md so every agent follows your choices from the start.")
                            .font(Look.small).foregroundStyle(Look.ink3).padding(.top, 4)
                    }
                } right: {
                    OpenSection("How you work") {
                        OpenList(rowPadding: 10) {
                            ForEach(library.decisions) { decision in
                                let binding = Binding { new.decisions.contains(decision) } set: { on in
                                    if on { new.decisions.append(decision) } else { new.decisions.removeAll { $0.id == decision.id } }
                                }
                                #if os(macOS)
                                Toggle(decision.title, isOn: binding).toggleStyle(.checkbox).tint(Look.brandFill).font(Look.body).foregroundStyle(Look.ink)
                                #else
                                Toggle(decision.title, isOn: binding).tint(Look.brandFill).font(Look.body).foregroundStyle(Look.ink)
                                #endif
                            }
                        }
                    } trailing: { Text("From Library").font(Look.small).foregroundStyle(Look.ink3) }
                }
            } trailing: {
                #if os(macOS)
                HStack(spacing: 8) {
                    Button("Cancel") { dismiss() }.secondaryButton().controlSize(.large)
                    Button("Create") { create() }.mainButton().disabled(!ready || working)
                }
                #endif
            }
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create") { create() }.disabled(!ready || working) }
            }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 740, idealWidth: 820, minHeight: 540, idealHeight: 680)
        #endif
        .interactiveDismissDisabled(working)
        .onAppear {
            guard !filled else { return }
            filled = true
            if new.decisions.isEmpty { new.decisions = library.decisions.filter(\.on) }
            if new.environment.isEmpty { new.environment = model.board.machines.first { $0.state != "away" }?.environment ?? "" }
            if new.agent == nil { new.agent = model.board.settings.chatAgent }
        }
    }

    private func create() {
        working = true
        var project = new
        if project.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { project.start = false }
        Task { if await model.attempt({ try await model.create(project) }) { dismiss() }; working = false }
    }
}
