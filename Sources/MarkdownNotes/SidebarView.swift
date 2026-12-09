import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Left sidebar: folder shortcuts, each expandable to browse the Markdown files inside.
struct SidebarView: View {
    @Environment(DocumentState.self) private var document
    @Environment(FolderShortcutStore.self) private var store

    @State private var isDropTargeted = false

    var body: some View {
        // Note: SwiftUI's `.onInsert`/`.onMove` on a List whose rows are DisclosureGroups
        // crashes inside SwiftUI (OutlineListCoordinator performDropInsertion), so drops
        // are handled by a plain `.onDrop` on the whole sidebar instead.
        List(selection: selection) {
            Section("Folders") {
                ForEach(store.shortcuts) { shortcut in
                    FolderShortcutRow(shortcut: shortcut)
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if store.shortcuts.isEmpty {
                EmptySidebarPlaceholder(isTargeted: isDropTargeted)
            } else if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            Task {
                let folders = await providers.fileURLs().filter(FolderShortcutStore.isFolder)
                store.insert(folders)
            }
            return true
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button {
                    store.addWithPanel()
                } label: {
                    Label("Add Folder", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Add a folder to the sidebar")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    /// The highlighted row is the open document; choosing a file row opens it.
    private var selection: Binding<URL?> {
        Binding(
            get: { document.fileURL?.standardizedFileURL },
            set: { newValue in
                guard let url = newValue else { return }
                // Defer so the unsaved-changes alert isn't shown in the middle of a view update.
                DispatchQueue.main.async { document.open(url) }
            }
        )
    }
}

/// Shown when there are no shortcuts. Drops are handled by the sidebar's `.onDrop`.
private struct EmptySidebarPlaceholder: View {
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 28))
            Text("Drag folders here\nto add shortcuts")
                .multilineTextAlignment(.center)
                .font(.callout)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .background {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                .foregroundStyle(isTargeted ? Color.accentColor : .clear)
                .padding(10)
        }
        .allowsHitTesting(false)
    }
}

private struct FolderShortcutRow: View {
    let shortcut: FolderShortcut
    @Environment(FolderShortcutStore.self) private var store

    var body: some View {
        FolderRow(url: shortcut.url, title: shortcut.name,
                  systemImage: shortcut.exists ? "folder" : "questionmark.folder",
                  isDimmed: !shortcut.exists) {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([shortcut.url])
            }
            .disabled(!shortcut.exists)
            Divider()
            Button("Move Up") { store.moveUp(shortcut) }
                .disabled(store.shortcuts.first?.id == shortcut.id)
            Button("Move Down") { store.moveDown(shortcut) }
                .disabled(store.shortcuts.last?.id == shortcut.id)
            Divider()
            Button("Remove from Sidebar") {
                store.remove(shortcut)
            }
        }
    }
}

/// An expandable folder row. Its contents are read when it is expanded and kept up to date
/// while it stays expanded.
///
/// The loading is triggered from the label row, which always exists. An `.onAppear` on the
/// contents can't do it: inside a List, an empty group produces no rows, so it never
/// "appears" and the folder would never be read.
private struct FolderRow<MenuItems: View>: View {
    let url: URL
    let title: String
    let systemImage: String
    var isDimmed = false
    @ViewBuilder let menuItems: () -> MenuItems

    @Environment(DocumentState.self) private var document
    @State private var isExpanded = false
    @State private var listing: FolderListing

    init(url: URL, title: String, systemImage: String, isDimmed: Bool = false,
         @ViewBuilder menuItems: @escaping () -> MenuItems) {
        self.url = url
        self.title = title
        self.systemImage = systemImage
        self.isDimmed = isDimmed
        self.menuItems = menuItems
        _listing = State(initialValue: FolderListing(directory: url))
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            FolderContents(listing: listing)
        } label: {
            Label(title, systemImage: systemImage)
                .foregroundStyle(isDimmed ? .secondary : .primary)
                .help(url.path)
                .contextMenu(menuItems: menuItems)
                .onChange(of: isExpanded) {
                    if isExpanded {
                        listing.reload()
                        listing.startWatching()
                    } else {
                        listing.stopWatching()
                    }
                }
                .onChange(of: document.fileSystemGeneration) {
                    if isExpanded { listing.reload() }
                }
        }
    }
}

/// Rows for the subfolders and Markdown files in a folder listing.
private struct FolderContents: View {
    let listing: FolderListing
    @Environment(DocumentState.self) private var document

    var body: some View {
        if listing.isLoaded && listing.entries.isEmpty {
            Text(listing.error == nil ? "No Markdown files" : "Can’t read this folder")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .help(listing.error?.localizedDescription ?? "")
                .selectionDisabled()
        }
        ForEach(listing.entries) { entry in
            if entry.isFolder {
                FolderRow(url: entry.url, title: entry.url.lastPathComponent, systemImage: "folder") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                    }
                }
            } else {
                Label(entry.url.lastPathComponent, systemImage: "doc.text")
                    .tag(entry.url as URL?)
                    .contextMenu {
                        Button("Open") { document.open(entry.url) }
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                        }
                    }
            }
        }
    }
}

/// The subfolders and Markdown files directly inside a folder, optionally watched for changes.
@MainActor
@Observable
final class FolderListing {
    struct Entry: Identifiable, Hashable {
        let url: URL
        let isFolder: Bool
        var id: URL { url }
    }

    let directory: URL
    private(set) var entries: [Entry] = []
    private(set) var isLoaded = false
    private(set) var error: Error?

    @ObservationIgnored nonisolated(unsafe) private var watcher: DispatchSourceFileSystemObject?

    init(directory: URL) {
        self.directory = directory
    }

    deinit {
        watcher?.cancel()
    }

    func reload() {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            error = nil
        } catch {
            urls = []
            self.error = error
        }

        entries = urls.compactMap { url -> Entry? in
            let url = url.standardizedFileURL
            if FolderShortcutStore.isFolder(url) { return Entry(url: url, isFolder: true) }
            if DocumentState.markdownExtensions.contains(url.pathExtension.lowercased()) {
                return Entry(url: url, isFolder: false)
            }
            return nil
        }
        .sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
        isLoaded = true
    }

    /// Reloads whenever an entry is added, removed or renamed in the folder (e.g. from Finder).
    func startWatching() {
        guard watcher == nil else { return }
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .link], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }
}

extension [NSItemProvider] {
    /// Loads the file URLs carried by drag-and-drop item providers.
    func fileURLs() async -> [URL] {
        var urls: [URL] = []
        for provider in self {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url)
                }
            }
            if let url { urls.append(url) }
        }
        return urls
    }
}
