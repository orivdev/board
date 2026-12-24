import OrivDesign
import SwiftUI

struct MachinesView: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        Screen(title: "Machines", lede: model.board.hub.isEmpty ? nil : "The Board runs on \(model.board.hub).") {
            ProblemBar()
            Panel { ForEach(model.board.machines) { row($0) } }
            if let layer = model.board.layer {
                SectionBox("Oriv Layer", note: "on \(layer.machine)") {
                    LayerJobs(layer: layer)
                    LayerToday(layer: layer)
                }
            }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Machines").toolbarTitleDisplayModeInline()
    }

    private func row(_ m: Machine) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(OrivType.headline).foregroundStyle(Look.ink)
                    if m.state != "away" { Text("\(m.system), \(m.cores) cores. \(m.sessions == 0 ? "Nothing" : "\(m.sessions) \(m.sessions == 1 ? "session" : "sessions")") running").font(OrivType.detail).foregroundStyle(Look.ink3) }
                }
                Spacer()
                switch m.state {
                case "low": Tag("Low on space", symbol: "internaldrive", tone: .warn)
                case "busy": Tag("Busy", symbol: "gauge.with.dots.needle.67percent", tone: .warn)
                case "away": Tag("Not answering", symbol: "wifi.slash", tone: .bad)
                default: Tag("Fine", symbol: "checkmark", tone: .ok)
                }
            }
            if m.state != "away" {
                ViewThatFits {
                    HStack(alignment: .top, spacing: OrivSpacing.xl) { figures(m).frame(minWidth: 130, maxWidth: .infinity, alignment: .leading) }
                    VStack(alignment: .leading, spacing: OrivSpacing.small) { figures(m) }
                }
            }
        }
    }

    @ViewBuilder private func figures(_ m: Machine) -> some View {
        Meter(name: "Processor", value: "\(Int(m.cpu))% used", part: m.cpu / 100)
        Meter(name: "Memory", value: "\(m.memoryFreeGb.formatted(.number.precision(.fractionLength(0)))) GB free", part: m.memoryTotalGb > 0 ? 1 - m.memoryFreeGb / m.memoryTotalGb : 0)
        VStack(alignment: .leading, spacing: 2) {
            Text("Storage").font(OrivType.caption).foregroundStyle(Look.ink3)
            Text("\(Int(m.diskFreeGb)) GB free").font(OrivType.bodyEmphasized).foregroundStyle(m.state == "low" ? Look.warn : Look.ink).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

struct Meter: View {
    var name: String
    var value: String
    var part: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(OrivType.caption).foregroundStyle(Look.ink3)
            Text(value).font(OrivType.bodyEmphasized).foregroundStyle(Look.ink).monospacedDigit()
            Capsule().fill(Look.line).frame(height: 4).overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(Look.brand).frame(width: $0.size.width * min(1, max(0, part))) }
            }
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
            if jobs.isEmpty { Text("No heavy job is running or waiting.").foregroundStyle(Look.ink3) }
            ForEach(Array(jobs.enumerated()), id: \.offset) { _, job in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(job.label) in \(name(job.project))").font(OrivType.headline).foregroundStyle(Look.ink)
                        Text(detail(job)).font(OrivType.detail).foregroundStyle(Look.ink3).monospacedDigit()
                    }
                    Spacer()
                    Tag(state: job.state)
                }
            }
        }
    }

    private func name(_ folder: String) -> String { model.board.projects.first { belongs(folder, to: $0) }?.name ?? folder }

    private func detail(_ job: Layer.Job) -> String {
        let usual = job.usualMs > 0 ? " Usually takes \(job.usualMs.span)." : ""
        return (job.state == "running" ? "Running for \(job.ranMs.span)." : "Waiting for \(job.waitedMs.span).") + usual
    }
}

struct LayerToday: View {
    @Environment(BoardModel.self) private var model
    var layer: Layer

    var body: some View {
        let day = layer.today
        Panel {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.jobs == 0 ? "No heavy jobs yet today" : "\(day.jobs) heavy \(day.jobs == 1 ? "job" : "jobs") today, \(day.waited == 0 ? "none" : "\(day.waited)") had to wait").font(OrivType.headline).foregroundStyle(Look.ink)
                if day.waited > 0 { Text("Longest wait: \(day.longestWaitMs.span), for \(day.longestWait).").font(OrivType.detail).foregroundStyle(Look.ink3) }
                if layer.coresUsable < layer.cores { Text("macOS is allowing only \(layer.coresUsable) of \(layer.cores) cores right now.").font(OrivType.detail).foregroundStyle(Look.warn) }
            }
            ForEach(day.byProject.prefix(6)) { share in
                HStack {
                    Text(model.board.projects.first { belongs(share.project, to: $0) }?.name ?? share.project).foregroundStyle(Look.ink)
                    Spacer()
                    Text("\(share.jobs) \(share.jobs == 1 ? "job" : "jobs"), ran \(share.ranMs.span)\(share.waitedMs >= 5000 ? ", waited \(share.waitedMs.span)" : "")").foregroundStyle(Look.ink3).monospacedDigit()
                }
                .font(OrivType.detail).accessibilityElement(children: .combine)
            }
        }
    }
}
