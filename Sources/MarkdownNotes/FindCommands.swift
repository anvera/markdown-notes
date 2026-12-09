import AppKit
import SwiftUI

/// Find actions published by the key window, so Edit → Find (⌘F, ⌘G, ⇧⌘G) acts on
/// whichever window is in front: the editor in the main window, or the page in a cheat sheet.
struct FindActions {
    let showFindInterface: () -> Void
    let findNext: () -> Void
    let findPrevious: () -> Void
}

extension FocusedValues {
    @Entry var findActions: FindActions?
}

struct FindCommands: Commands {
    @FocusedValue(\.findActions) private var findActions

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Menu("Find") {
                Button("Find…") { findActions?.showFindInterface() }
                    .keyboardShortcut("f")
                Button("Find Next") { findActions?.findNext() }
                    .keyboardShortcut("g")
                Button("Find Previous") { findActions?.findPrevious() }
                    .keyboardShortcut("g", modifiers: [.shift, .command])
            }
            .disabled(findActions == nil)
        }
    }
}

/// Gives the main window's find commands access to the editor's NSTextView, whose
/// built-in find bar handles them.
@MainActor
final class EditorFindController {
    weak var textView: NSTextView?

    lazy var actions = FindActions(
        showFindInterface: { [weak self] in self?.perform(.showFindInterface) },
        findNext: { [weak self] in self?.perform(.nextMatch) },
        findPrevious: { [weak self] in self?.perform(.previousMatch) }
    )

    private func perform(_ action: NSTextFinder.Action) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        // NSTextView reads the action from the sender's tag.
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
    }
}
