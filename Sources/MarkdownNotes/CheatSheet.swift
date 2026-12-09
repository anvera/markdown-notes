import Foundation

/// Markdown syntax reference shown from the Help menu.
/// Each example is rendered with the app's own renderer, so the "Result" column
/// matches exactly what the preview shows.
enum CheatSheet: String, CaseIterable {
    case short
    case long

    var windowID: String { "cheatsheet-\(rawValue)" }

    var title: String {
        switch self {
        case .short: return "Markdown Cheat Sheet"
        case .long: return "Markdown Reference"
        }
    }

    struct Example {
        let name: String
        var note: String? = nil
        let markdown: String
        /// What to show in the "You type" column when it differs from `markdown`
        /// (for example, to make trailing spaces visible).
        var shownAs: String? = nil
    }

    struct Section {
        let title: String
        let examples: [Example]

        var anchor: String {
            "s-" + title.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        }
    }

    var sections: [Section] {
        switch self {
        case .short: return Self.shortSections
        case .long: return Self.longSections
        }
    }

    // MARK: - HTML

    var html: String {
        var body = "<h1>\(title)</h1>\n"
        switch self {
        case .short:
            body += "<p class=\"intro\">The most common Markdown syntax. For everything else, see "
                + "<b>Help → Long Markdown Cheat Sheet</b>.</p>\n"
        case .long:
            body += "<p class=\"intro\">CommonMark plus the GitHub-flavored extensions this app supports "
                + "(tables, task lists, strikethrough, autolinks and footnotes).</p>\n"
            body += "<nav class=\"toc\">"
                + sections.map { "<a href=\"#\($0.anchor)\">\(Self.escape($0.title))</a>" }.joined(separator: " · ")
                + "</nav>\n"
        }

        let showSectionHeadings = sections.count > 1
        for section in sections {
            if showSectionHeadings {
                body += "<h2 id=\"\(section.anchor)\">\(Self.escape(section.title))</h2>\n"
            }
            body += "<table class=\"cheat\"><thead><tr><th>Element</th><th>You type</th><th>You get</th></tr></thead><tbody>\n"
            for example in section.examples {
                let note = example.note.map { "<small>\(Self.escape($0))</small>" } ?? ""
                body += """
                <tr>
                <td class="name">\(Self.escape(example.name))\(note)</td>
                <td class="src"><pre><code>\(Self.escape(example.shownAs ?? example.markdown))</code></pre></td>
                <td class="result">\(Self.renderExample(example.markdown))</td>
                </tr>

                """
            }
            body += "</tbody></table>\n"
        }
        return MarkdownRenderer.page(bodyHTML: body, extraCSS: Self.css)
    }

    private static func renderExample(_ markdown: String) -> String {
        // Examples refer to "photo.png"; show a small placeholder picture instead of a broken image.
        MarkdownRenderer.htmlFragment(from: markdown)
            .replacingOccurrences(of: "src=\"photo.png\"", with: "src=\"\(placeholderImage)\"")
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let placeholderImage: String = {
        let svg = """
        <svg xmlns='http://www.w3.org/2000/svg' width='96' height='64' viewBox='0 0 96 64'>\
        <rect width='96' height='64' rx='6' fill='#7aa7e0'/>\
        <circle cx='26' cy='20' r='8' fill='#ffe08a'/>\
        <path d='M0 64 L34 30 L56 50 L70 38 L96 60 L96 64 Z' fill='#3f7d4e'/></svg>
        """
        return "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
    }()

    private static let css = """
    .markdown-body { max-width: 1000px; }
    .intro { color: var(--muted); }
    .toc { margin: 0 0 1.5em; line-height: 2; }
    table.cheat { display: table; width: 100%; table-layout: fixed; }
    table.cheat th:nth-child(1) { width: 20%; }
    table.cheat th:nth-child(2) { width: 42%; }
    table.cheat td { vertical-align: top; }
    table.cheat td.name { font-weight: 500; }
    table.cheat td.name small { display: block; margin-top: .3em; font-weight: normal; color: var(--muted); }
    table.cheat td.src pre { margin: 0; padding: 8px 10px; white-space: pre-wrap; }
    table.cheat td.src pre code { white-space: pre-wrap; }
    table.cheat td.result > :first-child { margin-top: 0; }
    table.cheat td.result > :last-child { margin-bottom: 0; }
    table.cheat th { text-align: left; }
    table.cheat td.result :is(h1, h2, h3, h4, h5, h6) { margin: .15em 0 .35em; }
    table.cheat td.result :is(h1, h2) { padding-bottom: .2em; }
    table.cheat td.result table { display: table; }
    table.cheat td.result .footnotes { margin-top: .8em; }
    h2[id] { scroll-margin-top: 12px; }
    """

    // MARK: - Short

    private static let shortSections: [Section] = [
        Section(title: "Essentials", examples: [
            Example(name: "Headings", markdown: """
            # Heading 1
            ## Heading 2
            ### Heading 3
            """),
            Example(name: "Paragraphs", note: "Separate with a blank line", markdown: """
            First paragraph.

            Second paragraph.
            """),
            Example(name: "Bold", markdown: "**bold text**"),
            Example(name: "Italic", markdown: "*italic text*"),
            Example(name: "Strikethrough", markdown: "~~no longer true~~"),
            Example(name: "Bulleted list", markdown: """
            - Apples
            - Oranges
              - Nested item
            """),
            Example(name: "Numbered list", markdown: """
            1. First
            2. Second
            3. Third
            """),
            Example(name: "Task list", markdown: """
            - [x] Done
            - [ ] To do
            """),
            Example(name: "Link", markdown: "[Markdown Guide](https://www.markdownguide.org)"),
            Example(name: "Image", markdown: "![A landscape](photo.png)"),
            Example(name: "Inline code", markdown: "Run `swift build` first."),
            Example(name: "Code block", markdown: """
            ```swift
            print("Hello")
            ```
            """),
            Example(name: "Blockquote", markdown: "> Simplicity is the ultimate sophistication."),
            Example(name: "Table", markdown: """
            | Name  | Qty |
            |-------|----:|
            | Pears |   3 |
            | Plums |  12 |
            """),
            Example(name: "Horizontal rule", markdown: """
            Above

            ---

            Below
            """),
        ]),
    ]

    // MARK: - Long

    private static let longSections: [Section] = [
        Section(title: "Headings", examples: [
            Example(name: "ATX headings", note: "One to six # characters, then a space", markdown: """
            # Heading 1
            ## Heading 2
            ### Heading 3
            #### Heading 4
            ##### Heading 5
            ###### Heading 6
            """),
            Example(name: "Setext headings", note: "Underline with = (level 1) or - (level 2)", markdown: """
            Heading 1
            =========

            Heading 2
            ---------
            """),
        ]),
        Section(title: "Paragraphs and line breaks", examples: [
            Example(name: "Paragraphs", note: "A blank line starts a new paragraph", markdown: """
            This is one paragraph,
            even across two lines.

            This is another.
            """),
            Example(name: "Line break (backslash)", note: "End the line with \\", markdown: #"""
            Roses are red,\
            violets are blue.
            """#),
            Example(name: "Line break (spaces)", note: "End the line with two spaces (shown here as ··)",
                    markdown: "Roses are red,  \nviolets are blue.",
                    shownAs: "Roses are red,··\nviolets are blue."),
        ]),
        Section(title: "Emphasis", examples: [
            Example(name: "Italic", markdown: "*asterisks* or _underscores_"),
            Example(name: "Bold", markdown: "**asterisks** or __underscores__"),
            Example(name: "Bold and italic", markdown: "***very important***"),
            Example(name: "Strikethrough", note: "GitHub extension", markdown: "~~mistake~~"),
            Example(name: "Mid-word emphasis", note: "Use * inside words; _ is ignored there",
                    markdown: "fan*tas*tic vs snake_case_name"),
        ]),
        Section(title: "Lists", examples: [
            Example(name: "Bulleted list", note: "Use -, * or +", markdown: """
            - Milk
            - Bread
            - Eggs
            """),
            Example(name: "Numbered list", note: "Numbering continues automatically", markdown: """
            1. Preheat the oven
            1. Mix the batter
            1. Bake for 30 minutes
            """),
            Example(name: "Starting number", markdown: """
            7. Seventh
            8. Eighth
            """),
            Example(name: "Nested lists", note: "Indent to line up with the parent's text", markdown: """
            1. Fruit
               - Apples
               - Pears
            2. Vegetables
               - Carrots
            """),
            Example(name: "Paragraphs in a list", note: "Indent continuation blocks", markdown: """
            - First item

              More about the first item.

            - Second item
            """),
            Example(name: "Task list", note: "GitHub extension", markdown: """
            - [x] Write the draft
            - [x] Review it
            - [ ] Publish
            """),
        ]),
        Section(title: "Links", examples: [
            Example(name: "Inline link", markdown: "[CommonMark](https://commonmark.org)"),
            Example(name: "Link with title", note: "The title shows on hover",
                    markdown: #"[CommonMark](https://commonmark.org "The spec")"#),
            Example(name: "Reference link", note: "Define the URL anywhere in the document", markdown: """
            Read the [spec][cm] and the [GFM spec][gfm].

            [cm]: https://spec.commonmark.org
            [gfm]: https://github.github.com/gfm/
            """),
            Example(name: "Autolink", markdown: "<https://example.com>"),
            Example(name: "Bare URL", note: "GitHub extension", markdown: "Visit www.example.com today."),
            Example(name: "Email", markdown: "<hello@example.com>"),
            Example(name: "Relative link", note: "Resolved against the document's folder; clicking a .md link opens it",
                    markdown: "[Next chapter](chapter-2.md)"),
        ]),
        Section(title: "Images", examples: [
            Example(name: "Image", note: "The alt text is used if the image can't load",
                    markdown: "![A landscape](photo.png)"),
            Example(name: "Image with title", markdown: #"![A landscape](photo.png "Hills at dusk")"#),
            Example(name: "Reference image", markdown: """
            ![A landscape][hills]

            [hills]: photo.png
            """),
            Example(name: "Linked image", note: "Wrap the image in a link",
                    markdown: "[![A landscape](photo.png)](https://example.com)"),
        ]),
        Section(title: "Code", examples: [
            Example(name: "Inline code", markdown: "Use `git status` to check."),
            Example(name: "Backticks in code", note: "Wrap with more backticks than the code contains",
                    markdown: "`` Use `code` here ``"),
            Example(name: "Fenced code block", markdown: """
            ```
            plain text block
            ```
            """),
            Example(name: "Language hint", note: "Added as a class for syntax highlighters", markdown: """
            ```python
            def greet(name):
                return f"Hi {name}"
            ```
            """),
            Example(name: "Tilde fence", markdown: """
            ~~~
            Contains ``` safely
            ~~~
            """),
            Example(name: "Indented code block", note: "Indent every line by 4 spaces", markdown: """
                let x = 42
                print(x)
            """),
        ]),
        Section(title: "Blockquotes", examples: [
            Example(name: "Blockquote", markdown: """
            > Markdown is intended to be as
            > easy-to-read as is feasible.
            """),
            Example(name: "Nested blockquote", markdown: """
            > Outer quote
            >
            > > Inner quote
            """),
            Example(name: "Other elements inside", markdown: """
            > #### Note
            >
            > - Quotes can hold lists
            > - and **formatting**
            """),
        ]),
        Section(title: "Tables", examples: [
            Example(name: "Table", note: "GitHub extension; the second row is required", markdown: """
            | Planet | Moons |
            |--------|-------|
            | Earth  | 1     |
            | Mars   | 2     |
            """),
            Example(name: "Column alignment", note: ":-- left, :-: center, --: right", markdown: """
            | Left | Center | Right |
            |:-----|:------:|------:|
            | a    |   b    |     c |
            | dd   |   ee   |    ff |
            """),
            Example(name: "Formatting in cells", note: "Escape | as \\|", markdown: #"""
            | Syntax     | Example   |
            |------------|-----------|
            | Bold       | **bold**  |
            | Code       | `a \| b`  |
            """#),
        ]),
        Section(title: "Horizontal rules", examples: [
            Example(name: "Horizontal rule", note: "Three or more -, * or _ on their own line", markdown: """
            Section one

            ***

            Section two
            """),
        ]),
        Section(title: "Footnotes", examples: [
            Example(name: "Footnote", note: "Notes are listed at the end of the document", markdown: """
            Markdown was created in 2004.[^1]

            [^1]: By John Gruber, with Aaron Swartz.
            """),
        ]),
        Section(title: "HTML", examples: [
            Example(name: "Inline HTML", note: "Most HTML tags pass through", markdown:
                "Press <kbd>⌘</kbd> + <kbd>S</kbd> to save. H<sub>2</sub>O, x<sup>2</sup>"),
            Example(name: "Collapsible section", note: "Leave blank lines around Markdown inside HTML blocks", markdown: """
            <details>
            <summary>Click to expand</summary>

            Hidden **Markdown** content.

            </details>
            """),
            Example(name: "Comment", note: "Not shown in the output", markdown: "Visible <!-- hidden note --> text"),
        ]),
        Section(title: "Escaping", examples: [
            Example(name: "Backslash escapes", note: "Show a literal character: \\ ` * _ { } [ ] < > ( ) # + - . ! |",
                    markdown: ##"""
            \*not italic\*, \# not a heading, 1\. not a list
            """##),
            Example(name: "Special characters", note: "Entities work too", markdown: "&copy; 2026 &mdash; 5 &lt; 6 &amp; 7 &gt; 3"),
        ]),
    ]
}
