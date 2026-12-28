import Foundation
@testable import OrivBoard
import SwiftUI
import Testing

@MainActor struct BoardTests {
    @Test func readsMarkdownBlocks() {
        let blocks = Block.split("# Hi\n\nOne **two**\n- a\n2. b\n| x | y |\n|---|---|\n```\ncode\n```")
        #expect(blocks.map { $0.text } == ["Hi", "One **two**", "a", "b", "x  ·  y", "code"])
    }

    @Test func saysLengthsOfTime() {
        #expect(500.0.span == "1 sec")
        #expect(240_000.0.span == "4 min")
        #expect(4_200_000.0.span == "1 h 10 min")
    }

    @Test func layerFoldersFindTheirProject() throws {
        let json = #"{"id":"me/farm","name":"Farm app","repo":"me/farm","places":[{"environment":"e","machine":"m","projectId":"p","path":"/x/farm-field"}],"state":"idle","now":"","updatedAt":0,"sessions":[],"pulls":[],"summary":null,"design":null,"stack":[],"hasChat":false,"doing":"","tasks":[],"shipped":[],"spans":[]}"#
        let project = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        #expect(belongs("farm-field", to: project))
        #expect(belongs("Farm", to: project))
        #expect(!belongs("other", to: project))
    }

    @Test func titlesLoseTheirTicketNumbers() {
        func words(_ title: String) -> String { Shipped(kind: "pull", title: title, url: "", at: 0).words }
        #expect(words("SHOP-12: hidden parts stay hidden") == "Hidden parts stay hidden")
        #expect(words("fix(app)!: keep the list") == "Keep the list")
        #expect(words("Shop 1.2") == "Shop 1.2")
    }

    @Test func twelveProjectsGetTwelveColours() {
        let names = (1...12).map { "Project \($0)" }
        Look.share(names)
        #expect(Set(names.map(Look.fill)).count == 12)
    }

    @Test func colours() {
        #expect(Color(text: "#56602b") != nil)
        #expect(Color(text: "red") == nil)
    }

    @Test func quickAnswerQualification() {
        let twoShort = [Question.Option(label: "Publish"), Question.Option(label: "Wait")]
        let eligible = makeNeed(request: "r1", options: twoShort)
        #expect(eligible.quickQuestion != nil)

        let tooLong = makeNeed(request: "r1", options: [Question.Option(label: "Publish right away!"), Question.Option(label: "Wait")])
        #expect(tooLong.quickQuestion == nil)

        let described = makeNeed(request: "r1", options: [Question.Option(label: "Publish", description: "Goes live now"), Question.Option(label: "Wait")])
        #expect(described.quickQuestion == nil)

        let three = makeNeed(request: "r1", options: [Question.Option(label: "One"), Question.Option(label: "Two"), Question.Option(label: "Three")])
        #expect(three.quickQuestion == nil)

        let multi = makeNeed(request: "r1", options: twoShort, multiSelect: true)
        #expect(multi.quickQuestion == nil)

        var twoQuestions = eligible
        twoQuestions.questions.append(eligible.questions[0])
        #expect(twoQuestions.quickQuestion == nil)

        var reply = eligible
        reply.kind = "reply"
        #expect(reply.quickQuestion == nil)
    }

    @Test func quickAnswerSendsOnceAfterFiveSeconds() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        #expect(model.pendingAnswers[need.identity]?.label == "Publish")
        #expect(clock.durations == [.seconds(5)])
        #expect(await link.answers.isEmpty)

        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && !model.hasActiveAnswers }
        let sent = await link.answers
        #expect(sent.count == 1)
        #expect(sent[0].request == "req-1")
        #expect(sent[0].answer == "Publish")
    }

    @Test func quickAnswerUndoStopsSend() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        let deadline = try #require(model.pendingAnswers[need.identity]?.deadline)
        model.now = { deadline.addingTimeInterval(-0.001) }
        model.undoQuickAnswer(need.identity)
        #expect(model.pendingAnswers[need.identity] == nil)

        clock.fireAll()
        await Task.yield()
        await Task.yield()
        #expect(await link.answers.isEmpty)
    }

    @Test func quickAnswerDoubleTapCannotSendTwice() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        model.queueQuickAnswer(need, option: need.questions[0].options![1])
        await clock.waitUntilSleeping()
        #expect(model.pendingAnswers[need.identity]?.label == "Publish")

        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && !model.hasActiveAnswers }
        let sent = await link.answers
        #expect(sent.count == 1)
        #expect(sent[0].answer == "Publish")
    }

    // Point 16: vanished or replaced question shows closeable Today banner even when row disappears.
    @Test func quickAnswerVanishedOrReplacedSetsBannerAndSendsNothing() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()

        // Vanishes completely while 5s runs
        model.setSampleBoard(Snapshot())
        #expect(model.pendingAnswers[need.identity] == nil)
        #expect(model.answerNotice == "This question changed. Nothing was sent.")
        model.dismissAnswerNotice()
        #expect(model.answerNotice == nil)

        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.isEmpty)

        // Replaced with a different request before 5s
        var snap = Snapshot()
        snap.needs = [need]
        model.setSampleBoard(snap)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        var replaced = Snapshot()
        replaced.needs = [makeNeed(request: "req-2", options: need.questions[0].options!)]
        model.setSampleBoard(replaced)
        #expect(model.pendingAnswers[need.identity] == nil)
        #expect(model.answerNotice == "This question changed. Nothing was sent.")
        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.isEmpty)
    }

    // Point 17: answered requests stay hidden across stale refreshes until the Board drops them (both quick & Send answer).
    @Test func answeredRequestsStayHiddenUntilBoardDropsThem() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink(keepNeedInSnapshot: true)
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && !model.hasActiveAnswers }

        // Stale snapshot still returned req-1, yet visibleNeeds hides it and another tap is ignored
        #expect(model.board.needs.contains { $0.request == "req-1" })
        #expect(model.visibleNeeds.isEmpty)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        #expect(model.pendingAnswers.isEmpty)

        // A later stale poll cannot reintroduce an answered request.
        await link.setKeepNeed(false)
        await model.refresh()
        #expect(model.answeredRequests.contains(need.identity))
        await link.setKeepNeed(true)
        await model.refresh()
        #expect(model.visibleNeeds.isEmpty)

        // Same for "Send answer" (submitAnswer)
        let need2 = makeNeed(request: "req-form", options: [Question.Option(label: "One"), Question.Option(label: "Two"), Question.Option(label: "Three")])
        var snap = Snapshot()
        snap.needs = [need2]
        model.setSampleBoard(snap)
        await link.setKeepNeed(true, request: "req-form")
        await model.submitAnswer(need2, ["q1": .one("One")])
        #expect(model.visibleNeeds.isEmpty)
        await model.submitAnswer(need2, ["q1": .one("Two")])
        #expect(await link.answers.count == 2)
    }

    @Test func refusalShowsErrorAndConnectionBreakMarksUncertain() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink(failError: BoardError(text: "Already closed", status: 400, outcome: .refused))
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        clock.fireAll()
        await waitUntil { !model.hasActiveAnswers && model.answerProblems[need.identity] != nil }
        #expect(model.answerProblems[need.identity] == "Already closed")
        #expect(!model.isUncertainAnswer(need))

        // Now simulate connection loss mid-send
        await link.setError(URLError(.networkConnectionLost))
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        clock.fireAll()
        await waitUntil { !model.hasActiveAnswers && model.isUncertainAnswer(need) }
        #expect(model.isUncertainAnswer(need))

        // Quick tap blocked while uncertain
        model.queueQuickAnswer(need, option: need.questions[0].options![1])
        #expect(model.pendingAnswers.isEmpty)

        await model.submitAnswer(need, ["q1": .one("Wait")])
        #expect(model.isUncertainAnswer(need))
        #expect(await link.answers.isEmpty)
    }

    // Point 19: going to background while a send is already running awaits that send.
    @Test func backgroundFlushWaitsForAlreadyRunningSend() async throws {
        let clock = FakeClock()
        let sendGate = FakeClock()
        let link = AnswerFixtureLink(sendGate: sendGate)
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        clock.fireAll()
        // Wait until the network call is actually in flight
        await sendGate.waitUntilSleeping()
        #expect(model.hasActiveAnswers)
        #expect(model.pendingAnswers[need.identity]?.sending == true)

        var flushFinished = false
        let flushTask = Task { @MainActor in
            await model.flushPendingAnswersForBackground()
            flushFinished = true
        }
        await Task.yield()
        await Task.yield()
        #expect(!flushFinished)

        sendGate.fireAll()
        await flushTask.value
        #expect(flushFinished)
        #expect(await link.answers.count == 1)
        #expect(!model.hasActiveAnswers)
    }

    // Point 20: full form blocked while pending, and disconnect stops everything.
    @Test func pendingBlocksFullFormAndDisconnectStopsEverything() async throws {
        let clock = FakeClock()
        let sendGate = FakeClock()
        let link = AnswerFixtureLink(sendGate: sendGate)
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()

        // Full form cannot submit while quick answer is pending
        await model.submitAnswer(need, ["q1": .one("Wait")])
        #expect(await link.answers.isEmpty)

        // Start sending, then disconnect while in flight
        clock.fireAll()
        await sendGate.waitUntilSleeping()
        model.disconnect()
        #expect(model.pendingAnswers.isEmpty)
        #expect(!model.hasActiveAnswers)
        #expect(model.answerNotice == nil)
        #expect(model.answeredRequests.isEmpty)
        #expect(model.uncertainAnswers.isEmpty)

        sendGate.fireAll()
        await Task.yield()
    }

    @Test func quickAnswerBackgroundFlushSendsQueuedImmediatelyOnce() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        await model.flushPendingAnswersForBackground()

        let sent = await link.answers
        #expect(sent.count == 1)
        #expect(sent[0].answer == "Publish")
        #expect(!model.hasActiveAnswers)

        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.count == 1)
    }

    @Test func anOlderRefreshCannotOverwriteANewerRefresh() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let older = Task { await model.refresh() }
        await waitUntil { await link.started == 1 }
        let newer = Task { await model.refresh() }
        await waitUntil { await link.started == 2 }
        await link.reply(2, hub: "Newer")
        await newer.value
        await link.reply(1, hub: "Older")
        await older.value
        #expect(model.board.hub == "Newer")
    }

    @Test func disconnectWhileRefreshingPreventsThePrivateSnapshotFromReturning() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let task = Task { await model.refresh() }
        await waitUntil { await link.started == 1 }
        model.disconnect()
        await link.reply(1, hub: "private fixture")
        await task.value
        #expect(model.phase == .unpaired)
        #expect(model.board.hub.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: storage.appending(path: "board.json").path))
    }

    @Test func anUncertainAnswerSurvivesRestartWithoutStoringTheAnswer() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = AnswerFixtureLink(failError: BoardError(text: "T3 Code unavailable", status: 503, outcome: .unclear))
        let need = makeNeed(request: "req-1", options: [Question.Option(label: "Publish"), Question.Option(label: "Wait")])
        var snapshot = Snapshot()
        snapshot.needs = [need]
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        model.setSampleBoard(snapshot)
        await model.submitAnswer(need, ["q1": .one("fixture body to omit")])
        #expect(model.isUncertainAnswer(need))
        let text = try String(contentsOf: storage.appending(path: "uncertain-answers.json"), encoding: .utf8)
        #expect(!text.contains("fixture body to omit"))
        let reopened = BoardModel(testLink: link, address: "fixture", storage: storage)
        reopened.setSampleBoard(snapshot)
        #expect(reopened.isUncertainAnswer(need))
        await reopened.submitAnswer(need, ["q1": .one("another answer")])
        #expect(await link.calls == 1)
    }

    @Test func aReplacedQuestionWithTheSameRowIdCannotBeSubmitted() async {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, old) = makeModel(link: link, clock: clock)
        var replacement = old
        replacement.thread?.thread = "different-session"
        var snapshot = Snapshot()
        snapshot.needs = [replacement]
        model.setSampleBoard(snapshot)
        await model.submitAnswer(old, ["q1": .one("Publish")])
        #expect(model.answerNotice == "This question changed. Nothing was sent.")
        #expect(await link.calls == 0)
    }

    @Test func aLatestOffSelectionIsSentEvenWhenTheFirstSaveIsStillRunning() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        var settings = BoardSettings()
        settings.autoSummaries = true
        model.saveLatestSettings(settings)
        await waitUntil { await link.choices == [true] }
        settings.autoSummaries = false
        model.saveLatestSettings(settings)
        await link.reply(1, hub: "")
        await waitUntil { await link.choices == [true, false] }
        await link.reply(2, hub: "")
        await waitUntil { !model.board.settings.autoSummaries }
        #expect(model.settingsProblem == nil)
    }

    @Test func failedSettingsSaveReportsTheErrorAndReadsTheBoard() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        var changed = BoardSettings()
        changed.autoSummaries = true
        model.saveLatestSettings(changed)
        await waitUntil { await link.choices == [true] }
        await link.refuse(1)
        await waitUntil { await link.started == 2 }
        await link.reply(2, hub: "Fixture")
        await waitUntil { model.settingsProblem != nil }
        #expect(model.settingsProblem == "Settings were refused")
        #expect(!model.board.settings.autoSummaries)
    }

    private func makeNeed(request: String, options: [Question.Option], multiSelect: Bool? = nil) -> Need {
        Need(
            id: "need-catalog", kind: "question", title: "Publish winter page?", detail: "",
            project: "catalog", thread: ThreadRef(environment: "studio", thread: "t1"),
            questions: [Question(id: "q1", header: nil, question: "Publish the winter page now, or wait for the photos?", options: options, multiSelect: multiSelect, allowCustomAnswer: true)],
            request: request
        )
    }

    private func makeModel(link: AnswerFixtureLink, clock: FakeClock) -> (BoardModel, Need) {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        model.wait = { duration in try await clock.sleep(duration) }
        let need = makeNeed(request: "req-1", options: [Question.Option(label: "Publish"), Question.Option(label: "Wait")])
        var snap = Snapshot()
        snap.needs = [need]
        model.setSampleBoard(snap)
        return (model, need)
    }

    private func waitUntil(_ condition: @escaping () async -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for the condition")
    }
}

private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, any Error>] = []
    private var requested: [Duration] = []
    var durations: [Duration] { lock.withLock { requested } }
    private var hasWaiters: Bool { lock.withLock { !waiters.isEmpty } }

    func sleep(_ duration: Duration) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                requested.append(duration)
                waiters.append(cont)
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let pending = waiters
            waiters.removeAll()
            lock.unlock()
            for w in pending { w.resume(throwing: CancellationError()) }
        }
    }

    func waitUntilSleeping() async {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            if hasWaiters { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("The test clock was never asked to wait")
    }

    func fireAll() {
        lock.lock()
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for w in pending { w.resume() }
    }
}

private actor OvertakenLink: BoardLink {
    private(set) var started = 0
    private(set) var choices: [Bool] = []
    private var replies: [Int: CheckedContinuation<Data, any Error>] = [:]

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/settings", let body { choices.append(try JSONDecoder().decode(BoardSettings.self, from: body).autoSummaries) }
        started += 1
        let number = started
        return try await withCheckedThrowingContinuation { replies[number] = $0 }
    }

    func refuse(_ number: Int) {
        replies.removeValue(forKey: number)?.resume(throwing: BoardError(text: "Settings were refused", status: 400))
    }

    func reply(_ number: Int, hub: String) {
        replies.removeValue(forKey: number)?.resume(returning: Data("""
            {"version":1,"at":1,"hub":"\(hub)","projects":[]}
            """.utf8))
    }
}

private actor AnswerFixtureLink: BoardLink {
    struct Sent: Sendable { var request: String; var answer: String }
    var failError: (any Error)?
    var keepNeedInSnapshot: Bool
    var keptRequest: String = "req-1"
    var sendGate: FakeClock?
    private(set) var answers: [Sent] = []
    private(set) var calls = 0

    init(failError: (any Error)? = nil, keepNeedInSnapshot: Bool = false, sendGate: FakeClock? = nil) {
        self.failError = failError
        self.keepNeedInSnapshot = keepNeedInSnapshot
        self.sendGate = sendGate
    }

    func setKeepNeed(_ keep: Bool, request: String = "req-1") {
        keepNeedInSnapshot = keep
        keptRequest = request
    }

    func setError(_ error: (any Error)?) { failError = error }

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/snapshot" {
            if keepNeedInSnapshot {
                let json = """
                {"version":1,"at":1,"projects":[],"needs":[{"id":"need-catalog","kind":"question","title":"Publish?","detail":"","project":"catalog","thread":{"environment":"studio","thread":"t1"},"request":"\(keptRequest)","questions":[{"id":"q1","question":"Publish?","options":[{"label":"Publish"},{"label":"Wait"}]}]}]}
                """
                return Data(json.utf8)
            }
            return Data(#"{"version":1,"at":1,"projects":[]}"#.utf8)
        }
        if path == "/v1/answer" {
            calls += 1
            if let sendGate { try await sendGate.sleep(.seconds(1)) }
            if let failError { throw failError }
            let obj = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
            let req = obj?["request"] as? String ?? ""
            let map = obj?["answers"] as? [String: String] ?? [:]
            answers.append(Sent(request: req, answer: map.values.first ?? ""))
            return Data(#"{"ok":true}"#.utf8)
        }
        return Data("{}".utf8)
    }
}
