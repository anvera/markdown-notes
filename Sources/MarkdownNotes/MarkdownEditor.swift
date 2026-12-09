import AppKit
import SwiftUI

/// Plain-text Markdown editor backed by NSTextView, with the "smart" text substitutions
/// that corrupt Markdown (curly quotes, em dashes, text replacement) turned off.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    /// Changes when a different document is loaded; the undo history is cleared then.
    let documentID: UUID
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
        textView.typingAttributes[.paragraphStyle] = {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            return style
        }()
        textView.string = text
        findController?.textView = textView

        context.coordinator.documentID = documentID
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        coordinator.text = $text

        if coordinator.documentID != documentID {
            coordinator.documentID = documentID
            textView.string = text
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            textView.undoManager?.removeAllActions()
            textView.window?.makeFirstResponder(textView)
        } else if textView.string != text {
            textView.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var documentID: UUID?

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
