import Foundation
import Testing

@testable import Write0Core

@Suite struct MarkdownHTMLTests {
    @Test func headingsAndParagraphs() {
        let html = MarkdownHTML.render("# Title\n\nSome *soft* and **strong** text.\n\nSetext\n---")
        #expect(html.contains("<h1>Title</h1>"))
        #expect(html.contains("<p>Some <em>soft</em> and <strong>strong</strong> text.</p>"))
        #expect(html.contains("<h2>Setext</h2>"))
    }

    @Test func escapesRawHTML() {
        let html = MarkdownHTML.render("<script>alert('x')</script> & <b>bold</b>")
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;script&gt;"))
        #expect(html.contains("&amp;"))
    }

    @Test func blocksUnsafeLinks() {
        let html = MarkdownHTML.render("[click](javascript:alert(1)) [ok](https://ia.net) ![i](data:image/png;base64,AA)")
        #expect(!html.contains("javascript:"))
        #expect(!html.contains("data:image"))
        #expect(html.contains("<a href=\"https://ia.net\">ok</a>"))
        #expect(MarkdownHTML.safeURL("java\nscript:alert(1)", forImage: false) == nil)
        #expect(MarkdownHTML.safeURL("notes/today.md", forImage: false) == "notes/today.md")
        #expect(MarkdownHTML.safeURL("#section", forImage: false) == "#section")
    }

    @Test func fencedCodeIsEscapedAndUntouched() {
        let html = MarkdownHTML.render("```swift\nlet a = \"*not em*\" < 3\n```")
        #expect(html.contains("<pre><code class=\"language-swift\">let a = &quot;*not em*&quot; &lt; 3\n</code></pre>"))
    }

    @Test func inlineCodeProtectsEmphasis() {
        let html = MarkdownHTML.render("Use `**raw**` here")
        #expect(html.contains("<code>**raw**</code>"))
    }

    @Test func tightAndLooseLists() {
        let tight = MarkdownHTML.render("- one\n- two\n  - nested\n- three")
        #expect(tight.contains("<li>one</li>"))
        #expect(tight.contains("<li>two\n<ul>\n<li>nested</li>\n</ul></li>"))

        let loose = MarkdownHTML.render("1. one\n\n2. two")
        #expect(loose.contains("<ol>"))
        #expect(loose.contains("<li><p>one</p></li>"))

        let start = MarkdownHTML.render("3. three\n4. four")
        #expect(start.contains("<ol start=\"3\">"))
    }

    @Test func taskLists() {
        let html = MarkdownHTML.render("- [ ] todo\n- [x] done")
        #expect(html.contains("<input type=\"checkbox\" disabled> todo"))
        #expect(html.contains("<input type=\"checkbox\" disabled checked> done"))
    }

    @Test func tables() {
        let html = MarkdownHTML.render("| A | B |\n|:--|--:|\n| 1 | `x|y` |")
        #expect(html.contains("<th style=\"text-align: left\">A</th>"))
        #expect(html.contains("<td style=\"text-align: right\"><code>x|y</code></td>"))
    }

    @Test func blockquotesAndRules() {
        let html = MarkdownHTML.render("> quoted\nlazy\n\n***\n")
        #expect(html.contains("<blockquote>\n<p>quoted\nlazy</p>\n</blockquote>"))
        #expect(html.contains("<hr>"))
    }

    @Test func linksAndAutolinks() {
        let html = MarkdownHTML.render("See [iA *Writer*](https://ia.net \"iA\") or https://example.com/a_b.")
        #expect(html.contains("<a href=\"https://ia.net\" title=\"iA\">iA <em>Writer</em></a>"))
        #expect(html.contains("<a href=\"https://example.com/a_b\">https://example.com/a_b</a>."))
    }

    @Test func strikethroughAndBreaks() {
        let html = MarkdownHTML.render("~~gone~~  \nnext")
        #expect(html.contains("<del>gone</del><br>\nnext"))
    }

    @Test func intrawordUnderscoresStayLiteral() {
        let html = MarkdownHTML.render("snake_case_name")
        #expect(html.contains("snake_case_name"))
        #expect(!html.contains("<em>"))
    }
}
