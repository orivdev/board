import OrivDesign
import SwiftUI

struct ChatScreen: View {
    @Environment(BoardModel.self) private var model
    var target: ChatTarget
    var title: String
    #if DEBUG
    let sample: ChatView?
    #endif

    @State private var chat = ChatView()
    @State private var loaded = false
    @State private var problem: String?
    @State private var draft = ""
    @State private var pending: (request: String, text: String, after: Int)?
    @State private var agent: Agent?
    @State private var fresh = false
    @FocusState private var writing: Bool
    @State private var availableWidth: CGFloat = 0
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    @Environment(\.offscreenBoardWidth) private var offscreenWidth
    #endif

    #if DEBUG
    init(target: ChatTarget, title: String, sample: ChatView? = nil) {
        self.target = target
        self.title = title
        self.sample = sample
        if let sample {
            _chat = State(initialValue: sample)
            _loaded = State(initialValue: true)
        }
    }
    #endif

    private var isBoardChat: Bool { if case .board = target { true } else { false } }
    private var shownAgent: Agent { agent ?? Agent(instanceId: chat.agent, model: chat.model) }
    private var promptText: String { target == .board("main") ? "Message all projects…" : "Message \(title)…" }

    #if os(macOS)
    private var effectiveWidth: CGFloat {
        #if DEBUG
        offscreenWidth ?? availableWidth
        #else
        availableWidth
        #endif
    }
    private var horizontalPadding: CGFloat { effectiveWidth > 0 && effectiveWidth < 460 ? 18 : effectiveWidth > 0 && effectiveWidth < 760 ? 24 : 40 }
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
            #if DEBUG && os(macOS)
            if offscreen {
                messageStack
                    .frame(maxWidth: contentMaxWidth, alignment: .leading)
                    .padding(.horizontal, horizontalPadding).padding(.top, 10).padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                composer
            } else {
                liveScroll
            }
            #else
            liveScroll
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .background(Look.canvas.ignoresSafeArea())
        #if DEBUG && os(macOS)
        .safeAreaBar(edge: .bottom) { if !offscreen { composer } }
        #else
        .safeAreaBar(edge: .bottom) { composer }
        #endif
        .navigationTitle(title).toolbarTitleDisplayModeInline()
        #if os(iOS)
        .navigationSubtitle(isBoardChat ? "\(agentName(shownAgent.instanceId)) answers" : "")
        .toolbar { if isBoardChat { ToolbarItem(placement: .primaryAction) { agentMenu } } }
        #endif
        .task(id: target) {
            #if DEBUG
            if let sample {
                chat = sample
                loaded = true
                return
            }
            #endif
            await follow()
        }
    }

    private var liveScroll: some View {
        ScrollView {
            messageStack
                .frame(maxWidth: contentMaxWidth, alignment: .leading)
                .padding(.horizontal, horizontalPadding)
                #if os(macOS)
                .padding(.top, 10).padding(.bottom, 24)
                #else
                .padding(.top, 12).padding(.bottom, 24)
                #endif
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    private var messageStack: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            if loaded, chat.messages.isEmpty, pending == nil { empty }
            ForEach(chat.messages) { message in
                Bubble(mine: message.mine, text: message.text, speaker: message.mine ? nil : agentName(shownAgent.instanceId))
            }
            if let pending { Bubble(mine: true, text: pending.text, speaker: nil).opacity(0.6) }
            if chat.working || pending != nil {
                HStack(spacing: 8) {
                    #if DEBUG && os(macOS)
                    if offscreen {
                        HStack(spacing: 3) {
                            Circle().fill(Look.brandFill).frame(width: 5, height: 5)
                            Circle().fill(Look.brandFill.opacity(0.6)).frame(width: 5, height: 5)
                            Circle().fill(Look.brandFill.opacity(0.3)).frame(width: 5, height: 5)
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    #else
                    ProgressView().controlSize(.small)
                    #endif
                    Text("\(agentName(shownAgent.instanceId)) is writing…").font(.subheadline).foregroundStyle(Look.ink3)
                }
            } else if !chat.problem.isEmpty {
                Text(chat.problem).font(.subheadline).foregroundStyle(Look.bad)
            }
        }
    }

    #if os(macOS)
    private var macHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(title).font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if isBoardChat {
                HStack(spacing: 8) {
                    agentMenu.glassButton()
                    Button("Start over") { fresh = true; chat.messages = []; writing = true }.glassButton()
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
                    .font(.body).foregroundStyle(Look.ink2).frame(maxWidth: 640, alignment: .leading)
                ForEach(target == .board("main") ? ["What needs me today?", "What is blocked, and on what?", "What finished since yesterday?"] : ["Where does this stand?", "What should happen next?"], id: \.self) { idea in
                    Button(idea) { draft = idea; writing = true }.buttonStyle(.glass)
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
                            Button {
                                agent = Agent(instanceId: choice.instanceId, model: item.id)
                            } label: {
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
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Look.bad) }
            if let agent, agent != Agent(instanceId: chat.agent, model: chat.model), !chat.messages.isEmpty {
                Text("\(agentName(agent.instanceId)) answers from your next message on, in this same chat.").font(.subheadline).foregroundStyle(Look.ink3)
            }
            if fresh { Text("Your next message starts this chat over. The old one goes to T3 Code's archive.").font(.subheadline).foregroundStyle(Look.ink3) }
            HStack(alignment: .bottom, spacing: 10) {
                #if DEBUG && os(macOS)
                if offscreen {
                    OffscreenControl.field(draft, placeholder: promptText).padding(.vertical, 6)
                } else {
                    TextField("Message", text: $draft, prompt: Text(promptText), axis: .vertical)
                        .textFieldStyle(.plain).lineLimit(1...8).focused($writing).font(.body)
                        .onKeyPress(.return, phases: .down) { press in
                            if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                            send()
                            return .handled
                        }
                        .padding(.vertical, 6)
                }
                #else
                TextField("Message", text: $draft, prompt: Text(promptText), axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...8).focused($writing).font(.body)
                    .accessibilityLabel("Message")
                    #if os(macOS)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                        send()
                        return .handled
                    }
                    #endif
                    .padding(.vertical, 6)
                #endif
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).font(.title2).buttonStyle(.plain)
                    .foregroundStyle(canSend ? Look.brandFill : Look.ink3.opacity(0.45)).disabled(!canSend)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .modifier(ComposerChrome())
        }
        .frame(maxWidth: contentMaxWidth)
        .padding(.horizontal, horizontalPadding).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool { pending == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = UUID().uuidString
        pending = (request, text, chat.messages.count)
        draft = ""
        problem = nil
        Task {
            do {
                try await model.say(target, text, request: request, agent: agent, fresh: fresh)
                agent = nil
                fresh = false
                await load()
            } catch {
                problem = error.localizedDescription
                draft = text
                pending = nil
            }
        }
    }

    private func follow() async {
        while !Task.isCancelled {
            if !fresh, !loaded || BoardModel.someoneLooks { await load() }
            try? await Task.sleep(for: .seconds(chat.working || pending != nil ? 2 : 8))
        }
    }

    private func load() async {
        do {
            let new = try await model.chat(target)
            if let sent = pending, new.messages.contains(where: { $0.mine && $0.text == sent.text && !chat.messages.map(\.id).contains($0.id) }) { pending = nil }
            chat = new
            loaded = true
            problem = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct ComposerChrome: ViewModifier {
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    @Environment(\.colorScheme) private var scheme
    #endif

    func body(content: Content) -> some View {
        #if DEBUG && os(macOS)
        if offscreen {
            content
                .background(Look.surface, in: .capsule)
                .overlay { Capsule().strokeBorder(scheme == .dark ? Look.surfaceBorderDark : Look.lineStrong, lineWidth: 1) }
        } else {
            content.glassEffect(.regular.interactive(), in: .capsule)
        }
        #else
        content.glassEffect(.regular.interactive(), in: .capsule)
        #endif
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
                    Label(speaker, systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Look.brand)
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
        case .text: Text(rich).font(.body).fixedSize(horizontal: false, vertical: true)
        case .heading: Text(rich).font(.headline).padding(.top, OrivSpacing.xs)
        case .item(let mark):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).foregroundStyle(Look.ink3).monospacedDigit()
                Text(rich).fixedSize(horizontal: false, vertical: true)
            }
            .font(.body)
        case .code:
            ScrollView(.horizontal) { Text(text).font(.subheadline.monospaced()).padding(12) }
                .background(Look.band, in: .rect(cornerRadius: Look.innerRadius))
        }
    }

    private var rich: AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for run in out.runs where run.link != nil && run.link?.scheme != "https" { out[run.range].link = nil }
        return out
    }

    static func split(_ text: String) -> [Block] {
        var out: [Block] = []
        var code: [String]?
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
