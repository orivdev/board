#if DEBUG
import Foundation

/// Single made-up sample Board used by offscreen pictures and iPhone UI tests.
enum SampleBoard {
    enum State: String, CaseIterable {
        case normal, busy, clear, answers, chiefOff, chiefProblem
    }

    static let address = "server.example.ts.net:8443"
    static let devices = ["Studio Mac (this Mac)", "iPhone", "Laptop"]

    private static var anchorMs: Double {
        let now = Date.now
        var cal = Calendar.current
        cal.timeZone = .current
        let anchor = cal.date(bySettingHour: 14, minute: 20, second: 0, of: now) ?? now
        return anchor.timeIntervalSince1970 * 1000
    }

    static func snapshot(_ state: State = .normal) -> Snapshot {
        let now = anchorMs
        let min = 60_000.0
        let hr = 3_600_000.0
        let day = 86_400_000.0
        let start = Calendar.current.startOfDay(for: now.date).timeIntervalSince1970 * 1000

        let design = Design(
            at: now - 2 * hr,
            agent: "claude",
            summary: "Sage daylight canvas with raised white focus sheets and Oriv green actions.",
            colors: [
                .init(name: "Canvas", hex: "#F3F5EF"),
                .init(name: "Raised", hex: "#FFFFFF"),
                .init(name: "Oriv green", hex: "#3F5E17"),
                .init(name: "Attention", hex: "#8E4600"),
            ],
            typography: "SF Pro Rounded headings, SF Pro Text body",
            spacing: "20 pt bands, 40 pt column gutter",
            components: ["FocusSheet", "TonalBand", "OpenSection"]
        )

        let agents: [AgentChoice] = [
            AgentChoice(instanceId: "claudeAgent", name: "Claude Code", models: [
                .init(id: "claude-sonnet-4-6", name: "Sonnet 4.6"),
                .init(id: "claude-opus-4-6", name: "Opus 4.6"),
            ]),
            AgentChoice(instanceId: "codex", name: "Codex", models: [
                .init(id: "gpt-5-codex", name: "GPT-5 Codex"),
            ]),
        ]

        let projects = sampleProjects(state: state, now: now, start: start, min: min, hr: hr, day: day, design: design)

        let updates: [Update] = [
            Update(at: now - 14 * min, project: "catalog", text: "Winter page layout and mobile photo grid pass all checks. Ready to publish once you choose cover photos.", agent: "claudeAgent", thread: ThreadRef(environment: "studio", thread: "catalog-winter")),
            Update(at: now - hr, project: "catalog", text: "Verified newsletter links and preview image sizes across Apple Mail and Gmail.", agent: "codex", thread: ThreadRef(environment: "server", thread: "catalog-newsletter")),
        ]

        let machines: [Machine] = [
            Machine(environment: "studio", name: "Studio Mac", system: "macOS", cores: 14, cpu: 64, memoryFreeGb: 10.74, memoryTotalGb: 38.65, diskFreeGb: 18, state: "low", sessions: 2),
            Machine(environment: "laptop", name: "Laptop", system: "macOS", cores: 10, cpu: 28, memoryFreeGb: 13.96, memoryTotalGb: 25.77, diskFreeGb: 184, state: "ok", sessions: 1),
            Machine(environment: "server", name: "Server", system: "Linux", cores: 8, cpu: 12, memoryFreeGb: 27.92, memoryTotalGb: 34.36, diskFreeGb: 412, state: "ok", sessions: 0),
        ]

        let layer = Layer(
            machine: "Studio Mac", slots: 1, coresUsable: 14, cores: 14,
            jobs: [
                .init(label: "Building iPhone app", project: "Atlas", state: "running", since: now - 2 * min, waitedMs: 0, ranMs: 2 * min, usualMs: 4 * min, ok: true),
                .init(label: "Running tests", project: "Field Guide", state: "waiting", since: now - 40_000, waitedMs: 40_000, ranMs: 0, usualMs: 2 * min, ok: true),
            ],
            today: .init(
                jobs: 7, waited: 2, longestWaitMs: 75_000, longestWait: "Workshop",
                byProject: [
                    .init(project: "Atlas", jobs: 3, ranMs: 9 * min, waitedMs: 0),
                    .init(project: "Workshop", jobs: 2, ranMs: 5 * min, waitedMs: min),
                    .init(project: "Field Guide", jobs: 2, ranMs: 4 * min, waitedMs: 0),
                ]
            ),
            recent: [], outside: []
        )

        let library = Library(
            stacks: [
                Stack(id: "swiftui", name: "SwiftUI app", parts: [
                    .init(name: "Language", value: "Swift 6"),
                    .init(name: "Interface", value: "SwiftUI, Liquid Glass controls"),
                    .init(name: "Platforms", value: "macOS 27 and iOS 27"),
                ]),
                Stack(id: "static", name: "Static website", parts: [
                    .init(name: "Pages", value: "Plain HTML and CSS, no framework"),
                    .init(name: "Hosting", value: "Cloudflare Pages"),
                ]),
            ],
            designs: [SavedDesign(id: "calm", name: "Calm Studio", design: design)],
            decisions: [
                Decision(id: "d1", title: "Plain English in replies", text: "Explain progress in short, simple words without code jargon.", on: true),
                Decision(id: "d2", title: "Ask before deleting or publishing", text: "Wait for approval before removing backups or pushing live pages.", on: true),
                Decision(id: "d3", title: "Test on Mac and iPhone first", text: "Check both screen sizes and dark mode before marking done.", on: true),
                Decision(id: "d4", title: "Weekly progress summary", text: "Keep a short Friday note of finished work inside the project.", on: false),
            ]
        )

        let settings = BoardSettings(
            chatAgent: Agent(instanceId: "claudeAgent", model: "claude-sonnet-4-6"),
            summaryAgent: "claude",
            autoSummaries: true,
            summariesToday: 5,
            summaryLimit: 40,
            tokensToday: 0,
            summaryDollarsToday: 0.18,
            summaryDollarsThisMonth: 3.40
        )

        var board = Snapshot()
        board.at = now
        board.hub = "Server"
        board.projects = projects
        board.needs = sampleNeeds(state: state)
        board.updates = updates
        board.machines = machines
        board.layer = layer
        board.agents = agents
        board.settings = settings
        board.library = library
        board.chief = sampleChief(state: state, now: now)
        return board
    }

    private static func sampleProjects(state: State, now: Double, start: Double, min: Double, hr: Double, day: Double, design: Design) -> [Project] {
        let busy = state == .busy
        let clear = state == .clear

        let catalog = Project(
            id: "catalog", name: "Catalog", repo: "example/catalog",
            places: [
                Place(environment: "studio", machine: "Studio Mac", projectId: "catalog", path: "/Projects/Catalog"),
                Place(environment: "server", machine: "Server", projectId: "catalog", path: "/srv/catalog"),
            ],
            state: clear ? "quiet" : "idle",
            now: "Winter page is ready. Waiting on your decision about the cover photos.",
            updatedAt: now - 14 * min,
            sessions: [
                Session(at: ThreadRef(environment: "studio", thread: "catalog-winter"), machine: "Studio Mac", title: "Winter page layout", state: "question", agent: "claudeAgent", model: "claude-sonnet-4-6", updatedAt: now - 14 * min, helpers: 0, last: "Finished the layout and checked mobile spacing. Waiting on your decision before publishing.", waitingOn: "Waiting on your decision", doing: "", about: "Finished the layout and checked mobile spacing. Waiting on your decision before publishing."),
                Session(at: ThreadRef(environment: "server", thread: "catalog-newsletter"), machine: "Server", title: "Newsletter links and preview", state: "waiting", agent: "codex", model: "gpt-5-codex", updatedAt: now - hr, helpers: 0, last: "Drafted the preview link and checked image sizes for email clients.", waitingOn: "", doing: "", about: "Drafted the preview link and checked image sizes for email clients."),
            ],
            pulls: [Pull(repo: "example/catalog", number: 42, title: "Winter hero banner", url: "https://example.org/catalog/pull/42", checks: "passing", draft: false)],
            summary: Summary(at: now - 12 * min, agent: "claude", line: "Winter page is ready. Waiting on your decision about the cover photos.", status: "The winter page is built and tested on desktop and mobile. Everything is ready to publish as soon as you decide whether to wait for Thursday's photos.", goal: "Launch winter edition before Thursday's newsletter"),
            design: design,
            stack: [Fact(name: "Language", value: "Swift 6"), Fact(name: "Interface", value: "SwiftUI, Liquid Glass controls"), Fact(name: "Platforms", value: "macOS and iOS")],
            hasChat: true, doing: "",
            tasks: [
                WorkItem(id: "t1", title: "Decide whether to publish the winter page now", note: "Waiting for your answer", state: "waiting", at: now - 14 * min, you: true, mine: false),
                WorkItem(id: "t2", title: "Add winter cover photos when ready", note: "", state: "next", at: now - 40 * min, you: false, mine: true),
                WorkItem(id: "t3", title: "Update winter pricing table", note: "", state: "done", at: now - day, you: false, mine: false),
                WorkItem(id: "t4", title: "Build responsive photo gallery grid", note: "", state: "done", at: now - 2 * day, you: false, mine: false),
                WorkItem(id: "t5", title: "Fix mobile menu spacing", note: "", state: "done", at: now - 3 * day, you: false, mine: false),
                WorkItem(id: "t6", title: "Check print stylesheet margins", note: "", state: "done", at: now - 3 * day, you: false, mine: false),
                WorkItem(id: "t7", title: "Verify newsletter preview links", note: "", state: "done", at: now - 4 * day, you: false, mine: false),
                WorkItem(id: "t8", title: "Compress hero photography", note: "", state: "done", at: now - 4 * day, you: false, mine: false),
                WorkItem(id: "t9", title: "Proofread winter edition copy", note: "", state: "done", at: now - 5 * day, you: false, mine: false),
            ],
            shipped: [
                Shipped(kind: "pr", title: "Updated winter pricing table", url: "https://example.org/catalog/1", at: now - day),
                Shipped(kind: "pr", title: "Responsive photo gallery grid", url: "https://example.org/catalog/2", at: now - 2 * day),
                Shipped(kind: "pr", title: "Fixed mobile menu spacing", url: "https://example.org/catalog/3", at: now - 3 * day),
            ],
            spans: []
        )

        let garden = Project(
            id: "garden", name: "Garden", repo: "example/garden",
            places: [Place(environment: "studio", machine: "Studio Mac", projectId: "garden", path: "/Projects/Garden")],
            state: clear ? "quiet" : "idle",
            now: "Asks permission to delete 3 old backups from October.",
            updatedAt: now - 20 * min,
            sessions: [Session(at: ThreadRef(environment: "studio", thread: "garden-cleanup"), machine: "Studio Mac", title: "Backup cleanup", state: "question", agent: "claudeAgent", model: "claude-sonnet-4-6", updatedAt: now - 20 * min, helpers: 0, last: "Ready to clear three archived October snapshots.", waitingOn: "", doing: "", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "",
            tasks: [
                WorkItem(id: "g1", title: "Approve deleting 3 old backups", note: "Waiting for your answer", state: "waiting", at: now - 20 * min, you: true, mine: false),
                WorkItem(id: "g2", title: "Verify nightly archive checksums", note: "", state: "done", at: now - day, you: false, mine: false),
                WorkItem(id: "g3", title: "Prune stale temporary exports", note: "", state: "done", at: now - 2 * day, you: false, mine: false),
                WorkItem(id: "g4", title: "Update retention schedule", note: "", state: "done", at: now - 3 * day, you: false, mine: false),
                WorkItem(id: "g5", title: "Check backup encryption keys", note: "", state: "done", at: now - 4 * day, you: false, mine: false),
            ],
            shipped: [], spans: []
        )

        let atlas = Project(
            id: "atlas", name: "Atlas", repo: "example/atlas",
            places: [Place(environment: "studio", machine: "Studio Mac", projectId: "atlas", path: "/Projects/Atlas")],
            state: "running", now: "Making the map load faster",
            updatedAt: now - 24 * min,
            sessions: [Session(at: ThreadRef(environment: "studio", thread: "atlas-perf"), machine: "Studio Mac", title: "Offline map speed", state: "running", agent: "claudeAgent", model: "claude-sonnet-4-6", updatedAt: now - 24 * min, helpers: 1, last: "Profiling tile decoding.", waitingOn: "", doing: "Making the map load faster", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "Making the map load faster",
            tasks: [
                WorkItem(id: "a1", title: "Make the map load faster", note: "", state: "doing", at: now - 24 * min, you: false, mine: false),
                WorkItem(id: "a2", title: "Make search work offline", note: "", state: "done", at: now - 5 * hr, you: false, mine: false),
            ],
            shipped: [Shipped(kind: "pr", title: "Search works offline", url: "https://example.org/atlas/1", at: now - 5 * hr)],
            spans: [[start + 7.4 * hr, start + 9.2 * hr], [start + 11.4 * hr, start + 12.6 * hr], [start + 13.7 * hr, now]]
        )

        let fieldGuide = Project(
            id: "field-guide", name: "Field Guide", repo: "example/field-guide",
            places: [Place(environment: "studio", machine: "Studio Mac", projectId: "field-guide", path: "/Projects/FieldGuide")],
            state: "running", now: "Testing offline routes on the iPhone",
            updatedAt: now - 8 * min,
            sessions: [Session(at: ThreadRef(environment: "studio", thread: "guide-routes"), machine: "Studio Mac", title: "Route cards on smaller iPhone screens", state: "running", agent: "claudeAgent", model: "claude-sonnet-4-6", updatedAt: now - 8 * min, helpers: 0, last: "I tested the offline map on iPhone and tightened the route card spacing.", waitingOn: "", doing: "Testing offline routes on the iPhone", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "Testing offline routes on the iPhone",
            tasks: [WorkItem(id: "f1", title: "Test offline routes on the iPhone", note: "", state: "doing", at: now - 8 * min, you: false, mine: false)],
            shipped: [],
            spans: [[start + 10.1 * hr, start + 11.4 * hr], [start + 14.0 * hr, now]]
        )

        let workshop = Project(
            id: "workshop", name: "Workshop", repo: "example/workshop",
            places: [Place(environment: "laptop", machine: "Laptop", projectId: "workshop", path: "/Projects/Workshop")],
            state: "running", now: "Writing the getting started help pages",
            updatedAt: now - 70 * min,
            sessions: [Session(at: ThreadRef(environment: "laptop", thread: "workshop-docs"), machine: "Laptop", title: "Help pages", state: "running", agent: "codex", model: "gpt-5-codex", updatedAt: now - 70 * min, helpers: 0, last: "Drafting onboarding walkthrough.", waitingOn: "", doing: "Writing the getting started help pages", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "Writing the getting started help pages",
            tasks: [WorkItem(id: "w1", title: "Write the getting started help pages", note: "", state: "doing", at: now - 70 * min, you: false, mine: false)],
            shipped: [],
            spans: [[start + 8.1 * hr, start + 9.0 * hr], [start + 13.1 * hr, now]]
        )

        let calendar = Project(
            id: "calendar", name: "Calendar", repo: "example/calendar",
            places: [Place(environment: "server", machine: "Server", projectId: "calendar", path: "/srv/calendar")],
            state: "waiting", now: "Waiting for checks to finish",
            updatedAt: now - 18 * min,
            sessions: [], pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "",
            tasks: [WorkItem(id: "c1", title: "Check calendar reminder times", note: "", state: "done", at: now - day, you: false, mine: false)],
            shipped: [], spans: [[start + 12.1 * hr, start + 13.4 * hr]]
        )

        let studioNotes = Project(
            id: "studio-notes", name: "Studio Notes", repo: "example/studio-notes",
            places: [Place(environment: "studio", machine: "Studio Mac", projectId: "studio-notes", path: "/Projects/StudioNotes")],
            state: busy ? "running" : "quiet", now: "Fixing offline search index",
            updatedAt: now - (busy ? 14 * min : 4 * day),
            sessions: [], pulls: [], summary: nil, design: nil, stack: [], hasChat: true,
            doing: busy ? "Fixing offline search index" : "",
            tasks: [], shipped: [], spans: []
        )

        let inventory = Project(
            id: "inventory", name: "Inventory", repo: "example/inventory",
            places: [Place(environment: "server", machine: "Server", projectId: "inventory", path: "/srv/inventory")],
            state: busy ? "running" : "quiet", now: "Checking tax rounding on exports",
            updatedAt: now - (busy ? 32 * min : 4 * hr),
            sessions: [], pulls: [], summary: nil, design: nil, stack: [], hasChat: true,
            doing: busy ? "Checking tax rounding on exports" : "",
            tasks: [WorkItem(id: "i1", title: "Fix the wrong invoice totals", note: "", state: "done", at: now - 4 * hr, you: false, mine: false)],
            shipped: [Shipped(kind: "pr", title: "Fixed the wrong totals", url: "https://example.org/inventory/1", at: now - 4 * hr)],
            spans: [[start + 8.6 * hr, start + 10.1 * hr]]
        )

        let readingRoom = Project(
            id: "reading-room", name: "Reading Room", repo: "example/reading-room",
            places: [Place(environment: "laptop", machine: "Laptop", projectId: "reading-room", path: "/Projects/ReadingRoom")],
            state: "quiet", now: "Idle", updatedAt: now - 5 * day,
            sessions: [], pulls: [], summary: nil, design: nil, stack: [], hasChat: false, doing: "",
            tasks: [WorkItem(id: "r1", title: "Clean up reading list imports", note: "", state: "done", at: now - 2 * day, you: false, mine: false)],
            shipped: [], spans: []
        )

        let lantern = Project(
            id: "lantern", name: "Lantern", repo: "example/lantern",
            places: [Place(environment: "studio", machine: "Studio Mac", projectId: "lantern", path: "/Projects/Lantern")],
            state: busy ? "running" : "quiet", now: "Updating dark mode app icons",
            updatedAt: now - (busy ? 19 * min : 3 * hr),
            sessions: [], pulls: [], summary: nil, design: nil, stack: [], hasChat: true,
            doing: busy ? "Updating dark mode app icons" : "",
            tasks: [WorkItem(id: "l1", title: "Ship the new app icon", note: "", state: "done", at: now - 3 * hr, you: false, mine: false)],
            shipped: [Shipped(kind: "pr", title: "New app icon", url: "https://example.org/lantern/1", at: now - 3 * hr)],
            spans: [[start + 10.5 * hr, start + 11.6 * hr]]
        )

        let harbour = Project(
            id: "harbour", name: "Harbour", repo: "example/harbour",
            places: [Place(environment: "server", machine: "Server", projectId: "harbour", path: "/srv/harbour")],
            state: busy ? "running" : "quiet", now: "Rebuilding the sync queue",
            updatedAt: now - (busy ? 45 * min : 6 * day),
            sessions: [Session(at: ThreadRef(environment: "server", thread: "harbour-main"), machine: "Server", title: "Harbour main", state: "waiting", agent: "codex", model: "gpt-5-codex", updatedAt: now - 6 * day, helpers: 0, last: "Waiting for queue replay test.", waitingOn: "", doing: "", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true,
            doing: busy ? "Rebuilding the sync queue" : "",
            tasks: [], shipped: [], spans: []
        )

        let postbox = Project(
            id: "postbox", name: "Postbox", repo: "example/postbox",
            places: [Place(environment: "server", machine: "Server", projectId: "postbox", path: "/srv/postbox")],
            state: "quiet", now: "Sign-in expires on 2 January",
            updatedAt: now - 4 * day,
            sessions: [Session(at: ThreadRef(environment: "server", thread: "postbox-auth"), machine: "Server", title: "Mail sign-in renewal", state: "waiting", agent: "codex", model: "gpt-5-codex", updatedAt: now - 4 * day, helpers: 0, last: "Needs a refreshed token in Settings.", waitingOn: "", doing: "", about: "")],
            pulls: [], summary: nil, design: nil, stack: [], hasChat: true, doing: "",
            tasks: [WorkItem(id: "p1", title: "Renew the sign-in before 2 January", note: "", state: "next", at: now - 2 * hr, you: false, mine: true)],
            shipped: [], spans: []
        )

        return [catalog, garden, atlas, fieldGuide, workshop, calendar, studioNotes, inventory, readingRoom, lantern, harbour, postbox]
    }

    static func pendingAnswer(for snapshot: Snapshot) -> BoardModel.PendingAnswer? {
        guard let need = snapshot.needs.first(where: { $0.id == "need-catalog" }),
              let quick = need.quickQuestion, let first = quick.options.first else { return nil }
        let now = Date.now
        return BoardModel.PendingAnswer(
            needId: need.id,
            request: need.request,
            questionId: quick.question.id,
            label: first.label,
            value: first.value ?? first.label,
            started: now.addingTimeInterval(-1),
            deadline: now.addingTimeInterval(4)
        )
    }

    private static func sampleNeeds(state: State) -> [Need] {
        let catalogPublish = Need(
            id: "need-catalog", kind: "question",
            title: "Publish the winter page now, or wait for the photos?",
            detail: "", project: "catalog",
            thread: ThreadRef(environment: "studio", thread: "catalog-winter"),
            questions: [
                Question(
                    id: "q1", header: "Question",
                    question: "Publish the winter page now, or wait for the photos?",
                    options: [
                        Question.Option(label: "Publish", description: nil, value: "Publish"),
                        Question.Option(label: "Wait", description: nil, value: "Wait"),
                    ],
                    multiSelect: false, allowCustomAnswer: true
                ),
            ],
            request: "req-catalog-1"
        )

        let gardenAllow = Need(
            id: "need-garden", kind: "question",
            title: "Allow deleting 3 old backups to free up space?",
            detail: "", project: "garden",
            thread: ThreadRef(environment: "studio", thread: "garden-cleanup"),
            questions: [
                Question(
                    id: "q1", header: "Permission",
                    question: "Allow deleting 3 old backups to free up space?",
                    options: [
                        Question.Option(label: "Allow", description: nil, value: "Allow"),
                        Question.Option(label: "Not now", description: nil, value: "Not now"),
                    ],
                    multiSelect: false, allowCustomAnswer: false
                ),
            ],
            request: "req-garden-1"
        )

        switch state {
        case .clear:
            return []
        case .normal, .chiefOff, .chiefProblem:
            return [catalogPublish, gardenAllow]
        case .answers:
            return [
                catalogPublish,
                Need(
                    id: "need-atlas-choice", kind: "question",
                    title: "How should offline maps handle older trips?",
                    detail: "", project: "atlas",
                    thread: ThreadRef(environment: "studio", thread: "atlas-perf"),
                    questions: [
                        Question(
                            id: "q1", header: "Question",
                            question: "How should offline maps handle older trips?",
                            options: [
                                Question.Option(label: "Keep the last 30 days", description: "Saves space on the iPhone and covers recent trips.", value: "30d"),
                                Question.Option(label: "Keep everything", description: "Uses about 1.4 GB on Studio Mac and iPhone.", value: "all"),
                                Question.Option(label: "Only favourite trips", description: "Smallest download, and asks before clearing other trips.", value: "fav"),
                            ],
                            multiSelect: false, allowCustomAnswer: true
                        ),
                    ],
                    request: "req-atlas-1"
                ),
                Need(
                    id: "need-guide-reply", kind: "reply",
                    title: "Route cards on smaller iPhone screens",
                    detail: "I tested the offline map on iPhone and tightened the route card spacing. The compass label still feels snug on smaller screens, so let me know if you want to keep it here or move it into details.",
                    project: "field-guide",
                    thread: ThreadRef(environment: "studio", thread: "guide-routes"),
                    questions: [], request: ""
                ),
                Need(
                    id: "task:p1", kind: "task",
                    title: "Renew the sign-in before 2 January",
                    detail: "Sign in to your mail provider and paste the new token into Settings.",
                    project: "postbox",
                    thread: ThreadRef(environment: "server", thread: "postbox-auth"),
                    questions: [], request: ""
                ),
                Need(
                    id: "need-studio-disk", kind: "machine",
                    title: "Studio Mac is low on storage",
                    detail: "18 GB free",
                    project: "", thread: nil, questions: [], request: ""
                ),
            ]
        case .busy:
            return [
                Need(
                    id: "need-catalog", kind: "question",
                    title: "Publish the winter page now with the placeholder cover, or hold the newsletter until Thursday morning when the new photos arrive?",
                    detail: "", project: "catalog",
                    thread: ThreadRef(environment: "studio", thread: "catalog-winter"),
                    questions: [
                        Question(
                            id: "q1", header: "Question",
                            question: "Publish the winter page now with the placeholder cover, or hold the newsletter until Thursday morning when the new photos arrive?",
                            options: [
                                Question.Option(label: "Publish", description: nil, value: "Publish"),
                                Question.Option(label: "Wait", description: nil, value: "Wait"),
                            ],
                            multiSelect: false, allowCustomAnswer: true
                        ),
                    ],
                    request: "req-catalog-b"
                ),
                Need(
                    id: "need-garden", kind: "question",
                    title: "Allow deleting 3 old backups from October to free 14 GB on Studio Mac before the next nightly archive runs?",
                    detail: "", project: "garden",
                    thread: ThreadRef(environment: "studio", thread: "garden-cleanup"),
                    questions: [
                        Question(
                            id: "q1", header: "Permission",
                            question: "Allow deleting 3 old backups from October to free 14 GB on Studio Mac before the next nightly archive runs?",
                            options: [
                                Question.Option(label: "Allow", description: nil, value: "Allow"),
                                Question.Option(label: "Not now", description: nil, value: "Not now"),
                            ],
                            multiSelect: false, allowCustomAnswer: false
                        ),
                    ],
                    request: "req-garden-b"
                ),
                Need(
                    id: "need-postbox", kind: "question",
                    title: "Should outgoing receipts still come from billing@postbox.example, or switch to the new domain before the sign-in expires?",
                    detail: "", project: "postbox",
                    thread: ThreadRef(environment: "server", thread: "postbox-auth"),
                    questions: [
                        Question(
                            id: "q1", header: "Question",
                            question: "Should outgoing receipts still come from billing@postbox.example, or switch to the new domain before the sign-in expires?",
                            options: [
                                Question.Option(label: "Keep old", description: nil, value: "Keep old"),
                                Question.Option(label: "Switch", description: nil, value: "Switch"),
                            ],
                            multiSelect: false, allowCustomAnswer: true
                        ),
                    ],
                    request: "req-postbox-b"
                ),
                Need(id: "need-atlas-b", kind: "reply", title: "Confirm cache size limit", detail: "Waiting for your note.", project: "atlas", thread: nil, questions: [], request: ""),
                Need(id: "need-harbour-b", kind: "reply", title: "Restart the sync queue?", detail: "Waiting for your note.", project: "harbour", thread: nil, questions: [], request: ""),
                Need(id: "need-lantern-b", kind: "reply", title: "Approve dark icon export", detail: "Waiting for your note.", project: "lantern", thread: nil, questions: [], request: ""),
                Need(id: "need-reading-b", kind: "reply", title: "Archive old reading lists?", detail: "Waiting for your note.", project: "reading-room", thread: nil, questions: [], request: ""),
                Need(id: "need-calendar-b", kind: "reply", title: "Confirm timezone defaults", detail: "Waiting for your note.", project: "calendar", thread: nil, questions: [], request: ""),
            ]
        }
    }

    private static func sampleChief(state: State, now: Double) -> ChiefSnapshot? {
        let briefDate = Calendar.current.date(bySettingHour: 8, minute: 2, second: 0, of: now.date) ?? now.date
        let scheduledDate = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: now.date) ?? now.date
        let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: scheduledDate) ?? now.date
        let nextTryDate = Calendar.current.date(bySettingHour: 14, minute: 50, second: 0, of: now.date) ?? now.date
        let briefAt = briefDate.timeIntervalSince1970
        let tomorrow = tomorrowDate.timeIntervalSince1970
        let nextTry = nextTryDate.timeIntervalSince1970

        let isOff = state == .clear || state == .chiefOff
        let isProblem = state == .chiefProblem

        let payload: [String: Any] = [
            "on": !isOff,
            "state": isOff ? "off" : "watching",
            "whoPays": isOff ? "key" : "plan",
            "runsToday": 2,
            "dailyRuns": 6,
            "dollarsToday": 0.42,
            "dailyDollars": 6.0,
            "runsThisMonth": 41,
            "dollarsThisMonth": 8.15,
            "nextWake": (isProblem ? nextTry : tomorrow) * 1000,
            "nextBrief": (isProblem ? nextTry : tomorrow) * 1000,
            "lastProblem": isProblem ? "The 14:00 check failed because Claude did not respond. Your earlier brief is shown below." : "",
            "revisionProtocol": 1,
            "sites": [
                ["project": "catalog", "url": "catalog.example", "about": "Public catalog site.", "state": "up"],
                ["project": "field-guide", "url": "fieldguide.example", "about": "Offline route guide.", "state": "up"],
            ],
            "brief": isOff ? NSNull() : [
                "at": briefAt * 1000,
                "headline": [
                    "text": "Decide on Catalog's winter page. It blocks the newsletter on Thursday.",
                    "evidence": [["id": "[m1]", "text": "Winter page layout is waiting on your cover photo choice before Thursday's newsletter."]],
                ],
                "needs": [],
                "moved": [[
                    "text": "Harbour has had no progress for 6 days.",
                    "evidence": [["id": "[m2]", "text": "Last activity in Harbour main was 6 days ago."]],
                ]],
                "risk": [
                    "text": "Postbox's sign-in expires on 2 January.",
                    "evidence": [["id": "[m3]", "text": "Renewing the token avoids bounced newsletter receipts."]],
                ],
            ] as [String: Any],
            "suggestions": (isOff || isProblem) ? [] : [
                [
                    "id": "sug-harbour", "kind": "message",
                    "title": "Ask Harbour what is blocking progress",
                    "text": "Please say in two lines what blocks you, and what you need from me.",
                    "reason": "Harbour has had no activity for 6 days.",
                    "project": "harbour", "status": "waiting", "revision": "r1",
                    "session": ["environment": "server", "thread": "harbour-main"],
                ],
                [
                    "id": "sug-postbox", "kind": "idea",
                    "title": "Renew the sign-in before 2 January",
                    "text": "Sign in to your mail provider and refresh the Postbox token.",
                    "reason": "Avoids bounced newsletter receipts.",
                    "project": "postbox", "status": "waiting", "revision": "r2",
                ],
            ],
            "notesToCheck": (isOff || isProblem) ? [] : [
                [
                    "id": "note-releases", "scope": "you", "kind": "preference",
                    "text": "You prefer releases on weekday mornings",
                    "from": "history: Codex 2026-12-18",
                    "revision": "n1",
                ],
            ],
            "recentAsks": isOff ? [] : [
                [
                    "at": now - 18 * 60_000,
                    "question": "Which project moved most this morning?",
                    "headline": [
                        "text": "Atlas shipped offline search and is now speeding up the map. Inventory and Lantern also shipped fixes.",
                        "evidence": [["id": "[m4]", "text": "Three items shipped today across Atlas, Inventory, and Lantern."]],
                    ],
                ],
            ],
        ]
        return decode(ChiefSnapshot.self, payload)
    }

    static var chat: ChatView {
        let now = anchorMs
        return ChatView(
            thread: nil,
            agent: "claudeAgent",
            model: "claude-sonnet-4-6",
            working: true,
            problem: "",
            messages: [
                .init(id: "m1", mine: true, text: "What should I check before Thursday's newsletter goes out?", at: now - 5 * 60_000),
                .init(id: "m2", mine: false, text: """
Two projects affect Thursday's newsletter, and one more has a deadline right after:
- **Catalog** is waiting on your decision to publish the winter page now or hold for the new photos. The newsletter links straight to it.
- **Atlas** shipped offline search this morning and is now speeding up the map. It will be ready in time if you want to mention it.
- **Postbox** has a sign-in expiring on 2 January. Renewing it this week avoids bounced newsletter receipts.
Want me to tell Catalog to prepare a short preview link while you decide?
""", at: now - 4 * 60_000),
                .init(id: "m3", mine: true, text: "Yes, ask Catalog for a preview link, and check that Atlas offline search works on the iPhone too.", at: now - 2 * 60_000),
                .init(id: "m4", mine: false, text: "I have asked Catalog to post a preview link in its chat. Checking Atlas's iPhone test run now...", at: now - 60_000),
            ]
        )
    }

    static var chiefSettings: ChiefConfiguration {
        decode(ChiefConfiguration.self, [
            "on": true,
            "briefAt": "08:00",
            "thinkAt": ["12:00", "16:00"],
            "quiet": ["22:00", "07:00"],
            "dailyRuns": 6,
            "dailyDollars": 6.0,
            "runDollars": 2.0,
            "sites": [
                ["project": "catalog", "url": "catalog.example", "about": "Public winter catalog."],
                ["project": "field-guide", "url": "fieldguide.example", "about": "Offline route guide."],
            ],
        ]) ?? ChiefConfiguration()
    }

    static var chiefBrain: ChiefBrain? {
        decode(ChiefBrain.self, [
            "entries": [
                ["id": "b1", "scope": "you", "kind": "preference", "text": "Prefer short replies in plain English without code names or terminal flags.", "from": "history: Codex 2026-02-03"],
                ["id": "b2", "scope": "you", "kind": "preference", "text": "Never delete backups or publish public pages without asking first.", "from": "Added by you, 14 Nov 2026"],
                ["id": "b3", "scope": "you", "kind": "decision", "text": "Focus on Catalog and Atlas this month. Keep Harbour on hold until after the holidays.", "from": "history: claude 2026-12-09", "until": "2027-01-31"],
                ["id": "b4", "scope": "you", "kind": "fact", "text": "Studio Mac is the main desk computer. Laptop travels and may be offline overnight.", "from": "Added by you, 28 Sep 2026"],
            ],
        ])
    }

    static var chiefHistory: ChiefHistory? {
        decode(ChiefHistory.self, [
            "folders": [
                ["id": "catalog", "folder": "~/Projects/Catalog", "source": "claude", "files": 5, "messages": 142, "first": "2026-10-12", "last": "2026-12-26"],
                ["id": "atlas", "folder": "~/Projects/Atlas", "source": "codex", "files": 3, "messages": 88, "first": "2026-11-04", "last": "2026-12-28"],
                ["id": "harbour", "folder": "~/Projects/Harbour", "source": "claude", "files": 2, "messages": 34, "first": "2026-11-18", "last": "2026-12-21"],
                ["id": "field-guide", "folder": "~/Projects/FieldGuide", "source": "codex", "files": 4, "messages": 61, "first": "2026-11-22", "last": "2026-12-27"],
            ],
        ])
    }

    static var chiefEstimate: ChiefEstimate? {
        decode(ChiefEstimate.self, [
            "estimateId": "sample-est",
            "messages": 291,
            "parts": 3,
            "estimateDollars": 0.31,
            "capDollars": 2.40,
        ])
    }

    static var newProject: NewProject {
        let board = snapshot()
        return NewProject(
            name: "Winter Journal",
            environment: "studio",
            goal: "A quiet weekly log of trips, photos, and short notes shared with family.",
            stack: board.library.stacks.first,
            design: board.library.designs.first,
            decisions: board.library.decisions.filter(\.on),
            agent: board.settings.chatAgent,
            start: true
        )
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: [String: Any]) -> T? {
        guard let bytes = try? JSONSerialization.data(withJSONObject: data) else { return nil }
        return try? JSONDecoder().decode(type, from: bytes)
    }
}
#endif
