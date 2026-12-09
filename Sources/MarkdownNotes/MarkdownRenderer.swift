import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Converts Markdown to HTML using cmark-gfm (GitHub-flavored Markdown).
enum MarkdownRenderer {
    private static let extensionNames = ["table", "strikethrough", "autolink", "tagfilter", "tasklist"]

    private static let registerExtensions: Void = {
        cmark_gfm_core_extensions_ensure_registered()
    }()

    /// Renders a Markdown string to an HTML fragment (no `<html>`/`<body>` wrapper).
    ///
    /// Raw HTML in the document is passed through (`CMARK_OPT_UNSAFE`) so inline HTML works
    /// like it does on GitHub; the `tagfilter` extension still neutralises `<script>`,
    /// `<iframe>` and similar tags, and the web views that display the result have
    /// JavaScript disabled for page content.
    static func htmlFragment(from markdown: String) -> String {
        _ = registerExtensions
        let options = CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES | CMARK_OPT_GITHUB_PRE_LANG

        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }

        for name in extensionNames {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }

        cmark_parser_feed(parser, markdown, markdown.utf8.count)
        guard let document = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(document) }

        guard let rendered = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser)) else {
            return ""
        }
        defer { free(rendered) }
        return String(cString: rendered)
    }

    /// A complete HTML page with styling, wrapping the rendered fragment.
    /// - Parameter forPrint: forces the light theme, for PDF export.
    /// - Parameter extraCSS: additional rules appended after the base stylesheet.
    static func page(bodyHTML: String, forPrint: Bool = false, extraCSS: String = "") -> String {
        """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="\(forPrint ? "light" : "light dark")">
        <style>\(stylesheet(forPrint: forPrint))\(extraCSS)</style>
        </head>
        <body><article id="content" class="markdown-body">\(bodyHTML)</article></body>
        </html>
        """
    }

    private static func stylesheet(forPrint: Bool) -> String {
        let dark = forPrint ? "" : """
        @media (prefers-color-scheme: dark) {
          :root {
            --fg: #e6e6e6; --muted: #9a9a9a; --bg: #1e1e1e; --border: #3a3a3a;
            --code-bg: #2a2a2a; --link: #5fa8ff; --quote: #a0a0a0; --row-alt: #252525;
          }
        }
        """
        return """
        :root {
          --fg: #1f2328; --muted: #656d76; --bg: #ffffff; --border: #d0d7de;
          --code-bg: #f3f4f6; --link: #0969da; --quote: #57606a; --row-alt: #f6f8fa;
        }
        \(dark)
        html { background: var(--bg); }
        body {
          margin: 0; padding: \(forPrint ? "0" : "24px 32px");
          color: var(--fg); background: var(--bg);
          font: 15px/1.6 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif;
          -webkit-font-smoothing: antialiased; word-wrap: break-word;
          -webkit-print-color-adjust: exact; print-color-adjust: exact;
        }
        .markdown-body { max-width: 860px; margin: 0 auto; }
        .markdown-body > :first-child { margin-top: 0; }
        h1, h2, h3, h4, h5, h6 { margin: 1.4em 0 0.6em; line-height: 1.25; font-weight: 600; }
        h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid var(--border); }
        h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid var(--border); }
        h3 { font-size: 1.25em; } h4 { font-size: 1em; } h5 { font-size: .875em; }
        h6 { font-size: .85em; color: var(--muted); }
        p, ul, ol, blockquote, pre, table { margin: 0 0 1em; }
        a { color: var(--link); text-decoration: none; }
        a:hover { text-decoration: underline; }
        ul, ol { padding-left: 2em; }
        li + li { margin-top: .25em; }
        li > input[type=checkbox] { margin: 0 .4em .2em -1.4em; vertical-align: middle; }
        ul:has(> li > input[type=checkbox]) { list-style: none; }
        blockquote { padding: 0 1em; color: var(--quote); border-left: .25em solid var(--border); }
        code, pre { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 85%; }
        code { padding: .2em .4em; background: var(--code-bg); border-radius: 6px; }
        pre { padding: 14px 16px; overflow: auto; background: var(--code-bg); border-radius: 6px; line-height: 1.45; }
        pre code { padding: 0; background: transparent; font-size: 100%; white-space: pre; }
        table { border-collapse: collapse; display: block; width: max-content; max-width: 100%; overflow: auto; }
        th, td { padding: 6px 13px; border: 1px solid var(--border); }
        th { font-weight: 600; }
        tr:nth-child(2n) { background: var(--row-alt); }
        hr { height: .25em; padding: 0; margin: 1.5em 0; background: var(--border); border: 0; }
        img { max-width: 100%; }
        .footnotes { font-size: .875em; color: var(--muted); border-top: 1px solid var(--border); margin-top: 2em; }
        @media print {
          pre, blockquote, table, img { page-break-inside: avoid; }
          h1, h2, h3, h4, h5, h6 { page-break-after: avoid; }
          pre { white-space: pre-wrap; }
          pre code { white-space: pre-wrap; }
        }
        """
    }
}
