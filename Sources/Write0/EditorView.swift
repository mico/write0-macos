import AppKit
import SwiftUI
import Write0Core

/// Per-window state shared between the editor, the status bar and the preview.
@MainActor
final class EditorState: ObservableObject {
    @Published var stats = TextStats("")
    @Published var selectionWords = 0
    @Published var isTyping = false
    /// Editor scroll position, mirrored by the preview. Kept out of this object's published
    /// state so scrolling doesn't re-render the whole document view on every step.
    let scroll = ScrollSync()
    /// The window is in full screen: chrome is hidden and the counter only shows at the bottom edge.
    @Published var isFullScreen = false
    @Published var pointerNearBottom = false

    func noteTyping() {
        if !isTyping { isTyping = true }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    func revealChrome() {
        if isTyping { isTyping = false }
    }
}

/// The editor's scroll position, 0…1, which the preview follows.
@MainActor
final class ScrollSync: ObservableObject {
    @Published var fraction: CGFloat = 0
}

struct EditorView: NSViewRepresentable {
    @Binding var text: String
    var settings: EditorSettings
    /// Scale the text with the window width, keeping the line length in characters.
    var responsiveText: Bool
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
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
            NotificationCenter.default.addObserver(
                coordinator, selector: #selector(Coordinator.fullScreenChanged(_:)), name: name, object: nil)
        }
        textView.onLiveResizeEnded = { [weak coordinator] in coordinator?.viewportChanged(nil) }

        coordinator.configure(settings: settings, force: true)
        textView.string = text
        coordinator.syncedText = text
        coordinator.restyle(full: true)
        coordinator.refreshStats()
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            if let window = textView.window { FullScreenChrome.install(on: window) }
            coordinator.setFullScreen(textView.window?.styleMask.contains(.fullScreen) == true)
            coordinator.viewportChanged(nil)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }

        // Text replaced from outside the editor (e.g. Revert To Saved). Compared with the last
        // text exchanged with the binding rather than `textView.string`: that comparison walks
        // the whole document, while this one usually sees the same string storage and returns
        // at once.
        if text != coordinator.syncedText, !coordinator.isEditing {
            let selection = textView.selectedRange()
            textView.string = text
            coordinator.syncedText = text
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
        /// The settings in effect, with the text size scaled for the window.
        private var appliedSettings: EditorSettings?
        private var requestedSettings: EditorSettings?
        private var pendingEdit: NSRange?
        private var statsWork: DispatchWorkItem?
        var isEditing = false
        /// The text last passed between the editor and the `text` binding.
        var syncedText = ""

        init(_ parent: EditorView) { self.parent = parent }

        func configure(settings requested: EditorSettings, force: Bool) {
            guard let textView else { return }
            requestedSettings = requested
            let settings = scaled(requested)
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
            if settings.centersCaret {
                DispatchQueue.main.async { textView.centerCaret() }
            }
        }

        /// Text grows gently with the window so a wide or full-screen window isn't a thin strip of
        /// small type. The size is relative to the default 960 pt window and snaps to half points.
        private func scaled(_ settings: EditorSettings) -> EditorSettings {
            guard parent.responsiveText, let width = textView?.enclosingScrollView?.contentSize.width, width > 0
            else { return settings }
            let factor = min(1.6, max(0.85, pow(width / 960, 0.7)))
            var scaled = settings
            scaled.fontSize = (settings.fontSize * factor * 2).rounded() / 2
            return scaled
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
            textView.updateCaret()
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
            let text = textView.string
            syncedText = text
            parent.text = text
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
            if !textView.defersFocusUpdate {
                textView.updateFocusDimming(animated: true)
                if textView.settings.centersCaret { textView.centerCaret() }
            }
            textView.updateCaret()
            updateSelectionStats()
        }

        // MARK: Viewport

        @objc func viewportChanged(_ notification: Notification?) {
            guard let textView else { return }
            // Re-scaling the text restyles the document, so wait for a live resize to finish.
            if let requestedSettings, !textView.inLiveResize {
                configure(settings: requestedSettings, force: false)
            }
            textView.updateLayoutMetrics()
        }

        @objc func fullScreenChanged(_ notification: Notification) {
            guard let window = notification.object as? NSWindow, window === textView?.window else { return }
            FullScreenChrome.install(on: window)
            setFullScreen(notification.name == NSWindow.willEnterFullScreenNotification)
        }

        func setFullScreen(_ fullScreen: Bool) {
            textView?.isFullScreen = fullScreen
            if parent.state.isFullScreen != fullScreen { parent.state.isFullScreen = fullScreen }
        }

        @objc func scrolled(_ notification: Notification) {
            guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
            let maxY = textView.frame.height - clip.bounds.height
            let fraction = maxY > 0 ? min(1, max(0, clip.bounds.origin.y / maxY)) : 0
            let scroll = parent.state.scroll
            if abs(fraction - scroll.fraction) > 0.002 { scroll.fraction = fraction }
        }
    }
}

/// Only the page shows in full screen: the toolbar slides down together with the menu bar when
/// the pointer reaches the top edge and slides away again when it leaves, like the title bar of
/// any full-screen app.
///
/// AppKit asks the window's delegate for these options as the window enters full screen. SwiftUI
/// owns that delegate, so instead of replacing it, the method is added to (or wrapped around) the
/// delegate's class once.
@MainActor
enum FullScreenChrome {
    private static let selector = #selector(NSWindowDelegate.window(_:willUseFullScreenPresentationOptions:))
    private static var patchedClasses = Set<ObjectIdentifier>()

    private typealias Options = @convention(c) (AnyObject, Selector, NSWindow, UInt) -> UInt
    private typealias Block = @convention(block) (AnyObject, NSWindow, UInt) -> UInt

    private static func adjusted(_ raw: UInt) -> UInt {
        NSApplication.PresentationOptions(rawValue: raw)
            .union([.fullScreen, .autoHideMenuBar, .autoHideToolbar]).rawValue
    }

    static func install(on window: NSWindow) {
        guard let delegate = window.delegate else { return }
        let cls: AnyClass = type(of: delegate)
        guard patchedClasses.insert(ObjectIdentifier(cls)).inserted else { return }

        if let method = class_getInstanceMethod(cls, selector) {
            // SwiftUI already answers: keep its options and add auto-hiding.
            let original = unsafeBitCast(method_getImplementation(method), to: Options.self)
            let block: Block = { object, window, proposed in
                adjusted(original(object, selector, window, proposed))
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        } else {
            let block: Block = { _, _, proposed in adjusted(proposed) }
            class_addMethod(cls, selector, imp_implementationWithBlock(block), "Q@:@Q")
        }
    }
}
