import AppKit

/// Colors and styles Markdown source in the editor.
///
/// It works line by line: a block pass recognises fenced code, headings, quotes, lists, tables,
/// rules and reference definitions; an inline pass then styles code spans, links, emphasis,
/// HTML and escapes within each line. Inline styles don't span lines, which keeps the
/// highlighter fast enough to rerun on the whole document after every keystroke.
/// All colors are dynamic system colors, so the editor follows light and dark mode.
@MainActor
final class MarkdownHighlighter {
    let fontSize: CGFloat

    init(fontSize: CGFloat = 14) {
        self.fontSize = fontSize
    }

    // MARK: - Theme

    private lazy var baseFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)

    private lazy var paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        return style
    }()

    lazy var baseAttributes: [NSAttributedString.Key: Any] = [
        .font: baseFont,
        .foregroundColor: NSColor.textColor,
        .paragraphStyle: paragraphStyle,
    ]

    private let markerColor = NSColor.tertiaryLabelColor
    private let headingColor = NSColor.labelColor
    private let codeColor = NSColor.systemPink
    private let codeBackground = NSColor.quaternarySystemFill
    private let fenceInfoColor = NSColor.systemPurple
    private let linkColor = NSColor.linkColor
    private let urlColor = NSColor.secondaryLabelColor
    private let quoteColor = NSColor.secondaryLabelColor
    private let listMarkerColor = NSColor.systemOrange
    private let htmlColor = NSColor.systemTeal
    private let strikeColor = NSColor.secondaryLabelColor

    private func headingScale(level: Int) -> CGFloat {
        switch level {
        case 1: return 1.45
        case 2: return 1.25
        case 3: return 1.1
        default: return 1.0
        }
    }

    // MARK: - Patterns

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [])
    }

    private static let fenceOpen = regex(#"^ {0,3}(`{3,}|~{3,})[ \t]*([^`\n]*)$"#)
    private static let atxHeading = regex(#"^ {0,3}(#{1,6})(?=[ \t]|$)[ \t]*(.*?)(?:[ \t]+#+)?[ \t]*$"#)
    private static let setextUnderline = regex(#"^ {0,3}(=+|-+)[ \t]*$"#)
    private static let thematicBreak = regex(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private static let blockquote = regex(#"^ {0,3}(?:>[ \t]?)+"#)
    private static let listItem = regex(#"^[ \t]*([-*+]|\d{1,9}[.)])([ \t]+)(\[[ xX]\](?=[ \t]))?"#)
    private static let tableDelimiter = regex(#"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$"#)
    private static let referenceDefinition = regex(#"^ {0,3}(\[(?!\^)[^\]]+\]):[ \t]*(\S+)(.*)$"#)
    private static let footnoteDefinition = regex(#"^ {0,3}(\[\^[^\]\s]+\]:)"#)

    private static let codeSpan = regex(#"(`+)(?!`)(.+?)(?<!`)\1(?!`)"#)
    private static let escape = regex(#"\\[!-/:-@\[-`{-~]"#)
    private static let htmlComment = regex(#"<!--.*?-->"#)
    private static let htmlTag = regex(#"</?[A-Za-z][A-Za-z0-9-]*(?:\s+[^<>]*?)?/?>"#)
    private static let autolink = regex(#"<(?:[A-Za-z][A-Za-z0-9+.-]{1,31}:[^<>\s]*|[^<>\s@]+@[^<>\s]+)>"#)
    private static let inlineLink = regex(#"(!?\[)((?:[^\[\]\\]|\\.|\[[^\[\]]*\])*)(\]\()([^()\s]*(?:\([^()\s]*\)[^()\s]*)*)((?:[ \t]+"[^"]*")?\))"#)
    private static let referenceLink = regex(#"(!?\[)((?:[^\[\]\\]|\\.)+)(\]\[)([^\]]*)(\])"#)
    private static let footnoteRef = regex(#"\[\^[^\]\s]+\]"#)
    private static let bareURL = regex(#"(?<![\w/<(\[])(?:https?://|www\.)[^\s<>]*[^\s<>.,:;"'!?)\]]"#)
    private static let strong = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let emphasisStar = regex(#"(?<![*\\])\*(?=[^\s*])(.+?)(?<=[^\s*\\])\*(?!\*)"#)
    private static let emphasisUnderscore = regex(#"(?<![_\w\\])_(?=[^\s_])(.+?)(?<=[^\s_\\])_(?![_\w])"#)
    private static let strikethrough = regex(#"~~(?=\S)(.+?)(?<=\S)~~"#)

    // MARK: - Highlighting

    typealias Fence = (char: unichar, length: Int)

    /// Documents shorter than this (in UTF-16 units) are always fully re-highlighted;
    /// that takes a few milliseconds at most.
    static let incrementalThreshold = 50_000

    /// A code-fence line and whether a fenced block is open after it.
    private typealias FenceLine = (location: Int, openAfter: Fence?)

    /// The fence lines and document length at the previous pass, used to check whether an
    /// edit changed which parts of the document after it are code.
    private var lastFenceLines: [FenceLine]?
    private var lastLength = 0

    /// Highlights `storage`.
    /// - Parameter editedRange: the range of characters just edited, if known. In long documents
    ///   only the paragraph around it is restyled, provided the edit doesn't change whether the
    ///   text after that paragraph is inside a code block.
    func highlight(_ storage: NSTextStorage, editedRange: NSRange? = nil) {
        let text = storage.string as NSString
        let fenceLines = Self.fenceLines(in: text)
        let previousFenceLines = lastFenceLines
        let delta = text.length - lastLength
        lastFenceLines = fenceLines
        lastLength = text.length

        storage.beginEditing()
        defer { storage.endEditing() }

        if let edited = editedRange, text.length >= Self.incrementalThreshold, let previousFenceLines {
            // Text before the block is unchanged; text after it is unchanged apart from shifting
            // by `delta`, so it only needs restyling if the fence state at the block's end changed.
            let block = Self.blockRange(around: edited, in: text)
            let endStateNow = Self.fenceState(before: NSMaxRange(block), in: fenceLines)
            let endStateBefore = Self.fenceState(before: NSMaxRange(block) - delta, in: previousFenceLines)
            if Self.same(endStateNow, endStateBefore) {
                storage.setAttributes(baseAttributes, range: block)
                style(lines: Self.lines(in: text, within: block),
                      startingInFence: Self.fenceState(before: block.location, in: fenceLines),
                      storage: storage, text: text)
                return
            }
        }
        do {
            storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: text.length))
            style(lines: Self.lines(in: text, within: NSRange(location: 0, length: text.length)),
                  startingInFence: nil, storage: storage, text: text)
        }
    }

    private func style(lines: [NSRange], startingInFence initialFence: Fence?, storage: NSTextStorage, text: NSString) {
        guard !lines.isEmpty else { return }
        let string = text as String
        var fence = initialFence
        var previousWasParagraph = false
        var previousLine: NSRange?
        var tableRun: [NSRange] = []

        func flushTable() {
            if tableRun.contains(where: { Self.matches(Self.tableDelimiter, text, $0) }) {
                styleTable(rows: tableRun, in: storage, text: text)
            }
            tableRun.removeAll()
        }

        for line in lines {
            defer { previousLine = line }
            let lineString = text.substring(with: line) as NSString

            // Inside a fenced code block: everything is code until the closing fence.
            if let open = fence {
                storage.addAttributes([.foregroundColor: codeColor, .backgroundColor: codeBackground], range: line)
                if Self.isClosingFence(lineString, for: open) {
                    storage.addAttribute(.foregroundColor, value: markerColor, range: line)
                    fence = nil
                }
                previousWasParagraph = false
                continue
            }

            let first = Self.firstNonSpace(lineString)

            if first == "`" || first == "~", let match = Self.fenceOpen.firstMatch(in: string, range: line) {
                flushTable()
                let marker = match.range(at: 1)
                fence = (text.character(at: marker.location), marker.length)
                storage.addAttributes([.foregroundColor: markerColor, .backgroundColor: codeBackground], range: line)
                storage.addAttribute(.foregroundColor, value: fenceInfoColor, range: match.range(at: 2))
                previousWasParagraph = false
                continue
            }

            let isBlank = lineString.trimmingCharacters(in: .whitespaces).isEmpty
            if isBlank {
                flushTable()
                previousWasParagraph = false
                continue
            }

            if lineString.range(of: "|", options: .literal).location != NSNotFound {
                tableRun.append(line)
            } else {
                flushTable()
            }

            if first == "#", let match = Self.atxHeading.firstMatch(in: string, range: line) {
                styleHeading(line: line, level: match.range(at: 1).length, in: storage)
                storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 1))
                styleInline(in: match.range(at: 2), storage: storage, text: text)
                previousWasParagraph = false
                continue
            }

            if first == "=" || first == "-", previousWasParagraph, Self.matches(Self.setextUnderline, text, line),
               let previous = previousLine {
                let level = text.character(at: line.location + Self.leadingSpaces(lineString)) == unichar(UInt8(ascii: "=")) ? 1 : 2
                styleHeading(line: previous, level: level, in: storage)
                storage.addAttribute(.foregroundColor, value: markerColor, range: line)
                previousWasParagraph = false
                continue
            }

            if first == "-" || first == "*" || first == "_", Self.matches(Self.thematicBreak, text, line) {
                storage.addAttribute(.foregroundColor, value: markerColor, range: line)
                previousWasParagraph = false
                continue
            }

            if first == "[", let match = Self.referenceDefinition.firstMatch(in: string, range: line) {
                storage.addAttribute(.foregroundColor, value: linkColor, range: match.range(at: 1))
                storage.addAttribute(.foregroundColor, value: urlColor, range: match.range(at: 2))
                storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 3))
                previousWasParagraph = false
                continue
            }

            // Footnote definition: color the label; the note itself is ordinary text.
            if first == "[", let match = Self.footnoteDefinition.firstMatch(in: string, range: line) {
                storage.addAttribute(.foregroundColor, value: linkColor, range: match.range(at: 1))
                let rest = NSRange(location: NSMaxRange(match.range), length: NSMaxRange(line) - NSMaxRange(match.range))
                styleInline(in: rest, storage: storage, text: text)
                previousWasParagraph = true
                continue
            }

            var contentStart = line.location
            if first == ">", let match = Self.blockquote.firstMatch(in: string, range: line) {
                storage.addAttribute(.foregroundColor, value: quoteColor, range: line)
                storage.addAttribute(.foregroundColor, value: markerColor, range: match.range)
                contentStart = NSMaxRange(match.range)
            }

            let rest = NSRange(location: contentStart, length: NSMaxRange(line) - contentStart)
            let mayBeList = contentStart != line.location
                || first.map { "-*+".contains($0) || ($0.isASCII && $0.isNumber) } ?? false
            if mayBeList, let match = Self.listItem.firstMatch(in: string, range: rest) {
                storage.addAttributes([.foregroundColor: listMarkerColor, .font: boldFont(baseFont)],
                                      range: match.range(at: 1))
                if match.range(at: 3).location != NSNotFound {
                    storage.addAttribute(.foregroundColor, value: listMarkerColor, range: match.range(at: 3))
                }
                contentStart = NSMaxRange(match.range)
            }

            styleInline(in: NSRange(location: contentStart, length: NSMaxRange(line) - contentStart),
                        storage: storage, text: text)
            previousWasParagraph = true
        }
        flushTable()
    }

    // MARK: - Block styles

    private func styleHeading(line: NSRange, level: Int, in storage: NSTextStorage) {
        let size = (fontSize * headingScale(level: level)).rounded()
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        storage.addAttributes([.font: font, .foregroundColor: headingColor], range: line)
    }

    private func styleTable(rows: [NSRange], in storage: NSTextStorage, text: NSString) {
        for (index, row) in rows.enumerated() {
            if Self.matches(Self.tableDelimiter, text, row) {
                storage.addAttribute(.foregroundColor, value: markerColor, range: row)
                continue
            }
            if index == 0 {
                addTrait(.boldFontMask, range: row, in: storage)
            }
            var searchRange = row
            while true {
                let pipe = text.range(of: "|", options: [], range: searchRange)
                guard pipe.location != NSNotFound else { break }
                let escaped = pipe.location > row.location && text.character(at: pipe.location - 1) == unichar(UInt8(ascii: "\\"))
                if !escaped { storage.addAttribute(.foregroundColor, value: markerColor, range: pipe) }
                searchRange = NSRange(location: NSMaxRange(pipe), length: NSMaxRange(row) - NSMaxRange(pipe))
            }
        }
    }

    // MARK: - Inline styles

    private func styleInline(in range: NSRange, storage: NSTextStorage, text: NSString) {
        guard range.length > 0 else { return }
        let string = text as String
        // Ranges already claimed by code spans, URLs and HTML, which emphasis must not touch.
        var protected: [NSRange] = []

        func isFree(_ r: NSRange) -> Bool {
            !protected.contains { NSIntersectionRange($0, r).length > 0 }
        }

        func has(_ needle: String) -> Bool {
            text.range(of: needle, options: .literal, range: range).location != NSNotFound
        }
        let hasBacktick = has("`"), hasBackslash = has("\\"), hasAngle = has("<"), hasBracket = has("[")
        let hasStar = has("*"), hasUnderscore = has("_"), hasTilde = has("~~")
        let hasURL = has("http") || has("www.")

        func each(_ regex: NSRegularExpression, when condition: Bool = true, _ body: (NSTextCheckingResult) -> Void) {
            guard condition else { return }
            for match in regex.matches(in: string, range: range) where isFree(match.range) {
                body(match)
            }
        }

        each(Self.codeSpan, when: hasBacktick) { match in
            storage.addAttributes([.foregroundColor: codeColor, .backgroundColor: codeBackground], range: match.range)
            let fence = match.range(at: 1).length
            storage.addAttribute(.foregroundColor, value: markerColor,
                                 range: NSRange(location: match.range.location, length: fence))
            storage.addAttribute(.foregroundColor, value: markerColor,
                                 range: NSRange(location: NSMaxRange(match.range) - fence, length: fence))
            protected.append(match.range)
        }

        each(Self.escape, when: hasBackslash) { match in
            storage.addAttribute(.foregroundColor, value: markerColor,
                                 range: NSRange(location: match.range.location, length: 1))
            protected.append(match.range)
        }

        each(Self.htmlComment, when: hasAngle) { match in
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range)
            protected.append(match.range)
        }

        each(Self.autolink, when: hasAngle) { match in
            storage.addAttribute(.foregroundColor, value: linkColor, range: match.range)
            storage.addAttribute(.foregroundColor, value: markerColor,
                                 range: NSRange(location: match.range.location, length: 1))
            storage.addAttribute(.foregroundColor, value: markerColor,
                                 range: NSRange(location: NSMaxRange(match.range) - 1, length: 1))
            protected.append(match.range)
        }

        each(Self.htmlTag, when: hasAngle) { match in
            storage.addAttribute(.foregroundColor, value: htmlColor, range: match.range)
            protected.append(match.range)
        }

        each(Self.inlineLink, when: hasBracket) { match in
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 1))
            storage.addAttribute(.foregroundColor, value: linkColor, range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 3))
            storage.addAttribute(.foregroundColor, value: urlColor, range: match.range(at: 4))
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 5))
            // The URL part is off limits to emphasis; the link text may still contain it.
            protected.append(NSUnionRange(match.range(at: 3), match.range(at: 5)))
        }

        each(Self.referenceLink, when: hasBracket) { match in
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 1))
            storage.addAttribute(.foregroundColor, value: linkColor, range: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 3))
            storage.addAttribute(.foregroundColor, value: urlColor, range: match.range(at: 4))
            storage.addAttribute(.foregroundColor, value: markerColor, range: match.range(at: 5))
            protected.append(NSUnionRange(match.range(at: 3), match.range(at: 5)))
        }

        each(Self.footnoteRef, when: hasBracket) { match in
            storage.addAttribute(.foregroundColor, value: linkColor, range: match.range)
            protected.append(match.range)
        }

        each(Self.bareURL, when: hasURL) { match in
            storage.addAttribute(.foregroundColor, value: linkColor, range: match.range)
            protected.append(match.range)
        }

        each(Self.strong, when: hasStar || hasUnderscore) { match in
            addTrait(.boldFontMask, range: match.range(at: 2), in: storage)
            dimDelimiters(of: match, width: match.range(at: 1).length, in: storage)
        }

        for (regex, condition) in [(Self.emphasisStar, hasStar), (Self.emphasisUnderscore, hasUnderscore)] {
            each(regex, when: condition) { match in
                // Skip the outer `*` pair of `**bold**`, which the strong pass already handled.
                guard !isStrongDelimiter(match.range, text: text) else { return }
                addTrait(.italicFontMask, range: match.range(at: 1), in: storage)
                dimDelimiters(of: match, width: 1, in: storage)
            }
        }

        each(Self.strikethrough, when: hasTilde) { match in
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: strikeColor], range: match.range(at: 1))
            dimDelimiters(of: match, width: 2, in: storage)
        }
    }

    private func isStrongDelimiter(_ range: NSRange, text: NSString) -> Bool {
        let start = range.location, end = NSMaxRange(range)
        let first = text.character(at: start)
        let doubledBefore = start > 0 && text.character(at: start - 1) == first
        let doubledAfter = end < text.length && text.character(at: end) == first
        return doubledBefore && doubledAfter
    }

    private func dimDelimiters(of match: NSTextCheckingResult, width: Int, in storage: NSTextStorage) {
        storage.addAttribute(.foregroundColor, value: markerColor,
                             range: NSRange(location: match.range.location, length: width))
        storage.addAttribute(.foregroundColor, value: markerColor,
                             range: NSRange(location: NSMaxRange(match.range) - width, length: width))
    }

    // MARK: - Fonts

    private func boldFont(_ font: NSFont) -> NSFont {
        NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
    }

    /// Adds bold or italic to whatever fonts are already in `range`, so the styles combine
    /// (bold inside a heading, italic inside bold, and so on).
    private func addTrait(_ trait: NSFontTraitMask, range: NSRange, in storage: NSTextStorage) {
        guard range.length > 0 else { return }
        storage.enumerateAttribute(.font, in: range) { value, subrange, _ in
            let font = (value as? NSFont) ?? baseFont
            storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: subrange)
        }
    }

    // MARK: - Helpers

    /// Ranges of the lines that start within `range`, excluding line terminators.
    private static func lines(in text: NSString, within range: NSRange) -> [NSRange] {
        var lines: [NSRange] = []
        var start = range.location
        while start < NSMaxRange(range) {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: start, length: 0))
            lines.append(NSRange(location: start, length: contentsEnd - start))
            start = lineEnd
        }
        return lines
    }

    /// Expands `range` to whole lines plus the adjacent non-blank lines, i.e. the paragraph,
    /// list, table or quote it belongs to. Everything but code fences is local to such a block.
    private static func blockRange(around range: NSRange, in text: NSString) -> NSRange {
        let clamped = NSRange(location: min(range.location, text.length),
                              length: max(0, min(NSMaxRange(range), text.length) - min(range.location, text.length)))
        var block = text.lineRange(for: clamped)
        while block.location > 0 {
            let previous = text.lineRange(for: NSRange(location: block.location - 1, length: 0))
            if isBlank(text.substring(with: previous)) { break }
            block = NSUnionRange(previous, block)
        }
        while NSMaxRange(block) < text.length {
            let next = text.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
            if isBlank(text.substring(with: next)) { break }
            block = NSUnionRange(block, next)
        }
        return block
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }
    }

    /// Finds the opening and closing code-fence lines of the whole document (cheap: no styling).
    private static func fenceLines(in text: NSString) -> [FenceLine] {
        let string = text as String
        var fence: Fence?
        var result: [FenceLine] = []
        var start = 0
        while start < text.length {
            var lineEnd = 0, contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: start, length: 0))
            let line = NSRange(location: start, length: contentsEnd - start)
            if let first = firstNonSpace(text, in: line), first == 0x60 || first == 0x7E {
                let lineString = text.substring(with: line) as NSString
                if let open = fence {
                    if isClosingFence(lineString, for: open) {
                        fence = nil
                        result.append((start, nil))
                    }
                } else if let match = fenceOpen.firstMatch(in: string, range: line) {
                    let marker = match.range(at: 1)
                    fence = (text.character(at: marker.location), marker.length)
                    result.append((start, fence))
                }
            }
            start = lineEnd
        }
        return result
    }

    /// The open fence (if any) in effect for a line starting at `location`.
    private static func fenceState(before location: Int, in fenceLines: [FenceLine]) -> Fence? {
        fenceLines.last(where: { $0.location < location })?.openAfter
    }

    private static func same(_ a: Fence?, _ b: Fence?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return a.char == b.char && a.length == b.length
        default: return false
        }
    }

    private static func isClosingFence(_ line: NSString, for open: Fence) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.utf16.count >= open.length
            && trimmed.utf16.allSatisfy { $0 == open.char }
            && leadingSpaces(line) <= 3
    }

    private static func firstNonSpace(_ text: NSString, in range: NSRange) -> unichar? {
        var index = range.location
        while index < NSMaxRange(range) {
            let c = text.character(at: index)
            if c != 0x20 && c != 0x09 { return c }
            index += 1
        }
        return nil
    }

    private static func matches(_ regex: NSRegularExpression, _ text: NSString, _ range: NSRange) -> Bool {
        regex.firstMatch(in: text as String, range: range) != nil
    }

    private static func firstNonSpace(_ line: NSString) -> Character? {
        for index in 0..<line.length {
            let c = line.character(at: index)
            if c != 0x20 && c != 0x09 { return Character(UnicodeScalar(c) ?? " ") }
        }
        return nil
    }

    private static func leadingSpaces(_ line: NSString) -> Int {
        var count = 0
        while count < line.length, line.character(at: count) == unichar(UInt8(ascii: " ")) { count += 1 }
        return count
    }
}
