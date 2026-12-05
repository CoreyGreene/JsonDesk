// Tests for the JSON reader and writer: ./build.sh --test

import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok   " : "FAIL ") + what)
    if !ok { failed += 1 }
}

// keys keep their order, numbers their text
let text = #"{"zeta":1,"alpha":0.10,"big":12345678901234567890,"exp":-1.5E+3,"list":[true,false,null,"x"],"empty":{},"none":[]}"#
let root = try! JSONParser.parse(text)
check(root.children.map { $0.key ?? "" } == ["zeta", "alpha", "big", "exp", "list", "empty", "none"], "keys keep their order")
check(root.children[1].text == "0.10" && root.children[2].text == "12345678901234567890" && root.children[3].text == "-1.5E+3",
      "numbers keep their exact text")
check(JSONWriter.write(root, indent: 0) == text, "written back exactly, on one line")

// indented, and read back the same
let pretty = JSONWriter.write(root)
check(JSONWriter.write(try! JSONParser.parse(pretty), indent: 0) == text, "indented text reads back the same")
check(pretty.contains("\n  \"alpha\": 0.10,") && pretty.contains("\"empty\": {},"), "indented two spaces, empty ones on one line")

// strings: escapes, unicode, surrogate pairs
let s = try! JSONParser.parse(#""a\"b\\c\/d\n\té😀 é 😀""#)
check(s.text == "a\"b\\c/d\n\té😀 é 😀", "escapes and surrogate pairs read")
check(JSONWriter.write(s, indent: 0) == #""a\"b\\c/d\n\té😀 é 😀""#, "strings written with only the escapes they need")
check(JSONWriter.write(JNode(kind: .string, text: "\u{01}"), indent: 0) == #""\u0001""#, "control characters escaped")

// errors say where
func errorAt(_ t: String) -> String {
    do { _ = try JSONParser.parse(t); return "no error" } catch { return "\(error)" }
}
check(errorAt("{\n  \"a\": 1,\n  \"b\" 2\n}").hasPrefix("Line 3, column 7"), "a missing colon: line 3, column 7 (\(errorAt("{\n  \"a\": 1,\n  \"b\" 2\n}")))")
check(errorAt("[1, 2,]").contains("Unexpected character ']'"), "a trailing comma is an error")
check(errorAt("{} x").contains("More text after"), "text after the end is an error")
check(errorAt("01") != "no error", "a leading zero is an error")
check(errorAt("\"abc") .contains("isn't closed"), "an unclosed string is an error")
check(errorAt("") .contains("ends too early"), "empty text is an error")

// paths
let p = try! JSONParser.parse(#"{"places":[{"name":"x","odd key":1}]}"#)
check(p.children[0].children[0].children[0].path == "$.places[0].name", "a path: $.places[0].name")
check(p.children[0].children[0].children[1].path == #"$.places[0]["odd key"]"#, "a path with an odd key")

// typed values
check(JNode.fromTyped("42", wasString: false).kind == .number, "typing 42 into a number keeps a number")
check(JNode.fromTyped("hello", wasString: false).kind == .string, "typing a word into a number makes a string")
check(JNode.fromTyped("true", wasString: true).kind == .string, "typing true into a string keeps a string")
check(JNode.fromTyped("{\"a\":1}", wasString: false).children.count == 1, "typing an object makes an object")

// a big file is quick
var big = "["
for i in 0..<200_000 { big += (i > 0 ? "," : "") + #"{"id":\#(i),"name":"item \#(i)","on":true}"# }
big += "]"
let t0 = Date()
let bigRoot = try! JSONParser.parse(big)
let took = Date().timeIntervalSince(t0)
check(bigRoot.children.count == 200_000, "200,000 objects (\(big.utf8.count / 1_000_000) MB) read in \(String(format: "%.2f", took)) s")

print(failed == 0 ? "\nAll passed." : "\n\(failed) failed.")
exit(failed == 0 ? 0 : 1)
