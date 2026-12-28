import OrivDesign
import SwiftUI

struct MachinesView: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        let attention = model.board.machines.filter { ["low", "away"].contains($0.state) }
        let other = model.board.machines.filter { m in !attention.contains { $0.id == m.id } }
        let title: String = {
            if attention.isEmpty { return "All machines are fine" }
            if attention.count == 1 { return "\(attention[0].name) \(attention[0].state == "low" ? "is low on storage" : "is not answering")" }
            return "\(attention.count) machines need a look"
        }()
        let count = model.board.machines.count
        let lede = model.board.hub.isEmpty ? nil : "The Board runs on \(model.board.hub). \(count) \(count == 1 ? "machine" : "machines") connected."

        Screen(title: title, lede: lede) {
            ProblemBar()
            ForEach(attention) { attentionCard($0) }
            SplitColumns {
                if !other.isEmpty {
                    OpenSection(attention.isEmpty ? "Machines" : "Other machines") {
                        OpenList { ForEach(other) { quietRow($0) } }
                    } trailing: {
                        Text("\(other.count) fine").font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit()
                    }
                }
            } right: {
                if let layer = model.board.layer {
                    OpenSection("Heavy jobs on \(layer.machine)") {
                        VStack(alignment: .leading, spacing: 14) {
                            if !layer.jobs.isEmpty || !layer.outside.isEmpty { LayerJobs(layer: layer) }
                            LayerToday(layer: layer)
                        }
                    } trailing: {
                        Text("Taking turns").font(.subheadline).foregroundStyle(Look.ink3)
                    }
                }
            }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Machines").toolbarTitleDisplayModeInline()
    }

    private func attentionCard(_ m: Machine) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(m.name).font(Look.name).foregroundStyle(Look.ink)
                    statusTag(m.state)
                    Spacer(minLength: 8)
                    if m.state != "away" {
                        Text(specLine(m)).font(.subheadline).foregroundStyle(Look.ink3)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(m.name).font(Look.name).foregroundStyle(Look.ink)
                        statusTag(m.state)
                    }
                    if m.state != "away" {
                        Text(specLine(m)).font(.subheadline).foregroundStyle(Look.ink3)
                    }
                }
            }
            if m.state != "away" {
                #if os(macOS)
                HStack(alignment: .top, spacing: 24) {
                    meters(m).frame(maxWidth: .infinity, alignment: .leading)
                }
                #else
                VStack(alignment: .leading, spacing: 12) {
                    meters(m)
                }
                #endif
            }
        }
        .focusCard(padding: 20)
    }

    private func quietRow(_ m: Machine) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(m.name).font(Look.name).foregroundStyle(Look.ink)
                Spacer()
                statusTag(m.state)
            }
            if m.state != "away" {
                Text(specLine(m)).font(.subheadline).foregroundStyle(Look.ink3)
                HStack(spacing: 14) {
                    Text("CPU \(Int(m.cpu))%")
                    Text("Memory \(memorySummary(m))")
                    Text("\(Int(m.diskFreeGb)) GB free")
                }
                .font(.caption).foregroundStyle(Look.ink2).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func specLine(_ m: Machine) -> String {
        let agents = m.sessions == 0 ? "no agents" : "\(m.sessions) \(m.sessions == 1 ? "agent" : "agents")"
        return "\(m.system), \(m.cores) cores, \(agents) working"
    }

    private func memorySummary(_ m: Machine) -> String {
        guard m.memoryTotalGb > 0 else { return "\(Int(m.memoryFreeGb)) GB free" }
        let used = Int(((m.memoryTotalGb - m.memoryFreeGb) / 1.073741824).rounded())
        let total = Int((m.memoryTotalGb / 1.073741824).rounded())
        return "\(used) of \(total) GB"
    }

    private func statusTag(_ state: String) -> Tag {
        switch state {
        case "low": Tag("Low on storage", symbol: "internaldrive", tone: .warn)
        case "busy": Tag("Busy", symbol: "gauge.with.dots.needle.67percent", tone: .warn)
        case "away": Tag("Not answering", symbol: "wifi.slash", tone: .bad)
        default: Tag("Fine", symbol: "checkmark", tone: .ok)
        }
    }

    @ViewBuilder private func meters(_ m: Machine) -> some View {
        Meter(name: "Processor", value: "\(Int(m.cpu))%", part: m.cpu / 100)
        Meter(name: "Memory", value: memorySummary(m), part: m.memoryTotalGb > 0 ? 1 - m.memoryFreeGb / m.memoryTotalGb : 0)
        Meter(
            name: "Storage",
            value: "\(Int(m.diskFreeGb)) GB free",
            part: m.state == "low" ? 0.94 : 0.4,
            warn: m.state == "low"
        )
    }
}

struct Meter: View {
    var name: String
    var value: String
    var part: Double
    var warn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(Look.ink3)
            Text(value).font(.subheadline.weight(.semibold))
                .foregroundStyle(warn ? Look.warn : Look.ink)
                .monospacedDigit().lineLimit(1)
            Bar(part: part, color: (warn || part > 0.9) ? Look.warn : Look.brandFill)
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
        OpenList {
            ForEach(Array(jobs.enumerated()), id: \.offset) { _, job in
                let projectName = name(job.project)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        ProjectDot(name: projectName, size: 8)
                        Text(projectName).font(Look.name).foregroundStyle(Look.ink)
                        Spacer()
                        Tag(state: job.state)
                    }
                    JobLine(job: job, color: Look.hue(projectName))
                }
            }
            if only == nil, !layer.outside.isEmpty {
                Text("Also running, without asking for a turn: \(layer.outside.joined(separator: ", ")).")
                    .font(.subheadline).foregroundStyle(Look.ink3)
            }
        }
    }

    private func name(_ folder: String) -> String {
        model.board.projects.first { belongs(folder, to: $0) }?.name ?? folder
    }
}

struct LayerToday: View {
    @Environment(BoardModel.self) private var model
    var layer: Layer

    var body: some View {
        let day = layer.today
        VStack(alignment: .leading, spacing: 4) {
            let lead = day.jobs == 0
                ? "No heavy jobs today."
                : "\(day.jobs) heavy \(day.jobs == 1 ? "job" : "jobs") today, \(day.waited == 0 ? "none" : "\(day.waited)") had to wait."
            let extra = day.waited > 0 ? " Longest wait: \(day.longestWaitMs.span), for \(day.longestWait)." : ""
            Text("\(Text(lead).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink))\(Text(extra).font(.subheadline).foregroundStyle(Look.ink2))")
                .fixedSize(horizontal: false, vertical: true)
            if layer.jobs.isEmpty {
                Text("None is running or waiting right now.").font(.subheadline).foregroundStyle(Look.ink3)
            }
            if layer.coresUsable < layer.cores {
                Text("macOS is allowing only \(layer.coresUsable) of \(layer.cores) cores right now.").font(.subheadline).foregroundStyle(Look.warn)
            }
            if !day.byProject.isEmpty {
                OpenList(rowPadding: 8) {
                    ForEach(day.byProject.prefix(6)) { share in
                        HStack {
                            Text(model.board.projects.first { belongs(share.project, to: $0) }?.name ?? share.project).foregroundStyle(Look.ink)
                            Spacer()
                            Text("\(share.jobs) \(share.jobs == 1 ? "job" : "jobs"), ran \(share.ranMs.span)\(share.waitedMs >= 5000 ? ", waited \(share.waitedMs.span)" : "")")
                                .foregroundStyle(Look.ink3).monospacedDigit()
                        }
                        .font(.subheadline).accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}
