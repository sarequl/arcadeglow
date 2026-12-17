// Renders the ArcadeGlow app icon (a striped synthwave sun over a horizon grid)
// into an .iconset folder. Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "ArcadeGlow.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824/1024 body with rounded corners
    let inset = s * 100 / 1024
    let body = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = body.width * 0.225
    let path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    let sky = CGGradient(colorsSpace: space, colors: [
        NSColor(red: 0.03, green: 0.02, blue: 0.07, alpha: 1).cgColor,
        NSColor(red: 0.16, green: 0.05, blue: 0.24, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.midY - body.height * 0.1), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])

    // Sun
    let horizon = body.minY + body.height * 0.36
    let sunR = body.width * 0.3
    let sunC = CGPoint(x: body.midX, y: horizon + sunR * 0.55)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.09, color: NSColor(red: 1, green: 0.3, blue: 0.55, alpha: 0.9).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addEllipse(in: CGRect(x: sunC.x - sunR, y: sunC.y - sunR, width: sunR * 2, height: sunR * 2))
    ctx.clip()
    let sun = CGGradient(colorsSpace: space, colors: [
        NSColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 1).cgColor,
        NSColor(red: 1.0, green: 0.45, blue: 0.3, alpha: 1).cgColor,
        NSColor(red: 1.0, green: 0.22, blue: 0.55, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(sun, start: CGPoint(x: 0, y: sunC.y + sunR), end: CGPoint(x: 0, y: sunC.y - sunR), options: [])
    // Stripe cut-outs, thicker toward the bottom
    ctx.setBlendMode(.clear)
    var y = sunC.y
    var gap = sunR * 0.05
    while y > sunC.y - sunR {
        ctx.fill(CGRect(x: sunC.x - sunR, y: y - gap, width: sunR * 2, height: gap))
        y -= gap + sunR * 0.11
        gap *= 1.35
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Ground + grid
    ctx.setFillColor(NSColor(red: 0.04, green: 0.02, blue: 0.08, alpha: 1).cgColor)
    ctx.fill(CGRect(x: body.minX, y: body.minY, width: body.width, height: horizon - body.minY))
    ctx.setStrokeColor(NSColor(red: 1, green: 0.3, blue: 0.7, alpha: 0.85).cgColor)
    ctx.setLineWidth(max(1, s * 0.006))
    let vanish = CGPoint(x: body.midX, y: horizon)
    for i in -8...8 {
        ctx.move(to: vanish)
        ctx.addLine(to: CGPoint(x: body.midX + CGFloat(i) * body.width * 0.16, y: body.minY))
    }
    for i in 1...6 {
        let p = CGFloat(i) / 6
        let yy = horizon - (horizon - body.minY) * p * p
        ctx.move(to: CGPoint(x: body.minX, y: yy)); ctx.addLine(to: CGPoint(x: body.maxX, y: yy))
    }
    ctx.strokePath()
    ctx.setStrokeColor(NSColor(red: 1, green: 0.55, blue: 0.3, alpha: 1).cgColor)
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.move(to: CGPoint(x: body.minX, y: horizon)); ctx.addLine(to: CGPoint(x: body.maxX, y: horizon)); ctx.strokePath()

    // Glass edge
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
    ctx.setLineWidth(max(1, s * 0.004))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try! render(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try! render(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
print("wrote \(out.path)")
