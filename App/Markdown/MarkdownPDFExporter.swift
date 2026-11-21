import AppKit
import WebKit

/// Prints an HTML page to a paginated PDF from an off-screen web view.
@MainActor final class MarkdownPDFExporter: NSObject, WKNavigationDelegate {
    private static var running: Set<MarkdownPDFExporter> = []
    private let web: WKWebView
    private let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 800, height: 1000), styleMask: [.borderless], backing: .buffered, defer: false)
    private let script: String
    private let output: URL
    private let completion: (Bool) -> Void
    private let info: NSPrintInfo

    /// Loads `page`, runs `script` (which renders the document), lays it out for print pages, then saves them to `output`.
    static func export(page: URL, script: String, to output: URL, completion: @escaping (Bool) -> Void) {
        let exporter = MarkdownPDFExporter(script: script, output: output, completion: completion)
        running.insert(exporter)
        exporter.web.navigationDelegate = exporter
        exporter.web.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
    }

    private init(script: String, output: URL, completion: @escaping (Bool) -> Void) {
        self.script = script
        self.output = output
        self.completion = completion
        info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = output
        info.jobDisposition = .save
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.topMargin = 36; info.bottomMargin = 36; info.leftMargin = 36; info.rightMargin = 36
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: info.paperSize.width - info.leftMargin - info.rightMargin, height: 1000))
    }

    /// Height of one printed page in CSS px; WebKit prints at the printable width at 1:1, which is why `web` has that width.
    private var pageHeight: Double { Double(info.paperSize.height - info.topMargin - info.bottomMargin) }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let ready = script + ";\nawait Promise.all([...document.images].map(i => i.complete ? 0 : new Promise(r => { i.onload = i.onerror = r; })));\nawait window.prepareForPrint(\(pageHeight));"
        webView.callAsyncJavaScript(ready, arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            if case .failure = result { return self.finish(false) }
            self.printPages()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }

    private func printPages() {
        let operation = web.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = web.bounds
        operation.runModal(for: window, delegate: self, didRun: #selector(printed(_:success:context:)), contextInfo: nil)
    }

    @objc private func printed(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
        finish(success)
    }

    private func finish(_ success: Bool) {
        completion(success)
        Self.running.remove(self)
    }
}
