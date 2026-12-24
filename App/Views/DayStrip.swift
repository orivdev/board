import OrivDesign
import SwiftUI

/// The day as strands: thick where a project's agents worked, a ring where something shipped.
struct DayStrip: View {
    var projects: [Project]
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var row: CGFloat = 34

    private var wide: Bool { width > 560 }
    private var label: CGFloat { wide ? 158 : 116 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let from = start(now)
            let length = max(3600, now.timeIntervalSince(from))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(projects) { project in
                    NavigationLink(value: Spot.project(project.id)) { strand(project, from: from, length: length) }
                        .buttonStyle(.plain).accessibilityLabel(spoken(project, from: from))
                }
                hours(from: from, length: length)
                key
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .solidCard()
    }

    private var key: some View {
        HStack(spacing: OrivSpacing.large) {
            HStack(spacing: 6) { Capsule().fill(Look.ink3).frame(width: 20, height: 7); Text("Worked") }
            HStack(spacing: 6) { ring(Look.ink3, 1); Text("Shipped") }
        }
        .font(.caption).foregroundStyle(Look.ink3).padding(.leading, label).padding(.top, OrivSpacing.medium).accessibilityHidden(true)
    }

    /// The hour the day's first work began, so a quiet night takes no room.
    private func start(_ now: Date) -> Date {
        let midnight = Calendar.current.startOfDay(for: now)
        let times = projects.flatMap { p in p.spans.compactMap(\.first) + p.shipped.map(\.at) }.map { Date(timeIntervalSince1970: $0 / 1000) }
        let first = projects.contains { $0.spans.contains { $0.count == 2 && $0[0] / 1000 < midnight.timeIntervalSince1970 && $0[1] / 1000 > midnight.timeIntervalSince1970 } } ? midnight : times.filter { $0 >= midnight }.min() ?? midnight
        return Calendar.current.dateInterval(of: .hour, for: first)?.start ?? midnight
    }

    private func strand(_ project: Project, from: Date, length: Double) -> some View {
        let color = Look.hue(project.name)
        return HStack(spacing: 0) {
            HStack(spacing: OrivSpacing.small) {
                if wide { ProjectTile(name: project.name, size: 22) }
                Text(project.name).font(wide ? .subheadline.weight(.medium) : .caption.weight(.medium)).foregroundStyle(Look.ink).lineLimit(wide ? 1 : 2)
            }
            .padding(.trailing, OrivSpacing.small).frame(width: label, alignment: .leading)
            GeometryReader { space in
                let width = space.size.width
                let place = { (time: Double) in min(1, max(0, (time / 1000 - from.timeIntervalSince1970) / length)) * width }
                ZStack(alignment: .leading) {
                    Capsule().fill(Look.track).frame(height: 2)
                    ForEach(project.spans.filter { $0.count == 2 && $0[1] / 1000 >= from.timeIntervalSince1970 }, id: \.self) { span in
                        let start = place(span[0]), end = place(span[1])
                        // A few minutes stay a dot, so they don't look like an hour.
                        Capsule().fill(color.gradient).frame(width: max(7, end - start), height: 7).offset(x: min(start, width - 7))
                    }
                    ForEach(rings(project, from: from, place: place), id: \.x) { mark in
                        let size: CGFloat = mark.count > 1 ? 16 : 12
                        ring(color, mark.count).offset(x: min(max(0, mark.x - size / 2), width - size))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: row).contentShape(.rect)
    }

    /// Rings that would touch become one with a number in it.
    private func rings(_ project: Project, from: Date, place: (Double) -> CGFloat) -> [(x: CGFloat, count: Int)] {
        var out: [(x: CGFloat, count: Int)] = []
        for x in project.shipped.filter({ $0.at / 1000 >= from.timeIntervalSince1970 }).map({ place($0.at) }).sorted() {
            if let last = out.last, x - last.x < 22 { out[out.count - 1].count += 1 } else { out.append((x, 1)) }
        }
        return out
    }

    private func ring(_ color: Color, _ count: Int) -> some View {
        Circle().fill(Look.surface).overlay { Circle().strokeBorder(color, lineWidth: 2.5) }.background { Circle().fill(Look.surface).padding(-1.5) }
            .overlay { if count > 1 { Text("\(count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Look.ink) } }
            .frame(width: count > 1 ? 16 : 12, height: count > 1 ? 16 : 12)
    }

    private func hours(from: Date, length: Double) -> some View {
        let total = length / 3600
        let step = total > (wide ? 14 : 8) ? 4 : total > (wide ? 7 : 4) ? 2 : 1
        return GeometryReader { space in
            let width = space.size.width - label
            ForEach(Array(stride(from: 0, to: Int(total.rounded(.up)), by: step)), id: \.self) { hour in
                let x = Double(hour) / total * width
                // Leave room for "Now" at the end.
                if x < width - 52 {
                    Text(from.addingTimeInterval(Double(hour) * 3600), format: .dateTime.hour()).fixedSize().position(x: label + max(14, x), y: 8)
                }
            }
            Text("Now").fontWeight(.semibold).fixedSize().position(x: label + width - 12, y: 8)
        }
        .font(.caption2).foregroundStyle(Look.ink3)
        .frame(height: 16).padding(.top, 2).accessibilityHidden(true)
    }

    private func spoken(_ project: Project, from: Date) -> String {
        let start = from.timeIntervalSince1970 * 1000
        let worked = project.spans.filter { $0.count == 2 && $0[1] >= start }.reduce(0) { $0 + $1[1] - max(start, $1[0]) }
        let shipped = project.shipped.count { $0.at >= start }
        return "\(project.name). Worked about \(worked.span) today, \(shipped) shipped."
    }
}

/// What was merged or released, newest first.
struct ShippedList: View {
    @Environment(BoardModel.self) private var model
    var items: [(Project, Shipped)]
    var showsProject = true
    var limit = 6
    @State private var all = false

    var body: some View {
        Panel {
            ForEach(items.prefix(all ? 60 : limit), id: \.1.id) { project, item in
                HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.medium) {
                    Image(systemName: item.kind == "release" ? "shippingbox.fill" : "checkmark.circle.fill").foregroundStyle(Look.hue(project.name)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let url = URL(string: item.url), url.scheme == "https" {
                            Link(destination: url) {
                                HStack(alignment: .firstTextBaseline) { Text(item.words).font(.subheadline.weight(.medium)).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.leading); Spacer(minLength: OrivSpacing.small); Away() }.contentShape(.rect)
                            }
                            .help("Open on GitHub")
                        }
                        HStack(spacing: 4) {
                            if showsProject { Text(project.name).font(.caption).foregroundStyle(Look.ink3) }
                            if item.kind == "release" { Text("released").font(.caption).foregroundStyle(Look.ink3) }
                            Ago(at: item.at)
                        }
                    }
                }
            }
            if items.count > limit { Button(all ? "Show fewer" : "Show all \(items.count)") { withAnimation(.snappy) { all.toggle() } }.buttonStyle(.borderless).font(.subheadline.weight(.medium)) }
        }
    }
}
