import OrivDesign
import SwiftUI

/// The day as open strands on Look.canvas: bars where agents worked, hollow rings where something shipped.
struct DayStrip: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var projects: [Project]
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var row: CGFloat = 26

    private var wide: Bool { width > 420 }
    private var label: CGFloat { wide ? 96 : 84 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let from = start(now)
            let length = max(3600, now.timeIntervalSince(from))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(projects) { project in
                    NavigationLink(value: Spot.project(project.id)) {
                        if typeSize.isAccessibilitySize {
                            Text(spoken(project, from: from)).font(Look.body).foregroundStyle(Look.ink)
                                .fixedSize(horizontal: false, vertical: true).padding(.vertical, 6)
                        } else { strand(project, from: from, length: length) }
                    }
                        .buttonStyle(.plain).accessibilityLabel(spoken(project, from: from))
                }
                if !typeSize.isAccessibilitySize { hours(from: from, length: length) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func start(_ now: Date) -> Date {
        let midnight = Calendar.current.startOfDay(for: now)
        let times = projects.flatMap { p in p.spans.compactMap(\.first) + p.shipped.map(\.at) }.map { Date(timeIntervalSince1970: $0 / 1000) }
        let first = projects.contains { $0.spans.contains { $0.count == 2 && $0[0] / 1000 < midnight.timeIntervalSince1970 && $0[1] / 1000 > midnight.timeIntervalSince1970 } } ? midnight : times.filter { $0 >= midnight }.min() ?? midnight
        return Calendar.current.dateInterval(of: .hour, for: first)?.start ?? midnight
    }

    private func strand(_ project: Project, from: Date, length: Double) -> some View {
        let color = Look.hue(project.name)
        return HStack(spacing: 10) {
            Text(project.name).font(Look.small.weight(.medium)).foregroundStyle(Look.ink2)
                .lineLimit(1).frame(width: label, alignment: .leading)
            GeometryReader { space in
                let width = space.size.width
                let place = { (time: Double) in min(1, max(0, (time / 1000 - from.timeIntervalSince1970) / length)) * width }
                ZStack(alignment: .leading) {
                    Capsule().fill(Look.track).frame(height: 2)
                    ForEach(project.spans.filter { $0.count == 2 && $0[1] / 1000 >= from.timeIntervalSince1970 }, id: \.self) { span in
                        let start = place(span[0]), end = place(span[1])
                        Capsule().fill(color).frame(width: max(6, end - start), height: 6).offset(x: min(start, width - 6))
                    }
                    ForEach(rings(project, from: from, place: place), id: \.x) { mark in
                        let size: CGFloat = mark.count > 1 ? 15 : 11
                        ring(color, mark.count).offset(x: min(max(0, mark.x - size / 2), width - size))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: row).contentShape(.rect)
    }

    private func rings(_ project: Project, from: Date, place: (Double) -> CGFloat) -> [(x: CGFloat, count: Int)] {
        var out: [(x: CGFloat, count: Int)] = []
        for x in project.shipped.filter({ $0.at / 1000 >= from.timeIntervalSince1970 }).map({ place($0.at) }).sorted() {
            if let last = out.last, x - last.x < 20 { out[out.count - 1].count += 1 } else { out.append((x, 1)) }
        }
        return out
    }

    private func ring(_ color: Color, _ count: Int) -> some View {
        Circle().fill(Look.canvas).overlay { Circle().strokeBorder(color, lineWidth: 2.5) }
            .background { Circle().fill(Look.canvas).padding(-1.5) }
            .overlay { if count > 1 { Text("\(count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Look.ink) } }
            .frame(width: count > 1 ? 15 : 11, height: count > 1 ? 15 : 11)
    }

    private func hours(from: Date, length: Double) -> some View {
        let total = length / 3600
        let step = total > (wide ? 12 : 8) ? 4 : total > (wide ? 6 : 4) ? 2 : 1
        return GeometryReader { space in
            let lead = label + 10
            let width = max(1, space.size.width - lead)
            ZStack(alignment: .leading) {
                Text(Look.clock(from)).fixedSize().padding(.leading, lead)
                ForEach(Array(stride(from: step, to: Int(total.rounded(.up)), by: step)), id: \.self) { hour in
                    let x = Double(hour) / total * width
                    if x > 58, x < width - 58 {
                        Text(Look.clock(from.addingTimeInterval(Double(hour) * 3600)))
                            .fixedSize().position(x: lead + x, y: 8)
                    }
                }
                Text("Now").fontWeight(.semibold).foregroundStyle(Look.ink).fixedSize()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
        .frame(height: 16).padding(.top, 5).accessibilityHidden(true)
    }

    private func spoken(_ project: Project, from: Date) -> String {
        let start = from.timeIntervalSince1970 * 1000
        let worked = project.spans.filter { $0.count == 2 && $0[1] >= start }.reduce(0) { $0 + $1[1] - max(start, $1[0]) }
        let shipped = project.shipped.count { $0.at >= start }
        return "\(project.name). Worked about \(worked.span) today, \(shipped) shipped."
    }
}

/// Merged or released work, resting directly on Look.canvas.
struct ShippedList: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    var items: [(Project, Shipped)]
    var showsProject = true
    var limit = 6
    @State private var all = false

    var body: some View {
        OpenList(rowPadding: 9) {
            ForEach(items.prefix(all ? 60 : limit), id: \.1.id) { project, item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark").font(Look.small.weight(.bold)).foregroundStyle(Look.ok).accessibilityHidden(true)
                    Group {
                        if let url = URL(string: item.url), url.scheme == "https" {
                            Button { openURL(url) } label: {
                                Text(item.words).font(Look.body.weight(.medium)).foregroundStyle(Look.ink)
                                    .lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain).help("Open on GitHub").accessibilityAddTraits(.isLink)
                        } else {
                            Text(item.words).font(Look.body.weight(.medium)).foregroundStyle(Look.ink)
                                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if showsProject {
                        Text(project.name).font(Look.small).foregroundStyle(Look.ink3)
                    } else {
                        Ago(at: item.at)
                    }
                }
            }
            if items.count > limit {
                Button(all ? "Show fewer" : "Show all \(items.count)") { withAnimation(reduceMotion ? nil : .snappy) { all.toggle() } }
                    .buttonStyle(.plain).font(Look.secondary.weight(.medium)).foregroundStyle(Look.brand)
            }
        }
    }
}
