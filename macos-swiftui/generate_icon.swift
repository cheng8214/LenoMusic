import AppKit
import CoreGraphics

let size = CGSize(width: 1024, height: 1024)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Outer macOS squircle inset (standard 824x824 visual area inside 1024x1024 canvas)
let rect = CGRect(x: 92, y: 92, width: 840, height: 840)
let path = CGPath(roundedRect: rect, cornerWidth: 190, cornerHeight: 190, transform: nil)

// Subtle drop shadow
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: NSColor.black.withAlphaComponent(0.28).cgColor)
cg.addPath(path)
cg.setFillColor(NSColor(red: 0.14, green: 0.45, blue: 0.96, alpha: 1.0).cgColor)
cg.fillPath()
cg.restoreGState()

// Clip to squircle and paint vibrant gradient
cg.saveGState()
cg.addPath(path)
cg.clip()

let cs = CGColorSpaceCreateDeviceRGB()
let colors = [
    NSColor(red: 0.09, green: 0.38, blue: 0.95, alpha: 1.0).cgColor,
    NSColor(red: 0.20, green: 0.62, blue: 0.99, alpha: 1.0).cgColor,
    NSColor(red: 0.30, green: 0.80, blue: 0.95, alpha: 1.0).cgColor
] as CFArray
let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 0.55, 1.0])!
cg.drawLinearGradient(grad, start: CGPoint(x: 150, y: 120), end: CGPoint(x: 880, y: 900), options: [])

// Soft glow behind vinyl
let glowColors = [
    NSColor.white.withAlphaComponent(0.32).cgColor,
    NSColor.white.withAlphaComponent(0.0).cgColor
] as CFArray
let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0])!
cg.drawRadialGradient(glowGrad, startCenter: CGPoint(x: 512, y: 512), startRadius: 20, endCenter: CGPoint(x: 512, y: 512), endRadius: 420, options: [])

// Vinyl record disc
let discRect = CGRect(x: 212, y: 212, width: 600, height: 600)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.25).cgColor)
cg.setFillColor(NSColor(red: 0.09, green: 0.13, blue: 0.22, alpha: 0.95).cgColor)
cg.fillEllipse(in: discRect)
cg.restoreGState()

// Subtle vinyl grooves
cg.setLineWidth(4)
for r in stride(from: 270.0, through: 130.0, by: -28.0) {
    cg.setStrokeColor(NSColor.white.withAlphaComponent(r == 214 ? 0.16 : 0.07).cgColor)
    cg.strokeEllipse(in: CGRect(x: 512 - r, y: 512 - r, width: r * 2, height: r * 2))
}

// Center label ring
cg.setFillColor(NSColor(red: 0.16, green: 0.56, blue: 0.99, alpha: 1.0).cgColor)
cg.fillEllipse(in: CGRect(x: 392, y: 392, width: 240, height: 240))

cg.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
cg.fillEllipse(in: CGRect(x: 416, y: 416, width: 192, height: 192))

// Stylized music note (SF Symbol drawn cleanly into center)
if let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil) {
    let config = NSImage.SymbolConfiguration(pointSize: 120, weight: .bold)
        .applying(.init(paletteColors: [NSColor(red: 0.11, green: 0.42, blue: 0.96, alpha: 1.0)]))
    if let styled = note.withSymbolConfiguration(config) {
        let nw: CGFloat = 110
        let nh: CGFloat = 128
        styled.draw(in: CGRect(x: 512 - nw / 2 - 4, y: 512 - nh / 2, width: nw, height: nh))
    }
}

// Subtle inner top highlight
cg.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
cg.setLineWidth(6)
cg.addPath(path)
cg.strokePath()

cg.restoreGState()
NSGraphicsContext.restoreGraphicsState()

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
