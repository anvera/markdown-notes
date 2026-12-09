import Foundation
import Observation

/// Recently opened or saved documents, most recent first, persisted in UserDefaults as
/// bookmarks so entries follow files that are moved or renamed.
@MainActor
@Observable
final class RecentDocuments {
    static let maximumCount = 10
    private static let defaultsKey = "recentDocuments"

    private(set) var urls: [URL] = []

    private struct Stored: Codable {
        var path: String
        var bookmark: Data?
    }

    init() {
        load()
    }

    /// The recent documents that still exist.
    var existingURLs: [URL] {
        urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func note(_ url: URL) {
        let url = url.standardizedFileURL
        urls.removeAll { $0.standardizedFileURL == url }
        urls.insert(url, at: 0)
        if urls.count > Self.maximumCount {
            urls.removeLast(urls.count - Self.maximumCount)
        }
        save()
    }

    func remove(_ url: URL) {
        urls.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return }
        urls = stored.map { item in
            if let bookmark = item.bookmark {
                var isStale = false
                if let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                           relativeTo: nil, bookmarkDataIsStale: &isStale) {
                    return resolved
                }
            }
            return URL(fileURLWithPath: item.path)
        }
        save() // refresh bookmarks and paths of moved files
    }

    private func save() {
        let stored = urls.map { url in
            Stored(path: url.path,
                   bookmark: try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        }
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
