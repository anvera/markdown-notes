import AppKit
import SwiftUI
import WebKit

/// Rendered view of the Markdown, shown on the right of the editor.
struct MarkdownPreview: NSViewRepresentable {
    let markdown: String
    /// Directory that relative image and link paths resolve against.
    let baseURL: URL?
    /// While hidden, edits aren't rendered; the preview catches up when shown again.
    var isVisible = true
    /// Called when a link to another Markdown file is clicked.
    let openMarkdownFile: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: Self.makeConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = true
        webView.setValue(false, forKey: "drawsBackground") // avoid a white flash in dark mode
        context.coordinator.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.openMarkdownFile = openMarkdownFile
        context.coordinator.update(markdown: markdown, baseURL: baseURL, isVisible: isVisible)
    }

    /// Page scripts are disabled: the preview only shows the document. The app's own
    /// `callAsyncJavaScript` calls still run.
    static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        return configuration
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var openMarkdownFile: (URL) -> Void = { _ in }

        private var loadedBaseURL: URL??
        private var isPageLoaded = false
        private var shownHTML: String?
        private var latestHTML = ""

        func update(markdown: String, baseURL: URL?, isVisible: Bool = true) {
            // A hidden preview still loads a new document's page, so showing it doesn't flash.
            guard isVisible || loadedBaseURL != .some(baseURL) else { return }
            let html = MarkdownRenderer.htmlFragment(from: markdown)
            latestHTML = html
            guard let webView else { return }

            if loadedBaseURL != .some(baseURL) {
                // New base directory: load a fresh page so relative paths resolve correctly.
                loadedBaseURL = .some(baseURL)
                isPageLoaded = false
                shownHTML = html
                webView.loadHTMLString(MarkdownRenderer.page(bodyHTML: html), baseURL: baseURL)
            } else if isPageLoaded, html != shownHTML {
                // Same page: swap the content in place, which keeps the scroll position.
                replaceContent(with: html)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isPageLoaded = true
            // Catch up with edits made while the page was loading.
            if latestHTML != shownHTML {
                replaceContent(with: latestHTML)
            }
        }

        private func replaceContent(with html: String) {
            shownHTML = html
            webView?.callAsyncJavaScript(
                "document.getElementById('content').innerHTML = html;",
                arguments: ["html": html], in: nil, in: .defaultClient, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)

            if let fragment = url.fragment, !fragment.isEmpty, isSameDocument(url) {
                webView.callAsyncJavaScript(
                    "document.getElementById(id)?.scrollIntoView({behavior: 'smooth'});",
                    arguments: ["id": fragment.removingPercentEncoding ?? fragment],
                    in: nil, in: .defaultClient, completionHandler: nil)
            } else if url.isFileURL,
                      DocumentState.markdownExtensions.contains(url.pathExtension.lowercased()) {
                openMarkdownFile(url)
            } else {
                NSWorkspace.shared.open(url)
            }
        }

        private func isSameDocument(_ url: URL) -> Bool {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return false }
            components.fragment = nil
            let target = components.url?.absoluteString ?? ""
            let base = (loadedBaseURL ?? nil)?.absoluteString ?? "about:blank"
            return target == base || target == "about:blank"
        }
    }
}
