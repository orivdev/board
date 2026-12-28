import AppKit
import Foundation
@testable import OrivBoard
import Testing

@MainActor struct ChiefTests {
    @Test func hostedTestsHaveNoWindowsAndCannotActivate() {
        #expect(MacLaunch.testing)
        #expect(NSApplication.shared.activationPolicy() == .prohibited)
        #expect(NSApplication.shared.windows.isEmpty)
    }

    @Test func olderHubsHaveNoChief() throws {
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"version":1,"hub":"Studio Mac","at":12,"projects":[]}"#.utf8))
        #expect(snapshot.chief == nil)
        #expect(snapshot.hub == "Studio Mac")
        #expect(!Spot.main(hasChief: snapshot.chief != nil).contains(.chief))
    }

    @Test func chiefDecodesMissingAndNewFieldsWithoutDroppingTheBoard() throws {
        let json = #"{"version":1,"hub":"Studio Mac","chief":{"on":true,"state":"new-state","notesToCheck":[{"id":"sample","text":"Keep it simple","future":true}],"runsToday":"unknown","brief":{"headline":{"text":"Ready to review"}},"recentAsks":[{"question":"What moved?"}],"newField":{"nested":5}}}"#
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8))
        let chief = try #require(snapshot.chief)
        #expect(chief.on)
        #expect(chief.state == "new-state")
        #expect(chief.brief?.headline?.text == "Ready to review")
        #expect(chief.brief?.headline?.evidence.isEmpty == true)
        #expect(chief.runsToday == 0)
        #expect(chief.notesToCheck.first?.text == "Keep it simple")
        #expect(chief.recentAsks.first?.question == "What moved?")
        #expect(snapshot.hub == "Studio Mac")
        #expect(Spot.main(hasChief: true).prefix(2) == [.today, .chief])
    }

    @Test func theClaudeKeyCannotUseTheCloudLink() async throws {
        let cloud = CloudLink(key: "test-device-pairing")
        await #expect(throws: BoardError.self) {
            try await BoardModel.sendClaudeKey("sk-ant-api03-made-up-fixture", through: cloud)
        }
        for path in ["/v1/chief/key", "/v1/chief/key?request=demo", "/v1/chief/%6bey"] {
            await #expect(throws: BoardError.self) {
                do {
                    _ = try await cloud.call("PUT", path, body: Data())
                } catch let error as BoardError {
                    #expect(error.text == "Use a direct Mac connection to change the Claude key")
                    throw error
                }
            }
        }
        #expect(throws: Never.self) { try ChiefKeyRoute.allowRelay("/v1/chief/note") }
    }
}

private actor ChiefFixtureLink: BoardLink {
    private var responses: [Int]
    private(set) var snapshots = 0
    private(set) var requests: [[String: String]] = []

    init(_ responses: [Int]) { self.responses = responses }

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/snapshot" {
            snapshots += 1
            return Data(#"{"version":1,"at":1,"projects":[]}"#.utf8)
        }
        requests.append(try JSONDecoder().decode([String: String].self, from: body ?? Data()))
        let status = responses.isEmpty ? 200 : responses.removeFirst()
        if status == 0 { throw BoardError(text: "You're offline", outcome: .refused) }
        if status != 200 {
            throw BoardError(text: status == 409 ? BoardError.changed : "Unclear", status: status,
                             outcome: status == 409 ? .refused : nil)
        }
        return Data(#"{"ok":true,"outcome":"done"}"#.utf8)
    }
}

private actor ChiefPendingLink: BoardLink {
    private(set) var pages: [String] = []

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if path == "/v1/snapshot" {
            return Data(#"{"version":1,"at":1,"projects":[],"chief":{"on":true,"revisionProtocol":1,"omittedCount":2}}"#.utf8)
        }
        pages.append(path)
        if path.hasSuffix("offset=0") {
            return Data(#"{"suggestions":[{"id":"waiting","revision":"first"}],"notesToCheck":[],"nextOffset":1}"#.utf8)
        }
        return Data(#"{"suggestions":[],"notesToCheck":[{"id":"note","revision":"second"}],"nextOffset":null}"#.utf8)
    }
}

extension ChiefTests {
    @Test func relayPreservesUnclearAndRefusedOutcomes() {
        let timeout = CloudRelay.relayStatus(for: BoardError(text: "No answer"))
        let refused = CloudRelay.relayStatus(for: BoardError(text: BoardError.changed, status: 409))
        #expect(timeout == 504)
        #expect(!BoardError.fromRelay(status: timeout, body: Data("No answer".utf8)).refused)
        #expect(refused == 409)
        #expect(BoardError.fromRelay(status: refused, body: Data(BoardError.changed.utf8)).refused)
    }

    @Test func retriesReuseTheRequestIdAfterRestartAndRefreshOnceAfterSuccess() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefFixtureLink([400, 504, 0, 200, 200])
        let beforeRestart = BoardModel(testLink: link, address: "fixture", storage: storage)
        await #expect(throws: BoardError.self) { try await beforeRestart.askChief("What moved?") }
        let stored = try String(contentsOf: storage.appending(path: "chief-requests.json"), encoding: .utf8)
        #expect(!stored.contains("What moved?"))
        #expect(await link.snapshots == 0)
        let reopened = BoardModel(testLink: link, address: "fixture", storage: storage)
        await #expect(throws: BoardError.self) { try await reopened.askChief("What moved?") }
        await #expect(throws: BoardError.self) { try await reopened.askChief("What moved?") }
        try await reopened.askChief("What moved?")
        #expect(await link.snapshots == 1)
        try await reopened.askChief("What moved?")
        #expect(await link.snapshots == 2)
        let ids = await link.requests.compactMap { $0["request"] }
        #expect(ids.count == 5)
        #expect(Set(ids.prefix(4)).count == 1)
        #expect(ids.first != ids.last)
    }

    @Test func keepAllSendsOnlyTheShownRevisionsAndRefreshesOnceOnAStaleNote() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefFixtureLink([200, 409])
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let notes = try JSONDecoder().decode([ChiefNote].self, from: Data(#"[{"id":"a","revision":"shown-a"},{"id":"b","revision":"shown-b"}]"#.utf8))
        await #expect(throws: BoardError.self) { try await model.keepChiefNotes(notes) }
        #expect(await link.snapshots == 1)
        #expect(await link.requests.compactMap { $0["revision"] } == ["shown-a", "shown-b"])
    }

    @Test func existingShortcutsKeepTheirNumbersAndChiefGetsSeven() {
        #expect(Spot.commands(hasChief: false) == [.today, .tasks, .chat, .projects, .library, .machines])
        #expect(Spot.commands(hasChief: true) == [.today, .tasks, .chat, .projects, .library, .machines, .chief])
        #expect(Spot.main(hasChief: true).prefix(2) == [.today, .chief])
    }

    @Test func explicitRefusalReleasesTheIdAndOlderBoardsAskForAnUpdate() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefFixtureLink([409, 200])
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        let note = try JSONDecoder().decode(ChiefNote.self, from: Data(#"{"id":"n"}"#.utf8))
        do {
            try await model.reviewChiefNote(.note("keep", shown: note))
            Issue.record("a missing revision was accepted")
        } catch let error as BoardError {
            #expect(error.text == BoardError.updateChief)
        }
        #expect(await link.requests.isEmpty)
        await #expect(throws: BoardError.self) { try await model.askChief("What moved?") }
        try await model.askChief("What moved?")
        let ids = await link.requests.compactMap { $0["request"] }
        #expect(ids.count == 2)
        #expect(ids[0] != ids[1])
    }

    @Test func theKeyDraftClearsBeforeSendingOrRemoving() {
        var field = "example-key-input"
        let sending = ChiefKeyRoute.takeInput(&field, removing: false)
        #expect(sending == "example-key-input")
        #expect(field.isEmpty)
        field = "another-example"
        #expect(ChiefKeyRoute.takeInput(&field, removing: true) == nil)
        #expect(field.isEmpty)
    }

    @Test func loadMoreReadsEveryPendingPageWithTheDisplayedRevisions() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefPendingLink()
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        await model.refresh()
        #expect(model.board.chief?.omittedCount == 2)
        try await model.loadChiefPending()
        #expect(model.chiefPending?.suggestions.map(\.revision) == ["first"])
        #expect(model.chiefPending?.notesToCheck.map(\.revision) == ["second"])
        #expect(await link.pages == ["/v1/chief/pending?offset=0", "/v1/chief/pending?offset=1"])
    }

    @Test func learningOfferBindsTheFoldersAndCapShownForConfirmation() throws {
        let estimate = try JSONDecoder().decode(ChiefEstimate.self, from: Data(
            #"{"estimateId":"one","messages":42,"estimateDollars":1.20,"capDollars":2.50}"#.utf8))
        let choice = ChiefLearningChoice(folders: ["studio", "catalog"], cap: 2.50)
        let offer = ChiefLearningOffer(choice: choice, names: ["/Work/Studio", "/Work/Catalog"], estimate: estimate)
        #expect(offer.choice.folders == ["catalog", "studio"])
        #expect(offer.choice != ChiefLearningChoice(folders: ["catalog"], cap: 2.50))
        #expect(offer.choice != ChiefLearningChoice(folders: ["studio", "catalog"], cap: 3))
        #expect(offer.names == ["/Work/Studio", "/Work/Catalog"])
        #expect(offer.summary.contains("42 messages"))
        #expect(offer.summary.contains("never more than"))
    }
}

private actor ChiefReviewLink: BoardLink {
    private(set) var paths: [String] = []

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        paths.append(path)
        switch path {
        case "/v1/snapshot": return Data(#"{"version":1,"at":1,"chief":{"on":true,"revisionProtocol":1}}"#.utf8)
        case "/v1/chief/history/scan": return Data(#"{"folders":[]}"#.utf8)
        case "/v1/chief/suggestion":
            return Data(#"{"status":"waiting","reason":"The suggested session is no longer available","outcome":"refused"}"#.utf8)
        default: throw BoardError(text: "Wrong route", status: 404)
        }
    }
}

extension ChiefTests {
    @Test func historyScanUsesTheHubRoute() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefReviewLink()
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        await model.refresh()
        let result = try await model.scanChiefHistory()
        #expect(result.folders.isEmpty)
        #expect(await link.paths == ["/v1/snapshot", "/v1/chief/history/scan"])
    }

    @Test func aWaitingSuggestionKeepsItsReasonAndHasNoSuccessConfirmation() async throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let link = ChiefReviewLink()
        let model = BoardModel(testLink: link, address: "fixture", storage: storage)
        await model.refresh()
        let suggestion = try JSONDecoder().decode(ChiefSuggestion.self, from: Data(#"{"id":"s","revision":"shown","kind":"message"}"#.utf8))
        let reply = try await model.decideChief("approve", shown: suggestion, text: "fixture draft")
        #expect(reply.reason == "The suggested session is no longer available")
        #expect(reply.confirmation(for: suggestion) == nil)
    }

    @Test func aChiefScheduleSaveCannotWriteTheSwitch() throws {
        var config = ChiefConfiguration()
        config.on = true
        config.dailyRuns = 1_000
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(config.schedule)) as? [String: Any]
        #expect(json?["on"] == nil)
        #expect(json?["dailyRuns"] as? Int == 1_000)
    }
}
