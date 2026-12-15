import AppKit

// Finder places the app and Applications icons on top of the two circles.
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func rgb(_ color: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(color >> 16) / 255, green: CGFloat((color >> 8) & 255) / 255,
            blue: CGFloat(color & 255) / 255, alpha: 1)
}
func line(_ string: String, at y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: Int) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let face = NSFont.systemFont(ofSize: size, weight: weight)
    let font = NSFont(descriptor: face.fontDescriptor.withDesign(.rounded)!, size: size)!
    (string as NSString).draw(in: NSRect(x: 0, y: y, width: 640, height: size * 1.45),
                              withAttributes: [.font: font, .foregroundColor: rgb(color), .paragraphStyle: style])
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 400 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    NSGradient(colors: [rgb(0xffe6cc), rgb(0xfff9f1)])!.draw(in: NSRect(x: 0, y: 0, width: 640, height: 400), angle: 70)
    line("Install DrePilot", at: 321, size: 30, weight: .bold, color: 0x322821)
    line("Drag DrePilot to the Applications folder.", at: 299, size: 16, weight: .medium, color: 0x745441)
    for x: CGFloat in [164, 476] {
        let ring = NSBezierPath(ovalIn: NSRect(x: x - 70, y: 130, width: 140, height: 140))
        NSColor.white.withAlphaComponent(0.45).setFill()
        ring.fill()
        rgb(0xf5d5b9).setStroke()
        ring.stroke()
    }
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 278, y: 200))
    arrow.line(to: NSPoint(x: 362, y: 200))
    arrow.move(to: NSPoint(x: 344, y: 218))
    arrow.line(to: NSPoint(x: 362, y: 200))
    arrow.line(to: NSPoint(x: 344, y: 182))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    rgb(0xc64b1d).setStroke()
    arrow.stroke()
    line("Open DrePilot from Applications, then look for", at: 51, size: 15, weight: .medium, color: 0x745441)
    line("the three heat waves in your menu bar.", at: 31, size: 15, weight: .medium, color: 0x745441)
    NSGraphicsContext.restoreGraphicsState()
    bitmap.size = NSSize(width: 640, height: 400)
    let path = output.appendingPathComponent(scale == 1 ? "Installer.png" : "Installer@2x.png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: path)
}
