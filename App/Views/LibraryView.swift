import OrivDesign
import SwiftUI

struct LibraryView: View {
    @Environment(BoardModel.self) private var model
    @State private var editing: Decision?
    @State private var stack: Stack?
    #if os(macOS)
    private let ticked = "Ticked"
    #else
    private let ticked = "Switched on"
    #endif

    var body: some View {
        let library = model.board.library
        Screen(title: "Your usual choices", lede: "New projects start from these, and the agents in T3 Code follow them.", width: 760) {
            ProblemBar()
            SectionBox("How you work", note: "\(ticked) for new projects") {
                Panel {
                    ForEach(library.decisions) { decision in
                        HStack(spacing: OrivSpacing.medium) {
                            #if os(macOS)
                            Toggle(isOn: chosen(decision)) { words(decision) }.toggleStyle(.checkbox)
                            Spacer(minLength: 0)
                            Button("Edit") { editing = decision }.buttonStyle(.borderless)
                            #else
                            // The words open the editor and the switch only switches.
                            Button { editing = decision } label: { words(decision).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).accessibilityHint("Edit")
                            Toggle(decision.title, isOn: chosen(decision)).labelsHidden()
                            #endif
                        }
                    }
                }
            } trailing: {
                Button("Add", systemImage: "plus") { editing = Decision(id: UUID().uuidString, title: "", text: "", on: true) }.buttonStyle(.glass)
            }
            SectionBox("Tools and technologies") {
                ForEach(library.stacks) { item in
                    VStack(alignment: .leading, spacing: OrivSpacing.small) {
                        HStack { Text(item.name).font(Look.name).foregroundStyle(Look.ink); Spacer(); Button("Edit") { stack = item }.buttonStyle(.borderless) }
                        FactsPanel(facts: item.parts)
                    }
                    .padding(.bottom, OrivSpacing.small)
                }
            } trailing: {
                Button("Add", systemImage: "plus") { stack = Stack(id: UUID().uuidString, name: "", parts: [Fact(name: "Language", value: "")]) }.buttonStyle(.glass)
            }
            SectionBox("Design systems") {
                if library.designs.isEmpty { Panel { Text("None saved yet. Open a project, choose Design, and save its design for new projects.").foregroundStyle(Look.ink2) } }
                ForEach(library.designs) { saved in
                    HStack {
                        Text(saved.name).font(Look.name).foregroundStyle(Look.ink)
                        Spacer()
                        Button("Remove", role: .destructive) { change { $0.designs.removeAll { $0.id == saved.id } } }.buttonStyle(.borderless)
                    }
                    DesignCard(design: saved.design)
                }
            }
        }
        .navigationTitle("Library").toolbarTitleDisplayModeInline()
        .sheet(item: $editing) { DecisionEditor(decision: $0) }
        .sheet(item: $stack) { StackEditor(stack: $0) }
    }

    private func words(_ decision: Decision) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(decision.title).font(Look.name).foregroundStyle(Look.ink)
            Text(decision.text).font(.subheadline).foregroundStyle(Look.ink3).multilineTextAlignment(.leading)
        }
    }

    private func chosen(_ decision: Decision) -> Binding<Bool> {
        Binding { decision.on } set: { on in change { $0.decisions = $0.decisions.map { d in var d = d; if d.id == decision.id { d.on = on }; return d } } }
    }

    private func change(_ edit: (inout Library) -> Void) {
        var library = model.board.library
        edit(&library)
        Task { _ = await model.attempt { try await model.save(library) } }
    }
}

/// A sheet with Cancel and a main button, sized for the Mac.
struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var action = "Save"
    var tall = false
    var ready: Bool
    var remove: (() async -> Bool)?
    var save: () async -> Bool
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
        var library = model.board.library
        edit(&library)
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
        var library = model.board.library
        edit(&library)
        return await model.attempt { try await model.save(library) }
    }
}

struct NewProjectView: View {
    @Environment(BoardModel.self) private var model
    @State private var new = NewProject()
    @State private var filled = false

    #if os(macOS)
    private func field(_ title: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
            Text(title).foregroundStyle(Look.ink)
            input().labelsHidden().textFieldStyle(.roundedBorder)
        }
    }
    #endif

    var body: some View {
        let library = model.board.library
        EditorSheet(title: "New project", action: "Create", tall: true, ready: !new.name.trimmingCharacters(in: .whitespaces).isEmpty) {
            await model.attempt { try await model.create(new) }
        } content: {
            Section {
                #if os(macOS)
                field("Name") { TextField("Name", text: $new.name, prompt: Text("Budget tracker")) }
                field("What is it for?") { TextField("What is it for?", text: $new.goal, prompt: Text("One or two sentences"), axis: .vertical).lineLimit(2...6) }
                #else
                TextField("Name", text: $new.name, prompt: Text("Name, such as Budget tracker"))
                TextField("What is it for?", text: $new.goal, prompt: Text("What is it for?"), axis: .vertical).lineLimit(2...6)
                #endif
            }
            Section {
                Picker("Tools and technologies", selection: $new.stack) {
                    Text("Decide later").tag(Stack?.none)
                    ForEach(library.stacks) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Design system", selection: $new.design) {
                    Text("Decide later").tag(SavedDesign?.none)
                    ForEach(library.designs) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Machine", selection: $new.environment) { ForEach(model.board.machines.filter { $0.state != "away" }) { Text($0.name).tag($0.environment) } }
                Picker("Agent", selection: $new.agent) {
                    ForEach(model.board.agents) { choice in
                        ForEach(choice.models) { Text("\(agentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                    }
                }
            } footer: {
                if let stack = new.stack { Text(stack.parts.map(\.value).joined(separator: ", ")) }
            }
            Section {
                Toggle("Start building straight away", isOn: $new.start).disabled(new.goal.isEmpty)
            } footer: {
                Text("The Board creates the project in T3 Code and saves these choices in docs/project-setup.md. Claude Code, Codex and Antigravity read it when they start.")
            }
            Section("How you work") {
                ForEach(library.decisions) { decision in
                    Toggle(decision.title, isOn: Binding { new.decisions.contains(decision) } set: { on in
                        if on { new.decisions.append(decision) } else { new.decisions.removeAll { $0.id == decision.id } }
                    })
                }
            }
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            new.decisions = library.decisions.filter(\.on)
            new.environment = model.board.machines.first?.environment ?? ""
            new.agent = model.board.settings.chatAgent
        }
    }
}
