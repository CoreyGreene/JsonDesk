// JSON as a tree of nodes, read and written by hand so the file comes back as it was: keys keep their order, and
// numbers keep the exact text they were written with (Foundation's JSONSerialization would shuffle the keys and turn
// 0.10 into 0.1).

import Foundation

enum JKind: Equatable {
    case object, array, string, number, bool, null

    var isContainer: Bool { self == .object || self == .array }
}

/// One value in the tree. A class, so the tree can be changed in place and a node keeps its identity
/// (what's open stays open after an edit).
final class JNode: Identifiable {
    var key: String?          // its name in its object (nil: the top, or an item in an array)
    var kind: JKind
    var text: String          // a string's characters, a number's digits as written, "true" or "false"; "" for the rest
    var children: [JNode] = []
    weak var parent: JNode?

    var id: ObjectIdentifier { ObjectIdentifier(self) }

    init(kind: JKind, text: String = "", key: String? = nil) {
        self.kind = kind
        self.text = text
        self.key = key
    }

    func add(_ child: JNode, at index: Int? = nil) {
        child.parent = self
        if let index { children.insert(child, at: index) } else { children.append(child) }
    }

    /// Its place in its parent's children.
    var index: Int? { parent?.children.firstIndex { $0 === self } }

    /// Where it is, as a JSONPath: $.places[3].name
    var path: String {
        guard let parent else { return "$" }
        if parent.kind == .array { return parent.path + "[\(index ?? 0)]" }
        let name = key ?? ""
        let plain = name.range(of: #"^[A-Za-z_$][A-Za-z0-9_$]*$"#, options: .regularExpression) != nil
        return parent.path + (plain ? ".\(name)" : "[\(JSONWriter.quote(name))]")
    }

    /// Every container under it, itself included.
    func containers() -> [JNode] {
        guard kind.isContainer else { return [] }
        return [self] + children.flatMap { $0.containers() }
    }

    func copy() -> JNode {
        let c = JNode(kind: kind, text: text, key: key)
        for child in children { c.add(child.copy()) }
        return c
    }
}

// MARK: - Reading

struct JSONError: Error, CustomStringConvertible {
    let message: String
    let line: Int
    let column: Int
    var description: String { "Line \(line), column \(column): \(message)" }
}

struct JSONParser {
    private let bytes: [UInt8]
    private var at = 0
    private var depth = 0

    static func parse(_ text: String) throws -> JNode {
        var p = JSONParser(bytes: Array(text.utf8))
        p.skipSpace()
        if p.at < p.bytes.count, p.bytes[p.at] == 0xEF {   // (a byte-order mark)
            p.at += 3
            p.skipSpace()
        }
        let node = try p.value()
        p.skipSpace()
        if p.at < p.bytes.count { throw p.error("More text after the end of the JSON") }
        return node
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private func error(_ message: String) -> JSONError {
        var line = 1, lineStart = 0
        for i in 0..<min(at, bytes.count) where bytes[i] == 0x0A {
            line += 1
            lineStart = i + 1
        }
        let column = String(decoding: bytes[lineStart..<min(at, bytes.count)], as: UTF8.self).count + 1
        return JSONError(message: message, line: line, column: column)
    }

    private mutating func skipSpace() {
        while at < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[at]) { at += 1 }
    }

    private func peek() -> UInt8? { at < bytes.count ? bytes[at] : nil }

    private mutating func expect(_ word: String) throws {
        let w = Array(word.utf8)
        guard at + w.count <= bytes.count, Array(bytes[at..<at + w.count]) == w else {
            throw error("Expected \(word)")
        }
        at += w.count
    }

    private mutating func value() throws -> JNode {
        guard let c = peek() else { throw error("The JSON ends too early") }
        switch c {
        case UInt8(ascii: "{"): return try object()
        case UInt8(ascii: "["): return try array()
        case UInt8(ascii: "\""): return JNode(kind: .string, text: try string())
        case UInt8(ascii: "t"): try expect("true"); return JNode(kind: .bool, text: "true")
        case UInt8(ascii: "f"): try expect("false"); return JNode(kind: .bool, text: "false")
        case UInt8(ascii: "n"): try expect("null"); return JNode(kind: .null)
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return JNode(kind: .number, text: try number())
        default: throw error("Unexpected character '\(Character(Unicode.Scalar(c)))'")
        }
    }

    private mutating func enter() throws {
        depth += 1
        if depth > 2000 { throw error("Nested too deeply") }
    }

    private mutating func object() throws -> JNode {
        try enter()
        defer { depth -= 1 }
        at += 1
        let node = JNode(kind: .object)
        skipSpace()
        if peek() == UInt8(ascii: "}") { at += 1; return node }
        while true {
            skipSpace()
            guard peek() == UInt8(ascii: "\"") else { throw error("Expected a key in double quotes") }
            let key = try string()
            skipSpace()
            guard peek() == UInt8(ascii: ":") else { throw error("Expected ':' after the key") }
            at += 1
            skipSpace()
            let child = try value()
            child.key = key
            node.add(child)
            skipSpace()
            switch peek() {
            case UInt8(ascii: ","): at += 1
            case UInt8(ascii: "}"): at += 1; return node
            default: throw error("Expected ',' or '}'")
            }
        }
    }

    private mutating func array() throws -> JNode {
        try enter()
        defer { depth -= 1 }
        at += 1
        let node = JNode(kind: .array)
        skipSpace()
        if peek() == UInt8(ascii: "]") { at += 1; return node }
        while true {
            skipSpace()
            node.add(try value())
            skipSpace()
            switch peek() {
            case UInt8(ascii: ","): at += 1
            case UInt8(ascii: "]"): at += 1; return node
            default: throw error("Expected ',' or ']'")
            }
        }
    }

    private mutating func number() throws -> String {
        let start = at
        func digits() -> Int {
            let s = at
            while let c = peek(), c >= UInt8(ascii: "0"), c <= UInt8(ascii: "9") { at += 1 }
            return at - s
        }
        if peek() == UInt8(ascii: "-") { at += 1 }
        if peek() == UInt8(ascii: "0") { at += 1 } else if digits() == 0 { throw error("A number needs digits") }
        if peek() == UInt8(ascii: ".") {
            at += 1
            if digits() == 0 { throw error("A number needs digits after the '.'") }
        }
        if peek() == UInt8(ascii: "e") || peek() == UInt8(ascii: "E") {
            at += 1
            if peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-") { at += 1 }
            if digits() == 0 { throw error("A number needs digits after the 'e'") }
        }
        return String(decoding: bytes[start..<at], as: UTF8.self)
    }

    private mutating func hex4() throws -> UInt32 {
        guard at + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[at..<at + 4], as: UTF8.self), radix: 16) else {
            throw error("Expected four hex digits after \\u")
        }
        at += 4
        return v
    }

    private mutating func string() throws -> String {
        at += 1
        var out = [UInt8]()
        while true {
            guard let c = peek() else { throw error("A string isn't closed with '\"'") }
            if c == UInt8(ascii: "\"") { at += 1; break }
            if c < 0x20 { throw error("A string can't hold a raw line break or tab: write \\n or \\t") }
            if c != UInt8(ascii: "\\") { out.append(c); at += 1; continue }
            at += 1
            guard let e = peek() else { throw error("A string ends in the middle of an escape") }
            at += 1
            switch e {
            case UInt8(ascii: "\""): out.append(0x22)
            case UInt8(ascii: "\\"): out.append(0x5C)
            case UInt8(ascii: "/"): out.append(0x2F)
            case UInt8(ascii: "b"): out.append(0x08)
            case UInt8(ascii: "f"): out.append(0x0C)
            case UInt8(ascii: "n"): out.append(0x0A)
            case UInt8(ascii: "r"): out.append(0x0D)
            case UInt8(ascii: "t"): out.append(0x09)
            case UInt8(ascii: "u"):
                var v = try hex4()
                if (0xD800...0xDBFF).contains(v), peek() == UInt8(ascii: "\\"), at + 1 < bytes.count,
                   bytes[at + 1] == UInt8(ascii: "u") {
                    let save = at
                    at += 2
                    let low = try hex4()
                    if (0xDC00...0xDFFF).contains(low) { v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00) } else { at = save }
                }
                out.append(contentsOf: Array(String(Character(Unicode.Scalar(v) ?? "\u{FFFD}")).utf8))
            default: throw error("Unknown escape \\\(Character(Unicode.Scalar(e)))")
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

// MARK: - Writing

enum JSONWriter {
    /// The tree as JSON text: indented (`indent` spaces a level), or all on one line when indent is 0.
    static func write(_ node: JNode, indent: Int = 2) -> String {
        var out = ""
        write(node, into: &out, indent: indent, level: 0)
        if indent > 0 { out += "\n" }
        return out
    }

    private static func write(_ node: JNode, into out: inout String, indent: Int, level: Int) {
        switch node.kind {
        case .string: out += quote(node.text)
        case .number, .bool: out += node.text
        case .null: out += "null"
        case .object, .array:
            let (open, close) = node.kind == .object ? ("{", "}") : ("[", "]")
            if node.children.isEmpty { out += open + close; return }
            out += open
            let pad = indent > 0 ? "\n" + String(repeating: " ", count: indent * (level + 1)) : ""
            for (i, child) in node.children.enumerated() {
                if i > 0 { out += "," }
                out += pad
                if node.kind == .object { out += quote(child.key ?? "") + (indent > 0 ? ": " : ":") }
                write(child, into: &out, indent: indent, level: level + 1)
            }
            out += indent > 0 ? "\n" + String(repeating: " ", count: indent * level) : ""
            out += close
        }
    }

    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }

    /// A one-line preview of a value, cut to `most` characters.
    static func preview(_ node: JNode, most: Int = 80) -> String {
        let s = write(node, indent: 0)
        return s.count > most ? String(s.prefix(most - 1)) + "…" : s
    }
}

// MARK: - Typed-in values

extension JNode {
    /// What the user typed into a value: for a string, the characters as typed; for anything else, read as JSON
    /// (a number, true, false, null, or even {} or []), and kept as a string when it isn't JSON.
    static func fromTyped(_ typed: String, wasString: Bool) -> JNode {
        if wasString { return JNode(kind: .string, text: typed) }
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let node = try? JSONParser.parse(t) { return node }
        return JNode(kind: .string, text: typed)
    }
}
