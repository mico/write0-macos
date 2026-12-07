import Foundation

/// Full HTML documents for the live preview and for HTML/PDF export.
public enum HTMLTemplate {
    public enum Purpose: Sendable {
        /// Live preview: adapts to light/dark, content is swapped in via `setContent(html)`.
        case preview
        /// Standalone export / print: light, paginated, self-contained.
        case export
    }

    /// `fontFaces` is extra CSS, typically `@font-face` rules for bundled fonts.
    public static func document(
        title: String, body: String, fontFamily: String, purpose: Purpose, fontFaces: String = ""
    ) -> String {
        let script = purpose == .preview ? previewScript : ""
        return """
            <!DOCTYPE html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta name="generator" content="write0 for macOS">
            <title>\(MarkdownHTML.escape(title))</title>
            <style>
            \(fontFaces)
            :root { --font: \(fontFamily); }
            \(baseCSS)
            \(purpose == .preview ? previewCSS : exportCSS)
            </style>
            </head>
            <body>
            <article id="content">
            \(body)
            </article>
            \(script)
            </body>
            </html>
            """
    }

    public static let duoFamily = #""iA Writer Duo S", ui-monospace, "SF Mono", Menlo, monospace"#
    public static let monoFamily = #""iA Writer Mono S", ui-monospace, "SF Mono", Menlo, monospace"#
    public static let quattroFamily = #""iA Writer Quattro S", -apple-system, "SF Pro Text", sans-serif"#
    public static let sansFamily = #"-apple-system, "SF Pro Text", "Helvetica Neue", sans-serif"#
    public static let serifFamily = #""New York", ui-serif, Georgia, serif"#

    private static let baseCSS = """
        * { box-sizing: border-box; }
        html { -webkit-text-size-adjust: 100%; }
        body {
          margin: 0;
          font-family: var(--font);
          font-size: 16px;
          line-height: 1.65;
          color: #2b2b2b;
          background: #fbfaf7;
          -webkit-font-smoothing: antialiased;
          text-rendering: optimizeLegibility;
        }
        #content { max-width: 40em; margin: 0 auto; padding: 3.5em 2em 6em; }
        h1, h2, h3, h4, h5, h6 { font-weight: 700; line-height: 1.3; margin: 1.8em 0 0.6em; color: #111; }
        h1 { font-size: 1.9em; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; }
        h4, h5, h6 { font-size: 1em; }
        #content > :first-child { margin-top: 0; }
        p, ul, ol, blockquote, pre, table { margin: 0 0 1.1em; }
        ul, ol { padding-left: 1.6em; }
        li > ul, li > ol { margin-bottom: 0; }
        li.task-list-item { list-style: none; margin-left: -1.4em; }
        li.task-list-item input { accent-color: #19a6f3; margin: 0 0.45em 0 0; vertical-align: -0.1em; }
        a { color: #1a8fd8; text-decoration: none; border-bottom: 1px solid rgba(26, 143, 216, 0.3); }
        strong { font-weight: 700; color: #111; }
        del { color: #888; }
        blockquote { margin-left: 0; padding-left: 1.1em; border-left: 3px solid #d9d6cf; color: #5c5c5c; }
        code { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 0.9em;
               background: rgba(0, 0, 0, 0.05); padding: 0.1em 0.3em; border-radius: 4px; }
        pre { background: rgba(0, 0, 0, 0.045); padding: 1em 1.2em; border-radius: 8px; overflow-x: auto; line-height: 1.5; }
        pre code { background: none; padding: 0; font-size: 0.88em; }
        hr { border: none; border-top: 1px solid #dedad2; margin: 2.2em 0; }
        img { max-width: 100%; height: auto; border-radius: 4px; }
        table { border-collapse: collapse; width: 100%; font-size: 0.95em; }
        th, td { border-bottom: 1px solid #e4e1da; padding: 0.45em 0.7em; text-align: left; vertical-align: top; }
        th { font-weight: 700; border-bottom-width: 2px; }
        """

    private static let previewCSS = """
        @media (prefers-color-scheme: dark) {
          body { color: #cfcfcc; background: #1d1d1f; }
          h1, h2, h3, h4, h5, h6, strong { color: #ececea; }
          a { color: #4fb7f5; border-bottom-color: rgba(79, 183, 245, 0.35); }
          blockquote { border-left-color: #3d3d40; color: #a3a3a0; }
          code, pre { background: rgba(255, 255, 255, 0.06); }
          pre code { background: none; }
          hr { border-top-color: #38383b; }
          th, td { border-bottom-color: #353538; }
          del { color: #777; }
        }
        #content:empty::before { content: "Nothing to preview yet."; color: #999; font-style: italic; }
        """

    private static let exportCSS = """
        @page { size: A4; margin: 22mm 20mm; }
        @media print {
          body { background: #fff; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
          #content { max-width: none; padding: 0; }
          h1, h2, h3, h4, h5, h6 { page-break-after: avoid; break-after: avoid; }
          pre, blockquote, table, img { page-break-inside: avoid; break-inside: avoid; }
        }
        """

    private static let previewScript = """
        <script>
        function setContent(html) {
          const el = document.getElementById('content');
          if (el.innerHTML !== html) { el.innerHTML = html; }
        }
        function setFont(family) { document.documentElement.style.setProperty('--font', family); }
        function setScroll(fraction) {
          const max = document.documentElement.scrollHeight - window.innerHeight;
          window.scrollTo(0, Math.max(0, max * fraction));
        }
        </script>
        """
}
