// Draws the app's icon (1024 px): curly braces on a dark rounded square. Used by build.sh.
import AppKit

let size = 1024.0
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let box = NSRect(x: 100, y: 100, width: size - 200, height: size - 200)
let shape = NSBezierPath(roundedRect: box, xRadius: 180, yRadius: 180)
NSGradient(starting: NSColor(red: 0.16, green: 0.17, blue: 0.20, alpha: 1),
           ending: NSColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1))!.draw(in: shape, angle: -90)
let text = NSAttributedString(string: "{ }", attributes: [
    .font: NSFont.monospacedSystemFont(ofSize: 330, weight: .bold),
    .foregroundColor: NSColor(red: 0.61, green: 0.86, blue: 1.0, alpha: 1)])
let t = text.size()
text.draw(at: NSPoint(x: (size - t.width) / 2, y: (size - t.height) / 2 + 10))
image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
