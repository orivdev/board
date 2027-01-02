import Foundation

// What the Board sends. Times are milliseconds since 1970.

struct Snapshot: Decodable, Sendable {
    var version = 1
    var at: Double = 0
    var hub = ""
    var problem = ""
    var needs: [Need] = []
    var projects: [Project] = []
    var updates: [Update] = []
    var machines: [Machine] = []
    var layer: Layer?
    var agents: [AgentChoice] = []
    var library = Library()
    var busy: [String] = []
    var failed: [Fact] = []
    var settings = BoardSettings()
    var chief: ChiefSnapshot?

    init() {}

    init(from decoder: any Decoder) throws {
        let f = try BoardFields(decoder)
        version = f.get("version", version); at = f.get("at", at); hub = f.get("hub", hub)
        problem = f.get("problem", problem); needs = f.get("needs", [ReadNeed]()).map(\.need)
        projects = f.get("projects", projects); updates = f.get("updates", updates); machines = f.get("machines", machines)
        layer = f.optional("layer"); agents = f.get("agents", agents); library = f.get("library", library)
        busy = f.get("busy", busy); failed = f.get("failed", failed); settings = f.get("settings", settings)
        chief = f.optional("chief")
    }
}

struct ThreadRef: Codable, Hashable, Sendable {
    var environment = ""
    var thread = ""
}

struct Need: Codable, Identifiable, Sendable {
    var id: String
    var kind: String
    var title: String
    var detail: String
    var project: String
    var thread: ThreadRef?
    var questions: [Question]
    var request: String

    /// Said by this app, and by the Board, for a question that couldn't be read.
    static let unreadable = "This question couldn't be read here. Answer it in T3 Code."

    /// One single-select question with two short options and no descriptions: eligible for one-tap Undo send.
    var identity: String {
        [id, thread?.environment ?? "", thread?.thread ?? "", request]
            .map { "\($0.utf8.count):\($0)" }.joined()
    }

    var quickQuestion: (question: Question, options: [Question.Option])? {
        guard kind == "question", questions.count == 1, let question = questions.first,
              question.multiSelect != true, let options = question.options, options.count == 2,
              options.allSatisfy({ $0.label.count <= 18 && ($0.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else { return nil }
        return (question, options)
    }
}

/// One question in a form this app can't read must not hide the others. It stays in the list,
/// in the same place, as a row that says so and points to T3 Code.
private struct ReadNeed: Decodable {
    var need: Need

    init(from decoder: any Decoder) throws {
        if let need = try? Need(from: decoder) { self.need = need; return }
        let f = try? BoardFields(decoder)
        let place = decoder.codingPath.last?.intValue ?? 0
        let title = f?.get("title", "") ?? ""
        need = Need(id: f?.get("id", "") ?? "", kind: "question", title: title.isEmpty ? "A question" : title,
                    detail: Need.unreadable, project: f?.get("project", "") ?? "", thread: f?.optional("thread"),
                    questions: [], request: "")
        if need.id.isEmpty { need.id = "unreadable:\(place)" }
    }
}

struct Question: Codable, Identifiable, Equatable, Sendable {
    struct Option: Codable, Hashable, Sendable {
        var label: String
        var description: String?
        var value: String?
    }
    var id: String
    var header: String?
    var question: String
    var options: [Option]?
    var multiSelect: Bool?
    var allowCustomAnswer: Bool?
}

struct Project: Codable, Identifiable, Hashable, Sendable {
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var id: String
    var name: String
    var repo: String
    var places: [Place]
    var state: String
    var now: String
    var updatedAt: Double
    var sessions: [Session]
    var pulls: [Pull]
    var summary: Summary?
    var design: Design?
    var stack: [Fact]
    var hasChat: Bool
    var doing: String
    var tasks: [WorkItem]
    var shipped: [Shipped]
    /// Stretches of work since yesterday, as [from, to].
    var spans: [[Double]]

    var done: Int { tasks.count { $0.state == "done" } }
    var progress: Double { tasks.isEmpty ? 0 : Double(done) / Double(tasks.count) }
    var isMoving: Bool { state == "running" || state == "waiting" }
    /// What is happening, in one line.
    var line: String { [summary?.line, summary?.status, now].compactMap(\.self).first { !$0.isEmpty } ?? "" }
}

struct WorkItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var note: String
    /// doing, next, waiting or done
    var state: String
    var at: Double
    var you: Bool
    var mine: Bool
}

struct Shipped: Codable, Identifiable, Hashable, Sendable {
    var id: String { url }
    /// The title without a ticket number or a "fix(app):" in front of it.
    var words: String {
        let text = title.replacing(/^(?:[A-Z]{2,}-\d+[:\s]+|(?:feat|fix|chore|docs|refactor|perf|test|build|ci|style)(?:\([^)]*\))?!?:\s*)/, with: "")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    var kind: String
    var title: String
    var url: String
    var at: Double
}

struct Place: Codable, Hashable, Sendable {
    var environment: String
    var machine: String
    var projectId: String
    var path: String
}

struct Session: Codable, Identifiable, Sendable {
    var id: ThreadRef { at }
    var at: ThreadRef
    var machine: String
    var title: String
    var state: String
    var agent: String
    var model: String
    var updatedAt: Double
    var helpers: Int
    var last: String
    var waitingOn: String
    var doing: String
    var about: String
}

struct Pull: Codable, Identifiable, Sendable {
    var id: String { url }
    var repo: String
    var number: Int
    var title: String
    var url: String
    var checks: String
    var draft: Bool
}

struct Update: Codable, Identifiable, Sendable {
    var id: String { "\(thread.thread)\(at)" }
    var at: Double
    var project: String
    var text: String
    var agent: String
    var thread: ThreadRef
}

struct Machine: Codable, Identifiable, Sendable {
    var id: String { environment }
    var environment: String
    var name: String
    var system: String
    var cores: Int
    var cpu: Double
    var memoryFreeGb: Double
    var memoryTotalGb: Double
    var diskFreeGb: Double
    var state: String
    var sessions: Int
}

struct Layer: Codable, Sendable {
    struct Job: Codable, Sendable {
        var label: String
        var project: String
        var state: String
        var since: Double
        var waitedMs: Double
        var ranMs: Double
        var usualMs: Double
        var ok: Bool
    }
    struct Share: Codable, Identifiable, Sendable {
        var id: String { project }
        var project: String
        var jobs: Int
        var ranMs: Double
        var waitedMs: Double
    }
    struct Day: Codable, Sendable {
        var jobs: Int
        var waited: Int
        var longestWaitMs: Double
        var longestWait: String
        var byProject: [Share]
    }
    var machine: String
    var slots: Int
    var coresUsable: Int
    var cores: Int
    var jobs: [Job]
    var today: Day
    var recent: [Job]
    var outside: [String]
}

struct AgentChoice: Codable, Identifiable, Sendable {
    struct Model: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var name: String
    }
    var id: String { instanceId }
    var instanceId: String
    var name: String
    var models: [Model]
}

struct Agent: Codable, Hashable, Sendable {
    var instanceId: String
    var model: String
}

struct BoardSettings: Codable, Equatable, Sendable {
    enum Change: Encodable {
        case chatAgent(Agent?), summaryAgent(String), autoSummaries(Bool)

        var field: PartialKeyPath<BoardSettings> {
            switch self {
            case .chatAgent: \.chatAgent
            case .summaryAgent: \.summaryAgent
            case .autoSummaries: \.autoSummaries
            }
        }

        private enum CodingKeys: String, CodingKey { case chatAgent, summaryAgent, autoSummaries }

        func encode(to encoder: any Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .chatAgent(let value): try fields.encode(value, forKey: .chatAgent)
            case .summaryAgent(let value): try fields.encode(value, forKey: .summaryAgent)
            case .autoSummaries(let value): try fields.encode(value, forKey: .autoSummaries)
            }
        }

        func apply(to settings: inout BoardSettings) {
            switch self {
            case .chatAgent(let value): settings.chatAgent = value
            case .summaryAgent(let value): settings.summaryAgent = value
            case .autoSummaries(let value): settings.autoSummaries = value
            }
        }
    }

    var chatAgent: Agent?
    var summaryAgent = "claude"
    var autoSummaries = false
    var summariesToday = 0
    var summaryLimit = 0
    var tokensToday: Double = 0
    var summaryDollarsToday: Double?
    var summaryDollarsThisMonth: Double?
}

struct Fact: Codable, Hashable, Sendable {
    var name: String
    var value: String
}

struct Summary: Codable, Sendable {
    var at: Double
    var agent: String
    var line: String
    var status: String
    var goal: String
}

struct Design: Codable, Hashable, Sendable {
    struct Swatch: Codable, Hashable, Sendable {
        var name: String
        var hex: String
    }
    var at: Double = 0
    var agent = ""
    var summary = ""
    var colors: [Swatch] = []
    var typography = ""
    var spacing = ""
    var components: [String] = []
}

struct Library: Codable, Sendable {
    var stacks: [Stack] = []
    var designs: [SavedDesign] = []
    var decisions: [Decision] = []
}

struct Stack: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var parts: [Fact]
}

struct SavedDesign: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var design: Design
}

struct Decision: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var text: String
    var on: Bool
}

struct ChatView: Codable, Sendable {
    struct Message: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var mine: Bool
        var text: String
        var at: Double
    }
    var thread: ThreadRef?
    var agent = ""
    var model = ""
    var working = false
    var problem = ""
    var messages: [Message] = []
}

struct NewProject: Encodable, Sendable {
    var request = UUID().uuidString
    var name = ""
    var environment = ""
    var goal = ""
    var stack: Stack?
    var design: SavedDesign?
    var decisions: [Decision] = []
    var agent: Agent?
    var start = false
}

extension Double {
    var date: Date { Date(timeIntervalSince1970: self / 1000) }

    /// "4 min" or "1 h 10 min", for a length of time in milliseconds.
    var span: String {
        let minutes = Int((self / 60_000).rounded())
        if self < 60_000 { return "\(max(1, Int(self / 1000))) sec" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
