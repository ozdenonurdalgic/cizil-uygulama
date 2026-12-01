import AppKit
import UniformTypeIdentifiers

/// Belgeler: ~/Library/Application Support/Cizil/Belgeler/<kimlik>.cizil (+ aynı adlı .png küçük resim)
enum DocumentStore {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cizil/Belgeler", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    struct Entry { let url: URL; let name: String; let modified: Date }
    private struct Meta: Codable { var name: String; var modified: Date }

    static func thumbURL(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("png") }

    static func list() -> [Entry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "cizil" }.compactMap { u in
            guard let d = try? Data(contentsOf: u), let m = try? dec.decode(Meta.self, from: d) else { return nil }
            return Entry(url: u, name: m.name, modified: m.modified)
        }.sorted { $0.modified > $1.modified }
    }

    static func newURL() -> URL { dir.appendingPathComponent(UUID().uuidString).appendingPathExtension("cizil") }

    static func create() -> Document {
        let n = list().count + 1
        let d = Document(url: newURL(), name: "Çizim \(n)")
        d.save()
        return d
    }

    static func delete(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        try? FileManager.default.removeItem(at: thumbURL(url))
    }

    /// Dışarıdaki bir .cizil dosyasını (ya da kopyasını) galeriye alır
    static func importCopy(of src: URL, rename: ((String) -> String)? = nil) -> URL? {
        guard let d = try? Document(url: src) else { return nil }
        let dst = newURL()
        let copy = Document(url: dst, name: rename?(d.name) ?? d.name)
        copy.grid = d.grid; copy.measure = d.measure; copy.view = d.view
        copy.mutate { $0 = d.state }
        copy.save()
        if let t = try? Data(contentsOf: thumbURL(src)) { try? t.write(to: thumbURL(dst)) }
        return dst
    }

    /// Önceki sürümün tek dosyasını (cizim.json) bir belgeye dönüştürür
    static func migrateOld() {
        let old = dir.deletingLastPathComponent().appendingPathComponent("cizim.json")
        guard let data = try? Data(contentsOf: old) else { return }
        if let strokes = try? JSONDecoder().decode([Stroke].self, from: data), !strokes.isEmpty {
            let d = Document(url: newURL(), name: "İlk çizim")
            d.mutate { $0.layers[0].strokes = strokes }
            d.save()
            if let t = Renderer.thumbnail(d) { try? t.write(to: thumbURL(d.url)) }
        }
        try? FileManager.default.moveItem(at: old, to: old.appendingPathExtension("tasindi"))
    }
}

/// Açılıştaki belge galerisi: son çizimler küçük resimleriyle
final class GalleryView: NSView {
    var onOpen: ((URL) -> Void)?
    var onNew: (() -> Void)?
    var onChanged: (() -> Void)?
    private let grid = FlippedView()
    private let scroll = NSScrollView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.93, green: 0.925, blue: 0.91, alpha: 1).cgColor

        let title = label("Çizimler", size: 26, weight: .bold)
        let newButton = NSButton(title: "  Yeni çizim", image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!, target: self, action: #selector(newDoc))
        newButton.bezelStyle = .rounded
        newButton.controlSize = .large
        newButton.keyEquivalent = "\r"
        let openButton = NSButton(title: "Dosyadan aç…", target: self, action: #selector(openFile))
        openButton.bezelStyle = .rounded
        openButton.controlSize = .large
        let head = hstack([title, NSView(), openButton, newButton], spacing: 10)
        head.translatesAutoresizingMaskIntoConstraints = false
        addSubview(head)

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = grid
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            head.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 48),
            head.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -48),
            head.topAnchor.constraint(equalTo: topAnchor, constant: 48),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 36),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -36),
            scroll.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 24),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    @objc private func newDoc() { onNew?() }
    @objc private func openFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "cizil") ?? .json]
        guard p.runModal() == .OK, let u = p.url, let dst = DocumentStore.importCopy(of: u) else { return }
        onOpen?(dst)
    }

    private var entries: [DocumentStore.Entry] = []
    private var lastWidth: CGFloat = 0

    func reload() {
        entries = DocumentStore.list()
        layoutCards()
    }

    override func layout() {
        super.layout()
        if abs(scroll.contentSize.width - lastWidth) > 1 { layoutCards() }
    }

    private func layoutCards() {
        lastWidth = scroll.contentSize.width
        grid.subviews.forEach { $0.removeFromSuperview() }
        let width = max(scroll.contentSize.width, 300)
        let cw: CGFloat = 230, ch: CGFloat = 210, gap: CGFloat = 20
        let cols = max(1, Int((width + gap) / (cw + gap)))
        for (i, e) in entries.enumerated() {
            let card = GalleryCard(entry: e)
            card.onOpen = { [weak self] in self?.onOpen?(e.url) }
            card.onDelete = { [weak self] in
                let a = NSAlert()
                a.messageText = "“\(e.name)” silinsin mi?"
                a.informativeText = "Çizim Çöp Sepeti'ne taşınır."
                a.addButton(withTitle: "Sil"); a.addButton(withTitle: "Vazgeç")
                guard a.runModal() == .alertFirstButtonReturn else { return }
                DocumentStore.delete(e.url); self?.reload(); self?.onChanged?()
            }
            card.onDuplicate = { [weak self] in
                _ = DocumentStore.importCopy(of: e.url) { $0 + " kopya" }; self?.reload()
            }
            card.onRename = { [weak self] in
                guard let n = ask("Çizimin adı", default: e.name), !n.isEmpty, let d = try? Document(url: e.url) else { return }
                d.name = n; d.save(); self?.reload(); self?.onChanged?()
            }
            card.frame = NSRect(x: 12 + CGFloat(i % cols) * (cw + gap), y: 12 + CGFloat(i / cols) * (ch + gap), width: cw, height: ch)
            grid.addSubview(card)
        }
        let rows = (entries.count + cols - 1) / cols
        grid.frame = NSRect(x: 0, y: 0, width: width, height: max(CGFloat(rows) * (ch + gap) + 24, scroll.contentSize.height))
        if entries.isEmpty {
            let l = label("Henüz çizim yok. “Yeni çizim” ile başla.", size: 14, color: Theme.subtext)
            l.translatesAutoresizingMaskIntoConstraints = true
            l.sizeToFit()
            l.frame.origin = CGPoint(x: 14, y: 20)
            grid.addSubview(l)
        }
    }
}

final class GalleryCard: NSView {
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onRename: (() -> Void)?

    init(entry: DocumentStore.Entry) {
        super.init(frame: .zero)
        wantsLayer = true
        let img = NSImageView()
        img.image = NSImage(contentsOf: DocumentStore.thumbURL(entry.url))
        img.imageScaling = .scaleProportionallyUpOrDown
        img.wantsLayer = true
        img.layer?.backgroundColor = Renderer.paper
        img.layer?.cornerRadius = 12
        img.layer?.masksToBounds = true
        img.layer?.borderWidth = 0.5
        img.layer?.borderColor = NSColor(white: 0, alpha: 0.12).cgColor
        let name = label(entry.name, size: 13, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateStyle = .medium; f.timeStyle = .short
        let date = label(f.string(from: entry.modified), size: 11, color: Theme.subtext)
        for v in [img, name, date] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            img.leadingAnchor.constraint(equalTo: leadingAnchor), img.trailingAnchor.constraint(equalTo: trailingAnchor),
            img.topAnchor.constraint(equalTo: topAnchor), img.heightAnchor.constraint(equalToConstant: 160),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            name.topAnchor.constraint(equalTo: img.bottomAnchor, constant: 8),
            date.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), date.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 2),
        ])
        toolTip = "Tıkla: aç · Sağ tık: diğer seçenekler"
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) { onOpen?() }
    override func rightMouseDown(with event: NSEvent) {
        let m = NSMenu()
        for (t, s) in [("Aç", #selector(open)), ("Yeniden adlandır…", #selector(rename)), ("Çoğalt", #selector(dup)), ("Sil…", #selector(del))] {
            let it = NSMenuItem(title: t, action: s, keyEquivalent: ""); it.target = self; m.addItem(it)
        }
        NSMenu.popUpContextMenu(m, with: event, for: self)
    }
    @objc private func open() { onOpen?() }
    @objc private func rename() { onRename?() }
    @objc private func dup() { onDuplicate?() }
    @objc private func del() { onDelete?() }
}
