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

    struct UnclearSend: Equatable, Sendable {
        let request: String
        let text: String
    }

    struct PendingAnswer: Equatable, Sendable {
        let key: String
        let question: Question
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
    /// Chat messages that may have arrived. The same words again to the same chat reuse the number,
    /// so the Board passes them on once.
    private(set) var unclearSends: [ChatTarget: UnclearSend] = [:]
    /// False until the first refresh succeeds, while refreshes fail, and while the Board can't read a machine:
    /// the picture may be old.
    private(set) var upToDate = false
    var chiefEnabled: Bool { board.chief?.on == true }
    var visibleNeeds: [Need] { board.needs.filter { !answeredRequests.contains(Self.answerKey($0)) } }
    var hasActiveAnswers: Bool { !pendingAnswers.isEmpty || !inflightSends.isEmpty }
    @ObservationIgnored private var answerTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var inflightSends: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var answerDelay: Duration = .seconds(5)
    @ObservationIgnored var wait: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    @ObservationIgnored var now: () -> Date = { .now }
    @ObservationIgnored private var connection = 0
    @ObservationIgnored private var refreshNumber = 0
    /// Seconds iCloud last asked this device to wait.
    @ObservationIgnored private var slowDown: Double = 0
    @ObservationIgnored private var settingsTask: Task<Void, Never>?
    private var nextSettings: [BoardSettings.Change] = []
    private var settingsInFlight: BoardSettings.Change?
    private(set) var settingsProblem: String?
    @ObservationIgnored var settingsVisible = false
    var chiefSettingsDirty = false
    private(set) var chiefSwitchUnconfirmed = false
    var useAppLock: Bool {
        get { access(keyPath: \.useAppLock); return !isolated && (UserDefaults.standard.object(forKey: "lock") as? Bool ?? true) }
        set {
            guard !isolated else { return }
            withMutation(keyPath: \.useAppLock) { UserDefaults.standard.set(newValue, forKey: "lock") }
        }
    }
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
        if MacLaunch.testing {
            storageDirectory = .temporaryDirectory.appending(path: UUID().uuidString)
            fixtureAddress = ""
            phase = .ready
            return
        }
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-unpaired-sample") {
            storageDirectory = .temporaryDirectory.appending(path: UUID().uuidString)
            fixtureAddress = ""; sampleMode = true; phase = .unpaired; return
        }
        if let state = Self.launchSampleState() {
            storageDirectory = .temporaryDirectory.appending(path: UUID().uuidString)
            let sample = SampleBoard.snapshot(state)
            board = sample
            fixtureAddress = SampleBoard.address
            sampleMode = true
            if state == .answers, let pending = SampleBoard.pendingAnswer(for: sample) {
                pendingAnswers[pending.key] = pending
            }
            upToDate = true
            phase = .ready
            Look.share(board.projects.map(\.name))
            return
        }
        #endif
        if let data = try? Data(contentsOf: cache), let board = try? JSONDecoder().decode(Snapshot.self, from: data) { self.board = board }
        connect()
    }

    #if DEBUG && os(macOS)
    init(picture: Snapshot, problem: String? = nil, pendingAnswer: PendingAnswer? = nil, sampleAddress: String? = nil, upToDate: Bool = true) {
        board = picture
        self.problem = problem
        self.upToDate = upToDate
        self.fixtureAddress = sampleAddress ?? ""
        storageDirectory = .temporaryDirectory.appending(path: UUID().uuidString)
        self.sampleMode = sampleAddress != nil
        if let pendingAnswer { pendingAnswers[pendingAnswer.key] = pendingAnswer }
        phase = .ready
        Look.share(board.projects.map(\.name))
    }

    var storageForTests: URL { storageDirectory }

    init(testLink: any BoardLink, address: String, storage: URL) {
        phase = .ready
        link = testLink
        fixtureAddress = address
        storageDirectory = storage
        loadAnswerMarks()
    }
    #endif

    #if DEBUG
    func setSampleBoard(_ snapshot: Snapshot) {
        board = snapshot
        upToDate = true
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

    var isolated: Bool { fixtureAddress != nil }

    var address: String { fixtureAddress ?? UserDefaults.standard.string(forKey: Self.addressKey) ?? "" }

    /// What the address says when this device goes through iCloud.
    static let cloud = "iCloud"
    var throughCloud: Bool { address == Self.cloud }

    private func connect() {
        connection += 1
        Look.share(board.projects.map(\.name))
        guard !address.isEmpty, let key = Keychain.read() else { phase = .unpaired; return }
        if throughCloud { link = CloudLink(key: key) } else if let url = URL(string: address) { link = DirectLink(address: url, key: key) }
        loadAnswerMarks()
        phase = link == nil ? .unpaired : board.at > 0 ? .ready : .connecting
        startRelay()
    }

    func pairThroughCloud(code: String, name: String) async throws {
        guard !isolated else { throw BoardError(text: "Pairing is unavailable in sample mode") }
        let connected = connection
        let key = try await CloudLink.pair(code: code, name: name)
        guard connected == connection else { throw CancellationError() }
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
        get { access(keyPath: \.relaying); return !isolated && UserDefaults.standard.bool(forKey: "relay") }
        set {
            guard !isolated else { return }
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
        guard !isolated else { throw BoardError(text: "Pairing is unavailable in sample mode") }
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = (text.hasPrefix("127.") || text.hasPrefix("localhost") ? "http://" : "https://") + text }
        guard let url = URL(string: text), url.host() != nil else { throw BoardError(text: "The address is not right") }
        let connected = connection
        let key = try await DirectLink.pair(address: url, code: code, name: name)
        guard connected == connection else { throw CancellationError() }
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
        guard !isolated, !launched else { return }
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
        connection += 1
        if !isolated {
            Keychain.remove()
            UserDefaults.standard.removeObject(forKey: Self.addressKey)
        }
        if isolated { fixtureAddress = "" }
        settingsTask?.cancel()
        settingsTask = nil
        nextSettings.removeAll()
        settingsInFlight = nil
        settingsProblem = nil
        settingsVisible = false
        chiefSettingsDirty = false
        chiefSwitchUnconfirmed = false
        problem = nil
        notice = nil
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
        unclearSends.removeAll()
        upToDate = false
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
            // When iCloud asks for a pause, it gets one.
            try? await Task.sleep(for: .seconds(max(slowDown, throughCloud ? 12 : board.busy.isEmpty ? 6 : 2)))
            slowDown = 0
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
        refreshNumber += 1
        let number = refreshNumber, connected = connection
        let sending = Set(inflightSends.keys)
        do {
            let data = try await link.call("GET", "/v1/snapshot", body: nil)
            guard connected == connection, number == refreshNumber else { return }
            var latest = try JSONDecoder().decode(Snapshot.self, from: data)
            guard latest.at > 0 else {
                problem = latest.problem.isEmpty ? nil : latest.problem
                upToDate = false
                return
            }
            let reported = Set(latest.needs.map(Self.answerKey))
            let saved = (try? cacheSnapshot(data, needs: latest.needs)) != nil
            latest.needs.removeAll { answeredRequests.contains(Self.answerKey($0)) }
            board = latest
            if latest.chief != nil { chiefSwitchUnconfirmed = false }
            if saved {
                let settled = uncertainAnswers.subtracting(reported.subtracting(answeredRequests)).subtracting(sending)
                if !settled.isEmpty, (try? recordAnswers(removing: settled)) != nil { uncertainAnswers.subtract(settled) }
            }
            reconcilePendingAnswers()
            if !chiefEnabled || board.chief?.omittedCount == 0 { chiefPending = nil }
            problem = board.problem.isEmpty ? nil : board.problem
            // The Board answered, but it couldn't read T3 Code or one of the machines: a question may be missing.
            upToDate = board.problem.isEmpty
            phase = .ready
        } catch is CancellationError {
        } catch let error as BoardError {
            guard connected == connection, number == refreshNumber else { return }
            if error.unpaired { disconnect() }
            problem = error.unpaired ? "This device was removed from the Board. Connect it again with a new code." : error.text
            upToDate = false
            slowDown = error.retryAfter ?? 0
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            guard connected == connection, number == refreshNumber else { return }
            problem = "The Board's answer could not be read. The app or the Board may need an update."
            upToDate = false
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
        let connected = connection
        do {
            _ = try await link.call(method, path, body: try JSONEncoder().encode(body))
        } catch {
            guard connected == connection else { throw CancellationError() }
            throw error
        }
        guard connected == connection else { throw CancellationError() }
    }

    /// For buttons: shows what went wrong instead of throwing.
    func attempt(refreshAfter: Bool = true, _ work: () async throws -> Void) async -> Bool {
        let connected = connection
        do {
            try await work()
            guard connected == connection else { return false }
            if refreshAfter { await refresh() }
            return true
        } catch {
            if connected == connection { notice = error.localizedDescription }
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
        let data = try await readFromBoard(link, path)
        return try JSONDecoder().decode(type, from: data)
    }

    private func readFromBoard(_ link: any BoardLink, _ path: String) async throws -> Data {
        let connected = connection
        let data = try await link.call("GET", path, body: nil)
        guard connected == connection else { throw CancellationError() }
        return data
    }

    /// A time-out can leave a mutation in flight. The same form gets its original
    /// request id if it is retried, independently of an iCloud record's id.
    func chiefWrite<T: Decodable>(_ type: T.Type, _ path: String, method: String = "POST",
                                  body: some Encodable, refreshAfter: Bool = true) async throws -> T {
        let connected = connection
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
            if error.finalHubReply { try? ledger.resolve(fingerprint, id: id) }
            guard connected == connection else { throw CancellationError() }
            if refreshAfter && error.text == BoardError.changed { await refreshChief() }
            throw error
        } catch {
            guard connected == connection else { throw CancellationError() }
            throw error
        }
        guard connected == connection else { throw CancellationError() }
        let result = try JSONDecoder().decode(type, from: raw)
        let outcome = (result as? ChiefReply)?.outcome ?? (result as? ChiefEstimate)?.outcome
        if outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
        if refreshAfter { await refreshChief() }
        guard connected == connection else { throw CancellationError() }
        return result
    }

    static let chiefSwitchWaiting = "Waiting for the Board to confirm"

    func setChiefEnabled(_ on: Bool) async throws {
        let connected = connection
        var refusal: BoardError?
        do {
            let reply = try await chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: ["on": on], refreshAfter: false)
            if reply.ok != true, reply.outcome == .refused {
                refusal = BoardError(text: reply.reason.isEmpty ? "The Board refused the change" : reply.reason)
            }
        } catch {
            guard connected == connection else { throw CancellationError() }
            if let error = error as? BoardError, error.outcome == .refused || error.refused { refusal = error }
        }
        chiefSwitchUnconfirmed = true
        await refreshChief()
        guard connected == connection else { throw CancellationError() }
        if let refusal { throw refusal }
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
        let connected = connection
        var pending = ChiefPending(suggestions: [], notesToCheck: [], nextOffset: nil)
        var offset = 0
        while true {
            let page = try await chiefRead(ChiefPending.self, "/v1/chief/pending", query: ["offset": String(offset)])
            guard connected == connection else { return }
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

    func scanChiefHistory() async throws -> ChiefHistory {
        guard chiefEnabled else { throw BoardError(text: BoardError.chiefOff) }
        return try await chiefRead(ChiefHistory.self, "/v1/chief/history/scan")
    }

    func estimateChiefLearning(_ choice: ChiefLearningChoice, names: [String]) async throws -> ChiefLearningOffer {
        let estimate = try await chiefWrite(ChiefEstimate.self, "/v1/chief/history/estimate", body: choice, refreshAfter: false)
        return ChiefLearningOffer(choice: choice, names: names, estimate: estimate)
    }

    func canStartChiefLearning(_ offer: ChiefLearningOffer) -> Bool {
        chiefEnabled && !offer.id.isEmpty && offer.estimate.messages > 0 &&
        offer.estimate.parts > 0 && offer.estimate.capDollars > 0 && offer.choice.cap > 0 &&
        !["queued", "running"].contains(board.chief?.learning?.status ?? "")
    }

    func startChiefLearning(_ offer: ChiefLearningOffer) async throws {
        guard canStartChiefLearning(offer) else { throw BoardError(text: "A current history estimate is required") }
        let reply = try await chiefWrite(ChiefReply.self, "/v1/chief/history/learn", body: ["estimateId": offer.estimate.estimateId])
        guard reply.ok == true else { throw BoardError(text: "The Board could not confirm the history review") }
    }

    #if os(macOS)
    var canChangeClaudeKey: Bool {
        #if DEBUG
        if sampleMode { return true }
        #endif
        return (link as? DirectLink)?.relayed == false
    }

    func changeClaudeKey(_ key: String?) async throws {
        guard canChangeClaudeKey else { throw BoardError(text: "Use a direct Mac connection to change the Claude key") }
        #if DEBUG
        if sampleMode { throw BoardError(text: "Key changes are unavailable in sample mode") }
        #endif
        let connected = connection
        let path = ChiefKeyRoute.path
        let ledger = chiefRequests
        let fingerprint = try ledger.fingerprint(board: address, method: key == nil ? "DELETE" : "PUT", path: path, body: Data((key ?? "").utf8))
        let id = try ledger.begin(fingerprint)
        do {
            let outcome = try await Self.sendClaudeKey(key, through: link, request: id)
            if outcome?.terminal == true { try? ledger.resolve(fingerprint, id: id) }
            guard connected == connection else { throw CancellationError() }
            await refresh()
        } catch {
            if let error = error as? BoardError, error.finalHubReply { try? ledger.resolve(fingerprint, id: id) }
            guard connected == connection else { throw CancellationError() }
            throw error
        }
        guard connected == connection else { throw CancellationError() }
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
        return try JSONDecoder().decode(ChatView.self, from: try await readFromBoard(link, path))
    }

    func say(_ target: ChatTarget, _ text: String, request: String, agent: Agent?, fresh: Bool) async throws {
        struct Body: Encodable { var with = "", environment = "", thread = "", text: String, request: String, agent: Agent?, fresh: Bool }
        switch target {
        case .board(let id): try await send("POST", "/v1/chat", Body(with: id, text: text, request: request, agent: agent, fresh: fresh))
        case .thread(let at): try await send("POST", "/v1/thread", Body(environment: at.environment, thread: at.thread, text: text, request: request, agent: nil, fresh: false))
        }
    }

    /// Sends a chat message. A send without a clear answer keeps its number for the same words in the same chat.
    func sendChat(_ target: ChatTarget, _ text: String, agent: Agent? = nil, fresh: Bool = false) async throws {
        let request = unclearSends[target].flatMap { $0.text == text ? $0.request : nil } ?? UUID().uuidString
        do {
            try await say(target, text, request: request, agent: agent, fresh: fresh)
            if unclearSends[target]?.request == request { unclearSends[target] = nil }
        } catch {
            if Self.mayHaveArrived(error) { unclearSends[target] = UnclearSend(request: request, text: text) }
            else if unclearSends[target]?.request == request { unclearSends[target] = nil }
            throw error
        }
    }

    /// The chat shows the message, so the same words again are a new message.
    func settleUnclearSend(_ target: ChatTarget) { unclearSends[target] = nil }

    /// Only a clear "no" from the Board, iCloud or the network means a message did not arrive.
    nonisolated static func mayHaveArrived(_ error: any Error) -> Bool {
        guard let error = error as? BoardError else { return !(error is CancellationError) }
        return !error.refused && error.outcome != .refused
    }

    static let mayHaveArrivedText = "This may have arrived. Look at the chat before you send it again."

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

    nonisolated static func answerKey(_ need: Need) -> String { need.identity }

    func isUncertainAnswer(_ need: Need) -> Bool { uncertainAnswers.contains(Self.answerKey(need)) }

    func dismissAnswerNotice() { answerNotice = nil }

    private var answerFile: URL { storageDirectory.appending(path: "uncertain-answers.json") }

    private func loadAnswerMarks() {
        let marks = try? JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: answerFile))
        uncertainAnswers = marks?[address] ?? []
    }

    private func recordAnswers(adding key: String? = nil, removing: Set<String> = []) throws {
        #if DEBUG
        if sampleMode { return }
        #endif
        var marks: [String: Set<String>] = [:]
        do { marks = try JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: answerFile)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {}
        if let key { marks[address, default: []].insert(key) }
        marks[address]?.subtract(removing)
        if marks[address]?.isEmpty == true { marks.removeValue(forKey: address) }
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(marks).write(to: answerFile, options: .atomic)
    }

    private func cacheSnapshot(_ data: Data, needs: [Need]) throws {
        var stored = data
        if needs.contains(where: { answeredRequests.contains(Self.answerKey($0)) }) {
            guard var snapshot = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawNeeds = snapshot["needs"] as? [[String: Any]], rawNeeds.count == needs.count else {
                throw BoardError(text: "The saved questions could not be read")
            }
            snapshot["needs"] = zip(needs, rawNeeds).compactMap { need, raw in
                answeredRequests.contains(Self.answerKey(need)) ? nil : raw
            }
            stored = try JSONSerialization.data(withJSONObject: snapshot)
        }
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        try stored.write(to: cache, options: .atomic)
    }

    private func removeAnsweredFromCache() throws {
        let data: Data
        do { data = try Data(contentsOf: cache) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return }
        try cacheSnapshot(data, needs: JSONDecoder().decode(Snapshot.self, from: data).needs)
    }

    func answerAgain(_ need: Need) {
        let key = Self.answerKey(need)
        guard uncertainAnswers.contains(key) else { return }
        do {
            try recordAnswers(removing: [key])
            uncertainAnswers.remove(key)
        } catch {
            answerNotice = "The saved mark could not be cleared. Open the chat to answer there."
        }
    }

    private func currentQuestion(_ shown: Need) -> Bool {
        board.needs.contains { Self.answerKey($0) == Self.answerKey(shown) && $0.questions == shown.questions }
    }

    private func answer(_ need: Need, _ answers: [String: Answer]) async throws {
        struct Body: Encodable { var environment: String, thread: String, request: String, answers: [String: Answer] }
        #if DEBUG
        if sampleMode { return }
        #endif
        guard let at = need.thread, let link else { throw BoardError(text: "Not connected to the Board", outcome: .refused) }
        let body = try JSONEncoder().encode(Body(environment: at.environment, thread: at.thread, request: need.request, answers: answers))
        let reply = try await link.call("POST", "/v1/answer", body: body)
        guard try JSONDecoder().decode(ChiefReply.self, from: reply).ok == true else {
            throw BoardError(text: "The Board could not confirm the answer", outcome: .unclear)
        }
    }

    func submitAnswer(_ need: Need, _ answers: [String: Answer]) async {
        let key = Self.answerKey(need)
        guard currentQuestion(need) else { answerNotice = "This question changed. Nothing was sent."; return }
        guard need.thread != nil, Set(answers.keys) == Set(need.questions.map(\.id)), !answers.isEmpty,
              pendingAnswers[key] == nil, inflightSends[key] == nil,
              !answeredRequests.contains(key), !uncertainAnswers.contains(key) else { return }
        answerProblems.removeValue(forKey: key)
        await startAnswerSend(need, answers).value
    }

    func queueQuickAnswer(_ need: Need, option: Question.Option) {
        let key = Self.answerKey(need)
        guard currentQuestion(need) else { answerNotice = "This question changed. Nothing was sent."; return }
        guard let quick = need.quickQuestion, quick.options.contains(option), need.thread != nil,
              pendingAnswers[key] == nil, inflightSends[key] == nil,
              !answeredRequests.contains(key), !uncertainAnswers.contains(key) else { return }
        answerProblems.removeValue(forKey: key)
        let started = now()
        pendingAnswers[key] = PendingAnswer(key: key, question: quick.question,
            label: option.label, value: option.value ?? option.label, started: started, deadline: started.addingTimeInterval(5))
        answerTasks[key] = Task { [weak self] in
            guard let self else { return }
            do { try await self.wait(self.answerDelay) } catch { return }
            guard !Task.isCancelled else { return }
            self.startQuickSend(need)
        }
    }

    func undoQuickAnswer(_ key: String) {
        guard let pending = pendingAnswers[key], !pending.sending else { return }
        answerTasks.removeValue(forKey: key)?.cancel()
        pendingAnswers.removeValue(forKey: key)
    }

    /// Leaving the app: each quick answer keeps the rest of its 5 seconds, so Undo still works, then goes.
    func finishPendingAnswers() async {
        while let (key, task) = answerTasks.first {
            await task.value
            if answerTasks[key] == task { answerTasks.removeValue(forKey: key) }
        }
        while let task = inflightSends.values.first { await task.value }
    }

    /// At most `limit`. An answer still on its way then keeps its saved "may have been sent" mark.
    func finishPendingAnswers(within limit: Duration) async {
        let wait = self.wait
        await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
            let first = FirstOf(finished)
            Task { @MainActor in await self.finishPendingAnswers(); first.end() }
            Task { try? await wait(limit); first.end() }
        }
    }

    /// When there's no time left: sends every queued quick answer now.
    func sendPendingAnswersNow() {
        for item in Array(pendingAnswers.values) where !item.sending {
            answerTasks.removeValue(forKey: item.key)?.cancel()
            if let need = board.needs.first(where: { Self.answerKey($0) == item.key }) { startQuickSend(need) }
        }
    }

    private func startQuickSend(_ shown: Need) {
        let key = Self.answerKey(shown)
        guard var pending = pendingAnswers[key], !pending.sending else { return }
        answerTasks.removeValue(forKey: key)
        guard currentQuestion(shown), shown.quickQuestion?.question == pending.question else {
            pendingAnswers.removeValue(forKey: key)
            answerNotice = "This question changed. Nothing was sent."
            return
        }
        pending.sending = true
        pendingAnswers[key] = pending
        _ = startAnswerSend(shown, [pending.question.id: .one(pending.value)])
    }

    private func startAnswerSend(_ need: Need, _ answers: [String: Answer]) -> Task<Void, Never> {
        let key = Self.answerKey(need), connected = connection
        let task = Task<Void, Never> { [weak self] in
            await self?.runAnswerSend(need: need, answers: answers, key: key, connected: connected)
        }
        inflightSends[key] = task
        return task
    }

    private func runAnswerSend(need: Need, answers: [String: Answer], key: String, connected: Int) async {
        guard connected == connection, !Task.isCancelled else { return }
        defer {
            if connected == connection { inflightSends.removeValue(forKey: key) }
        }
        guard currentQuestion(need) else {
            pendingAnswers.removeValue(forKey: key)
            answerNotice = "This question changed. Nothing was sent."
            return
        }
        #if DEBUG
        let canSend = link != nil || sampleMode
        #else
        let canSend = link != nil
        #endif
        guard canSend else {
            pendingAnswers.removeValue(forKey: key)
            answerProblems[key] = "Not connected to the Board"
            return
        }
        do { try recordAnswers(adding: key) } catch {
            pendingAnswers.removeValue(forKey: key)
            answerProblems[key] = "The answer could not be recorded. Nothing was sent."
            return
        }
        do {
            try await answer(need, answers)
            guard connected == connection, !Task.isCancelled else { return }
            refreshNumber += 1
            pendingAnswers.removeValue(forKey: key)
            answerProblems.removeValue(forKey: key)
            answeredRequests.insert(key)
            board.needs.removeAll { Self.answerKey($0) == key }
            do {
                try removeAnsweredFromCache()
                try recordAnswers(removing: [key])
            } catch { uncertainAnswers.insert(key) }
            await refresh()
        } catch {
            guard connected == connection else { return }
            refreshNumber += 1
            pendingAnswers.removeValue(forKey: key)
            if let boardError = error as? BoardError,
               boardError.outcome == .refused || (boardError.outcome == nil && boardError.refused && boardError.status != 400) {
                try? recordAnswers(removing: [key])
                if boardError.text == BoardError.questionAnswered || !currentQuestion(need) {
                    answerNotice = boardError.text
                } else {
                    answerProblems[key] = boardError.text
                }
            } else {
                uncertainAnswers.insert(key)
            }
        }
    }

    private func reconcilePendingAnswers() {
        for (key, pending) in pendingAnswers where !pending.sending {
            if board.needs.contains(where: { Self.answerKey($0) == key && $0.quickQuestion?.question == pending.question }) { continue }
            answerTasks.removeValue(forKey: key)?.cancel()
            pendingAnswers.removeValue(forKey: key)
            answerNotice = "This question changed. Nothing was sent."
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
    /// Pressing it again after an unclear send reuses the number, so the agent gets it once.
    func handOver(_ item: WorkItem, in project: Project) {
        Task {
            let connected = connection
            do {
                try await sendChat(.board(project.id), "Please do this task now: \(item.title)")
                guard connected == connection else { return }
                change(project, "state", item, state: "doing")
            } catch {
                guard connected == connection else { return }
                notice = Self.mayHaveArrived(error) ? "This may have reached the project's chat. Look there before you hand it over again." : error.localizedDescription
            }
        }
    }

    func devices() async throws -> [String] {
        #if DEBUG
        if sampleMode { return SampleBoard.devices }
        #endif
        guard let link else { return [] }
        return try JSONDecoder().decode([String].self, from: try await readFromBoard(link, "/v1/devices"))
    }

    /// A one-time code for another Mac or iPhone.
    func newCode() async throws -> String {
        guard let link else { throw BoardError(text: "Not connected to the Board") }
        let connected = connection
        let data = try await link.call("POST", "/v1/code", body: Data("{}".utf8))
        guard connected == connection else { throw CancellationError() }
        return try JSONDecoder().decode([String: String].self, from: data)["code"] ?? ""
    }

    func forget(_ device: String) async throws { try await send("POST", "/v1/forget", ["with": device]) }

    func summarise(_ project: Project) async throws { try await send("POST", "/v1/summary", ["project": project.id]) }
    func readDesign(_ project: Project) async throws { try await send("POST", "/v1/design", ["project": project.id]) }
    func create(_ project: NewProject) async throws { try await send("POST", "/v1/projects", project) }
    var displayedSettings: BoardSettings {
        var settings = board.settings
        settingsInFlight?.apply(to: &settings)
        for change in nextSettings { change.apply(to: &settings) }
        return settings
    }

    func saveLatestSettings(_ change: BoardSettings.Change) {
        nextSettings.removeAll { $0.field == change.field }
        nextSettings.append(change)
        settingsProblem = nil
        guard settingsTask == nil else { return }
        let connected = connection
        settingsTask = Task {
            while connected == connection, !nextSettings.isEmpty {
                let next = nextSettings.removeFirst()
                settingsInFlight = next
                do {
                    try await send("PATCH", "/v1/settings", next)
                    guard connected == connection else { return }
                    refreshNumber += 1
                    next.apply(to: &board.settings)
                    settingsInFlight = nil
                } catch {
                    guard connected == connection else { return }
                    settingsInFlight = nil
                    let message = (error as? BoardError)?.status == 404 ? "Update the Board first." : error.localizedDescription
                    if settingsVisible { settingsProblem = message } else { notice = message }
                    await refresh()
                }
            }
            if connected == connection { settingsTask = nil }
        }
    }

    func save(_ library: Library) async throws {
        try await send("PUT", "/v1/library", library)
        board.library = library
    }
}

/// Resumes once, for whichever finishes first.
private final class FirstOf: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Void, Never>?
    init(_ waiting: CheckedContinuation<Void, Never>) { self.waiting = waiting }
    func end() { lock.withLock { let next = waiting; waiting = nil; return next }?.resume() }
}

enum ChatTarget: Hashable {
    /// "main", or a project's id.
    case board(String)
    case thread(ThreadRef)
}
