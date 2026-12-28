import OrivDesign
import SwiftUI

struct ChiefSettingsView: View {
    @Environment(BoardModel.self) private var model
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    #endif
    @State var sample: ChiefConfiguration?
    @State private var draft = ChiefConfiguration()
    @State private var savedDraft = ChiefConfiguration()
    @State private var loaded = false
    @State private var sending = false
    @State private var problem: String?
    @State private var saved = false
    @State private var editingSite: SiteEdit?

    init(sample: ChiefConfiguration? = nil) {
        self.sample = sample
        let initial = sample ?? ChiefConfiguration()
        _draft = State(initialValue: initial)
        _savedDraft = State(initialValue: initial)
        _loaded = State(initialValue: sample != nil)
    }

    struct SiteEdit: Identifiable {
        var id = UUID()
        var index: Int?
        var site: ChiefSite
    }

    var body: some View {
        if let chief = model.board.chief {
            Screen(title: "Chief settings") {
                if let problem {
                    AlertBanner(text: problem)
                    if !loaded { Button("Try again") { Task { await load() } }.buttonStyle(.glass) }
                }
                if saved { Text("Settings saved.").font(.subheadline).foregroundStyle(Look.ok) }

                SplitColumns {
                    statusSection(chief)
                    scheduleSection
                    limitsSection
                } right: {
                    sitesSection(chief)
                    #if os(macOS)
                    learningSection(chief)
                    ChiefKeySettings(chief: chief)
                    #endif
                }
            } trailing: {
                #if os(macOS)
                Button("Save", action: save).accentButton().controlSize(.small)
                    .disabled(sending || !loaded)
                #endif
            }
            .navigationTitle("Chief settings").toolbarTitleDisplayModeInline()
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(sending || !loaded)
                }
            }
            #endif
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

    private func statusSection(_ chief: ChiefSnapshot) -> some View {
        OpenSection("Status") {
            OpenList(rowPadding: 9) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Watch my projects").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                        Text("Daily brief and suggested next steps").font(.caption).foregroundStyle(Look.ink3)
                    }
                    Spacer()
                    #if DEBUG && os(macOS)
                    if offscreen {
                        OffscreenControl.toggleSwitch(draft.on)
                    } else {
                        Toggle("Watch my projects", isOn: Binding { draft.on } set: { on in toggleOn(on) })
                            .labelsHidden().toggleStyle(.switch).tint(Look.brandFill).disabled(!loaded || sending)
                    }
                    #else
                    Toggle("Watch my projects", isOn: Binding { draft.on } set: { on in toggleOn(on) })
                        .labelsHidden().toggleStyle(.switch).tint(Look.brandFill).disabled(!loaded || sending)
                    #endif
                }
                labeled("Who pays", chief.payer)
                labeled("Today", "\(chief.runsToday) of \(chief.dailyRuns) checks, \(chiefCost(chief.dollarsToday))")
                labeled("This month", chief.runsThisMonth.map { "\($0) checks, \(chiefCost(chief.dollarsThisMonth))" } ?? chiefCost(chief.dollarsThisMonth))
            }
        } trailing: {
            Text("Saves at once").font(.caption).foregroundStyle(Look.ink3)
        }
    }

    private var scheduleSection: some View {
        OpenSection("Schedule") {
            OpenList(rowPadding: 8) {
                timePicker("Daily brief", binding: Binding { timeDate(draft.briefAt) } set: { draft.briefAt = timeText($0) })
                timePicker("Quiet from", binding: Binding { timeDate(draft.quiet[0]) } set: { draft.quiet[0] = timeText($0) })
                timePicker("Quiet until", binding: Binding { timeDate(draft.quiet[1]) } set: { draft.quiet[1] = timeText($0) })
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Check-in times").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                        Spacer()
                        Button("Add time", systemImage: "plus") { draft.thinkAt.append("15:00") }
                            .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
                    }
                    ForEach(draft.thinkAt.indices, id: \.self) { index in
                        HStack {
                            #if DEBUG && os(macOS)
                            if offscreen {
                                OffscreenControl.chip(draft.thinkAt[index])
                            } else {
                                DatePicker("Check-in \(index + 1)", selection: Binding { timeDate(draft.thinkAt[index]) } set: { draft.thinkAt[index] = timeText($0) }, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }
                            #else
                            DatePicker("Check-in \(index + 1)", selection: Binding { timeDate(draft.thinkAt[index]) } set: { draft.thinkAt[index] = timeText($0) }, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            #endif
                            Spacer()
                            Button("Remove", role: .destructive) { draft.thinkAt.remove(at: index) }
                                .buttonStyle(.plain).font(.footnote.weight(.medium)).foregroundStyle(Look.bad)
                        }
                    }
                }
            }
            .disabled(!loaded || sending)
        }
    }

    private var limitsSection: some View {
        OpenSection("Limits") {
            VStack(alignment: .leading, spacing: 6) {
                OpenList(rowPadding: 8) {
                    HStack {
                        Text("Checks per day").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                        Spacer()
                        #if DEBUG && os(macOS)
                        if offscreen {
                            OffscreenControl.chip("\(draft.dailyRuns)")
                        } else {
                            Stepper(value: $draft.dailyRuns, in: 1...50) {
                                Text("\(draft.dailyRuns)").monospacedDigit().foregroundStyle(Look.ink2)
                            }
                            .fixedSize()
                        }
                        #else
                        Stepper(value: $draft.dailyRuns, in: 1...50) {
                            Text("\(draft.dailyRuns)").monospacedDigit().foregroundStyle(Look.ink2)
                        }
                        .fixedSize()
                        #endif
                    }
                    moneyRow("Daily limit", value: $draft.dailyDollars)
                    moneyRow("Limit per check", value: $draft.runDollars)
                }
                .disabled(!loaded || sending)
                Text("The Chief pauses until tomorrow when a daily limit is reached.").font(.caption).foregroundStyle(Look.ink3)
            }
        }
    }

    private func sitesSection(_ chief: ChiefSnapshot) -> some View {
        OpenSection("Public sites") {
            if draft.sites.isEmpty {
                Text("None added.").font(.subheadline).foregroundStyle(Look.ink3).padding(.vertical, 6)
            } else {
                OpenList(rowPadding: 9) {
                    ForEach(draft.sites.indices, id: \.self) { index in siteRow(index, health: chief.sites) }
                }
                .disabled(!loaded || sending)
            }
        } trailing: {
            Button("Add site", systemImage: "plus") {
                var site = ChiefSite()
                site.project = model.board.projects.first?.id ?? ""
                editingSite = SiteEdit(site: site)
            }
            .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Look.brand)
            .disabled(!loaded || sending || model.board.projects.isEmpty)
        }
    }

    #if os(macOS)
    private func learningSection(_ chief: ChiefSnapshot) -> some View {
        OpenSection("Learning") {
            OpenList(rowPadding: 9) {
                NavigationLink(value: Spot.chiefHistory) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Learn from history").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                            Text("Read past sessions to draft preferences and lessons").font(.caption).foregroundStyle(Look.ink3)
                        }
                        Spacer()
                        Chevron()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(!chief.on)
                if let learning = chief.learning { ChiefLearningStatus(learning: learning) }
            }
        }
    }
    #endif

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
            Spacer(minLength: 8)
            Text(value).font(.subheadline).foregroundStyle(Look.ink2).monospacedDigit()
        }
    }

    private func timePicker(_ title: String, binding: Binding<Date>) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
            Spacer()
            #if DEBUG && os(macOS)
            if offscreen {
                OffscreenControl.chip(Look.clock(binding.wrappedValue))
            } else {
                DatePicker(title, selection: binding, displayedComponents: .hourAndMinute).labelsHidden()
            }
            #else
            DatePicker(title, selection: binding, displayedComponents: .hourAndMinute).labelsHidden()
            #endif
        }
    }

    private func moneyRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
            Spacer()
            #if DEBUG && os(macOS)
            if offscreen {
                OffscreenControl.chip(chiefCost(value.wrappedValue))
            } else {
                TextField(title, value: value, format: .currency(code: "USD"))
                    .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                    .frame(width: 96).monospacedDigit()
            }
            #else
            TextField(title, value: value, format: .currency(code: "USD"))
                .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                .frame(width: 96).monospacedDigit()
            #endif
        }
    }

    private func siteRow(_ index: Int, health: [ChiefSite]) -> some View {
        let site = draft.sites[index]
        let status = health.first { $0.project == site.project && $0.url == site.url }
        return Button {
            editingSite = SiteEdit(index: index, site: site)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: site.url).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                    Text("\(chiefScope(site.project, model)), \(siteStatus(status))")
                        .font(.caption).foregroundStyle(status?.state == "down" ? Look.warn : Look.ink3)
                }
                Spacer(minLength: 8)
                Chevron()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityHint("Edits this public site")
    }

    private func siteStatus(_ site: ChiefSite?) -> String {
        switch site?.state {
        case "up": "responding"
        case "down": "down"
        default: "waiting for a check"
        }
    }

    private func timeDate(_ text: String) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        comps.hour = parts.first ?? 8
        comps.minute = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(from: comps) ?? .now
    }

    private func timeText(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 8, comps.minute ?? 0)
    }

    private func load() async {
        if loaded { return }
        problem = nil
        do {
            let config: ChiefConfiguration
            if let sample { config = sample }
            else { config = try await model.chiefRead(ChiefConfiguration.self, "/v1/chief/settings") }
            draft = config
            savedDraft = config
            loaded = true
        } catch {
            problem = error.localizedDescription
        }
    }

    private func toggleOn(_ on: Bool) {
        draft.on = on
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                let result = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: ["on": on])
                if result.ok != true { throw BoardError(text: result.reason.isEmpty ? "The Board could not confirm the change" : result.reason) }
                savedDraft.on = on
            } catch {
                draft.on = savedDraft.on
                problem = error.localizedDescription
            }
        }
    }

    private func save() {
        sending = true
        saved = false
        problem = nil
        let settings = draft
        Task {
            defer { sending = false }
            do {
                let result = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: settings)
                if result.ok != true { throw BoardError(text: result.reason.isEmpty ? "The Board could not confirm the settings change" : result.reason) }
                savedDraft = settings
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
    @State private var confirmRemove = false
    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    #endif

    var body: some View {
        OpenSection("Claude API key") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Status").font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
                    Spacer()
                    Text(chief.whoPays == "key" ? "Key saved" : "Not set").font(.subheadline).foregroundStyle(Look.ink2)
                }
                .padding(.vertical, 4)

                if model.canChangeClaudeKey {
                    HStack(spacing: 8) {
                        #if DEBUG && os(macOS)
                        if offscreen {
                            OffscreenControl.field("", placeholder: "Paste your key")
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Look.surface, in: .rect(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Look.lineStrong) }
                        } else {
                            SecureField("Paste your key", text: $key)
                                .labelsHidden().textFieldStyle(.roundedBorder)
                                .accessibilityLabel("Claude API key").disabled(waiting)
                        }
                        #else
                        SecureField("Paste your key", text: $key)
                            .labelsHidden().textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Claude API key").disabled(waiting)
                        #endif
                        Button("Save key") { change(removing: false) }
                            .glassButton().disabled(waiting || key.isEmpty)
                    }
                    .onDisappear { key = "" }

                    if chief.whoPays == "key" {
                        Button("Remove key", role: .destructive) { confirmRemove = true }
                            .buttonStyle(.plain).font(.subheadline).foregroundStyle(Look.bad).disabled(waiting)
                    }
                    if !changed.isEmpty { Text(changed).font(.footnote).foregroundStyle(Look.ok) }
                } else {
                    Text("Connect this Mac directly to the Board to change the key.").font(.subheadline).foregroundStyle(Look.ink2)
                }
                Text("Saved only on the Board's machine. Used instead of your Claude plan.")
                    .font(.caption).foregroundStyle(Look.ink3)
            }
            .confirmationDialog("Remove the saved Claude API key?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove key", role: .destructive) { change(removing: true) }
            } message: { Text("The Chief will use your Claude plan instead.") }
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
        VStack(alignment: .leading, spacing: 6) {
            Text(statusText).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink)
            if learning.parts > 0 {
                Text("\(learning.finishedParts) of \(learning.parts) parts, \(chiefCost(learning.dollars))")
                    .font(.footnote).foregroundStyle(Look.ink2).monospacedDigit()
                if ["queued", "running"].contains(learning.status) {
                    Bar(part: Double(min(learning.finishedParts, learning.parts)) / Double(learning.parts))
                }
            }
            if !learning.problem.isEmpty { Text(learning.problem).font(.footnote).foregroundStyle(Look.warn) }
            if learning.status == "done" { Text("Review the new notes in the Chief.").font(.footnote).foregroundStyle(Look.ink3) }
        }
    }

    private var statusText: String {
        switch learning.status {
        case "queued": "History review queued"
        case "running": "Reviewing history"
        case "done": "History review complete"
        case "limited": "History budget reached"
        case "failed", "stopped": "History review stopped"
        default: "History review"
        }
    }
}

struct ChiefHistoryView: View {
    @Environment(BoardModel.self) private var model
    @State private var history: ChiefHistory?
    @State private var selected = Set<String>()
    @State private var cap = 2.4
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
        _cap = State(initialValue: sampleEstimate?.capDollars ?? 2.4)
        _offer = State(initialValue: sampleEstimate.map {
            ChiefLearningOffer(choice: ChiefLearningChoice(folders: selected, cap: $0.capDollars), names: folders.map(\.folder), estimate: $0)
        })
    }

    var body: some View {
        Screen(title: "Learn from history", lede: "Pick folders for the Chief to read. Every learned note waits for your approval.") {
            ProblemBar()
            if let problem { AlertBanner(text: problem) }
            if let report = model.board.chief?.learning {
                ChiefLearningStatus(learning: report).tonalBand()
            }
            if busy { ProgressView().controlSize(.small).accessibilityLabel("Reading history") }

            OpenSection("Choose folders") {
                if let history {
                    let folders = history.folders.filter { $0.messages > 0 && !$0.id.isEmpty }
                    if folders.isEmpty {
                        Text("No eligible history found.").font(.subheadline).foregroundStyle(Look.ink2).padding(.vertical, 8)
                    } else {
                        OpenList(rowPadding: 11) {
                            ForEach(folders) { folder in folderRow(folder) }
                        }
                    }
                } else {
                    Text("Scan local history to see folders from Claude Code and Codex.").font(.subheadline).foregroundStyle(Look.ink2).padding(.vertical, 8)
                }
            } trailing: {
                Button(history == nil ? "Scan local history" : "Scan again", action: scan)
                    .glassButton().controlSize(.small).disabled(busy || !model.chiefEnabled)
            }

            if let history, !history.folders.filter({ $0.messages > 0 && !$0.id.isEmpty }).isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text("Spending limit").font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink)
                        capField
                        Spacer()
                        Button("Estimate cost", action: price)
                            .glassButton().controlSize(.small)
                            .disabled(selected.isEmpty || busy || !model.chiefEnabled || cap <= 0)
                    }

                    if let offer, offer.choice == choice {
                        let estimate = offer.estimate
                        Rectangle().fill(Look.line).frame(height: 0.5)
                        HStack(alignment: .center, spacing: 16) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("About \(chiefCost(estimate.estimateDollars)), never more than \(chiefCost(estimate.capDollars))")
                                    .font(Look.name).foregroundStyle(Look.ink).monospacedDigit()
                                Text("\(estimate.messages) messages across \(selected.count) selected folders, in \(estimate.parts) parts")
                                    .font(.footnote).foregroundStyle(Look.ink2).monospacedDigit()
                            }
                            Spacer(minLength: 8)
                            Button("Start learning") {
                                problem = nil
                                confirmedOffer = offer
                            }
                            .buttonStyle(.glassProminent).tint(Look.brandFill)
                            .disabled(busy || !model.chiefEnabled || estimate.messages == 0 || estimate.estimateId.isEmpty
                                      || ["queued", "running"].contains(model.board.chief?.learning?.status ?? ""))
                        }
                    }
                }
                .focusCard(padding: 20)
            }
        }
        .navigationTitle("Learn from history").toolbarTitleDisplayModeInline()
        .sheet(item: $confirmedOffer) { reviewed in
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text(reviewed.summary).font(Look.name)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(reviewed.names.enumerated()), id: \.offset) { _, name in
                                Text(verbatim: name).font(.subheadline.monospaced()).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                            }
                        }
                    }
                    if let problem { Text(problem).foregroundStyle(Look.warn) }
                }
                .padding(20)
                .navigationTitle("Start learning from these folders?")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { confirmedOffer = nil }.disabled(busy) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Start learning") { start(reviewed) }.disabled(busy || !model.chiefEnabled)
                    }
                }
            }
            .frame(minWidth: 520, minHeight: 300)
        }
    }

    @ViewBuilder private var capField: some View {
        #if DEBUG
        if drawing {
            Text(chiefCost(cap)).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink).monospacedDigit()
                .padding(.horizontal, 10).padding(.vertical, 5).background(Look.band, in: .rect(cornerRadius: 8))
        } else { editableCap }
        #else
        editableCap
        #endif
    }

    private var choice: ChiefLearningChoice { ChiefLearningChoice(folders: selected, cap: cap) }

    private var editableCap: some View {
        TextField("Spending limit", value: $cap, format: .currency(code: "USD"))
            .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
            .frame(width: 100).disabled(busy || !model.chiefEnabled).onChange(of: cap) { _, _ in offer = nil }
    }

    private func folderRow(_ folder: ChiefHistory.Folder) -> some View {
        Toggle(isOn: Binding { selected.contains(folder.id) } set: { value in
            guard !busy else { return }
            if value { selected.insert(folder.id) } else { selected.remove(folder.id) }
            offer = nil
        }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: folder.name).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink)
                Text(verbatim: folder.folder).font(.caption.monospaced()).foregroundStyle(Look.ink3)
                Text("\(folder.provider), \(folder.messages) messages, \(plainDate(folder.first)) to \(plainDate(folder.last))")
                    .font(.footnote).foregroundStyle(Look.ink2).monospacedDigit()
            }
        }
        .toggleStyle(.checkbox).tint(Look.brandFill).disabled(busy || !model.chiefEnabled)
        .accessibilityLabel("Choose \(folder.name) from \(folder.provider)")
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
