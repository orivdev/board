import LocalAuthentication
import OrivDesign
import SwiftUI

struct ConnectView: View {
    @Environment(BoardModel.self) private var model
    @State private var address = ""
    @State private var code = ""
    @State private var problem: String?
    @State private var working = false
    #if os(iOS)
    @State private var cloud = Cloud.container != nil
    #else
    @State private var cloud = false
    #endif

    var body: some View {
        Screen(title: "Connect to your Board", lede: "The Board is a small program on one of your machines that's always on. This device only needs its address and a one-time code.", width: 480, centered: true) {
            VStack(alignment: .leading, spacing: OrivSpacing.large) {
                if Cloud.container != nil {
                    Picker("Connect", selection: $cloud) {
                        Text("Through iCloud").tag(true)
                        Text("Directly").tag(false)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                if cloud {
                    Text("Works anywhere. One of your Macs passes messages to the Board, using the same Apple account as this device.").font(.subheadline).foregroundStyle(Look.ink3)
                } else {
                    field("Address", "macserver.example.ts.net:8443", $address)
                }
                VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                    field("Code", "ABCD-EFGH", $code)
                    Text("On a connected device: Settings, Connect another device. For the first one, run `oriv-board pair` on the Board's machine.").font(.subheadline).foregroundStyle(Look.ink3).fixedSize(horizontal: false, vertical: true)
                }
                if let problem = problem ?? model.problem { Text(problem).foregroundStyle(Look.bad) }
                Button {
                    working = true
                    problem = nil
                    Task {
                        do {
                            if cloud { try await model.pairThroughCloud(code: code, name: deviceName) } else { try await model.pair(address: address, code: code, name: deviceName) }
                        } catch { problem = error.localizedDescription }
                        working = false
                    }
                } label: { if working { ProgressView().controlSize(.small) } else { Text("Connect") } }
                    .mainButton().disabled((address.isEmpty && !cloud) || code.isEmpty || working).keyboardShortcut(.defaultAction)
            }
            .solidCard()
        }
        .onOpenURL { url in
            // oriv-board://pair?address=…&code=… fills the form in; you still choose Connect.
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let given = items.first(where: { $0.name == "address" })?.value { address = given; cloud = false }
            code = items.first { $0.name == "code" }?.value ?? code
        }
    }

    private func field(_ title: String, _ example: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.xs) {
            Text(title).font(Look.name).foregroundStyle(Look.ink)
            TextField(title, text: text, prompt: Text(example)).textFieldStyle(.roundedBorder).autocorrectionDisabled().accessibilityLabel(title)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }
    }

    private var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.name
        #endif
    }
}

struct SettingsView: View {
    @Environment(BoardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var settings = BoardSettings()
    @AppStorage("lock") private var lock = true
    @State private var leaving = false
    @State private var devices: [String] = []
    @State private var code: String?
    @State private var removing: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Chats") {
                    Picker("New chats use", selection: $settings.chatAgent) {
                        ForEach(model.board.agents) { choice in
                            ForEach(choice.models) { Text("\(agentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                        }
                    }
                }
                Section {
                    Picker("Summaries are written by", selection: $settings.summaryAgent) { ForEach(["claude", "codex", "antigravity"], id: \.self) { Text(agentName($0)).tag($0) } }
                    Toggle("Keep summaries up to date", isOn: $settings.autoSummaries)
                    if let today = model.board.settings.summaryDollarsToday, let month = model.board.settings.summaryDollarsThisMonth {
                        LabeledContent("Claude summary cost", value: "\(chiefCost(today)) today · \(chiefCost(month)) this month")
                        Text("Project summaries are outside the Chief’s limits.").font(.subheadline).foregroundStyle(Look.ink3)
                    }
                } header: { Text("Summaries") } footer: { Text("When this is on, the Board reads a working project every half hour, and any project soon after it finishes something. Each summary uses a little of that agent's allowance. Today: \(model.board.settings.summariesToday) of at most \(model.board.settings.summaryLimit)\(model.board.settings.tokensToday > 0 ? ", about \(Int(model.board.settings.tokensToday / 1000)) thousand tokens" : "").") }
                #if os(iOS)
                Section { Toggle("Ask for Face ID", isOn: $lock) } footer: { Text("Oriv Board can start work on your machines, so it locks when you leave it.") }
                #endif
                #if os(macOS)
                if Cloud.container != nil, !model.throughCloud {
                    Section {
                        Toggle("Pass messages on for my iPhone", isOn: Bindable(model).relaying)
                        if let problem = model.relayProblem { Text(problem).foregroundStyle(Look.warn) }
                    } header: { Text("iCloud link") } footer: { Text("While Oriv Board is open on this Mac, your other devices can reach the Board through your private iCloud storage, without Tailscale.") }
                }
                #endif
                Section {
                    if let code {
                        LabeledContent("Code") { Text(code).font(.title2.monospaced()).textSelection(.enabled).accessibilityLabel(code.map(String.init).joined(separator: " ")) }
                    } else {
                        Button("Connect another device") { Task { await model.attempt { code = try await model.newCode() } } }
                    }
                    ForEach(devices, id: \.self) { device in
                        HStack {
                            Text(device)
                            Spacer()
                            Button("Remove", role: .destructive) { removing = device }.buttonStyle(.borderless).foregroundStyle(Look.bad)
                        }
                    }
                } header: { Text("Devices") } footer: { if code != nil { Text("Open Oriv Board on the other device and enter this code. It works once, for 10 minutes.") } }
                if model.board.chief != nil {
                    Section {
                        NavigationLink("Chief of staff") { ChiefSettingsView() }
                    }
                }
                Section("Board") {
                    LabeledContent("Runs on", value: model.board.hub)
                    LabeledContent("Address", value: model.address)
                    Button("Disconnect this device", role: .destructive) { leaving = true }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Look.canvas).navigationTitle("Settings").toolbarTitleDisplayModeInline()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { save() } } }
            .confirmationDialog("Disconnect this device?", isPresented: $leaving) { Button("Disconnect", role: .destructive) { dismiss(); model.disconnect() } } message: { Text("You'll need a new code to connect again.") }
            .confirmationDialog("Remove \(removing ?? "this device")?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { device in
                Button("Remove", role: .destructive) { Task { await model.attempt { try await model.forget(device); devices = try await model.devices() } } }
            } message: { _ in Text("It can't see or steer your projects until you connect it again.") }
        }
        #if os(macOS)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 480, idealHeight: 780)
        #endif
        .onAppear { settings = model.board.settings }
        .task { devices = (try? await model.devices()) ?? [] }
    }

    private func save() {
        Task { if await model.attempt({ try await model.save(settings) }) { dismiss() } }
    }
}

#if os(iOS)
/// Hides the app behind Face ID, or the passcode, whenever it has been away.
struct AppLock<Content: View>: View {
    @AppStorage("lock") private var lock = true
    @Environment(\.scenePhase) private var phase
    @ViewBuilder var content: Content
    @State private var open = false
    @State private var asking = false

    var body: some View {
        content
            .allowsHitTesting((!lock || open) && phase == .active)
            .accessibilityHidden((lock && !open) || phase != .active)
            .overlay {
                if lock && !open {
                    VStack(spacing: OrivSpacing.large) {
                        Image(systemName: "lock").font(.largeTitle).foregroundStyle(Look.brand)
                        Button("Unlock") { Task { await ask() } }.mainButton()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.canvas).ignoresSafeArea()
                } else if phase != .active {
                    Look.canvas.ignoresSafeArea()
                }
            }
            .onChange(of: phase, initial: true) { _, now in
                if now == .background { open = false }
                if now == .active, lock, !open { Task { await ask() } }
            }
    }

    private func ask() async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        let context = LAContext()
        // A device without a passcode has nothing to ask for.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { open = true; return }
        open = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "See and steer your projects")) ?? false
    }
}
#endif
