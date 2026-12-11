# Notes for Claude

Markdown Notes is a native macOS Markdown editor: SwiftUI + AppKit, built as a Swift package (macOS 14+, no Xcode project). The README covers features, menus and the build commands. This file is about how to change the app safely.

## Build, run, install

- `swift build`: quick compile check.
- `scripts/build-app.sh [debug|release]`: assembles and ad-hoc signs `build/Markdown Notes.app` (Info.plist and icon come from `Support/`).
- `scripts/install.sh [--open]`: release build, then replaces `/Applications/Markdown Notes.app`. If the installed copy is running, the script asks it to quit (so the user gets the save prompt) and relaunches it afterwards.
- `swift scripts/make-icon.swift`: regenerates `Support/AppIcon.icns` and `Support/AppIcon-1024.png` from code.

## Working with the owner

- After a change: build, launch it for them (`open "build/Markdown Notes.app"`), and **wait for them to test**. Commit only after they confirm. Push only when asked.
- Never kill an instance they're using; it may hold unsaved work. Quit it gracefully (for example the JXA `NSRunningApplication…terminate` call that `install.sh` uses), or ask them to.
- The repo is public (github.com/anvera/markdown-notes, MIT). Keep personal paths, file names and email addresses out of commits. Commit as `Antonio Vera <2104277+anvera@users.noreply.github.com>`.

## Architecture (Sources/MarkdownNotes)

- `MarkdownNotesApp.swift`: the `@main` app, with one main `Window`, two cheat-sheet windows, all menu commands, and the `AppDelegate`. The delegate handles the save prompt on quit, opening files from Finder, and a headless `--export-pdf in out` mode.
- `DocumentState.swift`: the single open document (text, file URL, dirty state). Open/save/export live here, plus persisted View toggles. Autosave is here too: `text`'s `didSet` schedules it (1 s pause, 5 s maximum) when File → Autosave (`isAutosaveEnabled`) is on, and `autosave()` must never show an alert or overwrite a file whose bytes differ from `lastKnownData`. `needsDocumentChoice` stays true until the user picks a recent file or a blank document at launch.
- `DocumentChooserView.swift` + `RecentDocuments.swift`: the launch chooser, which has no Cancel. It's an inline view, **not a sheet**: AppKit refuses to quit while a sheet is attached.
- `SidebarView.swift` + `FolderShortcutStore.swift`: folder shortcuts, stored as bookmarks in UserDefaults. They list folders and `.md` files and update live through a `DispatchSource` watcher.
- `MarkdownEditor.swift` (NSTextView wrapper) + `MarkdownHighlighter.swift`: regex-based highlighting. It has a block pass (fences, headings, lists, quotes, tables, definitions) and an inline pass. Documents of 50k+ characters re-highlight only the edited paragraph block, unless the fence state at the end of that block changes.
- `EditorPreviewSplitView.swift`: an `NSSplitView` holding the editor and preview in `NSHostingView`s. The preview is never removed, only hidden, so its WKWebView doesn't reload and flash. While hidden, `MarkdownPreview(isVisible: false)` skips rendering. The divider slides with a `CADisplayLink`, and its position is saved as a fraction (`previewDividerFraction`), but only when the user drags it. An arranged-subview split view lays out with Auto Layout and ignores the delegate's `resizeSubviewsWithOldSize`, so the code moves the divider with `setPosition` instead. If you un-hide a pane that has never been laid out (zero frame), the split view collapses both panes, so `unhidePreview()` sets both frames first.
- `MarkdownRenderer.swift`: cmark-gfm (swift-cmark) with GFM extensions, producing an HTML page with CSS. `MarkdownPreview.swift` shows it in a WKWebView with JavaScript off for page content; updates go through `callAsyncJavaScript` in the default client world. `PDFExporter.swift` prints that HTML from an offscreen WKWebView.
- `CheatSheet*.swift`, `FindCommands.swift`: the Help-menu cheat sheets. ⌘F goes to the focused window (the editor's NSTextFinder or `WKWebView.find`) through the `findActions` focused value.

## Gotchas already hit

- In the sidebar, `ForEach.onInsert`/`.onMove` with `DisclosureGroup` rows crashes SwiftUI's OutlineListCoordinator. Use the sidebar-wide `.onDrop` and the context-menu Move Up/Down.
- `.onAppear` on an empty view inside a `List` never fires. Folder contents load from the row label's `onChange(of: isExpanded)`.
- Closing the last window quits the app (it's a single-window app). Test hooks must not hide or close the main window.
- swift-markdown's `HTMLFormatter` doesn't escape HTML, so use cmark-gfm.
- NSTextView undo/redo doesn't reliably call `textDidChange`. `MarkdownEditor` also observes the undo manager's did-undo/did-redo notifications to keep `DocumentState.text` in sync.
- `cacheDisplay` renders don't include WKWebView content when the window is covered. Use `WKWebView.takeSnapshot` to check what the preview shows.
- Footnote definitions `[^x]:` must not match the link-reference-definition regex.

## Verifying changes without seeing the screen

This environment usually has no screen-recording or accessibility permission, so `screencapture` and UI scripting fail. What works:

- Add a temporary hook in `applicationDidFinishLaunching`, gated on an env var such as `MDN_SELFTEST=1`. Run the unbundled `.build/debug/MarkdownNotes` binary under a hard timeout (`perl -e 'alarm 20; exec @ARGV' …`). It uses its own UserDefaults domain, so it won't touch the owner's settings.
- Render views offscreen to PNG (`cacheDisplay` in a borderless window at -9000,-9000), then look at the image.
- Back up the file before adding a hook. Remove the hook afterwards and confirm with `grep -c MDN_SELFTEST`.
- Check that the build succeeded before launching anything, so a stale binary doesn't start.
- Crash reports: `~/Library/Logs/DiagnosticReports/MarkdownNotes-*.ips`.
