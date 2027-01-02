import OrivDesign
import SwiftUI

struct ChatScreen: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var target: ChatTarget
    var title: String
    #if DEBUG
    let sample: ChatView?
    #endif

    @State private var chat = ChatView()
    @State private var loaded = false
    @State private var problem: String?
    @State private var draft = ""
    @State private var pending: (text: String, after: Int)?
    /// A send that may have arrived: the warning stays until the chat shows it or the same words are sent again.
    @State private var unclear: (text: String, seen: Set<String>)?
    /// Seconds iCloud asked to wait.
    @State private var retryAfter: Double = 0
    @State private var agent: Agent?
    @State private var fresh = false
    @FocusState private var writing: Bool
    @State private var availableWidth: CGFloat = 0

    #if DEBUG
    init(target: ChatTarget, title: String, sample: ChatView? = nil, draft: String = "") {
        self.target = target; self.title = title; self.sample = sample
        if let sample { _chat = State(initialValue: sample); _loaded = State(initialValue: true) }
        _draft = State(initialValue: draft)
    }
    #endif

    private var isBoardChat: Bool { if case .board = target { true } else { false } }
    private var shownAgent: Agent { agent ?? Agent(instanceId: chat.agent, model: chat.model) }
    private var promptText: String { target == .board("main") ? "Message all projects…" : "Message \(title)…" }

    #if os(macOS)
    private var horizontalPadding: CGFloat { availableWidth > 0 && availableWidth < 760 ? 24 : 40 }
    private var contentMaxWidth: CGFloat { 880 }
    #else
    private var horizontalPadding: CGFloat { 18 }
    private var contentMaxWidth: CGFloat { 760 }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            macHeader
            #endif
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if loaded, chat.messages.isEmpty, pending == nil { empty }
                    ForEach(chat.messages) { Bubble(mine: $0.mine, text: $0.text, speaker: $0.mine ? nil : agentName(shownAgent.instanceId)) }
                    if let pending { Bubble(mine: true, text: pending.text, speaker: nil).opacity(0.6) }
                    if chat.working || pending != nil {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("\(agentName(shownAgent.instanceId)) is writing…").font(Look.secondary).foregroundStyle(Look.ink3)
                        }
                    } else if !chat.problem.isEmpty {
                        Text(chat.problem).font(Look.secondary).foregroundStyle(Look.bad)
                    }
                }
                .frame(maxWidth: contentMaxWidth, alignment: .leading)
                .padding(.horizontal, horizontalPadding).padding(.top, 10).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .background(Look.canvas)
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
            #if os(iOS)
            .scrollEdgeEffectStyle(.hard, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            #endif
            #if os(macOS)
            composer
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .background(Look.canvas.ignoresSafeArea())
        #if os(iOS)
        .safeAreaBar(edge: .bottom) { composer }
        #endif
        .navigationTitle(title).toolbarTitleDisplayModeInline()
        #if os(iOS)
        .navigationSubtitle(isBoardChat ? "\(agentName(shownAgent.instanceId)) answers" : "")
        .toolbarColorScheme(scheme, for: .navigationBar)
        .toolbar { if isBoardChat { ToolbarItem(placement: .primaryAction) { agentMenu } } }
        #endif
        .task(id: target) {
            #if DEBUG
            if let sample { chat = sample; loaded = true; return }
            #endif
            await follow()
        }
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(title).font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if isBoardChat {
                HStack(spacing: 8) {
                    agentMenu.secondaryButton().controlSize(.large)
                    Button("Start over") { fresh = true; chat.messages = []; writing = true }.secondaryButton().controlSize(.large)
                }
            }
        }
        .frame(maxWidth: contentMaxWidth, alignment: .leading)
        .padding(.horizontal, horizontalPadding).padding(.top, 28).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }
    #endif

    private var empty: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            Text(target == .board("main") ? "Ask about any project, or tell one what to do." : "Ask about this project, or tell it what to do.")
                .font(Look.heading).foregroundStyle(Look.ink)
            if isBoardChat {
                Text("Your message goes to an agent in T3 Code. It reads the real sessions first, passes work on to the right one, and asks you before anything that's hard to undo.")
                    .font(Look.body).foregroundStyle(Look.ink2).frame(maxWidth: 640, alignment: .leading)
                ForEach(target == .board("main") ? ["What needs me today?", "What is blocked, and on what?", "What finished since yesterday?"] : ["Where does this stand?", "What should happen next?"], id: \.self) { idea in
                    Button(idea) { draft = idea; writing = true }.secondaryButton()
                }
            }
        }
        .padding(.top, OrivSpacing.large)
    }

    private var agentMenu: some View {
        Menu {
            Section("Who answers") {
                ForEach(model.board.agents) { choice in
                    Menu(agentName(choice.instanceId)) {
                        ForEach(choice.models) { item in
                            Button { agent = Agent(instanceId: choice.instanceId, model: item.id) } label: {
                                if shownAgent.model == item.id { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                            }
                        }
                    }
                }
            }
            Button("Start over", systemImage: "square.and.pencil") { fresh = true; chat.messages = []; writing = true }
        } label: {
            #if os(macOS)
            Label("\(agentName(shownAgent.instanceId)) answers", systemImage: "sparkles").labelStyle(.titleAndIcon)
            #else
            Label(agentName(shownAgent.instanceId), systemImage: "sparkles").labelStyle(.titleAndIcon)
            #endif
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
            if unclear != nil { Text(BoardModel.mayHaveArrivedText).font(Look.secondary).foregroundStyle(Look.warn) }
            if let problem { Text(problem).font(Look.secondary).foregroundStyle(Look.bad) }
            if let agent, agent != Agent(instanceId: chat.agent, model: chat.model), !chat.messages.isEmpty {
                Text("\(agentName(agent.instanceId)) answers from your next message on, in this same chat.").font(Look.secondary).foregroundStyle(Look.ink3)
            }
            if fresh { Text("Your next message starts this chat over. The old one goes to T3 Code's archive.").font(Look.secondary).foregroundStyle(Look.ink3) }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Message", text: $draft, prompt: Text(promptText), axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...8).focused($writing).font(Look.body)
                    .accessibilityLabel("Message")
                    #if os(macOS)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                        send()
                        return .handled
                    }
                    #endif
                    .padding(.vertical, 6)
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).font(.title2).buttonStyle(.plain)
                    .foregroundStyle(canSend ? Self.sendColor : Look.ink3.opacity(0.45)).disabled(!canSend)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .frame(maxWidth: contentMaxWidth)
        .padding(.horizontal, horizontalPadding).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool { pending == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Brand green reads at 7:1 or more on the composer in light and dark.
    static let sendColor = Look.brand

    /// Over iCloud each read is a round trip through another Mac, so an open chat reads less often.
    static func pause(busy: Bool, cloud: Bool) -> Duration {
        cloud ? .seconds(busy ? 5 : 15) : .seconds(busy ? 2 : 8)
    }

    private func send() {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        pending = (text, chat.messages.count)
        draft = ""; problem = nil
        // Other words don't settle an earlier send: its warning stays until the chat shows it.
        if unclear?.text == text { unclear = nil }
        Task {
            do {
                // The same words after an unclear send keep their number, so the Board passes them on once.
                try await model.sendChat(target, text, agent: agent, fresh: fresh)
                agent = nil; fresh = false
                await load()
            } catch {
                pending = nil
                // Never over what was typed in the meantime.
                if draft.isEmpty { draft = text }
                if model.unclearSends[target]?.text == text { unclear = (text, Set(chat.messages.map(\.id))) } else { problem = error.localizedDescription }
            }
        }
    }

    private func follow() async {
        // Coming back to a chat whose last send may have arrived: say so again.
        if let earlier = model.unclearSends[target] {
            if unclear?.text != earlier.text { unclear = (earlier.text, []) }
            if draft.isEmpty { draft = earlier.text }
        } else { unclear = nil }
        while !Task.isCancelled {
            if !fresh, !loaded || BoardModel.someoneLooks { await load() }
            var pause = Self.pause(busy: chat.working || pending != nil, cloud: model.throughCloud)
            if retryAfter > 0 { pause = max(pause, .seconds(retryAfter)); retryAfter = 0 }
            try? await Task.sleep(for: pause)
        }
    }

    private func load() async {
        do {
            let new = try await model.chat(target)
            let known = Set(chat.messages.map(\.id))
            if let sent = pending, new.messages.contains(where: { $0.mine && $0.text == sent.text && !known.contains($0.id) }) { pending = nil }
            if let sent = unclear, new.messages.contains(where: { $0.mine && $0.text == sent.text && !sent.seen.contains($0.id) }) {
                // It arrived: the words put back are no longer needed, and the same words again are a new message.
                unclear = nil
                model.settleUnclearSend(target)
                if draft.trimmingCharacters(in: .whitespacesAndNewlines) == sent.text { draft = "" }
            }
            chat = new; loaded = true; problem = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            problem = error.localizedDescription
            retryAfter = (error as? BoardError)?.retryAfter ?? 0
        }
    }
}

struct Bubble: View {
    var mine: Bool
    var text: String
    var speaker: String?

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 8) {
                if !mine, let speaker, !speaker.isEmpty {
                    Label(speaker, systemImage: "sparkles").font(Look.small.weight(.semibold)).foregroundStyle(Look.brand)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(Block.split(text).enumerated()), id: \.offset) { $0.element }
                }
                .foregroundStyle(mine ? .white : Look.ink)
                .padding(.horizontal, mine ? 16 : 0).padding(.vertical, mine ? 11 : 0)
                .background(mine ? AnyShapeStyle(Look.brandFill) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 20))
            }
            .frame(maxWidth: mine ? 520 : 660, alignment: mine ? .trailing : .leading)
            if !mine { Spacer(minLength: 0) }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine).accessibilityLabel((mine ? "You: " : "Reply: ") + text)
    }
}

/// Enough Markdown for agents' replies: headings, lists, code and tables as plain rows.
struct Block: View {
    enum Kind { case text, heading, item(String), code }
    var kind: Kind
    var text: String

    var body: some View {
        switch kind {
        case .text: Text(rich).font(Look.body).fixedSize(horizontal: false, vertical: true)
        case .heading: Text(rich).font(Look.name).padding(.top, OrivSpacing.xs)
        case .item(let mark):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).foregroundStyle(Look.ink3).monospacedDigit()
                Text(rich).fixedSize(horizontal: false, vertical: true)
            }
            .font(Look.body)
        case .code:
            ScrollView(.horizontal) { Text(text).font(Look.mono).padding(12) }
                .background(Look.band, in: .rect(cornerRadius: Look.innerRadius))
        }
    }

    private var rich: AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for run in out.runs where run.link != nil && run.link?.scheme != "https" { out[run.range].link = nil }
        return out
    }

    static func split(_ text: String) -> [Block] {
        var out: [Block] = []; var code: [String]?
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code { out.append(Block(kind: .code, text: lines.joined(separator: "\n"))); code = nil } else { code = [] }
            } else if code != nil {
                code?.append(line)
            } else if trimmed.isEmpty || trimmed.allSatisfy({ "|-: ".contains($0) }) {
                continue
            } else if trimmed.hasPrefix("#") {
                out.append(Block(kind: .heading, text: trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(Block(kind: .item("•"), text: String(trimmed.dropFirst(2))))
            } else if let dot = trimmed.firstIndex(of: "."), let number = Int(trimmed[..<dot]), number < 1000, trimmed[dot...].hasPrefix(". ") {
                out.append(Block(kind: .item("\(number)."), text: String(trimmed[dot...].dropFirst(2))))
            } else if trimmed.hasPrefix("|") {
                out.append(Block(kind: .text, text: trimmed.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "  ·  ")))
            } else {
                out.append(Block(kind: .text, text: trimmed))
            }
        }
        if let code { out.append(Block(kind: .code, text: code.joined(separator: "\n"))) }
        return out
    }
}
