import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16)&255)/255, green: CGFloat((hex >> 8)&255)/255,
            blue: CGFloat(hex&255)/255, alpha: 1)
}
for scale in [1,2] {
    for size in [16,32,128,256,512] {
        let w = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: w, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(w)/1024, y: CGFloat(w)/1024)
        let base = NSBezierPath(roundedRect: NSRect(x: 92,y: 92,width: 840,height: 840),xRadius: 195,yRadius: 195)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = CGFloat(w) * 0.028
        shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(w) * 0.018)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.set()
        color(0x94321a).setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors: [color(0xaa361d),color(0xe5632f),color(0xff994d)])!.draw(in: base, angle: 75)
        color(0xfff5df).setStroke()
        for i in [-1,0,1] {
            let x = CGFloat(512 + i * 173)
            let bottom: CGFloat = i == 0 ? 255 : 305
            let top: CGFloat = 1024 - bottom
            let wave = NSBezierPath()
            wave.move(to: .init(x: x-16, y: bottom))
            wave.curve(to: .init(x: x, y: 512), controlPoint1: .init(x: x+72, y: bottom+85), controlPoint2: .init(x: x+45, y: 445))
            wave.curve(to: .init(x: x+16, y: top), controlPoint1: .init(x: x-45, y: 579), controlPoint2: .init(x: x-72, y: top-85))
            wave.lineCapStyle = .round
            wave.lineWidth = 83
            wave.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
