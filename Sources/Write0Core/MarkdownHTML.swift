import Foundation

/// A compact, dependency-free Markdown → HTML renderer covering CommonMark's common
/// constructs plus the GitHub extensions the web app supports (tables, task lists,
/// strikethrough, bare URL autolinks).
///
/// Like the web app's `react-markdown` setup, raw HTML in the source is escaped,
/// never passed through, and only safe URL schemes are linked.
public enum MarkdownHTML {
    public static func render(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\t", with: "    ")
        let lines = normalized.components(separatedBy: "\n")
        return renderBlocks(lines, tight: false)
    }

    // MARK: - Block patterns

    private static let fenceOpen = Pattern(#"^ {0,3}(`{3,}|~{3,})[ \t]*([^`\s]*)"#)
    private static let atxHeading = Pattern(#"^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$"#)
    private static let setextH1 = Pattern(#"^ {0,3}=+[ \t]*$"#)
    private static let setextH2 = Pattern(#"^ {0,3}-+[ \t]*$"#)
    private static let thematicBreak = Pattern(#"^ {0,3}(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    private static let blockquote = Pattern(#"^ {0,3}> ?(.*)$"#)
    private static let listItem = Pattern(#"^( {0,3})([-*+]|\d{1,9}[.)])(?:( +)(.*))?$"#)
    private static let tableDelimiter = Pattern(#"^ *\|? *:?-+:? *(?:\| *:?-+:? *)*\|? *$"#)
    private static let taskPrefix = Pattern(#"^\[([ xX])\][ \t]+"#)

    private struct ListMarker {
        let indent: Int
        let marker: String
        let contentIndent: Int
        let content: String
        var ordered: Bool { marker.first?.isNumber == true }
        var delimiter: Character { marker.last ?? "-" }
        var start: Int { Int(marker.dropLast()) ?? 1 }
    }

    private static func parseListItem(_ line: String) -> ListMarker? {
        guard let g = listItem.groups(in: line) else { return nil }
        let indent = g[1]?.count ?? 0
        let marker = g[2] ?? "-"
        let spaces = g[3]?.count ?? 0
        let content = g[4] ?? ""
        // Content indented 5+ spaces after the marker is indented code inside the item.
        let gap = (spaces == 0 || spaces > 4 || content.isEmpty) ? 1 : spaces
        let extra = spaces > 4 ? String(repeating: " ", count: spaces - 1) : ""
        return ListMarker(
            indent: indent, marker: marker, contentIndent: indent + marker.count + gap,
            content: extra + content)
    }

    private static func indentation(of line: String) -> Int {
        line.prefix { $0 == " " }.count
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " }
    }

    private static func startsNonParagraphBlock(_ line: String) -> Bool {
        fenceOpen.test(line) || atxHeading.test(line) || thematicBreak.test(line)
            || blockquote.test(line) || (parseListItem(line).map { !$0.content.isEmpty } ?? false)
    }

    // MARK: - Blocks

    private static func renderBlocks(_ lines: [String], tight: Bool) -> String {
        var out: [String] = []
        var paragraph: [String] = []
        var i = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            paragraph.removeAll()
            guard !joined.isEmpty else { return }
            let html = renderInline(joined)
            out.append(tight ? html : "<p>\(html)</p>")
        }

        while i < lines.count {
            let line = lines[i]

            if isBlank(line) {
                flushParagraph()
                i += 1
                continue
            }

            // Fenced code block.
            if let g = fenceOpen.groups(in: line), let fence = g[1] {
                flushParagraph()
                let fenceChar = fence.first!
                let info = g[2] ?? ""
                let openIndent = indentation(of: line)
                var code: [String] = []
                i += 1
                while i < lines.count {
                    let candidate = lines[i]
                    let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                    if indentation(of: candidate) < 4, trimmed.count >= fence.count,
                        trimmed.allSatisfy({ $0 == fenceChar })
                    {
                        i += 1
                        break
                    }
                    code.append(String(candidate.dropFirst(min(openIndent, indentation(of: candidate)))))
                    i += 1
                }
                let language = info.isEmpty ? "" : " class=\"language-\(escape(info))\""
                let body = code.isEmpty ? "" : escape(code.joined(separator: "\n")) + "\n"
                out.append("<pre><code\(language)>\(body)</code></pre>")
                continue
            }

            // ATX heading.
            if let g = atxHeading.groups(in: line), let hashes = g[1] {
                flushParagraph()
                let level = hashes.count
                out.append("<h\(level)>\(renderInline(g[2] ?? ""))</h\(level)>")
                i += 1
                continue
            }

            // Setext heading (underline of the paragraph above).
            if !paragraph.isEmpty, setextH1.test(line) || setextH2.test(line) {
                let level = setextH1.test(line) ? 1 : 2
                let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                paragraph.removeAll()
                out.append("<h\(level)>\(renderInline(text))</h\(level)>")
                i += 1
                continue
            }

            if thematicBreak.test(line) {
                flushParagraph()
                out.append("<hr>")
                i += 1
                continue
            }

            // Blockquote (with lazy continuation lines).
            if blockquote.test(line) {
                flushParagraph()
                var inner: [String] = []
                while i < lines.count {
                    let candidate = lines[i]
                    if let g = blockquote.groups(in: candidate) {
                        inner.append(g[1] ?? "")
                    } else if !isBlank(candidate), !startsNonParagraphBlock(candidate),
                        let last = inner.last, !isBlank(last)
                    {
                        inner.append(candidate)
                    } else {
                        break
                    }
                    i += 1
                }
                out.append("<blockquote>\n\(renderBlocks(inner, tight: false))\n</blockquote>")
                continue
            }

            // GFM table.
            if line.contains("|"), i + 1 < lines.count, tableDelimiter.test(lines[i + 1]),
                lines[i + 1].contains("-")
            {
                let header = splitTableRow(line)
                let aligns = splitTableRow(lines[i + 1]).map(alignment)
                if header.count == aligns.count {
                    flushParagraph()
                    i += 2
                    var rows: [[String]] = []
                    while i < lines.count, !isBlank(lines[i]), lines[i].contains("|") {
                        rows.append(splitTableRow(lines[i]))
                        i += 1
                    }
                    out.append(renderTable(header: header, aligns: aligns, rows: rows))
                    continue
                }
            }

            // Lists.
            if let first = parseListItem(line), !(first.content.isEmpty && !paragraph.isEmpty) {
                flushParagraph()
                let (html, next) = renderList(lines, from: i, first: first)
                out.append(html)
                i = next
                continue
            }

            // Indented code block (cannot interrupt a paragraph).
            if paragraph.isEmpty, indentation(of: line) >= 4 {
                var code: [String] = []
                while i < lines.count, isBlank(lines[i]) || indentation(of: lines[i]) >= 4 {
                    code.append(String(lines[i].dropFirst(min(4, indentation(of: lines[i])))))
                    i += 1
                }
                while let last = code.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                    code.removeLast()
                }
                out.append("<pre><code>\(escape(code.joined(separator: "\n")))\n</code></pre>")
                continue
            }

            paragraph.append(line)
            i += 1
        }
        flushParagraph()
        return out.joined(separator: "\n")
    }

    private static func renderList(_ lines: [String], from start: Int, first: ListMarker) -> (String, Int) {
        var items: [[String]] = []
        var loose = false
        var i = start

        func sameList(_ marker: ListMarker) -> Bool {
            marker.ordered == first.ordered && marker.delimiter == first.delimiter
                && marker.indent < first.contentIndent
        }

        outer: while i < lines.count, let marker = parseListItem(lines[i]), sameList(marker) {
            var item = [marker.content]
            let contentIndent = marker.contentIndent
            i += 1

            while i < lines.count {
                let line = lines[i]
                if isBlank(line) {
                    var j = i
                    while j < lines.count, isBlank(lines[j]) { j += 1 }
                    guard j < lines.count else {
                        i = j
                        break outer
                    }
                    if indentation(of: lines[j]) >= contentIndent {
                        // Blank line followed by more content of this item.
                        loose = true
                        item.append(contentsOf: Array(repeating: "", count: j - i))
                        i = j
                        continue
                    }
                    if let next = parseListItem(lines[j]), sameList(next) {
                        loose = true
                        i = j
                        break
                    }
                    items.append(item)
                    return (wrapList(items, first: first, loose: loose), i)
                }
                if indentation(of: line) >= contentIndent {
                    item.append(String(line.dropFirst(contentIndent)))
                    i += 1
                } else if let next = parseListItem(line), sameList(next) {
                    break
                } else if startsNonParagraphBlock(line) || parseListItem(line) != nil {
                    items.append(item)
                    return (wrapList(items, first: first, loose: loose), i)
                } else {
                    // Lazy paragraph continuation.
                    item.append(line.trimmingCharacters(in: .whitespaces))
                    i += 1
                }
            }
            items.append(item)
        }
        return (wrapList(items, first: first, loose: loose), i)
    }

    private static func wrapList(_ items: [[String]], first: ListMarker, loose: Bool) -> String {
        let tag = first.ordered ? "ol" : "ul"
        let startAttr = first.ordered && first.start != 1 ? " start=\"\(first.start)\"" : ""
        let rendered = items.map { lines -> String in
            var lines = lines
            var prefix = ""
            var attrs = ""
            if let firstLine = lines.first, let g = taskPrefix.groups(in: firstLine) {
                let checked = g[1] != " " ? " checked" : ""
                prefix = "<input type=\"checkbox\" disabled\(checked)> "
                attrs = " class=\"task-list-item\""
                lines[0] = String(firstLine.dropFirst(g[0]!.count))
            }
            let body = renderBlocks(lines, tight: !loose)
            return "<li\(attrs)>\(prefix)\(body)</li>"
        }
        let listClass = rendered.contains { $0.hasPrefix("<li class=\"task-list-item\"") }
            ? " class=\"contains-task-list\"" : ""
        return "<\(tag)\(startAttr)\(listClass)>\n\(rendered.joined(separator: "\n"))\n</\(tag)>"
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|"), !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
        var cells: [String] = []
        var current = ""
        var inCode = false
        var previous: Character = " "
        for ch in trimmed {
            if ch == "`" { inCode.toggle() }
            if ch == "|", previous != "\\", !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
            previous = ch
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells.map { $0.replacingOccurrences(of: "\\|", with: "|") }
    }

    private static func alignment(_ cell: String) -> String? {
        let left = cell.hasPrefix(":")
        let right = cell.hasSuffix(":")
        switch (left, right) {
        case (true, true): return "center"
        case (true, false): return "left"
        case (false, true): return "right"
        default: return nil
        }
    }

    private static func renderTable(header: [String], aligns: [String?], rows: [[String]]) -> String {
        func cell(_ tag: String, _ text: String, _ index: Int) -> String {
            let align = index < aligns.count ? aligns[index] : nil
            let style = align.map { " style=\"text-align: \($0)\"" } ?? ""
            return "<\(tag)\(style)>\(renderInline(text))</\(tag)>"
        }
        let head = header.enumerated().map { cell("th", $1, $0) }.joined()
        let body = rows.map { row -> String in
            let cells = (0..<header.count).map { cell("td", $0 < row.count ? row[$0] : "", $0) }
            return "<tr>\(cells.joined())</tr>"
        }
        let tbody = body.isEmpty ? "" : "\n<tbody>\n\(body.joined(separator: "\n"))\n</tbody>"
        return "<table>\n<thead>\n<tr>\(head)</tr>\n</thead>\(tbody)\n</table>"
    }

    // MARK: - Inline

    private static let placeholderOpen: Character = "\u{E000}"
    private static let placeholderClose: Character = "\u{E001}"
    private static let placeholder = Pattern("\u{E000}(\\d+)\u{E001}")
    private static let autolink = Pattern(#"^<((?:https?|mailto):[^\s<>]+|[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+)>"#)
    private static let bareURL = Pattern(#"(?<![\w/"'=@])((?:https?://|www\.)[^\s<\uE000]*[^\s<\uE000.,:;"'!?)\]*_~])"#)
    private static let emphasisRules: [(Pattern, String)] = [
        (Pattern(#"\*\*\*(?=\S)([\s\S]+?)(?<=\S)\*\*\*"#), "<strong><em>$1</em></strong>"),
        (Pattern(#"(?<![\w])___(?=\S)([\s\S]+?)(?<=\S)___(?![\w])"#), "<strong><em>$1</em></strong>"),
        (Pattern(#"\*\*(?=\S)([\s\S]+?)(?<=\S)\*\*"#), "<strong>$1</strong>"),
        (Pattern(#"(?<![\w])__(?=\S)([\s\S]+?)(?<=\S)__(?![\w])"#), "<strong>$1</strong>"),
        (Pattern(#"\*(?=[^\s*])([\s\S]*?[^\s*])\*"#), "<em>$1</em>"),
        (Pattern(#"(?<![\w])_(?=[^\s_])([\s\S]*?[^\s_])_(?![\w])"#), "<em>$1</em>"),
        (Pattern(#"~~(?=\S)([\s\S]+?)(?<=\S)~~"#), "<del>$1</del>"),
    ]
    private static let hardBreak = Pattern(#" {2,}\n"#)

    static func renderInline(_ text: String) -> String {
        var stash: [String] = []
        func keep(_ html: String) -> String {
            stash.append(html)
            return "\(placeholderOpen)\(stash.count - 1)\(placeholderClose)"
        }

        let chars = Array(text)
        var result = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]

            if c == "\\", i + 1 < chars.count {
                let next = chars[i + 1]
                if next == "\n" {
                    result += keep("<br>\n")
                    i += 2
                    continue
                }
                if next.isASCII, next.isPunctuation || next.isSymbol {
                    result += keep(escape(String(next)))
                    i += 2
                    continue
                }
            }

            if c == "`" {
                var run = 0
                while i + run < chars.count, chars[i + run] == "`" { run += 1 }
                if let close = findClosingBackticks(chars, from: i + run, length: run) {
                    var code = String(chars[(i + run)..<close]).replacingOccurrences(of: "\n", with: " ")
                    if code.count >= 2, code.first == " ", code.last == " ",
                        !code.allSatisfy({ $0 == " " })
                    {
                        code = String(code.dropFirst().dropLast())
                    }
                    result += keep("<code>\(escape(code))</code>")
                    i = close + run
                } else {
                    result += String(repeating: "`", count: run)
                    i += run
                }
                continue
            }

            if c == "<", let g = autolink.groups(in: String(chars[i...])), let target = g[1] {
                let href = target.contains(":") ? target : "mailto:\(target)"
                result += keep("<a href=\"\(escape(href))\">\(escape(target))</a>")
                i += g[0]!.count
                continue
            }

            if c == "!", i + 1 < chars.count, chars[i + 1] == "[",
                let link = parseLink(chars, openBracket: i + 1)
            {
                if let src = safeURL(link.destination, forImage: true) {
                    let title = link.title.map { " title=\"\(escape($0))\"" } ?? ""
                    result += keep("<img src=\"\(escape(src))\" alt=\"\(escape(plainText(link.label)))\"\(title)>")
                } else {
                    result += keep(escape(plainText(link.label)))
                }
                i = link.end
                continue
            }

            if c == "[", let link = parseLink(chars, openBracket: i) {
                let label = renderInline(link.label)
                if let href = safeURL(link.destination, forImage: false) {
                    let title = link.title.map { " title=\"\(escape($0))\"" } ?? ""
                    result += keep("<a href=\"\(escape(href))\"\(title)>\(label)</a>")
                } else {
                    result += keep(label)
                }
                i = link.end
                continue
            }

            result.append(c)
            i += 1
        }

        var html = escape(result)
        html = linkBareURLs(html)
        for (pattern, template) in emphasisRules {
            html = pattern.replace(in: html, with: template)
        }
        html = hardBreak.replace(in: html, with: "<br>\n")
        return restore(html, stash)
    }

    private static func restore(_ html: String, _ stash: [String]) -> String {
        guard !stash.isEmpty else { return html }
        let ns = html as NSString
        var output = ""
        var cursor = 0
        for match in placeholder.matches(in: html) {
            output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let index = Int(ns.substring(with: match.range(at: 1))) ?? 0
            output += index < stash.count ? stash[index] : ""
            cursor = match.range.end
        }
        output += ns.substring(from: cursor)
        return output
    }

    private static func linkBareURLs(_ html: String) -> String {
        let ns = html as NSString
        var output = ""
        var cursor = 0
        for match in bareURL.matches(in: html) {
            output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let shown = ns.substring(with: match.range(at: 1))
            let href = shown.hasPrefix("www.") ? "http://\(shown)" : shown
            output += "<a href=\"\(href)\">\(shown)</a>"
            cursor = match.range.end
        }
        output += ns.substring(from: cursor)
        return output
    }

    private static func findClosingBackticks(_ chars: [Character], from start: Int, length: Int) -> Int? {
        var j = start
        while j < chars.count {
            if chars[j] == "`" {
                var run = 0
                while j + run < chars.count, chars[j + run] == "`" { run += 1 }
                if run == length { return j }
                j += run
            } else {
                j += 1
            }
        }
        return nil
    }

    private struct ParsedLink {
        let label: String
        let destination: String
        let title: String?
        let end: Int
    }

    private static func parseLink(_ chars: [Character], openBracket: Int) -> ParsedLink? {
        var depth = 0
        var j = openBracket
        var close: Int?
        while j < chars.count {
            let c = chars[j]
            if c == "\\" {
                j += 2
                continue
            }
            if c == "`", let end = findClosingBackticks(chars, from: j + 1, length: 1) {
                j = end + 1
                continue
            }
            if c == "[" { depth += 1 }
            if c == "]" {
                depth -= 1
                if depth == 0 {
                    close = j
                    break
                }
            }
            j += 1
        }
        guard let close, close + 1 < chars.count, chars[close + 1] == "(" else { return nil }

        var k = close + 2
        while k < chars.count, chars[k] == " " || chars[k] == "\n" { k += 1 }
        var destination = ""
        if k < chars.count, chars[k] == "<" {
            k += 1
            while k < chars.count, chars[k] != ">", chars[k] != "\n" {
                destination.append(chars[k])
                k += 1
            }
            guard k < chars.count, chars[k] == ">" else { return nil }
            k += 1
        } else {
            var parens = 0
            while k < chars.count {
                let c = chars[k]
                if c == " " || c == "\n" { break }
                if c == "(" { parens += 1 }
                if c == ")" {
                    if parens == 0 { break }
                    parens -= 1
                }
                destination.append(c)
                k += 1
            }
        }
        while k < chars.count, chars[k] == " " || chars[k] == "\n" { k += 1 }
        var title: String?
        if k < chars.count, chars[k] == "\"" || chars[k] == "'" {
            let quote = chars[k]
            k += 1
            var value = ""
            while k < chars.count, chars[k] != quote {
                value.append(chars[k])
                k += 1
            }
            guard k < chars.count else { return nil }
            title = value
            k += 1
            while k < chars.count, chars[k] == " " || chars[k] == "\n" { k += 1 }
        }
        guard k < chars.count, chars[k] == ")" else { return nil }
        return ParsedLink(
            label: String(chars[(openBracket + 1)..<close]), destination: destination, title: title,
            end: k + 1)
    }

    /// Allows relative URLs, fragments and a short list of schemes. Blocks `javascript:`,
    /// `data:`, `file:` and anything else unexpected.
    static func safeURL(_ raw: String, forImage: Bool) -> String? {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Whitespace and control characters are stripped by browsers when they parse a
        // scheme, so remove them before checking it ("java\nscript:" must not slip through).
        let compact = String(url.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0)
        })
        guard let colon = compact.firstIndex(of: ":") else { return url }
        let beforeColon = compact[..<colon]
        if beforeColon.contains(where: { "/?#".contains($0) }) { return url }
        let scheme = beforeColon.lowercased()
        let allowed: Set<String> = forImage ? ["http", "https"] : ["http", "https", "mailto", "tel"]
        return allowed.contains(scheme) ? url : nil
    }

    /// Text of an inline fragment with Markdown markup removed (used for `alt` text).
    static func plainText(_ markdown: String) -> String {
        let html = renderInline(markdown)
        let stripped = Pattern("<[^>]+>").replace(in: html, with: "")
        return unescape(stripped)
    }

    public static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    private static func unescape(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
