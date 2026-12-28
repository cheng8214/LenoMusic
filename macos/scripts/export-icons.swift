// Run with "swift scripts/export-icons.swift" from the macOS build directory.
// The normal app build uses the exported assets without invoking Swift.
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("assets")
let iconset = root.appendingPathComponent("work/LenoMusic.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let dock = NSImage(contentsOf: assets.appendingPathComponent("Dock-White.png"))!
let symbol = NSImage(contentsOf: assets.appendingPathComponent("LenoMusicTemplate.svg"))!

func exportPNG(_ size: Int, to url: URL, draw: () -> Void) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                               bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let cg = context.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: size, height: size))
    cg.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url, options: .atomic)
}

// Standard 824 px tile on a transparent 1024 px canvas. Clip the exported
// silhouette so that stray matte pixels never leak into the Dock.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: tile, xRadius: 193, yRadius: 193)
let source = NSRect(x: 114, y: 106, width: 1020, height: 1020)
for edge in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let url = iconset.appendingPathComponent("icon_\(edge)x\(edge)\(suffix).png")
        try exportPNG(edge * scale, to: url) {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -10 * CGFloat(edge * scale) / 1024)
            shadow.shadowBlurRadius = 17 * CGFloat(edge * scale) / 1024
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
            shadow.set()
            NSColor.white.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
            path.addClip()
            dock.draw(in: tile, from: source, operation: .sourceOver, fraction: 1)
            NSColor.black.withAlphaComponent(0.075).setStroke()
            path.lineWidth = 3
            path.stroke()
        }
    }
}
for scale in [1, 2] {
    let name = "LenoMusicTemplate" + (scale == 2 ? "@2x" : "") + ".png"
    let path = assets.appendingPathComponent("LenoMusicTemplate.imageset/").appendingPathComponent(name)
    try exportPNG(18 * scale, to: path) {
        symbol.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", assets.appendingPathComponent("LenoMusic.icns").path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
