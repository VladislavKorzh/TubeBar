// Masks full-bleed square artwork into the macOS app icon shape:
// an 824 px rounded rect centered on a 1024 px canvas, with the
// standard soft drop shadow. Usage: swift mask-icon.swift in.png out.png
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write(Data("usage: swift mask-icon.swift <in.png> <out.png>\n".utf8))
    exit(1)
}

let canvas = 1024
let grid: CGFloat = 824          // Apple HIG icon grid
let inset = (CGFloat(canvas) - grid) / 2
let radius: CGFloat = grid * 0.225

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx
ctx.imageInterpolation = .high

let rect = NSRect(x: inset, y: inset, width: grid, height: grid)
let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

// soft shadow behind the icon shape, like native icons
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 20
shadow.set()
NSColor.black.set()
squircle.fill()

let clear = NSShadow()
clear.shadowColor = nil
clear.set()
squircle.addClip()
src.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
do {
    try png.write(to: URL(fileURLWithPath: args[2]))
} catch {
    FileHandle.standardError.write(Data("write failed: \(error)\n".utf8))
    exit(1)
}
