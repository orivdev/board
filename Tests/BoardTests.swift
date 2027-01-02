import Foundation
@testable import OrivBoard
import SwiftUI
#if os(macOS)
import AppKit
#endif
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
        clock.fireAll()
        // The timer returned, but its MainActor task has yet to dispatch the answer.
        model.undoQuickAnswer(need.identity)
        #expect(model.pendingAnswers[need.identity] == nil)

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

        // The stale snapshot returned req-1; another tap is still ignored.
        #expect(model.board.needs.isEmpty)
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

    @Test func answerAgainOnlyClearsTheMarkUntilTheOwnerSends() async throws {
        let link = AnswerFixtureLink(failError: URLError(.networkConnectionLost))
        let (model, need) = makeModel(link: link, clock: FakeClock())
        await model.submitAnswer(need, ["q1": .one("Publish")])
        #expect(model.isUncertainAnswer(need))

        await link.setError(nil)
        model.answerAgain(need)
        #expect(!model.isUncertainAnswer(need))
        #expect(await link.calls == 1)
        await model.submitAnswer(need, ["q1": .one("Wait")])
        #expect(await link.calls == 2)
        #expect(await link.answers.first?.answer == "Wait")
    }

    @Test func aPreDispatchRefusalKeepsTheAnswerAvailable() async {
        let link = AnswerFixtureLink(failError: BoardError(text: "Sign in to iCloud in Settings first", outcome: .refused))
        let (model, need) = makeModel(link: link, clock: FakeClock())
        await model.submitAnswer(need, ["q1": .one("Publish")])
        #expect(!model.isUncertainAnswer(need))
        #expect(model.answerProblems[need.identity] == "Sign in to iCloud in Settings first")
        #expect(model.visibleNeeds.first?.identity == need.identity)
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
            await model.finishPendingAnswers()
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

    // When iOS ends the background time early, queued answers go at once, once.
    @Test func quickAnswerBackgroundTimeRunningOutSendsQueuedImmediatelyOnce() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        model.sendPendingAnswersNow()
        await model.finishPendingAnswers()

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

    @Test func onlyAFreshSnapshotCanClearAnUncertainAnswerOnDisk() async throws {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let need = makeNeed(request: "req-1", options: [Question.Option(label: "Publish"), Question.Option(label: "Wait")])
        var snapshot = Snapshot()
        snapshot.needs = [need]
        model.setSampleBoard(snapshot)

        let sent = Task { await model.submitAnswer(need, ["q1": .one("Publish")]) }
        await waitUntil { await link.started == 1 }
        let older = Task { await model.refresh() }
        await waitUntil { await link.started == 2 }
        await link.fail(1, BoardError(text: "The Board did not answer", outcome: .unclear))
        await sent.value
        await link.reply(2, hub: "")
        await older.value
        #expect(model.isUncertainAnswer(need))
        #expect(BoardModel(testLink: link, address: "fixture", storage: storage).isUncertainAnswer(need))

        let starting = Task { await model.refresh() }
        await waitUntil { await link.started == 3 }
        await link.reply(3, data: Data(#"{"at":0,"needs":[]}"#.utf8))
        await starting.value
        #expect(model.visibleNeeds.first?.identity == need.identity)
        #expect(BoardModel(testLink: link, address: "fixture", storage: storage).isUncertainAnswer(need))

        let newer = Task { await model.refresh() }
        await waitUntil { await link.started == 4 }
        await link.reply(4, hub: "")
        await newer.value
        #expect(!model.isUncertainAnswer(need))
        #expect(!BoardModel(testLink: link, address: "fixture", storage: storage).isUncertainAnswer(need))
    }

    @Test func acknowledgedAnswerLeavesTheCachedSnapshotEvenWhenRefreshFails() async throws {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let need = makeNeed(request: "req-1", options: [Question.Option(label: "Publish"), Question.Option(label: "Wait")])
        let fixture = try JSONSerialization.data(withJSONObject: ["at": 1, "needs": JSONSerialization.jsonObject(with: JSONEncoder().encode([need]))])
        let refresh = Task { await model.refresh() }
        await waitUntil { await link.started == 1 }
        await link.reply(1, data: fixture)
        await refresh.value

        let sent = Task { await model.submitAnswer(need, ["q1": .one("Publish")]) }
        await waitUntil { await link.started == 2 }
        await link.reply(2, data: Data(#"{"ok":true}"#.utf8))
        await waitUntil { await link.started == 3 }
        await link.fail(3, BoardError(text: "The Board did not answer"))
        await sent.value

        let saved = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: storage.appending(path: "board.json")))
        #expect(saved.needs.isEmpty)
        #expect(!BoardModel(testLink: link, address: "fixture", storage: storage).isUncertainAnswer(need))
    }

    @Test func librarySaveThatFinishesAfterDisconnectLeavesTheLibraryEmpty() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let library = Library(decisions: [Decision(id: "fixture", title: "Private note", text: "Keep", on: true)])
        let save = Task { try await model.save(library) }
        await waitUntil { await link.started == 1 }
        model.disconnect()
        await link.reply(1, hub: "")
        _ = await save.result
        #expect(model.board.library.decisions.isEmpty)
    }

    @Test func noteDateUsesTheSameDayAtMidnightInIndia() throws {
        let timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let date = ChiefNoteDate(timeZone: timeZone)
        let selected = try #require(ISO8601DateFormatter().date(from: "2026-12-27T19:00:00Z"))
        #expect(date.encode(selected) == "2026-12-28")
        let decoded = try #require(date.parse("2026-12-28"))
        #expect(date.calendar.component(.day, from: decoded) == 28)
        #expect(date.encode(decoded) == "2026-12-28")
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
        model.saveLatestSettings(.autoSummaries(true))
        await waitUntil { await link.choices == [true] }
        #expect(model.displayedSettings.autoSummaries)
        model.saveLatestSettings(.autoSummaries(false))
        #expect(!model.displayedSettings.autoSummaries)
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
        model.settingsVisible = true
        model.saveLatestSettings(.autoSummaries(true))
        await waitUntil { await link.choices == [true] }
        await link.refuse(1)
        await waitUntil { await link.started == 2 }
        await link.reply(2, hub: "Fixture")
        await waitUntil { model.settingsProblem != nil }
        #expect(model.settingsProblem == "Settings were refused")
        #expect(model.notice == nil)
        #expect(!model.displayedSettings.autoSummaries)
    }

    @Test func settingsPatchSendsOnlyItsFieldAndSurfacesA404AfterClosing() async throws {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        var board = Snapshot()
        board.settings.autoSummaries = true
        model.setSampleBoard(board)
        model.settingsVisible = true
        model.saveLatestSettings(.summaryAgent("codex"))
        await waitUntil { await link.started == 1 }
        let requests = await link.settingsRequests
        let patch = try #require(requests.first)
        #expect(patch.method == "PATCH")
        #expect(try JSONDecoder().decode([String: String].self, from: patch.body) == ["summaryAgent": "codex"])
        model.settingsVisible = false
        await link.fail(1, BoardError(text: "Not found", status: 404))
        await waitUntil { await link.started == 2 }
        #expect(model.notice == "Update the Board first.")
        #expect(model.settingsProblem == nil)
        #expect(await link.settingsRequests.count == 1)
        await link.reply(2, hub: "Fixture")
    }

    @Test func confirmedChiefWriteWaitsForAPostWriteSnapshot() async throws {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let off = Data(#"{"at":1,"chief":{"on":false}}"#.utf8)
        model.setSampleBoard(try JSONDecoder().decode(Snapshot.self, from: off))
        let changed = Task { try await model.setChiefEnabled(true) }
        await waitUntil { await link.started == 1 }
        let stale = Task { await model.refresh() }
        await waitUntil { await link.started == 2 }
        await link.reply(1, data: Data(#"{"ok":true,"outcome":"done"}"#.utf8))
        await waitUntil { await link.started == 3 }
        #expect(model.chiefSwitchUnconfirmed)
        await link.reply(2, data: off)
        await stale.value
        await link.fail(3, BoardError(text: "No snapshot"))
        try await changed.value
        #expect(!model.chiefEnabled)
        #expect(model.chiefSwitchUnconfirmed)
        let refresh = Task { await model.refresh() }
        await waitUntil { await link.started == 4 }
        await link.reply(4, data: Data(#"{"at":2,"chief":{"on":true}}"#.utf8))
        await refresh.value
        #expect(model.chiefEnabled)
        #expect(!model.chiefSwitchUnconfirmed)
    }

    @Test(arguments: [BoardError.questionAnswered, "The session is closed"])
    func aQuestionRefusalSurvivesTheRow(_ message: String) async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let need = makeNeed(request: "req-1", options: [Question.Option(label: "Publish"), Question.Option(label: "Wait")])
        var snapshot = Snapshot()
        snapshot.needs = [need]
        model.setSampleBoard(snapshot)
        let send = Task { await model.submitAnswer(need, ["q1": .one("Wait")]) }
        await waitUntil { await link.started == 1 }
        if message != BoardError.questionAnswered { model.setSampleBoard(Snapshot()) }
        await link.fail(1, BoardError(text: message, status: 400, outcome: .refused))
        await send.value
        #expect(model.answerNotice == message)
        #expect(model.answerProblems.isEmpty)
    }

    @Test func handingOverATaskAgainAfterAnUnclearSendKeepsItsNumber() async throws {
        let link = ChatFixtureLink(failures: [BoardError(text: "The Mac that passes messages on didn't answer in time.", status: BoardError.unclearStatus)])
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let project = try JSONDecoder().decode(Project.self, from: Data(#"{"id":"catalog","name":"Catalog","repo":"","places":[],"state":"idle","now":"","updatedAt":0,"sessions":[],"pulls":[],"summary":null,"design":null,"stack":[],"hasChat":true,"doing":"","tasks":[],"shipped":[],"spans":[]}"#.utf8))
        let item = WorkItem(id: "w1", title: "Ship the winter page", note: "", state: "next", at: 0, you: false, mine: true)
        model.handOver(item, in: project)
        await waitUntil { await link.chats.count == 1 && model.notice != nil }
        model.handOver(item, in: project)
        await waitUntil { await link.chats.count == 2 }
        let chats = await link.chats
        #expect(chats[0].request == chats[1].request)
        #expect(chats[0].text == chats[1].text)
    }

    @Test func oneQuestionInAnUnexpectedFormLeavesTheOthers() async throws {
        let good = #"{"id":"need-catalog","kind":"question","title":"Publish?","detail":"","project":"catalog","thread":{"environment":"studio","thread":"t1"},"request":"req-1","questions":[{"id":"q1","question":"Publish the winter page now, or wait for the photos?","options":[{"label":"Publish"},{"label":"Wait"}],"allowCustomAnswer":true}]}"#
        let odd = #"{"id":"need-shop","kind":"question","title":"Which size?","detail":"","project":"shop","thread":{"environment":"studio","thread":"t2"},"request":"req-2","questions":[{"id":"q1","question":7}]}"#
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"version":1,"at":1,"projects":[],"needs":[\#(good),\#(odd)]}"#.utf8))
        #expect(snapshot.needs.count == 2)
        #expect(snapshot.needs.first?.quickQuestion != nil)
        let skipped = try #require(snapshot.needs.last)
        #expect(skipped.questions.isEmpty)
        #expect(skipped.project == "shop")
        #expect(skipped.thread == ThreadRef(environment: "studio", thread: "t2"))
        #expect(!skipped.detail.isEmpty)

        let clock = FakeClock()
        let link = AnswerFixtureLink(snapshot: #"{"version":1,"at":1,"projects":[],"needs":[\#(good),\#(odd)]}"#)
        let (model, need) = makeModel(link: link, clock: clock)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        await model.refresh()
        #expect(model.pendingAnswers[need.identity] != nil)
        #expect(model.answerNotice == nil)
        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && !model.hasActiveAnswers }
        #expect(await link.answers.first?.answer == "Publish")
    }

    @Test func leavingTheAppKeepsTheRestOfTheUndoTime() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        let leaving = Task { await model.finishPendingAnswers() }
        for _ in 0..<20 { await Task.yield() }
        #expect(await link.answers.isEmpty)
        #expect(model.pendingAnswers[need.identity]?.sending == false)
        clock.fireAll()
        await leaving.value
        #expect(await link.answers.count == 1)
    }

    @Test func undoStillWorksAfterLeavingTheApp() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        let leaving = Task { await model.finishPendingAnswers() }
        for _ in 0..<20 { await Task.yield() }
        model.undoQuickAnswer(need.identity)
        await leaving.value
        clock.fireAll()
        for _ in 0..<20 { await Task.yield() }
        #expect(await link.answers.isEmpty)
    }

    #if os(macOS)
    @Test func quittingTheMacSendsAQueuedAnswerFirst() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        let delegate = AppDelegate()
        delegate.model = model
        let quit = Replies()
        delegate.replyToQuit = { quit.values.append($0) }
        let reply = (delegate as NSApplicationDelegate).applicationShouldTerminate?(NSApplication.shared)
        #expect(reply == .terminateLater)
        await waitUntil { quit.values == [true] }
        #expect(await link.answers.map(\.answer) == ["Publish"])
        #expect(!model.hasActiveAnswers)
        #expect((delegate as NSApplicationDelegate).applicationShouldTerminate?(NSApplication.shared) == .terminateNow)
    }

    @Test func quittingWaitsOnlyALittleForASlowAnswer() async throws {
        let clock = FakeClock()
        let sendGate = FakeClock()
        let link = AnswerFixtureLink(sendGate: sendGate)
        let (model, need) = makeModel(link: link, clock: clock)
        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        let delegate = AppDelegate()
        delegate.model = model
        let quit = Replies()
        delegate.replyToQuit = { quit.values.append($0) }
        #expect((delegate as NSApplicationDelegate).applicationShouldTerminate?(NSApplication.shared) == .terminateLater)
        await sendGate.waitUntilSleeping()
        await clock.waitUntilSleeping()
        #expect(clock.durations.last == .seconds(10))
        #expect(quit.values.isEmpty)
        clock.fireAll()
        await waitUntil { quit.values == [true] }
        // It may be on its way: the mark that says so is already saved.
        #expect(BoardModel(testLink: link, address: "fixture", storage: model.storageForTests).isUncertainAnswer(need))
        sendGate.fireAll()
    }
    #endif

    @Test func sendingTheSameWordsAfterAnUnclearSendKeepsTheNumber() async throws {
        let unclear = BoardError(text: "The Board isn't answering")
        let link = ChatFixtureLink(failures: [unclear, unclear])
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        await #expect(throws: BoardError.self) { try await model.sendChat(.board("main"), "deploy it") }
        #expect(model.unclearSends[.board("main")]?.text == "deploy it")
        await #expect(throws: BoardError.self) { try await model.sendChat(.board("main"), "deploy it") }
        try await model.sendChat(.board("main"), "deploy it")
        // Another chat, or changed words, is a new message.
        try await model.sendChat(.board("catalog"), "deploy it")
        try await model.sendChat(.board("main"), "deploy it")
        var chats = await link.chats
        #expect(chats.count == 5)
        #expect(Set(chats[0...2].map(\.request)).count == 1)
        #expect(Set(chats.map(\.request)).count == 3)
        #expect(model.unclearSends.isEmpty)

        // A clear refusal releases the number; words put back and sent again are a new try.
        await link.fail(next: [unclear, BoardError(text: "The message is empty", status: 400)])
        await #expect(throws: BoardError.self) { try await model.sendChat(.board("main"), "ship") }
        await #expect(throws: BoardError.self) { try await model.sendChat(.board("main"), "ship now") }
        #expect(model.unclearSends[.board("main")]?.text == "ship")
        try await model.sendChat(.board("main"), "ship")
        // Once the chat shows it, the same words again are a new message.
        model.settleUnclearSend(.board("main"))
        try await model.sendChat(.board("main"), "ship")
        chats = await link.chats
        #expect(chats[5].request != chats[6].request)
        #expect(chats[5].request == chats[7].request)
        #expect(chats[8].request != chats[7].request)
        #expect(!BoardModel.mayHaveArrived(BoardError(text: "You're offline", outcome: .refused)))
        #expect(BoardModel.mayHaveArrived(BoardError(text: "Late", status: BoardError.unclearStatus)))
    }

    @Test func anOlderPictureNeverSaysNothingNeedsYou() {
        #expect(TodayView.heading(asks: 0, chiefWaiting: false, upToDate: true, failing: false) == "Nothing needs you")
        #expect(TodayView.heading(asks: 0, chiefWaiting: false, upToDate: false, failing: false) == "Checking…")
        #expect(TodayView.heading(asks: 0, chiefWaiting: true, upToDate: false, failing: true) == "Can't check right now")
        #expect(TodayView.heading(asks: 2, chiefWaiting: false, upToDate: false, failing: true) == "Two things need you")
        let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        let earlier = now.addingTimeInterval(-3600)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let time = Look.clock(earlier)
        #expect(TodayView.lede(asks: 0, upToDate: true, at: earlier.timeIntervalSince1970 * 1000, now: now) == "Your agents are working quietly.")
        #expect(TodayView.lede(asks: 0, upToDate: false, at: earlier.timeIntervalSince1970 * 1000, now: now) == "As of \(time), nothing needed you.")
        #expect(TodayView.lede(asks: 1, upToDate: false, at: earlier.timeIntervalSince1970 * 1000, now: now) == "As of \(time).")
        #expect(Look.when(yesterday, now: now) == "\(Look.clock(yesterday)) yesterday")
        let older = Calendar.current.date(byAdding: .day, value: -5, to: now)!
        #expect(Look.when(older, now: now).hasPrefix("\(Look.clock(older)), "))
    }

    @Test func thePictureIsCurrentOnlyAfterARefreshThatWorked() async {
        let link = OvertakenLink()
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        #expect(!model.upToDate)
        let first = Task { await model.refresh() }
        await waitUntil { await link.started == 1 }
        await link.reply(1, hub: "Fixture")
        await first.value
        #expect(model.upToDate)
        let second = Task { await model.refresh() }
        await waitUntil { await link.started == 2 }
        await link.fail(2, BoardError(text: "You're offline", outcome: .refused))
        await second.value
        #expect(!model.upToDate)
        #expect(model.problem == "You're offline")
        // The Board answers, but it can't read one of the machines: a question may be missing.
        let third = Task { await model.refresh() }
        await waitUntil { await link.started == 3 }
        await link.reply(3, data: Data(#"{"version":1,"at":1,"problem":"Studio is not answering. Showing what it last said.","projects":[]}"#.utf8))
        await third.value
        #expect(!model.upToDate)
        #expect(model.problem?.hasPrefix("Studio") == true)
    }

    @Test func iCloudRepliesAreLookedForLessOftenButQuicklyAtFirst() {
        #expect(Cloud.replyPause(after: 0) <= .milliseconds(500))
        #expect(Cloud.replyPause(after: 1) > Cloud.replyPause(after: 0))
        #expect(Cloud.replyPause(after: 40) == .seconds(4))
        #expect(Cloud.replyPause(after: 0, retryAfter: 12) == .seconds(12))
        var waited = Duration.zero, lookups = 0
        while waited < .seconds(Cloud.patience) { waited += Cloud.replyPause(after: lookups); lookups += 1 }
        // A fixed 0.9 s beat made 50 lookups in the same time.
        #expect(lookups <= 16)
        #expect(Cloud.replyPause(after: 0) + Cloud.replyPause(after: 1) + Cloud.replyPause(after: 2) < .seconds(3))
        #expect(ChatScreen.pause(busy: true, cloud: true) > ChatScreen.pause(busy: true, cloud: false))
        #expect(ChatScreen.pause(busy: false, cloud: true) > ChatScreen.pause(busy: false, cloud: false))
    }

    #if os(macOS)
    @Test func theSendArrowStandsOutInLightAndDark() {
        for dark in [false, true] {
            for surface in [Look.surface, Look.canvas, Look.inset] {
                #expect(contrast(ChatScreen.sendColor, surface, dark: dark) >= 4.5)
            }
        }
    }

    private func contrast(_ a: Color, _ b: Color, dark: Bool) -> Double {
        var ratio = 0.0
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            func linear(_ part: CGFloat) -> Double {
                let value = Double(part)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            func light(_ color: Color) -> Double {
                let c = NSColor(color).usingColorSpace(.sRGB)!
                let red = 0.2126 * linear(c.redComponent), green = 0.7152 * linear(c.greenComponent)
                return red + green + 0.0722 * linear(c.blueComponent)
            }
            let (x, y) = (light(a), light(b))
            ratio = (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }
        return ratio
    }
    #endif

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
    private(set) var settingsRequests: [(method: String, body: Data)] = []
    private var replies: [Int: CheckedContinuation<Data, any Error>] = [:]

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/settings", let body {
            settingsRequests.append((method, body))
            if let choice = try? JSONDecoder().decode([String: Bool].self, from: body)["autoSummaries"] { choices.append(choice) }
        }
        started += 1
        let number = started
        return try await withCheckedThrowingContinuation { replies[number] = $0 }
    }

    func refuse(_ number: Int) {
        fail(number, BoardError(text: "Settings were refused", status: 400))
    }

    func fail(_ number: Int, _ error: BoardError) {
        replies.removeValue(forKey: number)?.resume(throwing: error)
    }

    func reply(_ number: Int, data: Data) {
        replies.removeValue(forKey: number)?.resume(returning: data)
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
    var snapshot: String?
    private(set) var answers: [Sent] = []
    private(set) var calls = 0

    init(failError: (any Error)? = nil, keepNeedInSnapshot: Bool = false, sendGate: FakeClock? = nil, snapshot: String? = nil) {
        self.failError = failError
        self.keepNeedInSnapshot = keepNeedInSnapshot
        self.sendGate = sendGate
        self.snapshot = snapshot
    }

    func setKeepNeed(_ keep: Bool, request: String = "req-1") {
        keepNeedInSnapshot = keep
        keptRequest = request
    }

    func setError(_ error: (any Error)?) { failError = error }

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/snapshot" {
            if let snapshot { return Data(snapshot.utf8) }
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

@MainActor private final class Replies { var values: [Bool] = [] }

private actor ChatFixtureLink: BoardLink {
    struct Chat: Sendable { var request: String; var text: String }
    private var failures: [any Error]
    private(set) var chats: [Chat] = []

    init(failures: [any Error] = []) { self.failures = failures }

    func fail(next errors: [any Error]) { failures = errors }

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if method == "POST", path == "/v1/chat" || path == "/v1/thread" {
            let fields = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
            chats.append(Chat(request: fields?["request"] as? String ?? "", text: fields?["text"] as? String ?? ""))
            if !failures.isEmpty { throw failures.removeFirst() }
            return Data(#"{"ok":true}"#.utf8)
        }
        if path == "/v1/snapshot" { return Data(#"{"version":1,"at":1,"projects":[]}"#.utf8) }
        return Data("{}".utf8)
    }
}
