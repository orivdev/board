import OrivDesign
import SwiftUI

struct ChiefTodayCard: View {
    @Environment(BoardModel.self) private var model
    let chief: ChiefSnapshot
    @State private var width: CGFloat = 0

    var body: some View {
        if model.chiefSwitchUnconfirmed {
            AlertBanner(text: BoardModel.chiefSwitchWaiting)
        } else if chief.on {
            let summary = chief.brief?.headline?.text ?? "Your brief is on its way."
            let countText = chief.waiting == 0 ? "Nothing to check" : "\(chief.waiting) \(chief.waiting == 1 ? "suggestion" : "suggestions")"
            NavigationLink(value: Spot.chief) {
                Group {
                    if width >= 560 {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(chiefLabel).font(Look.secondary.weight(.bold)).foregroundStyle(Look.brandInk)
                            Text(summary).font(Look.secondary).foregroundStyle(Look.ink).lineLimit(2)
                                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 4) {
                                Text(countText).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.brandInk)
                                Chevron()
                            }
                            .fixedSize()
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(chiefLabel).font(Look.secondary.weight(.bold)).foregroundStyle(Look.brandInk)
                                Spacer(minLength: 8)
                                HStack(spacing: 4) {
                                    Text(countText).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.brandInk)
                                    Chevron()
                                }
                            }
                            Text(summary).font(Look.secondary).foregroundStyle(Look.ink)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .whisperBar()
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the Chief of staff")
        } else {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet.rectangle").foregroundStyle(Look.ink3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chief of staff is off").font(Look.body.weight(.semibold)).foregroundStyle(Look.ink)
                    Text("Daily brief and suggested next steps").font(Look.small).foregroundStyle(Look.ink2)
                }
                Spacer(minLength: 8)
                NavigationLink("Turn on", value: Spot.chief).secondaryButton()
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

    var body: some View {
        if let chief = model.board.chief {
            Screen(title: "Chief of staff", topNote: topNote(chief)) {
                ProblemBar()
                if model.chiefSwitchUnconfirmed {
                    AlertBanner(text: BoardModel.chiefSwitchWaiting)
                } else if !chief.on {
                    off(chief)
                } else {
                    if !chief.lastProblem.isEmpty { AlertBanner(text: failureText(chief)) }
                    if chief.state == "limited" { AlertBanner(text: "Today's Chief limit has been reached. Resumes tomorrow.") }
                    #if os(macOS)
                    brief(chief)
                    suggestionsAndNotes(chief)
                    #else
                    suggestionsAndNotes(chief)
                    brief(chief)
                    #endif
                    ChiefAskView(answers: chief.recentAsks, wide: width >= 700)
                    footer(chief)
                }
            } trailing: {
                headerMeta(chief)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: Spot.chiefSettings) { Image(systemName: "gearshape") }.accessibilityLabel("Chief settings")
                }
            }
            #endif
            .refreshable { await model.refreshChief() }
        }
    }

    private func nextLine(_ chief: ChiefSnapshot) -> String? {
        guard chief.state != "working", let next = chief.nextBrief ?? chief.nextWake, next > 0 else { return nil }
        return chief.lastProblem.isEmpty ? "Next brief \(Look.upcoming(next.date))" : "Next try \(Look.upcoming(next.date))"
    }

    private func topNote(_ chief: ChiefSnapshot) -> String? {
        if model.chiefSwitchUnconfirmed { return nil }
        if !chief.on { return "Off" }
        return nextLine(chief)
    }

    @ViewBuilder private func headerMeta(_ chief: ChiefSnapshot) -> some View {
        #if os(macOS)
        if !model.chiefSwitchUnconfirmed {
            HStack(spacing: 14) {
                if !chief.on {
                    Text("Off")
                } else {
                    if let at = chief.brief?.at, at > 0 { Text("Written \(Look.clock(at.date))") }
                    if let next = nextLine(chief) { Text(next) }
                }
            }
            .font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink3).monospacedDigit().padding(.top, 6)
        }
        #else
        EmptyView()
        #endif
    }

    private func failureText(_ chief: ChiefSnapshot) -> String {
        if let next = chief.nextWake ?? chief.nextBrief, next > 0 {
            return "\(chief.lastProblem) Next try at \(Look.clock(next.date))."
        }
        return chief.lastProblem
    }

    private func off(_ chief: ChiefSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Look.gap) {
            VStack(alignment: .leading, spacing: 14) {
                Text("A morning brief and suggested next steps").font(Look.heading).foregroundStyle(Look.ink)
                Text("The Chief follows your projects, writes a short brief each morning, and drafts replies, tasks, or notes. Nothing is sent or saved until you approve it.")
                    .font(Look.body).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                Text("\(chief.whoPays == "key" ? "Uses your Claude API key." : "Uses your Claude plan.") Up to \(chief.dailyRuns) checks or \(chiefCost(chief.dailyDollars)) a day at your current limits.")
                    .font(Look.secondary).foregroundStyle(Look.ink3).monospacedDigit()
                #if os(iOS)
                VStack(spacing: 10) {
                    Button { switchOn() } label: {
                        Text("Switch on the Chief").frame(maxWidth: .infinity, minHeight: 35)
                    }
                    .mainButton().disabled(changing)
                    NavigationLink(value: Spot.chiefSettings) {
                        Text("Chief settings").frame(maxWidth: .infinity, minHeight: 35)
                    }
                    .secondaryButton()
                }
                .padding(.top, 2)
                #else
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { offButtons }
                    VStack(alignment: .leading, spacing: 10) { offButtons }
                }
                .padding(.top, 2)
                #endif
            }
            .focusCard(padding: 22)

            if width >= 660 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 28, alignment: .topLeading), count: 3), alignment: .leading, spacing: 16) {
                    offPoint("Daily brief", "Summarises what needs you first, what stalled, and upcoming risks.")
                    offPoint("You stay in charge", "Every chat message, task, and note waits for your tap before anything runs.")
                    offPoint("Strict daily limits", "Pauses until tomorrow if it reaches your check or spending cap.")
                }
            } else {
                OpenList(rowPadding: 14) {
                    offPoint("Daily brief", "Summarises what needs you first, what stalled, and upcoming risks.")
                    offPoint("You stay in charge", "Every chat message, task, and note waits for your tap before anything runs.")
                    offPoint("Strict daily limits", "Pauses until tomorrow if it reaches your check or spending cap.")
                }
            }
        }
    }

    private func switchOn() {
        changing = true
        Task {
            _ = await model.attempt(refreshAfter: false) {
                try await model.setChiefEnabled(true)
            }
            changing = false
        }
    }

    @ViewBuilder private var offButtons: some View {
        Button("Switch on the Chief", action: switchOn).mainButton().disabled(changing)
        NavigationLink("Chief settings", value: Spot.chiefSettings).secondaryButton().controlSize(.large)
    }

    private func offPoint(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Look.heading).foregroundStyle(Look.ink)
            Text(text).font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func brief(_ chief: ChiefSnapshot) -> some View {
        let content = Group {
            if let brief = chief.brief, let headline = brief.headline, !headline.text.isEmpty {
                let thenLines = (brief.needs + brief.moved).filter { !$0.text.isEmpty }
                let allStatements = [headline] + thenLines + (brief.risk.map { [$0] } ?? [])
                let visibleCount = width >= 700 ? 3 : 4

                VStack(alignment: .leading, spacing: 12) {
                    if width >= 700 {
                        HStack(alignment: .top, spacing: 20) {
                            briefColumn("First", tone: Look.brand, lines: [headline.text], lead: true).frame(maxWidth: .infinity, alignment: .leading)
                            if !thenLines.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(width: 0.5)
                                briefColumn("Then", tone: Look.ink3, lines: thenLines.prefix(visibleCount).map(\.text)).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let risk = brief.risk, !risk.text.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(width: 0.5)
                                briefColumn("Risk", tone: Look.warn, lines: [risk.text]).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            briefColumn("First", tone: Look.brand, lines: [headline.text], lead: true)
                            if !thenLines.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(height: 0.5)
                                briefColumn("Then", tone: Look.ink3, lines: thenLines.prefix(visibleCount).map(\.text))
                            }
                            if let risk = brief.risk, !risk.text.isEmpty {
                                Rectangle().fill(Look.lineStrong).frame(height: 0.5)
                                briefColumn("Risk", tone: Look.warn, lines: [risk.text])
                            }
                        }
                    }

                    if thenLines.count > visibleCount {
                        DisclosureGroup("Show more") {
                            briefColumn("Also", tone: Look.ink3, lines: thenLines.dropFirst(visibleCount).map(\.text))
                                .padding(.top, 4)
                        }.font(Look.secondary).foregroundStyle(Look.ink3)
                    }
                    ChiefStatementSources(statements: allStatements)
                }
                .tonalBand()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if chief.state == "working" {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("The Chief is checking your projects.").font(Look.body) }
                    } else {
                        Text("No brief yet.").font(Look.name)
                    }
                    if chief.state != "working", let next = chief.nextBrief ?? chief.nextWake, next > 0 {
                        Text("Next brief \(next.date, format: .relative(presentation: .named)).").font(Look.secondary).foregroundStyle(Look.ink2)
                    }
                }
                .foregroundStyle(Look.ink).tonalBand()
            }
        }

        if width >= 700 { content } else {
            let written: String? = chief.brief.flatMap { $0.at > 0 ? "Written \(Look.clock($0.at.date))" : nil }
            OpenSection("Morning brief", underlined: false, content: { content }, trailing: {
                if let written { Text(written).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit() }
            })
        }
    }

    private func briefColumn(_ label: String, tone: Color, lines: [String], lead: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Look.pill).foregroundStyle(tone)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(lead ? Look.body.weight(.semibold) : Look.body)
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
                    if count > 0 { Text("Nothing is sent or added without you").font(Look.small).foregroundStyle(Look.ink3).lineLimit(1) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Suggestions").font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                        if count > 0 { Tag("\(count)", tone: .brand) }
                    }
                    if count > 0 { Text("Nothing is sent or added without you").font(Look.small).foregroundStyle(Look.ink3) }
                }
            }

            if !lastDecision.isEmpty { Text(lastDecision).font(Look.secondary).foregroundStyle(Look.ok).accessibilityAddTraits(.updatesFrequently) }

            if visible.isEmpty && notesList.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(Look.line).frame(height: 0.5)
                    Text("Nothing waiting for you.").font(Look.body).foregroundStyle(Look.ink2)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    let messages = visible.filter(\.message)
                    let ideas = visible.filter { !$0.message }
                    ForEach(messages) { ChiefSuggestionRow(suggestion: $0) { lastDecision = $0 }.focusCard() }
                    if width >= 700, ideas.count + notesList.count >= 2 {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)], spacing: 12) {
                            ForEach(ideas) { ChiefSuggestionRow(suggestion: $0) { lastDecision = $0 }.focusCard() }
                            ForEach(notesList) { ChiefStandaloneNoteCard(note: $0).focusCard() }
                        }
                        let groups = Dictionary(grouping: notesList, by: \.scope)
                        ForEach(groups.keys.filter { (groups[$0]?.count ?? 0) > 1 }.sorted(), id: \.self) { scope in
                            ChiefNotesGroup(name: chiefScope(scope, model), notes: groups[scope] ?? [], showsCards: false)
                        }
                    } else {
                        ForEach(ideas) { ChiefSuggestionRow(suggestion: $0) { lastDecision = $0 }.focusCard() }
                        let groups = Dictionary(grouping: notesList, by: \.scope)
                        ForEach(groups.keys.sorted { chiefScope($0, model) < chiefScope($1, model) }, id: \.self) { scope in
                            ChiefNotesGroup(name: chiefScope(scope, model), notes: groups[scope] ?? [])
                        }
                    }
                }
            }

            if chief.omittedCount > 0 && model.chiefPending == nil {
                Button("\(chief.omittedCount) more", action: loadPending).secondaryButton().disabled(loadingPending)
            }
        }
    }

    private func footer(_ chief: ChiefSnapshot) -> some View {
        let spend = "Spent today \(chiefCost(chief.dollarsToday)) of \(chiefCost(chief.dailyDollars))"
        return Group {
            if width >= 700 {
                VStack(spacing: 12) {
                    Rectangle().fill(Look.line).frame(height: 0.5)
                    HStack(spacing: 22) {
                        NavigationLink(value: Spot.chiefBrain) {
                            HStack(spacing: 6) { Text("What the Chief knows").font(Look.body.weight(.semibold)).foregroundStyle(Look.ink); Chevron() }
                        }.buttonStyle(.plain)
                        NavigationLink(value: Spot.chiefSettings) {
                            HStack(spacing: 6) { Text("Chief settings").font(Look.body.weight(.semibold)).foregroundStyle(Look.ink); Chevron() }
                        }.buttonStyle(.plain)
                        Spacer(minLength: 8)
                        Text(spend).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    OpenList(rowPadding: 12) {
                        NavigationLink(value: Spot.chiefBrain) {
                            HStack { Text("What the Chief knows").font(Look.body).foregroundStyle(Look.ink); Spacer(); Chevron() }
                        }.buttonStyle(.plain)
                        NavigationLink(value: Spot.chiefSettings) {
                            HStack { Text("Chief settings").font(Look.body).foregroundStyle(Look.ink); Spacer(); Chevron() }
                        }.buttonStyle(.plain)
                    }
                    Text(spend).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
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

struct ChiefButtons<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content }.fixedSize(horizontal: true, vertical: false)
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

    private struct Editor: Identifiable { let id = UUID(); let shown: ChiefSuggestion; let declining: Bool }
    private var action: String { suggestion.message ? "Send" : "Add task" }
    private var session: Session? { chat(for: suggestion) }
    private func chat(for shown: ChiefSuggestion) -> Session? {
        model.project(shown.project)?.sessions.first { $0.at == shown.session }
    }
    private var projectName: String { chiefScope(suggestion.project, model) }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    if let project = model.project(suggestion.project) { ProjectDot(name: project.name) }
                    Text(projectName).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.ink2)
                    Spacer(minLength: 8)
                    Text(suggestion.message ? "Message" : "Task").font(Look.small).foregroundStyle(Look.ink3)
                }
                Text(verbatim: suggestion.title).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if !suggestion.reason.isEmpty {
                    Text(verbatim: suggestion.reason).font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
                if !suggestion.message {
                    Text(model.project(suggestion.project) == nil ? "Project no longer listed" : "Adds a task to \(projectName)")
                        .font(Look.secondary).foregroundStyle(Look.ink3)
                }
            }

            if suggestion.message {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left").font(Look.small).foregroundStyle(Look.ink3).accessibilityHidden(true)
                        if let session {
                            Text("To chat: \(session.title), \(agentName(session.agent))").font(Look.small.weight(.medium)).foregroundStyle(Look.ink3)
                        } else {
                            Text("This chat is no longer listed").font(Look.small.weight(.medium)).foregroundStyle(Look.warn)
                        }
                    }
                    Text(verbatim: suggestion.text).font(Look.body).foregroundStyle(Look.ink)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .background(Look.inset, in: .rect(cornerRadius: Look.innerRadius))
                .overlay { RoundedRectangle(cornerRadius: Look.innerRadius).strokeBorder(Look.line, lineWidth: 0.5) }
            }

            if suggestion.status == "mayHaveBeenSent" {
                Text("May already be in the chat. Open the chat to check.").font(Look.secondary).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if let at = suggestion.session {
                    NavigationLink("Open chat") { ChatScreen(target: .thread(at), title: session?.title ?? "Session chat") }
                        .secondaryButton().accessibilityLabel("Open chat for \(suggestion.title)")
                }
            } else if suggestion.status == "mayHaveBeenAdded" {
                Text("May have been added. Check the project's tasks.").font(Look.secondary).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
                if model.project(suggestion.project) != nil {
                    NavigationLink("Open project", value: Spot.project(suggestion.project)).secondaryButton()
                }
            } else {
                let problem = status.isEmpty ? suggestion.decisionReason : status
                if !problem.isEmpty { Text(problem).font(Look.small).foregroundStyle(Look.warn) }
                ChiefButtons {
                    #if os(iOS)
                    Button { decide("approve", shown: suggestion) } label: { Text(action).frame(minWidth: 74, minHeight: 35) }
                        .mainButton().disabled(suggestion.message && session == nil).accessibilityLabel("\(action): \(suggestion.title)")
                    Button {
                        draft = suggestion.message ? suggestion.text : suggestion.title
                        editor = Editor(shown: suggestion, declining: false)
                    } label: { Text("Edit").frame(minWidth: 52, minHeight: 31) }
                    .secondaryButton().accessibilityLabel("Edit \(suggestion.title)")
                    #else
                    Button(action) { decide("approve", shown: suggestion) }.mainButton()
                        .disabled(suggestion.message && session == nil).accessibilityLabel("\(action): \(suggestion.title)")
                    Button("Edit") {
                        draft = suggestion.message ? suggestion.text : suggestion.title
                        editor = Editor(shown: suggestion, declining: false)
                    }
                    .secondaryButton().controlSize(.large).accessibilityLabel("Edit \(suggestion.title)")
                    #endif
                    Button("Decline") { draft = ""; editor = Editor(shown: suggestion, declining: true) }
                        .buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink2)
                        .padding(.horizontal, 6).accessibilityLabel("Decline \(suggestion.title)")
                }
                .disabled(sending || !model.chiefEnabled)
            }
        }
        .sheet(item: $editor) { item in
            ChiefTextSheet(
                title: item.declining ? "Decline suggestion" : "Edit suggestion",
                field: item.declining ? "Reason (optional)" : item.shown.message ? "Message" : "Task title",
                action: item.declining ? "Decline" : item.shown.message ? "Send" : "Add task",
                text: $draft, optional: item.declining, busy: sending || !model.chiefEnabled, problem: status,
                destination: item.declining || !item.shown.message ? nil : chat(for: item.shown).map { "To chat: \($0.title), \(agentName($0.agent))" },
                targetMissing: !item.declining && item.shown.message && chat(for: item.shown) == nil
            ) {
                if item.declining { decide("decline", shown: item.shown, reason: draft) }
                else { decide("approve", shown: item.shown, text: draft) }
            }
        }
    }

    private func decide(_ action: String, shown: ChiefSuggestion, text: String? = nil, reason: String? = nil) {
        guard !sending, model.chiefEnabled else { return }
        if action == "approve", shown.message, chat(for: shown) == nil { status = "This chat is no longer listed"; return }
        sending = true; status = ""
        Task {
            defer { sending = false }
            do {
                let answer = try await model.decideChief(action, shown: shown, text: text, reason: reason)
                if let confirmation = answer.confirmation(for: shown) {
                    editor = nil
                    result(confirmation)
                } else if !answer.reason.isEmpty {
                    status = answer.reason
                } else {
                    status = answer.unresolved ? "The Board could not confirm whether this was already carried out."
                        : "The Board did not approve this suggestion."
                }
            } catch { status = error.localizedDescription }
        }
    }
}

struct ChiefTextSheet: View {
    var title: String; var field: String; var action: String
    @Binding var text: String
    var optional = false; var busy = false; var problem = ""
    var destination: String?
    var targetMissing = false
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if !problem.isEmpty { Text(problem).foregroundStyle(Look.warn) }
                if let destination { Label(destination, systemImage: "bubble.left").foregroundStyle(Look.ink2) }
                else if targetMissing { Text("This chat is no longer listed").foregroundStyle(Look.warn) }
                TextField(field, text: $text, axis: .vertical).lineLimit(3...10).disabled(busy)
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle(title).toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action, action: save).disabled(busy || targetMissing || (!optional && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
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
                    OpenList { ForEach(Array(answers.dropFirst().prefix(9).enumerated()), id: \.offset) { _, ans in answerBlock(ans) } }
                }
            } else {
                Text("Ask the Chief").font(Look.heading).foregroundStyle(Look.ink)
                askBar
                OpenList { ForEach(Array(answers.prefix(10).enumerated()), id: \.offset) { _, ans in answerBlock(ans) } }
            }
        }
        .onChange(of: answers.first?.at) { _, _ in queued = false }
    }

    private var askBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Ask the Chief", text: $question, prompt: Text("What would you like to know?"))
                    .textFieldStyle(.plain).font(Look.body)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Look.surface, in: .capsule)
                    .overlay { Capsule().strokeBorder(Look.lineStrong) }
                    .onSubmit(ask).disabled(!model.chiefEnabled)
                Button("Ask", action: ask).secondaryButton().controlSize(.large).disabled(sending || empty || !model.chiefEnabled)
            }
            if queued { Text("Question queued.").font(Look.small).foregroundStyle(Look.ink3) }
        }
    }

    private func answerBlock(_ answer: ChiefAnswer) -> some View {
        let lines = ([answer.headline].compactMap(\.self) + answer.points).filter { !$0.text.isEmpty }
        return VStack(alignment: .leading, spacing: 5) {
            if !answer.question.isEmpty { Text(verbatim: answer.question).font(Look.body.weight(.semibold)).foregroundStyle(Look.ink) }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line.text).font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                ChiefStatementSources(statements: lines)
                Spacer(minLength: 8)
                if answer.at > 0 { Ago(at: answer.at) }
            }
        }
    }

    private func ask() {
        let shown = question
        let text = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !text.isEmpty, model.chiefEnabled else { return }
        sending = true
        Task {
            let sent = await model.attempt(refreshAfter: false) { try await model.askChief(text) }
            if sent {
                if question == shown { question = "" }
                queued = true
            }
            sending = false
        }
    }
}


private struct ChiefStatementSources: View {
    var statements: [ChiefStatement]

    var body: some View {
        let cited = statements.filter { $0.evidence.contains { !$0.readable.isEmpty } }
        if !cited.isEmpty {
            DisclosureGroup("Sources") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(cited.enumerated()), id: \.offset) { _, statement in
                        Text(statement.text).font(Look.small.weight(.semibold)).foregroundStyle(Look.ink)
                        ForEach(Array(statement.evidence.enumerated()), id: \.offset) { _, source in
                            if !source.readable.isEmpty {
                                Text(source.readable).font(Look.small).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }.font(Look.secondary).foregroundStyle(Look.ink3)
        }
    }
}
