// The window: the tabs, the bar of buttons, the tree (or the text), the status line. Dark, always.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Theme {
    static let back = Color(red: 0.118, green: 0.122, blue: 0.133)      // #1E1F22
    static let bar = Color(red: 0.090, green: 0.094, blue: 0.102)
    static let tab = Color(red: 0.165, green: 0.169, blue: 0.180)
    static let line = Color.white.opacity(0.08)
    static let pick = Color(red: 0.16, green: 0.27, blue: 0.45)
    static let text = Color(red: 0.84, green: 0.84, blue: 0.84)
    static let dim = Color(red: 0.50, green: 0.50, blue: 0.52)
    static let key = Color(red: 0.61, green: 0.86, blue: 1.00)          // #9CDCFE
    static let string = Color(red: 0.81, green: 0.57, blue: 0.47)       // #CE9178
    static let number = Color(red: 0.71, green: 0.81, blue: 0.66)       // #B5CEA8
    static let bool = Color(red: 0.34, green: 0.61, blue: 0.84)         // #569CD6
    static let null = Color(red: 0.77, green: 0.53, blue: 0.75)
    static let error = Color(red: 0.95, green: 0.45, blue: 0.45)
    static let mono = Font.system(size: 13, design: .monospaced)

    static func color(_ k: JKind) -> Color {
        switch k {
        case .string: return string
        case .number: return number
        case .bool: return bool
        case .null: return null
        case .object, .array: return dim
        }
    }
}

struct ContentView: View {
    @ObservedObject var state = AppState.shared
    @State private var showsMinimap = false

    var body: some View {
        VStack(spacing: 0) {
            TabBar()
            Divider().overlay(Theme.line)
            if let doc = state.doc {
                DocView(doc: doc, showsMinimap: $showsMinimap).id(doc.id)
            } else {
                Empty()
            }
        }
        .background(Theme.back)
        .preferredColorScheme(.dark)
        .frame(minWidth: 520, minHeight: 360)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { AppState.shared.open([url]) } }
                }
            }
            return true
        }
        .navigationTitle(state.doc.map { ($0.dirty ? "• " : "") + $0.name } ?? "JSON Desk")
        .navigationSubtitle(state.doc?.url?.deletingLastPathComponent().path(percentEncoded: false) ?? "")
    }
}

struct Empty: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "curlybraces").font(.system(size: 44)).foregroundStyle(Theme.dim)
            Text("Open a JSON or Markdown file, or drop one here").foregroundStyle(Theme.text)
            HStack {
                Button("Open…") { AppState.shared.openPanel() }.keyboardShortcut("o")
                Button("New") { AppState.shared.newDoc() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Tabs

struct TabBar: View {
    @ObservedObject var state = AppState.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 1) {
                ForEach(state.docs) { d in TabItem(doc: d, on: d.id == state.current) }
                Button { state.openPanel() } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain).foregroundStyle(Theme.dim).padding(.horizontal, 10).help("Open files (⌘O)")
            }
        }
        .frame(height: 32)
        .background(Theme.bar)
    }
}

struct TabItem: View {
    @ObservedObject var doc: JDoc
    let on: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: doc.error != nil && doc.mode == .text ? "exclamationmark.triangle" : "doc.text")
                .font(.system(size: 11)).foregroundStyle(doc.error != nil ? Theme.error : Theme.dim)
            Text(doc.name).lineLimit(1).foregroundStyle(on ? Theme.text : Theme.dim)
            Button { AppState.shared.close(doc) } label: {
                Image(systemName: doc.dirty && !hover ? "circle.fill" : "xmark")
                    .font(.system(size: doc.dirty && !hover ? 7 : 9, weight: .bold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain).foregroundStyle(Theme.dim).help("Close (⌘W)")
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .frame(maxWidth: 240)
        .background(on ? Theme.back : (hover ? Theme.tab.opacity(0.6) : Theme.bar))
        .overlay(alignment: .top) { if on { Rectangle().fill(Color.accentColor).frame(height: 2) } }
        .onHover { hover = $0 }
        .onTapGesture { AppState.shared.current = doc.id }
        .help(doc.url?.path(percentEncoded: false) ?? "Not saved yet")
    }
}

// MARK: - One file

struct DocView: View {
    @ObservedObject var doc: JDoc
    @Binding var showsMinimap: Bool

    var body: some View {
        VStack(spacing: 0) {
            Toolbar(doc: doc, showsMinimap: $showsMinimap)
            Divider().overlay(Theme.line)
            HStack(alignment: .top, spacing: 0) {
                if doc.mode == .tree {
                    let rows = doc.rows
                    TreeView(doc: doc, rows: rows)
                    if showsMinimap { Minimap(content: .tree(rows)) }
                } else if doc.format == .markdown {
                    let editing = doc.mode == .text
                    ZStack {
                        // Keep the editor mounted so previewing preserves the selection and undo history.
                        RawEditor(text: $doc.raw, isActive: editing, onEdit: { doc.dirty = true })
                            .opacity(editing ? 1 : 0)
                            .allowsHitTesting(editing)
                            .accessibilityHidden(!editing)
                        if !editing { MarkdownPreview(source: doc.raw) }
                    }
                    if editing && showsMinimap { Minimap(content: .text(doc.raw)) }
                } else {
                    RawEditor(text: $doc.raw, onEdit: { doc.dirty = true; doc.error = nil })
                    if showsMinimap { Minimap(content: .text(doc.raw)) }
                }
            }
            StatusBar(doc: doc)
        }
    }
}

struct Toolbar: View {
    @ObservedObject var doc: JDoc
    @Binding var showsMinimap: Bool

    var body: some View {
        let isMarkdown = doc.format == .markdown
        HStack(spacing: 8) {
            Button { AppState.shared.openPanel() } label: { Label("Open", systemImage: "folder") }
                .help("Open JSON or Markdown files (⌘O)")
            Picker("", selection: Binding(get: { doc.mode }, set: { doc.show($0) })) {
                Text(isMarkdown ? "Preview" : "Tree").tag(doc.format.readMode)
                Text(isMarkdown ? "Edit" : "Text").tag(Mode.text)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 120)
            .help(isMarkdown ? "Preview or edit (⌘1, ⌘2)" : "Tree or text (⌘1, ⌘2)")
            if !isMarkdown && doc.mode == .tree {
                Button { doc.expandAll() } label: { Label("Expand all", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .help("Open every object and array (⌥⌘→)")
                Button { doc.collapseAll() } label: { Label("Collapse all", systemImage: "arrow.down.right.and.arrow.up.left") }
                    .help("Close them all, but the top (⌥⌘←)")
            } else if !isMarkdown {
                Button { doc.reformat() } label: { Label("Reformat", systemImage: "text.alignleft") }
                    .help("Indent the text again (⇧⌘F)")
            }
            Spacer()
            if doc.mode != .preview {
                Toggle(isOn: $showsMinimap) {
                    Text("Minimap")
                        .foregroundStyle(showsMinimap ? Theme.key : Theme.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(showsMinimap ? Theme.pick : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                }
                .toggleStyle(.button)
                .help(showsMinimap ? "Hide the minimap" : "Show the minimap")
            }
            Button { AppState.shared.save(doc) } label: { Label("Save", systemImage: "square.and.arrow.down") }
                .disabled(!doc.dirty && doc.url != nil).help("Save (⌘S)")
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 10).frame(height: 36)
        .background(Theme.bar.opacity(0.6))
    }
}

struct StatusBar: View {
    @ObservedObject var doc: JDoc

    var body: some View {
        let lineCount = doc.lineCount
        HStack(spacing: 10) {
            if let e = doc.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.error)
                Text("Not valid JSON. \(e.description)").foregroundStyle(Theme.error).lineLimit(1)
            } else if doc.mode == .tree, let n = doc.node(doc.selected) {
                Text(n.path).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.head).textSelection(.enabled)
            }
            Spacer()
            if !doc.note.isEmpty { Text(doc.note).foregroundStyle(Theme.text) }
            Text(lineCount == 1 ? "1 line" : "\(lineCount.formatted()) lines")
                .foregroundStyle(Theme.dim)
                .fixedSize()
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(.horizontal, 10).frame(height: 24)
        .background(Theme.bar)
    }
}

// MARK: - The tree

struct TreeView: View {
    @ObservedObject var doc: JDoc
    let rows: [Row]
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in RowView(doc: doc, row: row).id(row.id) }
                }
                .padding(.vertical, 6)
                .frame(minWidth: 400, alignment: .leading)
            }
            .background(Theme.back)
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(.upArrow) { doc.editing == nil ? (doc.pick(step: -1), .handled).1 : .ignored }
            .onKeyPress(.downArrow) { doc.editing == nil ? (doc.pick(step: 1), .handled).1 : .ignored }
            .onKeyPress(.rightArrow) { doc.editing == nil ? (doc.pickInto(true), .handled).1 : .ignored }
            .onKeyPress(.leftArrow) { doc.editing == nil ? (doc.pickInto(false), .handled).1 : .ignored }
            .onKeyPress(.return) {
                guard doc.editing == nil, let n = doc.node(doc.selected) else { return .ignored }
                if n.kind.isContainer { doc.toggle(n) } else { doc.editingKey = false; doc.editing = n.id }
                return .handled
            }
            .onKeyPress(.space) {
                guard doc.editing == nil, let n = doc.node(doc.selected), n.kind.isContainer else { return .ignored }
                doc.toggle(n)
                return .handled
            }
            .onChange(of: doc.selected) { _, id in
                if let id { withAnimation(nil) { scroller.scrollTo(id) } }
            }
        }
    }
}

struct RowView: View {
    @ObservedObject var doc: JDoc
    let row: Row
    @State private var typed = ""
    @FocusState private var typing: Bool

    private var n: JNode { row.node }
    private var open: Bool { doc.expanded.contains(n.id) }
    private var isEditing: Bool { doc.editing == n.id }

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: CGFloat(row.depth) * 18)
            disclosure
            keyPart
            valuePart
            Spacer(minLength: 20)
        }
        .font(Theme.mono)
        .frame(height: 22)
        .padding(.leading, 6)
        .background(doc.selected == n.id ? Theme.pick : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { startEditing(key: false) }
        .simultaneousGesture(TapGesture().onEnded { doc.selected = n.id })
        .contextMenu { menu }
    }

    // ▸ / ▾: a click opens or closes it; ⌥-click everything under it too
    @ViewBuilder private var disclosure: some View {
        if n.kind.isContainer {
            Button {
                doc.toggle(n, deep: NSEvent.modifierFlags.contains(.option))
                doc.selected = n.id
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open or close (⌥-click: everything inside too)")
        } else {
            Color.clear.frame(width: 18)
        }
    }

    @ViewBuilder private var keyPart: some View {
        if n.parent == nil {
            Text(n.kind == .object ? "{ }" : "[ ]").foregroundStyle(Theme.dim).padding(.trailing, 8)
        } else if n.parent?.kind == .array {
            Text("\(n.index ?? 0)").foregroundStyle(Theme.dim)
            Text(": ").foregroundStyle(Theme.dim)
        } else if isEditing && doc.editingKey {
            field
            Text(": ").foregroundStyle(Theme.dim)
        } else {
            Text(n.key ?? "").foregroundStyle(Theme.key)
                .onTapGesture(count: 2) { startEditing(key: true) }
            Text(": ").foregroundStyle(Theme.dim)
        }
    }

    @ViewBuilder private var valuePart: some View {
        if isEditing && !doc.editingKey {
            field
        } else if n.kind.isContainer {
            let count = n.children.count
            let word = n.kind == .object ? (count == 1 ? "key" : "keys") : (count == 1 ? "item" : "items")
            HStack(spacing: 6) {
                Text(n.kind == .object ? "{\(open || count == 0 ? "" : "…")}" : "[\(open || count == 0 ? "" : "…")]")
                    .foregroundStyle(Theme.dim)
                Text("\(count) \(word)").foregroundStyle(Theme.dim.opacity(0.8)).font(.system(size: 11))
                if !open, count > 0 {
                    Text(JSONWriter.preview(n, most: 70)).foregroundStyle(Theme.dim.opacity(0.6)).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { doc.toggle(n, deep: NSEvent.modifierFlags.contains(.option)); doc.selected = n.id }
        } else {
            Text(n.kind == .string ? JSONWriter.quote(n.text) : (n.kind == .null ? "null" : n.text))
                .foregroundStyle(Theme.color(n.kind))
                .lineLimit(1)
                .textSelection(.enabled)
        }
    }

    private var field: some View {
        TextField("", text: $typed)
            .textFieldStyle(.plain)
            .font(Theme.mono)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 4)
            .background(Color.black.opacity(0.35))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.accentColor, lineWidth: 1))
            .frame(minWidth: 160, maxWidth: 600)
            .fixedSize(horizontal: typed.count < 60, vertical: false)
            .focused($typing)
            .onAppear {
                typed = doc.editingKey ? (n.key ?? "") : (n.kind == .string ? n.text : JSONWriter.write(n, indent: 0))
                typing = true
            }
            .onSubmit { commit() }
            .onExitCommand { doc.editing = nil }
            .onChange(of: typing) { _, now in if !now, isEditing { commit() } }
    }

    private func startEditing(key: Bool) {
        if key && n.parent?.kind != .object { return }
        if !key && n.kind.isContainer { doc.toggle(n); return }   // (a double-click on an object or array: open or close it)
        doc.selected = n.id
        doc.editingKey = key
        doc.editing = n.id
    }

    private func commit() {
        guard isEditing else { return }
        if doc.editingKey { doc.rename(n, to: typed) } else { doc.setValue(n, typed: typed) }
        doc.editing = nil
    }

    @ViewBuilder private var menu: some View {
        if !n.kind.isContainer { Button("Edit Value") { startEditing(key: false) } }
        if n.parent?.kind == .object { Button("Rename Key") { startEditing(key: true) } }
        if n.kind.isContainer {
            Button(n.kind == .object ? "Add Key" : "Add Item") { doc.add(to: n) }
            Button("Expand Everything Inside") { doc.expanded.formUnion(n.containers().map(\.id)) }
            Button("Collapse Everything Inside") { doc.expanded.subtract(n.containers().map(\.id)) }
        } else if n.parent != nil {
            Button(n.parent?.kind == .object ? "Add Key After" : "Add Item After") { doc.add(to: n) }
        }
        Menu("Change Type") {
            ForEach([("String", JKind.string), ("Number", .number), ("True/False", .bool), ("Null", .null),
                     ("Object", .object), ("Array", .array)], id: \.0) { name, kind in
                Button(name) { doc.setKind(n, kind) }.disabled(n.kind == kind)
            }
        }
        Divider()
        Button("Copy") { doc.copy(n, pretty: false) }
        Button("Copy as JSON") { doc.copy(n, pretty: true) }
        Button("Copy Path") { doc.copyPath(n) }
        if n.parent != nil {
            Divider()
            Button("Move Up") { doc.move(n, by: -1) }.disabled(n.index == 0)
            Button("Move Down") { doc.move(n, by: 1) }.disabled(n.index == (n.parent?.children.count ?? 1) - 1)
            Button("Duplicate") { doc.duplicate(n) }
            Button("Delete", role: .destructive) { doc.delete(n) }
        }
    }
}

// MARK: - The text

/// A plain text source editor with automatic substitutions turned off.
struct RawEditor: NSViewRepresentable {
    @Binding var text: String
    var isActive = true
    let onEdit: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.textColor = NSColor(white: 0.85, alpha: 1)
        view.backgroundColor = NSColor(red: 0.118, green: 0.122, blue: 0.133, alpha: 1)
        view.insertionPointColor = .white
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.smartInsertDeleteEnabled = false
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.string = text
        scroll.backgroundColor = view.backgroundColor
        context.coordinator.setActive(isActive, in: view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! NSTextView
        if view.string != text { view.string = text }
        context.coordinator.parent = self
        context.coordinator.setActive(isActive, in: view)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RawEditor
        private var active: Bool?

        init(_ parent: RawEditor) { self.parent = parent }

        func setActive(_ active: Bool, in view: NSTextView) {
            guard self.active != active else { return }
            self.active = active
            if active {
                DispatchQueue.main.async { [weak self, weak view] in
                    guard self?.active == true, let view else { return }
                    view.window?.makeFirstResponder(view)
                }
            } else if view.window?.firstResponder === view {
                view.window?.makeFirstResponder(nil)
            }
        }

        func textDidChange(_ note: Notification) {
            guard let view = note.object as? NSTextView else { return }
            parent.text = view.string
            parent.onEdit()
        }
    }
}
