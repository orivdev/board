import OrivDesign
import SwiftUI

struct ChiefSettingsView: View {
    @Environment(BoardModel.self) private var model
    @State var sample: ChiefConfiguration?
    @State private var draft = ChiefConfiguration()
    @State private var times = ""
    @State private var loaded = false
    @State private var sending = false
    @State private var problem: String?
    @State private var saved = false
    @State private var editingSite: SiteEdit?

    init(sample: ChiefConfiguration? = nil) {
        self.sample = sample
        _draft = State(initialValue: sample ?? ChiefConfiguration())
        _times = State(initialValue: sample?.thinkAt.joined(separator: ", ") ?? "")
        _loaded = State(initialValue: sample != nil)
    }

    struct SiteEdit: Identifiable {
        var id = UUID()
        var index: Int?
        var site: ChiefSite
    }

    var body: some View {
        if let chief = model.board.chief {
            Form {
                if let problem {
                    Section {
                        Text(problem).foregroundStyle(Look.warn)
                        if !loaded { Button("Try again") { Task { await load() } } }
                    }
                }
                Section("Chief of staff") {
                    Toggle("Watch my projects", isOn: $draft.on).disabled(!loaded || sending)
                    LabeledContent("Who pays", value: chief.payer)
                    LabeledContent("Today", value: "\(chief.runsToday) of \(chief.dailyRuns) runs · \(chiefCost(chief.dollarsToday))")
                    LabeledContent("This month", value: chief.runsThisMonth.map { "\($0) runs · \(chiefCost(chief.dollarsThisMonth))" } ?? chiefCost(chief.dollarsThisMonth))
                }
                Section("Schedule") {
                    TextField("Daily brief (HH:MM)", text: $draft.briefAt)
                    TextField("Thinking times (comma-separated)", text: $times)
                    TextField("Quiet hours start (HH:MM)", text: $draft.quiet[0])
                    TextField("Quiet hours end (HH:MM)", text: $draft.quiet[1])
                }.disabled(!loaded || sending)
                Section("Limits") {
                    TextField("Runs per day", value: $draft.dailyRuns, format: .number)
                    TextField("Dollars per day", value: $draft.dailyDollars, format: .number)
                    TextField("Dollars per run", value: $draft.runDollars, format: .number)
                }.disabled(!loaded || sending)
                Section("Public sites") {
                    ForEach(draft.sites.indices, id: \.self) { index in siteRow(index, health: chief.sites) }
                    Button("Add site") {
                        var site = ChiefSite()
                        site.project = model.board.projects.first?.id ?? ""
                        editingSite = SiteEdit(site: site)
                    }.disabled(model.board.projects.isEmpty)
                }.disabled(!loaded || sending)
                #if os(macOS)
                Section("Learning") {
                    NavigationLink("Learn from history") { ChiefHistoryView() }.disabled(!chief.on)
                    if let learning = chief.learning { ChiefLearningStatus(learning: learning) }
                }
                ChiefKeySettings(chief: chief)
                #endif
                Section {
                    Button("Save Chief settings", action: save).disabled(sending || !loaded)
                    if saved { Text("Settings saved.").font(.subheadline).foregroundStyle(Look.ok) }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle("Chief settings").toolbarTitleDisplayModeInline()
            .task { await load() }
            .sheet(item: $editingSite) { edit in
                ChiefSiteEditor(site: edit.site, editing: edit.index != nil) { value in
                    if let index = edit.index {
                        if let value { draft.sites[index] = value } else { draft.sites.remove(at: index) }
                    } else if let value { draft.sites.append(value) }
                    editingSite = nil
                }
            }
        }
    }

    private func siteRow(_ index: Int, health: [ChiefSite]) -> some View {
        let site = draft.sites[index]
        let status = health.first { $0.project == site.project && $0.url == site.url }
        return Button {
            editingSite = SiteEdit(index: index, site: site)
        } label: {
            HStack(alignment: .top, spacing: OrivSpacing.small) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: site.url).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                    Text(chiefScope(site.project, model)).font(.caption).foregroundStyle(Look.ink3)
                    Text(siteStatus(status)).font(.subheadline).foregroundStyle(status?.state == "down" ? Look.warn : Look.ink2)
                }
                Spacer(minLength: 0)
                Chevron()
            }
        }.buttonStyle(.plain).accessibilityHint("Edits this public site")
    }

    private func siteStatus(_ site: ChiefSite?) -> String {
        switch site?.state {
        case "up": "Responding"
        case "down": "Down"
        default: "Waiting for a check"
        }
    }

    private func load() async {
        if loaded { return }
        problem = nil
        do {
            if let sample { draft = sample }
            else { draft = try await model.chiefRead(ChiefConfiguration.self, "/v1/chief/settings") }
            times = draft.thinkAt.joined(separator: ", ")
            loaded = true
        } catch {
            problem = error.localizedDescription
        }
    }

    private func save() {
        sending = true
        saved = false
        problem = nil
        draft.thinkAt = times.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let settings = draft
        Task {
            defer { sending = false }
            do {
                let result = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: settings)
                if result.ok != true { throw BoardError(text: result.reason.isEmpty ? "The Board could not confirm the settings change" : result.reason) }
                saved = true
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

private struct ChiefSiteEditor: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var site: ChiefSite
    var editing: Bool
    var save: (ChiefSite?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Project", selection: $site.project) {
                    ForEach(model.board.projects) { Text($0.name).tag($0.id) }
                    if !site.project.isEmpty, model.project(site.project) == nil { Text("Project no longer listed").tag(site.project) }
                }
                TextField("Public address", text: $site.url)
                TextField("Public description", text: $site.about, axis: .vertical).lineLimit(2...5)
                Text("The address and description are shared with Claude for site reviews.").font(.subheadline).foregroundStyle(Look.ink3)
                if editing { Button("Remove site", role: .destructive) { save(nil) } }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle(editing ? "Edit site" : "Add site").toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        site.url = site.url.trimmingCharacters(in: .whitespacesAndNewlines)
                        save(site)
                    }.disabled(site.project.isEmpty || site.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 470, idealWidth: 540, minHeight: 390)
        #endif
    }
}

#if os(macOS)
struct ChiefKeySettings: View {
    @Environment(BoardModel.self) private var model
    var chief: ChiefSnapshot
    @State private var key = ""
    @State private var waiting = false
    @State private var changed = ""

    var body: some View {
        Section("Claude API key") {
            if model.canChangeClaudeKey {
                LabeledContent("API key") {
                    SecureField("Paste your key", text: $key)
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                        .accessibilityLabel("Claude API key").disabled(waiting)
                }.onDisappear { key = "" }
                ChiefButtons {
                    Button("Save key") {
                        change(removing: false)
                    }.disabled(waiting || key.isEmpty)
                    if chief.whoPays == "key" { Button("Remove key", role: .destructive) { change(removing: true) }.disabled(waiting) }
                }
                if !changed.isEmpty { Text(changed).font(.subheadline).foregroundStyle(Look.ok) }
            } else {
                Text("Connect this Mac directly to the Board to change the key.").foregroundStyle(Look.ink2)
            }
            Text("The Board stores the key in ~/.oriv-board/claude.key on the machine where it runs.")
                .font(.subheadline).foregroundStyle(Look.ink3)
        }
    }

    private func change(removing: Bool) {
        let value = ChiefKeyRoute.takeInput(&key, removing: removing)
        waiting = true
        changed = ""
        Task {
            defer { waiting = false }
            do {
                try await model.changeClaudeKey(value)
                changed = value == nil ? "Key removed." : "Key saved."
            } catch {
                model.notice = error.localizedDescription
            }
        }
    }
}

struct ChiefLearningStatus: View {
    let learning: ChiefLearning

    var body: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            switch learning.status {
            case "queued": Text("History review queued")
            case "running": Text("Reviewing history")
            case "done": Text("History review complete")
            case "limited": Text("History budget reached")
            case "failed", "stopped": Text("History review stopped")
            default: Text("History review")
            }
            if learning.parts > 0 {
                Text("\(learning.finishedParts) of \(learning.parts) parts · \(chiefCost(learning.dollars))")
                    .font(.subheadline).foregroundStyle(Look.ink2)
                if ["queued", "running"].contains(learning.status) {
                    Bar(part: Double(min(learning.finishedParts, learning.parts)) / Double(learning.parts))
                }
            }
            if !learning.problem.isEmpty { Text(learning.problem).font(.subheadline).foregroundStyle(Look.warn) }
            if learning.status == "done" { Text("Review the new notes in the Chief.").font(.subheadline).foregroundStyle(Look.ink3) }
        }.foregroundStyle(Look.ink)
    }
}

struct ChiefHistoryView: View {
    @Environment(BoardModel.self) private var model
    @State private var history: ChiefHistory?
    @State private var selected = Set<String>()
    @State private var cap = 3.0
    @State private var offer: ChiefLearningOffer?
    @State private var confirmedOffer: ChiefLearningOffer?
    @State private var busy = false
    @State private var problem: String?
    #if DEBUG
    @Environment(\.offscreenBoardPicture) private var drawing
    #endif

    init(sample: ChiefHistory? = nil, sampleEstimate: ChiefEstimate? = nil) {
        let folders = sample?.folders.filter { $0.messages > 0 } ?? []
        let selected = Set(folders.map(\.id))
        _history = State(initialValue: sample)
        _selected = State(initialValue: selected)
        _offer = State(initialValue: sampleEstimate.map {
            ChiefLearningOffer(choice: ChiefLearningChoice(folders: selected, cap: 3.0), names: folders.map(\.folder), estimate: $0)
        })
    }

    var body: some View {
        Screen(title: "Learn from history", width: 720) {
            ProblemBar()
            Text("Choose the folders you want the Chief to read. The scan stays on the Board. Selected human messages are filtered before Claude reads them, and learned notes wait for you.")
                .foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
            if let problem { Text(problem).foregroundStyle(Look.warn).askCard() }
            if let report = model.board.chief?.learning {
                SectionBox("History review") { ChiefLearningStatus(learning: report).solidCard() }
            }
            Button(history == nil ? "Scan local history" : "Scan again", action: scan).buttonStyle(.glass).disabled(busy || !model.chiefEnabled)
            if busy { ProgressView().controlSize(.small).accessibilityLabel("Reading history") }
            if let history {
                let folders = history.folders.filter { $0.messages > 0 && !$0.id.isEmpty }
                if folders.isEmpty {
                    Text("No eligible history found.").foregroundStyle(Look.ink2).solidCard()
                } else {
                    SectionBox("Choose folders") {
                        Panel {
                            ForEach(folders) { folder in folderRow(folder) }
                        }
                    }
                    SectionBox("Budget") {
                        Panel {
                            LabeledContent("Maximum dollars") {
                                capField
                            }
                            Button("Estimate cost", action: price).buttonStyle(.glass).disabled(selected.isEmpty || busy || !model.chiefEnabled || cap <= 0)
                            if let offer, offer.choice == choice {
                                let estimate = offer.estimate
                                VStack(alignment: .leading, spacing: OrivSpacing.small) {
                                    Text("About \(chiefCost(estimate.estimateDollars))").font(Look.name).foregroundStyle(Look.ink)
                                    Text("Never more than \(chiefCost(estimate.capDollars)) · \(estimate.messages) messages in \(estimate.parts) parts")
                                        .font(.subheadline).foregroundStyle(Look.ink2)
                                    Button("Start learning") {
                                        problem = nil
                                        confirmedOffer = offer
                                    }.mainButton()
                                        .disabled(busy || !model.chiefEnabled || estimate.messages == 0 || estimate.estimateId.isEmpty ||
                                                  ["queued", "running"].contains(model.board.chief?.learning?.status ?? ""))
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Learn from history").toolbarTitleDisplayModeInline()
        .sheet(item: $confirmedOffer) { reviewed in
            NavigationStack {
                VStack(alignment: .leading, spacing: OrivSpacing.medium) {
                    Text(reviewed.summary).font(Look.name)
                    ScrollView {
                        VStack(alignment: .leading, spacing: OrivSpacing.small) {
                            ForEach(Array(reviewed.names.enumerated()), id: \.offset) { _, name in
                                Text(verbatim: name).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                            }
                        }
                    }
                    if let problem { Text(problem).foregroundStyle(Look.warn) }
                }
                .padding(OrivSpacing.large)
                .navigationTitle("Start learning from these folders?")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { confirmedOffer = nil }.disabled(busy) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Start learning") { start(reviewed) }.disabled(busy || !model.chiefEnabled)
                    }
                }
            }.frame(minWidth: 520, minHeight: 300)
        }
    }

    @ViewBuilder private var capField: some View {
        #if DEBUG
        if drawing { Text(chiefCost(cap)).foregroundStyle(Look.ink2) }
        else { editableCap }
        #else
        editableCap
        #endif
    }

    private var choice: ChiefLearningChoice { ChiefLearningChoice(folders: selected, cap: cap) }

    private var editableCap: some View {
        TextField("Maximum dollars", value: $cap, format: .number)
            .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
            .frame(maxWidth: 120).disabled(busy || !model.chiefEnabled).onChange(of: cap) { _, _ in offer = nil }
    }

    private func folderRow(_ folder: ChiefHistory.Folder) -> some View {
        Toggle(isOn: Binding { selected.contains(folder.id) } set: { value in
            guard !busy else { return }
            if value { selected.insert(folder.id) } else { selected.remove(folder.id) }
            offer = nil
        }) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: folder.name).font(Look.name).foregroundStyle(Look.ink)
                Text(verbatim: folder.folder).font(.caption).foregroundStyle(Look.ink3).fixedSize(horizontal: false, vertical: true)
                Text("\(folder.provider) · \(folder.messages) messages · \(folder.first) to \(folder.last)")
                    .font(.subheadline).foregroundStyle(Look.ink2)
            }
        }.toggleStyle(.checkbox).disabled(busy || !model.chiefEnabled).accessibilityLabel("Choose \(folder.name) from \(folder.provider)")
    }

    private func scan() {
        work {
            history = try await model.chiefRead(ChiefHistory.self, "/v1/chief/history/scan")
            selected.removeAll()
            offer = nil
        }
    }

    private func price() {
        let selectedChoice = choice
        let names = history?.folders.filter { selectedChoice.folders.contains($0.id) }.map(\.folder) ?? []
        work {
            let result = try await model.estimateChiefLearning(selectedChoice, names: names)
            if result.choice == choice { offer = result }
        }
    }

    private func start(_ reviewed: ChiefLearningOffer) {
        guard reviewed.choice == choice, reviewed.estimate.estimateId == offer?.estimate.estimateId else { return }
        work {
            try await model.startChiefLearning(reviewed)
            confirmedOffer = nil
            offer = nil
        }
    }

    private func work(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy, model.chiefEnabled else { return }
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do { try await operation() } catch { problem = error.localizedDescription }
        }
    }
}
#endif
