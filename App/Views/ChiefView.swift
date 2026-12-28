import OrivDesign
import SwiftUI

struct ChiefTodayCard: View {
    let chief: ChiefSnapshot

    var body: some View {
        if chief.on {
            NavigationLink(value: Spot.chief) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(chiefLabel).font(.system(.footnote, design: .rounded, weight: .bold)).foregroundStyle(Look.brandInk)
                    Text(chief.brief?.headline?.text ?? "Your brief is on its way.")
                        .font(.subheadline).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(chief.waiting == 0 ? "Nothing to check" : "\(chief.waiting) \(chief.waiting == 1 ? "suggestion" : "suggestions")")
                            .font(.system(.footnote, design: .rounded, weight: .semibold)).foregroundStyle(Look.brandInk)
                        Chevron()
                    }
                    .fixedSize()
                }
                .whisperBar()
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the Chief of staff")
        } else {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet.rectangle").foregroundStyle(Look.ink3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chief of staff is off").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink)
                    Text("Daily brief and suggested next steps").font(.footnote).foregroundStyle(Look.ink2)
                }
                Spacer(minLength: 8)
                NavigationLink("Turn on", value: Spot.chief).glassButton().controlSize(.small)
            }
            .tonalBand(padding: 14)
        }
    }

    private var chiefLabel: String {
        guard let at = chief.brief?.at, at > 0 else { return "Chief" }
        return "Chief, \(Look.clock(at.date))"
    }
}

struct ChiefView: View {
    @Environment(BoardModel.self) private var model
    @State private var changing = false
    @State private var lastDecision = ""
    @State private var loadingPending = false
    @State private var width: CGFloat = 0
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardWidth) private var offscreenWidth
    private var effectiveWidth: CGFloat { offscreenWidth ?? width }
    #else
    private var effectiveWidth: CGFloat { width }
    #endif

    var body: some View {
        if let chief = model.board.chief {
            Screen(title: "Chief of staff") {
                ProblemBar()
                if !chief.on {
                    off(chief)
                } else {
                    if !chief.lastProblem.isEmpty {
                        AlertBanner(text: failureText(chief))
                    }
                    if chief.state == "limited" {
                        AlertBanner(text: "Today's Chief limit has been reached. Resumes tomorrow.")
                    }
                    #if os(macOS)
                    brief(chief)
                    suggestionsAndNotes(chief)
                    #else
                    suggestionsAndNotes(chief)
                    brief(chief)
                    #endif
                    ChiefAskView(answers: chief.recentAsks, wide: effectiveWidth >= 700)
                    footer(chief)
                }
            } trailing: {
                headerMeta(chief)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Chief of staff").toolbarTitleDisplayModeInline()
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: Spot.chiefSettings) { Image(systemName: "gearshape") }
                        .accessibilityLabel("Chief settings")
                }
            }
            #endif
            .refreshable { await model.refreshChief() }
        }
    }

    @ViewBuilder private func headerMeta(_ chief: ChiefSnapshot) -> some View {
        #if os(macOS)
        if effectiveWidth == 0 || effectiveWidth >= 500 {
            HStack(spacing: 14) {
                if !chief.on {
                    Text("Off")
                } else {
                    if let at = chief.brief?.at, at > 0 {
                        Text("Written \(Look.clock(at.date))")
                    }
                    if chief.state != "working", let next = chief.nextBrief ?? chief.nextWake, next > 0 {
                        Text(chief.lastProblem.isEmpty
                             ? "Next brief \(Look.clock(next.date))"
                             : "Next try \(Look.clock(next.date))")
                    }
                }
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Look.ink3).monospacedDigit().padding(.top, 5)
        }
        #else
        EmptyView()
        #endif
    }

    private func failureText(_ chief: ChiefSnapshot) -> String {
        if let next = chief.nextWake ?? chief.nextBrief, next > 0 {
            let when = Look.clock(next.date)
            return "\(chief.lastProblem) Next try at \(when)."
        }
        return chief.lastProblem
    }

    private func off(_ chief: ChiefSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Look.gap) {
            VStack(alignment: .leading, spacing: 14) {
                Text("A morning brief and suggested next steps").font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(Look.ink)
                Text("The Chief follows your projects, writes a short brief each morning, and drafts replies, tasks, or notes. Nothing is sent or saved until you approve it.")
                    .foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                Text("\(chief.whoPays == "key" ? "Uses your Claude API key." : "Uses your Claude plan.") Up to \(chief.dailyRuns) checks or \(chiefCost(chief.dailyDollars)) a day at your current limits.")
                    .font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { offButtons }
                    VStack(alignment: .leading, spacing: 10) { offButtons }
                }
                .padding(.top, 2)
            }
            .focusCard(padding: 22)

            let columns = effectiveWidth >= 660 ? Array(repeating: GridItem(.flexible(), spacing: 28, alignment: .top), count: 3)
                : [GridItem(.flexible(), alignment: .top)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                offPoint("Daily brief", "Summarises what needs you first, what stalled, and upcoming risks.")
                offPoint("You stay in charge", "Every chat message, task, and note waits for your tap before anything runs.")
                offPoint("Strict daily limits", "Pauses until tomorrow if it reaches your check or spending cap.")
            }
        }
    }

    @ViewBuilder private var offButtons: some View {
        Button("Switch on the Chief") {
            changing = true
            Task {
                _ = await model.attempt(refreshAfter: false) {
                    let reply = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: ["on": true])
                    if reply.ok != true { throw BoardError(text: "The Board did not confirm the change") }
                }
                changing = false
            }
        }
        .mainButton().disabled(changing)
        NavigationLink("Chief settings", value: Spot.chiefSettings).glassButton().controlSize(.large)
    }

    private func offPoint(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Look.heading).foregroundStyle(Look.ink)
            Text(text).font(.subheadline).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func brief(_ chief: ChiefSnapshot) -> some View {
        let content = Group {
            if let brief = chief.brief, let headline = brief.headline, !headline.text.isEmpty {
                let thenLines = (brief.needs + brief.moved).filter { !$0.text.isEmpty }
                let allStatements = [headline] + thenLines + (brief.risk.map { [$0] } ?? [])
                let sources = allStatements.flatMap { $0.evidence.map(\.readable).filter { !$0.isEmpty } }

                VStack(alignment: .leading, spacing: 12) {
                    if effectiveWidth >= 700 {
                        HStack(alignment: .top, spacing: 20) {
                            briefColumn("First", tone: Look.brand, lines: [headline.text], lead: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if !thenLines.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(width: 0.5)
                                briefColumn("Then", tone: Look.ink3, lines: thenLines.prefix(3).map(\.text))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let risk = brief.risk, !risk.text.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(width: 0.5)
                                briefColumn("Risk", tone: Look.warn, lines: [risk.text])
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            briefColumn("First", tone: Look.brand, lines: [headline.text], lead: true)
                            if !thenLines.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(height: 0.5)
                                briefColumn("Then", tone: Look.ink3, lines: thenLines.prefix(4).map(\.text))
                            }
                            if let risk = brief.risk, !risk.text.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(height: 0.5)
                                briefColumn("Risk", tone: Look.warn, lines: [risk.text])
                            }
                        }
                    }

                    if !sources.isEmpty {
                        Rectangle().fill(Look.line).frame(height: 0.5)
                        DisclosureGroup("Sources") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(sources.enumerated()), id: \.offset) { _, line in
                                    Text(verbatim: line).font(.footnote).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                        }
                        .font(.subheadline).foregroundStyle(Look.ink3)
                    }
                }
                .tonalBand()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if chief.state == "working" {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("The Chief is checking your projects.") }
                    } else {
                        Text("No brief yet.").font(Look.name)
                    }
                    if chief.state != "working", let next = chief.nextBrief ?? chief.nextWake, next > 0 {
                        Text("Next brief \(next.date, format: .relative(presentation: .named)).")
                            .font(.subheadline).foregroundStyle(Look.ink2)
                    }
                }
                .foregroundStyle(Look.ink).tonalBand()
            }
        }

        if effectiveWidth >= 700 {
            content
        } else {
            let written: String? = chief.brief.flatMap { $0.at > 0 ? "Written \(Look.clock($0.at.date))" : nil }
            OpenSection("Morning brief", underlined: false, content: { content }, trailing: {
                if let written { Text(written).font(.footnote).foregroundStyle(Look.ink3).monospacedDigit() }
            })
        }
    }

    private func briefColumn(_ label: String, tone: Color, lines: [String], lead: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(.caption, design: .rounded, weight: .bold)).foregroundStyle(tone)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(lead ? .subheadline.weight(.semibold) : .subheadline)
                    .foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func suggestionsAndNotes(_ chief: ChiefSnapshot) -> some View {
        let allSuggestions = model.chiefPending?.suggestions ?? chief.suggestions
        let visible = allSuggestions.filter { ["waiting", "mayHaveBeenSent", "mayHaveBeenAdded"].contains($0.status) }
        let notesList = model.chiefPending?.notesToCheck ?? chief.notesToCheck
        let count = visible.count + notesList.count

        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Suggestions").font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    if count > 0 { Tag("\(count)", tone: .brand) }
                    Spacer(minLength: 8)
                    if count > 0 {
                        Text("Nothing is sent or added without you").font(.footnote).foregroundStyle(Look.ink3).lineLimit(1)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Suggestions").font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                        if count > 0 { Tag("\(count)", tone: .brand) }
                    }
                    if count > 0 {
                        Text("Nothing is sent or added without you").font(.footnote).foregroundStyle(Look.ink3)
                    }
                }
            }

            if !lastDecision.isEmpty {
                Text(lastDecision).font(.subheadline).foregroundStyle(Look.ok).accessibilityAddTraits(.updatesFrequently)
            }

            if visible.isEmpty && notesList.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(Look.line).frame(height: 0.5)
                    Text("Nothing waiting for you.").font(.subheadline).foregroundStyle(Look.ink2)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    let messages = visible.filter(\.message)
                    let ideas = visible.filter { !$0.message }
                    ForEach(messages) { suggestion in
                        ChiefSuggestionRow(suggestion: suggestion) { lastDecision = $0 }.focusCard()
                    }
                    if effectiveWidth >= 700, ideas.count + notesList.count >= 2 {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)], spacing: 12) {
                            ForEach(ideas) { suggestion in
                                ChiefSuggestionRow(suggestion: suggestion) { lastDecision = $0 }.focusCard()
                            }
                            ForEach(notesList) { note in
                                ChiefStandaloneNoteCard(note: note).focusCard()
                            }
                        }
                    } else {
                        ForEach(ideas) { suggestion in
                            ChiefSuggestionRow(suggestion: suggestion) { lastDecision = $0 }.focusCard()
                        }
                        let groups = Dictionary(grouping: notesList, by: \.scope)
                        ForEach(groups.keys.sorted { chiefScope($0, model) < chiefScope($1, model) }, id: \.self) { scope in
                            ChiefNotesGroup(name: chiefScope(scope, model), notes: groups[scope] ?? [])
                        }
                    }
                }
            }

            if chief.omittedCount > 0 && model.chiefPending == nil {
                Button("\(chief.omittedCount) more", action: loadPending).glassButton().disabled(loadingPending)
            }
        }
    }

    private func footer(_ chief: ChiefSnapshot) -> some View {
        let spend = "Spent today \(chiefCost(chief.dollarsToday)) of \(chiefCost(chief.dailyDollars))"
        return Group {
            if effectiveWidth >= 700 {
                VStack(spacing: 12) {
                    Rectangle().fill(Look.line).frame(height: 0.5)
                    HStack(spacing: 22) {
                        NavigationLink(value: Spot.chiefBrain) {
                            HStack(spacing: 6) { Text("What the Chief knows").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink); Chevron() }
                        }.buttonStyle(.plain)
                        NavigationLink(value: Spot.chiefSettings) {
                            HStack(spacing: 6) { Text("Chief settings").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink); Chevron() }
                        }.buttonStyle(.plain)
                        Spacer(minLength: 8)
                        Text(spend).font(.caption).foregroundStyle(Look.ink3).monospacedDigit()
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    OpenList(rowPadding: 12) {
                        NavigationLink(value: Spot.chiefBrain) {
                            HStack { Text("What the Chief knows").foregroundStyle(Look.ink); Spacer(); Chevron() }
                        }.buttonStyle(.plain)
                        NavigationLink(value: Spot.chiefSettings) {
                            HStack { Text("Chief settings").foregroundStyle(Look.ink); Spacer(); Chevron() }
                        }.buttonStyle(.plain)
                    }
                    Text(spend).font(.caption).foregroundStyle(Look.ink3).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .center)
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
}

@MainActor func chiefScope(_ scope: String, _ model: BoardModel) -> String {
    switch scope {
    case "you": "You"
    case "lessons": "Lessons"
    default: model.project(scope)?.name ?? "Project no longer listed"
    }
}

/// Wraps buttons without forcing a shared button style (Brief-4 point 1).
struct ChiefButtons<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { content }
        }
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
    private var projectName: String { chiefScope(suggestion.project, model) }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    if let project = model.project(suggestion.project) { ProjectDot(name: project.name) }
                    Text(projectName).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink2)
                    Spacer(minLength: 8)
                    Text(suggestion.message ? "Message" : "Task").font(.caption).foregroundStyle(Look.ink3)
                }
                Text(verbatim: suggestion.title).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if !suggestion.message {
                    Text("Adds a task to \(projectName)").font(.footnote).foregroundStyle(Look.ink3)
                } else if !suggestion.reason.isEmpty {
                    Text(verbatim: suggestion.reason).font(.subheadline).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }

            if suggestion.message {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left").font(.caption).accessibilityHidden(true)
                        if let session {
                            Text("To chat: \(session.title), \(agentName(session.agent))")
                        } else {
                            Text("This chat is no longer listed").foregroundStyle(Look.warn)
                        }
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(session == nil ? Look.warn : Look.ink2)
                    Text(verbatim: suggestion.text).font(.subheadline).textSelection(.enabled)
                        .foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Look.inset, in: .rect(cornerRadius: Look.innerRadius))
                .overlay { RoundedRectangle(cornerRadius: Look.innerRadius).strokeBorder(Look.line, lineWidth: 0.5) }
            }

            if suggestion.status == "mayHaveBeenSent" {
                Text("May already be in the chat. Open the chat to check.").font(.subheadline).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if let at = suggestion.session {
                    NavigationLink("Open chat") { ChatScreen(target: .thread(at), title: session?.title ?? "Session chat") }
                        .glassButton().accessibilityLabel("Open chat for \(suggestion.title)")
                }
            } else if suggestion.status == "mayHaveBeenAdded" {
                Text("May have been added. Check the project's tasks.").font(.subheadline).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if model.project(suggestion.project) != nil {
                    NavigationLink("Open project", value: Spot.project(suggestion.project)).glassButton()
                }
            } else {
                let problem = status.isEmpty ? suggestion.decisionReason : status
                if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(Look.warn) }
                ChiefButtons {
                    Button(action) { decide("approve", shown: suggestion) }
                        .accentButton()
                        .disabled(suggestion.message && session == nil)
                        .accessibilityLabel("\(action): \(suggestion.title)")
                    Button("Edit") {
                        draft = suggestion.message ? suggestion.text : suggestion.title
                        editor = Editor(shown: suggestion, declining: false)
                    }
                    .glassButton()
                    .accessibilityLabel("Edit \(suggestion.title)")
                    Button("Decline") { draft = ""; editor = Editor(shown: suggestion, declining: true) }
                        .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink2)
                        .padding(.horizontal, 6)
                        .accessibilityLabel("Decline \(suggestion.title)")
                }
                .disabled(sending || !model.chiefEnabled)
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
    var wide = false
    @State private var question = ""
    @State private var sending = false
    @State private var queued = false
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var drawing
    #endif

    private var empty: Bool { question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(Look.lineStrong).frame(height: 0.5)
            if wide, let first = answers.first {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ask the Chief").font(Look.heading).foregroundStyle(Look.ink)
                        askBar
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    answerBlock(first).frame(maxWidth: .infinity, alignment: .leading)
                }
                if answers.count > 1 {
                    OpenList { ForEach(Array(answers.dropFirst().prefix(5).enumerated()), id: \.offset) { _, ans in answerBlock(ans) } }
                }
            } else {
                Text("Ask the Chief").font(Look.heading).foregroundStyle(Look.ink)
                askBar
                OpenList {
                    ForEach(Array(answers.prefix(6).enumerated()), id: \.offset) { _, ans in answerBlock(ans) }
                }
            }
        }
        .onChange(of: answers.first?.at) { _, _ in queued = false }
    }

    private var askBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                field
                Button("Ask", action: ask).glassButton().disabled(sending || empty || !model.chiefEnabled)
            }
            if queued { Text("Question queued.").font(.footnote).foregroundStyle(Look.ink3) }
        }
    }

    private func answerBlock(_ answer: ChiefAnswer) -> some View {
        let lines = ([answer.headline].compactMap(\.self) + answer.points).filter { !$0.text.isEmpty }
        let sources = lines.flatMap { $0.evidence.map(\.readable).filter { !$0.isEmpty } }
        return VStack(alignment: .leading, spacing: 5) {
            if !answer.question.isEmpty { Text(verbatim: answer.question).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink) }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.text).font(.subheadline).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if !sources.isEmpty {
                    DisclosureGroup("Sources") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(sources.enumerated()), id: \.offset) { _, src in
                                Text(verbatim: src).font(.caption).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    }
                    .font(.caption).foregroundStyle(Look.ink3)
                }
                Spacer(minLength: 8)
                if answer.at > 0 { Ago(at: answer.at) }
            }
        }
    }

    @ViewBuilder private var field: some View {
        #if DEBUG && os(macOS)
        if drawing {
            Text("What would you like to know?").font(.subheadline).foregroundStyle(Look.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Look.surface, in: .capsule)
                .overlay { Capsule().strokeBorder(Look.lineStrong, lineWidth: 1) }
        } else { questionField }
        #else
        questionField
        #endif
    }

    private var questionField: some View {
        TextField("What would you like to know?", text: $question)
            .textFieldStyle(.roundedBorder)
            .onSubmit { if !empty && !sending && model.chiefEnabled { ask() } }
    }

    private func ask() {
        let submitted = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitted.isEmpty, !sending, model.chiefEnabled else { return }
        sending = true
        Task {
            if await model.attempt(refreshAfter: false, { try await model.askChief(submitted) }) {
                queued = true
                if question.trimmingCharacters(in: .whitespacesAndNewlines) == submitted { question = "" }
            }
            sending = false
        }
    }
}
