// Draws Hush's icon: a pale crescent on indigo. Usage: swift icon.swift out.png
import AppKit
let s = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
let indigo = NSColor(red: 0.20, green: 0.17, blue: 0.45, alpha: 1)
indigo.setFill(); tile.fill()
NSColor(red: 0.96, green: 0.92, blue: 0.80, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 292, y: 292, width: 440, height: 440)).fill()
indigo.setFill()
NSBezierPath(ovalIn: NSRect(x: 410, y: 370, width: 400, height: 400)).fill()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
