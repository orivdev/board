import OrivDesign
import SwiftUI

struct TodayView: View {
    @Environment(BoardModel.self) private var model
    @State private var allNeeds = false
    @State private var columns = 1

    private var heading: String {
        let asks = model.board.needs.count
        if asks == 0, let chief = model.board.chief, chief.on, chief.waiting > 0 { return "Nothing urgent" }
        let words = ["", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        return asks == 0 ? "Nothing needs you" : "\(asks < words.count ? words[asks] : "\(asks)") \(asks == 1 ? "thing needs" : "things need") you"
    }

    var body: some View {
        let board = model.board
        let start = Calendar.current.startOfDay(for: .now).timeIntervalSince1970 * 1000
        let worked = board.projects.filter { p in p.spans.contains { $0.count == 2 && $0[1] >= start } || p.shipped.contains { $0.at >= start } }
        let working = board.projects.filter { $0.state == "running" }, waiting = board.projects.filter { $0.state == "waiting" }
        let idle = board.projects.filter { !$0.isMoving && $0.state != "quiet" }
        let shipped = board.projects.flatMap { p in p.shipped.filter { $0.at >= start }.map { (p, $0) } }.sorted { $0.1.at > $1.1.at }
        // A phone shows less of each, so the day is close to the top.
        let most = columns == 0 ? 2 : 3
        Screen(title: heading, lede: [(working.count, "working"), (waiting.count, "waiting"), (idle.count, "idle")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")) {
            ProblemBar()
            if let chief = board.chief { ChiefTodayCard(chief: chief) }
            Columns {
                if !board.needs.isEmpty {
                    SectionBox("Needs you") {
                        ForEach(board.needs.prefix(allNeeds ? 50 : most)) { NeedRow(need: $0).askCard() }
                        if board.needs.count > most { Button(allNeeds ? "Show fewer" : "Show all \(board.needs.count)") { withAnimation(.snappy) { allNeeds.toggle() } }.buttonStyle(.glass) }
                    }
                }
            } lead: {
                if !worked.isEmpty { SectionBox("The day so far") { DayStrip(projects: worked) } trailing: { Freshness() } }
            } main: {
                if !working.isEmpty { SectionBox("Working now") { CardGrid(projects: working, columns: max(1, columns)) } }
                if !waiting.isEmpty { SectionBox("Waiting", note: "For a background job or for an answer") { CardGrid(projects: waiting, columns: max(1, columns)) } }
                if !idle.isEmpty { SectionBox("Idle") { Panel { ForEach(idle) { ProjectRow(project: $0) } } } }
            } side: {
                if !shipped.isEmpty { SectionBox("\(shipped.count) shipped today") { ShippedList(items: shipped, limit: 3) } }
            }
            .onGeometryChange(for: Int.self) { $0.size.width > 900 ? 2 : $0.size.width > 500 ? 1 : 0 } action: { columns = $0 }
        }
        .refreshable { await model.refresh() }
        .navigationTitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))).toolbarTitleDisplayModeInline()
    }
}

/// When the picture was last read.
struct Freshness: View {
    @Environment(BoardModel.self) private var model
    var body: some View {
        if model.board.at > 0 { HStack(spacing: 3) { Text("Updated").font(.caption).foregroundStyle(Look.ink3); Ago(at: model.board.at) }.accessibilityElement(children: .combine) }
    }
}

struct NeedRow: View {
    @Environment(BoardModel.self) private var model
    var need: Need
    var showsProject = true
    @State private var chosen: [String: Set<String>] = [:]
    @State private var typed: [String: String] = [:]
    @State private var sending = false

    private var symbol: String {
        switch need.kind {
        case "question": "questionmark.bubble"
        case "machine": "internaldrive"
        case "reply": "arrowshape.turn.up.left"
        case "task": "checklist"
        case "connection": "link"
        default: "exclamationmark.triangle"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: OrivSpacing.medium) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Look.warn).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OrivSpacing.small) {
                VStack(alignment: .leading, spacing: 2) {
                    if showsProject, let name = model.project(need.project)?.name { Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Look.warn) }
                    Text(need.title).font(Look.name).foregroundStyle(Look.ink)
                    if !need.detail.isEmpty { Text(need.detail.prefix(1).uppercased() + need.detail.dropFirst()).font(.subheadline).foregroundStyle(Look.ink2).lineLimit(6) }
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
                    .mainButton().disabled(sending || answers.count < need.questions.count)
                }
                let session = model.project(need.project)?.sessions.first { $0.at == need.thread }
                if need.kind == "task", let project = model.project(need.project), let item = project.tasks.first(where: { need.id == "task:\($0.id)" }) {
                    HStack {
                        if let session { NavigationLink("Reply", value: session) } else if showsProject { NavigationLink("Open project", value: Spot.project(project.id)) }
                        Button("Mark as done") { withAnimation(.snappy) { model.change(project, "state", item, state: "done") } }
                    }
                    .buttonStyle(.glass)
                } else if let session {
                    NavigationLink(need.kind == "reply" ? "Reply" : "Open", value: session).buttonStyle(.glass)
                } else if need.kind == "machine" {
                    NavigationLink("See machines", value: Spot.machines).buttonStyle(.glass)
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
            Text(question.question).font(.body).foregroundStyle(Look.ink)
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
                            Text(option.label).font(.body.weight(.semibold)).foregroundStyle(Look.ink)
                            if let more = option.description, !more.isEmpty { Text(more).font(.subheadline).foregroundStyle(Look.ink3) }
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
