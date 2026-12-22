// Draws the app icon: a drive, ready. Usage: swift make-icon.swift out.png
import AppKit

let side: CGFloat = 1024
let image = NSImage(size: NSSize(width: side, height: side))
image.lockFocus()
let context = NSGraphicsContext.current!.cgContext

// The macOS icon shape: a rounded square with a soft shadow.
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
context.addPath(shape)
context.setFillColor(NSColor.black.cgColor)
context.fillPath()
context.restoreGState()

// Blue background.
context.saveGState()
context.addPath(shape)
context.clip()
let blue = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(red: 0.16, green: 0.52, blue: 0.98, alpha: 1).cgColor,
    NSColor(red: 0.03, green: 0.25, blue: 0.68, alpha: 1).cgColor,
] as CFArray, locations: [0, 1])!
context.drawLinearGradient(blue, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// The drive.
let body = CGRect(x: 222, y: 372, width: 580, height: 280)
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.45).cgColor)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 56, cornerHeight: 56, transform: nil)
context.addPath(bodyPath)
context.setFillColor(NSColor(white: 0.93, alpha: 1).cgColor)
context.fillPath()
context.setShadow(offset: .zero, blur: 0, color: nil)
context.saveGState()
context.addPath(bodyPath)
context.clip()
let metal = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(white: 0.99, alpha: 1).cgColor, NSColor(white: 0.80, alpha: 1).cgColor,
] as CFArray, locations: [0, 1])!
context.drawLinearGradient(metal, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
// A dark front strip with a status light.
context.setFillColor(NSColor(red: 0.13, green: 0.15, blue: 0.30, alpha: 1).cgColor)
context.fill(CGRect(x: body.minX, y: body.minY, width: body.width, height: 86))
context.restoreGState()
context.setFillColor(NSColor(red: 0.35, green: 0.90, blue: 0.55, alpha: 1).cgColor)
context.fillEllipse(in: CGRect(x: 702, y: 399, width: 34, height: 34))

context.restoreGState()
image.unlockFocus()

let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
