// Draws the app icon: one sound, two pairs of headphones and a little love. Usage: swift icon.swift out.iconset
import AppKit

func headphones(_ c: CGContext, x: CGFloat, y: CGFloat, r: CGFloat, color: NSColor) {
    c.setStrokeColor(color.cgColor); c.setFillColor(color.cgColor)
    c.setLineWidth(r * 0.2); c.setLineCap(.round)
    c.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
    c.strokePath()
    for side in [-1.0, 1.0] {
        let w = r * 0.42, h = r * 0.95
        let rect = CGRect(x: x + side * r * 0.94 - w / 2, y: y - h * 0.85, width: w, height: h)
        c.addPath(CGPath(roundedRect: rect, cornerWidth: w / 2, cornerHeight: w / 2, transform: nil)); c.fillPath()
    }
}

func heart(_ c: CGContext, x: CGFloat, y: CGFloat, size s: CGFloat, color: NSColor) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x, y: y - s * 0.5))
    p.addCurve(to: CGPoint(x: x, y: y + s * 0.26), control1: CGPoint(x: x - s * 0.95, y: y + s * 0.1), control2: CGPoint(x: x - s * 0.38, y: y + s * 0.78))
    p.addCurve(to: CGPoint(x: x, y: y - s * 0.5), control1: CGPoint(x: x + s * 0.38, y: y + s * 0.78), control2: CGPoint(x: x + s * 0.95, y: y + s * 0.1))
    c.addPath(p); c.setFillColor(color.cgColor); c.fillPath()
}

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
        c.setFillColor(NSColor(red: 0.07, green: 0.22, blue: 0.25, alpha: 1).cgColor); c.fillPath()
        headphones(c, x: 415, y: 506, r: 170, color: NSColor(red: 1, green: 0.78, blue: 0.35, alpha: 1))
        headphones(c, x: 610, y: 386, r: 170, color: NSColor(red: 0.95, green: 0.96, blue: 0.93, alpha: 1))
        heart(c, x: 715, y: 681, size: 170, color: NSColor(red: 0.96, green: 0.30, blue: 0.33, alpha: 1))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name))
    }
}
