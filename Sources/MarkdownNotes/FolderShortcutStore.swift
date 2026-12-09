import AppKit
import Observation

/// A folder pinned to the sidebar, like a Finder sidebar favorite.
struct FolderShortcut: Identifiable, Hashable {
    let id: UUID
    var url: URL
    var bookmark: Data?

    var name: String { FileManager.default.displayName(atPath: url.path) }

    var exists: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

/// The user's folder shortcuts, persisted in UserDefaults as bookmarks so they keep
/// pointing at the right folder after it is renamed or moved (as Finder's do).
@MainActor
@Observable
final class FolderShortcutStore {
    private(set) var shortcuts: [FolderShortcut] = []

    private static let defaultsKey = "folderShortcuts"

    private struct Stored: Codable {
        var path: String
        var bookmark: Data?
    }

    init() {
        load()
    }

    /// Adds the folders among `urls` at `index`. Files, app bundles and folders already in the sidebar are skipped.
    func insert(_ urls: [URL], at index: Int? = nil) {
        var position = min(index ?? shortcuts.count, shortcuts.count)
        for url in urls {
            let url = url.standardizedFileURL
            guard Self.isFolder(url) else { continue }
            if let existing = shortcuts.firstIndex(where: { $0.url.standardizedFileURL == url }) {
                // Dropping an existing folder again moves it, like Finder.
                let item = shortcuts.remove(at: existing)
                if existing < position { position -= 1 }
                shortcuts.insert(item, at: position)
            } else {
                let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                shortcuts.insert(FolderShortcut(id: UUID(), url: url, bookmark: bookmark), at: position)
            }
            position += 1
        }
        save()
    }

    func remove(_ shortcut: FolderShortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
        save()
    }

    func moveUp(_ shortcut: FolderShortcut) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }), index > 0 else { return }
        shortcuts.swapAt(index, index - 1)
        save()
    }

    func moveDown(_ shortcut: FolderShortcut) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }),
              index < shortcuts.count - 1 else { return }
        shortcuts.swapAt(index, index + 1)
        save()
    }

    /// Lets the user choose folders with an open panel.
    func addWithPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Sidebar"
        guard panel.runModal() == .OK else { return }
        insert(panel.urls)
    }

    static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return }

        shortcuts = stored.map { item in
            var url = URL(fileURLWithPath: item.path)
            var bookmark = item.bookmark
            if let data = item.bookmark {
                var isStale = false
                if let resolved = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                           relativeTo: nil, bookmarkDataIsStale: &isStale) {
                    url = resolved
                    if isStale {
                        bookmark = try? resolved.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                    }
                }
            }
            return FolderShortcut(id: UUID(), url: url, bookmark: bookmark)
        }
        save()
    }

    private func save() {
        let stored = shortcuts.map { Stored(path: $0.url.path, bookmark: $0.bookmark) }
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
