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

        // > 18 chars
        let tooLong = makeNeed(request: "r1", options: [Question.Option(label: "Publish right away!"), Question.Option(label: "Wait")])
        #expect(tooLong.quickQuestion == nil)

        // With description
        let described = makeNeed(request: "r1", options: [Question.Option(label: "Publish", description: "Goes live now"), Question.Option(label: "Wait")])
        #expect(described.quickQuestion == nil)

        // 3 options
        let three = makeNeed(request: "r1", options: [Question.Option(label: "One"), Question.Option(label: "Two"), Question.Option(label: "Three")])
        #expect(three.quickQuestion == nil)

        // Multi-select
        let multi = makeNeed(request: "r1", options: twoShort, multiSelect: true)
        #expect(multi.quickQuestion == nil)

        // Two questions
        var twoQuestions = eligible
        twoQuestions.questions.append(eligible.questions[0])
        #expect(twoQuestions.quickQuestion == nil)

        // Non-question kind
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
        #expect(model.pendingAnswers[need.id]?.label == "Publish")
        #expect(await link.answers.isEmpty)

        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && model.pendingAnswers.isEmpty }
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
        model.undoQuickAnswer(need.id)
        #expect(model.pendingAnswers[need.id] == nil)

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
        #expect(model.pendingAnswers[need.id]?.label == "Publish")

        clock.fireAll()
        await waitUntil { await link.answers.count == 1 && model.pendingAnswers.isEmpty }
        let sent = await link.answers
        #expect(sent.count == 1)
        #expect(sent[0].answer == "Publish")
    }

    @Test func quickAnswerStopsWhenQuestionReplacedOrGone() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()

        // Replace with a different request before 5s
        var updated = Snapshot()
        updated.needs = [makeNeed(request: "req-2", options: need.questions[0].options!)]
        model.setSampleBoard(updated)
        #expect(model.pendingAnswers[need.id] == nil)
        #expect(model.answerProblems[need.id] != nil)

        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.isEmpty)

        // Now queue on req-2, remove question completely before firing
        let second = updated.needs[0]
        model.queueQuickAnswer(second, option: second.questions[0].options![0])
        await clock.waitUntilSleeping()
        model.setSampleBoard(Snapshot())
        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.isEmpty)
    }

    @Test func quickAnswerFailureBringsQuestionBackWithError() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink(failWith: "The Board isn't answering")
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        clock.fireAll()

        await waitUntil { model.pendingAnswers.isEmpty && model.answerProblems[need.id] != nil }
        #expect(model.answerProblems[need.id] == "The Board isn't answering")
        #expect(model.board.needs.contains { $0.id == need.id })
    }

    @Test func quickAnswerBackgroundFlushSendsImmediatelyOnce() async throws {
        let clock = FakeClock()
        let link = AnswerFixtureLink()
        let (model, need) = makeModel(link: link, clock: clock)

        model.queueQuickAnswer(need, option: need.questions[0].options![0])
        await clock.waitUntilSleeping()
        await model.flushPendingAnswersForBackground()

        let sent = await link.answers
        #expect(sent.count == 1)
        #expect(sent[0].answer == "Publish")
        #expect(model.pendingAnswers.isEmpty)

        clock.fireAll()
        await Task.yield()
        #expect(await link.answers.count == 1)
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
        for _ in 0..<200 {
            if await condition() { return }
            await Task.yield()
        }
    }
}

private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, any Error>] = []
    private var arrived: [CheckedContinuation<Void, Never>] = []

    func sleep(_ duration: Duration) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                waiters.append(cont)
                let notify = arrived
                arrived.removeAll()
                lock.unlock()
                for n in notify { n.resume() }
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
        await withCheckedContinuation { cont in
            lock.lock()
            if !waiters.isEmpty {
                lock.unlock()
                cont.resume()
            } else {
                arrived.append(cont)
                lock.unlock()
            }
        }
    }

    func fireAll() {
        lock.lock()
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for w in pending { w.resume() }
    }
}

private actor AnswerFixtureLink: BoardLink {
    struct Sent: Sendable { var request: String; var answer: String }
    var failWith: String?
    private(set) var answers: [Sent] = []

    init(failWith: String? = nil) { self.failWith = failWith }

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/snapshot" {
            return Data(#"{"version":1,"at":1,"projects":[]}"#.utf8)
        }
        if path == "/v1/answer" {
            if let failWith { throw BoardError(text: failWith) }
            let obj = try JSONSerialization.jsonObject(with: body ?? Data()) as? [String: Any]
            let req = obj?["request"] as? String ?? ""
            let map = obj?["answers"] as? [String: String] ?? [:]
            answers.append(Sent(request: req, answer: map.values.first ?? ""))
            return Data("{}".utf8)
        }
        return Data("{}".utf8)
    }
}
