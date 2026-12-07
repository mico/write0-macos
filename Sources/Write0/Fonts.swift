import AppKit
import CoreText
import WebKit

/// The bundled iA Writer typefaces (SIL Open Font License, see `Resources/Fonts/LICENSE-iA-Fonts.md`).
enum FontLibrary {
    /// Folder holding the `.ttf` files: `Contents/Resources/Fonts` in the app bundle, or the
    /// repository's `Resources/Fonts` when running from `swift run` / Xcode.
    static let directory: URL? = {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Resources/Fonts"),
        ]
        return candidates.compactMap { $0 }.first { url in
            (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.contains { $0.hasSuffix(".ttf") } == true
        }
    }()

    private static var fontFiles: [URL] {
        guard let directory,
            let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        return names.filter { $0.hasSuffix(".ttf") }.sorted().map { directory.appendingPathComponent($0) }
    }

    /// Makes the bundled fonts available to AppKit in this process. Safe to call more than once.
    static func register() {
        let urls = fontFiles
        guard !urls.isEmpty else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, false, nil)
    }

    /// `@font-face` rules for the web preview, which runs in a separate process and can't see
    /// fonts registered here. The files are served by `FontSchemeHandler`.
    static var cssFontFaces: String {
        fontFiles.map { url -> String in
            let name = url.deletingPathExtension().lastPathComponent  // e.g. iAWriterDuoS-BoldItalic
            let family = name.hasPrefix("iAWriterDuo") ? "iA Writer Duo S"
                : name.hasPrefix("iAWriterQuattro") ? "iA Writer Quattro S" : "iA Writer Mono S"
            let bold = name.hasSuffix("Bold") || name.hasSuffix("BoldItalic")
            let italic = name.hasSuffix("Italic")
            return """
                @font-face { font-family: "\(family)"; src: url("\(FontSchemeHandler.scheme):///\(url.lastPathComponent)"); \
                font-weight: \(bold ? 700 : 400); font-style: \(italic ? "italic" : "normal"); }
                """
        }.joined(separator: "\n")
    }
}

/// Serves the bundled font files to the preview's web view.
final class FontSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "write0-font"

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let directory = FontLibrary.directory else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let file = directory.appendingPathComponent(url.lastPathComponent)
        guard file.pathExtension == "ttf", let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "font/ttf", "Access-Control-Allow-Origin": "*"])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
