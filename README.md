# Markdown Notes

A native macOS Markdown editor with live preview, written in SwiftUI + AppKit.

- **Sidebar (left, hideable):** folder shortcuts, like Finder's sidebar favorites.
  - Drag a folder from Finder onto the sidebar to add it (you can drop it between existing
    shortcuts). You can also use the **+ Add Folder** button or **File → Add Folder to Sidebar…** (⌃⌘T).
  - Right-click a shortcut → **Remove from Sidebar** / **Show in Finder**.
  - Drag shortcuts to reorder them. Shortcuts are stored as bookmarks, so they still work if
    the folder is renamed or moved.
  - Expand a shortcut to browse its subfolders and Markdown files; click a file to open it.
- **Editor (center):** plain-text Markdown editing. Smart quotes, smart dashes and text replacement are off, so they don't break Markdown syntax.
- **Preview (right, hideable):** live GitHub-flavored Markdown rendering (tables, task lists,
  strikethrough, autolinks, footnotes) that follows light and dark mode. Relative images and links
  resolve against the document's folder, and clicking a link to another `.md` file opens it.

## Menus and shortcuts

| Menu | Command | Shortcut |
|------|---------|----------|
| File | New | ⌘N |
| File | Open… | ⌘O |
| File | Add Folder to Sidebar… | ⌃⌘T |
| File | Save | ⌘S |
| File | Save As… | ⇧⌘S |
| File | Export as PDF… | ⇧⌘E |
| View | Toggle Sidebar | ⌃⌘S |
| View | Toggle Preview | ⌥⌘P |

If there are unsaved changes, you're asked to save them before opening another file, creating a new
one, or quitting.

## Building

Requires macOS 14+ and Xcode (or the Swift toolchain) 5.10+.

```sh
scripts/build-app.sh          # -> build/Markdown Notes.app (release)
open "build/Markdown Notes.app"
```

For development, `swift run` also works, and you can open `Package.swift` in Xcode.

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
| `DocumentState.swift` | Current document, open/save/save as/export, unsaved-changes prompts |
| `MarkdownEditor.swift` | NSTextView-based editor |
| `MarkdownPreview.swift` | WKWebView preview |
| `MarkdownRenderer.swift` | cmark-gfm Markdown → HTML, page stylesheet |
| `PDFExporter.swift` | Paginated PDF export through WebKit printing |

Markdown parsing uses [swift-cmark](https://github.com/swiftlang/swift-cmark) (GitHub's cmark-gfm).
Raw HTML in documents is allowed, but dangerous tags are filtered and the preview runs with
JavaScript disabled.
