import Foundation

// What the Board sends. Times are milliseconds since 1970.

struct Snapshot: Codable, Sendable {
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
}

struct Question: Codable, Identifiable, Sendable {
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

struct BoardSettings: Codable, Sendable {
    var chatAgent: Agent?
    var summaryAgent = "claude"
    var autoSummaries = false
}

struct Fact: Codable, Hashable, Sendable {
    var name: String
    var value: String
}

struct Summary: Codable, Sendable {
    var at: Double
    var agent: String
    var status: String
    var done: [String]
    var next: [String]
    var blocked: [String]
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
