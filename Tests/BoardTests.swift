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
}
