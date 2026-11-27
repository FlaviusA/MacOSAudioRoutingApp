import AppKit
// Draws the app icon (rounded square + 3 mixer sliders) into an .iconset
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: s*0.06, y: s*0.06, width: s*0.88, height: s*0.88)
    let bg = NSBezierPath(roundedRect: r, xRadius: s*0.2, yRadius: s*0.2)
    NSGradient(colors: [NSColor(red: 0.36, green: 0.40, blue: 0.98, alpha: 1), NSColor(red: 0.62, green: 0.25, blue: 0.90, alpha: 1)])!.draw(in: bg, angle: -60)
    let knobs: [CGFloat] = [0.68, 0.40, 0.58]
    for (i, k) in knobs.enumerated() {
        let x = s * (0.30 + 0.20 * CGFloat(i))
        let track = NSBezierPath(roundedRect: NSRect(x: x - s*0.015, y: s*0.22, width: s*0.03, height: s*0.56), xRadius: s*0.015, yRadius: s*0.015)
        NSColor.white.withAlphaComponent(0.45).setFill(); track.fill()
        let kn = NSBezierPath(ovalIn: NSRect(x: x - s*0.055, y: s*0.22 + s*0.56*k - s*0.055, width: s*0.11, height: s*0.11))
        NSColor.white.setFill(); kn.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for (name, px) in [("16",16),("16@2x",32),("32",32),("32@2x",64),("128",128),("128@2x",256),("256",256),("256@2x",512),("512",512),("512@2x",1024)] {
    let base = name.replacingOccurrences(of: "@2x", with: "")
    let fn = name.contains("@2x") ? "icon_\(base)x\(base)@2x.png" : "icon_\(base)x\(base).png"
    try! draw(px).write(to: URL(fileURLWithPath: "\(out)/\(fn)"))
}
