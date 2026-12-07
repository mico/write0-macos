import AppKit
import Write0Core

/// Applies Markdown styling, parts-of-speech colors and style-check marks to the text storage.
final class Highlighter {
    private let tagger = PartsOfSpeechTagger()
    private(set) var lastScan = SyntaxScan()

    private struct Fonts {
        let regular, bold, italic, boldItalic, code: NSFont
    }

    private var fonts: Fonts?
    private var fontKey: (FontChoice, CGFloat)?

    /// Width reserved left of the text column, where heading markers hang.
    private(set) var gutter: CGFloat = 0

    func characterWidth(for settings: EditorSettings) -> CGFloat {
        let font = settings.font.font(size: settings.fontSize)
        return ("0" as NSString).size(withAttributes: [.font: font]).width
    }

    private func fonts(for settings: EditorSettings) -> Fonts {
        if let fonts, let key = fontKey, key == (settings.font, settings.fontSize) { return fonts }
        let size = settings.fontSize
        let regular = settings.font.font(size: size)
        let bold = settings.font.font(size: size, weight: .bold)
        let made = Fonts(
            regular: regular, bold: bold, italic: italic(regular), boldItalic: italic(bold),
            code: settings.font == .mono ? regular : .monospacedSystemFont(ofSize: size * 0.92, weight: .regular))
        fonts = made
        fontKey = (settings.font, settings.fontSize)
        gutter = ("### " as NSString).size(withAttributes: [.font: regular]).width
        return made
    }

    private func italic(_ font: NSFont) -> NSFont {
        let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }

    func baseParagraphStyle(for settings: EditorSettings) -> NSParagraphStyle {
        _ = fonts(for: settings)
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = settings.lineSpacing
        style.paragraphSpacing = settings.fontSize * 0.15
        style.firstLineHeadIndent = gutter
        style.headIndent = gutter
        style.tailIndent = -gutter
        return style
    }

    func typingAttributes(for settings: EditorSettings) -> [NSAttributedString.Key: Any] {
        [
            .font: fonts(for: settings).regular,
            .foregroundColor: Theme.text,
            .paragraphStyle: baseParagraphStyle(for: settings),
        ]
    }

    /// Rescans the whole text and restyles `range` (or everything when `nil`).
    /// Returns `true` when block structure changed enough that a full restyle is needed.
    @discardableResult
    func apply(to storage: NSTextStorage, settings: EditorSettings, restricting range: NSRange? = nil) -> Bool {
        let text = storage.string
        let previousFences = lastScan.fenceCount
        let scan = MarkdownSyntax.scan(text)
        lastScan = scan

        let length = storage.length
        var target = range ?? NSRange(location: 0, length: length)
        if range != nil, scan.fenceCount != previousFences {
            target = NSRange(location: 0, length: length)
        }
        target = NSIntersectionRange(target, NSRange(location: 0, length: length))
        let full = target.length == length

        let fonts = fonts(for: settings)
        let base = baseParagraphStyle(for: settings)

        storage.beginEditing()
        defer { storage.endEditing() }
        if length == 0 { return full }

        storage.setAttributes(
            [.font: fonts.regular, .foregroundColor: Theme.text, .paragraphStyle: base], range: target)

        func clip(_ r: NSRange) -> NSRange? {
            let i = NSIntersectionRange(r, target)
            return i.length > 0 ? i : nil
        }

        // Paragraph styles: hanging heading markers, hanging list and quote indents.
        for line in scan.lines {
            guard line.range.intersects(target) || (line.range.length == 0 && NSLocationInRange(line.range.location, target)) else { continue }
            let prefixWidth: (Int) -> CGFloat = { count in
                let prefix = (text as NSString).substring(with: NSRange(location: line.range.location, length: count))
                return (prefix as NSString).size(withAttributes: [.font: fonts.regular]).width
            }
            let style: NSMutableParagraphStyle
            switch line.kind {
            case .heading(_, let markerLength):
                style = base.mutableCopy() as! NSMutableParagraphStyle
                let markerWidth = prefixWidth(markerLength)
                style.firstLineHeadIndent = max(0, gutter - markerWidth)
                style.paragraphSpacingBefore = settings.fontSize * 0.5
            case .listItem(let prefixLength), .blockquote(let prefixLength):
                style = base.mutableCopy() as! NSMutableParagraphStyle
                style.headIndent = gutter + prefixWidth(prefixLength)
            case .code:
                style = base.mutableCopy() as! NSMutableParagraphStyle
                style.paragraphSpacing = 0
            case .plain:
                continue
            }
            let paragraph = (text as NSString).paragraphRange(for: line.range)
            if let r = clip(paragraph) { storage.addAttribute(.paragraphStyle, value: style, range: r) }
        }

        // Parts of speech come first so Markdown styling (markup gray, code) wins over them.
        if settings.syntaxHighlight {
            for word in tagger.tag(text) where settings.wordClasses.contains(word.wordClass.rawValue) {
                guard let r = clip(word.range), !scan.codeIndexes.intersects(r), !scan.markupIndexes.intersects(r)
                else { continue }
                storage.addAttribute(.foregroundColor, value: Theme.color(for: word.wordClass), range: r)
            }
        }

        for span in scan.spans {
            guard let r = clip(span.range) else { continue }
            switch span.kind {
            case .heading:
                storage.addAttribute(.font, value: fonts.bold, range: r)
                if !settings.syntaxHighlight {
                    storage.addAttribute(.foregroundColor, value: Theme.strongText, range: r)
                }
            case .bold:
                let current = storage.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont
                storage.addAttribute(.font, value: current == fonts.italic ? fonts.boldItalic : fonts.bold, range: r)
            case .italic:
                let current = storage.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont
                storage.addAttribute(.font, value: current == fonts.bold ? fonts.boldItalic : fonts.italic, range: r)
            case .strikethrough:
                storage.addAttributes(
                    [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: Theme.markup], range: r)
            case .headingMarker, .markup, .listMarker, .taskMarker, .horizontalRule, .codeFence:
                storage.addAttribute(.foregroundColor, value: Theme.markup, range: r)
            case .url:
                storage.addAttribute(.foregroundColor, value: Theme.markup, range: r)
            case .linkText:
                storage.addAttributes(
                    [.foregroundColor: Theme.link, .underlineStyle: NSUnderlineStyle.single.rawValue,
                     .underlineColor: Theme.link.withAlphaComponent(0.35)], range: r)
            case .inlineCode, .codeBlock:
                storage.addAttributes(
                    [.font: fonts.code, .foregroundColor: Theme.code, .backgroundColor: Theme.codeBackground], range: r)
            case .blockquote:
                storage.addAttribute(.foregroundColor, value: Theme.quote, range: r)
            }
        }

        if settings.styleCheck {
            let excluded = scan.codeIndexes.union(scan.markupIndexes)
            for match in StyleCheck.matches(in: text, enabled: settings.styleRules, excluding: excluded) {
                guard let r = clip(match.range) else { continue }
                let color = Theme.color(forRule: match.ruleID)
                storage.addAttributes(
                    [.backgroundColor: color.withAlphaComponent(0.14),
                     .underlineStyle: NSUnderlineStyle.thick.rawValue,
                     .underlineColor: color.withAlphaComponent(0.8),
                     .toolTip: StyleCheck.rule(id: match.ruleID).map { "\($0.label): \($0.description)" } ?? ""],
                    range: r)
            }
        }
        return full
    }
}
