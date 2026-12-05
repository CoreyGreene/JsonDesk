// One open file (a tab) and the list of them (the window).

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A line of the tree as it's shown: a node and how far in it is.
struct Row: Identifiable {
    let node: JNode
    let depth: Int
    var id: ObjectIdentifier { node.id }
}

enum Mode { case tree, text, preview }

enum DocumentFormat {
    case json, markdown

    static let markdownType = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
    private static let markdownExtensions = ["md", "markdown", "mdown", "mkd", "mkdn"]

    init(url: URL?) {
        let ext = url?.pathExtension.lowercased() ?? ""
        self = Self.markdownExtensions.contains(ext) ? .markdown : .json
    }

    var readMode: Mode { self == .markdown ? .preview : .tree }
    var contentType: UTType { self == .markdown ? Self.markdownType : .json }
}

final class JDoc: ObservableObject, Identifiable {
    let id = UUID()
    let format: DocumentFormat
    @Published var url: URL?
    @Published var root: JNode?
    @Published var mode: Mode = .tree
    @Published var raw = "" {                  // Markdown source or JSON in text mode
        didSet { cachedLineCount = nil }
    }
    @Published var dirty = false
    @Published var error: JSONError?           // the text isn't JSON (text mode), or saving failed
    @Published var note = ""                   // a passing message in the status bar
    @Published var expanded = Set<ObjectIdentifier>()
    @Published var selected: ObjectIdentifier?
    @Published var editing: ObjectIdentifier?  // the node whose value (or key) is being typed into
    @Published var editingKey = false
    @Published private(set) var version = 0 {  // bumped on every change to the tree
        didSet { cachedLineCount = nil }
    }

    private var cachedLineCount: Int?
    private var undoStack: [String] = []       // the whole tree as text, before each change
    private var redoStack: [String] = []

    var name: String { url?.lastPathComponent ?? "Untitled" }

    init(url: URL? = nil, text: String = "{}") {
        self.url = url
        self.format = DocumentFormat(url: url)
        load(text)
    }

    /// Open Markdown in preview, valid JSON in the tree, and invalid JSON in the editor.
    func load(_ text: String) {
        if format == .markdown {
            root = nil
            raw = text
            error = nil
            mode = .preview
            return
        }
        do {
            root = try JSONParser.parse(text)
            mode = .tree
            raw = ""
            error = nil
            expanded = [root!.id]
            if root!.children.count <= 50 {   // (a small top: its children's containers open too)
                for c in root!.children where c.kind.isContainer && c.children.count <= 50 { expanded.insert(c.id) }
            }
        } catch let e as JSONError {
            root = nil
            mode = .text
            raw = text
            error = e
        } catch {}
        version += 1
    }

    // MARK: the rows shown

    var rows: [Row] {
        _ = version
        guard let root else { return [] }
        var out: [Row] = []
        func walk(_ n: JNode, _ depth: Int) {
            out.append(Row(node: n, depth: depth))
            if n.kind.isContainer, expanded.contains(n.id) { for c in n.children { walk(c, depth + 1) } }
        }
        walk(root, 0)
        return out
    }

    func node(_ id: ObjectIdentifier?) -> JNode? {
        guard let id, let root else { return nil }
        func find(_ n: JNode) -> JNode? {
            if n.id == id { return n }
            for c in n.children where c.kind.isContainer || c.id == id { if let f = find(c) { return f } }
            return nil
        }
        return find(root)
    }

    // MARK: open and close

    func toggle(_ n: JNode, deep: Bool = false) {
        guard n.kind.isContainer else { return }
        let open = !expanded.contains(n.id)
        for c in deep ? n.containers() : [n] {
            if open { expanded.insert(c.id) } else { expanded.remove(c.id) }
        }
    }

    func expandAll() {
        guard let root else { return }
        expanded = Set(root.containers().map(\.id))
    }

    /// Everything closed but the top, so its keys still show.
    func collapseAll() {
        guard let root else { return }
        expanded = [root.id]
        if let s = node(selected), s.parent !== root, s !== root { selected = topAncestor(of: s)?.id }
    }

    private func topAncestor(of n: JNode) -> JNode? {
        var at = n
        while let p = at.parent, p.parent != nil { at = p }
        return at
    }

    // MARK: changes (each one undoable)

    private func change(_ body: () -> Void) {
        guard let root else { return }
        undoStack.append(JSONWriter.write(root, indent: 0))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        body()
        dirty = true
        version += 1
    }

    func setValue(_ n: JNode, typed: String) {
        let new = JNode.fromTyped(typed, wasString: n.kind == .string)
        change {
            n.kind = new.kind
            n.text = new.text
            n.children = []
            for c in new.children { n.add(c) }
            if n.kind.isContainer { expanded.insert(n.id) }
        }
    }

    func rename(_ n: JNode, to key: String) {
        guard n.parent?.kind == .object, key != n.key else { return }
        change { n.key = key }
    }

    func setKind(_ n: JNode, _ kind: JKind) {
        guard n.kind != kind else { return }
        change {
            let old = n.kind
            n.kind = kind
            switch kind {
            case .string: n.text = old.isContainer ? "" : (old == .null ? "" : n.text)
            case .number: n.text = (try? JSONParser.parse(n.text))?.kind == .number ? n.text : "0"
            case .bool: n.text = n.text == "true" ? "true" : "false"
            case .null: n.text = ""
            case .object, .array:
                if old.isContainer, kind == .array { for c in n.children { c.key = nil } }
                if old.isContainer, kind == .object { for (i, c) in n.children.enumerated() { c.key = "key\(i)" } }
                if !old.isContainer { n.children = [] }
                n.text = ""
                expanded.insert(n.id)
            }
            if !kind.isContainer { n.children = [] }
        }
    }

    /// A new item in a container (at the end), or after a value in its parent; it's picked, ready to type into.
    func add(to n: JNode) {
        let target = n.kind.isContainer ? n : (n.parent ?? n)
        guard target.kind.isContainer else { return }
        let item = JNode(kind: .string, text: "")
        if target.kind == .object {
            let names = Set(target.children.compactMap(\.key))
            var name = "newKey", i = 2
            while names.contains(name) { name = "newKey\(i)"; i += 1 }
            item.key = name
        }
        change {
            let at = n.kind.isContainer ? nil : (n.index.map { $0 + 1 })
            target.add(item, at: at)
            expanded.insert(target.id)
        }
        selected = item.id
        editingKey = target.kind == .object
        editing = item.id
    }

    func duplicate(_ n: JNode) {
        guard let parent = n.parent, let i = n.index else { return }
        let c = n.copy()
        if parent.kind == .object {
            let names = Set(parent.children.compactMap(\.key))
            var name = (n.key ?? "key") + " copy", k = 2
            while names.contains(name) { name = (n.key ?? "key") + " copy \(k)"; k += 1 }
            c.key = name
        }
        change { parent.add(c, at: i + 1) }
        selected = c.id
    }

    func delete(_ n: JNode) {
        guard let parent = n.parent, let i = n.index else { return }
        change { parent.children.remove(at: i) }
        let next = i < parent.children.count ? parent.children[i] : (i > 0 ? parent.children[i - 1] : parent)
        selected = next.id
    }

    func move(_ n: JNode, by step: Int) {
        guard let parent = n.parent, let i = n.index, (0..<parent.children.count).contains(i + step) else { return }
        change { parent.children.swapAt(i, i + step) }
    }

    var canUndo: Bool { mode == .tree && !undoStack.isEmpty }
    var canRedo: Bool { mode == .tree && !redoStack.isEmpty }

    func undo() { swapState(from: &undoStack, to: &redoStack) }
    func redo() { swapState(from: &redoStack, to: &undoStack) }

    /// Back to a saved state; what was open stays open (by its path, since the nodes are new).
    private func swapState(from: inout [String], to: inout [String]) {
        guard let root, let text = from.popLast(), let back = try? JSONParser.parse(text) else { return }
        to.append(JSONWriter.write(root, indent: 0))
        let open = Set(root.containers().filter { expanded.contains($0.id) }.map(\.path))
        let pick = node(selected)?.path
        self.root = back
        expanded = Set(back.containers().filter { open.contains($0.path) }.map(\.id))
        expanded.insert(back.id)
        selected = pick.flatMap { p in allNodes(back).first { $0.path == p }?.id }
        editing = nil
        dirty = true
        version += 1
    }

    private func allNodes(_ n: JNode) -> [JNode] { [n] + n.children.flatMap { allNodes($0) } }

    // MARK: tree and text

    private var editorText: String {
        if format == .markdown || mode == .text { return raw }
        return root.map { JSONWriter.write($0) } ?? ""
    }

    var lineCount: Int {
        if let cachedLineCount { return cachedLineCount }
        let text = editorText
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byLines, .substringNotRequired]) {
            _, _, _, _ in count += 1
        }
        cachedLineCount = count
        return count
    }

    /// To text: the tree written out. To the tree: the text read, unless it isn't JSON (then it says where, and stays).
    @discardableResult
    func show(_ new: Mode) -> Bool {
        guard new != mode else { return true }
        if format == .markdown {
            guard new != .tree else { return false }
            mode = new
            return true
        }
        guard new != .preview else { return false }
        if new == .text {
            raw = editorText
            mode = .text
            return true
        }
        do {
            let parsed = try JSONParser.parse(raw)
            let open = Set(root?.containers().filter { expanded.contains($0.id) }.map(\.path) ?? ["$"])
            if let root { undoStack.append(JSONWriter.write(root, indent: 0)) }
            root = parsed
            expanded = Set(parsed.containers().filter { open.contains($0.path) }.map(\.id))
            expanded.insert(parsed.id)
            error = nil
            mode = .tree
            version += 1
            return true
        } catch let e as JSONError {
            error = e
            return false
        } catch { return false }
    }

    /// Reformat: the text indented again (text mode), when it's JSON.
    func reformat() {
        guard format == .json, mode == .text else { return }
        do {
            let parsed = try JSONParser.parse(raw)
            raw = JSONWriter.write(parsed)
            error = nil
            dirty = true
        } catch let e as JSONError { error = e } catch {}
    }

    // MARK: save

    /// Markdown is saved as typed. JSON source must parse before it can be saved.
    func contents() throws -> String {
        if format == .json, mode == .text { _ = try JSONParser.parse(raw) }
        return editorText
    }

    func save(to target: URL) -> Bool {
        do {
            let text = try contents()
            try text.write(to: target, atomically: true, encoding: .utf8)
            url = target
            dirty = false
            error = nil
            flash("Saved \(target.lastPathComponent)")
            return true
        } catch let e as JSONError {
            error = e
            flash("Not saved: the text isn't JSON")
        } catch {
            flash("Not saved: \(error.localizedDescription)")
        }
        return false
    }

    func flash(_ text: String) {
        note = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.note == text { self?.note = "" }
        }
    }

    // MARK: copy

    func copy(_ n: JNode, pretty: Bool) {
        let text = n.kind == .string && !pretty ? n.text : JSONWriter.write(n, indent: pretty ? 2 : 0)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text.trimmingCharacters(in: .newlines), forType: .string)
        flash(pretty ? "Copied as JSON" : "Copied")
    }

    func copyPath(_ n: JNode) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(n.path, forType: .string)
        flash("Copied \(n.path)")
    }

    // MARK: keys: moving the pick

    func pick(step: Int) {
        let r = rows
        guard !r.isEmpty else { return }
        let i = r.firstIndex { $0.id == selected } ?? (step > 0 ? -1 : r.count)
        selected = r[max(0, min(r.count - 1, i + step))].id
    }

    /// →: open it, or go to its first child. ←: close it, or go to its parent.
    func pickInto(_ forward: Bool) {
        guard let n = node(selected) else { pick(step: 1); return }
        if forward {
            if n.kind.isContainer, !expanded.contains(n.id) { expanded.insert(n.id) } else if let f = n.children.first, n.kind.isContainer { selected = f.id }
        } else {
            if n.kind.isContainer, expanded.contains(n.id), n.parent != nil { expanded.remove(n.id) } else if let p = n.parent { selected = p.id }
        }
    }
}

// MARK: - The window: its tabs

final class AppState: ObservableObject {
    static let shared = AppState()
    @Published var docs: [JDoc] = []
    @Published var current: UUID?

    var doc: JDoc? { docs.first { $0.id == current } }

    func newDoc() {
        let d = JDoc()
        d.dirty = false
        docs.append(d)
        current = d.id
    }

    func open(_ urls: [URL]) {
        for url in urls {
            if let d = docs.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
                current = d.id
                continue
            }
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let d = JDoc(url: url, text: text)
            // (an empty Untitled tab nobody touched gives way to the first file opened)
            if let only = docs.first, docs.count == 1, only.url == nil, !only.dirty { docs = [] }
            docs.append(d)
            current = d.id
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "geojson") ?? .json, DocumentFormat.markdownType, .text]
        if panel.runModal() == .OK { open(panel.urls) }
    }

    @discardableResult
    func save(_ d: JDoc?, asNew: Bool = false) -> Bool {
        guard let d else { return false }
        if let url = d.url, !asNew { return d.save(to: url) }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [d.format.contentType]
        panel.nameFieldStringValue = d.url?.lastPathComponent ?? "Untitled.json"
        if let dir = d.url?.deletingLastPathComponent() { panel.directoryURL = dir }
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return d.save(to: url)
    }

    /// Close a tab; one with unsaved changes asks first.
    func close(_ d: JDoc?) {
        guard let d else { return }
        if d.dirty {
            let alert = NSAlert()
            alert.messageText = "Save the changes to \(d.name)?"
            alert.informativeText = "If you don't, they're lost."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Don't Save")
            switch alert.runModal() {
            case .alertFirstButtonReturn: if !save(d) { return }
            case .alertSecondButtonReturn: return
            default: break
            }
        }
        guard let i = docs.firstIndex(where: { $0.id == d.id }) else { return }
        docs.remove(at: i)
        if current == d.id { current = docs.isEmpty ? nil : docs[min(i, docs.count - 1)].id }
    }

    func step(_ by: Int) {
        guard let i = docs.firstIndex(where: { $0.id == current }), !docs.isEmpty else { return }
        current = docs[(i + by + docs.count) % docs.count].id
    }
}
