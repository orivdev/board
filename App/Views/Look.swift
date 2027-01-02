import OrivDesign
import SwiftUI

/// Calm Studio in Oriv green. Raised surface = needs your decision; everything else rests on the page.
enum Look {
    static let canvas = pair(0xF3F5EF, 0x0D110B)
    static let sidebar = pair(0xE9EFE2, 0x11160F)
    static let sidebarPick = pair(0xD8E0CE, 0x1F271B)
    static let surface = pair(0xFFFFFF, 0x222B1E)
    static let band = pair(0xE9EDE3, 0x161C13)
    static let inset = pair(0xF1F4EC, 0x192016)
    static let track = pair(0xD6DEC8, 0x343F2E)
    static let ink = pair(0x151B11, 0xF3F6EE)
    static let ink2 = pair(0x404938, 0xC9D2C0)
    static let ink3 = pair(0x55604C, 0xA3AE99)
    static let brand = pair(0x3B5916, 0xB5DC6B)
    static let brandFill = pair(0x3F5E17, 0x4D721E)
    static let brandSoft = pair(0xE3ECD4, 0x223017)
    static let brandSheetSoft = pair(0xE3ECD4, 0x2C3E1D)
    static let brandInk = pair(0x2A410E, 0xC9E888)
    static let ok = pair(0x17643A, 0x80DFA4)
    static let okSoft = pair(0xDFF2E6, 0x173020)
    static let warn = pair(0x8E4600, 0xF7BE65)
    static let warnSoft = pair(0xFCEFD9, 0x312412)
    static let bad = pair(0xB0251C, 0xFF988E)
    static let badSoft = pair(0xFBE4E2, 0x381A17)
    static let line = ink.opacity(0.09)
    static let lineStrong = ink.opacity(0.14)
    static let surfaceBorderLight = Color(hex: 0x151B11).opacity(0.10)
    static let surfaceBorderDark = Color(hex: 0xEBF5E1).opacity(0.15)

    static let gap: CGFloat = 20
    static let sheetRadius: CGFloat = 22
    static let cardRadius: CGFloat = 20
    static let bandRadius: CGFloat = 18
    static let innerRadius: CGFloat = 14

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light)) })
        #else
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }

    private static let hues: [UInt32] = [0xB05B14, 0x1B7A5D, 0x276EA0, 0x6B4EA8, 0x3D7336, 0x8A6118, 0xA13D72, 0xB8453B, 0x3B5598, 0x7C499E, 0x536B78, 0x825642]
    @MainActor private static var given: [String: Int] = [:]

    @MainActor static func share(_ names: [String]) {
        var free = Set(hues.indices), out: [String: Int] = [:]
        for name in names.sorted() {
            let start = place(name)
            let pick = (0..<hues.count).map { (start + $0) % hues.count }.first { free.contains($0) } ?? start
            free.remove(pick)
            out[name] = pick
        }
        given = out
    }

    @MainActor static func fill(_ name: String) -> Color { Color(hex: hues[given[name] ?? place(name)]) }

    @MainActor static func hue(_ name: String) -> Color {
        let hex = hues[given[name] ?? place(name)]
        let light = [16, 8, 0].reduce(UInt32(0)) { out, shift in
            let part = hex >> UInt32(shift) & 255
            return out | (part + (255 - part) * 3 / 10) << UInt32(shift)
        }
        return pair(hex, light)
    }

    private static func place(_ name: String) -> Int { name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % hues.count }

    // Mac matches the drawing scale (26 / 15.5 / 15 / 14 / 13 / 12); iPhone uses system Dynamic Type styles.
    #if os(macOS)
    static let title = Font.system(size: 26, weight: .bold, design: .rounded)
    static let heading = Font.system(size: 15.5, weight: .bold, design: .rounded)
    static let name = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 14)
    static let secondary = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let mono = Font.system(size: 13, design: .monospaced)
    static let pill = Font.system(size: 12, weight: .semibold, design: .rounded)
    #else
    static let title = Font.system(.title2, design: .rounded, weight: .bold)
    static let heading = Font.system(.headline, design: .rounded, weight: .bold)
    static let name = Font.system(.headline, weight: .semibold)
    static let body = Font.body
    static let secondary = Font.subheadline
    static let small = Font.footnote
    static let mono = Font.subheadline.monospaced()
    static let pill = Font.system(.footnote, design: .rounded, weight: .semibold)
    #endif

    static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// "14:05", "14:05 yesterday" or "14:05, 28 Dec": the day too when it isn't today.
    static func when(_ date: Date, now: Date = .now) -> String {
        let time = clock(date)
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return time }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return "\(time) yesterday" }
        return "\(time), \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// "As of 14:05", with the day when it isn't today.
    static func asOf(_ date: Date, now: Date = .now) -> String { "As of \(when(date, now: now))" }

    static func upcoming(_ date: Date) -> String {
        let time = clock(date)
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time }
        if cal.isDateInTomorrow(date) { return "\(time) tomorrow" }
        return "\(time) \(date.formatted(.dateTime.weekday(.wide)))"
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    init?(text: String) {
        guard text.hasPrefix("#"), let value = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.init(hex: value)
    }
}

private struct RaisedSurface: ViewModifier {
    var radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let border = scheme == .dark ? Look.surfaceBorderDark : Look.surfaceBorderLight
        content
            .background(Look.surface, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(contrast == .increased ? Look.ink.opacity(0.32) : border, lineWidth: contrast == .increased ? 1.5 : 1)
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.44 : 0.06), radius: scheme == .dark ? 16 : 12, y: 5)
    }
}

extension View {
    func mainButton() -> some View {
        #if os(iOS)
        fontWeight(.semibold).buttonStyle(.glassProminent).tint(Look.brandFill).buttonBorderShape(.capsule).controlSize(.regular)
        #else
        fontWeight(.semibold).buttonStyle(.glassProminent).tint(Look.brandFill).buttonBorderShape(.capsule).controlSize(.large)
        #endif
    }

    func secondaryButton() -> some View {
        foregroundStyle(Look.ink).fontWeight(.semibold).buttonStyle(.glass).buttonBorderShape(.capsule)
    }

    func focusCard(padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).modifier(RaisedSurface(radius: Look.cardRadius))
    }

    func focusSheetChrome() -> some View { modifier(RaisedSurface(radius: Look.sheetRadius)) }

    func tonalBand(padding: CGFloat = 16) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.band, in: .rect(cornerRadius: Look.bandRadius))
    }

    func whisperBar() -> some View {
        padding(.horizontal, 16).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.brandSoft, in: .rect(cornerRadius: 16))
    }

    func toolbarTitleDisplayModeInline() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

/// Scrolling screen resting flat on Look.canvas. On iPhone the inline nav title stays empty until the large title scrolls away.
struct Screen<Content: View, Trailing: View>: View {
    var title: String
    var lede: String?
    var barTitle: String?
    var topNote: String?
    var backTitle: String?
    var onBack: (() -> Void)?
    var width: CGFloat = 880
    var wideCap = true
    var centered = false
    var barred = false
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing
    @State private var height: CGFloat = 0
    @State private var availableWidth: CGFloat = 0
    @State private var scrolled = false

    init(title: String, lede: String? = nil, barTitle: String? = nil, topNote: String? = nil, backTitle: String? = nil, onBack: (() -> Void)? = nil,
         width: CGFloat = 880, wideCap: Bool = true, centered: Bool = false, barred: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.lede = lede
        self.barTitle = barTitle
        self.topNote = topNote
        self.backTitle = backTitle
        self.onBack = onBack
        self.width = width
        self.wideCap = wideCap
        self.centered = centered
        self.barred = barred
        self.content = content()
        self.trailing = trailing()
    }

    private var effectiveMaxWidth: CGFloat {
        #if os(macOS)
        wideCap && availableWidth > 1280 ? min(1120, availableWidth - 160) : width
        #else
        width
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(macOS)
        availableWidth > 0 && availableWidth < 760 ? 24 : 40
        #else
        18
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.gap) {
                #if os(macOS)
                if let backTitle { BackLink(backTitle, action: onBack) }
                #endif
                if !title.isEmpty {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(Look.title).foregroundStyle(Look.ink)
                                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                            if let lede, !lede.isEmpty {
                                Text(lede).font(Look.secondary).foregroundStyle(Look.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        trailing
                    }
                }
                content
            }
            .frame(maxWidth: effectiveMaxWidth, alignment: .leading)
            #if os(macOS)
            .padding(.horizontal, horizontalPadding).padding(.top, backTitle == nil ? 28 : 18).padding(.bottom, 28)
            #else
            .padding(.horizontal, horizontalPadding).padding(.top, 4).padding(.bottom, 28)
            #endif
            .frame(maxWidth: .infinity, minHeight: centered ? height : nil, alignment: centered ? .center : .top)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            availableWidth = size.width
            height = size.height
        }
        #if os(iOS)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 44 } action: { _, past in scrolled = past }
        .navigationTitle(scrolled ? (barTitle ?? title) : "")
        .toolbarTitleDisplayModeInline()
        .toolbar {
            if let topNote, !topNote.isEmpty, !scrolled {
                ToolbarItem(placement: .topBarLeading) {
                    Text(topNote).font(Look.secondary.weight(.medium)).foregroundStyle(Look.ink2).monospacedDigit().fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        #endif
        .scrollContentBackground(.hidden)
        .background(Look.canvas.ignoresSafeArea())
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrollEdgeEffectStyle(barred ? .hard : .soft, for: .top)
    }
}

struct BackLink: View {
    @Environment(\.dismiss) private var dismiss
    var title: String

    var action: (() -> Void)?

    init(_ title: String, action: (() -> Void)? = nil) { self.title = title; self.action = action }

    var body: some View {
        Button { if let action { action() } else { dismiss() } } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(title).font(Look.secondary.weight(.medium))
            }
            .foregroundStyle(Look.brand)
        }
        .buttonStyle(.plain)
    }
}

struct FocusSheet<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Look.line).frame(height: 0.5) }
                    row.padding(.vertical, 15).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 2)
        .focusSheetChrome()
    }
}

struct OpenSection<Content: View, Trailing: View>: View {
    var title: String
    var note: String?
    var underlined = true
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing

    init(_ title: String, note: String? = nil, underlined: Bool = true,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.note = note
        self.underlined = underlined
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                        if let note, !note.isEmpty { Text(note).font(Look.small).foregroundStyle(Look.ink3) }
                    }
                    Spacer(minLength: 8)
                    trailing
                }
                if underlined { Rectangle().fill(Look.line).frame(height: 0.5) }
            }
            content
        }
    }
}

struct OpenList<Content: View>: View {
    var rowPadding: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Look.line).frame(height: 0.5) }
                    row.padding(.vertical, rowPadding).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Two columns at >= 700 pt, stacking cleanly into one column on narrow Mac windows and iPhone.
struct SplitColumns<Left: View, Right: View>: View {
    var spacing: CGFloat = 40
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        TwoColumnLayout(columnSpacing: spacing, rowSpacing: Look.gap) {
            VStack(alignment: .leading, spacing: Look.gap) { left }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: Look.gap) { right }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TwoColumnLayout: Layout {
    var columnSpacing: CGFloat
    var rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        if width >= 700, subviews.count == 2 {
            let col = (width - columnSpacing) / 2
            let s0 = subviews[0].sizeThatFits(ProposedViewSize(width: col, height: nil))
            let s1 = subviews[1].sizeThatFits(ProposedViewSize(width: col, height: nil))
            return CGSize(width: width, height: max(s0.height, s1.height))
        }
        var height: CGFloat = 0
        for (i, sub) in subviews.enumerated() {
            let s = sub.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if i > 0, s.height > 0 { height += rowSpacing }
            height += s.height
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if bounds.width >= 700, subviews.count == 2 {
            let col = (bounds.width - columnSpacing) / 2
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: ProposedViewSize(width: col, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.minX + col + columnSpacing, y: bounds.minY), proposal: ProposedViewSize(width: col, height: nil))
            return
        }
        var y = bounds.minY
        for sub in subviews {
            let s = sub.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            sub.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: nil))
            if s.height > 0 { y += s.height + rowSpacing }
        }
    }
}

/// Shared key/value or key/control row for Settings, Chief settings, and New project.
struct LabeledRow<Trailing: View>: View {
    var title: String
    var note: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, note: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.note = note
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Look.body).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true)
                if let note, !note.isEmpty { Text(note).font(Look.small).foregroundStyle(Look.ink3) }
            }
            Spacer(minLength: 8)
            trailing.layoutPriority(1)
        }
    }
}

struct ValueText: View {
    var value: String
    var monospaced = false
    var body: some View {
        Text(value).font(monospaced ? Look.mono : Look.secondary).foregroundStyle(Look.ink2).monospacedDigit().lineLimit(1)
    }
}

extension LabeledRow where Trailing == ValueText {
    init(_ title: String, value: String, monospaced: Bool = false) {
        self.init(title) { ValueText(value: value, monospaced: monospaced) }
    }
}

struct SwitchRow: View {
    var title: String
    var note: String?
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        LabeledRow(title, note: note) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).tint(Look.brandFill).disabled(disabled)
        }
    }
}

struct InputField: View {
    var title: String?
    var label: String
    var placeholder: String
    @Binding var text: String
    var monospaced = false
    var lines: ClosedRange<Int>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(Look.secondary.weight(.semibold)).foregroundStyle(Look.ink) }
            Group {
                if let lines {
                    TextField(label, text: $text, prompt: Text(placeholder), axis: .vertical).lineLimit(lines)
                } else {
                    TextField(label, text: $text, prompt: Text(placeholder))
                }
            }
            .textFieldStyle(.plain)
            .font(monospaced ? Look.mono : Look.body)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(monospaced ? .never : .sentences)
            #endif
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Look.inset, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Look.lineStrong) }
            .accessibilityLabel(label)
        }
    }
}

struct AlertBanner: View {
    var text: String
    var symbol = "exclamationmark.triangle"
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Look.warn).accessibilityHidden(true)
            Text(text).font(Look.secondary).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let dismiss {
                Button(action: dismiss) {
                    Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                        #if os(iOS)
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                        #endif
                }.buttonStyle(.plain).foregroundStyle(Look.warn)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(Look.warnSoft, in: .rect(cornerRadius: 16))
    }
}

struct ProjectDot: View {
    var name: String
    var size: CGFloat = 8
    var hollow = false

    var body: some View {
        Group {
            if hollow { Circle().strokeBorder(Look.ink3, lineWidth: 1.75) } else { Circle().fill(Look.hue(name)) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink3).accessibilityHidden(true) }
}

struct Away: View {
    var body: some View { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink3).accessibilityHidden(true) }
}

struct Tag: View {
    enum Tone { case plain, brand, ok, warn, bad }
    var text: String
    var symbol: String?
    var tone: Tone = .plain

    var body: some View {
        let (ink, fill): (Color, Color) = switch tone {
        case .plain: (Look.ink2, Look.band)
        case .brand: (Look.brandInk, Look.brandSoft)
        case .ok: (Look.ok, Look.okSoft)
        case .warn: (Look.warn, Look.warnSoft)
        case .bad: (Look.bad, Look.badSoft)
        }
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
            Text(text)
        }
        .font(Look.pill).foregroundStyle(ink)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(fill, in: .capsule).fixedSize()
    }

    init(_ text: String, symbol: String? = nil, tone: Tone = .plain) {
        self.text = text; self.symbol = symbol; self.tone = tone
    }

    init(state: String) {
        switch state {
        case "running": self.init("Working", tone: .brand)
        case "waiting": self.init("Waiting")
        case "question": self.init("Asks you", tone: .warn)
        case "failed": self.init("Stopped", tone: .bad)
        case "quiet": self.init("Quiet")
        default: self.init("Finished", symbol: "checkmark", tone: .ok)
        }
    }

    init(checks: String) {
        switch checks {
        case "passing": self.init("Passed", tone: .ok)
        case "failing": self.init("Failed", tone: .bad)
        case "running": self.init("Checking")
        default: self.init("No checks")
        }
    }
}

struct Ago: View {
    var at: Double
    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            Text(at.date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
        }
        .font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
    }
}

func agentName(_ id: String) -> String {
    switch id {
    case "claudeAgent", "claude": "Claude Code"
    case "codex": "Codex"
    case "antigravity": "Antigravity"
    default: id
    }
}

func shortAgentName(_ id: String) -> String {
    switch id {
    case "claudeAgent", "claude": "Claude"
    case "codex": "Codex"
    case "antigravity": "Antigravity"
    default: id
    }
}

struct TaskCount: View {
    var project: Project

    var body: some View {
        if !project.tasks.isEmpty {
            HStack(spacing: 8) {
                Bar(part: project.progress, color: Look.hue(project.name), height: 5).frame(maxWidth: 96)
                Text("\(project.done) of \(project.tasks.count) done").font(Look.small).foregroundStyle(Look.ink3).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct Bar: View {
    var part: Double
    var color = Look.brandFill
    var height: CGFloat = 6

    var body: some View {
        Capsule().fill(Look.track).frame(height: height).overlay(alignment: .leading) {
            GeometryReader { Capsule().fill(color).frame(width: part > 0 ? max(height, $0.size.width * min(1, part)) : 0) }
        }
        .accessibilityHidden(true)
    }
}

struct LiveStep: View {
    var text: String
    var color = Look.brand
    var lines: Int? = 2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !text.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                // Pulses once when the step changes, and not at all with Reduce Motion.
                Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(color)
                    .symbolEffect(.pulse, options: .nonRepeating, value: reduceMotion ? "" : text).accessibilityHidden(true)
                Text(text).font(Look.secondary).foregroundStyle(Look.ink2).lineLimit(lines).multilineTextAlignment(.leading)
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Right now: \(text)")
        }
    }
}
