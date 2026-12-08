import AppKit
import Combine
import SwiftUI
import WebKit
import Write0Core

/// Live HTML preview. The page is loaded once; later updates swap the article's HTML via
/// JavaScript so the preview never flickers or loses its scroll position.
struct PreviewView: NSViewRepresentable {
    var markdown: String
    var font: FontChoice
    /// Followed directly by the coordinator, so scrolling doesn't re-render SwiftUI views.
    var scroll: ScrollSync

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = true
        configuration.setURLSchemeHandler(FontSchemeHandler(), forURLScheme: FontSchemeHandler.scheme)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.setAccessibilityLabel("Preview")
        context.coordinator.webView = webView
        let shell = HTMLTemplate.document(
            title: "Preview", body: "", fontFamily: font.cssFamily, purpose: .preview,
            fontFaces: FontLibrary.cssFontFaces)
        webView.loadHTMLString(shell, baseURL: nil)
        context.coordinator.update(html: MarkdownHTML.render(markdown), font: font)
        context.coordinator.follow(scroll)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(html: MarkdownHTML.render(markdown), font: font)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        private var loaded = false
        private var html = ""
        private var renderedHTML: String?
        private var font: FontChoice?
        private var renderedFont: FontChoice?
        private var scroll: CGFloat = 0
        private var renderedScroll: CGFloat?

        private var scrollSubscription: AnyCancellable?

        func update(html: String, font: FontChoice) {
            self.html = html
            self.font = font
            flush()
        }

        func follow(_ sync: ScrollSync) {
            scrollSubscription = sync.$fraction.sink { [weak self] fraction in
                MainActor.assumeIsolated {
                    self?.scroll = fraction
                    self?.flush()
                }
            }
        }

        private func flush() {
            guard loaded, let webView else { return }
            var script = ""
            if renderedFont != font, let font {
                script += "setFont(\(jsString(font.cssFamily)));"
                renderedFont = font
            }
            if renderedHTML != html {
                script += "setContent(\(jsString(html)));"
                renderedHTML = html
            }
            if renderedScroll != scroll {
                script += "setScroll(\(scroll));"
                renderedScroll = scroll
            }
            if !script.isEmpty { webView.evaluateJavaScript(script) }
        }

        private func jsString(_ value: String) -> String {
            let data = (try? JSONSerialization.data(withJSONObject: [value])) ?? Data("[\"\"]".utf8)
            let array = String(decoding: data, as: UTF8.self)
            return String(array.dropFirst().dropLast())
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            flush()
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // Only the initial shell may load in the preview; links open in the browser.
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(loaded ? .cancel : .allow)
        }
    }
}
