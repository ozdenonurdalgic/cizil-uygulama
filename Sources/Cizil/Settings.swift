import Foundation

/// Uygulama geneli ayarlar ve araç başına ayar hafızası (UserDefaults).
final class Settings {
    private let d = UserDefaults.standard
    var onChange: (() -> Void)?

    init() {
        // Kayıtlı paletler varsa yeni hazır paletleri bir kez ekle
        if !d.bool(forKey: "builtinPalettes1"), let saved: [Palette] = get("palettes"), !saved.isEmpty {
            let names = Set(saved.map(\.name))
            set(saved + Palette.builtIn.filter { !names.contains($0.name) }, "palettes")
        }
        d.set(true, forKey: "builtinPalettes1")
        d.register(defaults: ["gain": 1.0, "velocityWidth": true, "pressure": true, "recognize": true,
                              "activeTool": ToolKind.pen.rawValue, "guide": GuideKind.none.rawValue])
    }

    private func get<T: Codable>(_ key: String) -> T? { d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func set<T: Codable>(_ v: T, _ key: String) { d.set(try? JSONEncoder().encode(v), forKey: key) }

    /// Parmak mesafesi çarpanı. 1.0 = trackpad'de 1 cm → ekranda 1 cm.
    var gain: Double { get { d.double(forKey: "gain") } set { d.set(newValue, forKey: "gain"); onChange?() } }
    var velocityWidth: Bool { get { d.bool(forKey: "velocityWidth") } set { d.set(newValue, forKey: "velocityWidth"); onChange?() } }
    var pressure: Bool { get { d.bool(forKey: "pressure") } set { d.set(newValue, forKey: "pressure"); onChange?() } }
    /// Option basılıyken iki parmağın ortası kalem ucu olur
    var twoFinger: Bool { get { d.bool(forKey: "twoFinger") } set { d.set(newValue, forKey: "twoFinger"); onChange?() } }
    var recognize: Bool { get { d.bool(forKey: "recognize") } set { d.set(newValue, forKey: "recognize"); onChange?() } }
    var snap: Bool { get { d.bool(forKey: "snap") } set { d.set(newValue, forKey: "snap"); onChange?() } }
    var measure: Bool { get { d.bool(forKey: "measure") } set { d.set(newValue, forKey: "measure"); onChange?() } }
    var autoLayer: Bool { get { d.bool(forKey: "autoLayer") } set { d.set(newValue, forKey: "autoLayer"); onChange?() } }
    var guide: GuideKind {
        get { GuideKind(rawValue: d.string(forKey: "guide") ?? "") ?? .none }
        set { d.set(newValue.rawValue, forKey: "guide"); onChange?() }
    }
    var activeTool: ToolKind {
        get { ToolKind(rawValue: d.string(forKey: "activeTool") ?? "") ?? .pen }
        set {
            d.set(newValue.rawValue, forKey: "activeTool")
            if newValue.usesColor { d.set(newValue.rawValue, forKey: "colorTool") }
            onChange?()
        }
    }
    /// Renk panelinin düzenlediği araç: etkin araç renk kullanıyorsa o, değilse son kullanılan çizim aracı
    var colorTool: ToolKind {
        if activeTool.usesColor { return activeTool }
        return ToolKind(rawValue: d.string(forKey: "colorTool") ?? "") ?? .pen
    }

    var hiddenTools: Set<ToolKind> {
        get { Set(get("hiddenTools") ?? [ToolKind]()) }
        set { set(Array(newValue), "hiddenTools"); onChange?() }
    }

    func tool(_ k: ToolKind) -> ToolSettings { get("tool." + k.rawValue) ?? k.defaults }
    func setTool(_ k: ToolKind, _ t: ToolSettings) { set(t, "tool." + k.rawValue); onChange?() }
    var current: ToolSettings {
        get { tool(activeTool) }
        set { setTool(activeTool, newValue) }
    }

    var presets: [Preset] {
        get { get("presets") ?? [] }
        set { set(newValue, "presets"); onChange?() }
    }

    var recentColors: [RGBA] {
        get { get("recentColors") ?? [] }
        set { set(Array(newValue.prefix(10)), "recentColors") }
    }
    func noteColorUsed(_ c: RGBA) {
        var r = recentColors.filter { $0 != c }
        r.insert(c, at: 0)
        recentColors = r
    }

    var palettes: [Palette] {
        get {
            if let p: [Palette] = get("palettes"), !p.isEmpty { return p }
            let favs: [RGBA] = get("favoriteColors") ?? [RGBA.ink, RGBA(r: 0.85, g: 0.2, b: 0.2, a: 1), RGBA(r: 0.12, g: 0.32, b: 0.62, a: 1),
                                                          RGBA(r: 0.15, g: 0.55, b: 0.3, a: 1), RGBA(r: 0.98, g: 0.78, b: 0.18, a: 1)]
            return [Palette(name: "Favoriler", colors: favs),
                    Palette(name: "Gri tonlar", colors: (0...8).map { i in let v = Double(i) / 8; return RGBA(r: v, g: v, b: v, a: 1) })]
                + Palette.builtIn
        }
        set { set(newValue, "palettes"); onChange?() }
    }
    var activePalette: Int {
        get { min(d.integer(forKey: "activePalette"), max(palettes.count - 1, 0)) }
        set { d.set(newValue, forKey: "activePalette"); onChange?() }
    }
}
