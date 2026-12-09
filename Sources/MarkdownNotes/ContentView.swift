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
                // No editor until a document has been chosen in the sheet.
                Color(nsColor: .textBackgroundColor)
            } else {
                editorAndPreview
            }
        }
        .navigationTitle(document.needsDocumentChoice ? "Markdown Notes" : document.displayName)
        .navigationSubtitle(document.isDirty ? "Edited" : "")
        .sheet(isPresented: Binding(get: { document.needsDocumentChoice }, set: { _ in })) {
            DocumentChooserView()
                .interactiveDismissDisabled()
        }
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
