import SwiftUI

struct Minimap: View {
    enum Content {
        case tree([Row])
        case text(String)
    }

    let content: Content
    @State private var textLines: [Substring] = []

    private let padding: CGFloat = 8
    private let lineSpacing: CGFloat = 3

    private var rawText: String? {
        if case .text(let text) = content { return text }
        return nil
    }

    private var lineCount: Int {
        switch content {
        case .tree(let rows): return rows.count
        case .text: return textLines.count
        }
    }

    var body: some View {
        Canvas { context, size in
            let width = size.width - 2 * padding
            let height = size.height - 2 * padding
            guard width > 0, height >= 1, lineCount > 0 else { return }

            // Fit the whole document in the panel, sampling when rows outnumber pixels.
            let markCount = min(lineCount, Int(height))
            let spacing = min(lineSpacing, height / CGFloat(markCount))
            for mark in 0..<markCount {
                let line = markCount > 1 ? mark * (lineCount - 1) / (markCount - 1) : 0
                let y = padding + CGFloat(mark) * spacing

                func draw(start: CGFloat, length: CGFloat, color: Color) {
                    let length = min(length, width - start)
                    guard length > 0 else { return }
                    let rect = CGRect(x: padding + start, y: y, width: length, height: spacing * 0.7)
                    context.fill(Path(rect), with: .color(color.opacity(0.8)))
                }

                switch content {
                case .tree(let rows):
                    let row = rows[line]
                    let indent = min(CGFloat(row.depth) * 3, width * 0.5)
                    let keyWidth = row.node.key.map { CGFloat($0.utf8.prefix(32).count + 2) } ?? 0
                    draw(start: indent, length: keyWidth, color: Theme.key)
                    let valueStart = indent + (keyWidth > 0 ? keyWidth + 2 : 0)
                    let valueWidth = CGFloat(row.node.text.utf8.prefix(80).count)
                    draw(start: valueStart, length: max(5, valueWidth), color: Theme.color(row.node.kind))
                case .text:
                    let prefix = textLines[line].prefix(100)
                    let indent = prefix.prefix { $0 == " " || $0 == "\t" }.count
                    draw(start: min(CGFloat(indent), width * 0.5),
                         length: CGFloat(prefix.count - indent), color: Theme.text)
                }
            }
        }
        .frame(width: 110)
        .frame(maxHeight: 2 * padding + CGFloat(max(1, lineCount)) * lineSpacing)
        .background(Theme.bar)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
        .accessibilityLabel("Document minimap")
        .onChange(of: rawText, initial: true) { _, text in
            textLines = text?.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) ?? []
        }
    }
}
