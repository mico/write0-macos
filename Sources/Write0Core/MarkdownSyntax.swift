import Foundation

/// Kinds of Markdown syntax the editor styles in place (iA Writer–style: markup stays
/// visible but recedes, the text it marks up takes on the formatting).
public enum SyntaxKind: Equatable, Sendable {
    case heading(level: Int)
    case headingMarker
    case bold
    case italic
    case strikethrough
    case markup  // **, _, ~~, [, ](url), backticks, > …
    case inlineCode
    case codeBlock
    case codeFence
    case blockquote
    case listMarker
    case taskMarker(checked: Bool)
    case linkText
    case url
    case horizontalRule
}

public struct SyntaxSpan: Equatable, Sendable {
    public let range: NSRange
    public let kind: SyntaxKind
}

/// Per-line layout hints, used for hanging heading markers and list indents.
public enum LineKind: Equatable, Sendable {
    case plain
    /// `markerLength` UTF-16 units of `## ` hang into the left margin.
    case heading(level: Int, markerLength: Int)
    /// Wrapped lines align after the `prefixLength` UTF-16 units of `  - [ ] `.
    case listItem(prefixLength: Int)
    case blockquote(prefixLength: Int)
    case code
}

public struct LineInfo: Equatable, Sendable {
    public let range: NSRange
    public let kind: LineKind
}

public struct SyntaxScan: Sendable {
    public var spans: [SyntaxSpan] = []
    public var lines: [LineInfo] = []
    /// Characters inside code (fenced blocks and inline code) — prose checks skip these.
    public var codeIndexes = IndexSet()
    /// Characters that are Markdown markup rather than prose.
    public var markupIndexes = IndexSet()
    /// Number of code-fence lines; a change here means block structure moved.
    public var fenceCount = 0

    public init() {}
}

public enum MarkdownSyntax {
    private static let fence = Pattern(#"^ {0,3}(`{3,}|~{3,})"#)
    private static let heading = Pattern(#"^(#{1,6})([ \t]+|$)"#)
    private static let hr = Pattern(#"^ {0,3}(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let quote = Pattern(#"^( {0,3}>[ \t]?)+"#)
    private static let list = Pattern(#"^([ \t]*)([-*+]|\d{1,9}[.)])([ \t]+)(\[([ xX])\][ \t]+)?"#)

    private static let inlineCode = Pattern(#"(`+)(?!`)(.+?)(?<!`)\1(?!`)"#)
    private static let bold = Pattern(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italicStar = Pattern(#"(?<![*\\])(\*)(?=[^\s*])(.+?)(?<=[^\s*\\])\*(?!\*)"#)
    private static let italicUnderscore = Pattern(#"(?<![\w_\\])(_)(?=[^\s_])(.+?)(?<=[^\s_\\])_(?![\w_])"#)
    private static let strike = Pattern(#"(~~)(?=\S)(.+?)(?<=\S)~~"#)
    private static let link = Pattern(#"(!?\[)([^\]\n]*)(\]\()([^)\s]*(?:\s+"[^"\n]*")?)(\))"#)
    private static let autolink = Pattern(#"<(?:https?|mailto):[^\s>]+>|\bhttps?://[^\s<>()]+[^\s<>().,:;"'!?]"#)

    public static func scan(_ text: String) -> SyntaxScan {
        var result = SyntaxScan()
        let ns = text as NSString
        var inFence: (char: Character, length: Int)?
        var codeBlockIndexes = IndexSet()

        func add(_ range: NSRange, _ kind: SyntaxKind, markup: Bool = false) {
            guard range.length > 0 else { return }
            result.spans.append(SyntaxSpan(range: range, kind: kind))
            if markup { result.markupIndexes.insert(range) }
        }

        ns.enumerateSubstrings(
            in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]
        ) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange)
            let loc = lineRange.location
            func r(_ local: NSRange) -> NSRange { NSRange(location: loc + local.location, length: local.length) }

            if let open = inFence {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.count >= open.length, trimmed.allSatisfy({ $0 == open.char }) {
                    inFence = nil
                    result.fenceCount += 1
                    add(lineRange, .codeFence, markup: true)
                } else {
                    add(lineRange, .codeBlock)
                }
                codeBlockIndexes.insert(lineRange)
                result.lines.append(LineInfo(range: lineRange, kind: .code))
                return
            }

            if let match = fence.firstMatch(in: line) {
                let marker = (line as NSString).substring(with: match.range(at: 1))
                inFence = (marker.first!, marker.count)
                result.fenceCount += 1
                add(lineRange, .codeFence, markup: true)
                codeBlockIndexes.insert(lineRange)
                result.lines.append(LineInfo(range: lineRange, kind: .code))
                return
            }

            if let match = heading.firstMatch(in: line) {
                let level = match.range(at: 1).length
                add(r(match.range), .headingMarker, markup: true)
                add(lineRange, .heading(level: level))
                result.lines.append(
                    LineInfo(range: lineRange, kind: .heading(level: level, markerLength: match.range.length)))
                return
            }

            if hr.test(line) {
                add(lineRange, .horizontalRule, markup: true)
                result.lines.append(LineInfo(range: lineRange, kind: .plain))
                return
            }

            if let match = quote.firstMatch(in: line) {
                add(r(match.range), .markup, markup: true)
                add(NSRange(location: loc + match.range.length, length: lineRange.length - match.range.length), .blockquote)
                result.lines.append(LineInfo(range: lineRange, kind: .blockquote(prefixLength: match.range.length)))
                return
            }

            if let match = list.firstMatch(in: line) {
                add(r(match.range(at: 2)), .listMarker, markup: true)
                let task = match.range(at: 4)
                if task.location != NSNotFound {
                    let mark = (line as NSString).substring(with: match.range(at: 5))
                    add(r(task), .taskMarker(checked: mark != " "), markup: true)
                }
                result.lines.append(LineInfo(range: lineRange, kind: .listItem(prefixLength: match.range.length)))
                return
            }

            result.lines.append(LineInfo(range: lineRange, kind: .plain))
        }

        // Inline syntax: run each pattern over the whole text (patterns never cross
        // newlines) and drop matches inside fenced code.
        let full = NSRange(location: 0, length: ns.length)
        var inlineCodeIndexes = IndexSet()
        for match in inlineCode.matches(in: text, range: full) where !codeBlockIndexes.intersects(match.range) {
            let tick = match.range(at: 1).length
            add(NSRange(location: match.range.location, length: tick), .markup, markup: true)
            add(NSRange(location: match.range.end - tick, length: tick), .markup, markup: true)
            add(match.range(at: 2), .inlineCode)
            inlineCodeIndexes.insert(match.range)
        }
        let code = codeBlockIndexes.union(inlineCodeIndexes)
        result.codeIndexes = code

        func delimited(_ pattern: Pattern, _ kind: SyntaxKind) {
            for match in pattern.matches(in: text, range: full) where !code.intersects(match.range) {
                let marker = match.range(at: 1).length
                add(NSRange(location: match.range.location, length: marker), .markup, markup: true)
                add(NSRange(location: match.range.end - marker, length: marker), .markup, markup: true)
                add(match.range(at: 2), kind)
            }
        }
        delimited(bold, .bold)
        delimited(italicStar, .italic)
        delimited(italicUnderscore, .italic)
        delimited(strike, .strikethrough)

        for match in link.matches(in: text, range: full) where !code.intersects(match.range) {
            add(match.range(at: 1), .markup, markup: true)
            add(match.range(at: 2), .linkText)
            add(match.range(at: 3), .markup, markup: true)
            add(match.range(at: 4), .url, markup: true)
            add(match.range(at: 5), .markup, markup: true)
        }
        for match in autolink.matches(in: text, range: full)
        where !code.intersects(match.range) && !result.markupIndexes.intersects(match.range) {
            add(match.range, .url, markup: true)
        }
        return result
    }
}
