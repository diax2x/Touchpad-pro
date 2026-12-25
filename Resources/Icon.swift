import AppKit

let dir = URL(fileURLWithPath: ".build/Pad.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let bmp = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let g = NSGraphicsContext(bitmapImageRep: bmp)!
        NSGraphicsContext.current = g
        g.cgContext.scaleBy(x: Double(n) / 1024, y: Double(n) / 1024)
        let base = NSBezierPath(
            roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 192, yRadius: 192)
        let ocean = NSColor(srgbRed: 0.04, green: 0.26, blue: 0.88, alpha: 1)
        let violet = NSColor(srgbRed: 0.38, green: 0.12, blue: 0.89, alpha: 1)
        let sky = NSColor(srgbRed: 0.18, green: 0.9, blue: 1, alpha: 1)
        NSGradient(colors: [sky, ocean, violet])!.draw(in: base, angle: -62)
        base.addClip()
        let sweep = NSBezierPath()
        sweep.move(to: NSPoint(x: 20, y: 600))
        sweep.curve(
            to: NSPoint(x: 980, y: 440), controlPoint1: NSPoint(x: 400, y: -200),
            controlPoint2: NSPoint(x: 690, y: 720))
        sweep.line(to: NSPoint(x: 980, y: 0))
        sweep.line(to: NSPoint(x: 20, y: 0))
        sweep.close()
        NSGradient(starting: sky.withAlphaComponent(0.85), ending: violet.withAlphaComponent(0.2))!.draw(
            in: sweep, angle: 160)
        NSColor.white.withAlphaComponent(0.35).setStroke()
        base.lineWidth = 12
        base.stroke()
        let panel = NSBezierPath(
            roundedRect: NSRect(x: 178, y: 267, width: 668, height: 490), xRadius: 104, yRadius: 104)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 36
        shadow.shadowOffset = NSSize(width: 0, height: -22)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
        shadow.set()
        NSGradient(
            starting: NSColor.white.withAlphaComponent(0.57), ending: NSColor.white.withAlphaComponent(0.13))!
            .draw(in: panel, angle: -75)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.84).setStroke()
        panel.lineWidth = 12
        panel.stroke()
        let s = NSAttributedString(
            string: "⌘",
            attributes: [
                .font: NSFont.systemFont(ofSize: 328, weight: .semibold), .foregroundColor: NSColor.white,
            ])
        s.draw(at: NSPoint(x: 512 - s.size().width / 2, y: 520 - s.size().height / 2))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bmp.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
    }
}
func chunk(_ code: String, _ data: Data) -> Data {
    var length = UInt32(data.count + 8).bigEndian
    return Data(code.utf8) + withUnsafeBytes(of: &length) { Data($0) } + data
}
var icons = Data()
for (index, size) in [16, 32, 128, 256, 512].enumerated() {
    for retina in [false, true] {
        let type =
            (retina ? ["ic11", "ic12", "ic13", "ic14", "ic10"] : ["icp4", "icp5", "ic07", "ic08", "ic09"])[index]
        let name = "icon_\(size)x\(size)" + (retina ? "@2x" : "") + ".png"
        icons += try chunk(type, Data(contentsOf: dir.appendingPathComponent(name)))
    }
}
try chunk("icns", icons).write(
    to: URL(
        fileURLWithPath: (ProcessInfo.processInfo.environment["APP_BUNDLE"] ?? "Touchpad Pro.app")
            + "/Contents/Resources/Pad.icns"))
