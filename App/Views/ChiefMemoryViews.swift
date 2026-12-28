import OrivDesign
import SwiftUI

func plainDate(_ raw: String) -> String {
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withFullDate]
    guard let date = iso.date(from: raw) else { return raw }
    return date.formatted(.dateTime.day().month(.abbreviated).year())
}

func plainNoteSource(_ raw: String) -> String {
    guard raw.hasPrefix("history:") else { return raw }
    let trimmed = raw.dropFirst("history:".count).trimmingCharacters(in: .whitespaces)
    let parts = trimmed.split(separator: " ", maxSplits: 1)
    guard parts.count == 2 else { return "From \(trimmed)" }
    let provider = parts[0].lowercased() == "claude" ? "Claude Code" : String(parts[0])
    return "From \(provider), \(plainDate(String(parts[1])))"
}

/// Standalone raised note card used in Mac Chief 2-column suggestion grid.
struct ChiefStandaloneNoteCard: View {
    @Environment(BoardModel.self) private var model
    var note: ChiefNote
    @State private var editing: ChiefNote?
    @State private var changing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(note.repeatsEntry == nil ? "Note to remember" : "This happened again")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Look.brand)
                    Spacer(minLength: 8)
                    if !note.from.isEmpty {
                        Text(verbatim: plainNoteSource(note.from)).font(.caption).foregroundStyle(Look.ink3)
                    }
                }
                Text(verbatim: note.text).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                Text("Saves to What the Chief knows").font(.footnote).foregroundStyle(Look.ink3)
            }
            if note.from.hasPrefix("history:") {
                ForEach(Array(note.evidence.enumerated()), id: \.offset) { _, quote in
                    Text("“\(quote.text)”").font(.footnote).italic().foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            ChiefButtons {
                Button("Keep") { change(.note("keep", shown: note)) }
                    .accentButton()
                    .accessibilityLabel("Keep note: \(note.text)")
                Button("Edit") { editing = note }
                    .glassButton()
                    .accessibilityLabel("Edit note: \(note.text)")
                Button("Remove", role: .destructive) { change(.note("remove", shown: note)) }
                    .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.bad)
                    .padding(.horizontal, 6)
                    .accessibilityLabel("Remove note: \(note.text)")
            }
            .disabled(changing || !model.chiefEnabled)
        }
        .sheet(item: $editing) { shown in
            ChiefMemoryEditor(title: "Edit note", text: shown.text, kind: shown.kind, until: shown.until) { text, kind, until in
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

struct ChiefNotesGroup: View {
    @Environment(BoardModel.self) private var model
    var name: String
    var notes: [ChiefNote]
    @State private var expanded = true
    @State private var confirming = false
    @State private var keeping = false
    @State private var shownNotes: [ChiefNote] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(notes) { note in
                ChiefStandaloneNoteCard(note: note).focusCard()
            }
            if notes.count > 1 {
                Button("Keep all in \(name)") { shownNotes = notes; confirming = true }
                    .glassButton().disabled(keeping || !model.chiefEnabled)
            }
        }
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

struct ChiefBrainView: View {
    @Environment(BoardModel.self) private var model
    let sample: ChiefBrain?
    @State private var scope = "you"
    @State private var notes: [ChiefMemory] = []
    @State private var problem: String?
    @State private var loading = true
    @State private var editor: Editor?
    @State private var deleting: ChiefMemory?
    @State private var changing = false

    init(sample: ChiefBrain? = nil) {
        self.sample = sample
        _notes = State(initialValue: sample?.entries.filter { $0.scope == "you" } ?? [])
        _loading = State(initialValue: sample == nil)
    }

    struct Editor: Identifiable {
        var id = UUID()
        var note: ChiefMemory?
        let scope: String
    }

    var body: some View {
        if model.board.chief != nil {
            Screen(title: "What the Chief knows") {
                ProblemBar()
                scopePicker
                if loading {
                    ProgressView().accessibilityLabel("Reading notes")
                } else if let problem {
                    AlertBanner(text: problem)
                } else if notes.isEmpty {
                    Text("No notes saved here yet.").font(.subheadline).foregroundStyle(Look.ink2).padding(.vertical, 8)
                } else {
                    OpenList(rowPadding: 13) {
                        ForEach(notes) { note in row(note) }
                    }
                }
            } trailing: {
                #if os(macOS)
                Button("Add note", systemImage: "plus") { editor = Editor(scope: scope) }
                    .glassButton().controlSize(.small).disabled(changing || loading || !model.chiefEnabled)
                #endif
            }
            .navigationTitle("What the Chief knows").toolbarTitleDisplayModeInline()
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add note", systemImage: "plus") { editor = Editor(scope: scope) }
                        .disabled(changing || loading || !model.chiefEnabled)
                }
            }
            #endif
            .task(id: scope) { await read(scope) }
            .refreshable { await read(scope) }
            .sheet(item: $editor) { item in
                ChiefMemoryEditor(title: item.note == nil ? "Add note" : "Edit note", text: item.note?.text ?? "",
                                  kind: item.note?.kind ?? "fact", until: item.note?.until ?? "") { text, kind, until in
                    let command = item.note.map { ChiefCommand.note("edit", shown: $0, text: text, kind: kind, until: until) }
                        ?? ChiefCommand(action: "add", text: text, kind: kind, scope: item.scope, until: until)
                    try await changeNote(command)
                }
            }
            .confirmationDialog("Remove this note?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                                presenting: deleting) { note in
                Button("Remove note", role: .destructive) {
                    Task { _ = await model.attempt(refreshAfter: false) { try await changeNote(.note("remove", shown: note)) } }
                }.disabled(!model.chiefEnabled)
            } message: { note in Text(verbatim: note.text) }
        }
    }

    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    #endif

    private var scopePicker: some View {
        HStack(spacing: 12) {
            Text("About").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink2)
            #if os(macOS)
            let pills = HStack(spacing: 8) {
                scopePill("You", id: "you")
                scopePill("Lessons", id: "lessons")
                ForEach(model.board.projects.prefix(5)) { project in scopePill(project.name, id: project.id, dot: project.name) }
            }
            .padding(.vertical, 2)
            #if DEBUG
            if offscreen {
                pills
            } else {
                ScrollView(.horizontal) { pills }.scrollIndicators(.hidden)
            }
            #else
            ScrollView(.horizontal) { pills }.scrollIndicators(.hidden)
            #endif
            #else
            Spacer()
            Picker("About", selection: $scope) {
                Text("You").tag("you")
                Text("Lessons").tag("lessons")
                ForEach(model.board.projects) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            #endif
        }
    }

    private func scopePill(_ label: String, id: String, dot: String? = nil) -> some View {
        let on = scope == id
        return Button { withAnimation(.snappy) { scope = id } } label: {
            HStack(spacing: 6) {
                if let dot { ProjectDot(name: dot) }
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(on ? .white : Look.ink)
            }
            .padding(.horizontal, 13).padding(.vertical, 7).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(Look.brandFill).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ note: ChiefMemory) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(note.kind.capitalized).font(.system(.caption, design: .rounded, weight: .bold)).foregroundStyle(Look.brand)
                if !note.from.isEmpty || !note.until.isEmpty {
                    let parts = [note.from.isEmpty ? nil : plainNoteSource(note.from), note.until.isEmpty ? nil : "until \(plainDate(note.until))"].compactMap(\.self)
                    Text(verbatim: parts.joined(separator: ", ")).font(.caption).foregroundStyle(Look.ink3)
                }
                Spacer(minLength: 8)
                #if os(macOS)
                noteActions(note)
                #endif
            }
            Text(verbatim: note.text).font(.body).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
            if note.repeats > 0 {
                Text("Happened again \(note.repeats) \(note.repeats == 1 ? "time" : "times")").font(.caption).foregroundStyle(Look.ink3)
            }
            #if os(iOS)
            noteActions(note).padding(.top, 2)
            #endif
        }
    }

    private func noteActions(_ note: ChiefMemory) -> some View {
        HStack(spacing: 14) {
            Button("Edit") { editor = Editor(note: note, scope: note.scope) }
                .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink2)
                .accessibilityLabel("Edit note: \(note.text)")
            Button("Remove", role: .destructive) { deleting = note }
                .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.bad)
                .accessibilityLabel("Remove note: \(note.text)")
        }
        .disabled(changing || !model.chiefEnabled)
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
            notes = brain.entries.filter { $0.scope == chosen }
            loading = false
        } catch {
            guard !Task.isCancelled, scope == chosen else { return }
            problem = error.localizedDescription
            loading = false
        }
    }

    private func changeNote(_ command: ChiefCommand) async throws {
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
    @State var hasEndDate: Bool
    @State var endDate: Date
    var save: (String, String, String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var problem: String?

    init(title: String, text: String, kind: String, until: String, save: @escaping (String, String, String) async throws -> Void) {
        self.title = title
        _text = State(initialValue: text)
        _kind = State(initialValue: kind)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withFullDate]
        if let parsed = iso.date(from: until) {
            _hasEndDate = State(initialValue: true)
            _endDate = State(initialValue: parsed)
        } else {
            _hasEndDate = State(initialValue: false)
            _endDate = State(initialValue: Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now)
        }
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem { Text(problem).foregroundStyle(Look.warn) }
                TextField("Note", text: $text, axis: .vertical).lineLimit(2...6)
                Picker("Kind", selection: $kind) {
                    ForEach(["fact", "preference", "decision", "lesson"], id: \.self) { Text($0.capitalized).tag($0) }
                }
                Toggle("Set end date", isOn: $hasEndDate)
                if hasEndDate {
                    DatePicker("Use until", selection: $endDate, displayedComponents: .date)
                }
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
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withFullDate]
        let until = hasEndDate ? iso.string(from: endDate) : ""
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
