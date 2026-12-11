import AppKit
import SwiftUI

/// The editor with the preview on its right. Unlike `HSplitView` with a conditional pane, the
/// preview stays alive while hidden (so it doesn't reload and flash when shown again), showing or
/// hiding it slides the divider, and the divider position is remembered between launches as a
/// fraction of the width.
struct EditorPreviewSplitView<Editor: View, Preview: View>: NSViewRepresentable {
    let isPreviewVisible: Bool
    let editor: Editor
    let preview: Preview

    func makeCoordinator() -> EditorPreviewSplitCoordinator { EditorPreviewSplitCoordinator() }

    func makeNSView(context: Context) -> NSSplitView {
        // The split view sizes the panes; no constraints from the SwiftUI content.
        let editorHost = NSHostingView(rootView: editor)
        editorHost.sizingOptions = []
        let previewHost = NSHostingView(rootView: preview)
        previewHost.sizingOptions = []
        return context.coordinator.makeSplitView(editor: editorHost, preview: previewHost,
                                                 isPreviewVisible: isPreviewVisible)
    }

    func updateNSView(_ splitView: NSSplitView, context: Context) {
        let coordinator = context.coordinator
        (coordinator.editor as? NSHostingView<Editor>)?.rootView = editor
        (coordinator.preview as? NSHostingView<Preview>)?.rootView = preview
        coordinator.setPreviewVisible(isPreviewVisible)
    }
}

/// Reports layout passes, so the divider can be kept at the remembered fraction when the
/// window is resized.
final class EditorPreviewNSSplitView: NSSplitView {
    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// Moves the divider: to the remembered fraction when the width changes, and frame by frame
/// while the preview slides in or out. Only the user dragging the divider changes the fraction.
@MainActor
final class EditorPreviewSplitCoordinator: NSObject, NSSplitViewDelegate {
    private static let fractionKey = "previewDividerFraction"
    private static let minimumPaneWidth: CGFloat = 260
    private static let animationDuration: CFTimeInterval = 0.25

    private(set) var editor: NSView?
    private(set) var preview: NSView?
    private weak var splitView: NSSplitView?

    private var isPreviewVisible = true
    /// Editor width divided by the total width while the preview is shown; half the window
    /// until the user first moves the divider.
    private var fraction: CGFloat = (UserDefaults.standard.object(forKey: fractionKey) as? Double).map { CGFloat($0) } ?? 0.5
    /// Set while the app itself moves the divider or lays out, as opposed to the user dragging.
    private var isPositioning = false
    private var lastLaidOutWidth: CGFloat = 0

    private struct Animation {
        var link: CADisplayLink
        var start: CFTimeInterval
        var from: CGFloat
    }
    private var animation: Animation?

    func makeSplitView(editor: NSView, preview: NSView, isPreviewVisible: Bool) -> NSSplitView {
        let splitView = EditorPreviewNSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(editor)
        splitView.addArrangedSubview(preview)
        splitView.delegate = self
        splitView.onLayout = { [weak self] in self?.didLayout() }
        self.editor = editor
        self.preview = preview
        self.splitView = splitView
        self.isPreviewVisible = isPreviewVisible
        preview.isHidden = !isPreviewVisible
        return splitView
    }

    func setPreviewVisible(_ visible: Bool) {
        guard visible != isPreviewVisible, let splitView, let preview else { return }
        isPreviewVisible = visible
        let width = splitView.bounds.width
        // Start from wherever the divider is now, which may be mid-animation.
        let from = preview.isHidden ? width : editor?.frame.width ?? width
        stopAnimation()

        guard splitView.window != nil, width > 0,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            if visible {
                unhidePreview()
            } else {
                preview.isHidden = true
                splitView.adjustSubviews()
            }
            return
        }
        if preview.isHidden {
            unhidePreview()
            moveDivider(to: width) // start with the preview fully closed
        }
        let link = splitView.displayLink(target: self, selector: #selector(step))
        animation = Animation(link: link, start: CACurrentMediaTime(), from: from)
        link.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let animation, let splitView else { return stopAnimation() }
        let t = min(1, (CACurrentMediaTime() - animation.start) / Self.animationDuration)
        let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 // ease in-out
        let width = splitView.bounds.width
        let to = isPreviewVisible ? targetPosition(width: width) : width
        moveDivider(to: (animation.from + (to - animation.from) * eased).rounded())
        if t >= 1 {
            stopAnimation()
            if !isPreviewVisible {
                preview?.isHidden = true
                splitView.adjustSubviews() // give the editor the divider's space too
            }
        }
    }

    /// Shows the preview at the remembered position. A preview that has been hidden since
    /// launch was never laid out; un-hiding it with a zero-size frame makes the split view
    /// collapse both panes, so both get their frames first.
    private func unhidePreview() {
        guard let splitView, let editor, let preview else { return }
        let width = splitView.bounds.width
        let height = splitView.bounds.height
        let position = targetPosition(width: width)
        let previewX = position + splitView.dividerThickness
        editor.frame = NSRect(x: 0, y: 0, width: position, height: height)
        preview.frame = NSRect(x: previewX, y: 0, width: max(0, width - previewX), height: height)
        preview.isHidden = false
        moveDivider(to: position)
    }

    private func stopAnimation() {
        animation?.link.invalidate()
        animation = nil
    }

    private func moveDivider(to position: CGFloat) {
        guard let splitView else { return }
        isPositioning = true
        splitView.setPosition(position, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        isPositioning = false
    }

    /// Keeps the divider at the remembered fraction when the width changes.
    private func didLayout() {
        guard let splitView, !isPositioning else { return }
        let width = splitView.bounds.width
        guard width != lastLaidOutWidth else { return }
        lastLaidOutWidth = width
        guard animation == nil, width > 0, preview?.isHidden == false else { return }
        moveDivider(to: targetPosition(width: width))
    }

    /// The editor width for the remembered fraction, keeping both panes usable when possible.
    private func targetPosition(width: CGFloat) -> CGFloat {
        let divider = splitView?.dividerThickness ?? 1
        let minimum = Self.minimumPaneWidth
        guard width >= 2 * minimum + divider else { return (width / 2).rounded() }
        return min(max((fraction * width).rounded(), minimum), width - divider - minimum)
    }

    // MARK: - NSSplitViewDelegate

    func splitViewDidResizeSubviews(_ notification: Notification) {
        // Only the user dragging the divider changes the remembered position. Window resizes
        // also resize the panes, but their width differs from the last layout pass.
        guard !isPositioning, animation == nil, isPreviewVisible, preview?.isHidden == false,
              let splitView, let editor, splitView.bounds.width > 0,
              splitView.bounds.width == lastLaidOutWidth else { return }
        fraction = editor.frame.width / splitView.bounds.width
        UserDefaults.standard.set(Double(fraction), forKey: Self.fractionKey)
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        isPositioning ? proposedMinimumPosition : Self.minimumPaneWidth
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        isPositioning ? proposedMaximumPosition
            : splitView.bounds.width - splitView.dividerThickness - Self.minimumPaneWidth
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { false }

    func splitView(_ splitView: NSSplitView, shouldHideDividerAt dividerIndex: Int) -> Bool {
        preview?.isHidden ?? false
    }
}
