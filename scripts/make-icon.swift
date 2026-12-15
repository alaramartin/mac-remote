// Draws relay/public/icon.png: a black keycap on aluminium with a lit laptop legend.
import AppKit

let size = 512.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
NSColor(red: 0xD7/255, green: 0xD9/255, blue: 0xDC/255, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()
let cap = NSRect(x: 76, y: 70, width: 360, height: 360)
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -6)
shadow.shadowBlurRadius = 10
shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor(red: 0x1D/255, green: 0x1D/255, blue: 0x1F/255, alpha: 1).setFill()
NSBezierPath(roundedRect: cap, xRadius: 44, yRadius: 44).fill()
NSGraphicsContext.restoreGraphicsState()
let config = NSImage.SymbolConfiguration(pointSize: 170, weight: .regular)
    .applying(.init(paletteColors: [NSColor(red: 1, green: 0xF6/255, blue: 0xE0/255, alpha: 1), .clear]))
if let sym = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let glow = NSShadow()
    glow.shadowBlurRadius = 18
    glow.shadowColor = NSColor(red: 1, green: 0.94, blue: 0.78, alpha: 0.6)
    NSGraphicsContext.saveGraphicsState()
    glow.set()
    sym.draw(in: NSRect(x: cap.midX - sym.size.width / 2, y: cap.midY - sym.size.height / 2, width: sym.size.width, height: sym.size.height))
    NSGraphicsContext.restoreGraphicsState()
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
