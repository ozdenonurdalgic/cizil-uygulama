import AppKit

enum Geo {
    static func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    static func distToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        if l2 < 1e-9 { return dist(p, a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
        return dist(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    /// Noktanın vuruşa uzaklığı
    static func distance(_ p: CGPoint, to s: Stroke) -> CGFloat {
        let pts = s.points
        guard let f = pts.first else { return .infinity }
        if pts.count == 1 { return dist(p, f.cg) }
        var best = CGFloat.infinity
        for i in 1..<pts.count { best = min(best, distToSegment(p, pts[i - 1].cg, pts[i].cg)) }
        return best
    }

    static func hits(_ p: CGPoint, _ s: Stroke, tolerance: CGFloat) -> Bool {
        guard s.bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p) else { return false }
        return distance(p, to: s) <= CGFloat(s.width) / 2 + tolerance
    }

    static func pointInPolygon(_ p: CGPoint, _ poly: [CGPoint]) -> Bool {
        guard poly.count > 2 else { return false }
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    static func length(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count > 1 else { return 0 }
        var l: CGFloat = 0
        for i in 1..<pts.count { l += dist(pts[i - 1], pts[i]) }
        return l
    }

    /// İki nokta arasını eşit aralıkla doldurur
    static func densify(_ pts: [CGPoint], step: CGFloat) -> [CGPoint] {
        guard pts.count > 1 else { return pts }
        var out = [pts[0]]
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let n = max(1, Int(dist(a, b) / max(step, 0.5)))
            for k in 1...n {
                let t = CGFloat(k) / CGFloat(n)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    // MARK: Şekil kılavuzları

    /// Kılavuz şeklini üretir. a: başlangıç, b: şimdiki uç, path: çizilen ham yol (yay/eğri için)
    static func guideShape(_ kind: GuideKind, a: CGPoint, b: CGPoint, path: [CGPoint], step: CGFloat) -> [CGPoint] {
        switch kind {
        case .none, .polyline:
            return path
        case .line:
            return densify([a, b], step: step)
        case .rect:
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            return densify([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                            CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)], step: step)
        case .circle:
            return ellipse(center: a, rx: dist(a, b), ry: dist(a, b), step: step)
        case .ellipse:
            return ellipse(center: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), rx: abs(b.x - a.x) / 2, ry: abs(b.y - a.y) / 2, step: step)
        case .arc:
            let m = farthestFromChord(path, a, b) ?? CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            return arc(a, m, b, step: step)
        case .curve:
            let m = farthestFromChord(path, a, b) ?? CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let c = CGPoint(x: 2 * m.x - (a.x + b.x) / 2, y: 2 * m.y - (a.y + b.y) / 2)
            let n = max(8, Int((dist(a, c) + dist(c, b)) / max(step, 0.5)))
            return (0...n).map { i in
                let t = CGFloat(i) / CGFloat(n), u = 1 - t
                return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
            }
        }
    }

    static func ellipse(center c: CGPoint, rx: CGFloat, ry: CGFloat, step: CGFloat) -> [CGPoint] {
        let circ = 2 * .pi * max(rx, ry, 1)
        let n = max(24, min(720, Int(circ / max(step, 0.5))))
        return (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n) * 2 * .pi
            return CGPoint(x: c.x + rx * cos(t), y: c.y + ry * sin(t))
        }
    }

    static func farthestFromChord(_ pts: [CGPoint], _ a: CGPoint, _ b: CGPoint) -> CGPoint? {
        var best: CGPoint?, bd: CGFloat = 2
        for p in pts {
            let d = distToSegment(p, a, b)
            if d > bd { bd = d; best = p }
        }
        return best
    }

    /// Üç noktadan geçen yay
    static func arc(_ a: CGPoint, _ m: CGPoint, _ b: CGPoint, step: CGFloat) -> [CGPoint] {
        let d = 2 * (a.x * (m.y - b.y) + m.x * (b.y - a.y) + b.x * (a.y - m.y))
        guard abs(d) > 1e-6 else { return densify([a, b], step: step) }
        let a2 = a.x * a.x + a.y * a.y, m2 = m.x * m.x + m.y * m.y, b2 = b.x * b.x + b.y * b.y
        let c = CGPoint(x: (a2 * (m.y - b.y) + m2 * (b.y - a.y) + b2 * (a.y - m.y)) / d,
                        y: (a2 * (b.x - m.x) + m2 * (a.x - b.x) + b2 * (m.x - a.x)) / d)
        let r = dist(c, a)
        guard r < 1e6 else { return densify([a, b], step: step) }
        let ta = atan2(a.y - c.y, a.x - c.x)
        var tm = atan2(m.y - c.y, m.x - c.x)
        var tb = atan2(b.y - c.y, b.x - c.x)
        // tm, ta ile tb arasında kalacak yönü seç
        func norm(_ x: CGFloat) -> CGFloat { var v = x; while v < ta { v += 2 * .pi }; while v >= ta + 2 * .pi { v -= 2 * .pi }; return v }
        tm = norm(tm); tb = norm(tb)
        if tm > tb { tb -= 2 * .pi }   // ters yön
        let sweep = tb - ta
        let n = max(8, min(720, Int(abs(sweep) * r / max(step, 0.5))))
        return (0...n).map { i in
            let t = ta + sweep * CGFloat(i) / CGFloat(n)
            return CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t))
        }
    }

    // MARK: Canlı şekil tanıma

    /// Çizilen serbest yolu çizgi / daire / elips / dikdörtgen olarak tanır
    static func recognize(_ pts: [CGPoint], step: CGFloat) -> (GuideKind, [CGPoint])? {
        guard pts.count >= 6, let a = pts.first, let b = pts.last else { return nil }
        let len = length(pts)
        guard len > 12 else { return nil }
        // Çizgi
        let chord = dist(a, b)
        let maxDev = pts.reduce(0) { max($0, distToSegment($1, a, b)) }
        if chord > len * 0.9 && maxDev < max(3, chord * 0.06) {
            return (.line, densify([a, b], step: step))
        }
        // Kapalı şekiller
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for p in pts { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let size = max(box.width, box.height)
        guard size > 10, chord < size * 0.3 else { return nil }

        // Elips uyumu (normalleştirilmiş yarıçap sapması)
        let c = CGPoint(x: box.midX, y: box.midY)
        let rx = box.width / 2, ry = box.height / 2
        guard rx > 3, ry > 3 else { return nil }
        var err: CGFloat = 0
        for p in pts { err += abs(hypot((p.x - c.x) / rx, (p.y - c.y) / ry) - 1) }
        err /= CGFloat(pts.count)
        func ellipseResult() -> (GuideKind, [CGPoint]) {
            if abs(rx - ry) / max(rx, ry) < 0.15 {
                let r = (rx + ry) / 2
                return (.circle, ellipse(center: c, rx: r, ry: r, step: step))
            }
            return (.ellipse, ellipse(center: c, rx: rx, ry: ry, step: step))
        }
        if err < 0.08 { return ellipseResult() }

        // Dikdörtgen: noktaların çoğu kenarlara yakın ve dört köşe de dolu (ölçüt kısa kenara göre)
        let short = min(box.width, box.height)
        let tol = max(3, short * 0.12)
        let nearEdge = pts.filter { p in
            min(abs(p.x - box.minX), abs(p.x - box.maxX), abs(p.y - box.minY), abs(p.y - box.maxY)) < tol
        }.count
        let corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                       CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        let cornersHit = corners.filter { k in pts.contains { dist($0, k) < max(4, short * 0.2) } }.count
        if Double(nearEdge) / Double(pts.count) > 0.88 && cornersHit == 4 {
            return (.rect, densify(corners + [corners[0]], step: step))
        }
        if err < 0.12 { return ellipseResult() }
        return nil
    }

    // MARK: Dilimleme

    private static func segIntersect(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> CGFloat? {
        let d = (p2.x - p1.x) * (p4.y - p3.y) - (p2.y - p1.y) * (p4.x - p3.x)
        guard abs(d) > 1e-9 else { return nil }
        let t = ((p3.x - p1.x) * (p4.y - p3.y) - (p3.y - p1.y) * (p4.x - p3.x)) / d
        let u = ((p3.x - p1.x) * (p2.y - p1.y) - (p3.y - p1.y) * (p2.x - p1.x)) / d
        return (t >= 0 && t <= 1 && u >= 0 && u <= 1) ? t : nil
    }

    /// Vuruşu diğer vuruşlarla kesişim noktalarından böler; tıklanan parçayı çıkarıp kalanları döndürür.
    static func slice(_ s: Stroke, others: [Stroke], at p: CGPoint) -> [Stroke] {
        let pts = s.points
        guard pts.count > 1 else { return [] }
        // Kesim konumları: (parça indeksi + t)
        var cuts: [CGFloat] = []
        for o in others where o !== s && o.bounds.intersects(s.bounds) && o.tool != .eraser {
            let q = o.points
            guard q.count > 1 else { continue }
            for i in 1..<pts.count {
                let a = pts[i - 1].cg, b = pts[i].cg
                let segBox = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)).insetBy(dx: -1, dy: -1)
                guard segBox.intersects(o.bounds) else { continue }
                for j in 1..<q.count {
                    if let t = segIntersect(a, b, q[j - 1].cg, q[j].cg) { cuts.append(CGFloat(i - 1) + t) }
                }
            }
        }
        // Kendi kendini kesme
        for i in 1..<pts.count {
            for j in (i + 2)..<max(i + 2, pts.count) where j < pts.count {
                if let t = segIntersect(pts[i - 1].cg, pts[i].cg, pts[j - 1].cg, pts[j].cg) {
                    cuts.append(CGFloat(i - 1) + t)
                    if let u = segIntersect(pts[j - 1].cg, pts[j].cg, pts[i - 1].cg, pts[i].cg) { cuts.append(CGFloat(j - 1) + u) }
                }
            }
        }
        cuts.sort()
        guard !cuts.isEmpty else { return [] }
        // Tıklanan yerin konumu
        var bestPos: CGFloat = 0, bestD = CGFloat.infinity
        for i in 1..<pts.count {
            let a = pts[i - 1].cg, b = pts[i].cg
            let dx = b.x - a.x, dy = b.y - a.y
            let l2 = max(dx * dx + dy * dy, 1e-9)
            let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
            let d = dist(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
            if d < bestD { bestD = d; bestPos = CGFloat(i - 1) + t }
        }
        let bounds = [CGFloat(0)] + cuts + [CGFloat(pts.count - 1)]
        var pieces: [Stroke] = []
        for k in 1..<bounds.count {
            let lo = bounds[k - 1], hi = bounds[k]
            if bestPos >= lo && bestPos <= hi { continue }     // silinecek parça
            if hi - lo < 0.01 { continue }
            let piece = s.copy(newID: true)
            piece.points = sub(pts, from: lo, to: hi)
            piece.shape = .none
            if piece.points.count > 1 { pieces.append(piece) }
        }
        return pieces
    }

    private static func at(_ pts: [StrokePoint], _ pos: CGFloat) -> StrokePoint {
        let i = min(Int(pos), pts.count - 2), t = Double(pos - CGFloat(i))
        let a = pts[i], b = pts[i + 1]
        return StrokePoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, w: a.w + (b.w - a.w) * t)
    }
    private static func sub(_ pts: [StrokePoint], from lo: CGFloat, to hi: CGFloat) -> [StrokePoint] {
        var out = [at(pts, lo)]
        var i = Int(lo) + 1
        while CGFloat(i) < hi && i < pts.count { out.append(pts[i]); i += 1 }
        out.append(at(pts, hi))
        return out
    }

    // MARK: Dürtme

    /// Tutulan noktanın çevresini yumuşak bir düşüşle kaydırır
    static func nudge(_ s: Stroke, grab: CGPoint, delta: CGPoint, radius: CGFloat) -> Stroke {
        let out = s.copy()
        out.shape = .none
        for i in out.points.indices {
            let p = out.points[i].cg
            let d = dist(p, grab)
            guard d < radius else { continue }
            let f = 1 - d / radius
            let w = f * f * (3 - 2 * f)
            out.points[i].x += Double(delta.x * w)
            out.points[i].y += Double(delta.y * w)
        }
        out.invalidateBounds()
        return out
    }

    // MARK: Dönüşüm

    static func transform(_ s: Stroke, _ t: CGAffineTransform) -> Stroke {
        let out = s.copy()
        let scale = sqrt(abs(t.a * t.d - t.b * t.c))
        out.width = s.width * Double(scale)
        for i in out.points.indices {
            let p = out.points[i].cg.applying(t)
            out.points[i].x = p.x; out.points[i].y = p.y
        }
        out.invalidateBounds()
        return out
    }

    // MARK: Yapışma

    /// Izgaradaki en yakın düğüm noktası
    static func gridSnap(_ p: CGPoint, grid: GridSettings) -> CGPoint? {
        let s = CGFloat(grid.spacing)
        switch grid.kind {
        case .dots, .squares:
            return CGPoint(x: (p.x / s).rounded() * s, y: (p.y / s).rounded() * s)
        case .isometric:
            let h = s * sqrt(3) / 2
            let j = (p.y / h).rounded()
            let off = j.truncatingRemainder(dividingBy: 2) == 0 ? 0 : s / 2
            let i = ((p.x - off) / s).rounded()
            return CGPoint(x: i * s + off, y: j * h)
        default:
            return nil
        }
    }

    // MARK: Ctrl ile ızgaraya çizim

    /// Kafes ızgaralarda bir düğümden komşu düğümlere adımlar (perspektifte nil)
    static func latticeDirs(_ g: GridSettings) -> [CGVector]? {
        let s = CGFloat(g.spacing)
        switch g.kind {
        case .dots, .squares:
            return [CGVector(dx: s, dy: 0), CGVector(dx: -s, dy: 0), CGVector(dx: 0, dy: s), CGVector(dx: 0, dy: -s)]
        case .isometric:
            let h = s * sqrt(3) / 2
            return [CGVector(dx: s, dy: 0), CGVector(dx: -s, dy: 0), CGVector(dx: s / 2, dy: h),
                    CGVector(dx: -s / 2, dy: h), CGVector(dx: s / 2, dy: -h), CGVector(dx: -s / 2, dy: -h)]
        default:
            return nil
        }
    }

    /// a düğümünden b düğümüne yalnız ızgara çizgileri üzerinden yürür (a hariç, b dahil)
    static func gridWalk(from a: CGPoint, to b: CGPoint, dirs: [CGVector]) -> [CGPoint] {
        var out: [CGPoint] = []
        var p = a
        for _ in 0..<400 {
            if dist(p, b) < 0.5 { break }
            var best = p, bd = dist(p, b)
            for d in dirs {
                let q = CGPoint(x: p.x + d.dx, y: p.y + d.dy)
                let dd = dist(q, b)
                if dd < bd - 0.01 { bd = dd; best = q }
            }
            if best == p { break }
            out.append(best); p = best
        }
        if let l = out.last, dist(l, b) < 0.5 { out[out.count - 1] = b }
        return out
    }

    /// Perspektif ızgarada izinli yönler: yatay, dikey ve kaçış noktalarına giden ışınlar
    static func perspectiveAngles(from a: CGPoint, grid g: GridSettings) -> [CGFloat] {
        var r: [CGFloat] = [0, .pi / 2, .pi, -.pi / 2]
        for v in g.vps.prefix(g.kind.vpCount) where dist(v.cg, a) > 1 {
            let t = atan2(v.cg.y - a.y, v.cg.x - a.x)
            r += [t, t + .pi]
        }
        return r
    }

    static func angleDiff(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d = 2 * .pi - d }
        return d
    }

    static func nearestAngle(_ cur: CGFloat, in list: [CGFloat]) -> CGFloat? {
        list.min { angleDiff($0, cur) < angleDiff($1, cur) }
    }

    /// Çizgi yönünü yatay/dikey/45° ya da perspektif kaçış noktalarına yasla
    static func snapDirection(from a: CGPoint, to b: CGPoint, grid: GridSettings) -> CGPoint {
        let len = dist(a, b)
        guard len > 4 else { return b }
        var dirs: [CGFloat] = stride(from: 0, to: 360, by: 45).map { CGFloat($0) * .pi / 180 }
        if grid.kind == .isometric { dirs += [30, 150, 210, 330].map { CGFloat($0) * .pi / 180 } }
        if grid.kind.isPerspective {
            for v in grid.vps.prefix(grid.kind.vpCount) {
                let ang = atan2(v.cg.y - a.y, v.cg.x - a.x)
                dirs += [ang, ang + .pi]
            }
        }
        let cur = atan2(b.y - a.y, b.x - a.x)
        var best: CGFloat?, bd = CGFloat(4.5 * .pi / 180)
        for d in dirs {
            var diff = abs(cur - d).truncatingRemainder(dividingBy: 2 * .pi)
            if diff > .pi { diff = 2 * .pi - diff }
            if diff < bd { bd = diff; best = d }
        }
        guard let d = best else { return b }
        let proj = (b.x - a.x) * cos(d) + (b.y - a.y) * sin(d)
        return CGPoint(x: a.x + proj * cos(d), y: a.y + proj * sin(d))
    }
}
