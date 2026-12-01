import AppKit

/// Vuruşları Core Graphics ile çizer. Bağlam kanvas koordinatına dönüştürülmüş olmalı.
enum Renderer {
    static let paper = CGColor(srgbRed: 0.975, green: 0.972, blue: 0.962, alpha: 1)

    /// Kurşun kalem dokusu için tekrar eden gren deseni
    static let grain: CGImage = {
        let n = 96
        var px = [UInt8](repeating: 0, count: n * n * 4)
        var rng = SplitMix(seed: 7)
        for i in 0..<(n * n) {
            let v = UInt8(rng.next() % 256)
            px[i * 4 + 3] = v > 150 ? UInt8(min(255, Int(v) - 60)) : 0
        }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }()

    /// Belgenin görünür katmanlarını alttan üste çizer. Silgi yalnız kendi katmanını siler.
    static func draw(_ state: DocState, in ctx: CGContext, visible: CGRect, zoom: CGFloat,
                     exclude: Set<UUID> = [], vectorSafe: Bool = false) {
        for layer in state.layers where layer.visible {
            let strokes = layer.strokes.filter { !exclude.contains($0.id) && $0.bounds.intersects(visible) }
            let images = layer.images.filter { !exclude.contains($0.id) && $0.bounds.intersects(visible) }
            if strokes.isEmpty && images.isEmpty { continue }
            ctx.saveGState()
            ctx.setAlpha(layer.opacity)
            ctx.beginTransparencyLayer(in: visible, auxiliaryInfo: nil)
            for img in images { draw(img, in: ctx) }
            for s in strokes {
                if vectorSafe && s.tool == .eraser { continue }
                draw(s, in: ctx, zoom: zoom)
            }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }

    static func draw(_ img: ImageItem, in ctx: CGContext) {
        guard let cg = img.image else { return }
        ctx.saveGState()
        ctx.concatenate(img.transform.t)
        ctx.setAlpha(img.opacity)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.restoreGState()
    }

    static func draw(_ s: Stroke, in ctx: CGContext, zoom: CGFloat) {
        guard !s.points.isEmpty else { return }
        ctx.saveGState()
        switch s.tool {
        case .eraser:
            ctx.setBlendMode(.clear)
            strokeVariable(s, ctx: ctx, color: CGColor(gray: 0, alpha: 1))
        case .marker:
            ctx.setBlendMode(.multiply)
            layered(s, ctx) { strokeVariable(s, ctx: ctx, color: s.color.cg, flat: true) }
        case .pencil:
            layered(s, ctx) {
                strokeVariable(s, ctx: ctx, color: s.color.cg)
                ctx.setBlendMode(.destinationOut)
                ctx.setAlpha(0.75)
                let tile = CGRect(x: 0, y: 0, width: 48 / zoom, height: 48 / zoom)
                ctx.clip(to: s.bounds)
                ctx.draw(grain, in: tile, byTiling: true)
            }
        case .airbrush:
            layered(s, ctx) {
                let path = self.path(for: s)
                ctx.setLineWidth(s.width * 0.35)
                ctx.setLineCap(.round); ctx.setLineJoin(.round)
                ctx.setShadow(offset: .zero, blur: s.width * 0.9 * zoom, color: s.color.cg)
                ctx.setStrokeColor(s.color.cg)
                ctx.addPath(path); ctx.strokePath()
                ctx.addPath(path); ctx.strokePath()
            }
        default:
            layered(s, ctx) { strokeVariable(s, ctx: ctx, color: s.color.cg) }
        }
        ctx.restoreGState()
    }

    /// Vuruşu kendi içinde üst üste binmeden tek saydamlıkla çizer.
    private static func layered(_ s: Stroke, _ ctx: CGContext, _ body: () -> Void) {
        ctx.setAlpha(s.opacity)
        ctx.beginTransparencyLayer(in: s.bounds, auxiliaryInfo: nil)
        body()
        ctx.endTransparencyLayer()
    }

    static func path(for s: Stroke) -> CGPath {
        let pts = s.points.map(\.cg)
        if s.isStraight {
            let p = CGMutablePath()
            p.addLines(between: pts)
            return p
        }
        return smoothPath(pts)
    }

    static func isUniform(_ s: Stroke) -> Bool { s.points.allSatisfy { abs($0.w - 1) < 0.001 } }

    private static func strokeVariable(_ s: Stroke, ctx: CGContext, color: CGColor, flat: Bool = false) {
        let pts = s.points
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineCap(flat ? .butt : .round)
        ctx.setLineJoin(.round)
        if pts.count == 1 || (pts.count == 2 && Geo.dist(pts[0].cg, pts[1].cg) < 0.01) {
            let r = s.width * pts[0].w / 2
            ctx.fillEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r, width: 2 * r, height: 2 * r))
            return
        }
        if flat || isUniform(s) {
            ctx.addPath(path(for: s))
            ctx.setLineWidth(s.width)
            ctx.strokePath()
            return
        }
        // Değişken kalınlık: yuvarlak uçlu parçalar (katman içinde olduğu için bindirme koyulaşmaz)
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            ctx.setLineWidth(max(0.2, s.width * (a.w + b.w) / 2))
            ctx.move(to: a.cg)
            ctx.addLine(to: b.cg)
            ctx.strokePath()
        }
    }

    /// Orta noktalardan geçen yumuşak yol
    static func smoothPath(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard let first = pts.first else { return p }
        p.move(to: first)
        if pts.count < 3 {
            for q in pts.dropFirst() { p.addLine(to: q) }
            return p
        }
        for i in 1..<(pts.count - 1) {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i])
        }
        p.addLine(to: pts[pts.count - 1])
        return p
    }

    // MARK: Izgara (görünüm koordinatında)

    static func drawGrid(_ g: GridSettings, in ctx: CGContext, rect: CGRect, toView: (CGPoint) -> CGPoint, toCanvas: (CGPoint) -> CGPoint, zoom: CGFloat) {
        guard g.kind != .none else { return }
        ctx.saveGState()
        ctx.setStrokeColor(g.color.cg)
        ctx.setFillColor(g.color.cg)
        ctx.setLineWidth(1)
        let c0 = toCanvas(CGPoint(x: rect.minX, y: rect.minY)), c1 = toCanvas(CGPoint(x: rect.maxX, y: rect.maxY))
        var s = CGFloat(g.spacing)
        // Çok sıklaşırsa seyrelt
        while s * zoom < 8 { s *= 2 }
        let major = 5
        switch g.kind {
        case .dots:
            let r: CGFloat = 1.3
            var x = (c0.x / s).rounded(.down) * s
            while x <= c1.x {
                var y = (c0.y / s).rounded(.down) * s
                while y <= c1.y {
                    let v = toView(CGPoint(x: x, y: y))
                    ctx.fillEllipse(in: CGRect(x: v.x - r, y: v.y - r, width: 2 * r, height: 2 * r))
                    y += s
                }
                x += s
            }
        case .squares:
            var x = (c0.x / s).rounded(.down) * s
            while x <= c1.x {
                let v = toView(CGPoint(x: x, y: 0)).x
                ctx.setAlpha(Int((x / s).rounded()) % major == 0 ? 1 : 0.45)
                ctx.move(to: CGPoint(x: v, y: rect.minY)); ctx.addLine(to: CGPoint(x: v, y: rect.maxY)); ctx.strokePath()
                x += s
            }
            var y = (c0.y / s).rounded(.down) * s
            while y <= c1.y {
                let v = toView(CGPoint(x: 0, y: y)).y
                ctx.setAlpha(Int((y / s).rounded()) % major == 0 ? 1 : 0.45)
                ctx.move(to: CGPoint(x: rect.minX, y: v)); ctx.addLine(to: CGPoint(x: rect.maxX, y: v)); ctx.strokePath()
                y += s
            }
        case .isometric:
            ctx.setAlpha(0.7)
            let h = s * sqrt(3) / 2
            var y = (c0.y / h).rounded(.down) * h
            while y <= c1.y {
                let v = toView(CGPoint(x: 0, y: y)).y
                ctx.move(to: CGPoint(x: rect.minX, y: v)); ctx.addLine(to: CGPoint(x: rect.maxX, y: v))
                y += h
            }
            ctx.strokePath()
            // 60° ve 120° çizgiler
            let w = c1.x - c0.x, hgt = c1.y - c0.y
            let tan60 = sqrt(3.0)
            for sign in [CGFloat(1), -1] {
                // x = x0 + sign*(y)/tan60 doğruları; x kesişimini s aralıkla tara
                let extra = hgt / CGFloat(tan60) + s
                var k = ((c0.x - extra) / s).rounded(.down) * s
                while k <= c1.x + extra {
                    let a = CGPoint(x: k + sign * (c0.y) / CGFloat(tan60), y: c0.y)
                    let b = CGPoint(x: k + sign * (c1.y) / CGFloat(tan60), y: c1.y)
                    ctx.move(to: toView(a)); ctx.addLine(to: toView(b))
                    k += s
                }
                _ = w
            }
            ctx.strokePath()
        case .persp1, .persp2, .persp3:
            let vps = g.vps.prefix(g.kind.vpCount).map { toView($0.cg) }
            let far = max(rect.width, rect.height) * 4 + 2000
            ctx.setAlpha(0.6)
            for (i, v) in vps.enumerated() {
                let rays = 48
                for k in 0..<rays {
                    let a = CGFloat(k) / CGFloat(rays) * 2 * .pi
                    ctx.move(to: v); ctx.addLine(to: CGPoint(x: v.x + cos(a) * far, y: v.y + sin(a) * far))
                }
                ctx.strokePath()
                if i == 0 && g.kind == .persp1 {
                    // tek kaçış noktası: yatay + dikey ızgara
                    ctx.setAlpha(0.35)
                    var x = (c0.x / (s * 4)).rounded(.down) * s * 4
                    while x <= c1.x { let vx = toView(CGPoint(x: x, y: 0)).x; ctx.move(to: CGPoint(x: vx, y: rect.minY)); ctx.addLine(to: CGPoint(x: vx, y: rect.maxY)); x += s * 4 }
                    var y = (c0.y / (s * 4)).rounded(.down) * s * 4
                    while y <= c1.y { let vy = toView(CGPoint(x: 0, y: y)).y; ctx.move(to: CGPoint(x: rect.minX, y: vy)); ctx.addLine(to: CGPoint(x: rect.maxX, y: vy)); y += s * 4 }
                    ctx.strokePath()
                    ctx.setAlpha(0.6)
                }
            }
            if g.kind == .persp2 {
                ctx.setAlpha(0.35)
                var x = (c0.x / (s * 4)).rounded(.down) * s * 4
                while x <= c1.x { let vx = toView(CGPoint(x: x, y: 0)).x; ctx.move(to: CGPoint(x: vx, y: rect.minY)); ctx.addLine(to: CGPoint(x: vx, y: rect.maxY)); x += s * 4 }
                ctx.strokePath()
            }
            // Ufuk çizgisi
            if let h = vps.first {
                ctx.setAlpha(1)
                ctx.setLineWidth(1.5)
                let y2 = vps.count > 1 ? vps[1].y : h.y
                let x2 = vps.count > 1 ? vps[1].x : h.x + 1
                let dx = x2 - h.x, dy = y2 - h.y
                let l = max(hypot(dx, dy), 0.001)
                ctx.move(to: CGPoint(x: h.x - dx / l * far, y: h.y - dy / l * far))
                ctx.addLine(to: CGPoint(x: h.x + dx / l * far, y: h.y + dy / l * far))
                ctx.strokePath()
            }
        case .none: break
        }
        ctx.restoreGState()
    }

    // MARK: Dışa aktarma

    static func bitmap(_ doc: Document, transparent: Bool, scale: CGFloat, opaqueWhite: Bool = false) -> CGImage? {
        let b = doc.state.contentBounds
        guard !b.isNull else { return nil }
        let r = b.insetBy(dx: -40, dy: -40)
        var sc = scale
        while r.width * sc * r.height * sc > 200_000_000 { sc *= 0.7 }
        let w = Int(r.width * sc), h = Int(r.height * sc)
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if !transparent { ctx.setFillColor(paper); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        ctx.scaleBy(x: sc, y: sc)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        draw(doc.state, in: ctx, visible: r, zoom: sc)
        return ctx.makeImage()
    }

    static func thumbnail(_ doc: Document, size: CGSize = CGSize(width: 440, height: 320)) -> Data? {
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(paper); ctx.fill(CGRect(origin: .zero, size: size))
        let b = doc.state.contentBounds
        if !b.isNull {
            let r = b.insetBy(dx: -20, dy: -20)
            let sc = min(size.width / r.width, size.height / r.height)
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: sc, y: sc)
            ctx.translateBy(x: -r.midX, y: -r.midY)
            draw(doc.state, in: ctx, visible: r, zoom: sc)
        }
        guard let img = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
    }

    static func pdf(_ doc: Document) -> Data? {
        let b = doc.state.contentBounds
        guard !b.isNull else { return nil }
        let r = b.insetBy(dx: -40, dy: -40)
        var box = CGRect(origin: .zero, size: r.size)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        // PDF "silme" karışımını ve kurşun kalem dokusunu desteklemez: bu katmanlar yüksek çözünürlüklü resim olarak gömülür
        for layer in doc.state.layers where layer.visible {
            let needsRaster = layer.strokes.contains { $0.tool == .eraser || $0.tool == .pencil }
            var single = DocState(); single.layers = [layer]
            if needsRaster {
                var sc: CGFloat = 4
                while r.width * sc * r.height * sc > 120_000_000 { sc *= 0.7 }
                guard let bctx = CGContext(data: nil, width: Int(r.width * sc), height: Int(r.height * sc), bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                bctx.scaleBy(x: sc, y: sc)
                bctx.translateBy(x: -r.minX, y: -r.minY)
                draw(single, in: bctx, visible: r, zoom: sc)
                if let img = bctx.makeImage() { ctx.draw(img, in: r) }
            } else {
                draw(single, in: ctx, visible: r, zoom: 2)
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    /// SVG: her katman bir grup; kısmi silgi izleri katman maskesi olur.
    static func svg(_ doc: Document) -> String? {
        let b0 = doc.state.contentBounds
        guard !b0.isNull else { return nil }
        let b = b0.insetBy(dx: -40, dy: -40)
        func X(_ x: Double) -> String { String(format: "%.2f", x - b.minX) }
        func Y(_ y: Double) -> String { String(format: "%.2f", b.maxY - y) }   // SVG'de y aşağı
        func pathD(_ s: Stroke) -> String {
            let pts = s.points
            guard let f = pts.first else { return "" }
            var d = "M\(X(f.x)) \(Y(f.y))"
            if s.isStraight || pts.count < 3 {
                for p in pts.dropFirst() { d += " L\(X(p.x)) \(Y(p.y))" }
            } else {
                for i in 1..<(pts.count - 1) {
                    let m = StrokePoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2, w: 1)
                    d += " Q\(X(pts[i].x)) \(Y(pts[i].y)) \(X(m.x)) \(Y(m.y))"
                }
                d += " L\(X(pts.last!.x)) \(Y(pts.last!.y))"
            }
            return d
        }
        func strokeSVG(_ s: Stroke, color: String, opacity: Double) -> String {
            let cap = s.tool == .marker ? "butt" : "round"
            if isUniform(s) || s.tool == .marker || s.points.count < 2 {
                return "<path d=\"\(pathD(s))\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(String(format: "%.2f", s.width))\" stroke-linecap=\"\(cap)\" stroke-linejoin=\"round\" stroke-opacity=\"\(opacity)\"/>"
            }
            var g = "<g stroke=\"\(color)\" stroke-linecap=\"round\" fill=\"none\" opacity=\"\(opacity)\">"
            for i in 1..<s.points.count {
                let a = s.points[i - 1], c = s.points[i]
                g += "<line x1=\"\(X(a.x))\" y1=\"\(Y(a.y))\" x2=\"\(X(c.x))\" y2=\"\(Y(c.y))\" stroke-width=\"\(String(format: "%.2f", s.width * (a.w + c.w) / 2))\"/>"
            }
            return g + "</g>"
        }
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"\(Int(b.width))\" height=\"\(Int(b.height))\" viewBox=\"0 0 \(Int(b.width)) \(Int(b.height))\">\n"
        out += "<defs><filter id=\"airbrush\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\"><feGaussianBlur stdDeviation=\"6\"/></filter></defs>\n"
        for (li, layer) in doc.state.layers.enumerated() where layer.visible {
            let erasers = layer.strokes.filter { $0.tool == .eraser }
            var maskAttr = ""
            if !erasers.isEmpty {
                out += "<mask id=\"m\(li)\" maskUnits=\"userSpaceOnUse\" x=\"0\" y=\"0\" width=\"\(Int(b.width))\" height=\"\(Int(b.height))\"><rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
                for e in erasers { out += strokeSVG(e, color: "black", opacity: 1) }
                out += "</mask>\n"
                maskAttr = " mask=\"url(#m\(li))\""
            }
            out += "<g id=\"\(xmlEscape(layer.name))\" opacity=\"\(layer.opacity)\"\(maskAttr)>\n"
            for img in layer.images {
                let r = img.bounds
                let mime = img.data.starts(with: [0x89, 0x50]) ? "image/png" : "image/jpeg"
                out += "<image x=\"\(X(r.minX))\" y=\"\(Y(r.maxY))\" width=\"\(String(format: "%.2f", r.width))\" height=\"\(String(format: "%.2f", r.height))\" preserveAspectRatio=\"none\" opacity=\"\(img.opacity)\" xlink:href=\"data:\(mime);base64,\(img.data.base64EncodedString())\"/>\n"
            }
            for s in layer.strokes where s.tool != .eraser {
                if s.tool == .airbrush {
                    out += "<g filter=\"url(#airbrush)\">" + strokeSVG(s, color: s.color.hex, opacity: s.opacity) + "</g>\n"
                } else {
                    out += strokeSVG(s, color: s.color.hex, opacity: s.opacity) + "\n"
                }
            }
            out += "</g>\n"
        }
        out += "</svg>\n"
        return out
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
