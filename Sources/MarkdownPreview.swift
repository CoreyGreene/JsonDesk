import AppKit
import JavaScriptCore
import SwiftUI
import WebKit

struct MarkdownPreview: NSViewRepresentable {
    let source: String

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.underPageBackgroundColor = NSColor(red: 0.118, green: 0.122, blue: 0.133, alpha: 1)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.source != source else { return }
        context.coordinator.source = source
        view.loadHTMLString(MarkdownRenderer.document(source), baseURL: nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var source: String?

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url,
               let scheme = url.scheme?.lowercased(), ["https", "http", "mailto"].contains(scheme) {
                NSWorkspace.shared.open(url)
            }
            // The preview only navigates to the HTML loaded by the app.
            let isPreview = action.navigationType == .other && action.request.url?.absoluteString == "about:blank"
            decisionHandler(isPreview ? .allow : .cancel)
        }
    }
}

@MainActor
enum MarkdownRenderer {
    private static let render: JSValue? = {
        guard let url = Bundle.main.url(forResource: "marked.umd", withExtension: "js"),
              let library = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }

        context.evaluateScript(library, withSourceURL: url)
        guard context.exception == nil else { return nil }
        return context.evaluateScript(#"""
        (() => {
          const escape = text => text.replace(/[&<>]/g, char => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[char]);
          const parser = new marked.Marked({
            renderer: { html(token) { return escape(token.text); } }
          });
          return source => parser.parse(source);
        })()
        """#)
    }()

    static func document(_ source: String) -> String {
        let result = render?.call(withArguments: [source])
        let html = result?.isString == true ? result?.toString() : nil
        let body = html ?? "<p>Preview unavailable.</p>"
        return """
        <!doctype html>
        <html lang="en">
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'">
        <title>Markdown Preview</title>
        <style>
          :root { color-scheme: dark; background: #1e1f22; color: #d6d6d6; }
          body {
            margin: 0 auto; max-width: 48rem; padding: 2rem clamp(1.25rem, 5vw, 4rem);
            font: 15px/1.65 -apple-system, BlinkMacSystemFont, sans-serif;
            overflow-wrap: anywhere;
          }
          h1, h2, h3, h4, h5, h6 { color: #f2f2f2; line-height: 1.25; margin: 1.35em 0 .5em; }
          main > :first-child { margin-top: 0; }
          h1 { font-size: 2em; }
          h2 { font-size: 1.5em; }
          h1, h2 { border-bottom: 1px solid #3b3d42; padding-bottom: .3em; }
          p, ul, ol, pre, blockquote, table { margin: 0 0 1em; }
          ul, ol { padding-left: 1.75em; }
          li > ul, li > ol { margin-bottom: 0; }
          a { color: #9cdcfe; }
          blockquote { border-left: 3px solid #569cd6; padding-left: 1em; color: #b8bbc1; }
          code, pre { font: .92em/1.55 ui-monospace, monospace; background: #292a2e; border-radius: 5px; }
          code { padding: .15em .35em; }
          pre { padding: .9em 1em; overflow: auto; }
          pre code { font-size: inherit; padding: 0; }
          img { max-width: 100%; height: auto; }
          table { border-collapse: collapse; display: block; overflow-x: auto; }
          th, td { border: 1px solid #474950; padding: .35em .65em; }
          th { background: #292a2e; }
          hr { border: 0; border-top: 1px solid #474950; margin: 1.5em 0; }
        </style>
        <main>\(body)</main>
        </html>
        """
    }
}
