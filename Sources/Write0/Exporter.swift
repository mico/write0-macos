import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import Write0Core

/// What the File ▸ Export and Print commands act on: the frontmost document.
struct ExportContext {
    let text: String
    let title: String
}

struct ExportContextKey: FocusedValueKey {
    typealias Value = ExportContext
}

extension FocusedValues {
    var exportContext: ExportContext? {
        get { self[ExportContextKey.self] }
        set { self[ExportContextKey.self] = newValue }
    }
}

@MainActor
enum Exporter {
    static func html(for context: ExportContext) -> String {
        HTMLTemplate.document(
            title: context.title, body: MarkdownHTML.render(context.text),
            fontFamily: HTMLTemplate.sansFamily, purpose: .export)
    }

    static func exportHTML(_ context: ExportContext) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = context.title + ".html"
        panel.canCreateDirectories = true
        present(panel) { url in
            do {
                try html(for: context).write(to: url, atomically: true, encoding: .utf8)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    static func exportPDF(_ context: ExportContext) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = context.title + ".pdf"
        panel.canCreateDirectories = true
        present(panel) { url in
            PrintJob.run(html: html(for: context), title: context.title, destination: url)
        }
    }

    static func print(_ context: ExportContext) {
        PrintJob.run(html: html(for: context), title: context.title, destination: nil)
    }

    private static func present(_ panel: NSSavePanel, then action: @escaping (URL) -> Void) {
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { action(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            action(url)
        }
    }
}

/// Renders HTML in an off-screen web view, then prints it (to the printer dialog, or
/// straight to a PDF file) with proper A4 pagination.
@MainActor
final class PrintJob: NSObject, WKNavigationDelegate {
    private static var active: Set<PrintJob> = []

    private let webView: WKWebView
    private let title: String
    private let destination: URL?
    private let window: NSWindow?

    static func run(html: String, title: String, destination: URL?) {
        let job = PrintJob(title: title, destination: destination)
        active.insert(job)
        job.webView.loadHTMLString(html, baseURL: nil)
    }

    private init(title: String, destination: URL?) {
        self.title = title
        self.destination = destination
        self.window = NSApp.keyWindow
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123))
        super.init()
        webView.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = NSSize(width: 595.28, height: 841.89)  // A4 in points
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        if let destination {
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destination
        }

        let operation = webView.printOperation(with: info)
        operation.jobTitle = title
        operation.showsPrintPanel = destination == nil
        operation.showsProgressPanel = destination == nil
        operation.view?.frame = webView.bounds

        if let window {
            operation.runModal(
                for: window, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                contextInfo: nil)
        } else {
            operation.run()
            finish()
        }
    }

    @objc private func printOperationDidRun(
        _ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?
    ) {
        finish()
    }

    private func finish() {
        Self.active.remove(self)
    }
}
