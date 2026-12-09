import AppKit
import WebKit

/// Renders Markdown into a paginated PDF by loading it in an offscreen web view
/// and running a print operation that saves to a file.
@MainActor
final class PDFExporter: NSObject, WKNavigationDelegate {
    enum ExportError: LocalizedError {
        case loadFailed(Error)
        case printFailed

        var errorDescription: String? {
            switch self {
            case .loadFailed(let error): return error.localizedDescription
            case .printFailed: return "The print system couldn’t create the PDF."
            }
        }
    }

    private var webView: WKWebView?
    private var window: NSWindow?
    private var destination: URL?
    private var completion: ((Result<URL, Error>) -> Void)?

    func export(markdown: String, baseURL: URL?, to destination: URL,
                completion: @escaping (Result<URL, Error>) -> Void) {
        self.destination = destination
        self.completion = completion
        // The save panel already confirmed replacing an existing file; remove it so a
        // failed export can't be mistaken for a successful one.
        try? FileManager.default.removeItem(at: destination)

        let printInfo = Self.makePrintInfo(saveTo: destination)
        let pageWidth = printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin
        let frame = NSRect(x: 0, y: 0, width: pageWidth, height: 800)

        let webView = WKWebView(frame: frame, configuration: MarkdownPreview.makeConfiguration())
        webView.navigationDelegate = self

        // WebKit only lays out and prints reliably when the view is in a window.
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: frame.width, height: frame.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView

        self.webView = webView
        self.window = window

        let html = MarkdownRenderer.page(bodyHTML: MarkdownRenderer.htmlFragment(from: markdown), forPrint: true)
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    private static func makePrintInfo(saveTo url: URL) -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 54
        info.rightMargin = 54
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        return info
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let destination, let window else { return }
        // Give images a moment to decode before printing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            let operation = webView.printOperation(with: Self.makePrintInfo(saveTo: destination))
            operation.showsPrintPanel = false
            operation.showsProgressPanel = false
            operation.view?.frame = webView.bounds
            operation.runModal(for: window, delegate: self,
                               didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                               contextInfo: nil)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(ExportError.loadFailed(error)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(ExportError.loadFailed(error)))
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool,
                                            contextInfo: UnsafeMutableRawPointer?) {
        if success, let destination, FileManager.default.fileExists(atPath: destination.path) {
            finish(.success(destination))
        } else {
            finish(.failure(ExportError.printFailed))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        let completion = self.completion
        self.completion = nil
        window?.close()
        window = nil
        webView = nil
        completion?(result)
    }
}
