import SwiftUI
import Write0Core

struct SettingsView: View {
    var body: some View {
        TabView {
            EditorSettingsPane()
                .tabItem { Label("Editor", systemImage: "textformat") }
            HighlightSettingsPane()
                .tabItem { Label("Highlighting", systemImage: "highlighter") }
        }
        .frame(width: 460)
        .scenePadding()
    }
}

private struct EditorSettingsPane: View {
    @AppStorage(Pref.appearance) private var appearance: AppearanceChoice = .system
    @AppStorage(Pref.font) private var font: FontChoice = Pref.defaultFont
    @AppStorage(Pref.fontSize) private var fontSize = Pref.defaultFontSize
    @AppStorage(Pref.lineLength) private var lineLength = Pref.defaultLineLength
    @AppStorage(Pref.lineSpacing) private var lineSpacing = Pref.defaultLineSpacing
    @AppStorage(Pref.focusUnit) private var focusUnit: FocusUnit = .sentence
    @AppStorage(Pref.responsiveText) private var responsiveText = true

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceChoice.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { _, value in value.apply() }

            Picker("Font", selection: $font) {
                ForEach(FontChoice.allCases) { choice in
                    Text(choice.label).font(Font(choice.font(size: 13))).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            LabeledContent("Text size") {
                HStack {
                    Slider(value: $fontSize, in: 12...28, step: 1)
                    Text("\(Int(fontSize)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            Toggle("Scale text with window size", isOn: $responsiveText)
                .help("Text grows in wide and full-screen windows; the line length in characters stays the same.")
            LabeledContent("Line length") {
                HStack {
                    Slider(value: $lineLength, in: 40...100, step: 2)
                    Text("\(Int(lineLength)) ch").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            LabeledContent("Line spacing") {
                HStack {
                    Slider(value: $lineSpacing, in: 1.1...2.0, step: 0.05)
                    Text(String(format: "%.2f", lineSpacing)).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            Picker("Focus Mode dims all but the current", selection: $focusUnit) {
                ForEach(FocusUnit.allCases) { Text($0.label).tag($0) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct HighlightSettingsPane: View {
    @AppStorage(Pref.syntaxHighlight) private var syntaxHighlight = false
    @AppStorage(Pref.wordClasses) private var wordClasses = Pref.allWordClasses
    @AppStorage(Pref.styleCheck) private var styleCheck = false
    @AppStorage(Pref.styleRules) private var styleRules = Pref.allStyleRules

    var body: some View {
        Form {
            Section {
                Toggle("Syntax Highlight", isOn: $syntaxHighlight)
                ForEach(WordClass.allCases) { wordClass in
                    Toggle(isOn: membership(wordClass.rawValue, in: $wordClasses)) {
                        Text(wordClass.label).foregroundStyle(Color(nsColor: Theme.color(for: wordClass)))
                    }
                    .disabled(!syntaxHighlight)
                }
            } footer: {
                Text("Colors parts of speech so you can see how your sentences are built.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Style Check", isOn: $styleCheck)
                ForEach(StyleCheck.rules) { rule in
                    Toggle(isOn: membership(rule.id, in: $styleRules)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.label).foregroundStyle(Color(nsColor: Theme.color(forRule: rule.id)))
                            Text(rule.description).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!styleCheck)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minHeight: 520)
    }

    private func membership(_ id: String, in storage: Binding<String>) -> Binding<Bool> {
        Binding(
            get: { StoredSet.decode(storage.wrappedValue).contains(id) },
            set: { _ in storage.wrappedValue = StoredSet.toggled(storage.wrappedValue, id) })
    }
}
