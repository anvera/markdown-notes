import AppKit
import SwiftUI

/// Shown in the main window at launch until the user opens a document or starts a blank one.
/// There is no Cancel: the editor only appears once one of the options is chosen.
struct DocumentChooserView: View {
    @Environment(DocumentState.self) private var document
    @State private var selection: URL?

    var body: some View {
        let recents = document.recentDocuments.existingURLs

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Markdown Notes")
                        .font(.title2.bold())
                    Text("Open a recent document or start a new one.")
                        .foregroundStyle(.secondary)
                }
            }

            if recents.isEmpty {
                ContentUnavailableView(
                    "No Recent Documents",
                    systemImage: "clock",
                    description: Text("Documents you open or save will be listed here.")
                )
                .frame(height: 240)
            } else {
                List(recents, id: \.self, selection: $selection) { url in
                    RecentDocumentRow(url: url)
                }
                .listStyle(.bordered)
                .contextMenu(forSelectionType: URL.self) { _ in
                } primaryAction: { urls in
                    // Double-click or Return on a row.
                    if let url = urls.first { document.open(url) }
                }
                .frame(height: 260)
            }

            HStack {
                Button("Open Other…") { document.openWithPanel() }
                Spacer()
                Button("New Blank Document") { document.newDocument() }
                    .keyboardShortcut(recents.isEmpty ? .defaultAction : nil)
                if !recents.isEmpty {
                    Button("Open") {
                        if let selection { document.open(selection) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
                }
            }
        }
        .padding(20)
        .frame(width: 540)
        .onAppear { selection = recents.first }
    }
}

private struct RecentDocumentRow: View {
    let url: URL

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                Text(modified, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .help(url.path)
    }
}
