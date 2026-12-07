import AppKit
import SwiftUI
import Write0Core

enum FontChoice: String, CaseIterable, Identifiable {
    case mono, sans, serif
    var id: String { rawValue }

    var label: String {
        switch self {
        case .mono: return "Mono"
        case .sans: return "Sans"
        case .serif: return "Serif"
        }
    }

    func font(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        switch self {
        case .mono:
            return .monospacedSystemFont(ofSize: size, weight: weight)
        case .sans:
            return .systemFont(ofSize: size, weight: weight)
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let descriptor = base.fontDescriptor.withDesign(.serif) {
                return NSFont(descriptor: descriptor, size: size) ?? base
            }
            return base
        }
    }

    var cssFamily: String {
        switch self {
        case .mono: return HTMLTemplate.monoFamily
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

    static let defaultFontSize = 17.0
    static let defaultLineLength = 64.0
    static let defaultLineSpacing = 1.45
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
    var font: FontChoice = .mono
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

    /// Whether a change requires re-applying text attributes (vs. only layout or dimming).
    func needsRestyle(from old: EditorSettings) -> Bool {
        font != old.font || fontSize != old.fontSize || lineSpacing != old.lineSpacing
            || syntaxHighlight != old.syntaxHighlight || wordClasses != old.wordClasses
            || styleCheck != old.styleCheck || styleRules != old.styleRules
    }
}
