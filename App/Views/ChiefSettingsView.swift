import OrivDesign
import SwiftUI

struct ChiefSettingsView: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingLeave = false
    #if os(macOS)
    @State private var openingHistory = false
    @State private var showingHistory = false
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

    struct SiteEdit: Identifiable { var id = UUID(); var index: Int?; var site: ChiefSite }

    private var dirty: Bool { loaded && draft.schedule != savedDraft.schedule }
    private var canSave: Bool {
        loaded && !sending && (0...1_000).contains(draft.dailyRuns) &&
            (0...1_000).contains(draft.dailyDollars) && (0...1_000).contains(draft.runDollars)
    }

    private func goBack() {
        #if os(macOS)
        openingHistory = false
        #endif
        if dirty { confirmingLeave = true } else { dismiss() }
    }

    var body: some View {
        if let chief = model.board.chief {
            Screen(title: "Chief settings", backTitle: "Chief of staff", onBack: goBack) {
                if let problem {
                    AlertBanner(text: problem)
                    if !loaded { Button("Try again") { Task { await load() } }.secondaryButton() }
                }
                if saved { Text("Settings saved.").font(Look.secondary).foregroundStyle(Look.ok) }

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
                Button("Save", action: save).mainButton().disabled(!canSave)
                #endif
            }
            #if os(iOS)
            .toolbar {
                if dirty {
                    ToolbarItem(placement: .topBarLeading) { Button("Back", systemImage: "chevron.left", action: goBack) }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            #endif
            .task { await load() }
            .onChange(of: dirty, initial: true) { _, dirty in model.chiefSettingsDirty = dirty }
            .onDisappear { model.chiefSettingsDirty = false }
            .navigationBarBackButtonHidden(dirty)
            .confirmationDialog("Discard unsaved Chief settings?", isPresented: $confirmingLeave, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) {
                    model.chiefSettingsDirty = false
                    #if os(macOS)
                    if openingHistory {
                        draft = savedDraft
                        showingHistory = true
                        return
                    }
                    #endif
                    dismiss()
                }
            }
            #if os(macOS)
            .navigationDestination(isPresented: $showingHistory) { ChiefHistoryView() }
            #endif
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
                SwitchRow(
                    title: "Watch my projects",
                    note: "Daily brief and suggested next steps",
                    isOn: Binding { model.chiefEnabled } set: { toggleOn($0) },
                    disabled: sending
                )
                if model.chiefSwitchUnconfirmed {
                    Text(BoardModel.chiefSwitchWaiting).font(Look.secondary).foregroundStyle(Look.warn)
                }
                LabeledRow("Who pays", value: chief.payer)
                LabeledRow("Today", value: "\(chief.runsToday) of \(chief.dailyRuns) checks, \(chiefCost(chief.dollarsToday))")
                LabeledRow("This month", value: chief.runsThisMonth.map { "\($0) checks, \(chiefCost(chief.dollarsThisMonth))" } ?? chiefCost(chief.dollarsThisMonth))
            }
        } trailing: {
            Text("Saves at once").font(Look.small).foregroundStyle(Look.ink3)
        }
    }

    private var scheduleSection: some View {
        OpenSection("Schedule") {
            OpenList(rowPadding: 8) {
                timeRow("Daily brief", binding: Binding { timeDate(draft.briefAt) } set: { draft.briefAt = timeText($0) })
                timeRow("Quiet from", binding: Binding { timeDate(draft.quiet[0]) } set: { draft.quiet[0] = timeText($0) })
                timeRow("Quiet until", binding: Binding { timeDate(draft.quiet[1]) } set: { draft.quiet[1] = timeText($0) })
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Check-in times").font(Look.body).foregroundStyle(Look.ink)
                        Spacer()
                        Button("Add time", systemImage: "plus") { draft.thinkAt.append("15:00") }
                            .buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.brand)
                            .disabled(draft.thinkAt.count >= 24)
                    }
                    ForEach(draft.thinkAt.indices, id: \.self) { index in
                        HStack {
                            DatePicker("Check-in \(index + 1)", selection: Binding { timeDate(draft.thinkAt[index]) } set: { draft.thinkAt[index] = timeText($0) }, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Spacer()
                            Button("Remove", role: .destructive) { draft.thinkAt.remove(at: index) }
                                .buttonStyle(.plain).font(Look.small.weight(.medium)).foregroundStyle(Look.bad)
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
                    LabeledRow("Checks per day") {
                        Stepper(value: $draft.dailyRuns, in: 0...1_000) {
                            Text("\(draft.dailyRuns)").font(Look.secondary).monospacedDigit().foregroundStyle(Look.ink2)
                        }
                        .fixedSize()
                    }
                    moneyRow("Daily limit", value: $draft.dailyDollars)
                    moneyRow("Limit per check", value: $draft.runDollars)
                }
                .disabled(!loaded || sending)
                Text("The Chief pauses until tomorrow when a daily limit is reached.").font(Look.small).foregroundStyle(Look.ink3)
            }
        }
    }

    private func sitesSection(_ chief: ChiefSnapshot) -> some View {
        OpenSection("Public sites") {
            if draft.sites.isEmpty {
                Text("None added.").font(Look.secondary).foregroundStyle(Look.ink3).padding(.vertical, 6)
            } else {
                OpenList(rowPadding: 9) { ForEach(draft.sites.indices, id: \.self) { siteRow($0, health: chief.sites) } }
                    .disabled(!loaded || sending)
            }
        } trailing: {
            Button("Add site", systemImage: "plus") {
                var site = ChiefSite()
                site.project = model.board.projects.first?.id ?? ""
                editingSite = SiteEdit(site: site)
            }
            .buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.brand)
            .disabled(!loaded || sending || model.board.projects.isEmpty || draft.sites.count >= 20)
        }
    }

    #if os(macOS)
    private func learningSection(_ chief: ChiefSnapshot) -> some View {
        OpenSection("Learning") {
            OpenList(rowPadding: 9) {
                Button {
                    if dirty { openingHistory = true; confirmingLeave = true }
                    else { showingHistory = true }
                } label: {
                    LabeledRow("Learn from history", note: "Read past sessions to draft preferences and lessons") { Chevron() }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(!chief.on)
                if let learning = chief.learning { ChiefLearningStatus(learning: learning) }
            }
        }
    }
    #endif

    private func timeRow(_ title: String, binding: Binding<Date>) -> some View {
        LabeledRow(title) { DatePicker(title, selection: binding, displayedComponents: .hourAndMinute).labelsHidden() }
    }

    private func moneyRow(_ title: String, value: Binding<Double>) -> some View {
        LabeledRow(title) {
            TextField(title, value: value, format: .currency(code: "USD"))
                .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                .frame(width: 96).monospacedDigit()
        }
    }

    private func siteRow(_ index: Int, health: [ChiefSite]) -> some View {
        let site = draft.sites[index]
        let status = health.first { $0.project == site.project && $0.url == site.url }
        return Button { editingSite = SiteEdit(index: index, site: site) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: site.url).font(Look.body.weight(.medium)).foregroundStyle(Look.ink)
                    Text("\(chiefScope(site.project, model)), \(siteStatus(status))")
                        .font(Look.small).foregroundStyle(status?.state == "down" ? Look.warn : Look.ink3)
                }
                Spacer(minLength: 8)
                Chevron()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityHint("Edits this public site")
    }

    private func siteStatus(_ site: ChiefSite?) -> String {
        switch site?.state { case "up": "responding"; case "down": "down"; default: "waiting for a check" }
    }

    private func timeDate(_ text: String) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        comps.hour = parts.first ?? 8; comps.minute = parts.count > 1 ? parts[1] : 0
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
            let config = if let sample { sample } else { try await model.chiefRead(ChiefConfiguration.self, "/v1/chief/settings") }
            draft = config; savedDraft = config; loaded = true
        } catch { problem = error.localizedDescription }
    }

    private func toggleOn(_ on: Bool) {
        sending = true; problem = nil
        Task {
            defer { sending = false }
            do { try await model.setChiefEnabled(on) }
            catch is CancellationError {}
            catch { problem = error.localizedDescription }
        }
    }

    private func save() {
        guard canSave else { return }
        sending = true; saved = false; problem = nil
        let settings = draft
        Task {
            defer { sending = false }
            do {
                let result = try await model.chiefWrite(ChiefReply.self, "/v1/chief/settings", method: "PUT", body: settings.schedule)
                if result.ok != true { throw BoardError(text: result.reason.isEmpty ? "The Board could not confirm the settings change" : result.reason) }
                savedDraft = settings; saved = true
            } catch { problem = error.localizedDescription }
        }
    }
}

private struct ChiefSiteEditor: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var site: ChiefSite
    var editing: Bool
    var save: (ChiefSite?) -> Void

    private var trimmedAddress: String { site.url.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Project", selection: $site.project) {
                    ForEach(model.board.projects) { Text($0.name).tag($0.id) }
                    if !site.project.isEmpty, model.project(site.project) == nil { Text("Project no longer listed").tag(site.project) }
                }
                TextField("Public address", text: $site.url)
                TextField("Public description", text: $site.about, axis: .vertical).lineLimit(2...5)
                Text("The address and description are shared with Claude for site reviews.").font(Look.secondary).foregroundStyle(Look.ink3)
                if editing { Button("Remove site", role: .destructive) { save(nil) } }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas)
            .navigationTitle(editing ? "Public site" : "Add site").toolbarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var clean = site
                        clean.url = trimmedAddress
                        save(clean)
                    }.disabled(site.project.isEmpty || trimmedAddress.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 320)
        #endif
    }
}

#if os(macOS)
private struct ChiefKeySettings: View {
    @Environment(BoardModel.self) private var model
    var chief: ChiefSnapshot
    @State private var key = ""
    @State private var waiting = false
    @State private var changed = ""
    @State private var confirmRemove = false

    var body: some View {
        OpenSection("Claude API key") {
            VStack(alignment: .leading, spacing: 10) {
                LabeledRow("Status", value: chief.whoPays == "key" ? "Key saved" : "Not set").padding(.vertical, 4)
                if model.canChangeClaudeKey {
                    HStack(spacing: 8) {
                        SecureField("Paste your key", text: $key)
                            .labelsHidden().textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Claude API key").disabled(waiting)
                        Button("Save key") { change(removing: false) }.secondaryButton().disabled(waiting || key.isEmpty)
                    }
                    .onDisappear { key = "" }
                    if chief.whoPays == "key" {
                        Button("Remove key", role: .destructive) { confirmRemove = true }
                            .buttonStyle(.plain).font(Look.secondary).foregroundStyle(Look.bad).disabled(waiting)
                    }
                    if !changed.isEmpty { Text(changed).font(Look.small).foregroundStyle(Look.ok) }
                } else {
                    Text("Connect this Mac directly to the Board to change the key.").font(Look.secondary).foregroundStyle(Look.ink2)
                }
                Text("Saved only on the Board's machine. Used instead of your Claude plan.").font(Look.small).foregroundStyle(Look.ink3)
            }
            .confirmationDialog("Remove the saved Claude API key?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove key", role: .destructive) { change(removing: true) }
            } message: { Text("The Chief will use your Claude plan instead.") }
        }
    }

    private func change(removing: Bool) {
        let value = ChiefKeyRoute.takeInput(&key, removing: removing)
        waiting = true; changed = ""
        Task {
            defer { waiting = false }
            do { try await model.changeClaudeKey(value); changed = value == nil ? "Key removed." : "Key saved." }
            catch is CancellationError {}
            catch { model.notice = error.localizedDescription }
        }
    }
}
#endif

struct ChiefLearningStatus: View {
    let learning: ChiefLearning
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(statusText).font(Look.body.weight(.medium)).foregroundStyle(Look.ink)
            if learning.parts > 0 { Bar(part: Double(learning.finishedParts) / Double(learning.parts)) }
            if !learning.problem.isEmpty { Text(learning.problem).font(Look.small).foregroundStyle(Look.warn) }
        }
    }

    private var statusText: String {
        let progress = learning.parts > 0 ? " (\(learning.finishedParts) of \(learning.parts))" : ""
        let spent = ", \(chiefCost(learning.dollars)) spent"
        return switch learning.status {
        case "queued": "History learning is queued\(progress)\(spent)."
        case "running": "Learning from history\(progress)\(spent)."
        case "done": "Finished reading history\(progress)\(spent). Suggested notes wait in Chief of staff."
        case "limited": "Stopped at the spending limit\(progress)\(spent)."
        case "stopped": "History learning stopped\(progress)\(spent)."
        case "failed": "History learning failed\(progress)\(spent)."
        default: "History learning\(progress)\(spent)."
        }
    }
}

#if os(macOS)
struct ChiefHistoryView: View {
    @Environment(BoardModel.self) private var model
    @State private var history: ChiefHistory?
    @State private var selected: Set<String> = []
    @State private var cap = 2.40
    @State private var offer: ChiefLearningOffer?
    @State private var confirmedOffer: ChiefLearningOffer?
    @State private var busy = false
    @State private var problem: String?

    init(sample: ChiefHistory? = nil, sampleEstimate: ChiefEstimate? = nil) {
        _history = State(initialValue: sample)
        let folders = sample?.folders.filter { $0.messages > 0 && !$0.id.isEmpty } ?? []
        let selected = Set(folders.map(\.id))
        _selected = State(initialValue: selected)
        _cap = State(initialValue: sampleEstimate?.capDollars ?? 2.40)
        _offer = State(initialValue: sampleEstimate.map {
            ChiefLearningOffer(choice: ChiefLearningChoice(folders: selected, cap: $0.capDollars), names: folders.map(\.folder), estimate: $0)
        })
    }

    var body: some View {
        Screen(title: "Learn from history", lede: "Claude reads the messages in the folders you choose. Every learned note waits for your approval.", backTitle: "Chief settings") {
            ProblemBar()
            if let problem { AlertBanner(text: problem) }
            if let report = model.board.chief?.learning { ChiefLearningStatus(learning: report).tonalBand() }
            if busy { ProgressView().controlSize(.small).accessibilityLabel("Reading history") }

            OpenSection("Choose folders") {
                if let history {
                    let folders = history.folders.filter { $0.messages > 0 && !$0.id.isEmpty }
                    if folders.isEmpty {
                        Text("No eligible history found.").font(Look.secondary).foregroundStyle(Look.ink2).padding(.vertical, 8)
                    } else {
                        OpenList(rowPadding: 11) { ForEach(folders) { folderRow($0) } }
                    }
                } else {
                    Text("Scan local history to see folders from Claude Code and Codex.").font(Look.secondary).foregroundStyle(Look.ink2).padding(.vertical, 8)
                }
            } trailing: {
                Button(history == nil ? "Scan local history" : "Scan again", action: scan)
                    .secondaryButton().disabled(busy || !model.chiefEnabled)
            }

            if let history, !history.folders.filter({ $0.messages > 0 && !$0.id.isEmpty }).isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text("Spending limit").font(Look.body.weight(.semibold)).foregroundStyle(Look.ink)
                        TextField("Spending limit", value: $cap, format: .currency(code: "USD"))
                            .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                            .frame(width: 100).disabled(busy || !model.chiefEnabled).onChange(of: cap) { _, _ in offer = nil }
                        Spacer()
                        Button("Estimate cost", action: price)
                            .secondaryButton().disabled(selected.isEmpty || busy || !model.chiefEnabled || cap <= 0)
                    }

                    if let offer, offer.choice == choice {
                        Rectangle().fill(Look.line).frame(height: 0.5)
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("About \(chiefCost(offer.estimate.estimateDollars)), never more than \(chiefCost(offer.estimate.capDollars))")
                                    .font(Look.name).foregroundStyle(Look.ink).monospacedDigit()
                                Text("\(offer.estimate.messages) messages across \(offer.names.count) selected \(offer.names.count == 1 ? "folder" : "folders"), in \(offer.estimate.parts) \(offer.estimate.parts == 1 ? "part" : "parts")")
                                    .font(Look.secondary).foregroundStyle(Look.ink2).monospacedDigit()
                            }
                            Spacer()
                            Button("Start learning") { confirmedOffer = offer }.mainButton().disabled(!canStart(offer))
                        }
                    }
                }
                .focusCard(padding: 20)
            }
        }
        .sheet(item: $confirmedOffer) { reviewed in
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text(reviewed.summary).font(Look.name)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(reviewed.names.enumerated()), id: \.offset) { _, name in
                                Text(verbatim: name).font(Look.mono).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                            }
                        }
                    }
                    if let problem { Text(problem).foregroundStyle(Look.warn) }
                }
                .padding(20)
                .navigationTitle("Start learning from these folders?")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { confirmedOffer = nil }.disabled(busy) }
                    ToolbarItem(placement: .confirmationAction) { Button("Start learning") { start(reviewed) }.disabled(!canStart(reviewed)) }
                }
            }
            .frame(minWidth: 520, minHeight: 300)
        }
    }

    private var choice: ChiefLearningChoice { ChiefLearningChoice(folders: selected, cap: cap) }

    private func folderRow(_ folder: ChiefHistory.Folder) -> some View {
        Toggle(isOn: Binding { selected.contains(folder.id) } set: { value in
            guard !busy else { return }
            if value { selected.insert(folder.id) } else { selected.remove(folder.id) }
            offer = nil
        }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: folder.name).font(Look.name).foregroundStyle(Look.ink)
                Text(verbatim: folder.folder).font(Look.mono).foregroundStyle(Look.ink3)
                Text("\(folder.provider), \(folder.messages) messages, \(plainDate(folder.first)) to \(plainDate(folder.last))")
                    .font(Look.small).foregroundStyle(Look.ink2).monospacedDigit()
            }
        }
        .toggleStyle(.checkbox).tint(Look.brandFill).disabled(busy || !model.chiefEnabled)
        .accessibilityLabel("Choose \(folder.name) from \(folder.provider)")
    }

    private func scan() {
        busy = true; problem = nil; offer = nil
        Task {
            defer { busy = false }
            do {
                let found = try await model.scanChiefHistory()
                history = found
                selected.removeAll()
            } catch { problem = error.localizedDescription }
        }
    }

    private func price() {
        guard !selected.isEmpty, cap > 0, let history else { return }
        busy = true; problem = nil
        let picked = choice
        let names = history.folders.filter { picked.folders.contains($0.id) }.map(\.folder)
        Task {
            defer { busy = false }
            do {
                let estimate = try await model.estimateChiefLearning(picked, names: names)
                if choice == picked { offer = estimate }
            }
            catch { problem = error.localizedDescription }
        }
    }

    private func canStart(_ reviewed: ChiefLearningOffer) -> Bool {
        !busy && reviewed.choice == choice && reviewed.id == offer?.id && model.canStartChiefLearning(reviewed)
    }

    private func start(_ reviewed: ChiefLearningOffer) {
        guard canStart(reviewed) else { return }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do { try await model.startChiefLearning(reviewed); confirmedOffer = nil; offer = nil }
            catch { problem = error.localizedDescription }
        }
    }
}
#endif
