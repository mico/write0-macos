import AppKit
import Write0Core

/// The writing surface: a TextKit 1 `NSTextView` with a centered text column, a thick blue
/// caret, typewriter scrolling, focus dimming, list continuation and Markdown formatting commands.
final class WriterTextView: NSTextView {
    var settings = EditorSettings()
    var columnGutter: CGFloat = 0
    var characterWidth: CGFloat = 8

    private let caretWidth: CGFloat = 2.5
    private static let minimumHorizontalInset: CGFloat = 28
    private static let verticalInset: CGFloat = 56

    // MARK: Caret

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        var rect = rect
        rect.size.width = caretWidth
        super.drawInsertionPoint(in: rect, color: Theme.accent, turnedOn: flag)
    }

    override func setNeedsDisplay(_ invalidRect: NSRect, avoidAdditionalLayout flag: Bool) {
        var rect = invalidRect
        rect.size.width += caretWidth - 1
        super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
    }

    // MARK: Layout

    /// Centers a column of `lineLength` characters and, in typewriter mode, pads top and
    /// bottom by half the viewport so the first and last lines can reach the middle.
    func updateLayoutMetrics() {
        guard let scrollView = enclosingScrollView else { return }
        let viewport = scrollView.contentSize
        let column = characterWidth * settings.lineLength
        let horizontal = max(Self.minimumHorizontalInset, (viewport.width - column) / 2 - columnGutter)
        let vertical = settings.typewriter ? max(Self.verticalInset, viewport.height / 2) : Self.verticalInset
        let inset = NSSize(width: horizontal.rounded(), height: vertical.rounded())
        if textContainerInset != inset {
            textContainerInset = inset
            if settings.typewriter { centerCaret() }
        }
    }

    // MARK: Typewriter

    override func scrollRangeToVisible(_ range: NSRange) {
        if settings.typewriter, range.length == 0 || range == selectedRange() {
            centerCaret()
        } else {
            super.scrollRangeToVisible(range)
        }
    }

    func centerCaret() {
        guard settings.typewriter, let layoutManager, let textContainer,
            let clip = enclosingScrollView?.contentView
        else { return }
        let caret = caretRect(layoutManager: layoutManager, textContainer: textContainer)
        let target = caret.midY + textContainerOrigin.y - clip.bounds.height / 2
        let maxY = max(0, frame.height - clip.bounds.height)
        let point = NSPoint(x: clip.bounds.origin.x, y: min(max(0, target), maxY))
        if abs(point.y - clip.bounds.origin.y) > 0.5 {
            clip.setBoundsOrigin(point)
            enclosingScrollView?.reflectScrolledClipView(clip)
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

    // MARK: Focus mode

    /// Dims everything except the current sentence or paragraph, using temporary attributes
    /// so the document's own styling is untouched.
    func updateFocusDimming() {
        guard let layoutManager else { return }
        let ns = string as NSString
        let full = NSRange(location: 0, length: ns.length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        guard settings.focusMode, ns.length > 0 else { return }

        let caret = min(selectedRange().location, ns.length)
        var paragraph = ns.paragraphRange(for: NSRange(location: caret, length: 0))
        // Exclude the trailing newline so the caret on an empty line doesn't light the next one.
        while paragraph.length > 0, ns.character(at: paragraph.end - 1) == 10 { paragraph.length -= 1 }

        var focus = paragraph
        if settings.focusUnit == .sentence, paragraph.length > 0 {
            focus = SentenceFinder.sentence(in: string, paragraph: paragraph, containing: caret)
        }
        if selectedRange().length > 0 {
            focus = NSUnionRange(focus, selectedRange())
        }
        if focus.location > 0 {
            layoutManager.addTemporaryAttribute(
                .foregroundColor, value: Theme.dimmed, forCharacterRange: NSRange(location: 0, length: focus.location))
        }
        if focus.end < ns.length {
            layoutManager.addTemporaryAttribute(
                .foregroundColor, value: Theme.dimmed,
                forCharacterRange: NSRange(location: focus.end, length: ns.length - focus.end))
        }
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
