import SwiftUI
import StudioCore
import AppKit

/// The two app themes, from the sequence.figcraft mockups.
enum Theme: String {
    case light, dark

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
    var toggled: Theme { self == .dark ? .light : .dark }

    var editorBackground: NSColor { self == .dark ? NSColor(hex: 0x161619) : NSColor(hex: 0xFAFAFB) }
    var editorText: NSColor { self == .dark ? NSColor(hex: 0xD4D4DA) : NSColor(hex: 0x2E2E33) }
    var caret: NSColor { self == .dark ? NSColor(hex: 0xECECEF) : NSColor(hex: 0x18181B) }
    var directive: NSColor { self == .dark ? NSColor(hex: 0xB4A2E8) : NSColor(hex: 0x7A4BC4) }
    var comment: NSColor { self == .dark ? NSColor(hex: 0x5E5E67) : NSColor(hex: 0xA1A1AA) }
    var gutterText: NSColor { self == .dark ? NSColor(hex: 0x8B8B94) : NSColor(hex: 0x6B6B74) }
    var arrow: NSColor { self == .dark ? NSColor(hex: 0x7FB4CA) : NSColor(hex: 0x2B78A0) }

    var frameNSColor: NSColor { self == .dark ? NSColor(hex: 0x121214) : NSColor(hex: 0xEDEDF0) }
    var frameBackground: Color { Color(nsColor: frameNSColor) }
    var panelBackground: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x19191C)) : .white }
    var sidebarBackground: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x19191C)) : .white }
    var selectedRow: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x2B2B31)) : Color(nsColor: NSColor(hex: 0xECECF0)) }
    var hoverRow: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x222227)) : Color(nsColor: NSColor(hex: 0xF2F2F4)) }
    var border: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x26262B)) : Color(nsColor: NSColor(hex: 0xE4E4E8)) }
    var accent: Color { Color(nsColor: NSColor(hex: self == .dark ? 0xF0904A : 0xE2702A)) }

    // Board cards, columns, chips and tabs. Text colours keep 4.5:1 on their fills in both themes.
    var columnBackground: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x1C1C20)) : Color(nsColor: NSColor(hex: 0xF6F6F8)) }
    var cardBackground: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x1F1F23)) : .white }
    var cardBorder: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x2A2A30)) : Color(nsColor: NSColor(hex: 0xE4E4E8)) }
    var cardBorderHover: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x3A3A42)) : Color(nsColor: NSColor(hex: 0xD4D4DA)) }
    var cardShadow: Color { self == .dark ? Color.black.opacity(0.35) : Color.black.opacity(0.06) }
    var chipFill: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x2A2A30)) : Color(nsColor: NSColor(hex: 0xF0F0F2)) }
    var chipText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xC4C4CC)) : Color(nsColor: NSColor(hex: 0x3F3F46)) }
    var attentionFill: Color { accent.opacity(self == .dark ? 0.12 : 0.10) }
    var attentionText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xF5A66B)) : Color(nsColor: NSColor(hex: 0xA9501A)) }
    /// Status colours: Todo neutral, In progress blue, Blocked red, Done green (other statuses count as Todo).
    func statusColors(_ status: String) -> (fill: Color, text: Color) {
        let dark = self == .dark
        func pair(_ fill: UInt32, _ text: UInt32, _ light: UInt32, _ lightText: UInt32) -> (fill: Color, text: Color) {
            (Color(nsColor: NSColor(hex: dark ? fill : light)).opacity(dark ? 0.22 : 0.14), Color(nsColor: NSColor(hex: dark ? text : lightText)))
        }
        switch SlackColumns.canonical(status) {
        case "In progress": return pair(0x8CC4DE, 0x8CC4DE, 0x1F6A8F, 0x1F6A8F)
        case "Blocked": return pair(0xFF9592, 0xFF9592, 0xB42318, 0xB42318)
        case "Done": return pair(0x7DD3A3, 0x7DD3A3, 0x1E7A4A, 0x1E7A4A)
        default: return (chipFill, chipText)
        }
    }
    var tabTrack: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x222227)) : Color(nsColor: NSColor(hex: 0xF2F2F4)) }

    // Shell: rail icons, header subtitle, mode segments and outlined buttons.
    var iconSelectedFill: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x26262B)) : Color(nsColor: NSColor(hex: 0xE4E4E8)) }
    var iconActive: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xECECEF)) : Color(nsColor: NSColor(hex: 0x18181B)) }
    var iconMuted: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x8B8B94)) : Color(nsColor: NSColor(hex: 0x71717A)) }
    var subtitleText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x91919A)) : Color(nsColor: NSColor(hex: 0x65656E)) }
    var segmentSelected: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x34343B)) : .white }
    var segmentText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xABABB4)) : Color(nsColor: NSColor(hex: 0x4E4E57)) }
    var segmentTextSelected: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xF4F4F6)) : Color(nsColor: NSColor(hex: 0x18181B)) }
    var segmentShadow: Color { self == .dark ? .clear : Color.black.opacity(0.10) }
    var outlineStroke: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x34343B)) : Color(nsColor: NSColor(hex: 0xD4D4DA)) }
    var rowText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xC4C4CC)) : Color(nsColor: NSColor(hex: 0x3F3F46)) }
    var pillFill: Color { self == .dark ? Color(nsColor: NSColor(hex: 0x25252B)) : .white }
    var strongText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xD4D4DA)) : Color(nsColor: NSColor(hex: 0x2E2E33)) }
    var outlineText: Color { self == .dark ? Color(nsColor: NSColor(hex: 0xC4C4CC)) : Color(nsColor: NSColor(hex: 0x3F3F46)) }

    static let cssVariables = """
    :root, :root[data-theme="light"] { color-scheme: light; --fg:#2e2e33; --bg:#fff; --muted:#65656e; --line:#e4e4e8; --code:#fafafb; --link:#2b78a0; --accent:#e2702a; --accent-text:#b4541a; --warn:#9a6700; --code-red:#c0341d; --tip:#1a7f37; --code-red-bg:#fbe5e1; --diagram-bg:#fff; --canvas:#f7f7f9; }
    :root[data-theme="dark"] { color-scheme: dark; --fg:#d4d4da; --bg:#19191c; --muted:#91919a; --line:#26262b; --code:#161619; --link:#7fb4ca; --accent:#f0904a; --accent-text:#f0904a; --warn:#d29922; --code-red:#f2897a; --tip:#3fb950; --code-red-bg:#3a2222; --diagram-bg:#fff; --canvas:#1b1b1f; }
    """
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
