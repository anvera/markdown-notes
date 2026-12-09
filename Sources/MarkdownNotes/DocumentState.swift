import AppKit
import Observation
import UniformTypeIdentifiers

extension UTType {
    static let markdown = UTType(importedAs: "net.daringfireball.markdown")
}

/// The Markdown document being edited in the main window, plus the file operations on it.
@MainActor
@Observable
final class DocumentState {
    /// The text in the editor.
    var text = ""
    /// The text as it was last loaded from or written to disk.
    private(set) var savedText = ""
    private(set) var fileURL: URL?
    /// Changes whenever a different document is loaded, so the editor can reset its undo stack.
    private(set) var loadID = UUID()
    /// Bumped after writing files, so the sidebar can refresh folder listings.
    private(set) var fileSystemGeneration = 0
    /// True until the user has opened a document or started a blank one. While it is set,
    /// the window shows the document chooser instead of the editor.
    private(set) var needsDocumentChoice = true

    let recentDocuments = RecentDocuments()

    var showPreview: Bool = UserDefaults.standard.object(forKey: "showPreview") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPreview, forKey: "showPreview") }
    }

    var isSyntaxHighlightingEnabled: Bool = UserDefaults.standard.object(forKey: "syntaxHighlighting") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isSyntaxHighlightingEnabled, forKey: "syntaxHighlighting") }
    }

    var isDirty: Bool { text != savedText }
    var displayName: String { fileURL?.lastPathComponent ?? "Untitled" }
    /// Directory relative links and images in the preview are resolved against.
    var baseDirectory: URL? { fileURL?.deletingLastPathComponent() }

    private var pdfExport: PDFExporter?

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext"]

    // MARK: - Commands

    func newDocument() {
        guard confirmDiscardingChanges() else { return }
        replaceContents(text: "", url: nil)
    }

    func openWithPanel() {
        guard confirmDiscardingChanges() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.markdown, .plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let dir = baseDirectory { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    /// Opens `url`, asking first what to do with unsaved changes.
    func open(_ url: URL) {
        if let current = fileURL, current.standardizedFileURL == url.standardizedFileURL { return }
        guard confirmDiscardingChanges() else { return }
        load(url)
    }

    /// Saves to the current file, or asks for a location if the document has never been saved.
    @discardableResult
    func save() -> Bool {
        guard !needsDocumentChoice else { return false }
        guard let url = fileURL else { return saveAs() }
        return write(to: url)
    }

    @discardableResult
    func saveAs() -> Bool {
        guard !needsDocumentChoice else { return false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.markdown]
        panel.allowsOtherFileTypes = true
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "Untitled.md"
        if let dir = baseDirectory { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return write(to: url)
    }

    func exportPDF() {
        guard !needsDocumentChoice else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        panel.nameFieldStringValue = base + ".pdf"
        if let dir = baseDirectory { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let exporter = PDFExporter()
        pdfExport = exporter
        exporter.export(markdown: text, baseURL: baseDirectory, to: destination) { [weak self] result in
            self?.pdfExport = nil
            switch result {
            case .success:
                self?.fileSystemGeneration += 1
            case .failure(let error):
                Self.presentError(error, message: "The PDF couldn’t be exported.")
            }
        }
    }

    /// If there are unsaved changes, asks whether to save them.
    /// - Returns: `true` if it is fine to proceed (saved or discarded), `false` if the user cancelled.
    func confirmDiscardingChanges() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes made to “\(displayName)”?"
        alert.informativeText = "Your changes will be lost if you don’t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let dontSave = alert.addButton(withTitle: "Don’t Save")
        dontSave.keyEquivalent = "d"
        dontSave.keyEquivalentModifierMask = .command
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    // MARK: - File I/O

    private func load(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let contents = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .utf16)
                ?? String(decoding: data, as: UTF8.self)
            replaceContents(text: contents, url: url)
            recentDocuments.note(url)
        } catch {
            Self.presentError(error, message: "“\(url.lastPathComponent)” couldn’t be opened.")
        }
    }

    private func write(to url: URL) -> Bool {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            savedText = text
            fileURL = url
            fileSystemGeneration += 1
            recentDocuments.note(url)
            return true
        } catch {
            Self.presentError(error, message: "The document couldn’t be saved.")
            return false
        }
    }

    private func replaceContents(text: String, url: URL?) {
        self.text = text
        savedText = text
        fileURL = url
        loadID = UUID()
        needsDocumentChoice = false
    }

    static func presentError(_ error: Error, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
