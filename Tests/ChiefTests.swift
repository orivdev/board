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
