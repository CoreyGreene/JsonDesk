# JSON Desk

A dark JSON and Markdown editor for the Mac, a tab per file. SwiftUI, no Xcode project.

```bash
./build.sh             # builds build/JSON Desk.app
./build.sh --install   # and copies it to ~/Applications (Open With menu), shortcut on the Desktop
./build.sh --test      # the JSON reader and writer's tests
```

## Using it

- **Open:** ⌘O (several at once), drag files onto the window, `open -a "JSON Desk" file.json`, or Open With.
  Each file gets a tab; ⇧⌘] and ⇧⌘[ move between them, ⌘W closes one (asking first if it has unsaved changes).
- **Tree** (⌘1): click ▸ to open or close an object or array; ⌥-click to open or close everything inside it too.
  **Expand all** (⌥⌘→) and **Collapse all** (⌥⌘←) on the bar. Keys: ↑ ↓ to move, → ← to open and close,
  Return to edit a value (or open a container), Space to open or close.
- **Editing:** double-click a value or a key to type into it (Return keeps it, Esc doesn't). A string stays a string;
  anything else is read as JSON, so typing `42`, `true`, `null` or `{}` changes what it is. Right-click for Add, Duplicate,
  Delete, Move Up/Down, Change Type, Copy, Copy as JSON and Copy Path. ⌘Z and ⇧⌘Z undo and redo.
- **Text** (⌘2): the whole file as text, with no smart quotes. Back to the tree, it's read again; if it isn't JSON it
  says the line and column and stays in text. ⇧⌘F indents it again. A file that isn't JSON opens here.
- **Markdown:** Open a `.md` or `.markdown` file to see it in Preview (⌘1). Switch to Edit (⌘2) to change the source.
  Save and Save As write the Markdown source. The preview renders locally and displays embedded images.
- **Saving:** ⌘S, ⇧⌘S for Save As. From the tree it's written indented two spaces. Keys keep their order and numbers
  their exact text (0.10 stays 0.10). From the text, it's saved as typed, if it's JSON.

## How it's built

- `Sources/JSON.swift`: the tree (`JNode`), a hand-written reader (errors with line and column) and writer.
- `Sources/Document.swift`: one tab (`JDoc`: open, edit, undo, save) and the window's tabs (`AppState`).
- `Sources/Views.swift`: the tabs, the bar, the tree's rows, the text view. `Sources/App.swift`: menus and shortcuts.
- `Sources/MarkdownPreview.swift`: the preview uses the bundled Marked 18.3.0 parser from `Resources/`.
- `Tests/main.swift`: the reader and writer's tests.
