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
    var text = "" {
        didSet { scheduleAutosave() }
    }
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

    /// File → Autosave. Turning it on saves pending changes shortly after; turning it off
    /// cancels a pending save.
    var isAutosaveEnabled: Bool = UserDefaults.standard.object(forKey: "autosave") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isAutosaveEnabled, forKey: "autosave")
            autosaveProblem = nil
            scheduleAutosave()
        }
    }

    var isDirty: Bool { text != savedText }
    var displayName: String { fileURL?.lastPathComponent ?? "Untitled" }
    /// Directory relative links and images in the preview are resolved against.
    var baseDirectory: URL? { fileURL?.deletingLastPathComponent() }

    /// Save state shown under the window title.
    var statusText: String {
        guard isDirty else { return hasBeenSaved ? "Saved" : "" }
        guard fileURL != nil, isAutosaveEnabled else { return "Edited" }
        return autosaveProblem?.statusText ?? "Saving…"
    }

    /// Why the last autosave didn't write the file. The changes stay unsaved until a later
    /// autosave succeeds or the user saves explicitly.
    enum AutosaveProblem {
        case changedOnDisk, missing, notUTF8, failed

        var statusText: String {
            switch self {
            case .changedOnDisk: "Not saved: file changed by another app (⌘S to resolve)"
            case .missing: "Not saved: file was moved or deleted (⌘S to save it again)"
            case .notUTF8: "Not saved: file isn’t UTF-8 (⌘S to convert and save)"
            case .failed: "Couldn’t autosave (⌘S to try again)"
            }
        }
    }

    private(set) var autosaveProblem: AutosaveProblem?
    /// Whether the current document has been written since it was opened.
    private var hasBeenSaved = false

    /// Autosave waits for a pause in typing, but never longer than the maximum delay.
    private static let autosavePause: Duration = .seconds(1)
    private static let autosaveMaximumDelay: Duration = .seconds(5)
    @ObservationIgnored private var autosaveTask: Task<Void, Never>?
    @ObservationIgnored private var firstUnsavedEdit: ContinuousClock.Instant?
    /// The file's bytes as last read or written, to notice changes made by other apps.
    @ObservationIgnored private var lastKnownData: Data?
    /// False for files in another encoding, which are only converted by an explicit save.
    @ObservationIgnored private var isUTF8 = true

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
        if isDirty, let data = try? Data(contentsOf: url), data != lastKnownData {
            return resolveConflict(at: url)
        }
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

    /// Autosaves pending changes. If that isn't possible (a document without a file yet, or an
    /// autosave problem), asks whether to save them.
    /// - Returns: `true` if it is fine to proceed (saved or discarded), `false` if the user cancelled.
    func confirmDiscardingChanges() -> Bool {
        autosave()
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

    // MARK: - Autosave

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard isAutosaveEnabled, fileURL != nil, isDirty else {
            firstUnsavedEdit = nil
            return
        }
        let now = ContinuousClock.now
        let first = firstUnsavedEdit ?? now
        firstUnsavedEdit = first
        let deadline = min(now + Self.autosavePause, first + Self.autosaveMaximumDelay)
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.autosave()
        }
    }

    /// Writes pending changes to the document's file now, without ever showing an alert.
    /// Does nothing for a document that has no file yet, or when autosave is off.
    func autosave() {
        cancelPendingAutosave()
        guard isAutosaveEnabled, let url = fileURL, isDirty else { return }
        guard isUTF8 else {
            autosaveProblem = .notUTF8
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            autosaveProblem = .missing
            return
        }
        do {
            guard try Data(contentsOf: url) == lastKnownData else {
                autosaveProblem = .changedOnDisk
                return
            }
            try writeText(to: url)
        } catch {
            autosaveProblem = .failed
        }
    }

    private func cancelPendingAutosave() {
        autosaveTask?.cancel()
        autosaveTask = nil
        firstUnsavedEdit = nil
    }

    /// Asks which version to keep when both the editor and the file have changed.
    /// - Returns: `false` if the user cancelled or the chosen action failed.
    private func resolveConflict(at url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "“\(displayName)” has been changed by another application."
        alert.informativeText = "You can replace the file with your version, or discard your changes and load the version on disk."
        alert.addButton(withTitle: "Keep My Version")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Load Version on Disk")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return write(to: url)
        case .alertThirdButtonReturn:
            load(url)
            return !isDirty
        default:
            return false
        }
    }

    // MARK: - File I/O

    private func load(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let utf8Contents = String(data: data, encoding: .utf8)
            let contents = utf8Contents
                ?? String(data: data, encoding: .utf16)
                ?? String(decoding: data, as: UTF8.self)
            replaceContents(text: contents, url: url)
            lastKnownData = data
            isUTF8 = utf8Contents != nil
            recentDocuments.note(url)
        } catch {
            Self.presentError(error, message: "“\(url.lastPathComponent)” couldn’t be opened.")
        }
    }

    private func write(to url: URL) -> Bool {
        do {
            try writeText(to: url)
            fileURL = url
            fileSystemGeneration += 1
            recentDocuments.note(url)
            return true
        } catch {
            Self.presentError(error, message: "The document couldn’t be saved.")
            return false
        }
    }

    private func writeText(to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        savedText = text
        lastKnownData = Data(text.utf8)
        isUTF8 = true
        hasBeenSaved = true
        autosaveProblem = nil
        cancelPendingAutosave()
    }

    private func replaceContents(text: String, url: URL?) {
        self.text = text
        savedText = text
        fileURL = url
        lastKnownData = nil
        isUTF8 = true
        hasBeenSaved = false
        autosaveProblem = nil
        cancelPendingAutosave() // setting `text` above scheduled one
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
