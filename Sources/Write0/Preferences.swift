import AppKit
import SwiftUI
import Write0Core

enum FontChoice: String, CaseIterable, Identifiable {
    /// iA Writer Duo, Mono and Quattro are bundled; Sans and Serif are the system faces.
    case duo, mono, quattro, sans, serif
    var id: String { rawValue }

    var label: String {
        switch self {
        case .duo: return "Duo"
        case .mono: return "Mono"
        case .quattro: return "Quattro"
        case .sans: return "Sans"
        case .serif: return "Serif"
        }
    }

    /// PostScript name prefix of the bundled face, e.g. `iAWriterDuoS`.
    private var bundledName: String? {
        switch self {
        case .duo: return "iAWriterDuoS"
        case .mono: return "iAWriterMonoS"
        case .quattro: return "iAWriterQuattroS"
        case .sans, .serif: return nil
        }
    }

    /// Whether every character has the same advance (Duo is "duospaced", which is close enough
    /// that inline code doesn't need a different face).
    var isMonospaced: Bool { self == .mono || self == .duo }

    func font(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        if let bundledName {
            let style = bold ? (italic ? "BoldItalic" : "Bold") : (italic ? "Italic" : "Regular")
            if let font = NSFont(name: "\(bundledName)-\(style)", size: size) { return font }
        }
        let weight: NSFont.Weight = bold ? .bold : .regular
        var font: NSFont
        switch self {
        case .duo, .mono, .quattro:
            font = .monospacedSystemFont(ofSize: size, weight: weight)
        case .sans:
            font = .systemFont(ofSize: size, weight: weight)
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        if italic {
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        return font
    }

    var cssFamily: String {
        switch self {
        case .duo: return HTMLTemplate.duoFamily
        case .mono: return HTMLTemplate.monoFamily
        case .quattro: return HTMLTemplate.quattroFamily
        case .sans: return HTMLTemplate.sansFamily
        case .serif: return HTMLTemplate.serifFamily
        }
    }
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum FocusUnit: String, CaseIterable, Identifiable {
    case sentence, paragraph
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// `@AppStorage` keys. Everything is a global preference, like in most Mac writing apps.
enum Pref {
    static let font = "font"
    static let fontSize = "fontSize"
    static let lineLength = "lineLength"
    static let lineSpacing = "lineSpacing"
    static let appearance = "appearance"
    static let focusMode = "focusMode"
    static let focusUnit = "focusUnit"
    static let typewriter = "typewriterMode"
    static let syntaxHighlight = "syntaxHighlight"
    static let wordClasses = "wordClasses"
    static let styleCheck = "styleCheck"
    static let styleRules = "styleRules"
    static let showPreview = "showPreview"
    static let statusMetric = "statusMetric"
    static let responsiveText = "responsiveText"

    static let defaultFontSize = 17.0
    static let defaultLineLength = 64.0
    /// A multiple of the font's natural line height (about 1.3 em), so 1.3 gives roughly 1.7 em.
    static let defaultLineSpacing = 1.3
    static let defaultFont = FontChoice.duo
    static let allWordClasses = WordClass.allCases.map(\.rawValue).joined(separator: ",")
    static let allStyleRules = StyleCheck.rules.map(\.id).joined(separator: ",")
}

/// A set of identifiers persisted as a comma-separated string.
struct StoredSet {
    static func decode(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init))
    }

    static func toggled(_ raw: String, _ id: String) -> String {
        var set = decode(raw)
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        return set.sorted().joined(separator: ",")
    }
}

/// Snapshot of everything the editor needs to lay out and color text.
struct EditorSettings: Equatable {
    var font: FontChoice = Pref.defaultFont
    var fontSize: CGFloat = Pref.defaultFontSize
    var lineLength: CGFloat = Pref.defaultLineLength
    var lineSpacing: CGFloat = Pref.defaultLineSpacing
    var focusMode = false
    var focusUnit: FocusUnit = .sentence
    var typewriter = false
    var syntaxHighlight = false
    var wordClasses: Set<String> = StoredSet.decode(Pref.allWordClasses)
    var styleCheck = false
    var styleRules: Set<String> = StoredSet.decode(Pref.allStyleRules)

    /// Focus Mode keeps the current line centered, like Typewriter Mode.
    var centersCaret: Bool { typewriter || focusMode }

    /// Whether a change requires re-applying text attributes (vs. only layout or dimming).
    func needsRestyle(from old: EditorSettings) -> Bool {
        font != old.font || fontSize != old.fontSize || lineSpacing != old.lineSpacing
            || syntaxHighlight != old.syntaxHighlight || wordClasses != old.wordClasses
            || styleCheck != old.styleCheck || styleRules != old.styleRules
    }
}
