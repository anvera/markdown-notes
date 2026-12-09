import SwiftUI

struct ContentView: View {
    @Environment(DocumentState.self) private var document
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var findController = EditorFindController()

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 400)
        } detail: {
            if document.needsDocumentChoice {
                // No editor until a document has been chosen. This is deliberately not a sheet:
                // AppKit refuses to quit while a window has a sheet attached.
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    DocumentChooserView()
                        .background(.background, in: RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                        .padding(24)
                }
            } else {
                editorAndPreview
            }
        }
        .navigationTitle(document.needsDocumentChoice ? "Markdown Notes" : document.displayName)
        .navigationSubtitle(document.isDirty ? "Edited" : "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    document.showPreview.toggle()
                } label: {
                    Label(document.showPreview ? "Hide Preview" : "Show Preview", systemImage: "sidebar.right")
                }
                .help(document.showPreview ? "Hide the rendered preview" : "Show the rendered preview")
            }
        }
        .frame(minWidth: 700, minHeight: 400)
        .focusedSceneValue(\.findActions, findController.actions)
    }

    private var editorAndPreview: some View {
        @Bindable var document = document
        return HSplitView {
            MarkdownEditor(text: $document.text, documentID: document.loadID,
                           isHighlightingEnabled: document.isSyntaxHighlightingEnabled,
                           findController: findController)
                .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)

            if document.showPreview {
                MarkdownPreview(markdown: document.text, baseURL: document.baseDirectory) { url in
                    DispatchQueue.main.async { document.open(url) }
                }
                .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
