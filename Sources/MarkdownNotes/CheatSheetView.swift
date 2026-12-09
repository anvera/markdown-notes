import AppKit
import Observation
import SwiftUI
import WebKit

/// Window content for a Markdown cheat sheet, with a Safari-style find bar (⌘F).
struct CheatSheetView: View {
    let sheet: CheatSheet

    @State private var finder = PageFinder()
    @State private var isFindBarShown = false
    @State private var query = ""
    @FocusState private var isQueryFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if isFindBarShown {
                findBar
                Divider()
            }
            StaticHTMLView(html: sheet.html, finder: finder)
        }
        .frame(minWidth: 560, minHeight: 400)
        .focusedSceneValue(\.findActions, FindActions(
            showFindInterface: showFindBar,
            findNext: { findAgain(backwards: false) },
            findPrevious: { findAgain(backwards: true) }
        ))
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Find in page", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isQueryFocused)
                .frame(maxWidth: 320)
                .onSubmit { finder.find(query, backwards: false) }
                .onKeyPress(.return, phases: .down) { press in
                    // Shift-Return goes to the previous match; plain Return is handled by onSubmit.
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    finder.find(query, backwards: true)
                    return .handled
                }
                .onChange(of: query) {
                    finder.find(query, backwards: false, fromStart: true)
                }

            if finder.notFound {
                Text("Not found")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ControlGroup {
                Button { finder.find(query, backwards: true) } label: {
                    Image(systemName: "chevron.left")
                }
                .help("Previous match (⇧⌘G)")
                Button { finder.find(query, backwards: false) } label: {
                    Image(systemName: "chevron.right")
                }
                .help("Next match (⌘G)")
            }
            .fixedSize()
            .disabled(query.isEmpty)

            Spacer()

            Button("Done", action: closeFindBar)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
        .onExitCommand(perform: closeFindBar)
    }

    private func showFindBar() {
        isFindBarShown = true
        // Focus once the field is in the view hierarchy.
        DispatchQueue.main.async { isQueryFocused = true }
    }

    private func closeFindBar() {
        isFindBarShown = false
        finder.notFound = false
        finder.focusPage()
    }

    /// ⌘G / ⇧⌘G: repeat the last search, or open the bar if there's nothing to search for.
    private func findAgain(backwards: Bool) {
        if query.isEmpty {
            showFindBar()
        } else {
            finder.find(query, backwards: backwards)
        }
    }
}

/// Searches the text of a web view, highlighting the match and scrolling to it.
@MainActor
@Observable
final class PageFinder {
    @ObservationIgnored weak var webView: WKWebView?
    var notFound = false

    /// - Parameter fromStart: search from the top of the page rather than from the current match
    ///   (used while the query is being typed).
    func find(_ query: String, backwards: Bool, fromStart: Bool = false) {
        guard let webView, !query.isEmpty else {
            notFound = false
            return
        }
        let search = { [weak self] in
            let configuration = WKFindConfiguration()
            configuration.backwards = backwards
            configuration.caseSensitive = false
            configuration.wraps = true
            webView.find(query, configuration: configuration) { result in
                self?.notFound = !result.matchFound
            }
        }
        if fromStart {
            webView.callAsyncJavaScript("window.getSelection().removeAllRanges();",
                                        arguments: [:], in: nil, in: .defaultClient) { _ in search() }
        } else {
            search()
        }
    }

    func focusPage() {
        guard let webView else { return }
        webView.window?.makeFirstResponder(webView)
    }
}

/// Displays a fixed HTML page. In-page `#anchor` links scroll, and other links open in the default browser.
struct StaticHTMLView: NSViewRepresentable {
    let html: String
    var finder: PageFinder?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: MarkdownPreview.makeConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = true
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(html, baseURL: nil)
        finder?.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)

            if let fragment = url.fragment, !fragment.isEmpty, url.scheme == "about" {
                webView.callAsyncJavaScript(
                    "document.getElementById(id)?.scrollIntoView({behavior: 'smooth'});",
                    arguments: ["id": fragment], in: nil, in: .defaultClient, completionHandler: nil)
            } else if url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" {
                NSWorkspace.shared.open(url)
            }
            // Relative example links (e.g. chapter-2.md) point nowhere here; ignore them.
        }
    }
}
