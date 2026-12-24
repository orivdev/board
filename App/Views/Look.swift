import OrivDesign
import SwiftUI

/// The Oriv family's colours with the Board's own moss green.
enum Look {
    static let canvas = pair(0xFCF8F2, 0x140F17)
    static let surface = pair(0xFFFDF9, 0x241B29)
    static let subtle = pair(0xF5EDE3, 0x1C1520)
    static let ink = pair(0x261520, 0xF9F1E8)
    static let ink2 = pair(0x594550, 0xD3C2CC)
    static let ink3 = pair(0x65505C, 0xB5A2AE)
    static let brand = pair(0x56602B, 0xBCC886)
    static let brandSoft = pair(0xE9EBD6, 0x2E331C)
    static let brandInk = pair(0x454D20, 0xD3DCA8)
    static let onBrand = pair(0xFFF9F2, 0x1D210E)
    static let ok = pair(0x1D6439, 0x8ADBA3)
    static let okSoft = pair(0xE3F3E8, 0x183022)
    static let warn = pair(0x7A4700, 0xF5C67A)
    static let warnSoft = pair(0xFDF1DC, 0x332514)
    static let bad = pair(0xA8241C, 0xFFA59B)
    static let badSoft = pair(0xFBE7E6, 0x3A1B1C)
    static let line = ink.opacity(0.1)

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light)) })
        #else
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }

    static var title: Font {
        #if os(macOS)
        .system(size: 28, weight: .medium, design: .serif)
        #else
        .system(.title, design: .serif, weight: .medium)
        #endif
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

/// A scrolling screen with a serif title, as wide as is comfortable to read.
struct Screen<Content: View>: View {
    var title: String
    var lede: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OrivSpacing.xl) {
                VStack(alignment: .leading, spacing: OrivSpacing.xs) {
                    Text(title).font(Look.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    if let lede, !lede.isEmpty { Text(lede).font(OrivType.body).foregroundStyle(Look.ink2) }
                }
                content
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(OrivSpacing.larger)
            .frame(maxWidth: .infinity)
        }
        .background(Look.canvas)
        .scrollContentBackground(.hidden)
    }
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
        VStack(alignment: .leading, spacing: OrivSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(OrivType.title).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                if let note { Text(note).font(OrivType.detail).foregroundStyle(Look.ink3) }
                Spacer(minLength: 0)
                trailing
            }
            content
        }
    }
}

/// Rows on a card with a thin line between them.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Look.line).frame(height: 1) }
                    row.padding(.horizontal, OrivSpacing.large).padding(.vertical, OrivSpacing.medium).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Look.surface, in: .rect(cornerRadius: OrivRadius.panel))
        .overlay { RoundedRectangle(cornerRadius: OrivRadius.panel).strokeBorder(Look.line) }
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
        case .brand: (Look.brandInk, Look.brandSoft)
        case .ok: (Look.ok, Look.okSoft)
        case .warn: (Look.warn, Look.warnSoft)
        case .bad: (Look.bad, Look.badSoft)
        }
        HStack(spacing: OrivSpacing.xs) {
            if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
            Text(text)
        }
        .font(OrivType.caption.weight(.medium))
        .foregroundStyle(ink)
        .padding(.horizontal, OrivSpacing.small).padding(.vertical, 3)
        .background(fill, in: .rect(cornerRadius: OrivRadius.badge))
        .fixedSize()
    }

    init(_ text: String, symbol: String? = nil, tone: Tone = .plain) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
    }

    init(state: String) {
        switch state {
        case "running": self.init("Running", symbol: "play.fill", tone: .brand)
        case "waiting": self.init("Waiting", symbol: "hourglass")
        case "question": self.init("Asks you", symbol: "questionmark.bubble", tone: .warn)
        case "failed": self.init("Stopped", symbol: "exclamationmark.triangle", tone: .bad)
        case "quiet": self.init("Quiet")
        default: self.init("Finished its turn", symbol: "checkmark", tone: .ok)
        }
    }

    init(checks: String) {
        switch checks {
        case "passing": self.init("Checks passed", symbol: "checkmark", tone: .ok)
        case "failing": self.init("Checks failed", symbol: "xmark", tone: .bad)
        case "running": self.init("Checks running", symbol: "hourglass")
        default: self.init("No checks")
        }
    }
}

/// The one main action on a screen.
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(OrivType.bodyEmphasized)
            .foregroundStyle(enabled ? Look.onBrand : Look.ink3)
            .padding(.horizontal, OrivSpacing.large).frame(minHeight: OrivSpacing.xxl)
            .background(enabled ? Look.brand.opacity(configuration.isPressed ? 0.8 : 1) : Look.subtle, in: .rect(cornerRadius: OrivRadius.control))
            .contentShape(.rect)
    }
}

struct Ago: View {
    var at: Double
    var body: some View {
        Text(at.date, format: .relative(presentation: .named, unitsStyle: .abbreviated)).font(OrivType.caption).foregroundStyle(Look.ink3).monospacedDigit()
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

/// A coloured tile with the project's first letter, always the same colour for the same project.
struct ProjectTile: View {
    var name: String
    var size: CGFloat = 28

    var body: some View {
        let hues: [UInt32] = [0x7D8651, 0x8A4B6B, 0x3F6F8F, 0xA0622D, 0x5D5A93, 0x3D7A5E, 0x99473F]
        let pick = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % hues.count
        Text(name.prefix(1).uppercased())
            .font(.system(size: size * 0.5, weight: .semibold, design: .serif))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: hues[pick]).gradient, in: .rect(cornerRadius: size * 0.25))
            .accessibilityHidden(true)
    }
}
