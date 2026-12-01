import AppKit

// MARK: - Araçlar

enum ToolKind: String, Codable, CaseIterable {
    case pen, pencil, marker, brush, airbrush, eraser, strokeEraser, select, nudge, slice, eyedropper

    var isDrawing: Bool { [.pen, .pencil, .marker, .brush, .airbrush, .eraser].contains(self) }
    var usesColor: Bool { isDrawing && self != .eraser }
    var showsRing: Bool { isDrawing || self == .strokeEraser || self == .nudge }

    var title: String {
        switch self {
        case .pen: return "Kalem"
        case .pencil: return "Kurşun Kalem"
        case .marker: return "Keçeli Kalem"
        case .brush: return "Fırça"
        case .airbrush: return "Hava Fırçası"
        case .eraser: return "Silgi"
        case .strokeEraser: return "Vuruş Silgisi"
        case .select: return "Seç"
        case .nudge: return "Dürt"
        case .slice: return "Dilimle"
        case .eyedropper: return "Damlalık"
        }
    }
    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .marker: return "highlighter"
        case .brush: return "paintbrush.pointed.fill"
        case .airbrush: return "aqi.medium"
        case .eraser: return "eraser.fill"
        case .strokeEraser: return "eraser.line.dashed"
        case .select: return "lasso"
        case .nudge: return "hand.point.up.left"
        case .slice: return "scissors"
        case .eyedropper: return "eyedropper"
        }
    }
    var shortcut: String {
        switch self {
        case .pen: return "1"; case .pencil: return "2"; case .marker: return "3"
        case .brush: return "4"; case .airbrush: return "5"; case .eraser: return "e"
        case .strokeEraser: return "x"; case .select: return "v"; case .nudge: return "n"
        case .slice: return "k"; case .eyedropper: return "i"
        }
    }
    var defaults: ToolSettings {
        switch self {
        case .pen: return ToolSettings(size: 2.5, opacity: 1, smoothing: 0.35, color: .ink)
        case .pencil: return ToolSettings(size: 2.5, opacity: 0.85, smoothing: 0.25, color: RGBA(r: 0.25, g: 0.25, b: 0.27, a: 1))
        case .marker: return ToolSettings(size: 14, opacity: 0.55, smoothing: 0.4, color: RGBA(r: 0.98, g: 0.78, b: 0.18, a: 1))
        case .brush: return ToolSettings(size: 10, opacity: 1, smoothing: 0.45, color: RGBA(r: 0.12, g: 0.32, b: 0.62, a: 1))
        case .airbrush: return ToolSettings(size: 30, opacity: 0.35, smoothing: 0.5, color: RGBA(r: 0.85, g: 0.3, b: 0.3, a: 1))
        case .eraser: return ToolSettings(size: 20, opacity: 1, smoothing: 0.2, color: .ink)
        case .strokeEraser: return ToolSettings(size: 12, opacity: 1, smoothing: 0, color: .ink)
        case .nudge: return ToolSettings(size: 60, opacity: 1, smoothing: 0.2, color: .ink)
        case .select, .slice, .eyedropper: return ToolSettings(size: 10, opacity: 1, smoothing: 0, color: .ink)
        }
    }
    var sizeRange: ClosedRange<Double> {
        switch self {
        case .pen, .pencil: return 0.5...20
        case .marker, .brush: return 2...80
        case .airbrush: return 5...200
        case .eraser: return 4...200
        case .strokeEraser: return 4...100
        case .nudge: return 10...300
        case .select, .slice, .eyedropper: return 1...100
        }
    }
}

enum GuideKind: String, Codable, CaseIterable {
    case none, line, arc, circle, ellipse, rect, curve, polyline
    /// Kılavuz çubuğunda gösterilenler (polyline: Ctrl ile ızgaraya çizilen kırık çizgi)
    static var guides: [GuideKind] { allCases.filter { $0 != .polyline } }
    var title: String {
        switch self {
        case .none: return "Serbest"
        case .line: return "Düz çizgi"
        case .arc: return "Yay"
        case .circle: return "Daire"
        case .ellipse: return "Elips"
        case .rect: return "Dikdörtgen"
        case .curve: return "Eğri"
        case .polyline: return "Izgara çizgisi"
        }
    }
}

// MARK: - Renk ve ayarlar

struct RGBA: Codable, Equatable {
    var r, g, b, a: Double
    static let ink = RGBA(r: 0.1, g: 0.1, b: 0.12, a: 1)
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    init(r: Double, g: Double, b: Double, a: Double) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(_ c: NSColor) {
        let s = c.usingColorSpace(.sRGB) ?? .black
        r = s.redComponent; g = s.greenComponent; b = s.blueComponent; a = s.alphaComponent
    }
    var hex: String { String(format: "#%02X%02X%02X", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5)) }
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 255) / 255, g: Double((v >> 8) & 255) / 255, b: Double(v & 255) / 255, a: 1)
    }
    func close(to o: RGBA) -> Bool { abs(r - o.r) + abs(g - o.g) + abs(b - o.b) < 0.03 }
}

struct ToolSettings: Codable, Equatable {
    var size: Double
    var opacity: Double
    var smoothing: Double
    var color: RGBA
}

struct Preset: Codable, Equatable {
    var name: String
    var tool: ToolKind
    var settings: ToolSettings
}

struct Palette: Codable, Equatable {
    var name: String
    var colors: [RGBA]

    /// Hazır paletler
    static let builtIn: [Palette] = [
        Palette(name: "Temel", hex: "1A1A1A FFFFFF D62828 F77F00 FCBF49 2A9D8F 2B7A0B 1D4ED8 7B2CBF E85D9E 7F4F24 8D99AE"),
        Palette(name: "Pastel", hex: "FFADAD FFD6A5 FDFFB6 CAFFBF 9BF6FF A0C4FF BDB2FF FFC6FF F1E3D3 D8E2DC"),
        Palette(name: "Toprak", hex: "3D2B1F 6F4E37 8B5A2B A0522D C19A6B D2B48C E3C9A8 7A6A53 5C5346 B5651D"),
        Palette(name: "Okyanus", hex: "03045E 023E8A 0077B6 0096C7 00B4D8 48CAE4 90E0EF ADE8F4 CAF0F8 2EC4B6"),
        Palette(name: "Orman", hex: "1B4332 2D6A4F 40916C 52B788 74C69D 95D5B2 B7E4C7 606C38 283618 DDA15E"),
        Palette(name: "Gün batımı", hex: "2B193D 5C2A5C 9A3B6B D9486B F2665A F78C4B FBB13C FDD85D FFE8A3 FF9E80"),
        Palette(name: "Sonbahar", hex: "6A040F 9D0208 D00000 DC2F02 E85D04 F48C06 FAA307 BC6C25 8C5A3C 4A3426"),
        Palette(name: "Kış", hex: "0B1D2E 1B3A57 3E6A8A 7FA7C9 B8D4E8 E3EEF6 F7FBFF A9A9B8 6C6F7F 2F3140"),
        Palette(name: "İznik çini", hex: "1F3A93 2E5EAA 1C9AA8 40B4A6 2E8B57 C0392B E74C3C F5F0E1 FFFFFF 1A1A1A"),
        Palette(name: "Hat ve mürekkep", hex: "0D0D0D 1F2A44 2C3E50 5B3A29 704214 8E6C3A C9A227 D4AF37 F3E9D2 FAF6EC"),
        Palette(name: "Ten tonları", hex: "FFE0BD FFCD94 EAC086 E0AC69 C68642 A0703F 8D5524 6B4226 4A2C17 F1C27D"),
        Palette(name: "Sıcak gri", hex: "F5F3F0 E5E1DC D3CDC6 BFB8AF A8A097 8E867D 746C64 5A534C 403A35 26221F"),
        Palette(name: "Soğuk gri", hex: "F4F6F8 E2E7EC CDD4DB B5BEC8 9AA5B1 7F8A96 66717C 4C5661 343C45 1D232A"),
        Palette(name: "Neon", hex: "FF00A8 FF3864 FF6B00 FFE600 B6FF00 00FF85 00F0FF 2D7FFF 8A2BFF 111111"),
        Palette(name: "Vintage", hex: "264653 2A9D8F E9C46A F4A261 E76F51 8E7DBE A8DADC 457B9D 1D3557 F1FAEE"),
        Palette(name: "Çiçek bahçesi", hex: "6D213C 946846 BAAB68 E3C16F FAFF70 C1666B D4A5A5 FFB4A2 E5989B B5838D"),
    ]

    init(name: String, colors: [RGBA]) { self.name = name; self.colors = colors }
    init(name: String, hex: String) {
        self.name = name
        colors = hex.split(separator: " ").compactMap { RGBA(hex: String($0)) }
    }
}

// MARK: - Vuruş

struct StrokePoint {
    var x: Double, y: Double
    var w: Double          // kalınlık çarpanı (hız / basınç / uç inceltmesi)
    var cg: CGPoint { CGPoint(x: x, y: y) }
    init(x: Double, y: Double, w: Double) { self.x = x; self.y = y; self.w = w }
    init(_ p: CGPoint, w: Double = 1) { x = p.x; y = p.y; self.w = w }
}

/// Bir vuruş. Belgeye girdikten sonra değiştirilmez; düzenlemeler yeni kopya üretir (geri alma için).
final class Stroke: Codable {
    var id = UUID()
    var tool: ToolKind
    var color: RGBA
    var width: Double       // kanvas biriminde
    var opacity: Double
    var points: [StrokePoint] = []
    var seed: UInt32 = UInt32.random(in: 0...UInt32.max)
    var shape: GuideKind = .none

    private var _bounds: CGRect?

    init(tool: ToolKind, color: RGBA, width: Double, opacity: Double) {
        self.tool = tool; self.color = color; self.width = width; self.opacity = opacity
    }

    func copy(newID: Bool = false) -> Stroke {
        let s = Stroke(tool: tool, color: color, width: width, opacity: opacity)
        s.id = newID ? UUID() : id
        s.points = points; s.seed = seed; s.shape = shape
        return s
    }

    var isStraight: Bool { shape == .line || shape == .rect || shape == .polyline }

    var bounds: CGRect {
        if let b = _bounds { return b }
        guard let f = points.first else { return .null }
        var minX = f.x, maxX = f.x, minY = f.y, maxY = f.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let maxW = points.reduce(1.0) { max($0, $1.w) }
        let pad = width * maxW * (tool == .airbrush ? 2.5 : 0.75) + 2
        let b = CGRect(x: minX - pad, y: minY - pad, width: maxX - minX + 2 * pad, height: maxY - minY + 2 * pad)
        _bounds = b
        return b
    }
    func invalidateBounds() { _bounds = nil }

    // Noktalar dosyada düz dizi olarak tutulur: [x, y, w, x, y, w, …]
    enum CodingKeys: String, CodingKey { case id, tool, color, width, opacity, points, seed, shape }
    private struct OldPoint: Codable { var x: Double, y: Double, w: Double }

    required init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        tool = try c.decode(ToolKind.self, forKey: .tool)
        color = try c.decode(RGBA.self, forKey: .color)
        width = try c.decode(Double.self, forKey: .width)
        opacity = try c.decode(Double.self, forKey: .opacity)
        seed = try c.decodeIfPresent(UInt32.self, forKey: .seed) ?? 1
        shape = try c.decodeIfPresent(GuideKind.self, forKey: .shape) ?? .none
        if let flat = try? c.decode([Double].self, forKey: .points) {
            points = stride(from: 0, to: flat.count - 2, by: 3).map { StrokePoint(x: flat[$0], y: flat[$0 + 1], w: flat[$0 + 2]) }
        } else {
            points = try c.decode([OldPoint].self, forKey: .points).map { StrokePoint(x: $0.x, y: $0.y, w: $0.w) }
        }
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(tool, forKey: .tool); try c.encode(color, forKey: .color)
        try c.encode(width, forKey: .width); try c.encode(opacity, forKey: .opacity); try c.encode(seed, forKey: .seed)
        try c.encode(shape, forKey: .shape)
        var flat: [Double] = []
        flat.reserveCapacity(points.count * 3)
        for p in points {
            flat.append((p.x * 100).rounded() / 100); flat.append((p.y * 100).rounded() / 100); flat.append((p.w * 1000).rounded() / 1000)
        }
        try c.encode(flat, forKey: .points)
    }
}

// MARK: - Görsel (referans resim)

struct AffineCodable: Codable {
    var a, b, c, d, tx, ty: Double
    init(_ t: CGAffineTransform) { a = t.a; b = t.b; c = t.c; d = t.d; tx = t.tx; ty = t.ty }
    var t: CGAffineTransform { CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty) }
}

/// İçe aktarılan görsel: birim kareyi kanvasa taşıyan dönüşümle saklanır
final class ImageItem: Codable {
    var id = UUID()
    var data: Data
    var transform: AffineCodable
    var opacity: Double = 1
    private var _image: CGImage?

    enum CodingKeys: String, CodingKey { case id, data, transform, opacity }

    init(data: Data, rect: CGRect) {
        self.data = data
        transform = AffineCodable(CGAffineTransform(a: rect.width, b: 0, c: 0, d: rect.height, tx: rect.minX, ty: rect.minY))
    }
    func copy(newID: Bool = false) -> ImageItem {
        let i = ImageItem(data: data, rect: .zero)
        i.transform = transform; i.opacity = opacity; i._image = _image
        i.id = newID ? UUID() : id
        return i
    }
    var image: CGImage? {
        if let i = _image { return i }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        _image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        return _image
    }
    var bounds: CGRect { CGRect(x: 0, y: 0, width: 1, height: 1).applying(transform.t) }
    func contains(_ p: CGPoint) -> Bool {
        let u = p.applying(transform.t.inverted())
        return u.x >= 0 && u.x <= 1 && u.y >= 0 && u.y <= 1
    }
}

// MARK: - Katman ve belge durumu

struct Layer: Codable {
    var id = UUID()
    var name: String
    var visible = true
    var locked = false
    var opacity: Double = 1
    var strokes: [Stroke] = []
    var images: [ImageItem] = []
    init(name: String) { self.name = name }
}

struct DocState: Codable {
    var layers: [Layer] = [Layer(name: "Katman 1")]
    var active = 0

    var activeLayer: Layer { layers[min(active, layers.count - 1)] }

    func layerIndex(ofItem id: UUID) -> Int? {
        layers.firstIndex { l in l.strokes.contains { $0.id == id } || l.images.contains { $0.id == id } }
    }
    var allStrokes: [Stroke] { layers.flatMap(\.strokes) }
    var contentBounds: CGRect {
        layers.filter(\.visible).reduce(CGRect.null) { r, l in
            l.images.reduce(l.strokes.reduce(r) { $0.union($1.bounds) }) { $0.union($1.bounds) }
        }
    }
}

enum GridKind: String, Codable, CaseIterable {
    case none, dots, squares, isometric, persp1, persp2, persp3
    var title: String {
        switch self {
        case .none: return "Düz"
        case .dots: return "Nokta ızgara"
        case .squares: return "Kare ızgara"
        case .isometric: return "İzometrik"
        case .persp1: return "Perspektif (1 nokta)"
        case .persp2: return "Perspektif (2 nokta)"
        case .persp3: return "Perspektif (3 nokta)"
        }
    }
    var isPerspective: Bool { self == .persp1 || self == .persp2 || self == .persp3 }
    var vpCount: Int { self == .persp1 ? 1 : self == .persp2 ? 2 : self == .persp3 ? 3 : 0 }
}

struct CodablePoint: Codable { var x: Double, y: Double; var cg: CGPoint { CGPoint(x: x, y: y) } }

struct GridSettings: Codable {
    var kind: GridKind = .none
    var spacing: Double = 24
    var color = RGBA(r: 0.55, g: 0.62, b: 0.75, a: 0.45)
    var vps: [CodablePoint] = [CodablePoint(x: 0, y: 0), CodablePoint(x: -600, y: 0), CodablePoint(x: 600, y: 0)]
}

enum LengthUnit: String, Codable, CaseIterable { case mm, cm, m }

/// Ölçek: 1 kanvas noktası = 1/72 inç; ölçek 1:N ile gerçek uzunluğa çevrilir
struct MeasureSettings: Codable {
    var scaleN: Double = 1
    var unit: LengthUnit = .cm
    func format(_ canvasLength: Double) -> String {
        let mm = canvasLength * 25.4 / 72 * scaleN
        switch unit {
        case .mm: return String(format: "%.0f mm", mm)
        case .cm: return String(format: "%.1f cm", mm / 10)
        case .m: return String(format: "%.2f m", mm / 1000)
        }
    }
}

struct DocumentFile: Codable {
    var version = 2
    var name: String
    var created: Date
    var modified: Date
    var state: DocState
    var grid: GridSettings
    var measure: MeasureSettings
    var viewX: Double = 0, viewY: Double = 0, viewZoom: Double = 1
}

// MARK: - Belge: geçmiş (sınırsız geri al) + dosya

final class Document {
    let url: URL
    var name: String
    let created: Date
    private(set) var history: [DocState]
    private(set) var index: Int
    var grid: GridSettings { didSet { changed(contentChanged: false) } }
    var measure: MeasureSettings { didSet { changed(contentChanged: false) } }
    var view: (origin: CGPoint, zoom: CGFloat) = (.zero, 1)
    var onChange: (() -> Void)?

    var state: DocState { history[index] }
    var canUndo: Bool { index > 0 }
    var canRedo: Bool { index < history.count - 1 }

    init(url: URL, name: String) {
        self.url = url; self.name = name; created = Date()
        history = [DocState()]; index = 0
        grid = GridSettings(); measure = MeasureSettings()
    }

    init(url: URL) throws {
        let data = try Data(contentsOf: url)
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let f = try dec.decode(DocumentFile.self, from: data)
        self.url = url; name = f.name; created = f.created
        history = [f.state]; index = 0
        grid = f.grid; measure = f.measure
        view = (CGPoint(x: f.viewX, y: f.viewY), CGFloat(f.viewZoom))
    }

    /// Yeni bir durum üretir ve geçmişe ekler
    func mutate(_ f: (inout DocState) -> Void) {
        var s = state
        f(&s)
        s.active = min(max(s.active, 0), s.layers.count - 1)
        history.removeSubrange((index + 1)...)
        history.append(s)
        index += 1
        changed(contentChanged: true)
    }
    /// Geçmişe girmeden değiştirir (ör. etkin katman seçimi)
    func setActiveLayer(_ i: Int) {
        history[index].active = min(max(i, 0), state.layers.count - 1)
        changed(contentChanged: false)
    }

    func undo() { if canUndo { index -= 1; changed(contentChanged: true) } }
    func redo() { if canRedo { index += 1; changed(contentChanged: true) } }
    func jump(to i: Int) {
        let n = min(max(i, 0), history.count - 1)
        if n != index { index = n; changed(contentChanged: true) }
    }
    var historyCount: Int { history.count }
    var historyIndex: Int { index }

    private var saveWork: DispatchWorkItem?
    var onSaved: (() -> Void)?
    private func changed(contentChanged: Bool) {
        onChange?()
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: w)
    }
    func scheduleSave() { changed(contentChanged: false) }

    func encoded() -> Data? {
        let f = DocumentFile(name: name, created: created, modified: Date(), state: state, grid: grid, measure: measure,
                             viewX: view.origin.x, viewY: view.origin.y, viewZoom: Double(view.zoom))
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        return try? enc.encode(f)
    }

    func save() {
        saveWork?.cancel()
        if let d = encoded() { try? d.write(to: url, options: .atomic) }
        onSaved?()
    }
}
