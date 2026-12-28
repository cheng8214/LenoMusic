import AppKit

// Tests use a detached window and explicit local appearances. No system preference changes.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let res = cwd.appendingPathComponent("LenoMusic.app/Contents/Resources/")
let output = cwd.appendingPathComponent("screenshots/icons/")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let mask = NSImage(size: NSSize(width: 18,height: 18))
for scale in [1, 2] {
    let name = scale == 1 ? "LenoMusicTemplate.png" : "LenoMusicTemplate@2x.png"
    let rep = NSBitmapImageRep(data: try Data(contentsOf: res.appendingPathComponent(name)))!
    precondition(rep.pixelsWide == 18*scale && rep.pixelsHigh == 18*scale && rep.hasAlpha)
    rep.size = mask.size
    mask.addRepresentation(rep)
}
mask.isTemplate = true
let rect = NSRect(x: 0, y: 0, width: 42, height: 26)
let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
let view = NSStatusBarButton(frame: rect)
view.imagePosition = .imageOnly
view.isBordered = false
view.image = mask
window.contentView = view
for (name,mode) in [("Light",NSAppearance.Name.aqua), ("Dark",NSAppearance.Name.darkAqua)] {
    let appearance = NSAppearance(named:mode)!
    window.appearance = appearance
    view.appearance = appearance
    appearance.performAsCurrentDrawingAppearance {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:84,pixelsHigh:52,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let graphics = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        graphics.cgContext.scaleBy(x:2,y:2)
        NSColor.windowBackgroundColor.setFill()
        rect.fill()
        if view.isFlipped {
            graphics.cgContext.translateBy(x: 0, y: rect.height)
            graphics.cgContext.scaleBy(x: 1, y: -1)
        }
        view.draw(rect)
        NSGraphicsContext.restoreGraphicsState()
        try! rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("Template-" + name + ".png"))
        let bg = rep.colorAt(x:2,y:2)!.usingColorSpace(.deviceRGB)!.brightnessComponent
        var values=[CGFloat]()
        for y in 0..<52 {
            for x in 0..<84 {
                values.append(rep.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!.brightnessComponent)
            }
        }
        let contrast = name == "Light" ? bg - values.min()! : values.max()! - bg
        precondition(contrast > 0.3)
        print(name,"background",bg,"min",values.min()!,"max",values.max()!)
    }
}
