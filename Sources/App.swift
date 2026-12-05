// JSON Desk: a dark JSON and Markdown editor, a tab per file.

import AppKit
import SwiftUI

@main
struct JsonDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject var state = AppState.shared

    var body: some Scene {
        Window("JSON Desk", id: "main") {
            ContentView()
        }
        .defaultSize(width: 1000, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New") { state.newDoc() }.keyboardShortcut("n")
                Button("Open…") { state.openPanel() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Close Tab") { state.close(state.doc) }.keyboardShortcut("w").disabled(state.doc == nil)
                Divider()
                Button("Save") { state.save(state.doc) }.keyboardShortcut("s").disabled(state.doc == nil)
                Button("Save As…") { state.save(state.doc, asNew: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(state.doc == nil)
            }
            CommandGroup(replacing: .undoRedo) {
                // Tree edits have their own history. Source edits use the text view's history.
                Button("Undo") {
                    if state.doc?.mode == .tree { state.doc?.undo() }
                    else if state.doc?.mode == .text { NSApp.keyWindow?.firstResponder?.undoManager?.undo() }
                }.keyboardShortcut("z")
                Button("Redo") {
                    if state.doc?.mode == .tree { state.doc?.redo() }
                    else if state.doc?.mode == .text { NSApp.keyWindow?.firstResponder?.undoManager?.redo() }
                }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(after: .toolbar) {
                let isMarkdown = state.doc?.format == .markdown
                Button(isMarkdown ? "Show Preview" : "Show Tree") {
                    if let doc = state.doc { doc.show(doc.format.readMode) }
                }.keyboardShortcut("1")
                Button(isMarkdown ? "Edit Markdown" : "Show Text") { state.doc?.show(.text) }.keyboardShortcut("2")
                Divider()
                Button("Expand All") { state.doc?.expandAll() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(isMarkdown)
                Button("Collapse All") { state.doc?.collapseAll() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(isMarkdown)
                Button("Reformat Text") { state.doc?.reformat() }
                    .keyboardShortcut("f", modifiers: [.command, .shift]).disabled(isMarkdown)
                Divider()
                Button("Next Tab") { state.step(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Tab") { state.step(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
                Divider()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ note: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // files named when it was started from Terminal (open's files come through application(_:open:))
        let files = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) }
        if !files.isEmpty { AppState.shared.open(files) }
        if AppState.shared.docs.isEmpty { AppState.shared.newDoc() }
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        AppState.shared.open(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// Quitting with unsaved changes asks first.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        let dirty = AppState.shared.docs.filter(\.dirty)
        guard !dirty.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = dirty.count == 1 ? "Save the changes to \(dirty[0].name)?"
            : "\(dirty.count) files have unsaved changes. Save them?"
        alert.informativeText = dirty.map(\.name).joined(separator: ", ")
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            for d in dirty where !AppState.shared.save(d) { return .terminateCancel }
            return .terminateNow
        case .alertSecondButtonReturn: return .terminateCancel
        default: return .terminateNow
        }
    }
}
