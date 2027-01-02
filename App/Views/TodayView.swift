import OrivDesign
import SwiftUI

struct TodayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(BoardModel.self) private var model
    @State private var allNeeds: Bool
    @State private var screenWidth: CGFloat = 0

    init(allNeeds: Bool = false) { _allNeeds = State(initialValue: allNeeds) }

    /// The all-clear is only said for a picture that is current. An older one says from when it is.
    static func heading(asks: Int, chiefWaiting: Bool, upToDate: Bool, failing: Bool) -> String {
        if asks == 0, !upToDate { return failing ? "Can't check right now" : "Checking…" }
        if asks == 0, chiefWaiting { return "Nothing urgent" }
        let words = ["", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        return asks == 0 ? "Nothing needs you" : "\(asks < words.count ? words[asks] : "\(asks)") \(asks == 1 ? "thing needs" : "things need") you"
    }

    static func lede(asks: Int, upToDate: Bool, at: Double, now: Date = .now) -> String? {
        guard upToDate else {
            guard at > 0 else { return nil }
            return Look.asOf(at.date, now: now) + (asks == 0 ? ", nothing needed you." : ".")
        }
        return asks == 0 ? "Your agents are working quietly." : nil
    }

    private var heading: String {
        let chief = model.board.chief
        return Self.heading(asks: model.visibleNeeds.count, chiefWaiting: chief?.on == true && (chief?.waiting ?? 0) > 0,
                            upToDate: model.upToDate, failing: model.problem != nil)
    }

    private var cap: Int {
        #if os(macOS)
        3
        #else
        2
        #endif
    }

    var body: some View {
        let board = model.board
        let needs = model.visibleNeeds
        let start = Calendar.current.startOfDay(for: .now).timeIntervalSince1970 * 1000
        let worked = board.projects.filter { p in p.spans.contains { $0.count == 2 && $0[1] >= start } || p.shipped.contains { $0.at >= start } }
        let needingIds = Set(needs.compactMap { $0.project.isEmpty ? nil : $0.project })
        let working = board.projects.filter { $0.state == "running" }
        let waiting = board.projects.filter { $0.state == "waiting" }
        let quiet = board.projects.filter { !$0.isMoving && !needingIds.contains($0.id) }
        let shipped = board.projects.flatMap { p in p.shipped.filter { $0.at >= start }.map { (p, $0) } }.sorted { $0.1.at > $1.1.at }
        let shownNeeds = allNeeds ? needs : Array(needs.prefix(cap))
        let workingMeta = [working.isEmpty ? nil : "\(working.count) working", waiting.isEmpty ? nil : "\(waiting.count) waiting"].compactMap(\.self).joined(separator: ", ")

        Screen(
            title: heading,
            lede: Self.lede(asks: needs.count, upToDate: model.upToDate, at: board.at),
            barTitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)),
            topNote: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
        ) {
            ProblemBar()
            if let notice = model.answerNotice {
                AlertBanner(text: notice) { model.dismissAnswerNotice() }
            }

            if !needs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shownNeeds.enumerated()), id: \.element.identity) { index, need in
                        if index > 0 { Rectangle().fill(Look.line).frame(height: 0.5) }
                        NeedRow(need: need).id(BoardModel.answerKey(need)).padding(.vertical, 15).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if needs.count > cap {
                        let rest = needs.count - cap
                        Rectangle().fill(Look.line).frame(height: 0.5)
                        HStack {
                            if !allNeeds {
                                let names = needs.dropFirst(cap).compactMap { model.project($0.project)?.name }
                                let unique = Array(NSOrderedSet(array: names).compactMap { $0 as? String })
                                Text(unique.isEmpty ? "\(rest) more waiting" : "\(rest) more: \(unique.joined(separator: ", "))")
                                    .font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            Button(allNeeds ? "Show fewer" : "Show all \(needs.count)") {
                                withAnimation(reduceMotion ? nil : .snappy) { allNeeds.toggle() }
                            }
                            .secondaryButton().controlSize(.regular)
                        }
                        .padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 2)
                .focusSheetChrome()
            }

            if let chief = board.chief { ChiefTodayCard(chief: chief) }

            if working.count >= 5 {
                OpenSection("Working") {
                    WorkingList(working: working, waiting: waiting, twoColumns: screenWidth >= 700)
                } trailing: {
                    Text(workingMeta).font(Look.small).foregroundStyle(Look.ink3)
                }
                if !worked.isEmpty || !shipped.isEmpty {
                    SplitColumns {
                        if !worked.isEmpty { OpenSection("The day so far") { DayStrip(projects: worked) } trailing: { Freshness() } }
                    } right: {
                        if !shipped.isEmpty {
                            OpenSection("Shipped today") { ShippedList(items: shipped, limit: 4) } trailing: {
                                Text("\(shipped.count)").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                            }
                        }
                    }
                }
            } else {
                SplitColumns {
                    if !working.isEmpty || !waiting.isEmpty {
                        OpenSection("Working") {
                            WorkingList(working: working, waiting: waiting, twoColumns: false)
                        } trailing: {
                            Text(workingMeta).font(Look.small).foregroundStyle(Look.ink3)
                        }
                    }
                    if !quiet.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Quiet (\(quiet.count))").font(Look.pill).foregroundStyle(Look.ink3)
                            Text(quiet.map(\.name).joined(separator: ", "))
                                .font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 2)
                    }
                } right: {
                    if !worked.isEmpty { OpenSection("The day so far") { DayStrip(projects: worked) } trailing: { Freshness() } }
                    if !shipped.isEmpty {
                        OpenSection("Shipped today") { ShippedList(items: shipped, limit: 4) } trailing: {
                            Text("\(shipped.count)").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                        }
                    }
                }
            }
        } trailing: {
            #if os(macOS)
            HStack(spacing: 12) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                if board.at > 0 { Text(Look.when(board.at.date)).monospacedDigit() }
            }
            .font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink3).padding(.top, 6)
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .refreshable { await model.refresh() }
    }
}

private struct WorkingList: View {
    var working: [Project]
    var waiting: [Project]
    var twoColumns: Bool

    var body: some View {
        let all = working + waiting
        if twoColumns {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 36, alignment: .top), GridItem(.flexible(), spacing: 36, alignment: .top)], spacing: 0) {
                ForEach(all) { project in
                    VStack(spacing: 0) {
                        workingRow(project).padding(.vertical, 10)
                        Rectangle().fill(Look.line).frame(height: 0.5)
                    }
                }
            }
        } else {
            OpenList(rowPadding: 10) { ForEach(all) { workingRow($0) } }
        }
    }

    private func workingRow(_ project: Project) -> some View {
        let isWaiting = project.state == "waiting"
        return NavigationLink(value: Spot.project(project.id)) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                ProjectDot(name: project.name, hollow: isWaiting)
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(Look.name).foregroundStyle(Look.ink)
                    let desc = project.doing.isEmpty ? project.line : project.doing
                    if !desc.isEmpty {
                        Text(desc).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                if isWaiting {
                    Text("Waiting").font(Look.small).foregroundStyle(Look.ink3)
                } else if let elapsed = activeDuration(project) {
                    Text(elapsed.span).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
                } else if project.updatedAt > 0 {
                    Ago(at: project.updatedAt)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func activeDuration(_ project: Project) -> Double? {
        guard let last = project.spans.last, last.count == 2 else { return nil }
        let ms = last[1] - last[0]
        return ms >= 60_000 ? ms : nil
    }
}

struct Freshness: View {
    @Environment(BoardModel.self) private var model
    var body: some View {
        if model.board.at > 0 { Text(Look.when(model.board.at.date)).font(Look.small).foregroundStyle(Look.ink3).monospacedDigit() }
    }
}

struct NeedRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(BoardModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    var need: Need
    var showsProject = true
    @State private var chosen: [String: Set<String>] = [:]
    @State private var typed: [String: String] = [:]
    @State private var expandedQuick = false
    @State private var sending = false
    @State private var rowWidth: CGFloat = 0

    private var wide: Bool { rowWidth >= 560 && !typeSize.isAccessibilitySize }
    private var key: String { BoardModel.answerKey(need) }

    private var badge: (String, Tag.Tone) {
        switch need.kind {
        case "question":
            let lower = need.title.lowercased() + " " + (need.questions.first?.question.lowercased() ?? "")
            if need.quickQuestion != nil, lower.contains("allow") || lower.contains("permission") || lower.contains("delete") {
                return ("Permission", .warn)
            }
            return ("Question", .warn)
        case "reply": return ("Reply", .warn)
        case "task": return ("Task", .plain)
        default: return ("Attention", .warn)
        }
    }

    var body: some View {
        Group {
            if need.kind == "machine" { machineRow } else { standardRow }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .onChange(of: need.questions) { _, _ in
            chosen.removeAll(); typed.removeAll(); expandedQuick = false
        }
        .onChange(of: model.pendingAnswers[key] != nil) { _, active in
            if active { expandedQuick = false }
        }
    }

    private var machineRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "internaldrive").foregroundStyle(Look.warn).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(need.title).font(Look.name).foregroundStyle(Look.ink)
                if !need.detail.isEmpty { Text(need.detail).font(Look.secondary).foregroundStyle(Look.warn).monospacedDigit() }
            }
            Spacer(minLength: 8)
            NavigationLink("See machines", value: Spot.machines).secondaryButton()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            if showsProject, let name = model.project(need.project)?.name {
                ProjectDot(name: name)
                Text(name).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.ink2)
            }
            Tag(badge.0, tone: badge.1)
            Spacer(minLength: 0)
        }
    }

    private var standardRow: some View {
        let pending = model.pendingAnswers[key]
        let uncertain = model.isUncertainAnswer(need)
        let problem = model.answerProblems[key]
        let quick = need.quickQuestion
        let session = model.project(need.project)?.sessions.first { $0.at == need.thread }
        let inlineHeader = wide && (pending != nil || (quick != nil && !expandedQuick && !uncertain))

        return VStack(alignment: .leading, spacing: 10) {
            if !inlineHeader { headerRow }

            if let pending {
                undoContent(pending)
                questionLinks(session)
            } else if uncertain {
                uncertainContent()
                questionLinks(session, retry: true)
            } else if let quick, !expandedQuick {
                quickContent(quick, session: session)
            } else {
                fullContent(session: session)
                questionLinks(session)
            }

            if let problem, !problem.isEmpty {
                Text(problem).font(Look.small).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func uncertainContent() -> some View {
        let prompt = need.questions.first?.question ?? need.title
        Text(prompt).font(Look.name).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
        Text("This may already have been sent. Check the chat.").font(Look.secondary).foregroundStyle(Look.warn)
    }

    @ViewBuilder private func undoContent(_ pending: BoardModel.PendingAnswer) -> some View {
        let prompt = need.questions.first?.question ?? need.title
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let remaining = max(0, pending.deadline.timeIntervalSince(context.date))
            let fraction = min(1, max(0, remaining / 5.0))
            let pill = HStack(spacing: 6) {
                Text(pending.sending ? "Sending: \(pending.label)…" : "Sending: \(pending.label)")
                    .font(Look.secondary.weight(.semibold)).foregroundStyle(Look.brandInk)
                if !pending.sending {
                    Text("\(Int(ceil(remaining)))s").font(Look.small.weight(.semibold)).foregroundStyle(Look.brand).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Look.brandSheetSoft, in: .capsule)
            .overlay { if scheme == .dark { Capsule().strokeBorder(Look.brand.opacity(0.28), lineWidth: 1) } }

            if wide {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        headerRow
                        Text(prompt).font(Look.name).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                        Bar(part: pending.sending ? 1 : fraction, color: Look.brandFill, height: 3)
                    }
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        pill
                        if !pending.sending { Button("Undo") { model.undoQuickAnswer(key) }.secondaryButton() }
                    }
                    .fixedSize()
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(prompt).font(Look.name).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                    Bar(part: pending.sending ? 1 : fraction, color: Look.brandFill, height: 3)
                    HStack(spacing: 10) {
                        pill
                        Spacer(minLength: 8)
                        if !pending.sending { Button("Undo") { model.undoQuickAnswer(key) }.secondaryButton() }
                    }
                }
            }
        }
    }

    @ViewBuilder private func questionLinks(_ session: Session?, writing: Bool = false, retry: Bool = false) -> some View {
        if need.kind == "question", let at = need.thread {
            HStack(spacing: 12) {
                if writing {
                    Button { expandedQuick = true } label: { questionLinkLabel("Write an answer") }
                }
                NavigationLink {
                    ChatScreen(target: .thread(at), title: session?.title ?? need.title)
                } label: { questionLinkLabel("Open chat") }
                if retry {
                    Button { model.answerAgain(need) } label: { questionLinkLabel("Answer again") }
                }
                if (model.project(need.project)?.sessions.count ?? 0) > 1 {
                    Text(session?.title ?? need.title)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .layoutPriority(-1)
                }
            }
            .buttonStyle(.plain).font(Look.small).foregroundStyle(Look.ink3)
        }
    }

    private func questionLinkLabel(_ title: String) -> some View {
        Text(title)
            #if os(iOS)
            .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            #endif
    }

    @ViewBuilder private func quickContent(_ quick: (question: Question, options: [Question.Option]), session: Session?) -> some View {
        let links = questionLinks(session, writing: quick.question.allowCustomAnswer != false)
        if wide {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    headerRow
                    Text(quick.question.question).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                    links
                }
                Spacer(minLength: 12)
                HStack(spacing: 8) { quickButtons(quick, fullWidth: false) }.fixedSize()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(quick.question.question).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) { quickButtons(quick, fullWidth: true) }
                } else {
                    HStack(spacing: 10) { quickButtons(quick, fullWidth: true) }
                }
                links
            }
        }
    }

    @ViewBuilder private func quickButtons(_ quick: (question: Question, options: [Question.Option]), fullWidth: Bool) -> some View {
        #if os(iOS)
        Button { model.queueQuickAnswer(need, option: quick.options[0]) } label: {
            Text(quick.options[0].label).frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 35)
        }
        .mainButton()
        Button { model.queueQuickAnswer(need, option: quick.options[1]) } label: {
            Text(quick.options[1].label).frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 35)
        }
        .secondaryButton()
        #else
        Button(quick.options[0].label) { model.queueQuickAnswer(need, option: quick.options[0]) }.mainButton()
        Button(quick.options[1].label) { model.queueQuickAnswer(need, option: quick.options[1]) }.secondaryButton().controlSize(.large)
        #endif
    }

    @ViewBuilder private func fullContent(session: Session?) -> some View {
        if need.kind == "question", !need.questions.isEmpty {
            ForEach(Array(need.questions.enumerated()), id: \.element.id) { index, question in
                questionView(question, includeSend: index == need.questions.count - 1)
            }
        } else if need.kind == "task", let project = model.project(need.project),
                  let item = project.tasks.first(where: { need.id == "task:\($0.id)" }) {
            let textBlock = VStack(alignment: .leading, spacing: 4) {
                Text(need.title).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if !need.detail.isEmpty {
                    Text(need.detail.prefix(1).uppercased() + need.detail.dropFirst())
                        .font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            if wide {
                HStack(alignment: .center, spacing: 16) {
                    textBlock
                    Spacer(minLength: 12)
                    HStack(spacing: 8) { taskButtons(project: project, item: item, session: session, fullWidth: false) }.fixedSize()
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    textBlock
                    HStack(spacing: 10) { taskButtons(project: project, item: item, session: session, fullWidth: true) }
                }
            }
        } else {
            let textBlock = VStack(alignment: .leading, spacing: 8) {
                if !need.title.isEmpty { Text(need.title).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true) }
                if !need.detail.isEmpty {
                    let text = need.detail.prefix(1).uppercased() + need.detail.dropFirst()
                    Text(text).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Look.inset, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Look.line, lineWidth: 0.5) }
                }
            }
            if wide, let session {
                HStack(alignment: .top, spacing: 16) {
                    textBlock
                    NavigationLink(need.kind == "reply" ? "Reply" : "Open", value: session).mainButton().fixedSize()
                }
            } else {
                textBlock
                if let session {
                    #if os(iOS)
                    NavigationLink(value: session) {
                        Text(need.kind == "reply" ? "Reply" : "Open").frame(maxWidth: .infinity, minHeight: 35)
                    }
                    .mainButton()
                    #else
                    NavigationLink(need.kind == "reply" ? "Reply" : "Open", value: session).mainButton()
                    #endif
                }
            }
        }
    }

    @ViewBuilder private func taskButtons(project: Project, item: WorkItem, session: Session?, fullWidth: Bool) -> some View {
        #if os(iOS)
        Button { withAnimation(reduceMotion ? nil : .snappy) { model.change(project, "state", item, state: "done") } } label: {
            Text("Mark as done").frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 35)
        }
        .mainButton()
        if let session {
            NavigationLink(value: session) {
                Text("Open chat").frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 35)
            }
            .secondaryButton()
        } else if showsProject {
            NavigationLink(value: Spot.project(project.id)) {
                Text("Open project").frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 35)
            }
            .secondaryButton()
        }
        #else
        Button("Mark as done") { withAnimation(reduceMotion ? nil : .snappy) { model.change(project, "state", item, state: "done") } }.mainButton()
        if let session { NavigationLink("Open chat", value: session).secondaryButton().controlSize(.large) }
        else if showsProject { NavigationLink("Open project", value: Spot.project(project.id)).secondaryButton().controlSize(.large) }
        #endif
    }

    private var answers: [String: BoardModel.Answer] {
        var out: [String: BoardModel.Answer] = [:]
        for question in need.questions {
            let own = (typed[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let picks = (question.options ?? []).map { $0.value ?? $0.label }.filter { chosen[question.id]?.contains($0) == true }
            if question.multiSelect == true {
                let all = picks + (own.isEmpty ? [] : [own])
                if !all.isEmpty { out[question.id] = .many(all) }
            } else if let answer = own.isEmpty ? picks.first : own {
                out[question.id] = .one(answer)
            }
        }
        return out
    }

    private var sendAnswerButton: some View {
        Button {
            let shown = need, submitted = answers
            sending = true
            Task {
                await model.submitAnswer(shown, submitted)
                sending = false
            }
        } label: {
            #if os(iOS)
            Text("Send answer").frame(maxWidth: wide ? nil : .infinity, minHeight: 35)
            #else
            Text("Send answer")
            #endif
        }
        .mainButton()
        .disabled(sending || answers.count < need.questions.count)
    }

    @ViewBuilder private func questionView(_ question: Question, includeSend: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.question).font(Look.name).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
            ForEach(question.options ?? [], id: \.self) { option in
                let value = option.value ?? option.label
                let on = chosen[question.id]?.contains(value) == true
                Button {
                    if question.multiSelect == true {
                        chosen[question.id, default: []].formSymmetricDifference([value])
                    } else {
                        chosen[question.id] = [value]
                        typed[question.id] = ""
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(on ? Look.brand : Look.ink3).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).font(Look.body.weight(.semibold)).foregroundStyle(Look.ink)
                            if let more = option.description, !more.isEmpty {
                                Text(more).font(Look.small).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(on ? Look.brandSheetSoft : .clear, in: .rect(cornerRadius: 12))
                    .overlay { if on, scheme == .dark { RoundedRectangle(cornerRadius: 12).strokeBorder(Look.brand.opacity(0.28), lineWidth: 1) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }

            if question.allowCustomAnswer != false {
                let field = InputField(
                    label: "Or write your own answer",
                    placeholder: "Or write your own answer",
                    text: Binding { typed[question.id] ?? "" } set: { typed[question.id] = $0 },
                    lines: 1...4
                )
                if includeSend, wide {
                    HStack(alignment: .center, spacing: 10) {
                        field
                        sendAnswerButton.fixedSize()
                        if expandedQuick { Button("Back") { expandedQuick = false }.buttonStyle(.plain).foregroundStyle(Look.ink2) }
                    }
                } else {
                    field
                    if includeSend { sendRow }
                }
            } else if includeSend {
                sendRow
            }
        }
    }

    private var sendRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            sendAnswerButton
            if expandedQuick { Button("Back") { expandedQuick = false }.buttonStyle(.plain).foregroundStyle(Look.ink2) }
        }
    }
}
