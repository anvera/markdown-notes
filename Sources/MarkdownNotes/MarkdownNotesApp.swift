import AppKit
import SwiftUI

@main
struct MarkdownNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Markdown Notes", id: AppDelegate.mainWindowID) {
            ContentView()
                .environment(appDelegate.document)
                .environment(appDelegate.shortcuts)
                .background(WindowOpenerBridge(appDelegate: appDelegate))
        }
        .defaultSize(width: 1200, height: 760)
        .commands {
            SidebarCommands()
            AppCommands(document: appDelegate.document, shortcuts: appDelegate.shortcuts)
        }
    }
}

/// Hands the delegate a way to reopen the main window (Dock click, files opened from Finder).
private struct WindowOpenerBridge: View {
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.onAppear {
            appDelegate.openMainWindow = { openWindow(id: AppDelegate.mainWindowID) }
        }
    }
}

struct AppCommands: Commands {
    let document: DocumentState
    let shortcuts: FolderShortcutStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New") { document.newDocument() }
                .keyboardShortcut("n")
            Button("Open…") { document.openWithPanel() }
                .keyboardShortcut("o")
            Divider()
            Button("Add Folder to Sidebar…") { shortcuts.addWithPanel() }
                .keyboardShortcut("t", modifiers: [.control, .command])
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { document.save() }
                .keyboardShortcut("s")
            Button("Save As…") { document.saveAs() }
                .keyboardShortcut("s", modifiers: [.shift, .command])
            Divider()
            Button("Export as PDF…") { document.exportPDF() }
                .keyboardShortcut("e", modifiers: [.shift, .command])
        }
        CommandGroup(after: .sidebar) {
            Button("Toggle Preview") { document.showPreview.toggle() }
                .keyboardShortcut("p", modifiers: [.option, .command])
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let mainWindowID = "main"

    let document = DocumentState()
    let shortcuts = FolderShortcutStore()
    var openMainWindow: (() -> Void)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (`swift run`) rather than an .app bundle.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if runCommandLineExportIfRequested() { return }
        NSApp.activate()
    }

    private var commandLineExporter: PDFExporter?

    /// `MarkdownNotes --export-pdf input.md output.pdf` converts a file and quits.
    private func runCommandLineExportIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--export-pdf") else { return false }
        guard args.count > flag + 2 else {
            FileHandle.standardError.write(Data("usage: MarkdownNotes --export-pdf <input.md> <output.pdf>\n".utf8))
            exit(64)
        }
        let input = URL(fileURLWithPath: args[flag + 1]).standardizedFileURL
        let output = URL(fileURLWithPath: args[flag + 2]).standardizedFileURL
        guard let markdown = try? String(contentsOf: input, encoding: .utf8) else {
            FileHandle.standardError.write(Data("error: can't read \(input.path)\n".utf8))
            exit(66)
        }
        let exporter = PDFExporter()
        commandLineExporter = exporter
        NSApp.windows.forEach { $0.orderOut(nil) }
        exporter.export(markdown: markdown, baseURL: input.deletingLastPathComponent(), to: output) { result in
            switch result {
            case .success(let url):
                print("Exported \(url.path)")
                exit(0)
            case .failure(let error):
                FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { !FolderShortcutStore.isFolder($0) }) else {
            shortcuts.insert(urls) // folders dropped on the Dock icon become shortcuts
            return
        }
        openMainWindow?()
        document.open(url)
    }

    /// Single-window app: closing the window quits (after asking about unsaved changes),
    /// except while exporting from the command line with the window hidden.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        commandLineExporter == nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openMainWindow?() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        document.confirmDiscardingChanges() ? .terminateNow : .terminateCancel
    }
}
