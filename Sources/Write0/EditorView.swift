import AppKit
import SwiftUI
import Write0Core

/// Per-window state shared between the editor, the status bar and the preview.
@MainActor
final class EditorState: ObservableObject {
    @Published var stats = TextStats("")
    @Published var selectionWords = 0
    @Published var isTyping = false
    /// Editor scroll position, 0…1, mirrored by the preview.
    @Published var scrollFraction: CGFloat = 0

    func noteTyping() {
        if !isTyping { isTyping = true }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    func revealChrome() {
        if isTyping { isTyping = false }
    }
}

struct EditorView: NSViewRepresentable {
    @Binding var text: String
    var settings: EditorSettings
    var state: EditorState

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // Explicit TextKit 1 stack: temporary attributes (focus mode) and line-fragment
        // geometry (typewriter mode) are first-class there.
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = WriterTextView(frame: .zero, textContainer: container)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = Theme.background
        textView.insertionPointColor = Theme.accent
        textView.selectedTextAttributes = [.backgroundColor: Theme.selection]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.setAccessibilityLabel("Document text")

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.background
        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        let coordinator = context.coordinator
        coordinator.textView = textView
        storage.delegate = coordinator
        NotificationCenter.default.addObserver(
            coordinator, selector: #selector(Coordinator.viewportChanged(_:)),
            name: NSView.frameDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(
            coordinator, selector: #selector(Coordinator.scrolled(_:)),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView)

        coordinator.configure(settings: settings, force: true)
        textView.string = text
        coordinator.restyle(full: true)
        coordinator.refreshStats()
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            coordinator.viewportChanged(nil)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }

        // Text replaced from outside the editor (e.g. Revert To Saved).
        if textView.string != text, !coordinator.isEditing {
            let selection = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            coordinator.restyle(full: true)
            coordinator.refreshStats()
        }
        coordinator.configure(settings: settings, force: false)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: EditorView
        weak var textView: WriterTextView?
        private let highlighter = Highlighter()
        private var appliedSettings: EditorSettings?
        private var pendingEdit: NSRange?
        private var statsWork: DispatchWorkItem?
        var isEditing = false

        init(_ parent: EditorView) { self.parent = parent }

        func configure(settings: EditorSettings, force: Bool) {
            guard let textView else { return }
            let old = appliedSettings
            guard force || old != settings else { return }
            appliedSettings = settings
            textView.settings = settings
            textView.characterWidth = highlighter.characterWidth(for: settings)
            textView.typingAttributes = highlighter.typingAttributes(for: settings)
            textView.columnGutter = highlighter.gutter
            if let old, settings.needsRestyle(from: old) { restyle(full: true) }
            textView.updateLayoutMetrics()
            textView.updateFocusDimming()
            if settings.typewriter {
                DispatchQueue.main.async { textView.centerCaret() }
            }
        }

        func restyle(full: Bool) {
            guard let textView, let storage = textView.textStorage, let settings = appliedSettings else { return }
            var range: NSRange?
            if !full, let edit = pendingEdit {
                let ns = storage.string as NSString
                let clamped = NSIntersectionRange(edit, NSRange(location: 0, length: ns.length))
                range = ns.paragraphRange(for: NSRange(location: clamped.location, length: clamped.length))
            }
            pendingEdit = nil
            // Style checks and word classes look across the paragraph; restyling the edited
            // paragraphs is enough unless fences moved (handled inside `apply`).
            highlighter.apply(to: storage, settings: settings, restricting: range)
            textView.columnGutter = highlighter.gutter
            textView.typingAttributes = highlighter.typingAttributes(for: settings)
            textView.updateFocusDimming()
        }

        func refreshStats() {
            guard let textView else { return }
            let text = textView.string
            parent.state.stats = TextStats(text)
            updateSelectionStats()
        }

        private func updateSelectionStats() {
            guard let textView else { return }
            let selection = textView.selectedRange()
            let words = selection.length > 0
                ? TextStats((textView.string as NSString).substring(with: selection)).words : 0
            if parent.state.selectionWords != words { parent.state.selectionWords = words }
        }

        // MARK: NSTextStorageDelegate

        nonisolated func textStorage(
            _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
            range editedRange: NSRange, changeInLength delta: Int
        ) {
            guard editedMask.contains(.editedCharacters) else { return }
            MainActor.assumeIsolated {
                if let pending = pendingEdit {
                    // Shift the older range if the new edit happened before it.
                    var shifted = pending
                    if editedRange.location <= pending.location { shifted.location += delta }
                    pendingEdit = NSUnionRange(shifted, editedRange)
                } else {
                    pendingEdit = editedRange
                }
            }
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            isEditing = true
            parent.text = textView.string
            isEditing = false
            if !textView.hasMarkedText() { restyle(full: false) }
            parent.state.noteTyping()

            // Word counts are cheap, but there's no need to recount on every keystroke.
            statsWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refreshStats() }
            statsWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView else { return }
            textView.updateFocusDimming()
            if textView.settings.typewriter { textView.centerCaret() }
            updateSelectionStats()
        }

        // MARK: Viewport

        @objc func viewportChanged(_ notification: Notification?) {
            textView?.updateLayoutMetrics()
        }

        @objc func scrolled(_ notification: Notification) {
            guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
            let maxY = textView.frame.height - clip.bounds.height
            let fraction = maxY > 0 ? min(1, max(0, clip.bounds.origin.y / maxY)) : 0
            if abs(fraction - parent.state.scrollFraction) > 0.002 {
                parent.state.scrollFraction = fraction
            }
        }
    }
}
