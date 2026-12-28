import CryptoKit
import Foundation

/// New hub fields can arrive independently across app and hub releases.
struct BoardFields {
    private struct Key: CodingKey {
        var stringValue: String
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.init(stringValue) }
        var intValue: Int? { nil }
        init?(intValue: Int) { return nil }
    }

    private let values: KeyedDecodingContainer<Key>
    init(_ decoder: any Decoder) throws { values = try decoder.container(keyedBy: Key.self) }

    func optional<T: Decodable>(_ name: String, as _: T.Type = T.self) -> T? {
        try? values.decode(T.self, forKey: Key(name))
    }

    func get<T: Decodable>(_ name: String, _ fallback: T) -> T { optional(name) ?? fallback }
}

enum ChiefOutcome: String, Decodable, Sendable {
    case refused, done, unclear
    var terminal: Bool { self == .refused || self == .done }
}

struct ChiefPending: Decodable, Sendable {
    var suggestions: [ChiefSuggestion]
    var notesToCheck: [ChiefNote]
    var nextOffset: Int?
}

struct ChiefSnapshot: Decodable, Sendable {
    var on: Bool
    var state: String
    var brief: ChiefBrief?
    var suggestions: [ChiefSuggestion]
    var notesToCheck: [ChiefNote]
    var sites: [ChiefSite]
    var runsToday: Int
    var dollarsToday: Double
    var dailyRuns: Int
    var dailyDollars: Double
    var dollarsThisMonth: Double
    var runsThisMonth: Int?
    var whoPays: String
    var lastProblem: String
    var nextWake: Double?
    var nextBrief: Double?
    var recentAsks: [ChiefAnswer]
    var learning: ChiefLearning?
    var omittedCount: Int
    var revisionProtocol: Int

    var waiting: Int { suggestions.count { $0.status == "waiting" } + notesToCheck.count }
    var payer: String { whoPays == "key" ? "Your Claude API key" : "Your Claude plan" }

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        on = f.get("on", false); state = f.get("state", "")
        brief = f.optional("brief"); suggestions = f.get("suggestions", [])
        notesToCheck = f.get("notesToCheck", []); sites = f.get("sites", [])
        runsToday = f.get("runsToday", 0); dollarsToday = f.get("dollarsToday", 0)
        dailyRuns = f.get("dailyRuns", 20); dailyDollars = f.get("dailyDollars", 2)
        dollarsThisMonth = f.get("dollarsThisMonth", 0); runsThisMonth = f.optional("runsThisMonth")
        whoPays = f.get("whoPays", "plan"); lastProblem = f.get("lastProblem", "")
        nextWake = f.optional("nextWake"); nextBrief = f.optional("nextBrief")
        recentAsks = f.get("recentAsks", [])
        revisionProtocol = f.get("revisionProtocol", 0)
        learning = f.optional("learning"); omittedCount = f.get("omittedCount", 0)
    }
}

struct ChiefEvidence: Decodable, Identifiable, Sendable {
    var id: String
    var text: String

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        id = f.get("id", "")
        text = f.get("text", "")
    }

    var readable: String {
        guard let raw = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return text }
        let fields = ["name", "needsYou", "task", "title", "summary", "goal", "detail", "latest", "text", "untrustedPublicFinding", "about", "shipped", "reason", "machine", "state", "event", "decision", "age", "lastWorked", "site"]
        var seen = Set<String>()
        let details = fields.compactMap { raw[$0] as? String }.filter { !$0.isEmpty && seen.insert($0).inserted }
        return details.isEmpty ? text : details.joined(separator: " · ")
    }
}

struct ChiefStatement: Decodable, Sendable {
    var text: String
    var evidence: [ChiefEvidence]

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        text = f.get("text", ""); evidence = f.get("evidence", [])
    }
}

struct ChiefBrief: Decodable, Sendable {
    var at: Double
    var headline: ChiefStatement?
    var needs: [ChiefStatement]
    var moved: [ChiefStatement]
    var risk: ChiefStatement?

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        at = f.get("at", 0); headline = f.optional("headline")
        needs = f.get("needs", []); moved = f.get("moved", []); risk = f.optional("risk")
    }
}

struct ChiefSuggestion: Decodable, Identifiable, Sendable {
    var id: String
    var revision: String?
    var project: String
    var kind: String
    var title: String
    var reason: String
    var text: String
    var session: ThreadRef?
    var status: String
    var decisionReason: String
    var message: Bool { kind == "message" }

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        id = f.get("id", ""); revision = f.optional("revision"); project = f.get("project", ""); kind = f.get("kind", "")
        title = f.get("title", ""); reason = f.get("reason", ""); text = f.get("text", "")
        session = f.optional("session"); status = f.get("status", "waiting"); decisionReason = f.get("decisionReason", "")
    }
}

struct ChiefMemory: Decodable, Identifiable, Sendable {
    var id: String
    var revision: String?
    var scope: String
    var kind: String
    var text: String
    var from: String
    var until: String
    var repeats: Int
    var repeatsEntry: String?
    var evidence: [ChiefEvidence]

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        id = f.get("id", ""); revision = f.optional("revision"); scope = f.get("scope", ""); kind = f.get("kind", "fact")
        text = f.get("text", ""); from = f.get("from", ""); until = f.get("until", "")
        repeats = f.get("repeats", 0); repeatsEntry = f.optional("repeatsEntry")
        evidence = f.get("evidence", [])
    }
}

typealias ChiefNote = ChiefMemory

struct ChiefAnswer: Decodable, Sendable {
    var at: Double
    var question: String
    var headline: ChiefStatement?
    var points: [ChiefStatement]

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        at = f.get("at", 0); question = f.get("question", ""); headline = f.optional("headline")
        points = f.get("points", [])
    }
}

struct ChiefSite: Codable, Equatable, Sendable {
    var project = ""
    var url = ""
    var about = ""
    var state: String?
    var checkedAt: Double?

    init() {}

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        project = f.get("project", ""); url = f.get("url", ""); about = f.get("about", "")
        state = f.optional("state"); checkedAt = f.optional("checkedAt")
    }
}

struct ChiefConfiguration: Codable, Sendable {
    var on = false
    var briefAt = "08:00"
    var thinkAt = ["11:00", "15:00", "20:00"]
    var quiet = ["22:30", "07:00"]
    var dailyRuns = 20
    var dailyDollars = 2.0
    var runDollars = 0.6
    var sites: [ChiefSite] = []

    struct Schedule: Encodable, Equatable {
        var briefAt: String
        var thinkAt: [String]
        var quiet: [String]
        var dailyRuns: Int
        var dailyDollars: Double
        var runDollars: Double
        var sites: [ChiefSite]
    }

    var schedule: Schedule {
        Schedule(briefAt: briefAt, thinkAt: thinkAt, quiet: quiet, dailyRuns: dailyRuns,
            dailyDollars: dailyDollars, runDollars: runDollars, sites: sites)
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        on = f.get("on", on); briefAt = f.get("briefAt", briefAt); thinkAt = f.get("thinkAt", thinkAt)
        let hours = f.get("quiet", quiet)
        if hours.count == 2 { quiet = hours }
        dailyRuns = f.get("dailyRuns", dailyRuns); dailyDollars = f.get("dailyDollars", dailyDollars)
        runDollars = f.get("runDollars", runDollars); sites = f.get("sites", [])
    }
}

struct ChiefBrain: Decodable, Sendable {
    var entries: [ChiefMemory]
    init(from decoder: any Decoder) throws { entries = try BoardFields(decoder).get("entries", []) }
}

struct ChiefHistory: Decodable, Sendable {
    struct Folder: Decodable, Identifiable, Sendable {
        var id: String
        var source: String
        var folder: String
        var files: Int
        var messages: Int
        var first: String
        var last: String

        var name: String { (folder as NSString).lastPathComponent }
        var provider: String { source == "claude" ? "Claude Code" : "Codex" }

        init(from decoder: any Decoder) throws {
            let f = try BoardFields(decoder)
            id = f.get("id", ""); source = f.get("source", ""); folder = f.get("folder", "")
            files = f.get("files", 0); messages = f.get("messages", 0)
            first = f.get("first", ""); last = f.get("last", "")
        }
    }

    var folders: [Folder]
    init(from decoder: any Decoder) throws { folders = try BoardFields(decoder).get("folders", []) }
}

struct ChiefEstimate: Decodable, Sendable {
    var estimateId: String
    var messages: Int
    var parts: Int
    var estimateDollars: Double
    var capDollars: Double
    var outcome: ChiefOutcome?

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        estimateId = f.get("estimateId", ""); messages = f.get("messages", 0); parts = f.get("parts", 0)
        estimateDollars = f.get("estimateDollars", 0); capDollars = f.get("capDollars", 0)
        outcome = f.optional("outcome")
    }
}

struct ChiefLearning: Decodable, Sendable {
    var status: String
    var dollars: Double
    var parts: Int
    var finishedParts: Int
    var problem: String

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        status = f.get("status", ""); dollars = f.get("dollars", 0); parts = f.get("parts", 0)
        finishedParts = f.get("finishedParts", 0); problem = f.get("problem", "")
    }
}

struct ChiefReply: Decodable, Sendable {
    var ok: Bool?
    var status: String
    var reason: String
    var unresolved: Bool { status.hasPrefix("mayHave") }
    var known: Bool { !unresolved && (ok != nil || ["approved", "declined", "waiting"].contains(status)) }
    var outcome: ChiefOutcome?

    func confirmation(for shown: ChiefSuggestion) -> String? {
        switch status {
        case "approved": shown.message ? "Sent to chat." : "Added to tasks."
        case "declined": "Declined: \(shown.title)."
        default: nil
        }
    }

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        ok = f.optional("ok"); outcome = f.optional("outcome")
        status = f.get("status", "")
        reason = f.get("reason", f.get("problem", ""))
    }
}

struct ChiefCommand: Encodable, Sendable {
    var action: String
    var id: String?
    var text: String?
    var reason: String?
    var kind: String?
    var scope: String?
    var until: String?
    var revision: String?

    static func suggestion(_ action: String, shown: ChiefSuggestion, text: String?, reason: String?) -> Self {
        Self(action: action, id: shown.id, text: text, reason: reason, revision: shown.revision)
    }

    static func note(_ action: String, shown: ChiefMemory, text: String? = nil, kind: String? = nil, until: String? = nil) -> Self {
        Self(action: action, id: shown.id, text: text, kind: kind, scope: shown.scope, until: until, revision: shown.revision)
    }
}

struct ChiefLearningChoice: Encodable, Equatable, Sendable {
    let folders: [String]
    let cap: Double

    init(folders: Set<String>, cap: Double) {
        self.folders = folders.sorted()
        self.cap = cap
    }
}

struct ChiefLearningOffer: Identifiable, Sendable {
    let choice: ChiefLearningChoice
    let names: [String]
    let estimate: ChiefEstimate

    var id: String { estimate.estimateId }
    var summary: String {
        "\(estimate.messages) messages. About \(chiefCost(estimate.estimateDollars)), never more than \(chiefCost(estimate.capDollars))."
    }
}

/// Written before a request is sent. Only fingerprints and request ids are stored.
struct ChiefRequests {
    let file: URL

    func fingerprint(board: String, method: String, path: String, body: Data) throws -> String {
        let data = try JSONEncoder().encode([board, method, path, body.base64EncodedString()])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func begin(_ fingerprint: String) throws -> String {
        var pending = try read()
        if let prior = pending[fingerprint] { return prior }
        guard pending.count < 512 else {
            throw BoardError(text: "Too many changes are awaiting confirmation. Retry an earlier change first.")
        }
        let id = UUID().uuidString
        pending[fingerprint] = id
        try write(pending)
        return id
    }

    func resolve(_ fingerprint: String, id: String) throws {
        var pending = try read()
        guard pending[fingerprint] == id else { return }
        pending.removeValue(forKey: fingerprint)
        try write(pending)
    }

    private func read() throws -> [String: String] {
        do { return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [:] }
    }

    private func write(_ pending: [String: String]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(pending).write(to: file, options: .atomic)
    }
}

func chiefCost(_ dollars: Double) -> String {
    dollars.formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
}
