import OrivDesign
import SwiftUI

/// Calm Studio in Oriv green. Raised surface = needs your decision; everything else rests on the page.
enum Look {
    static let canvas = pair(0xF3F5EF, 0x0D110B)
    static let sidebar = pair(0xE9EFE2, 0x11160F)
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

    #if os(macOS)
    static var title: Font { .system(.title, design: .rounded, weight: .bold) }
    #else
    static var title: Font { .system(.title2, design: .rounded, weight: .bold) }
    #endif
    static var heading: Font { .system(.headline, design: .rounded, weight: .bold) }
    static var name: Font { .system(.headline, weight: .semibold) }

    static func clock(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .current,
            calendar: .current
        ))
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
    func mainButton() -> some View { accentButton(large: true) }

    @ViewBuilder func accentButton(large: Bool = false) -> some View {
        #if DEBUG && os(macOS)
        modifier(OffscreenGlassModifier(prominent: true, large: large))
        #else
        if large {
            buttonStyle(.glassProminent).tint(Look.brandFill).controlSize(.large)
        } else {
            buttonStyle(.glassProminent).tint(Look.brandFill)
        }
        #endif
    }

    @ViewBuilder func glassButton() -> some View {
        #if DEBUG && os(macOS)
        modifier(OffscreenGlassModifier(prominent: false, large: false))
        #else
        buttonStyle(.glass)
        #endif
    }

    func focusCard(padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(RaisedSurface(radius: Look.cardRadius))
    }

    func focusSheetChrome() -> some View {
        modifier(RaisedSurface(radius: Look.sheetRadius))
    }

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

#if DEBUG && os(macOS)
extension EnvironmentValues {
    @Entry var offscreenBoardPicture = false
    @Entry var offscreenBoardWidth: CGFloat? = nil
}

/// Pure-SwiftUI visual stand-ins used ONLY during offscreen ImageRenderer snapshots where AppKit controls draw ⊘.
private struct OffscreenGlassModifier: ViewModifier {
    var prominent: Bool
    var large: Bool
    @Environment(\.offscreenBoardPicture) private var offscreen
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var controlSize

    func body(content: Content) -> some View {
        if offscreen {
            content.buttonStyle(OffscreenCapsuleButtonStyle(prominent: prominent, large: large, small: controlSize == .small, enabled: enabled))
        } else if prominent {
            if large {
                content.buttonStyle(.glassProminent).tint(Look.brandFill).controlSize(.large)
            } else {
                content.buttonStyle(.glassProminent).tint(Look.brandFill)
            }
        } else {
            content.buttonStyle(.glass)
        }
    }
}

private struct OffscreenCapsuleButtonStyle: ButtonStyle {
    var prominent: Bool
    var large: Bool
    var small: Bool
    var enabled: Bool
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let padH: CGFloat = large ? 18 : small ? 12 : 14
        let padV: CGFloat = large ? 9 : small ? 5 : 7
        let fill: Color = prominent
            ? (enabled ? Look.brandFill : Look.band)
            : (scheme == .dark ? Look.surface.opacity(0.95) : Look.surface)
        let ink: Color = prominent
            ? (enabled ? .white : Look.ink3)
            : (enabled ? Look.ink : Look.ink3)
        let border: Color = prominent
            ? (enabled ? .clear : Look.line)
            : (scheme == .dark ? Look.surfaceBorderDark : Look.lineStrong)
        return configuration.label
            .font(.system(small ? .footnote : .subheadline, design: .rounded, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, padH).padding(.vertical, padV)
            .background(fill, in: .capsule)
            .overlay { Capsule().strokeBorder(border, lineWidth: 1) }
    }
}

enum OffscreenControl {
    static func toggleSwitch(_ on: Bool) -> some View {
        Capsule()
            .fill(on ? Look.brandFill : Look.track)
            .frame(width: 40, height: 22)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 18, height: 18).padding(2)
            }
    }

    static func field(_ text: String, placeholder: String, monospaced: Bool = false, lines: Int = 1) -> some View {
        let shown = text.isEmpty ? placeholder : text
        return Text(verbatim: shown)
            .font(monospaced ? .subheadline.monospaced() : .body)
            .foregroundStyle(text.isEmpty ? Look.ink3 : Look.ink)
            .frame(maxWidth: .infinity, minHeight: lines > 1 ? CGFloat(lines) * 20 : nil, alignment: .topLeading)
    }

    static func segmented(_ items: [String], selected: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, title in
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(idx == selected ? Look.ink : Look.ink2)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(idx == selected ? Look.surface : .clear, in: .capsule)
            }
        }
        .padding(3)
        .background(Look.band, in: .capsule)
        .overlay { Capsule().strokeBorder(Look.line, lineWidth: 0.5) }
    }

    static func chip(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .foregroundStyle(Look.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Look.band, in: .rect(cornerRadius: 8))
    }
}
#endif

/// Scrolling screen resting flat on Look.canvas. Top-aligned header keeps every H1 at the same vertical position.
struct Screen<Content: View, Trailing: View>: View {
    var title: String
    var lede: String?
    var width: CGFloat = 880
    var wideCap = true
    var centered = false
    var barred = false
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing
    @State private var height: CGFloat = 0
    @State private var availableWidth: CGFloat = 0

    init(title: String, lede: String? = nil, width: CGFloat = 880, wideCap: Bool = true, centered: Bool = false, barred: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.lede = lede
        self.width = width
        self.wideCap = wideCap
        self.centered = centered
        self.barred = barred
        self.content = content()
        self.trailing = trailing()
    }

    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    @Environment(\.offscreenBoardWidth) private var offscreenWidth
    #endif

    private var effectiveWidth: CGFloat {
        #if DEBUG && os(macOS)
        return offscreenWidth ?? availableWidth
        #else
        return availableWidth
        #endif
    }

    private var effectiveMaxWidth: CGFloat {
        #if os(macOS)
        if wideCap, effectiveWidth > 1280 { return min(1120, effectiveWidth - 160) }
        return width
        #else
        return width
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(macOS)
        if effectiveWidth > 0 && effectiveWidth < 460 { return 18 }
        return effectiveWidth > 0 && effectiveWidth < 760 ? 24 : 40
        #else
        return 18
        #endif
    }

    var body: some View {
        #if DEBUG && os(macOS)
        if offscreen {
            contents.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centered ? .center : .top)
                .background(Look.canvas)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        } else {
            scrolling
        }
        #else
        scrolling
        #endif
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: Look.gap) {
            if !title.isEmpty {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Look.title).foregroundStyle(Look.ink)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        if let lede, !lede.isEmpty {
                            Text(lede).font(.subheadline).foregroundStyle(Look.ink2)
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
        .padding(.horizontal, horizontalPadding).padding(.top, 28).padding(.bottom, 24)
        #else
        .padding(.horizontal, horizontalPadding).padding(.top, 8).padding(.bottom, 28)
        #endif
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var scrolling: some View {
        ScrollView { contents.frame(minHeight: centered ? height : nil) }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                availableWidth = size.width
                height = size.height
            }
            .scrollContentBackground(.hidden)
            .background(Look.canvas.ignoresSafeArea())
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrollEdgeEffectStyle(barred ? .hard : .soft, for: .top)
    }
}

/// Raised white/lifted sheet strictly for items needing your decision or input.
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
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
        .modifier(RaisedSurface(radius: Look.sheetRadius))
    }
}

/// Hairline-underlined section header resting directly on Look.canvas.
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
                        if let note, !note.isEmpty { Text(note).font(.footnote).foregroundStyle(Look.ink3) }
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

/// Hairline-separated rows directly on Look.canvas (no card chrome).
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

struct AlertBanner: View {
    var text: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Look.warn).accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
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
            if hollow {
                Circle().strokeBorder(Look.ink3, lineWidth: 1.75)
            } else {
                Circle().fill(Look.hue(name))
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Look.ink3).accessibilityHidden(true) }
}

struct Away: View {
    var body: some View { Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(Look.ink3).accessibilityHidden(true) }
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
        .font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(ink)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(fill, in: .capsule).fixedSize()
    }

    init(_ text: String, symbol: String? = nil, tone: Tone = .plain) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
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
        .font(.caption).foregroundStyle(Look.ink3).monospacedDigit()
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

struct TaskCount: View {
    var project: Project

    var body: some View {
        if !project.tasks.isEmpty {
            HStack(spacing: 8) {
                Bar(part: project.progress, color: Look.hue(project.name), height: 5).frame(maxWidth: 96)
                Text("\(project.done) of \(project.tasks.count) done").font(.caption).foregroundStyle(Look.ink3).monospacedDigit()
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
                Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(color)
                    .symbolEffect(.pulse, isActive: !reduceMotion).accessibilityHidden(true)
                Text(text).font(.subheadline).foregroundStyle(Look.ink2).lineLimit(lines).multilineTextAlignment(.leading)
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Right now: \(text)")
        }
    }
}

