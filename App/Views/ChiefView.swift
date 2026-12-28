import OrivDesign
import SwiftUI

struct ChiefTodayCard: View {
    let chief: ChiefSnapshot

    var body: some View {
        if chief.on {
            NavigationLink(value: Spot.chief) {
                HStack(alignment: .top, spacing: OrivSpacing.medium) {
                    Image(systemName: "list.bullet.rectangle").foregroundStyle(Look.brand).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                        Text("Chief of staff").font(Look.name).foregroundStyle(Look.ink)
                        Text(chief.brief?.headline?.text ?? "Your brief is on its way.")
                            .font(.subheadline).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                        Text(chief.waiting == 0 ? "Nothing to check" : "\(chief.waiting) \(chief.waiting == 1 ? "item" : "items") to check")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
                    }
                    Spacer(minLength: 0)
                    Chevron()
                }
                .solidCard()
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the Chief of staff")
        } else {
            NavigationLink("Switch on the Chief in Settings", value: Spot.chiefSettings)
                .font(.footnote).foregroundStyle(Look.ink3)
        }
    }
}

struct ChiefView: View {
    @Environment(BoardModel.self) private var model
    @State private var changing = false
    @State private var lastDecision = ""
    @State private var loadingPending = false

    var body: some View {
        if let chief = model.board.chief {
            Screen(title: "Chief of staff", width: 790) {
                ProblemBar()
                if !chief.on {
                    off(chief)
                } else {
                    brief(chief)
                    suggestions(model.chiefPending?.suggestions ?? chief.suggestions)
                    notes(model.chiefPending?.notesToCheck ?? chief.notesToCheck)
                    if chief.omittedCount > 0 && model.chiefPending == nil {
                        Button("\(chief.omittedCount) more", action: loadPending).buttonStyle(.glass).disabled(loadingPending)
                    }
                    ChiefAskView(answers: chief.recentAsks)
                    SectionBox("What it knows") {
                        Panel {
                            NavigationLink(value: Spot.chiefBrain) {
                                HStack {
                                    Label("Your preferences, lessons and projects", systemImage: "book.closed")
                                    Spacer(minLength: 0)
                                    Chevron()
                                }.foregroundStyle(Look.ink)
                            }.buttonStyle(.plain)
                        }
                    }
                    settingsLink
                }
            }
            .navigationTitle("Chief of staff").toolbarTitleDisplayModeInline()
            .refreshable { await model.refreshChief() }
        }
    }

    private func off(_ chief: ChiefSnapshot) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            Text("A brief on what moved and what needs you").font(Look.heading).foregroundStyle(Look.ink)
            Text("The Chief follows your projects, prepares a daily brief and suggests what you might do next. Messages, tasks and notes wait for your approval.")
                .foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
            Text("\(chief.payer). Up to \(chief.dailyRuns) runs or \(chiefCost(chief.dailyDollars)) a day at your current limits.")
                .font(.subheadline).foregroundStyle(Look.ink3)
            Button("Switch on the Chief") {
                changing = true
                Task {
                    _ = await model.attempt(refreshAfter: false) {
                        let reply = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: ["on": true])
                        if reply.ok != true { throw BoardError(text: "The Board did not confirm the change") }
                    }
                    changing = false
                }
            }.mainButton().disabled(changing)
        }.solidCard()
    }

    @ViewBuilder private func brief(_ chief: ChiefSnapshot) -> some View {
        SectionBox("The brief") {
            if !chief.lastProblem.isEmpty {
                Label(chief.lastProblem, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Look.warn).askCard()
            }
            if chief.state == "limited" {
                Text("Today's Chief limit has been reached. The Board is still watching for changes.")
                    .font(.subheadline).foregroundStyle(Look.warn).askCard()
            }
            if let brief = chief.brief, let headline = brief.headline, !headline.text.isEmpty {
                Panel {
                    VStack(alignment: .leading, spacing: OrivSpacing.small) {
                        ChiefStatementRow(statement: headline, headline: true)
                        if brief.at > 0 {
                            HStack(spacing: 4) {
                                Text("Written").font(.caption).foregroundStyle(Look.ink3)
                                Ago(at: brief.at)
                            }.accessibilityElement(children: .combine)
                        }
                    }
                    briefRows("Needs you", Array(brief.needs.prefix(5)))
                    briefRows("What moved", brief.moved)
                    if let risk = brief.risk { briefRows("Risk", [risk]) }
                }
            } else {
                VStack(alignment: .leading, spacing: OrivSpacing.small) {
                    if chief.state == "working" {
                        HStack { ProgressView().controlSize(.small); Text("The Chief is working.") }
                    } else {
                        Text("No brief yet.").font(Look.name)
                    }
                    if let next = chief.nextBrief ?? chief.nextWake, next > 0 {
                        Text("Next brief \(next.date, format: .relative(presentation: .named)).")
                            .font(.subheadline).foregroundStyle(Look.ink2)
                    }
                }.foregroundStyle(Look.ink).solidCard()
            }
        }
    }

    @ViewBuilder private func briefRows(_ title: String, _ statements: [ChiefStatement]) -> some View {
        if statements.contains(where: { !$0.text.isEmpty }) {
            VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                Text(title).font(Look.name).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                ForEach(Array(statements.enumerated()), id: \.offset) { _, line in
                    if !line.text.isEmpty { ChiefStatementRow(statement: line) }
                }
            }
        }
    }

    private func loadPending() {
        loadingPending = true
        Task {
            defer { loadingPending = false }
            _ = await model.attempt(refreshAfter: false) { try await model.loadChiefPending() }
        }
    }

    private func suggestions(_ suggestions: [ChiefSuggestion]) -> some View {
        let visible = suggestions.filter { ["waiting", "mayHaveBeenSent", "mayHaveBeenAdded"].contains($0.status) }
        return SectionBox("Suggestions") {
            if !lastDecision.isEmpty {
                Text(lastDecision).font(.subheadline).foregroundStyle(Look.ok)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if visible.isEmpty {
                Text("Nothing to decide right now.").foregroundStyle(Look.ink2).solidCard()
            } else {
                Panel { ForEach(visible) { ChiefSuggestionRow(suggestion: $0) { lastDecision = $0 } } }
            }
        }
    }

    private func notes(_ notes: [ChiefNote]) -> some View {
        let groups = Dictionary(grouping: notes, by: \.scope)
        return SectionBox("Notes to check") {
            if notes.isEmpty {
                Text("No notes to check.").foregroundStyle(Look.ink2).solidCard()
            } else {
                ForEach(groups.keys.sorted { chiefScope($0, model) < chiefScope($1, model) }, id: \.self) { scope in
                    ChiefNotesGroup(name: chiefScope(scope, model), notes: groups[scope] ?? [])
                }
            }
        }
    }

    private var settingsLink: some View {
        NavigationLink(value: Spot.chiefSettings) {
            HStack {
                Label("Chief settings", systemImage: "gearshape")
                Spacer(minLength: 0)
                Chevron()
            }.font(.subheadline).foregroundStyle(Look.ink2).solidCard(padding: OrivSpacing.medium)
        }.buttonStyle(.plain)
    }
}

@MainActor func chiefScope(_ scope: String, _ model: BoardModel) -> String {
    switch scope {
    case "you": "You"
    case "lessons": "Lessons"
    default: model.project(scope)?.name ?? "Project no longer listed"
    }
}

struct ChiefStatementRow: View {
    let statement: ChiefStatement
    var headline = false

    var body: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            Text(verbatim: statement.text).font(headline ? Look.heading : .body)
                .foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(headline ? .isHeader : [])
            let evidence = statement.evidence.filter { !$0.readable.isEmpty }
            if !evidence.isEmpty {
                DisclosureGroup("Why?") {
                    VStack(alignment: .leading, spacing: OrivSpacing.small) {
                        ForEach(Array(evidence.enumerated()), id: \.offset) { _, item in
                            Text(verbatim: item.readable).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, OrivSpacing.xs)
                }.font(.subheadline).foregroundStyle(Look.brand)
                    .accessibilityHint("Shows the evidence for this statement")
            }
        }
    }
}

struct ChiefButtons<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: OrivSpacing.small) { content }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: OrivSpacing.small) { content }
        }.buttonStyle(.glass)
    }
}

struct ChiefSuggestionRow: View {
    @Environment(BoardModel.self) private var model
    var suggestion: ChiefSuggestion
    var result: (String) -> Void
    @State private var editor: Editor?
    @State private var draft = ""
    @State private var sending = false
    @State private var status = ""

    private struct Editor: Identifiable {
        let id = UUID()
        let shown: ChiefSuggestion
        let declining: Bool
    }

    private var action: String { suggestion.message ? "Send" : "Add task" }
    private var session: Session? { model.project(suggestion.project)?.sessions.first { $0.at == suggestion.session } }

    var body: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                Text(chiefScope(suggestion.project, model)).font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
                Text(verbatim: suggestion.title).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if !suggestion.reason.isEmpty { Text(verbatim: suggestion.reason).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true) }
            }
            if suggestion.message {
                VStack(alignment: .leading, spacing: OrivSpacing.small) {
                    Text("To \(session?.title ?? "a session no longer listed")").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink2)
                    Text(verbatim: suggestion.text).textSelection(.enabled)
                        .foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                }
                .padding(OrivSpacing.medium).frame(maxWidth: .infinity, alignment: .leading)
                .background(Look.subtle, in: .rect(cornerRadius: Look.inner))
            }
            if suggestion.status == "mayHaveBeenSent" {
                Text("May have been sent. Check the chat before you send it again.").foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if let at = suggestion.session {
                    NavigationLink("Open chat") { ChatScreen(target: .thread(at), title: session?.title ?? "Session chat") }
                        .buttonStyle(.glass).accessibilityLabel("Open chat for \(suggestion.title)")
                }
            } else if suggestion.status == "mayHaveBeenAdded" {
                Text("May have been added. Check the project’s tasks.").foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if model.project(suggestion.project) != nil {
                    NavigationLink("Open project", value: Spot.project(suggestion.project)).buttonStyle(.glass)
                }
            } else {
                let problem = status.isEmpty ? suggestion.decisionReason : status
                if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(Look.warn) }
                ChiefButtons {
                    Button(action) { decide("approve", shown: suggestion) }.accessibilityLabel("\(action): \(suggestion.title)")
                    Button("Edit") {
                        draft = suggestion.message ? suggestion.text : suggestion.title
                        editor = Editor(shown: suggestion, declining: false)
                    }.accessibilityLabel("Edit \(suggestion.title)")
                    Button("Decline") { draft = ""; editor = Editor(shown: suggestion, declining: true) }.accessibilityLabel("Decline \(suggestion.title)")
                }.disabled(sending || !model.chiefEnabled)
            }
        }
        .sheet(item: $editor) { item in
            ChiefTextSheet(
                title: item.declining ? "Decline suggestion" : "Edit suggestion",
                field: item.declining ? "Reason (optional)" : item.shown.message ? "Message" : "Task title",
                action: item.declining ? "Decline" : item.shown.message ? "Send" : "Add task",
                text: $draft, optional: item.declining, busy: sending || !model.chiefEnabled, problem: status
            ) {
                if item.declining { decide("decline", shown: item.shown, reason: draft) }
                else { decide("approve", shown: item.shown, text: draft) }
            }
        }
    }

    private func decide(_ action: String, shown: ChiefSuggestion, text: String? = nil, reason: String? = nil) {
        guard !sending, model.chiefEnabled else { return }
        sending = true
        status = ""
        Task {
            defer { sending = false }
            do {
                let reply = try await model.decideChief(action, shown: shown, text: text, reason: reason)
                switch reply.status {
                case "approved":
                    result(shown.message ? "Message sent." : "Task added.")
                    editor = nil
                case "declined":
                    result("Suggestion declined.")
                    editor = nil
                case "waiting":
                    status = reply.reason
                default:
                    status = "The Board could not confirm the change. Check the suggestion before trying again."
                }
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

struct ChiefTextSheet: View {
    var title: String
    var field: String
    var action: String
    @Binding var text: String
    var optional = false
    var busy = false
    var problem = ""
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if !problem.isEmpty { Text(problem).foregroundStyle(Look.warn) }
                TextField(field, text: $text, axis: .vertical).lineLimit(3...10).disabled(busy)
            }
                .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
                .navigationTitle(title).toolbarTitleDisplayModeInline()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action, action: save).disabled(busy || (!optional && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 450, idealWidth: 540, minHeight: 260)
        #endif
    }
}

struct ChiefAskView: View {
    @Environment(BoardModel.self) private var model
    var answers: [ChiefAnswer]
    @State private var question = ""
    @State private var sending = false
    @State private var queued = false
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var drawing
    #endif

    var body: some View {
        SectionBox("Ask the Chief") {
            Panel {
                VStack(alignment: .leading, spacing: OrivSpacing.small) {
                    field
                    Button("Ask now", action: ask).buttonStyle(.glass).disabled(sending || !model.chiefEnabled)
                    if queued { Text("Question queued.").font(.subheadline).foregroundStyle(Look.ink3) }
                }
                ForEach(Array(answers.prefix(10).enumerated()), id: \.offset) { _, answer in
                    VStack(alignment: .leading, spacing: OrivSpacing.small) {
                        if !answer.question.isEmpty { Text(verbatim: answer.question).font(Look.name).foregroundStyle(Look.ink) }
                        if let headline = answer.headline, !headline.text.isEmpty { ChiefStatementRow(statement: headline) }
                        ForEach(Array(answer.points.enumerated()), id: \.offset) { _, point in ChiefStatementRow(statement: point) }
                        if answer.at > 0 { Ago(at: answer.at) }
                    }
                }
            }
        }.onChange(of: answers.first?.at) { _, _ in queued = false }
    }

    @ViewBuilder private var field: some View {
        #if DEBUG && os(macOS)
        if drawing {
            Text("What would you like to know?").foregroundStyle(Look.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(OrivSpacing.small).background(Look.subtle, in: .rect(cornerRadius: Look.inner))
        } else { questionField }
        #else
        questionField
        #endif
    }

    private var questionField: some View {
        TextField("What would you like to know?", text: $question, axis: .vertical)
            .textFieldStyle(.roundedBorder).lineLimit(1...4)
    }

    private func ask() {
        guard !sending, model.chiefEnabled else { return }
        let submitted = question
        sending = true
        Task {
            if await model.attempt(refreshAfter: false, { try await model.askChief(submitted) }) {
                queued = true
                if question == submitted { question = "" }
            }
            sending = false
        }
    }
}
