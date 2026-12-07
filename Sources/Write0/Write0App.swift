import AppKit
import SwiftUI
import Write0Core

@main
struct Write0App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        FontLibrary.register()
        // Document apps show an Open panel at launch by default; write0 goes straight to writing
        // instead (see `AppDelegate.applicationShouldOpenUntitledFile`).
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            DocumentView(document: file.$document, fileURL: file.fileURL)
        }
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands { Write0Commands() }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let stored = UserDefaults.standard.string(forKey: Pref.appearance) ?? ""
        (AppearanceChoice(rawValue: stored) ?? .system).apply()
    }

    /// Called at launch (and when the Dock icon is clicked) if no document window is open.
    /// Reopens the most recent document if it still exists; otherwise a new untitled one opens.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        let controller = NSDocumentController.shared
        guard let url = controller.recentDocumentURLs.first(where: { FileManager.default.fileExists(atPath: $0.path) })
        else { return true }
        controller.openDocument(withContentsOf: url, display: true) { document, _, error in
            if document == nil || error != nil {
                controller.newDocument(nil)
            }
        }
        return false
    }
}

struct Write0Commands: Commands {
    @FocusedValue(\.exportContext) private var exportContext

    @AppStorage(Pref.showPreview) private var showPreview = false
    @AppStorage(Pref.focusMode) private var focusMode = false
    @AppStorage(Pref.focusUnit) private var focusUnit: FocusUnit = .sentence
    @AppStorage(Pref.typewriter) private var typewriter = false
    @AppStorage(Pref.syntaxHighlight) private var syntaxHighlight = false
    @AppStorage(Pref.styleCheck) private var styleCheck = false
    @AppStorage(Pref.fontSize) private var fontSize = Pref.defaultFontSize

    var body: some Commands {
        CommandGroup(replacing: .printItem) {
            Button("Print…") { exportContext.map(Exporter.print) }
                .keyboardShortcut("p")
                .disabled(exportContext == nil)
        }

        CommandGroup(after: .importExport) {
            Menu("Export") {
                Button("HTML…") { exportContext.map(Exporter.exportHTML) }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("PDF…") { exportContext.map(Exporter.exportPDF) }
                    .keyboardShortcut("e", modifiers: [.command, .option])
            }
            .disabled(exportContext == nil)
        }

        CommandGroup(after: .textEditing) {
            Menu("Find") {
                findButton("Find…", .showFindInterface, "f")
                findButton("Find and Replace…", .showReplaceInterface, "f", [.command, .option])
                findButton("Find Next", .nextMatch, "g")
                findButton("Find Previous", .previousMatch, "g", [.command, .shift])
                findButton("Use Selection for Find", .setSearchString, "e")
            }
        }

        CommandMenu("Format") {
            formatButton("Bold", #selector(WriterTextView.formatBold(_:)), "b")
            formatButton("Italic", #selector(WriterTextView.formatItalic(_:)), "i")
            formatButton("Strikethrough", #selector(WriterTextView.formatStrikethrough(_:)), "u", [.command, .shift])
            formatButton("Inline Code", #selector(WriterTextView.formatCode(_:)), "c", [.command, .option])
            formatButton("Link", #selector(WriterTextView.formatLink(_:)), "k")
            Divider()
            Menu("Heading") {
                ForEach(1...6, id: \.self) { level in
                    Button("Heading \(level)") {
                        let item = NSMenuItem()
                        item.tag = level
                        NSApp.sendAction(#selector(WriterTextView.formatHeading(_:)), to: nil, from: item)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(level)")), modifiers: .command)
                }
            }
            formatButton("Quote", #selector(WriterTextView.formatQuote(_:)), "'", [.command])
            formatButton("Task", #selector(WriterTextView.formatTask(_:)), "t", [.command, .shift])
        }

        CommandGroup(before: .toolbar) {
            Toggle("Preview", isOn: $showPreview)
                .keyboardShortcut("r")
            Divider()
            Toggle("Focus Mode", isOn: $focusMode)
                .keyboardShortcut("d")
            Picker("Focus On", selection: $focusUnit) {
                ForEach(FocusUnit.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Typewriter Mode", isOn: $typewriter)
                .keyboardShortcut("t", modifiers: [.command, .option])
            Toggle("Syntax Highlight", isOn: $syntaxHighlight)
                .keyboardShortcut("s", modifiers: [.command, .option])
            Toggle("Style Check", isOn: $styleCheck)
                .keyboardShortcut("k", modifiers: [.command, .option])
            Divider()
            Button("Bigger Text") { fontSize = min(40, fontSize + 1) }
                .keyboardShortcut("+")
            Button("Smaller Text") { fontSize = max(10, fontSize - 1) }
                .keyboardShortcut("-")
            Button("Actual Size") { fontSize = Pref.defaultFontSize }
                .keyboardShortcut("0")
            Divider()
        }
    }

    /// NSTextView's find bar reads the action from the sender's tag.
    private func findButton(
        _ title: String, _ action: NSTextFinder.Action, _ key: Character, _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) {
            let item = NSMenuItem()
            item.tag = action.rawValue
            NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: item)
        }
        .keyboardShortcut(KeyEquivalent(key), modifiers: modifiers)
    }

    private func formatButton(
        _ title: String, _ action: Selector, _ key: Character, _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) { NSApp.sendAction(action, to: nil, from: nil) }
            .keyboardShortcut(KeyEquivalent(key), modifiers: modifiers)
    }
}
