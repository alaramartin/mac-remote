// Draws relay/public/icon.png: a laptop on warm black whose screen is the screen saver's ribbed glass.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let size = 512.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()

color(0x170F0F).setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

// Lid and screen
color(0x2B1C1B).setFill()
NSBezierPath(roundedRect: NSRect(x: 108, y: 178, width: 296, height: 206), xRadius: 26, yRadius: 26).fill()
let screen = NSRect(x: 124, y: 194, width: 264, height: 174)
let screenPath = NSBezierPath(roundedRect: screen, xRadius: 13, yRadius: 13)
NSGraphicsContext.saveGraphicsState()
screenPath.addClip()
NSGradient(colorsAndLocations:
    (color(0xEFB194), 0), (color(0xE27A5C), 0.45), (color(0xB8402F), 0.8), (color(0x8E2427), 1))!
    .draw(in: screen, angle: 0)
var x = screen.minX
while x < screen.maxX {
    color(0xFFECE2, 0.22).setFill(); NSRect(x: x, y: screen.minY, width: 1.5, height: screen.height).fill()
    color(0x5A0F14, 0.28).setFill(); NSRect(x: x + 5.5, y: screen.minY, width: 1.5, height: screen.height).fill()
    x += 10
}
NSGraphicsContext.restoreGraphicsState()

// Base, with the notch for opening the lid
color(0xD6C4BE).setFill()
NSBezierPath(roundedRect: NSRect(x: 80, y: 146, width: 352, height: 26), xRadius: 13, yRadius: 13).fill()
color(0x9C8580).setFill()
NSBezierPath(roundedRect: NSRect(x: 226, y: 160, width: 60, height: 8), xRadius: 4, yRadius: 4).fill()

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
