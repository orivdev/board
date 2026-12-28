import OrivDesign
import SwiftUI

struct ChiefNotesGroup: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var notes: [ChiefNote]
    @State private var expanded = true
    @State private var confirming = false
    @State private var keeping = false
    @State private var shownNotes: [ChiefNote] = []

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                ForEach(notes) { note in
                    ChiefNoteRow(note: note)
                    if note.id != notes.last?.id { Divider() }
                }
                if notes.count > 1 {
                    Button("Keep all in \(name)") { shownNotes = notes; confirming = true }
                        .buttonStyle(.glass).disabled(keeping || !model.chiefEnabled)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, OrivSpacing.medium)
        } label: {
            Text("\(name) · \(notes.count)").font(Look.name).foregroundStyle(Look.ink)
        }
        .solidCard()
        .confirmationDialog("Keep \(shownNotes.count) notes in \(name)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Keep these notes", action: keepGroup).disabled(!model.chiefEnabled)
        } message: { Text("The notes shown in this group will be saved together.") }
    }

    private func keepGroup() {
        guard model.chiefEnabled else { return }
        keeping = true
        let shown = shownNotes
        Task {
            _ = await model.attempt(refreshAfter: false) { try await model.keepChiefNotes(shown) }
            keeping = false
        }
    }
}

private struct ChiefNoteRow: View {
    @Environment(BoardModel.self) private var model
    var note: ChiefNote
    @State private var editing: ChiefNote?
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
                Button("Keep") { change(.note("keep", shown: note)) }.accessibilityLabel("Keep note: \(note.text)")
                Button("Edit") { editing = note }.accessibilityLabel("Edit note: \(note.text)")
                Button("Remove", role: .destructive) { change(.note("remove", shown: note)) }
                    .accessibilityLabel("Remove note: \(note.text)")
            }.disabled(changing || !model.chiefEnabled)
        }
        .sheet(item: $editing) { shown in
            ChiefMemoryEditor(title: "Edit note to check", text: shown.text, kind: shown.kind, until: shown.until) { text, kind, until in
                try await model.reviewChiefNote(.note("edit", shown: shown, text: text, kind: kind, until: until))
            }
        }
    }

    private func change(_ command: ChiefCommand) {
        guard !changing, model.chiefEnabled else { return }
        changing = true
        Task {
            _ = await model.attempt(refreshAfter: false) { try await model.reviewChiefNote(command) }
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
        let scope: String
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
                    Button("Add entry") { editor = Editor(scope: scope) }.buttonStyle(.glass).disabled(changing || loading || !model.chiefEnabled)
                }
            }
            .navigationTitle("What it knows").toolbarTitleDisplayModeInline()
            .task(id: scope) { await read(scope) }
            .refreshable { await read(scope) }
            .sheet(item: $editor) { item in
                ChiefMemoryEditor(title: item.entry == nil ? "Add entry" : "Edit entry", text: item.entry?.text ?? "",
                                  kind: item.entry?.kind ?? "fact", until: item.entry?.until ?? "") { text, kind, until in
                    let command = item.entry.map { ChiefCommand.note("edit", shown: $0, text: text, kind: kind, until: until) }
                        ?? ChiefCommand(action: "add", text: text, kind: kind, scope: item.scope, until: until)
                    try await changeEntry(command)
                }
            }
            .confirmationDialog("Remove this entry?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                                presenting: deleting) { entry in
                Button("Remove entry", role: .destructive) {
                    Task { _ = await model.attempt(refreshAfter: false) { try await changeEntry(.note("remove", shown: entry)) } }
                }.disabled(!model.chiefEnabled)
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
                Button("Edit") { editor = Editor(entry: entry, scope: entry.scope) }.accessibilityLabel("Edit entry: \(entry.text)")
                Button("Remove", role: .destructive) { deleting = entry }.accessibilityLabel("Remove entry: \(entry.text)")
            }.disabled(changing || !model.chiefEnabled)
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

    private func changeEntry(_ command: ChiefCommand) async throws {
        guard model.chiefEnabled else { throw BoardError(text: BoardError.chiefOff) }
        guard !changing else { return }
        changing = true
        defer { changing = false }
        do {
            try await model.chiefAction("/v1/chief/brain", command, refreshAfter: false)
            await read(scope)
        } catch {
            if (error as? BoardError)?.text == BoardError.changed { await read(scope) }
            throw error
        }
    }
}

private struct ChiefMemoryEditor: View {
    @Environment(BoardModel.self) private var model
    var title: String
    @State var text: String
    @State var kind: String
    @State var until: String
    var save: (String, String, String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let problem { Text(problem).foregroundStyle(Look.warn) }
                TextField("Entry", text: $text)
                Picker("Kind", selection: $kind) {
                    ForEach(["fact", "preference", "decision", "lesson"], id: \.self) { Text($0.capitalized).tag($0) }
                }
                TextField("Use until (YYYY-MM-DD, optional)", text: $until)
            }
            .disabled(saving).formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle(title).toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: commit).disabled(saving || !model.chiefEnabled || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 540, minHeight: 300)
        #endif
    }

    private func commit() {
        let draft = (text, kind, until)
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                try await save(draft.0, draft.1, draft.2)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
