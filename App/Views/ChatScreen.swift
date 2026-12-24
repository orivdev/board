import OrivDesign
import SwiftUI

struct ChatScreen: View {
    @Environment(BoardModel.self) private var model
    var target: ChatTarget
    var title: String

    @State private var chat = ChatView()
    @State private var loaded = false
    @State private var problem: String?
    @State private var draft = ""
    @State private var pending: (request: String, text: String, after: Int)?
    @State private var agent: Agent?
    @State private var fresh = false
    @FocusState private var writing: Bool

    private var isBoardChat: Bool { if case .board = target { true } else { false } }
    private var shownAgent: Agent { agent ?? Agent(instanceId: chat.agent, model: chat.model) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: OrivSpacing.large) {
                if loaded, chat.messages.isEmpty, pending == nil { empty }
                ForEach(chat.messages) { Bubble(mine: $0.mine, text: $0.text) }
                if let pending { Bubble(mine: true, text: pending.text).opacity(0.6) }
                if chat.working || pending != nil {
                    HStack(spacing: OrivSpacing.small) { ProgressView().controlSize(.small); Text("\(agentName(shownAgent.instanceId)) is working…").font(.subheadline).foregroundStyle(Look.ink3) }
                } else if !chat.problem.isEmpty {
                    Text(chat.problem).font(.subheadline).foregroundStyle(Look.bad)
                }
            }
            .frame(maxWidth: 760, alignment: .leading).padding(OrivSpacing.larger).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollDismissesKeyboard(.interactively)
        .background { Backdrop() }
        .safeAreaBar(edge: .bottom) { composer }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(title).toolbarTitleDisplayModeInline()
        #if os(iOS)
        .navigationSubtitle(isBoardChat ? "\(agentName(shownAgent.instanceId)) answers" : "")
        #endif
        .toolbar { if isBoardChat { ToolbarItem(placement: .primaryAction) { agentMenu } } }
        .task(id: target) { await follow() }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            Text(target == .board("main") ? "Ask about any project, or tell one what to do." : "Ask about this project, or tell it what to do.").font(Look.title).foregroundStyle(Look.ink)
            if isBoardChat {
                Text("Your message goes to an agent in T3 Code. It reads the real sessions first, passes work on to the right one, and asks you before anything that's hard to undo.").font(.body).foregroundStyle(Look.ink2)
                ForEach(target == .board("main") ? ["What needs me today?", "What is blocked, and on what?", "What finished since yesterday?"] : ["Where does this stand?", "What should happen next?"], id: \.self) { idea in
                    Button(idea) { draft = idea; writing = true }.buttonStyle(.glass)
                }
            }
        }
        .padding(.top, OrivSpacing.xl)
    }

    private var agentMenu: some View {
        Menu {
            Section("Who answers") {
                ForEach(model.board.agents) { choice in
                    Menu(agentName(choice.instanceId)) {
                        ForEach(choice.models) { item in
                            Button {
                                agent = Agent(instanceId: choice.instanceId, model: item.id)
                            } label: { if shownAgent.model == item.id { Label(item.name, systemImage: "checkmark") } else { Text(item.name) } }
                        }
                    }
                }
            }
            Button("Start over", systemImage: "square.and.pencil") { fresh = true; chat.messages = []; writing = true }
        } label: {
            Label(agentName(shownAgent.instanceId), systemImage: "sparkles").labelStyle(.titleAndIcon)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Look.bad) }
            if let agent, agent != Agent(instanceId: chat.agent, model: chat.model), !chat.messages.isEmpty {
                Text("\(agentName(agent.instanceId)) answers from your next message on, in this same chat.").font(.subheadline).foregroundStyle(Look.ink3)
            }
            if fresh { Text("Your next message starts this chat over. The old one goes to T3 Code's archive.").font(.subheadline).foregroundStyle(Look.ink3) }
            HStack(alignment: .bottom, spacing: OrivSpacing.small) {
                TextField("Message", text: $draft, axis: .vertical).textFieldStyle(.plain).lineLimit(1...8).focused($writing).font(.body)
                    #if os(macOS)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                        send()
                        return .handled
                    }
                    #endif
                    .padding(.vertical, OrivSpacing.xs)
                Button("Send", systemImage: "arrow.up.circle.fill", action: send).labelStyle(.iconOnly).font(.title).buttonStyle(.plain)
                    .foregroundStyle(canSend ? Look.brand : Look.ink3.opacity(0.5)).disabled(!canSend)
            }
            .padding(.horizontal, OrivSpacing.medium).padding(.vertical, OrivSpacing.small)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        }
        .frame(maxWidth: 760).padding(.horizontal, OrivSpacing.large).padding(.vertical, OrivSpacing.small).frame(maxWidth: .infinity)
    }

    private var canSend: Bool { pending == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Trying again after a failure reuses the id, so the message is never sent twice.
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

struct Bubble: View {
    var mine: Bool
    var text: String

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: OrivSpacing.small) {
                ForEach(Array(Block.split(text).enumerated()), id: \.offset) { $0.element }
            }
            .foregroundStyle(mine ? .white : Look.ink)
            .padding(.horizontal, mine ? 15 : 0).padding(.vertical, mine ? 10 : 0)
            .background(mine ? AnyShapeStyle(Look.brandFill.gradient) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 21))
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
        case .text: Text(rich).font(.body)
        case .heading: Text(rich).font(.headline).padding(.top, OrivSpacing.xs)
        case .item(let mark):
            HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.small) { Text(mark).foregroundStyle(Look.ink3).monospacedDigit(); Text(rich) }.font(.body)
        case .code:
            ScrollView(.horizontal) { Text(text).font(.subheadline.monospaced()).padding(OrivSpacing.medium) }
                .background(Look.subtle, in: .rect(cornerRadius: Look.inner))
        }
    }

    private var rich: AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        // Only web links and T3 Code's own thread links may be opened from a message.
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
