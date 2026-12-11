# Markdown Notes

A native macOS Markdown editor with live preview, written in SwiftUI + AppKit.

![Markdown Notes: folder sidebar, syntax-highlighted editor and live preview](docs/screenshot.png)

- **Sidebar (left, hideable):** folder shortcuts, like Finder's sidebar favorites.
  - Drag a folder from Finder onto the sidebar to add it, or use the **+ Add Folder** button or
    **File → Add Folder to Sidebar…** (⌃⌘T).
  - Right-click a shortcut → **Remove from Sidebar**, **Move Up** / **Move Down**, **Show in Finder**.
  - Shortcuts are stored as bookmarks, so they still work if the folder is renamed or moved.
  - Expand a shortcut to browse its subfolders and Markdown files; click a file to open it.
- **Editor (center):** plain-text Markdown editing with syntax highlighting: headings are bold
  and larger, emphasis shows as real bold/italic/strikethrough, code is tinted, links, list markers,
  quotes, tables and HTML are colored, and syntax characters (`**`, `#`, `` ` ``, `[]()`…) are dimmed.
  Colors follow light and dark mode. Smart quotes, smart dashes and text replacement are off, so they
  don't break Markdown syntax.
- **Preview (right, hideable):** live GitHub-flavored Markdown rendering (tables, task lists,
  strikethrough, autolinks, footnotes) that follows light and dark mode. Relative images and links
  resolve against the document's folder, and clicking a link to another `.md` file opens it.
  It slides in and out when toggled, and comes back at the width you last dragged it to (half the
  window the first time).

## Starting up

At launch the window asks you to choose a document: one of your recently opened or saved files
(double-click it, or select it and press **Open**), another file (**Open Other…**), or
**New Blank Document**. There's no editor until you choose (File → New and Open… count as choices),
but you can still quit with ⌘Q. Files opened from Finder skip the chooser.

## Menus and shortcuts

| Menu | Command | Shortcut |
|------|---------|----------|
| File | New | ⌘N |
| File | Open… | ⌘O |
| File | Add Folder to Sidebar… | ⌃⌘T |
| File | Save | ⌘S |
| File | Save As… | ⇧⌘S |
| File | Autosave (on by default, remembered between launches) | |
| File | Export as PDF… | ⇧⌘E |
| Edit | Find… / Find Next / Find Previous (editor, or the page in a cheat sheet) | ⌘F / ⌘G / ⇧⌘G |
| View | Toggle Sidebar | ⌃⌘S |
| View | Toggle Preview | ⌥⌘P |
| View | Toggle Syntax Highlighting (remembered between launches) | |
| Help | Short Markdown Cheat Sheet (the essentials) | ⇧⌘? |
| Help | Long Markdown Cheat Sheet (full syntax reference) | ⌥⇧⌘? |

The cheat sheets show each element's syntax next to its result, rendered by the same engine as the preview.

## Autosave

Once a document has a file, changes are saved automatically: about a second after you stop typing, at
least every five seconds while you keep typing, and when you switch to another app, open another
document or quit. The status under the window title shows **Saving…** or **Saved**.

- A new document has no file until you save it once (⌘S). Until then, you're asked whether to save it
  before opening another file, creating a new one, or quitting.
- Turn it off with **File → Autosave**. Then changes are only saved with ⌘S, and you're asked about
  unsaved changes as above.
- Autosave never overwrites changes made by another app, recreates a file that was moved or deleted, or
  converts a file that isn't UTF-8. The status says so instead, and ⌘S lets you decide.

## Building

Requires macOS 14+ and Xcode (or the Swift toolchain) 5.10+.

```sh
scripts/build-app.sh          # -> build/Markdown Notes.app (release)
open "build/Markdown Notes.app"
```

### Installing and updating

```sh
scripts/install.sh            # build and install/update /Applications/Markdown Notes.app
scripts/install.sh --open     # ...and launch it afterwards
```

If the installed app is running, the script asks it to quit first (so you're prompted to save
unsaved changes; cancelling stops the install) and relaunches it when done. It only replaces an
app with Markdown Notes' bundle identifier, and warns when installing uncommitted changes.
Set `INSTALL_DIR` to install somewhere other than `/Applications`.

For development, `swift run` also works, and you can open `Package.swift` in Xcode.

The app icon is drawn in code: edit `scripts/make-icon.swift` and run `swift scripts/make-icon.swift`
to regenerate `Support/AppIcon.icns` (plus `Support/AppIcon-1024.png` for previewing).

### Command-line PDF export

```sh
"build/Markdown Notes.app/Contents/MacOS/MarkdownNotes" --export-pdf input.md output.pdf
```

## Project layout

| File | Purpose |
|------|---------|
| `MarkdownNotesApp.swift` | App entry point, menu commands, app delegate (open from Finder, quit confirmation) |
| `ContentView.swift` | Window layout: sidebar / editor / preview |
| `SidebarView.swift` | Folder shortcuts list, drag-and-drop, context menus, file browser |
| `FolderShortcutStore.swift` | Persistent shortcut list (bookmarks in UserDefaults) |
| `DocumentState.swift` | Current document, open/save/save as/export, autosave, unsaved-changes prompts |
| `MarkdownEditor.swift` | NSTextView-based editor |
| `MarkdownHighlighter.swift` | Editor syntax highlighting (re-styles only the edited paragraph in long documents) |
| `EditorPreviewSplitView.swift` | Editor/preview split: slide animation, remembered divider position |
| `MarkdownPreview.swift` | WKWebView preview |
| `MarkdownRenderer.swift` | cmark-gfm Markdown → HTML, page stylesheet |
| `PDFExporter.swift` | Paginated PDF export through WebKit printing |
| `DocumentChooserView.swift` | Launch-time chooser: recent documents, Open Other…, New Blank Document |
| `RecentDocuments.swift` | Persistent recent-documents list (bookmarks in UserDefaults) |
| `CheatSheet.swift` | Help-menu cheat sheet content and HTML |
| `CheatSheetView.swift` | Cheat sheet window, with its find bar |
| `FindCommands.swift` | Edit → Find commands, routed to the front window |

Markdown parsing uses [swift-cmark](https://github.com/swiftlang/swift-cmark) (GitHub's cmark-gfm).
Raw HTML in documents is allowed, but dangerous tags are filtered and the preview runs with
JavaScript disabled.

## License

MIT — see [LICENSE](LICENSE). The Markdown mark used in the app icon is public domain
([CC0](https://github.com/dcurtis/markdown-mark)).
