import LocalAuthentication
import OrivDesign
import SwiftUI

struct ConnectView: View {
    @Environment(BoardModel.self) private var model
    @State var address = ""
    @State var code = ""
    @State private var problem: String?
    @State private var working = false
    #if os(iOS)
    @State private var cloud = Cloud.container != nil
    #else
    @State private var cloud = false
    #endif

    var body: some View {
        Screen(title: "", width: 460, wideCap: false, centered: true) {
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 14).fill(Look.brandFill).frame(width: 52, height: 52)
                    .overlay { Image(systemName: "sun.max").font(.title2).foregroundStyle(.white) }.accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Connect to your Board").font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    Text("The Board runs on one machine that stays on. Enter its address and a one-time code to pair this device.")
                        .font(Look.secondary).foregroundStyle(Look.ink2).fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 16) {
                    if Cloud.container != nil {
                        Picker("Connect", selection: $cloud) {
                            Text("Through iCloud").tag(true)
                            Text("Directly").tag(false)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    if cloud {
                        Text("Works anywhere. One of your Macs passes messages to the Board, using the same Apple account as this device.")
                            .font(Look.secondary).foregroundStyle(Look.ink3).fixedSize(horizontal: false, vertical: true)
                    } else {
                        InputField(title: "Address", label: "Address", placeholder: "server.example.ts.net:8443", text: $address, monospaced: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        InputField(title: "One-time code", label: "Code", placeholder: "ABCD-EFGH", text: $code, monospaced: true)
                        Text("From a connected device: Settings, Connect another device. For the first device, run oriv-board pair on the Board's machine.")
                            .font(Look.small).foregroundStyle(Look.ink3).fixedSize(horizontal: false, vertical: true)
                    }
                    if let problem = problem ?? model.problem { Text(problem).font(Look.secondary).foregroundStyle(Look.bad) }
                    Button {
                        working = true; problem = nil
                        Task {
                            do {
                                if cloud { try await model.pairThroughCloud(code: code, name: deviceName) }
                                else { try await model.pair(address: address, code: code, name: deviceName) }
                            } catch { problem = error.localizedDescription }
                            working = false
                        }
                    } label: {
                        #if os(iOS)
                        Group { if working { ProgressView().controlSize(.small) } else { Text("Connect") } }.frame(maxWidth: .infinity, minHeight: 35)
                        #else
                        Group { if working { ProgressView().controlSize(.small) } else { Text("Connect") } }.frame(maxWidth: .infinity)
                        #endif
                    }
                    .mainButton()
                    .disabled((address.isEmpty && !cloud) || code.isEmpty || working)
                    .keyboardShortcut(.defaultAction)
                }
                .focusCard(padding: 22)
            }
        }
        .onOpenURL { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let given = items.first(where: { $0.name == "address" })?.value { address = given; cloud = false }
            code = items.first { $0.name == "code" }?.value ?? code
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
    var isSheet = false
    #if DEBUG
    let sampleDevices: [String]?
    #endif

    @State private var settings = BoardSettings()
    @State private var loaded = false
    @State private var leaving = false
    @State private var devices: [String] = []
    @State private var code: String?
    @State private var removing: String?

    #if DEBUG
    init(isSheet: Bool = false, sampleSettings: BoardSettings? = nil, sampleDevices: [String]? = nil) {
        self.isSheet = isSheet; self.sampleDevices = sampleDevices
        if let sampleSettings { _settings = State(initialValue: sampleSettings); _loaded = State(initialValue: true) }
        if let sampleDevices { _devices = State(initialValue: sampleDevices) }
    }
    #endif

    var body: some View {
        Group { if isSheet { NavigationStack { page } } else { page } }
            .onAppear { settings = model.board.settings; loaded = true }
            .task {
                #if DEBUG
                if let sampleDevices { devices = sampleDevices; return }
                #endif
                devices = (try? await model.devices()) ?? []
            }
            .onChange(of: model.settingsProblem) { _, problem in
                if problem != nil && !isSheet { settings = model.board.settings }
            }
    }

    private var page: some View {
        Screen(title: "Settings") {
            ProblemBar()
            if let problem = model.settingsProblem, !isSheet { AlertBanner(text: problem) }
            SplitColumns {
                chatsSection
                summariesSection
                #if os(iOS)
                securitySection
                #endif
                #if os(macOS)
                if Cloud.container != nil, !model.throughCloud { cloudSection }
                #endif
            } right: {
                devicesSection
                if model.board.chief != nil { chiefSection }
                boardSection
            }
        }
        .toolbar {
            if isSheet { ToolbarItem(placement: .confirmationAction) { Button("Done") { saveAndDismiss() } } }
        }
        .confirmationDialog("Disconnect this device?", isPresented: $leaving) {
            Button("Disconnect", role: .destructive) { if isSheet { dismiss() }; model.disconnect() }
        } message: { Text("You'll need a new code to connect again.") }
        .confirmationDialog("Remove \(removing ?? "this device")?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { device in
            Button("Remove", role: .destructive) { Task { await model.attempt { try await model.forget(device); devices = try await model.devices() } } }
        } message: { _ in Text("It can't see or steer your projects until you connect it again.") }
    }

    private var chatsSection: some View {
        OpenSection("Chats") {
            OpenList(rowPadding: 10) {
                LabeledRow("New chats use") {
                    Picker("New chats use", selection: setting(\.chatAgent)) {
                        ForEach(model.board.agents) { choice in
                            #if os(iOS)
                            ForEach(choice.models) { Text("\(shortAgentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                            #else
                            ForEach(choice.models) { Text("\(agentName(choice.instanceId)): \($0.name)").tag(Optional(Agent(instanceId: choice.instanceId, model: $0.id))) }
                            #endif
                        }
                    }.labelsHidden().tint(Look.ink).fixedSize()
                }
            }
        }
    }

    private var summariesSection: some View {
        let boardSettings = model.board.settings
        return OpenSection("Summaries") {
            OpenList(rowPadding: 10) {
                LabeledRow("Written by") {
                    Picker("Written by", selection: setting(\.summaryAgent)) {
                        ForEach(["claude", "codex", "antigravity"], id: \.self) { Text(agentName($0)).tag($0) }
                    }.labelsHidden().tint(Look.ink).fixedSize()
                }
                SwitchRow(title: "Keep summaries up to date", note: "Updates active projects every 30 min", isOn: setting(\.autoSummaries))
                if let today = boardSettings.summaryDollarsToday, let month = boardSettings.summaryDollarsThisMonth {
                    #if os(iOS)
                    LabeledRow("Summary cost", value: "\(chiefCost(today)) today, \(chiefCost(month)) month")
                    #else
                    LabeledRow("Claude summary cost", value: "\(chiefCost(today)) today, \(chiefCost(month)) this month")
                    #endif
                }
            }
            Text("\(boardSettings.summariesToday) of \(boardSettings.summaryLimit) summaries today\(boardSettings.tokensToday > 0 ? ", about \(Int(boardSettings.tokensToday / 1000)) thousand tokens" : ""). Project summaries are outside the Chief's limits.")
                .font(Look.small).foregroundStyle(Look.ink3).padding(.top, 4)
        }
    }

    #if os(iOS)
    private var securitySection: some View {
        OpenSection("Security") {
            OpenList(rowPadding: 10) { SwitchRow(title: "Ask for Face ID", note: "Locks the app when you leave it", isOn: Bindable(model).useAppLock) }
        }
    }
    #endif

    #if os(macOS)
    private var cloudSection: some View {
        OpenSection("iCloud link") {
            OpenList(rowPadding: 10) {
                SwitchRow(title: "Pass messages on for my iPhone", note: "Reaches the Board through your private iCloud", isOn: Bindable(model).relaying)
                if let problem = model.relayProblem { Text(problem).font(Look.secondary).foregroundStyle(Look.warn) }
            }
        }
    }
    #endif

    private var devicesSection: some View {
        OpenSection("Devices") {
            OpenList(rowPadding: 10) {
                if let code {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Code").font(Look.body).foregroundStyle(Look.ink3)
                            Spacer()
                            Text(code).font(.title3.monospaced().weight(.semibold)).foregroundStyle(Look.ink)
                                .textSelection(.enabled).accessibilityLabel(code.map(String.init).joined(separator: " "))
                        }
                        Text("Open Oriv Board on the other device and enter this code. It works once, for 10 minutes.").font(Look.small).foregroundStyle(Look.ink3)
                    }
                } else {
                    #if os(iOS)
                    Button("Connect another device", systemImage: "plus") { Task { await model.attempt { code = try await model.newCode() } } }
                        .buttonStyle(.plain).foregroundStyle(Look.brand).font(Look.body.weight(.semibold))
                    #endif
                }
                ForEach(devices, id: \.self) { device in
                    LabeledRow(device) {
                        Button("Remove", role: .destructive) { removing = device }
                            .buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.bad)
                    }
                }
            }
        } trailing: {
            #if os(macOS)
            if code == nil { Button("Connect another device") { Task { await model.attempt { code = try await model.newCode() } } }.secondaryButton() }
            #endif
        }
    }

    private var chiefSection: some View {
        OpenSection("Chief of staff") {
            OpenList(rowPadding: 10) {
                NavigationLink { ChiefSettingsView() } label: {
                    LabeledRow("Chief settings", note: "Schedule, limits, sites, and API key") { Chevron() }.contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var boardSection: some View {
        OpenSection("Board") {
            OpenList(rowPadding: 10) {
                LabeledRow("Runs on", value: model.board.hub)
                LabeledRow("Address", value: model.address, monospaced: true)
                Button("Disconnect this device", role: .destructive) { leaving = true }
                    .buttonStyle(.plain).foregroundStyle(Look.bad).font(Look.body.weight(.medium))
            }
        }
    }

    private func setting<Value>(_ key: WritableKeyPath<BoardSettings, Value>) -> Binding<Value> {
        Binding { settings[keyPath: key] } set: { value in
            guard loaded else { return }
            settings[keyPath: key] = value
            if !isSheet { model.saveLatestSettings(settings) }
        }
    }

    private func saveAndDismiss() {
        Task { if await model.attempt({ try await model.save(settings) }) { dismiss() } }
    }
}

#if os(iOS)
struct AppLock<Content: View>: View {
    @Environment(BoardModel.self) private var model
    private var lock: Bool { model.useAppLock }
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
        asking = true; defer { asking = false }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { open = true; return }
        open = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "See and steer your projects")) ?? false
    }
}
#endif
