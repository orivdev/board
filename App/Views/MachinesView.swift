import OrivDesign
import SwiftUI

struct MachinesView: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        let low = model.board.machines.filter { ["low", "away"].contains($0.state) }
        let sorted = low + model.board.machines.filter { m in !low.contains { $0.id == m.id } }
        Screen(title: low.isEmpty ? "All machines are fine" : low.count == 1 ? "\(low[0].name) \(low[0].state == "low" ? "is low on storage" : "is not answering")" : "\(low.count) machines need a look", lede: model.board.hub.isEmpty ? nil : "The Board runs on \(model.board.hub).") {
            ProblemBar()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: OrivSpacing.medium, alignment: .top)], spacing: OrivSpacing.medium) { ForEach(sorted) { row($0).solidCard() } }
            if let layer = model.board.layer {
                SectionBox("Heavy jobs on \(layer.machine)", note: "Oriv Layer lets builds and big tests take turns, so they don't slow each other down.") {
                    if !layer.jobs.isEmpty || !layer.outside.isEmpty { LayerJobs(layer: layer) }
                    LayerToday(layer: layer)
                }
            }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Machines").toolbarTitleDisplayModeInline()
    }

    private func row(_ m: Machine) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            VStack(alignment: .leading, spacing: 2) { HStack(alignment: .firstTextBaseline) {
                Text(m.name).font(Look.name).foregroundStyle(Look.ink)
                Spacer()
                switch m.state {
                case "low": Tag("Low on storage", symbol: "internaldrive", tone: .warn)
                case "busy": Tag("Busy", symbol: "gauge.with.dots.needle.67percent", tone: .warn)
                case "away": Tag("Not answering", symbol: "wifi.slash", tone: .bad)
                default: Tag("Fine", symbol: "checkmark", tone: .ok)
                }
            }
                if m.state != "away" { Text("\(m.system), \(m.cores) cores. \(m.sessions == 0 ? "No agents" : "\(m.sessions) \(m.sessions == 1 ? "agent" : "agents")") working").font(.subheadline).foregroundStyle(Look.ink3) }
            }
            if m.state != "away" {
                HStack(alignment: .top, spacing: OrivSpacing.large) { figures(m).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }

    @ViewBuilder private func figures(_ m: Machine) -> some View {
        Meter(name: "Processor", value: "\(Int(m.cpu))%", part: m.cpu / 100)
        Meter(name: "Memory", value: m.memoryTotalGb > 0 ? "\(Int(((m.memoryTotalGb - m.memoryFreeGb) / 1.073741824).rounded())) of \(Int((m.memoryTotalGb / 1.073741824).rounded())) GB" : "\(Int(m.memoryFreeGb)) GB free", part: m.memoryTotalGb > 0 ? 1 - m.memoryFreeGb / m.memoryTotalGb : 0)
        VStack(alignment: .leading, spacing: 4) {
            Text("Storage").font(.caption).foregroundStyle(Look.ink3)
            Text("\(Int(m.diskFreeGb)) GB free").font(.subheadline.weight(.semibold)).foregroundStyle(m.state == "low" ? Look.warn : Look.ink).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

struct Meter: View {
    var name: String
    var value: String
    var part: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(Look.ink3)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink).monospacedDigit().lineLimit(1)
            Bar(part: part, color: part > 0.9 ? Look.warn : Look.brand)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LayerJobs: View {
    @Environment(BoardModel.self) private var model
    var layer: Layer
    var only: Project?

    var body: some View {
        let jobs = layer.jobs.filter { job in only.map { belongs(job.project, to: $0) } ?? true }
        Panel {
            ForEach(Array(jobs.enumerated()), id: \.offset) { _, job in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) { Text(name(job.project)).font(Look.name).foregroundStyle(Look.ink); Spacer(); Tag(state: job.state) }
                    JobLine(job: job)
                }
            }
            if only == nil, !layer.outside.isEmpty {
                Text("Also running, without asking for a turn: \(layer.outside.joined(separator: ", ")).").font(.subheadline).foregroundStyle(Look.ink3)
            }
        }
    }

    private func name(_ folder: String) -> String { model.board.projects.first { belongs(folder, to: $0) }?.name ?? folder }
}

struct LayerToday: View {
    @Environment(BoardModel.self) private var model
    var layer: Layer

    var body: some View {
        let day = layer.today
        Panel {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.jobs == 0 ? "No heavy jobs today" : "\(day.jobs) heavy \(day.jobs == 1 ? "job" : "jobs") today, \(day.waited == 0 ? "none" : "\(day.waited)") had to wait").font(Look.name).foregroundStyle(Look.ink)
                if layer.jobs.isEmpty { Text("None is running or waiting right now.").font(.subheadline).foregroundStyle(Look.ink3) }
                if day.waited > 0 { Text("Longest wait: \(day.longestWaitMs.span), for \(day.longestWait).").font(.subheadline).foregroundStyle(Look.ink3) }
                if layer.coresUsable < layer.cores { Text("macOS is allowing only \(layer.coresUsable) of \(layer.cores) cores right now.").font(.subheadline).foregroundStyle(Look.warn) }
            }
            ForEach(day.byProject.prefix(6)) { share in
                HStack {
                    Text(model.board.projects.first { belongs(share.project, to: $0) }?.name ?? share.project).foregroundStyle(Look.ink)
                    Spacer()
                    Text("\(share.jobs) \(share.jobs == 1 ? "job" : "jobs"), ran \(share.ranMs.span)\(share.waitedMs >= 5000 ? ", waited \(share.waitedMs.span)" : "")").foregroundStyle(Look.ink3).monospacedDigit()
                }
                .font(.subheadline).accessibilityElement(children: .combine)
            }
        }
    }
}
