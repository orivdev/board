import OrivDesign
import SwiftUI

/// Moss, daylight and glass. What you read sits on solid surfaces; what you press is glass.
enum Look {
    static let canvas = pair(0xF1F3EC, 0x0B0F0A)
    static let surface = pair(0xFFFFFF, 0x171C15)
    static let subtle = pair(0xE6EADD, 0x242B20)
    /// Empty tracks of bars, rings and the day.
    static let track = pair(0xD3DAC6, 0x39432F)
    static let ink = pair(0x14180F, 0xF2F5EC)
    static let ink2 = pair(0x424939, 0xC5CDBA)
    static let ink3 = pair(0x5D6553, 0x9BA48F)
    static let brand = pair(0x4A651B, 0xB5D26A)
    /// Behind white text, in both appearances.
    static let brandFill = pair(0x4A651B, 0x587622)
    static let brandSoft = pair(0xE3ECCF, 0x27331A)
    static let ok = pair(0x17663C, 0x7FDCA0)
    static let okSoft = pair(0xDDF3E5, 0x15301F)
    static let warn = pair(0x844800, 0xFFC36B)
    static let warnSoft = pair(0xFFF1DC, 0x33240F)
    static let bad = pair(0xAD2318, 0xFF9F93)
    static let badSoft = pair(0xFDE4E1, 0x3C1A17)
    static let line = ink.opacity(0.09)

    static let glow = Color(hex: 0x9CC83A)

    /// Between the sections of a screen.
    static let gap: CGFloat = 24
    static let card: CGFloat = 24
    static let inner: CGFloat = 14

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light)) })
        #else
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }

    /// Dark enough for white letters, far enough apart to tell twelve projects from each other.
    private static let hues: [UInt32] = [0x5F8224, 0xA3437B, 0x2C7DB0, 0xB85F14, 0x6F5FCB, 0x1C8568, 0xC4493E, 0x8A6D14, 0x3F5BA9, 0x8B4FA8, 0x54707F, 0x8C5A44]
    @MainActor private static var given: [String: Int] = [:]

    /// Gives each project its own colour. A name starts from its own place in the list and moves on only when that colour is taken.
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

    /// For a tile with white letters on it.
    @MainActor static func fill(_ name: String) -> Color { Color(hex: hues[given[name] ?? place(name)]) }

    /// For lines, dots and rings: lighter on a dark background.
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
    static var title: Font { .system(.title, weight: .bold).width(.expanded) }
    #else
    static var title: Font { .system(.title2, weight: .bold).width(.expanded) }
    #endif
    static var heading: Font { .system(.title3, weight: .semibold) }
    static var name: Font { .system(.headline, weight: .semibold) }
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

/// Soft light from above, so glass has something to bend.
struct Backdrop: View {
    var tint = Look.glow
    var second = Color(hex: 0x5CC2C9)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let strength = scheme == .dark ? 0.24 : 0.30
        Look.canvas.overlay(alignment: .top) {
            ZStack {
                Ellipse().fill(tint.opacity(strength)).frame(width: 640, height: 400).offset(x: -150, y: -200)
                Ellipse().fill(second.opacity(strength * 0.55)).frame(width: 380, height: 260).offset(x: 230, y: -190)
            }
            .blur(radius: 90)
        }
        .clipped().ignoresSafeArea().accessibilityHidden(true)
    }
}

extension View {
    /// The one main action on a screen.
    func mainButton() -> some View { buttonStyle(.glassProminent).tint(Look.brandFill).controlSize(.large) }

    /// Amber for cards that ask for something. Solid, so the glass buttons on it stay clear.
    func askCard() -> some View {
        padding(OrivSpacing.large).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.warnSoft, in: .rect(cornerRadius: Look.card))
            .overlay { RoundedRectangle(cornerRadius: Look.card).strokeBorder(Look.warn.opacity(0.28), lineWidth: 1) }
    }

    func solidCard(padding: CGFloat = OrivSpacing.large) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.surface, in: .rect(cornerRadius: Look.card))
            .overlay { RoundedRectangle(cornerRadius: Look.card).strokeBorder(Look.line, lineWidth: 0.5) }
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
}
#endif

/// A scrolling screen. The title is part of the content, so it reads as a sentence and not as a label.
struct Screen<Content: View>: View {
    var title: String
    var lede: String?
    var tint = Look.glow
    /// Lists and text read better in a narrower column than a dashboard.
    var width: CGFloat = 1080
    var centered = false
    /// For a screen with its own bar under the title: nothing may show through it.
    var barred = false
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    #if DEBUG && os(macOS)
    @Environment(\.offscreenBoardPicture) private var offscreen
    #endif

    var body: some View {
        #if DEBUG && os(macOS)
        if offscreen {
            contents.frame(maxHeight: .infinity, alignment: .top).background { Backdrop(tint: tint) }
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
                VStack(alignment: .leading, spacing: OrivSpacing.small) {
                    Text(title).font(Look.title).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if let lede, !lede.isEmpty { Text(lede).font(.body).foregroundStyle(Look.ink2).frame(maxWidth: 620, alignment: .leading) }
                }
                .padding(.horizontal, OrivSpacing.xs)
            }
            content
        }
        .frame(maxWidth: width, alignment: .leading)
        .frame(maxWidth: 1080, alignment: centered ? .center : .leading)
        .padding(.horizontal, OrivSpacing.large).padding(.vertical, OrivSpacing.large)
        .frame(maxWidth: .infinity)
    }

    private var scrolling: some View {
        ScrollView { contents.frame(minHeight: centered ? height : nil) }
            .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { height = $0 }
            .scrollContentBackground(.hidden)
            .background { Backdrop(tint: tint) }
            .scrollEdgeEffectStyle(.soft, for: .bottom).scrollEdgeEffectStyle(barred ? .hard : .soft, for: .top)
    }
}

/// Two columns where there's room for them, one after the other where there isn't.
struct Columns<First: View, Lead: View, Main: View, Side: View>: View {
    /// Above everything in one column, at the top of the side in two.
    @ViewBuilder var first: First
    /// The start of the main column. In one column the side comes right after it.
    @ViewBuilder var lead: Lead
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side
    @State private var width: CGFloat = 0

    var body: some View {
        Group {
            if width > 780 {
                HStack(alignment: .top, spacing: OrivSpacing.xl) {
                    VStack(alignment: .leading, spacing: Look.gap) { lead; main }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: Look.gap) { first; side }.frame(width: 330)
                }
            } else {
                VStack(alignment: .leading, spacing: Look.gap) { first; lead; side; main }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Says that a row opens something.
struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Look.ink3.opacity(0.7)).accessibilityHidden(true) }
}

/// Says that a row opens a page outside the app.
struct Away: View {
    var body: some View { Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(Look.ink3.opacity(0.7)).accessibilityHidden(true) }
}

struct SectionBox<Content: View, Trailing: View>: View {
    var title: String
    var note: String?
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing

    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.note = note
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OrivSpacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Look.heading).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    if let note { Text(note).font(.subheadline).foregroundStyle(Look.ink3) }
                }
                Spacer(minLength: OrivSpacing.small)
                trailing
            }
            .padding(.horizontal, OrivSpacing.xs)
            content
        }
    }
}

/// Rows on one solid card with a thin line between them.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Look.line).frame(height: 0.5).padding(.horizontal, OrivSpacing.large) }
                    row.padding(.horizontal, OrivSpacing.large).padding(.vertical, OrivSpacing.medium).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, OrivSpacing.xs)
        .solidCard(padding: 0)
    }
}

struct Tag: View {
    enum Tone { case plain, brand, ok, warn, bad }
    var text: String
    var symbol: String?
    var tone: Tone = .plain

    var body: some View {
        let (ink, fill): (Color, Color) = switch tone {
        case .plain: (Look.ink2, Look.subtle)
        case .brand: (Look.brand, Look.brandSoft)
        case .ok: (Look.ok, Look.okSoft)
        case .warn: (Look.warn, Look.warnSoft)
        case .bad: (Look.bad, Look.badSoft)
        }
        HStack(spacing: OrivSpacing.xs) {
            if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
            Text(text)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(ink)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(fill, in: .capsule).fixedSize()
    }

    init(_ text: String, symbol: String? = nil, tone: Tone = .plain) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
    }

    init(state: String) {
        switch state {
        case "running": self.init("Working", symbol: "circle.fill", tone: .brand)
        case "waiting": self.init("Waiting", symbol: "hourglass")
        case "question": self.init("Asks you", symbol: "questionmark.bubble.fill", tone: .warn)
        case "failed": self.init("Stopped", symbol: "exclamationmark.triangle.fill", tone: .bad)
        case "quiet": self.init("Quiet")
        default: self.init("Finished", symbol: "checkmark", tone: .ok)
        }
    }

    init(checks: String) {
        switch checks {
        case "passing": self.init("Passed", symbol: "checkmark", tone: .ok)
        case "failing": self.init("Failed", symbol: "xmark", tone: .bad)
        case "running": self.init("Checking", symbol: "hourglass")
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

struct ProjectTile: View {
    var name: String
    var size: CGFloat = 28

    var body: some View {
        // Two letters for two words, so projects with the same first letter still differ.
        let letters = name.split { " -_".contains($0) }.prefix(2).compactMap(\.first)
        Text(String(letters).uppercased())
            .font(.system(size: size * (letters.count > 1 ? 0.38 : 0.46), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Look.fill(name).gradient, in: .rect(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

/// How many of a project's tasks are done, said in words with a small ring.
struct TaskCount: View {
    var project: Project
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 16

    var body: some View {
        if !project.tasks.isEmpty {
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(Look.track, lineWidth: 3)
                    Circle().trim(from: 0, to: project.progress).stroke(Look.hue(project.name), style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: size, height: size).animation(.smooth, value: project.progress).accessibilityHidden(true)
                Text("\(project.done) of \(project.tasks.count) tasks done").font(.subheadline).foregroundStyle(Look.ink3).monospacedDigit()
            }
        }
    }
}

struct Bar: View {
    var part: Double
    var color = Look.brand
    var body: some View {
        Capsule().fill(Look.track).frame(height: 6).overlay(alignment: .leading) {
            GeometryReader { Capsule().fill(color).frame(width: part > 0 ? max(6, $0.size.width * min(1, part)) : 0) }
        }
        .accessibilityHidden(true)
    }
}

/// The step an agent is on this minute.
struct LiveStep: View {
    var text: String
    var color = Look.brand
    var lines: Int? = 2
    var body: some View {
        if !text.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: OrivSpacing.small) {
                Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(color).symbolEffect(.pulse).accessibilityHidden(true)
                Text(text).font(.subheadline).foregroundStyle(Look.ink3).lineLimit(lines).multilineTextAlignment(.leading).contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Right now: \(text)")
        }
    }
}
