import AppKit
import Write0Core

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// A color that resolves per appearance, so the editor follows light/dark live.
    static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.isDark
                ? NSColor(hex: dark, alpha: darkAlpha ?? alpha) : NSColor(hex: light, alpha: alpha)
        }
    }
}

/// Paper-and-ink palette: warm off-white / soft charcoal, receding markup, one blue accent.
enum Theme {
    static let background = NSColor.dynamic(light: 0xFBFAF7, dark: 0x1D1D1F)
    static let text = NSColor.dynamic(light: 0x2B2B2B, dark: 0xCFCFCC)
    static let strongText = NSColor.dynamic(light: 0x111111, dark: 0xECECEA)
    static let markup = NSColor.dynamic(light: 0xB9B6AE, dark: 0x5E5E61)
    static let dimmed = NSColor.dynamic(light: 0xC8C5BE, dark: 0x4A4A4D)
    static let quote = NSColor.dynamic(light: 0x6B6B6B, dark: 0x9C9C99)
    static let code = NSColor.dynamic(light: 0x4E5A65, dark: 0xA9B7C3)
    static let codeBackground = NSColor.dynamic(light: 0x000000, dark: 0xFFFFFF, alpha: 0.045, darkAlpha: 0.06)
    static let link = NSColor.dynamic(light: 0x1A8FD8, dark: 0x4FB7F5)
    /// The signature caret blue.
    static let accent = NSColor(hex: 0x19A6F3)
    /// iA Writer's caret cyan: a vivid Display P3 blue, brighter and greener than `accent`.
    static let caret = NSColor(displayP3Red: 0, green: 0.75, blue: 1, alpha: 1)
    static let selection = NSColor.dynamic(light: 0x19A6F3, dark: 0x19A6F3, alpha: 0.22, darkAlpha: 0.32)

    static func color(for wordClass: WordClass) -> NSColor {
        switch wordClass {
        case .adjective: return .dynamic(light: 0xA8701A, dark: 0xD9A657)
        case .noun: return .dynamic(light: 0xC0392B, dark: 0xF07A6C)
        case .adverb: return .dynamic(light: 0x8E44AD, dark: 0xC08BE0)
        case .verb: return .dynamic(light: 0x1F78B4, dark: 0x5DB0EC)
        case .conjunction: return .dynamic(light: 0x2E8B57, dark: 0x6CC896)
        }
    }

    /// Style-check colors, matching the web app's rule colors.
    static func color(forRule id: String) -> NSColor {
        switch id {
        case "passive": return NSColor(hex: 0x22C55E)
        case "weak-verb": return NSColor(hex: 0xA855F7)
        case "adverb": return NSColor(hex: 0x3B82F6)
        case "filler": return NSColor(hex: 0xEAB308)
        case "nominalization": return NSColor(hex: 0xEC4899)
        case "complex": return NSColor(hex: 0xEF4444)
        default: return NSColor(hex: 0xF97316)
        }
    }
}
