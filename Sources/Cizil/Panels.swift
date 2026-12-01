import AppKit

// MARK: - Ortak görünüm

enum Theme {
    static let panelFill = NSColor(white: 1, alpha: 0.95)
    static let panelBorder = NSColor(white: 0, alpha: 0.08)
    static let text = NSColor(white: 0.15, alpha: 1)
    static let subtext = NSColor(white: 0.45, alpha: 1)
    static let track = NSColor(white: 0.9, alpha: 1)
    static let accent = NSColor(srgbRed: 0.16, green: 0.45, blue: 0.95, alpha: 1)
}

/// Gölgeli, yuvarlak köşeli, yüzen panel
class FloatingPanel: NSView {
    init(radius: CGFloat = 14) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Theme.panelFill.cgColor
        layer?.cornerRadius = radius
        layer?.borderWidth = 0.5
        layer?.borderColor = Theme.panelBorder.cgColor
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.12
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    func fill(with v: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.left),
            v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.right),
            v.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            v.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom),
        ])
    }
}

/// Sade simge düğmesi (SF Symbols). `isOn` ile aç/kapa görünümü.
final class IconButton: NSButton {
    var onClick: (() -> Void)?
    var isOn = false { didSet { updateLook() } }
    init(_ symbol: String, tip: String, size: CGFloat = 32) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        image = symbol == "cizil.arc" ? IconButton.arcIcon : NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
            ?? NSImage(systemSymbolName: "questionmark", accessibilityDescription: tip)
        imagePosition = .imageOnly
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 8
        toolTip = tip
        target = self
        action = #selector(clicked)
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
        updateLook()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func clicked() { onClick?() }
    /// Yay simgesi (sistemde uygun simge yok)
    static let arcIcon: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
            let p = NSBezierPath()
            p.appendArc(withCenter: NSPoint(x: 9, y: 3), radius: 11, startAngle: 150, endAngle: 30, clockwise: true)
            p.lineWidth = 1.6
            p.lineCapStyle = .round
            NSColor.black.setStroke()
            p.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }()
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.3 } }
    private func updateLook() {
        contentTintColor = isOn ? Theme.accent : Theme.text
        layer?.backgroundColor = isOn ? Theme.accent.withAlphaComponent(0.12).cgColor : NSColor.clear.cgColor
    }
}

func label(_ s: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = Theme.text) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.translatesAutoresizingMaskIntoConstraints = false
    return l
}

func separator(vertical: Bool) -> NSBox {
    let b = NSBox(); b.boxType = .separator
    b.translatesAutoresizingMaskIntoConstraints = false
    if vertical { b.heightAnchor.constraint(equalToConstant: 18).isActive = true }
    return b
}

func hstack(_ v: [NSView], spacing: CGFloat = 4) -> NSStackView {
    let s = NSStackView(views: v); s.orientation = .horizontal; s.spacing = spacing; s.alignment = .centerY
    return s
}

// MARK: - Sol araç rafı (düzenlenebilir: sağ tık)

final class ToolDock: FloatingPanel {
    private let settings: Settings
    private var slots: [ToolKind: ToolSlot] = [:]
    private let colorDot = ColorDot()
    private let stack = NSStackView()
    var onTogglePanel: (() -> Void)?

    init(settings: Settings) {
        self.settings = settings
        super.init(radius: 16)
        stack.orientation = .vertical
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 5, bottom: 8, right: 5)
        for k in ToolKind.allCases {
            let s = ToolSlot(kind: k)
            s.onClick = { [weak self] in self?.select(k) }
            slots[k] = s
            stack.addArrangedSubview(s)
            if k == .strokeEraser {
                let sep = separator(vertical: false)
                sep.widthAnchor.constraint(equalToConstant: 30).isActive = true
                stack.addArrangedSubview(sep)
            }
        }
        let sep = separator(vertical: false)
        sep.widthAnchor.constraint(equalToConstant: 30).isActive = true
        stack.addArrangedSubview(sep)
        colorDot.onClick = { [weak self] in self?.onTogglePanel?() }
        colorDot.toolTip = "Renk ve araç ayarları (⌘T)"
        stack.addArrangedSubview(colorDot)
        fill(with: stack)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func select(_ k: ToolKind) {
        if settings.activeTool == k { onTogglePanel?() } else { settings.activeTool = k }
    }

    override func rightMouseDown(with event: NSEvent) {
        let m = NSMenu(title: "Araç çubuğu")
        let head = NSMenuItem(title: "Araç çubuğunda göster", action: nil, keyEquivalent: ""); head.isEnabled = false
        m.addItem(head)
        for k in ToolKind.allCases {
            let it = NSMenuItem(title: k.title, action: #selector(toggleTool(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = k.rawValue
            it.state = settings.hiddenTools.contains(k) ? .off : .on
            m.addItem(it)
        }
        NSMenu.popUpContextMenu(m, with: event, for: self)
    }

    @objc private func toggleTool(_ it: NSMenuItem) {
        guard let raw = it.representedObject as? String, let k = ToolKind(rawValue: raw) else { return }
        var h = settings.hiddenTools
        if h.contains(k) { h.remove(k) } else if h.count < ToolKind.allCases.count - 1 { h.insert(k) }
        settings.hiddenTools = h
    }

    func refresh() {
        let hidden = settings.hiddenTools
        for (k, s) in slots {
            s.isHidden = hidden.contains(k)
            s.isActive = k == settings.activeTool
            s.settings = settings.tool(k)
        }
        colorDot.color = settings.tool(settings.colorTool).color
    }
}

/// Raftaki tek araç: simge (rengiyle boyanmış) ve altında boyut noktası
final class ToolSlot: NSView {
    let kind: ToolKind
    var onClick: (() -> Void)?
    var isActive = false { didSet { needsDisplay = true } }
    var settings: ToolSettings? { didSet { needsDisplay = true } }

    init(kind: ToolKind) {
        self.kind = kind
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 44).isActive = true
        heightAnchor.constraint(equalToConstant: kind.isDrawing ? 46 : 38).isActive = true
        toolTip = "\(kind.title)  (\(kind.shortcut.uppercased()))"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { superview?.superview?.rightMouseDown(with: event) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds.insetBy(dx: 2, dy: 1)
        if isActive {
            Theme.accent.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: b, xRadius: 10, yRadius: 10).fill()
        }
        let tint: NSColor = kind.usesColor ? (settings?.color.ns ?? Theme.text) : (isActive ? Theme.accent : Theme.text)
        let lift: CGFloat = kind.isDrawing ? 5 : 0
        if let img = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)?
            .withSymbolConfiguration(.init(pointSize: kind.isDrawing ? 18 : 15, weight: isActive ? .semibold : .regular)) {
            let tinted = NSImage(size: img.size, flipped: false) { r in
                img.draw(in: r)
                tint.set()
                r.fill(using: .sourceAtop)
                return true
            }
            let s = tinted.size
            tinted.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2 + lift, width: s.width, height: s.height))
        }
        if kind.isDrawing, let ts = settings {
            let r = kind.sizeRange
            let f = (log(ts.size) - log(r.lowerBound)) / (log(r.upperBound) - log(r.lowerBound))
            let d = 2 + 7 * CGFloat(f)
            tint.withAlphaComponent(kind == .eraser ? 0.5 : max(0.25, ts.opacity)).setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.midX - d / 2, y: 8 - d / 2, width: d, height: d)).fill()
        }
    }
}

final class ColorDot: NSView {
    var color = RGBA.ink { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    var diameter: CGFloat
    init(diameter: CGFloat = 26) {
        self.diameter = diameter
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: diameter + 6).isActive = true
        heightAnchor.constraint(equalToConstant: diameter + 6).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func draw(_ dirtyRect: NSRect) {
        let r = NSRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        color.ns.setFill()
        NSBezierPath(ovalIn: r).fill()
        NSColor(white: 0, alpha: 0.15).setStroke()
        let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)); p.lineWidth = 1; p.stroke()
    }
}

// MARK: - Araç ayar paneli

final class ToolPanel: FloatingPanel, NSTextFieldDelegate {
    private let settings: Settings
    private let title = label("", size: 13, weight: .semibold)
    private let presetButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let sizePill = PillSlider(title: "Boyut")
    private let opacityPill = PillSlider(title: "Opaklık")
    private let smoothPill = PillSlider(title: "Yumuşatma")
    private let colorTitle = label("Renk", size: 11, color: Theme.subtext)
    private let mode = NSSegmentedControl(labels: ["Tekerlek", "RGB"], trackingMode: .selectOne, target: nil, action: nil)
    private let wheel = ColorWheel()
    private let brightness = PillSlider(title: "Parlaklık")
    private let rPill = PillSlider(title: "R"), gPill = PillSlider(title: "G"), bPill = PillSlider(title: "B")
    private let hexField = NSTextField()
    private let current = ColorDot(diameter: 22)
    private let paletteButton = NSPopUpButton(frame: .zero, pullsDown: false)
    private let favRow = SwatchRow()
    private let recentRow = SwatchRow()
    private var colorViews: [NSView] = []
    private var updating = false
    private var stack: NSStackView!

    init(settings: Settings) {
        self.settings = settings
        super.init(radius: 16)

        presetButton.isBordered = false
        presetButton.controlSize = .small
        presetButton.toolTip = "Ön ayarlar"
        (presetButton.cell as? NSPopUpButtonCell)?.arrowPosition = .arrowAtBottom

        sizePill.onChange = { [weak self] f in
            guard let self else { return }
            let r = self.settings.activeTool.sizeRange
            var t = self.settings.current
            t.size = exp(log(r.lowerBound) + Double(f) * (log(r.upperBound) - log(r.lowerBound)))
            self.settings.current = t
        }
        opacityPill.onChange = { [weak self] f in
            guard let self else { return }
            var t = self.settings.current; t.opacity = max(0.03, Double(f)); self.settings.current = t
        }
        smoothPill.onChange = { [weak self] f in
            guard let self else { return }
            var t = self.settings.current; t.smoothing = Double(f); self.settings.current = t
        }
        mode.selectedSegment = UserDefaults.standard.integer(forKey: "colorMode")
        mode.target = self
        mode.action = #selector(modeChanged)
        mode.controlSize = .small
        wheel.onChange = { [weak self] in self?.colorFromWheel() }
        brightness.onChange = { [weak self] f in self?.wheel.brightness = f; self?.colorFromWheel() }
        for p in [rPill, gPill, bPill] { p.onChange = { [weak self] _ in self?.colorFromRGB() } }
        rPill.tint = .systemRed; gPill.tint = .systemGreen; bPill.tint = .systemBlue

        hexField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        hexField.isBordered = false
        hexField.drawsBackground = true
        hexField.backgroundColor = Theme.track
        hexField.focusRingType = .none
        hexField.delegate = self
        hexField.translatesAutoresizingMaskIntoConstraints = false
        hexField.widthAnchor.constraint(equalToConstant: 78).isActive = true

        paletteButton.controlSize = .small
        paletteButton.target = self
        paletteButton.action = #selector(paletteChosen)
        favRow.wraps = true
        favRow.onPick = { [weak self] c in self?.apply(c) }
        favRow.onRemove = { [weak self] c in
            guard let self else { return }
            var ps = self.settings.palettes
            ps[self.settings.activePalette].colors.removeAll { $0 == c }
            self.settings.palettes = ps
        }
        recentRow.onPick = { [weak self] c in self?.apply(c) }
        let addFav = IconButton("plus.circle", tip: "Rengi bu palete ekle", size: 24)
        addFav.onClick = { [weak self] in
            guard let self else { return }
            let c = self.settings.tool(self.settings.colorTool).color
            var ps = self.settings.palettes
            let i = self.settings.activePalette
            if !ps[i].colors.contains(c) { ps[i].colors.append(c) }
            self.settings.palettes = ps
        }

        let headRow = hstack([title, NSView(), presetButton])
        let hexRow = hstack([current, hexField, NSView()], spacing: 8)
        let palRow = hstack([paletteButton, NSView(), addFav])
        let recentLabel = label("Son kullanılanlar", size: 11, color: Theme.subtext)

        stack = NSStackView(views: [headRow, sizePill, opacityPill, smoothPill, colorTitle, mode, wheel, brightness, rPill, gPill, bPill,
                                    hexRow, palRow, favRow, recentLabel, recentRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.setCustomSpacing(12, after: smoothPill)
        stack.setCustomSpacing(10, after: hexRow)
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)
        fill(with: stack)
        colorViews = [colorTitle, mode, wheel, brightness, rPill, gPill, bPill, hexRow, palRow, favRow, recentLabel, recentRow]
        for v in [headRow, sizePill, opacityPill, smoothPill, mode, brightness, rPill, gPill, bPill, hexRow, palRow, favRow, recentRow] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        }
        wheel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        wheel.heightAnchor.constraint(equalTo: wheel.widthAnchor).isActive = true
        widthAnchor.constraint(equalToConstant: 236).isActive = true
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var colorTool: ToolKind { settings.colorTool }
    private func setColor(_ c: RGBA) {
        var t = settings.tool(colorTool); t.color = c; settings.setTool(colorTool, t)
    }

    @objc private func modeChanged() {
        UserDefaults.standard.set(mode.selectedSegment, forKey: "colorMode")
        refresh()
    }

    private func colorFromWheel() {
        guard !updating else { return }
        setColor(RGBA(NSColor(hue: wheel.hue, saturation: wheel.saturation, brightness: wheel.brightness, alpha: 1)))
    }
    private func colorFromRGB() {
        guard !updating else { return }
        setColor(RGBA(r: Double(rPill.value), g: Double(gPill.value), b: Double(bPill.value), a: 1))
    }

    private func apply(_ c: RGBA) { setColor(c); syncWheel(to: c) }

    private func syncWheel(to c: RGBA) {
        let ns = c.ns.usingColorSpace(.sRGB)!
        updating = true
        if ns.saturationComponent > 0.001 && ns.brightnessComponent > 0.001 { wheel.hue = ns.hueComponent }
        if ns.brightnessComponent > 0.001 { wheel.saturation = ns.saturationComponent }
        wheel.brightness = ns.brightnessComponent
        brightness.value = ns.brightnessComponent
        updating = false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let c = RGBA(hex: hexField.stringValue) { apply(c) } else { refresh() }
        window?.makeFirstResponder(nil)
    }

    // Ön ayarlar
    private func rebuildPresets() {
        presetButton.removeAllItems()
        presetButton.addItem(withTitle: "Ön ayarlar")
        let ps = settings.presets
        for (i, p) in ps.enumerated() {
            let it = NSMenuItem(title: p.name, action: #selector(applyPreset(_:)), keyEquivalent: "")
            it.target = self; it.tag = i
            it.image = NSImage(systemSymbolName: p.tool.symbol, accessibilityDescription: nil)
            presetButton.menu?.addItem(it)
        }
        if !ps.isEmpty { presetButton.menu?.addItem(.separator()) }
        let save = NSMenuItem(title: "Geçerli ayarı ön ayar olarak kaydet…", action: #selector(savePreset), keyEquivalent: "")
        save.target = self
        presetButton.menu?.addItem(save)
        if !ps.isEmpty {
            let del = NSMenuItem(title: "Ön ayar sil", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (i, p) in ps.enumerated() {
                let it = NSMenuItem(title: p.name, action: #selector(deletePreset(_:)), keyEquivalent: ""); it.target = self; it.tag = i
                sub.addItem(it)
            }
            del.submenu = sub
            presetButton.menu?.addItem(del)
        }
    }
    @objc private func applyPreset(_ it: NSMenuItem) {
        let ps = settings.presets
        guard ps.indices.contains(it.tag) else { return }
        let p = ps[it.tag]
        settings.setTool(p.tool, p.settings)
        settings.activeTool = p.tool
    }
    @objc private func savePreset() {
        let k = settings.activeTool
        let name = ask("Ön ayar adı", default: "\(k.title) \(String(format: "%.1f", settings.current.size))") ?? ""
        guard !name.isEmpty else { return }
        settings.presets = settings.presets + [Preset(name: name, tool: k, settings: settings.current)]
    }
    @objc private func deletePreset(_ it: NSMenuItem) {
        var ps = settings.presets
        guard ps.indices.contains(it.tag) else { return }
        ps.remove(at: it.tag)
        settings.presets = ps
    }

    // Paletler
    private func rebuildPalettes() {
        paletteButton.removeAllItems()
        let ps = settings.palettes
        for p in ps { paletteButton.addItem(withTitle: p.name) }
        paletteButton.menu?.addItem(.separator())
        paletteButton.addItem(withTitle: "Yeni palet…")
        paletteButton.addItem(withTitle: "Paleti yeniden adlandır…")
        if ps.count > 1 { paletteButton.addItem(withTitle: "Bu paleti sil") }
        paletteButton.selectItem(at: settings.activePalette)
    }
    @objc private func paletteChosen() {
        let i = paletteButton.indexOfSelectedItem
        let ps = settings.palettes
        if i < ps.count { settings.activePalette = i; return }
        let t = paletteButton.titleOfSelectedItem ?? ""
        if t.hasPrefix("Yeni") {
            if let n = ask("Palet adı", default: "Palet \(ps.count + 1)"), !n.isEmpty {
                settings.palettes = ps + [Palette(name: n, colors: [])]
                settings.activePalette = ps.count
            }
        } else if t.hasPrefix("Paleti yeniden") {
            var p2 = ps
            if let n = ask("Palet adı", default: ps[settings.activePalette].name), !n.isEmpty {
                p2[settings.activePalette].name = n; settings.palettes = p2
            }
        } else if t.hasPrefix("Bu paleti sil") {
            var p2 = ps
            p2.remove(at: settings.activePalette)
            settings.palettes = p2
            settings.activePalette = 0
        }
        refresh()
    }

    func refresh() {
        let k = settings.activeTool
        let t = settings.current
        title.stringValue = k.title
        let r = k.sizeRange
        sizePill.title = k == .nudge ? "Etki alanı" : "Boyut"
        sizePill.value = CGFloat((log(t.size) - log(r.lowerBound)) / (log(r.upperBound) - log(r.lowerBound)))
        sizePill.valueText = t.size < 10 ? String(format: "%.1f", t.size) : String(format: "%.0f", t.size)
        opacityPill.value = CGFloat(t.opacity)
        opacityPill.valueText = "%\(Int(t.opacity * 100 + 0.5))"
        smoothPill.value = CGFloat(t.smoothing)
        smoothPill.valueText = "%\(Int(t.smoothing * 100 + 0.5))"

        sizePill.isHidden = !(k.isDrawing || k == .strokeEraser || k == .nudge)
        opacityPill.isHidden = !k.usesColor
        smoothPill.isHidden = !k.isDrawing

        let showColor = k != .eraser && k != .strokeEraser && k != .nudge
        let rgb = mode.selectedSegment == 1
        for v in colorViews { v.isHidden = !showColor }
        if showColor {
            wheel.isHidden = rgb; brightness.isHidden = rgb
            rPill.isHidden = !rgb; gPill.isHidden = !rgb; bPill.isHidden = !rgb
        }
        colorTitle.stringValue = k.usesColor ? "Renk" : "Renk (\(settings.colorTool.title))"

        let c = settings.tool(colorTool).color
        current.color = c
        if hexField.currentEditor() == nil { hexField.stringValue = c.hex }
        if !wheel.isDragging && !brightness.isDragging { syncWheel(to: c) }
        brightness.valueText = "%\(Int(wheel.brightness * 100 + 0.5))"
        brightness.tint = NSColor(hue: wheel.hue, saturation: wheel.saturation, brightness: 1, alpha: 1)
        if !rPill.isDragging && !gPill.isDragging && !bPill.isDragging {
            rPill.value = CGFloat(c.r); gPill.value = CGFloat(c.g); bPill.value = CGFloat(c.b)
        }
        rPill.valueText = "\(Int(c.r * 255 + 0.5))"; gPill.valueText = "\(Int(c.g * 255 + 0.5))"; bPill.valueText = "\(Int(c.b * 255 + 0.5))"
        recentRow.colors = settings.recentColors
        favRow.colors = settings.palettes[settings.activePalette].colors
        rebuildPresets()
        rebuildPalettes()
    }
}

/// Basit metin sorma penceresi
func ask(_ message: String, default value: String) -> String? {
    let a = NSAlert()
    a.messageText = message
    let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    f.stringValue = value
    a.accessoryView = f
    a.addButton(withTitle: "Tamam")
    a.addButton(withTitle: "Vazgeç")
    a.window.initialFirstResponder = f
    return a.runModal() == .alertFirstButtonReturn ? f.stringValue.trimmingCharacters(in: .whitespaces) : nil
}

/// "Hap" kaydırıcı: üzerinde sürükleyerek değiştirilir
final class PillSlider: NSView {
    var title: String { didSet { needsDisplay = true } }
    var value: CGFloat = 0.5 { didSet { needsDisplay = true } }
    var valueText = "" { didSet { needsDisplay = true } }
    var tint: NSColor = Theme.accent { didSet { needsDisplay = true } }
    var onChange: ((CGFloat) -> Void)?
    private(set) var isDragging = false

    init(title: String, height: CGFloat = 28) {
        self.title = title
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { isDragging = true; update(event) }
    override func mouseDragged(with event: NSEvent) { update(event) }
    override func mouseUp(with event: NSEvent) { isDragging = false; update(event) }
    private func update(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        value = min(max(p.x / bounds.width, 0), 1)
        onChange?(value)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let bg = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        Theme.track.setFill(); bg.fill()
        NSGraphicsContext.saveGraphicsState()
        bg.addClip()
        tint.withAlphaComponent(0.28).setFill()
        NSRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height).fill()
        NSGraphicsContext.restoreGraphicsState()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: Theme.text]
        let t = NSAttributedString(string: title, attributes: attrs)
        t.draw(at: CGPoint(x: 12, y: (bounds.height - t.size().height) / 2))
        let v = NSAttributedString(string: valueText, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular), .foregroundColor: Theme.subtext])
        v.draw(at: CGPoint(x: bounds.width - v.size().width - 12, y: (bounds.height - v.size().height) / 2))
    }
}

/// HSB renk tekerleği: açı = ton, yarıçap = doygunluk
final class ColorWheel: NSView {
    var hue: CGFloat = 0 { didSet { needsDisplay = true } }
    var saturation: CGFloat = 0 { didSet { needsDisplay = true } }
    var brightness: CGFloat = 1 { didSet { if oldValue != brightness { cache = nil; needsDisplay = true } } }
    var onChange: (() -> Void)?
    private(set) var isDragging = false
    private var cache: CGImage?

    init() { super.init(frame: .zero); translatesAutoresizingMaskIntoConstraints = false }
    required init?(coder: NSCoder) { fatalError() }

    private var radius: CGFloat { min(bounds.width, bounds.height) / 2 - 4 }
    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    override func mouseDown(with event: NSEvent) { isDragging = true; pick(event) }
    override func mouseDragged(with event: NSEvent) { pick(event) }
    override func mouseUp(with event: NSEvent) { pick(event); isDragging = false }
    private func pick(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let dx = p.x - center.x, dy = p.y - center.y
        var a = atan2(dy, dx) / (2 * .pi); if a < 0 { a += 1 }
        hue = a
        saturation = min(hypot(dx, dy) / radius, 1)
        onChange?()
    }

    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); cache = nil }

    private func makeImage() -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2
        let n = Int(radius * 2 * scale)
        guard n > 0 else { return nil }
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let c = CGFloat(n) / 2
        for y in 0..<n {
            for x in 0..<n {
                let dx = CGFloat(x) + 0.5 - c, dy = c - (CGFloat(y) + 0.5)
                let d = hypot(dx, dy) / c
                guard d <= 1.0 else { continue }
                var a = atan2(dy, dx) / (2 * .pi); if a < 0 { a += 1 }
                let col = NSColor(hue: a, saturation: d, brightness: brightness, alpha: 1).usingColorSpace(.sRGB)!
                let edge = min(1, (1 - d) * c)
                let i = (y * n + x) * 4
                px[i] = UInt8(col.redComponent * 255 * edge); px[i + 1] = UInt8(col.greenComponent * 255 * edge)
                px[i + 2] = UInt8(col.blueComponent * 255 * edge); px[i + 3] = UInt8(255 * edge)
            }
        }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return ctx?.makeImage()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if cache == nil { cache = makeImage() }
        let r = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        if let img = cache { ctx.draw(img, in: r) }
        let a = hue * 2 * .pi
        let p = CGPoint(x: center.x + cos(a) * saturation * radius, y: center.y + sin(a) * saturation * radius)
        let k = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)
        NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1).setFill()
        NSBezierPath(ovalIn: k).fill()
        NSColor.white.setStroke()
        let ring = NSBezierPath(ovalIn: k); ring.lineWidth = 3; ring.stroke()
        NSColor(white: 0, alpha: 0.25).setStroke()
        let ring2 = NSBezierPath(ovalIn: k.insetBy(dx: -1.5, dy: -1.5)); ring2.lineWidth = 1; ring2.stroke()
    }
}

/// Renk örnekleri satırı (tıkla = seç, sağ tık = kaldır)
final class SwatchRow: NSView {
    var colors: [RGBA] = [] { didSet { updateHeight(); needsDisplay = true } }
    var onPick: ((RGBA) -> Void)?
    var onRemove: ((RGBA) -> Void)?
    private let d: CGFloat = 18, gap: CGFloat = 4
    private var height: NSLayoutConstraint!
    /// true: sığmayan renkler alt satıra geçer
    var wraps = false { didSet { updateHeight() } }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        height = heightAnchor.constraint(equalToConstant: 20)
        height.isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    private var perRow: Int { max(1, Int((bounds.width + gap) / (d + gap))) }
    private func updateHeight() {
        let rows = wraps && !colors.isEmpty ? (colors.count + perRow - 1) / perRow : 1
        let h = CGFloat(rows) * (d + gap) - gap + 2
        if abs(height.constant - h) > 0.5 { height.constant = h }
    }
    override func layout() { super.layout(); updateHeight() }

    private func rect(_ i: Int) -> NSRect {
        let col = wraps ? i % perRow : i, row = wraps ? i / perRow : 0
        return NSRect(x: CGFloat(col) * (d + gap) + 1, y: CGFloat(row) * (d + gap) + 1, width: d, height: d)
    }
    private func index(at p: CGPoint) -> Int? {
        colors.indices.first { rect($0).insetBy(dx: -gap / 2, dy: -gap / 2).contains(p) }
    }
    override func mouseDown(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { onPick?(colors[i]) }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { onRemove?(colors[i]) }
    }
    override func draw(_ dirtyRect: NSRect) {
        if colors.isEmpty {
            let t = NSAttributedString(string: "—", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: Theme.subtext])
            t.draw(at: CGPoint(x: 2, y: 2)); return
        }
        for (i, c) in colors.enumerated() {
            let r = rect(i)
            guard r.maxX <= bounds.width + 0.5 else { break }
            c.ns.setFill(); NSBezierPath(ovalIn: r).fill()
            NSColor(white: 0, alpha: 0.12).setStroke(); NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
    }
}

// MARK: - Üst çubuklar

/// Sol üst: galeri, geri al / yinele, geçmiş
final class HistoryBar: FloatingPanel {
    let gallery = IconButton("square.grid.2x2", tip: "Galeri (⇧⌘G)")
    let undo = IconButton("arrow.uturn.backward", tip: "Geri al (⌘Z · iki parmakla dokun)")
    let redo = IconButton("arrow.uturn.forward", tip: "Yinele (⇧⌘Z · üç parmakla dokun)")
    let history = IconButton("clock.arrow.circlepath", tip: "Geçmişte gezin")
    let title = label("", size: 12, weight: .medium, color: Theme.subtext)
    init() {
        super.init(radius: 12)
        fill(with: hstack([gallery, title, separator(vertical: true), undo, redo, history], spacing: 2),
             insets: NSEdgeInsets(top: 3, left: 6, bottom: 3, right: 6))
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Sağ üst: bilgi + eylemler
final class HUDBar: FloatingPanel {
    let info = label("", size: 12, weight: .medium, color: Theme.subtext)
    let precision = IconButton("ruler", tip: "Izgara ve ölçek")
    let layers = IconButton("square.3.layers.3d", tip: "Katmanlar (⌘L)")
    let importImage = IconButton("photo.badge.plus", tip: "Görsel içe aktar (⌘I)")
    let export = IconButton("square.and.arrow.up", tip: "Dışa aktar")
    let fit = IconButton("viewfinder", tip: "Tümünü sığdır (⌘9) · %100 için ⌘0")
    let prefs = IconButton("slider.horizontal.3", tip: "Trackpad ayarları")
    init() {
        super.init(radius: 12)
        let s = hstack([info, separator(vertical: true), fit, precision, layers, importImage, export, prefs], spacing: 2)
        s.setCustomSpacing(10, after: info)
        fill(with: s, insets: NSEdgeInsets(top: 3, left: 14, bottom: 3, right: 6))
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Alt orta: şekil kılavuzları ve hassasiyet anahtarları
final class PrecisionBar: FloatingPanel {
    private let settings: Settings
    private var guideButtons: [GuideKind: IconButton] = [:]
    private let recognize = IconButton("wand.and.stars", tip: "Canlı şekil tanıma: çizip bir an bekle")
    private let snap = IconButton("scope", tip: "Yapışma: ızgaraya ve vuruş uçlarına")
    private let measure = IconButton("ruler.fill", tip: "Ölçü: uzunlukları göster")

    init(settings: Settings) {
        self.settings = settings
        super.init(radius: 12)
        let symbols: [GuideKind: String] = [.none: "scribble", .line: "line.diagonal", .arc: "cizil.arc", .circle: "circle",
                                            .ellipse: "oval", .rect: "rectangle", .curve: "point.topleft.down.to.point.bottomright.curvepath"]
        var views: [NSView] = []
        for g in GuideKind.guides {
            let b = IconButton(symbols[g]!, tip: "Kılavuz: \(g.title)", size: 30)
            b.onClick = { [weak self] in self?.settings.guide = g }
            guideButtons[g] = b
            views.append(b)
        }
        views.append(separator(vertical: true))
        recognize.onClick = { [weak self] in self?.settings.recognize.toggle() }
        snap.onClick = { [weak self] in self?.settings.snap.toggle() }
        measure.onClick = { [weak self] in self?.settings.measure.toggle() }
        views += [recognize, snap, measure]
        fill(with: hstack(views, spacing: 2), insets: NSEdgeInsets(top: 3, left: 6, bottom: 3, right: 6))
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        for (g, b) in guideButtons { b.isOn = settings.guide == g }
        recognize.isOn = settings.recognize
        snap.isOn = settings.snap
        measure.isOn = settings.measure
    }
}

/// Seçim varken üstte çıkan düzenleme çubuğu
final class SelectionBar: FloatingPanel {
    let count = label("", size: 12, weight: .medium, color: Theme.subtext)
    let duplicate = IconButton("plus.square.on.square", tip: "Çoğalt (⌘D)")
    let flipH = IconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", tip: "Yatay aynala")
    let flipV = IconButton("arrow.up.and.down.righttriangle.up.righttriangle.down", tip: "Dikey aynala")
    let rotate = IconButton("rotate.right", tip: "90° döndür")
    let applyColor = IconButton("paintpalette", tip: "Geçerli rengi uygula")
    let applyTool = IconButton("paintbrush", tip: "Geçerli aracı uygula (araç, renk, kalınlık, opaklık)")
    let extract = IconButton("square.3.layers.3d.top.filled", tip: "Yeni katmana taşı")
    let delete = IconButton("trash", tip: "Sil (⌫)")
    let done = IconButton("xmark", tip: "Seçimi bırak (Esc)")
    init() {
        super.init(radius: 12)
        fill(with: hstack([count, separator(vertical: true), duplicate, flipH, flipV, rotate, applyColor, applyTool, extract, delete,
                           separator(vertical: true), done], spacing: 2),
             insets: NSEdgeInsets(top: 3, left: 12, bottom: 3, right: 6))
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Kısa bilgi
final class HintBar: FloatingPanel {
    let text = label("", size: 12, color: Theme.subtext)
    init() {
        super.init(radius: 12)
        fill(with: text, insets: NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14))
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Katmanlar paneli

final class LayersPanel: FloatingPanel {
    var doc: Document
    private let settings: Settings
    private let list = NSStackView()
    private let autoLayer = NSButton(checkboxWithTitle: "Her araç kendi katmanına", target: nil, action: nil)
    private let opacity = PillSlider(title: "Katman opaklığı", height: 24)

    init(doc: Document, settings: Settings) {
        self.doc = doc
        self.settings = settings
        super.init(radius: 16)
        list.orientation = .vertical
        list.spacing = 2
        list.alignment = .leading

        let add = IconButton("plus", tip: "Yeni katman", size: 26)
        add.onClick = { [weak self] in
            guard let self else { return }
            self.doc.mutate { st in
                st.layers.insert(Layer(name: "Katman \(st.layers.count + 1)"), at: st.active + 1)
                st.active += 1
            }
        }
        let del = IconButton("trash", tip: "Katmanı sil", size: 26)
        del.onClick = { [weak self] in
            guard let self, self.doc.state.layers.count > 1 else { NSSound.beep(); return }
            self.doc.mutate { st in st.layers.remove(at: st.active); st.active = max(0, st.active - 1) }
        }
        let up = IconButton("chevron.up", tip: "Yukarı taşı", size: 26)
        up.onClick = { [weak self] in
            guard let self else { return }
            let a = self.doc.state.active
            guard a < self.doc.state.layers.count - 1 else { return }
            self.doc.mutate { st in st.layers.swapAt(a, a + 1); st.active = a + 1 }
        }
        let down = IconButton("chevron.down", tip: "Aşağı taşı", size: 26)
        down.onClick = { [weak self] in
            guard let self else { return }
            let a = self.doc.state.active
            guard a > 0 else { return }
            self.doc.mutate { st in st.layers.swapAt(a, a - 1); st.active = a - 1 }
        }
        let merge = IconButton("arrow.down.to.line", tip: "Alttakiyle birleştir", size: 26)
        merge.onClick = { [weak self] in
            guard let self else { return }
            let a = self.doc.state.active
            guard a > 0 else { return }
            self.doc.mutate { st in
                let top = st.layers.remove(at: a)
                st.layers[a - 1].strokes += top.strokes
                st.layers[a - 1].images += top.images
                st.active = a - 1
            }
        }
        let dup = IconButton("plus.square.on.square", tip: "Katmanı çoğalt", size: 26)
        dup.onClick = { [weak self] in
            guard let self else { return }
            self.doc.mutate { st in
                var l = st.activeLayer
                l.id = UUID(); l.name += " kopya"
                l.strokes = l.strokes.map { $0.copy(newID: true) }
                l.images = l.images.map { $0.copy(newID: true) }
                st.layers.insert(l, at: st.active + 1); st.active += 1
            }
        }
        opacity.onChange = { [weak self] f in
            guard let self, !self.opacity.isDragging else { return }
            self.setOpacity(Double(f))
        }
        autoLayer.target = self
        autoLayer.action = #selector(autoChanged)
        autoLayer.controlSize = .small
        autoLayer.font = .systemFont(ofSize: 11)

        let header = hstack([label("Katmanlar", size: 13, weight: .semibold), NSView(), add, dup], spacing: 2)
        let footer = hstack([up, down, merge, NSView(), del], spacing: 2)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(list)
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = docView
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            list.topAnchor.constraint(equalTo: docView.topAnchor),
            list.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        let h = scroll.heightAnchor.constraint(equalTo: docView.heightAnchor); h.priority = .defaultHigh; h.isActive = true

        let s = NSStackView(views: [header, scroll, opacity, footer, autoLayer])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 8
        s.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        fill(with: s)
        for v in [header, scroll, opacity, footer] { v.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -24).isActive = true }
        widthAnchor.constraint(equalToConstant: 250).isActive = true
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func autoChanged() { settings.autoLayer = autoLayer.state == .on }

    private var opacityWork: DispatchWorkItem?
    private func setOpacity(_ v: Double) {
        let a = doc.state.active
        doc.mutate { st in st.layers[a].opacity = max(0.05, v) }
    }
    override func mouseUp(with event: NSEvent) {}

    func refresh() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let st = doc.state
        for i in stride(from: st.layers.count - 1, through: 0, by: -1) {
            let row = LayerRow(item: st.layers[i], active: i == st.active)
            row.onSelect = { [weak self] in self?.doc.setActiveLayer(i) }
            row.onToggleVisible = { [weak self] in self?.doc.mutate { $0.layers[i].visible.toggle() } }
            row.onToggleLock = { [weak self] in self?.doc.mutate { $0.layers[i].locked.toggle() } }
            row.onRename = { [weak self] in
                guard let self, let n = ask("Katman adı", default: st.layers[i].name), !n.isEmpty else { return }
                self.doc.mutate { $0.layers[i].name = n }
            }
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        opacity.value = CGFloat(st.activeLayer.opacity)
        opacity.valueText = "%\(Int(st.activeLayer.opacity * 100 + 0.5))"
        opacity.onChange = { [weak self] f in
            guard let self else { return }
            self.opacity.valueText = "%\(Int(f * 100 + 0.5))"
            self.opacityWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.setOpacity(Double(f)) }
            self.opacityWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
        }
        autoLayer.state = settings.autoLayer ? .on : .off
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

final class LayerRow: NSView {
    var onSelect: (() -> Void)?
    var onToggleVisible: (() -> Void)?
    var onToggleLock: (() -> Void)?
    var onRename: (() -> Void)?
    private let active: Bool

    init(item: Layer, active: Bool) {
        self.active = active
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 34).isActive = true
        let eye = IconButton(item.visible ? "eye" : "eye.slash", tip: item.visible ? "Gizle" : "Göster", size: 26)
        eye.onClick = { [weak self] in self?.onToggleVisible?() }
        let lock = IconButton(item.locked ? "lock.fill" : "lock.open", tip: item.locked ? "Kilidi aç" : "Kilitle", size: 26)
        lock.onClick = { [weak self] in self?.onToggleLock?() }
        lock.alphaValue = item.locked ? 1 : 0.45
        let name = label(item.name, size: 12, weight: active ? .semibold : .regular, color: item.visible ? Theme.text : Theme.subtext)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let n = item.strokes.count + item.images.count
        let cnt = label("\(n)", size: 11, color: Theme.subtext)
        let s = hstack([eye, name, NSView(), cnt, lock], spacing: 4)
        s.translatesAutoresizingMaskIntoConstraints = false
        addSubview(s)
        NSLayoutConstraint.activate([
            s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            s.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        wantsLayer = true
        layer?.cornerRadius = 8
        self.layer?.backgroundColor = active ? Theme.accent.withAlphaComponent(0.12).cgColor : NSColor.clear.cgColor
        toolTip = "Tıkla: etkin yap · Çift tıkla: yeniden adlandır"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onRename?() } else { onSelect?() }
    }
}

// MARK: - Açılır pencereler

final class PrefsController: NSViewController {
    private let settings: Settings
    private weak var canvas: CanvasView?
    private let gainLabel = label("", size: 12, color: Theme.subtext)
    private let sizeLabel = label("", size: 11, color: Theme.subtext)
    private var gainSlider: NSSlider!

    init(settings: Settings, canvas: CanvasView) {
        self.settings = settings; self.canvas = canvas
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        gainSlider = NSSlider(value: settings.gain, minValue: 0.5, maxValue: 3, target: self, action: #selector(gainChanged(_:)))
        gainSlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let one = NSButton(title: "Birebir (1.0×)", target: self, action: #selector(resetGain))
        one.controlSize = .small
        let vel = NSButton(checkboxWithTitle: "Hıza göre kalınlık (kalem ve kurşun kalem)", target: self, action: #selector(velChanged(_:)))
        vel.state = settings.velocityWidth ? .on : .off
        let pr = NSButton(checkboxWithTitle: "Basınç (Force Touch: çizerken trackpad'e bastır)", target: self, action: #selector(pressureChanged(_:)))
        pr.state = settings.pressure ? .on : .off
        let two = NSButton(checkboxWithTitle: "İki parmakla çiz (Option basılıyken iki parmağın ortası kalem ucu olur)", target: self, action: #selector(twoChanged(_:)))
        two.state = settings.twoFinger ? .on : .off
        let note = label("1.0× = trackpad'de 1 cm parmak hareketi ekranda 1 cm çizgi.\nKaydırma ve yakınlaştırma bunu etkilemez.", size: 11, color: Theme.subtext)
        note.maximumNumberOfLines = 3
        let s = NSStackView(views: [label("Trackpad", size: 13, weight: .semibold), label("Mesafe çarpanı", size: 12),
                                    hstack([gainSlider, gainLabel]), one, note, vel, pr, two, sizeLabel])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 8
        s.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        view = s
        update()
    }

    private func update() {
        gainLabel.stringValue = String(format: "%.2f×", settings.gain)
        if let c = canvas {
            let w = c.trackpadSize.width / 72 * 25.4, h = c.trackpadSize.height / 72 * 25.4
            sizeLabel.stringValue = c.trackpadMeasured ? String(format: "Ölçülen trackpad: %.0f × %.0f mm", w, h) : "Trackpad henüz ölçülmedi (parmağını koy)"
        }
    }
    @objc private func gainChanged(_ s: NSSlider) { settings.gain = (s.doubleValue * 20).rounded() / 20; update() }
    @objc private func resetGain() { settings.gain = 1; gainSlider.doubleValue = 1; update() }
    @objc private func velChanged(_ b: NSButton) { settings.velocityWidth = b.state == .on }
    @objc private func pressureChanged(_ b: NSButton) { settings.pressure = b.state == .on }
    @objc private func twoChanged(_ b: NSButton) { settings.twoFinger = b.state == .on }
}

/// Izgara türü, aralığı, rengi ve ölçü ölçeği
final class GridController: NSViewController {
    private let doc: Document
    private let spacingLabel = label("", size: 12, color: Theme.subtext)
    var onChange: (() -> Void)?

    init(doc: Document) { self.doc = doc; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let kind = NSPopUpButton()
        for k in GridKind.allCases { kind.addItem(withTitle: k.title) }
        kind.selectItem(at: GridKind.allCases.firstIndex(of: doc.grid.kind) ?? 0)
        kind.target = self; kind.action = #selector(kindChanged(_:))
        let spacing = NSSlider(value: doc.grid.spacing, minValue: 6, maxValue: 120, target: self, action: #selector(spacingChanged(_:)))
        spacing.widthAnchor.constraint(equalToConstant: 160).isActive = true
        let color = NSColorWell(style: .minimal)
        color.color = doc.grid.color.ns
        color.target = self; color.action = #selector(colorChanged(_:))
        color.widthAnchor.constraint(equalToConstant: 40).isActive = true

        let scale = NSTextField(string: String(format: "%g", doc.measure.scaleN))
        scale.widthAnchor.constraint(equalToConstant: 70).isActive = true
        scale.target = self; scale.action = #selector(scaleChanged(_:))
        let unit = NSPopUpButton()
        for u in LengthUnit.allCases { unit.addItem(withTitle: u.rawValue) }
        unit.selectItem(at: LengthUnit.allCases.firstIndex(of: doc.measure.unit) ?? 1)
        unit.target = self; unit.action = #selector(unitChanged(_:))

        let vpNote = label("Perspektifte kaçış noktalarını Seç aracıyla sürükleyebilirsin.", size: 11, color: Theme.subtext)
        let scaleNote = label("1:1 = kanvasta 1 cm, gerçekte 1 cm (%100 yakınlıkta).\nÖrn. 1:100 → kanvasta 1 cm = 1 m.", size: 11, color: Theme.subtext)
        scaleNote.maximumNumberOfLines = 3
        let s = NSStackView(views: [label("Arka plan", size: 13, weight: .semibold), kind,
                                    hstack([label("Aralık", size: 12), spacing, spacingLabel], spacing: 8),
                                    hstack([label("Renk", size: 12), color], spacing: 8), vpNote,
                                    separator(vertical: false),
                                    label("Ölçek", size: 13, weight: .semibold),
                                    hstack([label("1 :", size: 12), scale, unit], spacing: 6), scaleNote])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 8
        s.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        view = s
        spacingLabel.stringValue = String(format: "%.0f", doc.grid.spacing)
    }

    @objc private func kindChanged(_ p: NSPopUpButton) {
        doc.grid.kind = GridKind.allCases[p.indexOfSelectedItem]
        if doc.grid.kind.isPerspective, let c = centerHint {
            // Kaçış noktalarını görünen alana yerleştir
            let w: CGFloat = 500
            doc.grid.vps = [CodablePoint(x: c.x, y: c.y), CodablePoint(x: c.x - w, y: c.y), CodablePoint(x: c.x + w, y: c.y)]
            if doc.grid.kind == .persp2 { doc.grid.vps[0] = CodablePoint(x: c.x - w, y: c.y); doc.grid.vps[1] = CodablePoint(x: c.x + w, y: c.y) }
            if doc.grid.kind == .persp3 {
                doc.grid.vps = [CodablePoint(x: c.x - w, y: c.y + 100), CodablePoint(x: c.x + w, y: c.y + 100), CodablePoint(x: c.x, y: c.y - 700)]
            }
        }
        onChange?()
    }
    var centerHint: CGPoint?
    @objc private func spacingChanged(_ s: NSSlider) {
        doc.grid.spacing = s.doubleValue.rounded()
        spacingLabel.stringValue = String(format: "%.0f", doc.grid.spacing)
        onChange?()
    }
    @objc private func colorChanged(_ w: NSColorWell) { doc.grid.color = RGBA(w.color); onChange?() }
    @objc private func scaleChanged(_ f: NSTextField) {
        let v = Double(f.stringValue.replacingOccurrences(of: ",", with: ".")) ?? 1
        doc.measure.scaleN = max(0.0001, v)
        onChange?()
    }
    @objc private func unitChanged(_ p: NSPopUpButton) { doc.measure.unit = LengthUnit.allCases[p.indexOfSelectedItem]; onChange?() }
}

/// Geçmişte gezinme kaydırıcısı
final class HistoryController: NSViewController {
    private let doc: Document
    private let info = label("", size: 12, color: Theme.subtext)
    private var slider: NSSlider!
    init(doc: Document) { self.doc = doc; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        slider = NSSlider(value: Double(doc.historyIndex), minValue: 0, maxValue: Double(max(doc.historyCount - 1, 1)),
                          target: self, action: #selector(moved(_:)))
        slider.numberOfTickMarks = min(doc.historyCount, 60)
        slider.allowsTickMarkValuesOnly = doc.historyCount <= 60
        slider.widthAnchor.constraint(equalToConstant: 320).isActive = true
        let s = NSStackView(views: [label("Geçmiş", size: 13, weight: .semibold), slider, info])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 8
        s.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        view = s
        update()
    }
    @objc private func moved(_ s: NSSlider) { doc.jump(to: Int(s.doubleValue.rounded())); update() }
    private func update() { info.stringValue = "Adım \(doc.historyIndex) / \(doc.historyCount - 1) — kaydırarak ileri geri git" }
}
