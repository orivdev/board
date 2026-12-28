#if DEBUG && os(macOS)
import SwiftUI

/// Neutral examples for reviewing real SwiftUI layouts with the debug picture command.
enum ChiefPictures {
    static func snapshot(_ state: String = "watching") -> Snapshot {
        let now = Date.now.timeIntervalSince1970 * 1000
        var board = Snapshot()
        board.at = now
        board.hub = "Studio Mac"
        let names = ["Catalog", "Field Guide", "Studio Notes", "Atlas", "Garden", "Workshop", "Inventory", "Reading Room", "Calendar", "Notebook", "Trail Maps", "Reading view for long reference pages"]
        board.projects = names.enumerated().map { i, name in
            Project(id: "sample/\(i)", name: name, repo: "", places: [], state: i == 0 ? "running" : "idle",
                now: "Preview is ready to read", updatedAt: now, sessions: i == 0 ? [catalogSession] : [],
                pulls: [], summary: nil, design: nil, stack: [], hasChat: i == 0, doing: "", tasks: [], shipped: [], spans: [])
        }
        guard state != "older" else { return board }
        let sample: [String: Any] = [
            "on": state != "off", "state": state == "failed" ? "resting" : state,
            "whoPays": state == "credits" ? "key" : "plan", "runsToday": state == "limited" ? 20 : 3, "dailyRuns": 20,
            "dollarsToday": state == "limited" ? 2.0 : 0.18, "dailyDollars": 2.0, "dollarsThisMonth": 1.26, "runsThisMonth": 24,
            "nextWake": now + 150_000, "sites": [
                ["project": "sample/0", "url": "https://example.org/catalog", "about": "A public guide to the catalog.", "state": "up"],
                ["project": "sample/1", "url": "https://example.org/guide", "about": "A short field guide.", "state": "down"]
            ],
            "lastProblem": state == "failed" ? "Claude could not finish the brief. The Chief will try again after a short wait." : "",
            "brief": ["off", "working", "failed", "new"].contains(state) ? NSNull() : [
                "at": now - 5_400_000,
                "headline": statement("The Catalog preview is ready for your review."),
                "needs": [statement("Check that the category names match the guide."), statement("Choose which version of the landing page to share.")],
                "moved": [statement("The Field Guide has a clearer introduction.")],
                "risk": statement("The printed guide will miss its deadline if the page is still undecided."),
            ] as [String: Any],
            "suggestions": state == "empty" ? [] : [
                suggestion("waiting", title: "Ask for a final copy check before you share the catalog"),
                suggestion("mayHaveBeenSent", title: "Ask which headings changed"),
                ["id": "idea", "kind": "idea", "title": "Compare the two versions of the field guide and add any last corrections before sharing",
                 "text": "Read both versions and mark differences.", "reason": "The preview has an updated introduction.",
                 "project": "sample/1", "status": "waiting"],
            ],
            "notesToCheck": state == "empty" ? [] : [
                ["id": "lesson", "scope": "lessons", "kind": "lesson", "repeatsEntry": "learned",
                 "text": "Compare the preview with the printed guide before sharing.",
                 "from": "history: Codex 2026-02-03",
                 "evidence": [["id": "[m1]", "text": "Compare the preview with the printed guide first."]]],
                ["id": "pref", "scope": "you", "kind": "preference", "text": "Use short section titles."],
            ],
            "recentAsks": [["at": now - 250_000, "question": "What moved this morning?", "headline": statement("The Catalog preview became available.")]],
            "learning": ["status": "running", "finishedParts": 1, "parts": 4, "dollars": 0.07]
        ]
        board.chief = decode(ChiefSnapshot.self, sample)
        return board
    }

    static var catalogSession: Session {
        Session(at: ThreadRef(environment: "studio", thread: "catalog-review"), machine: "Studio Mac",
                title: "Review the Catalog preview", state: "idle", agent: "claudeAgent", model: "sonnet",
                updatedAt: 0, helpers: 0, last: "", waitingOn: "", doing: "", about: "")
    }

    static var settings: ChiefConfiguration {
        decode(ChiefConfiguration.self, ["on": true, "sites": [
            ["project": "sample/0", "url": "https://example.org/catalog", "about": "A public guide to the catalog."],
            ["project": "sample/1", "url": "https://example.org/guide", "about": "A short field guide."]
        ]]) ?? ChiefConfiguration()
    }

    static var brain: ChiefBrain? {
        decode(ChiefBrain.self, ["entries": [
            ["id": "short", "scope": "you", "text": "Use short headings in guides.", "kind": "preference", "from": "your edit in the Board"],
            ["id": "copy", "scope": "you", "text": "Check the labels on the preview before sending the final link.", "kind": "lesson", "repeats": 2, "from": "a note you kept"]
        ]])
    }

    static var history: ChiefHistory? {
        decode(ChiefHistory.self, ["folders": [
            ["id": "catalog", "folder": "/Projects/Catalog", "source": "codex", "files": 4, "messages": 122, "first": "2026-02-02", "last": "2026-02-11"],
            ["id": "guide", "folder": "/Projects/Field Guide", "source": "claude", "files": 2, "messages": 45, "first": "2026-02-03", "last": "2026-02-10"]
        ]])
    }

    static var estimate: ChiefEstimate? {
        decode(ChiefEstimate.self, ["estimateId": "sample", "messages": 167, "parts": 4, "estimateDollars": 0.31, "capDollars": 2.4])
    }

    private static func statement(_ text: String) -> [String: Any] {
        ["text": text, "evidence": [["id": "[m1]", "text": "The category names are ready for a copy check."]]]
    }

    private static func suggestion(_ status: String, title: String) -> [String: Any] {
        ["id": status, "kind": "message", "title": title, "project": "sample/0", "status": status,
         "reason": "The web and print versions should use the same wording.",
         "text": "Please check the category names in the preview against the printed guide, and tell me if you find a difference.",
         "session": ["environment": "studio", "thread": "catalog-review"]]
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: [String: Any]) -> T? {
        guard let bytes = try? JSONSerialization.data(withJSONObject: data) else { return nil }
        return try? JSONDecoder().decode(type, from: bytes)
    }
}
#endif
