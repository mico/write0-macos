import AppKit
import Write0Core

/// The writing surface: a TextKit 1 `NSTextView` with a centered text column, a text-height blue
/// caret that fades as it blinks, typewriter scrolling, focus dimming, list continuation and
/// Markdown formatting commands.
final class WriterTextView: NSTextView {
    var settings = EditorSettings()
    var columnGutter: CGFloat = 0
    var characterWidth: CGFloat = 8
    /// Larger top/bottom margins, used in full screen.
    var isFullScreen = false {
        didSet { if isFullScreen != oldValue { updateLayoutMetrics() } }
    }

    /// Called when a live window resize ends, to re-scale the text once.
    var onLiveResizeEnded: (() -> Void)?

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        onLiveResizeEnded?()
    }

    private static let minimumHorizontalInset: CGFloat = 28
    private static let verticalInset: CGFloat = 56

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: Caret

    private let caret = CaretLayer()
    /// When the text last changed; selection changes right after an edit aren't animated.
    private var lastEdit: CFTimeInterval = 0

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        wantsLayer = true
        layer?.addSublayer(caret)
        // The system caret is replaced by `caret`; keep it invisible in case AppKit still draws one.
        insertionPointColor = .clear
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(windowKeyChanged(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        caret.hide()  // stops its blink timer, which holds the layer
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {}

    @objc private func windowKeyChanged(_ notification: Notification) {
        guard (notification.object as? NSWindow) === window else { return }
        updateCaret()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeLiveScroll()
        // Early enough for a window that is restored straight into full screen.
        if let window { FullScreenChrome.install(on: window) }
        updateCaret()
    }

    override func becomeFirstResponder() -> Bool {
        defer { updateCaret() }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { updateCaret() }
        return super.resignFirstResponder()
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        lastEdit = CACurrentMediaTime()
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateCaret()
    }

    // MARK: Live scrolling

    /// True while the user scrolls (trackpad momentum included). The caret stops blinking then:
    /// a forever-repeating fade inside the scrolled text makes the system pick a low refresh rate
    /// for the window, and in full screen, where this window is all that's on the display,
    /// scrolling visibly stutters.
    private var isLiveScrolling = false
    private weak var observedScrollView: NSScrollView?

    private func observeLiveScroll() {
        guard let scrollView = enclosingScrollView, scrollView !== observedScrollView else { return }
        let center = NotificationCenter.default
        if let old = observedScrollView {
            center.removeObserver(self, name: NSScrollView.willStartLiveScrollNotification, object: old)
            center.removeObserver(self, name: NSScrollView.didEndLiveScrollNotification, object: old)
        }
        observedScrollView = scrollView
        center.addObserver(
            self, selector: #selector(liveScrollStarted(_:)),
            name: NSScrollView.willStartLiveScrollNotification, object: scrollView)
        center.addObserver(
            self, selector: #selector(liveScrollEnded(_:)),
            name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
    }

    @objc private func liveScrollStarted(_ notification: Notification) {
        isLiveScrolling = true
        caret.pauseBlink()
    }

    @objc private func liveScrollEnded(_ notification: Notification) {
        isLiveScrolling = false
        updateCaret()
    }

    /// Shows the caret at the insertion point, sized to the text rather than the whole line,
    /// and restarts its blink so it stays solid while you type or move.
    func updateCaret() {
        let selection = selectedRange()
        let active = window?.isKeyWindow == true && window?.firstResponder === self && isEditable
        guard active, selection.length == 0, let frame = caretFrame(at: selection.location) else {
            caret.hide()
            return
        }
        if caret.superlayer !== layer { layer?.addSublayer(caret) }
        caret.contentsScale = window?.backingScaleFactor ?? 2
        caret.show(at: frame, blinks: !Self.reduceMotion && !isLiveScrolling)
    }

    private func caretFrame(at location: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let length = (string as NSString).length
        let location = min(location, length)
        let font = (typingAttributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: settings.fontSize)
        layoutManager.ensureLayout(for: textContainer)

        // The insertion rect spans the whole line fragment, including the extra line spacing.
        var count = 0
        guard let rects = layoutManager.rectArray(
            forCharacterRange: NSRange(location: location, length: 0),
            withinSelectedCharacterRange: NSRange(location: location, length: 0),
            in: textContainer, rectCount: &count), count > 0
        else { return nil }
        let line = rects[0]

        // Baseline: from the glyph when there is one on this line, else the bottom of the fragment
        // (TextKit 1 puts the extra spacing of `lineHeightMultiple` above the glyphs).
        // An empty paragraph holds only its newline glyph, which TextKit places at the bottom of
        // the fragment rather than on the baseline, so it gets the fallback too.
        var baseline = line.maxY + font.descender
        let text = string as NSString
        let onExtraLine = length == 0 || (location == length && text.character(at: length - 1) == 10)
        let onEmptyLine = location < length && text.character(at: location) == 10
            && (location == 0 || text.character(at: location - 1) == 10)
        if !onExtraLine && !onEmptyLine {
            let glyph = layoutManager.glyphIndexForCharacter(at: location == length ? length - 1 : location)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            if abs(fragment.minY - line.minY) < 0.5 {
                baseline = fragment.minY + layoutManager.location(forGlyphAt: glyph).y
            }
        }

        // Sized like iA Writer's caret: as tall as a line (≈2.4 cap heights), centered on the
        // capitals, ≈0.24 cap heights wide with fully rounded ends, and centered on the insertion point.
        let origin = textContainerOrigin
        let scale = window?.backingScaleFactor ?? 2
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        let cap = font.capHeight > 0 ? font.capHeight : font.pointSize * 0.7
        let width = max(2, snap(cap * 0.24))
        let height = min(snap(cap * 2.4), line.height)
        let center = baseline - cap / 2
        let x = snap(line.minX + origin.x - width / 2)
        return NSRect(x: x, y: snap(center - height / 2 + origin.y), width: width, height: height)
    }

    // MARK: Layout

    /// Centers a column of `lineLength` characters and, when the caret is kept centered, pads
    /// top and bottom by half the viewport so the first and last lines can reach the middle.
    func updateLayoutMetrics() {
        guard let scrollView = enclosingScrollView else { return }
        let viewport = scrollView.contentSize
        let column = characterWidth * settings.lineLength
        let horizontal = max(Self.minimumHorizontalInset, (viewport.width - column) / 2 - columnGutter)
        let margin = isFullScreen ? max(Self.verticalInset, viewport.height * 0.18) : Self.verticalInset
        let vertical = settings.centersCaret ? max(margin, viewport.height / 2) : margin
        let inset = NSSize(width: horizontal.rounded(), height: vertical.rounded())
        if textContainerInset != inset {
            textContainerInset = inset
            if settings.centersCaret { centerCaret() }
        }
        updateCaret()
    }

    // MARK: Typewriter

    override func scrollRangeToVisible(_ range: NSRange) {
        if settings.centersCaret, range.length == 0 || range == selectedRange() {
            if !defersFocusUpdate { centerCaret() }
        } else {
            super.scrollRangeToVisible(range)
        }
    }

    /// Whether a smooth centering scroll is in flight.
    private var isAnimatingScroll = false

    /// Scrolls so the caret's line sits in the middle of the viewport. Typing and keyboard
    /// navigation jump there at once; after a click or selection the scroll glides (`animated`).
    func centerCaret(animated: Bool = false) {
        guard settings.centersCaret, let layoutManager, let textContainer,
            let scrollView = enclosingScrollView
        else { return }
        let clip = scrollView.contentView
        let caret = caretRect(layoutManager: layoutManager, textContainer: textContainer)
        let target = caret.midY + textContainerOrigin.y - clip.bounds.height / 2
        let maxY = max(0, frame.height - clip.bounds.height)
        let point = NSPoint(x: clip.bounds.origin.x, y: min(max(0, target), maxY))

        if animated, !Self.reduceMotion {
            guard abs(point.y - clip.bounds.origin.y) > 0.5 else { return }
            let distance = abs(point.y - clip.bounds.origin.y)
            isAnimatingScroll = true
            NSAnimationContext.runAnimationGroup { context in
                // Longer moves take a little longer, within a short range.
                context.duration = min(0.45, max(0.22, Double(distance) / 2000))
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                clip.animator().setBoundsOrigin(point)
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    self?.isAnimatingScroll = false
                    scrollView.reflectScrolledClipView(clip)
                }
            }
            return
        }

        if isAnimatingScroll {
            // Replace the running animation, or it would keep pulling the view to its old target.
            isAnimatingScroll = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                clip.animator().setBoundsOrigin(point)
            }
            scrollView.reflectScrolledClipView(clip)
        } else if abs(point.y - clip.bounds.origin.y) > 0.5 {
            clip.setBoundsOrigin(point)
            scrollView.reflectScrolledClipView(clip)
        }
    }

    private func caretRect(layoutManager: NSLayoutManager, textContainer: NSTextContainer) -> NSRect {
        let location = selectedRange().location
        let length = (string as NSString).length
        layoutManager.ensureLayout(for: textContainer)
        if length == 0 || location >= length,
            !layoutManager.extraLineFragmentRect.isEmpty
        {
            return layoutManager.extraLineFragmentRect
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(location, max(0, length - 1)))
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }

    // MARK: Mouse selection

    /// True while a click or drag is being tracked, and for a double-click interval after it.
    /// Moving the focus or re-centering the line then would shift the text under the pointer,
    /// so a double-click or drag would land on the wrong words. Like iA Writer, the focus
    /// catches up once the mouse has settled.
    private(set) var defersFocusUpdate = false
    private var deferredFocusWork: DispatchWorkItem?

    override func mouseDown(with event: NSEvent) {
        deferredFocusWork?.cancel()
        defersFocusUpdate = true
        // NSTextView tracks the click and any drag inside `super`, returning on mouse up.
        super.mouseDown(with: event)
        let work = DispatchWorkItem { [weak self] in self?.applyDeferredFocus() }
        deferredFocusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }

    override func keyDown(with event: NSEvent) {
        if defersFocusUpdate { applyDeferredFocus() }
        super.keyDown(with: event)
    }

    private func applyDeferredFocus() {
        deferredFocusWork?.cancel()
        deferredFocusWork = nil
        guard defersFocusUpdate else { return }
        defersFocusUpdate = false
        updateFocusDimming(animated: true)
        centerCaret(animated: true)
        updateCaret()
    }

    // MARK: Focus mode

    /// The range currently left undimmed, to tell when the focus moves.
    private var focusedRange: NSRange?
    /// Snapshot of the previous dimming, faded out over the new one.
    private var fadeLayer: CALayer?

    /// Dims everything except the current sentence or paragraph, using temporary attributes so
    /// the document's own styling is untouched. Style-check marks and link underlines outside
    /// the focus are hidden too. When the focus moves by navigation (not typing), the change
    /// cross-fades.
    func updateFocusDimming(animated: Bool = false) {
        guard let layoutManager else { return }
        let ns = string as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard settings.focusMode, ns.length > 0 else {
            focusedRange = nil
            for key in [NSAttributedString.Key.foregroundColor, .backgroundColor, .underlineColor] {
                layoutManager.removeTemporaryAttribute(key, forCharacterRange: full)
            }
            return
        }

        let caretLocation = min(selectedRange().location, ns.length)
        var paragraph = ns.paragraphRange(for: NSRange(location: caretLocation, length: 0))
        // Exclude the trailing newline so the caret on an empty line doesn't light the next one.
        while paragraph.length > 0, ns.character(at: paragraph.end - 1) == 10 { paragraph.length -= 1 }

        var focus = paragraph
        if settings.focusUnit == .sentence, paragraph.length > 0 {
            focus = SentenceFinder.sentence(in: string, paragraph: paragraph, containing: caretLocation)
        }
        if selectedRange().length > 0 {
            focus = NSUnionRange(focus, selectedRange())
        }

        let moved = focusedRange.map { $0.location != focus.location } ?? false
        let justEdited = CACurrentMediaTime() - lastEdit < 0.1
        if animated, moved, !justEdited, !Self.reduceMotion { snapshotForFade() }
        focusedRange = focus

        for key in [NSAttributedString.Key.foregroundColor, .backgroundColor, .underlineColor] {
            layoutManager.removeTemporaryAttribute(key, forCharacterRange: full)
        }
        let before = NSRange(location: 0, length: focus.location)
        let after = NSRange(location: focus.end, length: ns.length - focus.end)
        for range in [before, after] where range.length > 0 {
            layoutManager.addTemporaryAttributes(
                [.foregroundColor: Theme.dimmed, .underlineColor: NSColor.clear], forCharacterRange: range)
            // Style-check highlights fade away; code backgrounds stay as faint boxes.
            textStorage?.enumerateAttribute(.backgroundColor, in: range) { value, run, _ in
                guard let color = value as? NSColor, color !== Theme.codeBackground else { return }
                layoutManager.addTemporaryAttribute(.backgroundColor, value: NSColor.clear, forCharacterRange: run)
            }
        }
    }

    /// Captures the visible text as it looks now and fades that picture out over the new state.
    private func snapshotForFade() {
        guard let layer, let rep = bitmapImageRepForCachingDisplay(in: visibleRect) else { return }
        cacheDisplay(in: visibleRect, to: rep)

        fadeLayer?.removeFromSuperlayer()
        let snapshot = CALayer()
        snapshot.contents = rep.cgImage
        snapshot.frame = visibleRect
        snapshot.contentsGravity = .resize
        snapshot.zPosition = 1
        layer.addSublayer(snapshot)
        fadeLayer = snapshot

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak snapshot] in
            snapshot?.removeFromSuperlayer()
            if self?.fadeLayer === snapshot { self?.fadeLayer = nil }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        snapshot.opacity = 0
        snapshot.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: Lists

    private static let listLine = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-*+]|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)

    /// Return continues a list; Return on an empty item ends it.
    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let selection = selectedRange()
        guard selection.length == 0, !hasMarkedText() else { return super.insertNewline(sender) }
        let lineRange = ns.lineRange(for: NSRange(location: selection.location, length: 0))
        let lineStart = lineRange.location
        let beforeCaret = ns.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        guard let match = Self.listLine.firstMatch(
            in: beforeCaret, range: NSRange(location: 0, length: (beforeCaret as NSString).length))
        else { return super.insertNewline(sender) }

        let line = beforeCaret as NSString
        let rest = ns.substring(with: NSRange(location: selection.location, length: lineRange.end - selection.location))
        let isEmptyItem = match.range.length == line.length && rest.trimmingCharacters(in: .newlines).isEmpty
        if isEmptyItem {
            // End the list: remove the dangling marker.
            insertText("", replacementRange: NSRange(location: lineStart, length: match.range.length))
            return
        }

        let indent = line.substring(with: match.range(at: 1))
        var marker = line.substring(with: match.range(at: 2))
        if match.range(at: 3).location != NSNotFound, let number = Int(line.substring(with: match.range(at: 3))) {
            marker = "\(number + 1)" + line.substring(with: match.range(at: 4))
        }
        let spacing = line.substring(with: match.range(at: 5))
        let task = match.range(at: 6).location != NSNotFound ? "[ ] " : ""
        insertText("\n" + indent + marker + spacing + task, replacementRange: selection)
    }

    override func insertTab(_ sender: Any?) {
        if adjustListIndent(indent: true) { return }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if adjustListIndent(indent: false) { return }
        super.insertBacktab(sender)
    }

    /// Tab / Shift-Tab on a list line nests or un-nests the item.
    private func adjustListIndent(indent: Bool) -> Bool {
        let ns = string as NSString
        let selection = selectedRange()
        let lineRange = ns.lineRange(for: selection)
        let line = ns.substring(with: lineRange)
        guard Self.listLine.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
        else { return false }
        if indent {
            insertText("    ", replacementRange: NSRange(location: lineRange.location, length: 0))
            setSelectedRange(NSRange(location: selection.location + 4, length: selection.length))
        } else {
            let leading = line.prefix { $0 == " " }.count
            let remove = min(4, leading)
            guard remove > 0 else { return true }
            insertText("", replacementRange: NSRange(location: lineRange.location, length: remove))
            setSelectedRange(
                NSRange(location: max(lineRange.location, selection.location - remove), length: selection.length))
        }
        return true
    }

    // MARK: Formatting commands (reached through the responder chain from the Format menu)

    @objc func formatBold(_ sender: Any?) { toggleWrap("**") }
    @objc func formatItalic(_ sender: Any?) { toggleWrap("_") }
    @objc func formatStrikethrough(_ sender: Any?) { toggleWrap("~~") }
    @objc func formatCode(_ sender: Any?) { toggleWrap("`") }

    @objc func formatLink(_ sender: Any?) {
        let selection = selectedRange()
        let selected = (string as NSString).substring(with: selection)
        let looksLikeURL = selected.hasPrefix("http://") || selected.hasPrefix("https://")
        let replacement = looksLikeURL ? "[](\(selected))" : "[\(selected)]()"
        insertText(replacement, replacementRange: selection)
        // Put the caret where the missing part goes.
        let caret = looksLikeURL
            ? selection.location + 1
            : selection.location + (selected as NSString).length + 3
        setSelectedRange(NSRange(location: caret, length: 0))
    }

    @objc func formatHeading(_ sender: Any?) {
        let level = (sender as? NSMenuItem)?.tag ?? 1
        setLinePrefix { existing in
            let stripped = existing.replacingOccurrences(of: #"^#{1,6}[ \t]+"#, with: "", options: .regularExpression)
            let current = existing.count - existing.drop { $0 == "#" }.count
            return current == level ? stripped : String(repeating: "#", count: level) + " " + stripped
        }
    }

    @objc func formatTask(_ sender: Any?) {
        setLinePrefix { line in
            if line.hasPrefix("- [ ] ") { return "- [x] " + line.dropFirst(6) }
            if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") { return String(line.dropFirst(6)) }
            return "- [ ] " + line
        }
    }

    @objc func formatQuote(_ sender: Any?) {
        setLinePrefix { line in line.hasPrefix("> ") ? String(line.dropFirst(2)) : "> " + line }
    }

    private func setLinePrefix(_ transform: (String) -> String) {
        let ns = string as NSString
        var lineRange = ns.lineRange(for: selectedRange())
        if lineRange.length > 0, ns.character(at: lineRange.end - 1) == 10 { lineRange.length -= 1 }
        let lines = ns.substring(with: lineRange).components(separatedBy: "\n")
        let replaced = lines.map(transform).joined(separator: "\n")
        insertText(replaced, replacementRange: lineRange)
        setSelectedRange(NSRange(location: lineRange.location + (replaced as NSString).length, length: 0))
    }

    private func toggleWrap(_ marker: String) {
        let ns = string as NSString
        let selection = selectedRange()
        let m = (marker as NSString).length
        // Already wrapped just outside the selection → unwrap.
        if selection.location >= m, selection.end + m <= ns.length,
            ns.substring(with: NSRange(location: selection.location - m, length: m)) == marker,
            ns.substring(with: NSRange(location: selection.end, length: m)) == marker
        {
            let outer = NSRange(location: selection.location - m, length: selection.length + 2 * m)
            insertText(ns.substring(with: selection), replacementRange: outer)
            setSelectedRange(NSRange(location: selection.location - m, length: selection.length))
            return
        }
        let selected = ns.substring(with: selection)
        // Selection includes the markers → unwrap.
        if selected.count > 2 * marker.count, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = String(selected.dropFirst(marker.count).dropLast(marker.count))
            insertText(inner, replacementRange: selection)
            setSelectedRange(NSRange(location: selection.location, length: (inner as NSString).length))
            return
        }
        insertText(marker + selected + marker, replacementRange: selection)
        setSelectedRange(NSRange(location: selection.location + m, length: selection.length))
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, NSStringFromSelector(action).hasPrefix("format") {
            return isEditable
        }
        return super.validateUserInterfaceItem(item)
    }
}

/// The insertion point: a rounded blue bar as tall as the text. It stays solid right after the
/// caret moves, then blinks with a short fade instead of switching on and off. It holds still
/// while the text scrolls (see `WriterTextView.isLiveScrolling`). A plain layer
/// (not a view) so AppKit doesn't fold it into the text view's own drawing.
final class CaretLayer: CALayer {
    override init() {
        super.init()
        backgroundColor = Theme.caret.cgColor
        zPosition = 10
        isHidden = true
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // The blink is timed with timers, one short fade at a time, rather than as a repeating
    // Core Animation keyframe animation. A forever-running animation keeps the window's
    // display link going and lets the system drop the refresh rate for it; in full screen
    // that made scrolling stutter, even when it started between fades.
    private static let holdOn: TimeInterval = 0.5
    private static let holdOff: TimeInterval = 0.3
    private static let fade: TimeInterval = 0.15
    private var blinkTimer: Timer?

    /// Moves the caret without implicit animation and restarts the blink.
    func show(at frame: CGRect, blinks: Bool) {
        stopBlink()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.frame = frame
        cornerRadius = frame.width / 2
        isHidden = false
        opacity = 1
        CATransaction.commit()
        // Solid for a moment after the caret moves, then the first fade.
        if blinks { scheduleBlink(after: 0.5 + Self.holdOn, fadingOut: true) }
    }

    /// Holds the caret solid, e.g. while the text scrolls.
    func pauseBlink() {
        stopBlink()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = 1
        CATransaction.commit()
    }

    func hide() {
        stopBlink()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = true
        opacity = 1
        CATransaction.commit()
    }

    private func stopBlink() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        removeAnimation(forKey: "blink")
    }

    /// Whether the next scheduled step fades the caret out (else in).
    private var nextFadesOut = true

    private func scheduleBlink(after delay: TimeInterval, fadingOut: Bool) {
        nextFadesOut = fadingOut
        let timer = Timer(
            timeInterval: delay, target: self, selector: #selector(blinkStep(_:)), userInfo: nil, repeats: false)
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    @objc private func blinkStep(_ timer: Timer) {
        let fadingOut = nextFadesOut
        let target: Float = fadingOut ? 0 : 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1 - target
        fade.toValue = target
        fade.duration = Self.fade
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = target
        add(fade, forKey: "blink")
        CATransaction.commit()
        let hold = fadingOut ? Self.holdOff : Self.holdOn
        scheduleBlink(after: Self.fade + hold, fadingOut: !fadingOut)
    }
}
