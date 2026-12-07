import SwiftUI
import Write0Core

struct DocumentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @StateObject private var state = EditorState()

    @AppStorage(Pref.font) private var font: FontChoice = .mono
    @AppStorage(Pref.fontSize) private var fontSize = Pref.defaultFontSize
    @AppStorage(Pref.lineLength) private var lineLength = Pref.defaultLineLength
    @AppStorage(Pref.lineSpacing) private var lineSpacing = Pref.defaultLineSpacing
    @AppStorage(Pref.appearance) private var appearance: AppearanceChoice = .system
    @AppStorage(Pref.focusMode) private var focusMode = false
    @AppStorage(Pref.focusUnit) private var focusUnit: FocusUnit = .sentence
    @AppStorage(Pref.typewriter) private var typewriter = false
    @AppStorage(Pref.syntaxHighlight) private var syntaxHighlight = false
    @AppStorage(Pref.wordClasses) private var wordClasses = Pref.allWordClasses
    @AppStorage(Pref.styleCheck) private var styleCheck = false
    @AppStorage(Pref.styleRules) private var styleRules = Pref.allStyleRules
    @AppStorage(Pref.showPreview) private var showPreview = false

    private var settings: EditorSettings {
        EditorSettings(
            font: font, fontSize: fontSize, lineLength: lineLength, lineSpacing: lineSpacing,
            focusMode: focusMode, focusUnit: focusUnit, typewriter: typewriter,
            syntaxHighlight: syntaxHighlight, wordClasses: StoredSet.decode(wordClasses),
            styleCheck: styleCheck, styleRules: StoredSet.decode(styleRules))
    }

    private var title: String {
        if let fileURL { return fileURL.deletingPathExtension().lastPathComponent }
        let firstLine = document.text.split(separator: "\n").first.map(String.init) ?? ""
        let heading = firstLine.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return heading.isEmpty ? "Untitled" : heading
    }

    var body: some View {
        HSplitView {
            EditorView(text: $document.text, settings: settings, state: state)
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { StatusBar(state: state) }

            if showPreview {
                PreviewView(markdown: document.text, font: font, scrollFraction: state.scrollFraction)
                    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: Theme.background))
            }
        }
        .frame(minWidth: 480, idealWidth: 960, minHeight: 360, idealHeight: 720)
        .background(Color(nsColor: Theme.background))
        .toolbar { toolbar }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onContinuousHover { _ in state.revealChrome() }
        .focusedSceneValue(\.exportContext, ExportContext(text: document.text, title: title))
        .onAppear { appearance.apply() }
        .onChange(of: appearance) { _, newValue in newValue.apply() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Group {
                Toggle(isOn: $focusMode) {
                    Label("Focus Mode", systemImage: "scope")
                }
                .help("Focus Mode — dim everything but the current \(focusUnit.rawValue) (⌘D)")

                Toggle(isOn: $typewriter) {
                    Label("Typewriter Mode", systemImage: "text.aligncenter")
                }
                .help("Typewriter Mode — keep the current line centered (⌥⌘T)")

                Toggle(isOn: $syntaxHighlight) {
                    Label("Syntax Highlight", systemImage: "highlighter")
                }
                .help("Syntax Highlight — color adjectives, nouns, adverbs, verbs and conjunctions (⌥⌘S)")

                Toggle(isOn: $styleCheck) {
                    Label("Style Check", systemImage: "text.badge.checkmark")
                }
                .help("Style Check — mark filler, clichés, passive voice and more (⌥⌘K)")

                Toggle(isOn: $showPreview) {
                    Label("Preview", systemImage: "sidebar.right")
                }
                .help("Preview (⌘R)")
            }
            .opacity(state.isTyping ? 0.0 : 1.0)
            .animation(.easeInOut(duration: 0.4), value: state.isTyping)
        }
    }
}

/// Word / character / reading-time counter. Click to cycle; fades away while you type.
struct StatusBar: View {
    @ObservedObject var state: EditorState
    @AppStorage(Pref.statusMetric) private var metric = 0

    private var label: String {
        if state.selectionWords > 0 {
            return "\(state.selectionWords) of \(state.stats.words) words"
        }
        switch metric % 4 {
        case 1: return "\(state.stats.characters) characters"
        case 2: return "\(state.stats.sentences) sentences"
        case 3: return state.stats.readingMinutes <= 1 ? "1 min read" : "\(state.stats.readingMinutes) min read"
        default: return state.stats.words == 1 ? "1 word" : "\(state.stats.words) words"
        }
    }

    var body: some View {
        Button {
            metric = (metric + 1) % 4
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Click to switch between words, characters, sentences and reading time")
        .padding(.bottom, 12)
        .opacity(state.isTyping ? 0 : 1)
        .animation(.easeInOut(duration: 0.4), value: state.isTyping)
        .accessibilityLabel(label)
    }
}
