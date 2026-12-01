// Çizil uygulama simgesini çizer: swift arac/ikon.swift → Kaynaklar/Cizil.icns
import AppKit

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func bez(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    return CGPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                   y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y)
}

/// Uçları incelen fırça vuruşu (şerit çokgen)
func ribbon(_ p: [CGPoint], width: (CGFloat) -> CGFloat) -> CGPath {
    let n = 400
    var pts: [CGPoint] = [], ws: [CGFloat] = []
    for i in 0...n { let t = CGFloat(i) / CGFloat(n); pts.append(bez(p[0], p[1], p[2], p[3], t)); ws.append(width(t)) }
    var left: [CGPoint] = [], right: [CGPoint] = []
    for i in 0...n {
        let a = pts[max(i - 1, 0)], b = pts[min(i + 1, n)]
        var dx = b.x - a.x, dy = b.y - a.y; let l = max(hypot(dx, dy), 0.0001); dx /= l; dy /= l
        left.append(CGPoint(x: pts[i].x - dy * ws[i] / 2, y: pts[i].y + dx * ws[i] / 2))
        right.append(CGPoint(x: pts[i].x + dy * ws[i] / 2, y: pts[i].y - dx * ws[i] / 2))
    }
    let path = CGMutablePath()
    path.addLines(between: left + right.reversed()); path.closeSubpath()
    return path
}

func draw(_ ctx: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    // Gölge
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0x000000, 0.28))
    ctx.addPath(shape); ctx.setFillColor(c(0xF4EFE6)); ctx.fillPath()
    ctx.restoreGState()
    // Kâğıt
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let paper = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(0xFFFCF6), c(0xEAE2D4)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(paper, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // Nokta ızgara
    ctx.setFillColor(c(0x8C9EBF, 0.35))
    var y: CGFloat = 156
    while y < 924 { var x: CGFloat = 156; while x < 924 { ctx.fillEllipse(in: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)); x += 64 }; y += 64 }
    // Fırça vuruşu: mürekkep mavisi, uçları incelen S
    let ctrl = [CGPoint(x: 250, y: 330), CGPoint(x: 420, y: 880), CGPoint(x: 560, y: 110), CGPoint(x: 738, y: 690)]
    let stroke = ribbon(ctrl) { t in 8 + 92 * pow(sin(.pi * min(1, 0.04 + t * 1.0)), 0.9) * (1 - 0.3 * t) }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: c(0x0E1638, 0.30))
    ctx.addPath(stroke); ctx.setFillColor(c(0x1D2B6B)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(stroke); ctx.clip()
    let ink = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(0x16215A), c(0x2F5BD8)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(ink, start: CGPoint(x: 260, y: 250), end: CGPoint(x: 760, y: 760), options: [])
    ctx.restoreGState()
    // İmleç halkası: vuruşun ucunda
    let tip = ctrl[3]
    ctx.setStrokeColor(c(0xF2674A)); ctx.setLineWidth(18)
    ctx.strokeEllipse(in: CGRect(x: tip.x - 58, y: tip.y - 58, width: 116, height: 116))
    ctx.setFillColor(c(0xF2674A))
    ctx.fillEllipse(in: CGRect(x: tip.x - 15, y: tip.y - 15, width: 30, height: 30))
    ctx.restoreGState()
    // İnce kenar
    ctx.addPath(shape); ctx.setStrokeColor(c(0x000000, 0.08)); ctx.setLineWidth(2); ctx.strokePath()
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = root.appendingPathComponent("build/Cizil.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        ctx.setShouldAntialias(true)
        draw(ctx)
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
print(set.path)
