import OrivDesign
import SwiftUI

struct ChiefNotesGroup: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var notes: [ChiefNote]
    @State private var expanded = true
    @State private var confirming = false
    @State private var keeping = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                ForEach(notes) { note in
                    ChiefNoteRow(note: note)
                    if note.id != notes.last?.id { Divider() }
                }
                if notes.count > 1 {
                    Button("Keep all in \(name)") { confirming = true }
                        .buttonStyle(.glass).disabled(keeping)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, OrivSpacing.medium)
        } label: {
            Text("\(name) · \(notes.count)").font(Look.name).foregroundStyle(Look.ink)
        }
        .solidCard()
        .confirmationDialog("Keep \(notes.count) notes in \(name)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Keep these notes", action: keepGroup)
        } message: { Text("The notes shown in this group will be saved together.") }
    }

    private func keepGroup() {
        keeping = true
        let group = notes
        Task {
            _ = await model.attempt {
                for note in group { try await model.chiefAction("/v1/chief/note", ChiefCommand(action: "keep", id: note.id), refreshAfter: false) }
            }
            await model.refresh()
            keeping = false
        }
    }
}

private struct ChiefNoteRow: View {
    @Environment(BoardModel.self) private var model
    var note: ChiefNote
    @State private var editing = false
    @State private var changing = false

    var body: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            Text(note.repeatsEntry == nil ? note.kind.capitalized : "This happened again")
                .font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
            Text(verbatim: note.text).font(.body).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
            if !note.from.isEmpty { Text(verbatim: note.from).font(.caption).foregroundStyle(Look.ink3) }
            if note.from.hasPrefix("history:") {
                ForEach(Array(note.evidence.enumerated()), id: \.offset) { _, quote in
                    Text("“\(quote.text)”").font(.subheadline).italic().foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            ChiefButtons {
                Button("Keep") { change(ChiefCommand(action: "keep", id: note.id)) }.accessibilityLabel("Keep note: \(note.text)")
                Button("Edit") { editing = true }.accessibilityLabel("Edit note: \(note.text)")
                Button("Remove", role: .destructive) { change(ChiefCommand(action: "remove", id: note.id)) }
                    .accessibilityLabel("Remove note: \(note.text)")
            }.disabled(changing)
        }
        .sheet(isPresented: $editing) {
            ChiefMemoryEditor(title: "Edit note to check", text: note.text, kind: note.kind, until: note.until) { text, kind, until in
                change(ChiefCommand(action: "edit", id: note.id, text: text, kind: kind, until: until))
                editing = false
            }
        }
    }

    private func change(_ command: ChiefCommand) {
        guard !changing else { return }
        changing = true
        Task {
            _ = await model.attempt { try await model.chiefAction("/v1/chief/note", command) }
            changing = false
        }
    }
}

struct ChiefBrainView: View {
    @Environment(BoardModel.self) private var model
    var sample: ChiefBrain?
    @State private var scope = "you"
    @State private var entries: [ChiefMemory] = []
    @State private var problem: String?
    @State private var loading = true
    @State private var editor: Editor?
    @State private var deleting: ChiefMemory?
    @State private var changing = false

    init(sample: ChiefBrain? = nil) {
        self.sample = sample
        _entries = State(initialValue: sample?.entries.filter { $0.scope == "you" } ?? [])
        _loading = State(initialValue: sample == nil)
    }

    struct Editor: Identifiable {
        var id = UUID()
        var entry: ChiefMemory?
    }

    var body: some View {
        if model.board.chief != nil {
            Screen(title: "What it knows", width: 720) {
                ProblemBar()
                Panel {
                    Picker("About", selection: $scope) {
                        Text("You").tag("you")
                        Text("Lessons").tag("lessons")
                        ForEach(model.board.projects) { Text($0.name).tag($0.id) }
                    }
                }
                SectionBox(chiefScope(scope, model)) {
                    if loading {
                        ProgressView().accessibilityLabel("Reading the brain")
                    } else if let problem {
                        Text(problem).foregroundStyle(Look.warn).askCard()
                    } else if entries.isEmpty {
                        Text("Nothing saved here yet.").foregroundStyle(Look.ink2).solidCard()
                    } else {
                        Panel { ForEach(entries) { entry in row(entry) } }
                    }
                    Button("Add entry") { editor = Editor() }.buttonStyle(.glass).disabled(changing)
                }
            }
            .navigationTitle("What it knows").toolbarTitleDisplayModeInline()
            .task(id: scope) { await read(scope) }
            .refreshable { await read(scope) }
            .sheet(item: $editor) { item in
                ChiefMemoryEditor(title: item.entry == nil ? "Add entry" : "Edit entry", text: item.entry?.text ?? "",
                                  kind: item.entry?.kind ?? "fact", until: item.entry?.until ?? "") { text, kind, until in
                    change(ChiefCommand(action: item.entry == nil ? "add" : "edit", id: item.entry?.id,
                                        text: text, kind: kind, scope: scope, until: until))
                    editor = nil
                }
            }
            .confirmationDialog("Remove this entry?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                                presenting: deleting) { entry in
                Button("Remove entry", role: .destructive) { change(ChiefCommand(action: "remove", id: entry.id, scope: entry.scope)) }
            } message: { entry in Text(verbatim: entry.text) }
        }
    }

    private func row(_ entry: ChiefMemory) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            Text(entry.kind.capitalized).font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
            Text(verbatim: entry.text).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
            if !entry.from.isEmpty { Text(verbatim: entry.from).font(.caption).foregroundStyle(Look.ink3) }
            if entry.repeats > 0 {
                Text("Happened again \(entry.repeats) \(entry.repeats == 1 ? "time" : "times")").font(.caption).foregroundStyle(Look.ink3)
            }
            if !entry.until.isEmpty {
                Text("Use until \(entry.until)").font(.caption).foregroundStyle(Look.ink3)
            }
            ChiefButtons {
                Button("Edit") { editor = Editor(entry: entry) }.accessibilityLabel("Edit entry: \(entry.text)")
                Button("Remove", role: .destructive) { deleting = entry }.accessibilityLabel("Remove entry: \(entry.text)")
            }.disabled(changing)
        }
    }

    private func read(_ chosen: String) async {
        loading = true
        problem = nil
        do {
            let brain: ChiefBrain
            if let sample { brain = sample } else {
                brain = try await model.chiefRead(ChiefBrain.self, "/v1/chief/brain", query: ["scope": chosen])
            }
            guard !Task.isCancelled, scope == chosen else { return }
            entries = brain.entries.filter { $0.scope == chosen }
            loading = false
        } catch {
            guard !Task.isCancelled, scope == chosen else { return }
            problem = error.localizedDescription
            loading = false
        }
    }

    private func change(_ command: ChiefCommand) {
        changing = true
        Task {
            _ = await model.attempt { try await model.chiefAction("/v1/chief/brain", command) }
            await read(scope)
            changing = false
        }
    }
}

private struct ChiefMemoryEditor: View {
    var title: String
    @State var text: String
    @State var kind: String
    @State var until: String
    var save: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Entry", text: $text)
                Picker("Kind", selection: $kind) {
                    ForEach(["fact", "preference", "decision", "lesson"], id: \.self) { Text($0.capitalized).tag($0) }
                }
                TextField("Use until (YYYY-MM-DD, optional)", text: $until)
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle(title).toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(text, kind, until) }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 540, minHeight: 300)
        #endif
    }
}
