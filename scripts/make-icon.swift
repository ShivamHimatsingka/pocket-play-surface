// Generates the app icon: swift scripts/make-icon.swift Assets/icon-1024.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "icon-1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Background: deep navy gradient (full bleed; iOS applies its own rounded mask).
let cs = CGColorSpaceCreateDeviceRGB()
let bg = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 0.07, green: 0.07, blue: 0.14, alpha: 1),
    CGColor(red: 0.17, green: 0.17, blue: 0.30, alpha: 1)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])

// Piano keys.
let whiteCount = 5
let margin: CGFloat = 150
let gap: CGFloat = 14
let keysW = size - 2 * margin
let whiteW = (keysW - gap * CGFloat(whiteCount - 1)) / CGFloat(whiteCount)
let top: CGFloat = 250, bottom: CGFloat = 780
let pressed = 2   // the lit key

for i in 0..<whiteCount {
    let x = margin + CGFloat(i) * (whiteW + gap)
    let r = CGRect(x: x, y: size - bottom, width: whiteW, height: bottom - top)
    let path = CGPath(roundedRect: r, cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.saveGState()
    if i == pressed {
        ctx.setShadow(offset: .zero, blur: 70, color: CGColor(red: 0.25, green: 0.55, blue: 1, alpha: 0.9))
        ctx.setFillColor(CGColor(red: 0.25, green: 0.55, blue: 1.0, alpha: 1))
    } else {
        ctx.setFillColor(CGColor(gray: 0.92, alpha: 1))
    }
    ctx.addPath(path); ctx.fillPath()
    ctx.restoreGState()
}

// Black keys between white keys 0-1, 1-2, 3-4.
let blackW = whiteW * 0.62
for gapIndex in [0, 1, 3] {
    let cx = margin + CGFloat(gapIndex + 1) * (whiteW + gap) - gap / 2
    let r = CGRect(x: cx - blackW / 2, y: size - bottom + (bottom - top) * 0.40, width: blackW, height: (bottom - top) * 0.60)
    ctx.setFillColor(CGColor(red: 0.10, green: 0.10, blue: 0.16, alpha: 1))
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 18, cornerHeight: 18, transform: nil)); ctx.fillPath()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
