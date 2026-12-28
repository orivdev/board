import Foundation
import Observation
import os
#if os(macOS)
import AppKit
import ServiceManagement
#endif

private let log = Logger(subsystem: "dev.oriv.board", category: "connection")

@MainActor @Observable
final class BoardModel {
    enum Phase { case unpaired, connecting, ready }

    struct PendingAnswer: Equatable, Sendable {
        let needId: String
        let request: String
        let questionId: String
        let label: String
        let value: String
        let started: Date
        let deadline: Date
        var sending = false
    }

    private(set) var phase: Phase = .connecting
    private(set) var board = Snapshot() { didSet { Look.share(board.projects.map(\.name)) } }
    /// What went wrong last, in words; nil when the Board answers.
    private(set) var problem: String?
    private(set) var link: (any BoardLink)?
    var notice: String?
    private(set) var chiefPending: ChiefPending?
    private(set) var pendingAnswers: [String: PendingAnswer] = [:]
    private(set) var answerProblems: [String: String] = [:]
    private(set) var answerNotice: String?
    private(set) var answeredRequests: Set<String> = []
    private(set) var uncertainAnswers: Set<String> = []
    var chiefEnabled: Bool { board.chief?.on == true }
    var visibleNeeds: [Need] { board.needs.filter { !answeredRequests.contains(Self.answerKey($0)) } }
    var hasActiveAnswers: Bool { !pendingAnswers.isEmpty || !inflightSends.isEmpty }
    @ObservationIgnored private var answerTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var inflightSends: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var answerDelay: Duration = .seconds(5)
    @ObservationIgnored var wait: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    @ObservationIgnored var now: () -> Date = { .now }
    @ObservationIgnored private var storageDirectory = URL.applicationSupportDirectory
    @ObservationIgnored private var fixtureAddress: String?
    #if DEBUG
    @ObservationIgnored var sampleMode = false
    #endif
    private var chiefRequests: ChiefRequests {
        ChiefRequests(file: storageDirectory.appending(path: "chief-requests.json"))
    }

    private static let addressKey = "address"
    private var cache: URL { storageDirectory.appending(path: "board.json") }

    init() {
        #if os(macOS)
        if MacLaunch.testing { phase = .ready; return }
        #endif
        #if DEBUG
        if let state = Self.launchSampleState() {
            let sample = SampleBoard.snapshot(state)
            board = sample
            fixtureAddress = SampleBoard.address
            sampleMode = true
            if state == .answers, let pending = SampleBoard.pendingAnswer(for: sample) {
                pendingAnswers[pending.needId] = pending
            }
            phase = .ready
            Look.share(board.projects.map(\.name))
            return
        }
        if let sample = ProcessInfo.processInfo.environment["ORIV_BOARD_SAMPLE"], let data = FileManager.default.contents(atPath: sample), let board = try? JSONDecoder().decode(Snapshot.self, from: data) {
            self.board = board
            phase = .ready
            return
        }
        #endif
        if let data = try? Data(contentsOf: cache), let board = try? JSONDecoder().decode(Snapshot.self, from: data) { self.board = board }
        connect()
    }

    #if DEBUG && os(macOS)
    init(picture: Snapshot, problem: String? = nil, pendingAnswer: PendingAnswer? = nil, sampleAddress: String? = nil) {
        board = picture
        self.problem = problem
        self.fixtureAddress = sampleAddress
        self.sampleMode = sampleAddress != nil
        if let pendingAnswer { pendingAnswers[pendingAnswer.needId] = pendingAnswer }
        phase = .ready
        Look.share(board.projects.map(\.name))
    }

    init(testLink: any BoardLink, address: String, storage: URL) {
        phase = .ready
        link = testLink
        fixtureAddress = address
        storageDirectory = storage
    }
    #endif

    #if DEBUG
    func setSampleBoard(_ snapshot: Snapshot) {
        board = snapshot
        reconcilePendingAnswers()
    }

    private static func launchSampleState() -> SampleBoard.State? {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-sample"), index + 1 < args.count {
            return SampleBoard.State(rawValue: args[index + 1])
        }
        if let env = ProcessInfo.processInfo.environment["ORIV_BOARD_SAMPLE_STATE"] {
            return SampleBoard.State(rawValue: env)
        }
        return nil
    }
    #endif

    var address: String { fixtureAddress ?? UserDefaults.standard.string(forKey: Self.addressKey) ?? "" }

    /// What the address says when this device goes through iCloud.
    static let cloud = "iCloud"
    var throughCloud: Bool { address == Self.cloud }

    private func connect() {
        Look.share(board.projects.map(\.name))
        guard !address.isEmpty, let key = Keychain.read() else { phase = .unpaired; return }
        if throughCloud { link = CloudLink(key: key) } else if let url = URL(string: address) { link = DirectLink(address: url, key: key) }
        phase = link == nil ? .unpaired : board.at > 0 ? .ready : .connecting
        startRelay()
    }

    func pairThroughCloud(code: String, name: String) async throws {
        let key = try await CloudLink.pair(code: code, name: name)
        try Keychain.save(key)
        UserDefaults.standard.set(Self.cloud, forKey: Self.addressKey)
        connect()
        await refresh()
    }

    // MARK: Passing messages on for other devices

    private(set) var relayProblem: String?
    private var relayTask: Task<Void, Never>?
    #if os(macOS)
    private(set) var relay: CloudRelay?
    #endif

    var relaying: Bool {
        get { access(keyPath: \.relaying); return UserDefaults.standard.bool(forKey: "relay") }
        set {
            withMutation(keyPath: \.relaying) { UserDefaults.standard.set(newValue, forKey: "relay") }
            startRelay()
            #if os(macOS)
            // Passing messages on only helps while the app is open, so it opens again after a restart.
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
            #endif
        }
    }

    private func startRelay() {
        #if os(macOS)
        relayTask?.cancel()
        relayTask = nil
        relay = nil
        relayProblem = nil
        guard relaying, !throughCloud, link != nil, Cloud.container != nil, let url = URL(string: address) else { return }
        let relay = CloudRelay(address: url)
        self.relay = relay
        relayTask = Task { await relay.run { text in Task { @MainActor in self.relayProblem = text } } }
        #endif
    }

    func pair(address: String, code: String, name: String) async throws {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = (text.hasPrefix("127.") || text.hasPrefix("localhost") ? "http://" : "https://") + text }
        guard let url = URL(string: text), url.host() != nil else { throw BoardError(text: "The address is not right") }
        let key = try await DirectLink.pair(address: url, code: code, name: name)
        try Keychain.save(key)
        UserDefaults.standard.set(text, forKey: Self.addressKey)
        connect()
        await refresh()
    }

    #if os(macOS)
    @ObservationIgnored private var launched = false

    /// Connects a Mac nobody is sitting at, for example over SSH, in place of any earlier connection:
    /// open --env ORIV_BOARD_PAIR="<address, or iCloud>|<code>" [--env ORIV_BOARD_RELAY=1] -a "Oriv Board"
    func pairFromLaunch() async {
        let environment = ProcessInfo.processInfo.environment
        guard !launched else { return }
        launched = true
        guard let parts = environment["ORIV_BOARD_PAIR"]?.split(separator: "|"), parts.count == 2 else { return }
        let name = Host.current().localizedName ?? "Mac"
        do {
            if parts[0] == Self.cloud { try await pairThroughCloud(code: String(parts[1]), name: name) } else { try await pair(address: String(parts[0]), code: String(parts[1]), name: name) }
            if environment["ORIV_BOARD_RELAY"] == "1" { relaying = true }
            let started = ContinuousClock.now
            await refresh()
            log.notice("Connected \(self.throughCloud ? "through iCloud" : "directly", privacy: .public); \(self.board.projects.count) projects read in \((ContinuousClock.now - started).formatted(.units(allowed: [.milliseconds])), privacy: .public)")
        } catch {
            log.error("Could not connect: \(error.localizedDescription, privacy: .public)")
            notice = error.localizedDescription
        }
    }
    #endif

    func disconnect() {
        Keychain.remove()
        UserDefaults.standard.removeObject(forKey: Self.addressKey)
        try? FileManager.default.removeItem(at: cache)
        link = nil
        chiefPending = nil
        for task in answerTasks.values { task.cancel() }
        answerTasks.removeAll()
        for task in inflightSends.values { task.cancel() }
        inflightSends.removeAll()
        pendingAnswers.removeAll()
        answerProblems.removeAll()
        answerNotice = nil
        answeredRequests.removeAll()
        uncertainAnswers.removeAll()
        startRelay()
        board = Snapshot()
        phase = .unpaired
    }

    /// Runs while the app is open.
    func follow() async {
        #if DEBUG
        if sampleMode { return }
        #endif
        while !Task.isCancelled {
            if link != nil, board.at == 0 || Self.someoneLooks { await refresh() }
            try? await Task.sleep(for: .seconds(throughCloud ? 12 : board.busy.isEmpty ? 6 : 2))
        }
    }

    /// A Mac that only passes messages on stays open all day. Without anyone at it, it asks for nothing, so the Board can rest.
    static var someoneLooks: Bool {
        #if os(macOS)
        #if DEBUG
        if ProcessInfo.processInfo.environment["ORIV_BOARD_PICTURES"] != nil { return true }
        #endif
        let anything = CGEventType(rawValue: ~0) ?? .mouseMoved
        return NSApplication.shared.occlusionState.contains(.visible) && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything) < 180
        #else
        return true
        #endif
    }

    func refresh() async {
        guard let link else { return }
        do {
            let data = try await link.call("GET", "/v1/snapshot", body: nil)
            board = try JSONDecoder().decode(Snapshot.self, from: data)
            reconcilePendingAnswers()
            if !chiefEnabled || board.chief?.omittedCount == 0 { chiefPending = nil }
            problem = board.problem.isEmpty ? nil : board.problem
            phase = .ready
            try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cache, options: .atomic)
        } catch is CancellationError {
        } catch let error as BoardError {
            if error.unpaired { disconnect() }
            problem = error.unpaired ? "This device was removed from the Board. Connect it again with a new code." : error.text
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            problem = "The Board's answer could not be read. The app or the Board may need an update."
        }
    }

    func project(_ id: String) -> Project? { board.projects.first { $0.id == id } }

    // MARK: Asking the Board to do something

    private func query(_ path: String, _ items: [String: String]) -> String {
        var parts = URLComponents()
        parts.path = path
        parts.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus sign means a space to the Board.
        return (parts.string ?? path).replacingOccurrences(of: "+", with: "%2B")
    }

    private func send(_ method: String, _ path: String, _ body: some Encodable) async throws {
        #if DEBUG
        if sampleMode { return }
        #endif
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        _ = try await link.call(method, path, body: try JSONEncoder().encode(body))
    }

    /// For buttons: shows what went wrong instead of throwing.
    func attempt(refreshAfter: Bool = true, _ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            if refreshAfter { await refresh() }
            return true
        } catch {
            notice = error.localizedDescription
            return false
        }
    }

    func chiefRead<T: Decodable>(_ type: T.Type, _ path: String, query items: [String: String] = [:]) async throws -> T {
        #if DEBUG
        if sampleMode {
            if type == ChiefConfiguration.self, let value = SampleBoard.chiefSettings as? T { return value }
            if type == ChiefBrain.self, let value = SampleBoard.chiefBrain as? T { return value }
            if type == ChiefHistory.self, let value = SampleBoard.chiefHistory as? T { return value }
        }
        #endif
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        let path = items.isEmpty ? path : query(path, items)
        let data = try await link.call("GET", path, body: nil)
        return try JSONDecoder().decode(type, from: data)
    }

    /// A time-out can leave a mutation in flight. The same form gets its original
    /// request id if it is retried, independently of an iCloud record's id.
    func chiefWrite<T: Decodable>(_ type: T.Type, _ path: String, method: String = "POST",
                                  body: some Encodable, refreshAfter: Bool = true) async throws -> T {
        try ChiefKeyRoute.allowRelay(path)
        if path != "/v1/chief/settings", board.chief?.on == false { throw BoardError(text: BoardError.chiefOff) }
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let identity = try encoder.encode(body)
        let ledger = chiefRequests
        let fingerprint = try ledger.fingerprint(board: address, method: method, path: path, body: identity)
        guard var payload = try JSONSerialization.jsonObject(with: identity) as? [String: Any] else {
            throw BoardError(text: "The Chief request could not be prepared")
        }
        let id = try ledger.begin(fingerprint)
        payload["request"] = id
        let raw: Data
        do {
            raw = try await link.call(method, path, body: JSONSerialization.data(withJSONObject: payload))
        } catch let error as BoardError {
            if error.outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
            if refreshAfter && error.text == BoardError.changed { await refreshChief() }
            throw error
        }
        let result = try JSONDecoder().decode(type, from: raw)
        let outcome = (result as? ChiefReply)?.outcome ?? (result as? ChiefEstimate)?.outcome
        if outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
        if refreshAfter { await refreshChief() }
        return result
    }

    @discardableResult
    func chiefAction(_ path: String, _ command: ChiefCommand, refreshAfter: Bool = true) async throws -> ChiefReply {
        if command.id != nil && (command.revision?.isEmpty != false || board.chief?.revisionProtocol == 0) {
            throw BoardError(text: BoardError.updateChief)
        }
        let answer = try await chiefWrite(ChiefReply.self, path, body: command, refreshAfter: refreshAfter)
        if answer.ok == false || (!answer.known && !answer.unresolved) {
            throw BoardError(text: answer.reason.isEmpty ? "The Board could not confirm the change. Check before trying again." : answer.reason)
        }
        return answer
    }

    func decideChief(_ action: String, shown: ChiefSuggestion, text: String? = nil, reason: String? = nil) async throws -> ChiefReply {
        try await chiefAction("/v1/chief/suggestion", .suggestion(action, shown: shown, text: text, reason: reason))
    }

    func reviewChiefNote(_ command: ChiefCommand) async throws {
        try await chiefAction("/v1/chief/note", command)
    }

    func keepChiefNotes(_ shown: [ChiefNote]) async throws {
        do {
            for note in shown {
                try await chiefAction("/v1/chief/note", .note("keep", shown: note), refreshAfter: false)
            }
        } catch {
            await refreshChief()
            throw error
        }
        await refreshChief()
    }

    func refreshChief() async {
        chiefPending = nil
        await refresh()
    }

    func loadChiefPending() async throws {
        guard board.chief?.revisionProtocol == 1 else { throw BoardError(text: BoardError.updateChief) }
        var pending = ChiefPending(suggestions: [], notesToCheck: [], nextOffset: nil)
        var offset = 0
        while true {
            let page = try await chiefRead(ChiefPending.self, "/v1/chief/pending", query: ["offset": String(offset)])
            pending.suggestions.append(contentsOf: page.suggestions)
            pending.notesToCheck.append(contentsOf: page.notesToCheck)
            guard let next = page.nextOffset else { break }
            guard next > offset else { throw BoardError(text: "The rest of the review queue could not be read") }
            offset = next
        }
        if chiefEnabled { chiefPending = pending }
    }

    func askChief(_ question: String) async throws {
        let reply = try await chiefWrite(ChiefReply.self, "/v1/chief/ask", body: ["question": question])
        guard reply.ok == true else { throw BoardError(text: "The Board could not confirm the question") }
    }

    func estimateChiefLearning(_ choice: ChiefLearningChoice, names: [String]) async throws -> ChiefLearningOffer {
        let estimate = try await chiefWrite(ChiefEstimate.self, "/v1/chief/history/estimate", body: choice, refreshAfter: false)
        return ChiefLearningOffer(choice: choice, names: names, estimate: estimate)
    }

    func startChiefLearning(_ offer: ChiefLearningOffer) async throws {
        let reply = try await chiefWrite(ChiefReply.self, "/v1/chief/history/learn", body: ["estimateId": offer.estimate.estimateId])
        guard reply.ok == true else { throw BoardError(text: "The Board could not confirm the history review") }
    }

    #if os(macOS)
    var canChangeClaudeKey: Bool {
        #if DEBUG
        if sampleMode || ProcessInfo.processInfo.environment["ORIV_BOARD_PICTURES_CHIEF"] == "1" { return true }
        #endif
        return (link as? DirectLink)?.relayed == false
    }

    func changeClaudeKey(_ key: String?) async throws {
        guard canChangeClaudeKey else { throw BoardError(text: "Use a direct Mac connection to change the Claude key") }
        let path = ChiefKeyRoute.path
        let ledger = chiefRequests
        let fingerprint = try ledger.fingerprint(board: address, method: key == nil ? "DELETE" : "PUT", path: path, body: Data((key ?? "").utf8))
        let id = try ledger.begin(fingerprint)
        do {
            let outcome = try await Self.sendClaudeKey(key, through: link, request: id)
            if outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
            await refresh()
        } catch let error as BoardError {
            if error.outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
            throw error
        }
    }

    /// Only a direct Mac connection can send a key. The key stays in the request body.
    @discardableResult
    static func sendClaudeKey(_ key: String?, through link: (any BoardLink)?, request: String = UUID().uuidString) async throws -> ChiefOutcome? {
        guard let direct = link as? DirectLink, !direct.relayed else {
            throw BoardError(text: "Use a direct Mac connection to change the Claude key", status: 403)
        }
        var body = ["request": request]
        if let key { body["key"] = key }
        let raw = try await direct.call(key == nil ? "DELETE" : "PUT", ChiefKeyRoute.path, body: try JSONEncoder().encode(body))
        let answer = try JSONDecoder().decode(ChiefReply.self, from: raw)
        if answer.ok != true {
            throw BoardError(text: "The Board could not confirm the key change", outcome: answer.outcome)
        }
        return answer.outcome
    }
    #endif

    func chat(_ target: ChatTarget) async throws -> ChatView {
        #if DEBUG
        if sampleMode { return SampleBoard.chat }
        #endif
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        let path = switch target {
        case .board(let id): query("/v1/chat", ["with": id])
        case .thread(let at): query("/v1/thread", ["environment": at.environment, "thread": at.thread])
        }
        return try JSONDecoder().decode(ChatView.self, from: try await link.call("GET", path, body: nil))
    }

    func say(_ target: ChatTarget, _ text: String, request: String, agent: Agent?, fresh: Bool) async throws {
        struct Body: Encodable { var with = "", environment = "", thread = "", text: String, request: String, agent: Agent?, fresh: Bool }
        switch target {
        case .board(let id): try await send("POST", "/v1/chat", Body(with: id, text: text, request: request, agent: agent, fresh: fresh))
        case .thread(let at): try await send("POST", "/v1/thread", Body(environment: at.environment, thread: at.thread, text: text, request: request, agent: nil, fresh: false))
        }
    }

    enum Answer: Encodable {
        case one(String), many([String])
        func encode(to encoder: any Encoder) throws {
            var box = encoder.singleValueContainer()
            switch self {
            case .one(let text): try box.encode(text)
            case .many(let list): try box.encode(list)
            }
        }
    }

    static func answerKey(_ need: Need) -> String { "\(need.id)|\(need.request)" }

    func isUncertainAnswer(_ need: Need) -> Bool { uncertainAnswers.contains(Self.answerKey(need)) }

    func dismissAnswerNotice() { answerNotice = nil }

    func retryUncertainAnswer(_ need: Need) {
        uncertainAnswers.remove(Self.answerKey(need))
        answerProblems.removeValue(forKey: need.id)
    }

    func answer(_ need: Need, _ answers: [String: Answer]) async throws {
        struct Body: Encodable { var environment: String, thread: String, request: String, answers: [String: Answer] }
        guard let at = need.thread else { return }
        try await send("POST", "/v1/answer", Body(environment: at.environment, thread: at.thread, request: need.request, answers: answers))
    }

    func submitAnswer(_ need: Need, _ answers: [String: Answer]) async {
        let key = Self.answerKey(need)
        guard need.thread != nil,
              pendingAnswers[need.id] == nil,
              inflightSends[need.id] == nil,
              !answeredRequests.contains(key),
              !uncertainAnswers.contains(key) else { return }
        answerProblems.removeValue(forKey: need.id)
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runAnswerSend(need: need, answers: answers)
        }
        inflightSends[need.id] = task
        await task.value
    }

    func queueQuickAnswer(_ need: Need, option: Question.Option) {
        let key = Self.answerKey(need)
        guard let quick = need.quickQuestion, need.thread != nil,
              pendingAnswers[need.id] == nil, inflightSends[need.id] == nil,
              !answeredRequests.contains(key), !uncertainAnswers.contains(key) else { return }
        answerProblems.removeValue(forKey: need.id)
        let started = now()
        let pending = PendingAnswer(
            needId: need.id, request: need.request, questionId: quick.question.id,
            label: option.label, value: option.value ?? option.label,
            started: started, deadline: started.addingTimeInterval(5)
        )
        pendingAnswers[need.id] = pending
        answerTasks[need.id] = Task { [weak self] in
            await self?.waitThenSendQuickAnswer(needId: need.id, expectedRequest: need.request)
        }
    }

    func undoQuickAnswer(_ needId: String) {
        guard let pending = pendingAnswers[needId], !pending.sending else { return }
        answerTasks.removeValue(forKey: needId)?.cancel()
        pendingAnswers.removeValue(forKey: needId)
    }

    func flushPendingAnswersForBackground() async {
        let queued = pendingAnswers.values.filter { !$0.sending }
        for item in queued {
            answerTasks.removeValue(forKey: item.needId)?.cancel()
            startQuickSend(needId: item.needId, expectedRequest: item.request)
        }
        let running = Array(inflightSends.values)
        for task in running { await task.value }
    }

    private func waitThenSendQuickAnswer(needId: String, expectedRequest: String) async {
        do { try await wait(answerDelay) } catch { return }
        guard !Task.isCancelled else { return }
        startQuickSend(needId: needId, expectedRequest: expectedRequest)
    }

    private func startQuickSend(needId: String, expectedRequest: String) {
        guard var pending = pendingAnswers[needId], pending.request == expectedRequest, !pending.sending else { return }
        answerTasks.removeValue(forKey: needId)
        guard let current = board.needs.first(where: { $0.id == needId }), current.request == pending.request else {
            pendingAnswers.removeValue(forKey: needId)
            answerNotice = "This question changed. Nothing was sent."
            return
        }
        pending.sending = true
        pendingAnswers[needId] = pending
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runAnswerSend(need: current, answers: [pending.questionId: .one(pending.value)])
        }
        inflightSends[needId] = task
    }

    private func runAnswerSend(need: Need, answers: [String: Answer]) async {
        let key = Self.answerKey(need)
        defer { inflightSends.removeValue(forKey: need.id) }
        do {
            try await answer(need, answers)
            guard !Task.isCancelled else { return }
            pendingAnswers.removeValue(forKey: need.id)
            answerProblems.removeValue(forKey: need.id)
            uncertainAnswers.remove(key)
            answeredRequests.insert(key)
            board.needs.removeAll { Self.answerKey($0) == key }
            await refresh()
        } catch is CancellationError {
            pendingAnswers.removeValue(forKey: need.id)
        } catch {
            pendingAnswers.removeValue(forKey: need.id)
            if let boardError = error as? BoardError, boardError.refused {
                answerProblems[need.id] = boardError.localizedDescription
            } else {
                uncertainAnswers.insert(key)
            }
        }
    }

    private func reconcilePendingAnswers() {
        let liveKeys = Set(board.needs.map(Self.answerKey))
        answeredRequests.formIntersection(liveKeys)
        uncertainAnswers.formIntersection(liveKeys)
        for (id, pending) in pendingAnswers where !pending.sending {
            let current = board.needs.first { $0.id == id }
            if current?.request != pending.request {
                answerTasks.removeValue(forKey: id)?.cancel()
                pendingAnswers.removeValue(forKey: id)
                answerNotice = "This question changed. Nothing was sent."
            }
        }
    }

    /// Changes a task here at once, then on the Board.
    func change(_ project: Project, _ action: String, _ item: WorkItem, state: String = "") {
        board.needs.removeAll { $0.id == "task:\(item.id)" }
        if let p = board.projects.firstIndex(where: { $0.id == project.id }) {
            if action == "add" { board.projects[p].tasks.append(item) } else if let t = board.projects[p].tasks.firstIndex(where: { $0.id == item.id }) {
                if action == "remove" { board.projects[p].tasks.remove(at: t) } else {
                    board.projects[p].tasks[t].state = state
                    board.projects[p].tasks[t].you = false
                    board.projects[p].tasks[t].at = Date.now.timeIntervalSince1970 * 1000
                }
            }
        }
        let body = ["project": project.id, "action": action, "id": item.id, "text": action == "add" ? item.title : state]
        Task { _ = await attempt { try await send("POST", "/v1/task", body) } }
    }

    /// Sends the task to the project's own chat, so no new thread is opened for it.
    func handOver(_ item: WorkItem, in project: Project) {
        Task {
            let sent = await attempt { try await say(.board(project.id), "Please do this task now: \(item.title)", request: UUID().uuidString, agent: nil, fresh: false) }
            if sent { change(project, "state", item, state: "doing") }
        }
    }

    func devices() async throws -> [String] {
        #if DEBUG
        if sampleMode { return SampleBoard.devices }
        #endif
        guard let link else { return [] }
        return try JSONDecoder().decode([String].self, from: try await link.call("GET", "/v1/devices", body: nil))
    }

    /// A one-time code for another Mac or iPhone.
    func newCode() async throws -> String {
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        return try JSONDecoder().decode([String: String].self, from: try await link.call("POST", "/v1/code", body: Data("{}".utf8)))["code"] ?? ""
    }

    func forget(_ device: String) async throws { try await send("POST", "/v1/forget", ["with": device]) }

    func summarise(_ project: Project) async throws { try await send("POST", "/v1/summary", ["project": project.id]) }
    func readDesign(_ project: Project) async throws { try await send("POST", "/v1/design", ["project": project.id]) }
    func create(_ project: NewProject) async throws { try await send("POST", "/v1/projects", project) }
    func save(_ settings: BoardSettings) async throws {
        try await send("PUT", "/v1/settings", settings)
        board.settings = settings
    }

    func save(_ library: Library) async throws {
        try await send("PUT", "/v1/library", library)
        board.library = library
    }
}

enum ChatTarget: Hashable {
    /// "main", or a project's id.
    case board(String)
    case thread(ThreadRef)
}
