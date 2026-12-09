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
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if isExpanded {
                FolderContents(directory: shortcut.url)
            }
        } label: {
            Label {
                Text(shortcut.name)
            } icon: {
                Image(systemName: shortcut.exists ? "folder" : "questionmark.folder")
            }
            .foregroundStyle(shortcut.exists ? .primary : .secondary)
            .help(shortcut.url.path)
            .contextMenu {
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
}

/// Lists the subfolders and Markdown files directly inside `directory`.
private struct FolderContents: View {
    let directory: URL
    @Environment(DocumentState.self) private var document
    @State private var entries: [Entry] = []
    @State private var loaded = false

    struct Entry: Identifiable, Hashable {
        let url: URL
        let isFolder: Bool
        var id: URL { url }
    }

    var body: some View {
        Group {
            if loaded && entries.isEmpty {
                Text("No Markdown files")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .selectionDisabled()
            }
            ForEach(entries) { entry in
                if entry.isFolder {
                    SubfolderRow(url: entry.url)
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
        .onAppear(perform: reload)
        .onChange(of: document.fileSystemGeneration) { reload() }
    }

    private func reload() {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []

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
        loaded = true
    }
}

private struct SubfolderRow: View {
    let url: URL
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if isExpanded {
                FolderContents(directory: url)
            }
        } label: {
            Label(url.lastPathComponent, systemImage: "folder")
                .contextMenu {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
        }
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
