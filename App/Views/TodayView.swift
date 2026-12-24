import OrivDesign
import SwiftUI

struct TodayView: View {
    @Environment(BoardModel.self) private var model

    private var heading: String {
        let moving = model.board.projects.filter { ["running", "waiting"].contains($0.state) }.count
        let asks = model.board.needs.count
        let words = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        func say(_ n: Int) -> String { n < words.count ? words[n] : "\(n)" }
        let first = moving == 0 ? "Nothing is moving right now." : "\(say(moving)) \(moving == 1 ? "project is" : "projects are") moving."
        return first + (asks == 0 ? " Nothing needs you." : " \(say(asks)) \(asks == 1 ? "thing needs" : "things need") you.")
    }

    var body: some View {
        Screen(title: heading, lede: Date.now.formatted(date: .complete, time: .omitted)) {
            ProblemBar()
            if !model.board.needs.isEmpty {
                SectionBox("Needs you") { Panel { ForEach(model.board.needs) { NeedRow(need: $0) } } }
            }
            let moving = model.board.projects.filter { ["running", "waiting"].contains($0.state) }
            if !moving.isEmpty {
                SectionBox("Moving now") { Panel { ForEach(moving) { ProjectRow(project: $0) } } }
            }
            if let layer = model.board.layer, !layer.jobs.isEmpty {
                SectionBox("Heavy jobs", note: "Oriv Layer on \(layer.machine)") { LayerJobs(layer: layer) }
            }
            SectionBox("Latest updates") {
                if model.board.updates.isEmpty {
                    Panel { Text("Nothing has finished yet today.").foregroundStyle(Look.ink3) }
                } else {
                    Panel { ForEach(model.board.updates.prefix(12)) { UpdateRow(update: $0) } }
                }
            }
        }
        .refreshable { await model.refresh() }
        .navigationTitle("Today").toolbarTitleDisplayModeInline()
    }
}

extension View {
    func toolbarTitleDisplayModeInline() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

struct UpdateRow: View {
    @Environment(BoardModel.self) private var model
    var update: Update

    var body: some View {
        let project = model.project(update.project)
        NavigationLink(value: Spot.project(update.project)) {
            HStack(alignment: .top, spacing: OrivSpacing.medium) {
                ProjectTile(name: project?.name ?? "?", size: 24)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(project?.name ?? "").font(OrivType.headline).foregroundStyle(Look.ink).lineLimit(1)
                        Spacer(minLength: OrivSpacing.small)
                        Ago(at: update.at)
                    }
                    Text(update.text).font(OrivType.body).foregroundStyle(Look.ink2).lineLimit(3).multilineTextAlignment(.leading)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct NeedRow: View {
    @Environment(BoardModel.self) private var model
    var need: Need
    @State private var chosen: [String: Set<String>] = [:]
    @State private var typed: [String: String] = [:]
    @State private var sending = false

    private var symbol: String {
        switch need.kind {
        case "question": "questionmark.bubble"
        case "machine": "internaldrive"
        case "reply": "arrowshape.turn.up.left"
        case "connection": "link"
        default: "exclamationmark.triangle"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: OrivSpacing.medium) {
            Image(systemName: symbol).foregroundStyle(Look.warn).frame(width: 28, height: 28).background(Look.warnSoft, in: .rect(cornerRadius: OrivRadius.badge)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OrivSpacing.small) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(need.title).font(OrivType.headline).foregroundStyle(Look.ink)
                    let name = model.project(need.project)?.name
                    Text([name, need.detail].compactMap(\.self).joined(separator: ": ")).font(OrivType.detail).foregroundStyle(Look.ink3)
                }
                ForEach(need.questions) { question($0) }
                if need.kind == "question", !need.questions.isEmpty {
                    Button("Send answer") {
                        sending = true
                        Task {
                            _ = await model.attempt { try await model.answer(need, answers) }
                            sending = false
                        }
                    }
                    .buttonStyle(MainButton()).disabled(sending || answers.count < need.questions.count)
                }
                if let thread = need.thread, let session = model.project(need.project)?.sessions.first(where: { $0.at == thread }) {
                    NavigationLink("Open the session", value: session).font(OrivType.detail)
                } else if need.kind == "machine" {
                    NavigationLink("See the machines", value: Spot.machines).font(OrivType.detail)
                }
            }
        }
    }

    private var answers: [String: BoardModel.Answer] {
        var out: [String: BoardModel.Answer] = [:]
        for question in need.questions {
            let own = (typed[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let picks = (question.options ?? []).map { $0.value ?? $0.label }.filter { chosen[question.id]?.contains($0) == true }
            if question.multiSelect == true {
                let all = picks + (own.isEmpty ? [] : [own])
                if !all.isEmpty { out[question.id] = .many(all) }
            } else if let answer = own.isEmpty ? picks.first : own {
                out[question.id] = .one(answer)
            }
        }
        return out
    }

    @ViewBuilder private func question(_ question: Question) -> some View {
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            Text(question.question).font(OrivType.body).foregroundStyle(Look.ink)
            ForEach(question.options ?? [], id: \.self) { option in
                let value = option.value ?? option.label
                let on = chosen[question.id]?.contains(value) == true
                Button {
                    if question.multiSelect == true {
                        chosen[question.id, default: []].formSymmetricDifference([value])
                    } else {
                        chosen[question.id] = [value]
                        typed[question.id] = ""
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.small) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Look.brand : Look.ink3).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.label).font(OrivType.bodyEmphasized).foregroundStyle(Look.ink)
                            if let more = option.description, !more.isEmpty { Text(more).font(OrivType.detail).foregroundStyle(Look.ink3) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            if question.allowCustomAnswer != false {
                TextField("Or write your own answer", text: Binding { typed[question.id] ?? "" } set: { typed[question.id] = $0 }, axis: .vertical).textFieldStyle(.roundedBorder)
            }
        }
    }
}
