import AppKit
import SwiftUI

/// Plain-text Markdown editor backed by NSTextView, with the "smart" text substitutions
/// that corrupt Markdown (curly quotes, em dashes, text replacement) turned off.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    /// Changes when a different document is loaded; the undo history is cleared then.
    let documentID: UUID
    var isHighlightingEnabled = true
    /// Receives the text view so Edit → Find commands can reach it.
    var findController: EditorFindController?

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true

        let textView = scrollView.documentView as! NSTextView
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 16, height: 16)
        textView.typingAttributes = context.coordinator.highlighter.baseAttributes
        textView.textStorage?.delegate = context.coordinator
        context.coordinator.isHighlightingEnabled = isHighlightingEnabled
        textView.string = text
        context.coordinator.highlight(textView)
        findController?.textView = textView
        context.coordinator.observeUndo(in: textView)

        context.coordinator.documentID = documentID
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        coordinator.text = $text

        if coordinator.isHighlightingEnabled != isHighlightingEnabled {
            coordinator.isHighlightingEnabled = isHighlightingEnabled
            coordinator.highlight(textView)
        }

        if coordinator.documentID != documentID {
            coordinator.documentID = documentID
            textView.string = text
            coordinator.highlight(textView)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            textView.undoManager?.removeAllActions()
            textView.window?.makeFirstResponder(textView)
        } else if textView.string != text {
            textView.string = text
            coordinator.highlight(textView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var text: Binding<String>
        var documentID: UUID?
        let highlighter = MarkdownHighlighter()
        var isHighlightingEnabled = true
        /// Characters changed by the user since the last highlight pass.
        private var pendingEdit: NSRange?

        init(text: Binding<String>) { self.text = text }

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return } // ignore our own restyling
            MainActor.assumeIsolated {
                pendingEdit = pendingEdit.map { NSUnionRange($0, editedRange) } ?? editedRange
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            syncText(from: textView)
        }

        private func syncText(from textView: NSTextView) {
            highlight(textView, editedRange: pendingEdit)
            text.wrappedValue = textView.string
        }

        private weak var textView: NSTextView?

        /// Undo and redo can change the text without a `textDidChange`, which would leave the
        /// document (and so the preview and autosave) with the old text.
        func observeUndo(in textView: NSTextView) {
            self.textView = textView
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(didUndoOrRedo), name: name, object: nil)
            }
        }

        @objc private func didUndoOrRedo(_ notification: Notification) {
            guard let textView, notification.object as? UndoManager === textView.undoManager,
                  textView.string != text.wrappedValue else { return }
            syncText(from: textView)
        }

        /// Restyles the text: just the edited paragraph in long documents when `editedRange`
        /// is given, otherwise everything.
        func highlight(_ textView: NSTextView, editedRange: NSRange? = nil) {
            pendingEdit = nil
            guard let storage = textView.textStorage else { return }
            if isHighlightingEnabled {
                highlighter.highlight(storage, editedRange: editedRange)
            } else if editedRange == nil {
                // Turned off or new text loaded: make everything plain once. Edits typed
                // afterwards use the plain typing attributes, so nothing else is needed.
                storage.setAttributes(highlighter.baseAttributes, range: NSRange(location: 0, length: storage.length))
            }
            // New text typed next takes the plain style; the next pass styles it in context.
            textView.typingAttributes = highlighter.baseAttributes
        }
    }
}
