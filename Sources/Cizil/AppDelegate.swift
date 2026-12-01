import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var window: NSWindow!
    let settings = Settings()
    var doc: Document!
    var canvas: CanvasView!
    var dock: ToolDock!
    var panel: ToolPanel!
    var history: HistoryBar!
    var hud: HUDBar!
    var precision: PrecisionBar!
    var selectionBar: SelectionBar!
    var hint: HintBar!
    var layers: LayersPanel!
    var gallery: GalleryView!
    var popover: NSPopover?
    private var transientHint: String?
    private var hintWork: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DocumentStore.migrateOld()
        if let last = DocumentStore.list().first, let d = try? Document(url: last.url) { doc = d } else { doc = DocumentStore.create() }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Çizil"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 900, height: 640)
        window.backgroundColor = NSColor(cgColor: Renderer.paper)

        let root = NSView()
        canvas = CanvasView(settings: settings, doc: doc)
        canvas.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(canvas)

        dock = ToolDock(settings: settings)
        panel = ToolPanel(settings: settings)
        history = HistoryBar()
        hud = HUDBar()
        precision = PrecisionBar(settings: settings)
        selectionBar = SelectionBar()
        hint = HintBar()
        layers = LayersPanel(doc: doc, settings: settings)
        gallery = GalleryView()
        [dock, panel, history, hud, precision, selectionBar, hint, layers, gallery].forEach { root.addSubview($0!) }

        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: root.topAnchor),
            canvas.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            gallery.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            gallery.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            gallery.topAnchor.constraint(equalTo: root.topAnchor),
            gallery.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            history.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 84),
            history.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            hud.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            hud.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            selectionBar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            selectionBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 56),

            dock.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            dock.centerYAnchor.constraint(equalTo: root.centerYAnchor, constant: 10),
            panel.leadingAnchor.constraint(equalTo: dock.trailingAnchor, constant: 10),
            panel.centerYAnchor.constraint(equalTo: root.centerYAnchor, constant: 10),
            layers.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            layers.topAnchor.constraint(equalTo: hud.bottomAnchor, constant: 10),

            precision.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            precision.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            hint.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            hint.bottomAnchor.constraint(equalTo: precision.topAnchor, constant: -10),
        ])
        window.contentView = root

        history.gallery.onClick = { [weak self] in self?.showGallery() }
        history.undo.onClick = { [weak self] in self?.undo() }
        history.redo.onClick = { [weak self] in self?.redo() }
        history.history.onClick = { [weak self] in self?.showHistory() }
        hud.fit.onClick = { [weak self] in self?.fitAll() }
        hud.precision.onClick = { [weak self] in self?.showGrid() }
        hud.layers.onClick = { [weak self] in self?.toggleLayers() }
        hud.importImage.onClick = { [weak self] in self?.importImage() }
        hud.export.onClick = { [weak self] in self?.showExportMenu() }
        hud.prefs.onClick = { [weak self] in self?.showPrefs() }
        dock.onTogglePanel = { [weak self] in self?.togglePanel() }
        selectionBar.duplicate.onClick = { [weak self] in self?.duplicate() }
        selectionBar.flipH.onClick = { [weak self] in self?.flipH() }
        selectionBar.flipV.onClick = { [weak self] in self?.flipV() }
        selectionBar.rotate.onClick = { [weak self] in self?.rotate90() }
        selectionBar.applyColor.onClick = { [weak self] in self?.applyColor() }
        selectionBar.applyTool.onClick = { [weak self] in self?.applyTool() }
        selectionBar.extract.onClick = { [weak self] in self?.extract() }
        selectionBar.delete.onClick = { [weak self] in self?.deleteSelection() }
        selectionBar.done.onClick = { [weak self] in self?.deselect() }
        gallery.onOpen = { [weak self] url in self?.open(url) }
        gallery.onNew = { [weak self] in self?.newDocument() }

        settings.onChange = { [weak self] in self?.refreshUI() }
        canvas.onStateChange = { [weak self] in self?.refreshUI() }
        canvas.onHint = { [weak self] t in self?.flash(t) }
        panel.isHidden = UserDefaults.standard.bool(forKey: "panelHidden")
        layers.isHidden = !UserDefaults.standard.bool(forKey: "layersShown")
        attach(doc)

        window.setFrameAutosaveName("CizilAnaPencere")
        if !window.setFrameUsingName("CizilAnaPencere") { window.center() }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)
        // Deneme seçenekleri: --test-export <klasör> tüm biçimleri yazar ve çıkar; -skipGallery YES galeriyi atlar
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--test-export"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: args[i + 1])
            if let img = Renderer.bitmap(doc, transparent: true, scale: 2) {
                try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("test.png"))
            }
            try? Renderer.pdf(doc)?.write(to: dir.appendingPathComponent("test.pdf"))
            try? Renderer.svg(doc)?.data(using: .utf8)?.write(to: dir.appendingPathComponent("test.svg"))
            try? Renderer.thumbnail(doc)?.write(to: dir.appendingPathComponent("thumb.png"))
            NSApp.terminate(nil)
            return
        }
        if UserDefaults.standard.bool(forKey: "skipGallery") { gallery.isHidden = true; refreshUI() } else { showGallery() }
    }

    // MARK: Belgeler

    private func attach(_ d: Document) {
        doc = d
        d.onChange = { [weak self] in
            self?.canvas.documentChanged()
            self?.refreshUI()
        }
        d.onSaved = { [weak d] in
            guard let d, let t = Renderer.thumbnail(d) else { return }
            try? t.write(to: DocumentStore.thumbURL(d.url))
        }
        canvas.setDocument(d)
        layers.doc = d
        if d.view.zoom == 1 && d.view.origin == .zero { DispatchQueue.main.async { self.canvas.resetView() } }
        refreshUI()
    }

    func open(_ url: URL) {
        doc.save()
        if url != doc.url {
            guard let d = try? Document(url: url) else { flash("Belge açılamadı"); return }
            attach(d)
        }
        gallery.isHidden = true
        window.makeFirstResponder(canvas)
        refreshUI()
    }

    @objc func newDocument() {
        doc.save()
        attach(DocumentStore.create())
        gallery.isHidden = true
        window.makeFirstResponder(canvas)
        canvas.resetView()
    }

    @objc func showGallery() {
        canvas.stopDrawingMode()
        doc.save()
        gallery.reload()
        gallery.isHidden = false
        refreshUI()
    }

    @objc func saveNow() { doc.save(); flash("Kaydedildi") }

    @objc func renameDocument() {
        guard let n = ask("Çizimin adı", default: doc.name), !n.isEmpty else { return }
        doc.name = n
        doc.save()
        refreshUI()
    }

    @objc func openFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "cizil") ?? .json]
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let u = p.url, let dst = DocumentStore.importCopy(of: u) else { return }
            self?.open(dst)
        }
    }

    // MARK: Arayüz

    func refreshUI() {
        guard canvas != nil else { return }
        dock.refresh()
        panel.refresh()
        precision.refresh()
        if !layers.isHidden { layers.refresh() }
        history.undo.isEnabled = doc.canUndo
        history.redo.isEnabled = doc.canRedo
        history.title.stringValue = doc.name
        hud.info.stringValue = "%\(Int(canvas.zoom * 100 + 0.5))"
        hud.layers.isOn = !layers.isHidden
        hud.precision.isOn = doc.grid.kind != .none
        let n = canvas.selection.count
        selectionBar.isHidden = n == 0 || !gallery.isHidden
        selectionBar.count.stringValue = "\(n) öğe seçili"
        let galleryOpen = !gallery.isHidden
        for v in [dock, panel, history, hud, precision, layers, hint] as [NSView] where v !== panel && v !== layers { v.alphaValue = galleryOpen ? 0 : 1 }
        panel.alphaValue = galleryOpen ? 0 : 1
        layers.alphaValue = galleryOpen ? 0 : 1

        if let t = transientHint {
            hint.text.stringValue = t; hint.isHidden = false
        } else if canvas.optionDown {
            hint.text.stringValue = "Parmağını kaldırınca vuruş biter · Ctrl de basılıysa ızgaraya çizer · Option'ı bırakınca imleç geri gelir"
            hint.isHidden = false
        } else if doc.state.layers.allSatisfy({ $0.strokes.isEmpty && $0.images.isEmpty }) {
            hint.text.stringValue = "İmleci çizeceğin yere getir · Option'ı basılı tut ve parmağını kaydır"
            hint.isHidden = false
        } else {
            hint.isHidden = true
        }
        canvas.needsDisplay = true
    }

    func flash(_ t: String) {
        transientHint = t
        refreshUI()
        hintWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.transientHint = nil; self?.refreshUI() }
        hintWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: w)
    }

    private func show(_ vc: NSViewController, from v: NSView) {
        if let p = popover, p.isShown { p.close(); if p.contentViewController?.className == vc.className { popover = nil; return } }
        let p = NSPopover()
        p.behavior = .transient
        p.contentViewController = vc
        p.show(relativeTo: v.bounds, of: v, preferredEdge: .maxY)
        popover = p
    }

    func showPrefs() { show(PrefsController(settings: settings, canvas: canvas), from: hud.prefs) }
    func showHistory() { show(HistoryController(doc: doc), from: history.history) }
    func showGrid() {
        let g = GridController(doc: doc)
        g.centerHint = canvas.toCanvas(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY))
        g.onChange = { [weak self] in self?.canvas.needsDisplay = true; self?.canvas.documentChanged(); self?.refreshUI() }
        show(g, from: hud.precision)
    }

    func showExportMenu() {
        let m = NSMenu()
        for (t, s) in [("PNG…", #selector(exportPNG)), ("JPG…", #selector(exportJPG)), ("PDF (vektör)…", #selector(exportPDF)),
                       ("SVG (vektör)…", #selector(exportSVG)), ("Çizil belgesi…", #selector(exportCizil))] {
            let it = NSMenuItem(title: t, action: s, keyEquivalent: ""); it.target = self; m.addItem(it)
        }
        m.popUp(positioning: nil, at: CGPoint(x: 0, y: -4), in: hud.export)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        canvas?.stopDrawingMode()
        CGAssociateMouseAndMouseCursorPosition(1)
        doc?.save()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let hasSel = !(canvas?.selection.isEmpty ?? true)
        switch menuItem.action {
        case #selector(undo): return doc.canUndo
        case #selector(redo): return doc.canRedo
        case #selector(duplicate), #selector(deleteSelection), #selector(flipH), #selector(flipV), #selector(rotate90),
             #selector(applyColor), #selector(applyTool), #selector(extract), #selector(deselect): return hasSel
        case #selector(togglePanel): menuItem.state = panel.isHidden ? .off : .on; return true
        case #selector(toggleLayers): menuItem.state = layers.isHidden ? .off : .on; return true
        default: return true
        }
    }

    // MARK: Eylemler

    @objc func undo() { doc.undo() }
    @objc func redo() { doc.redo() }
    @objc func clearCanvas() {
        doc.mutate { st in for i in st.layers.indices where !st.layers[i].locked { st.layers[i].strokes = []; st.layers[i].images = [] } }
    }
    @objc func resetView() { canvas.resetView() }
    @objc func fitAll() { canvas.fitAll() }
    @objc func zoomIn() { canvas.zoomBy(1.25, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
    @objc func zoomOut() { canvas.zoomBy(0.8, at: CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
    @objc func togglePanel() {
        panel.isHidden.toggle()
        UserDefaults.standard.set(panel.isHidden, forKey: "panelHidden")
    }
    @objc func toggleLayers() {
        layers.isHidden.toggle()
        UserDefaults.standard.set(!layers.isHidden, forKey: "layersShown")
        refreshUI()
    }
    @objc func selectAll() { if window.firstResponder is NSTextView { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) } else { canvas.selectAll() } }
    @objc func deselect() { canvas.deselect() }
    @objc func selectSameColor() { canvas.selectSame(.color) }
    @objc func selectSameTool() { canvas.selectSame(.tool) }
    @objc func selectSameLayer() { canvas.selectSame(.layer) }
    @objc func duplicate() { canvas.duplicateSelection() }
    @objc func deleteSelection() { canvas.deleteSelection() }
    @objc func flipH() { canvas.flipSelection(horizontal: true) }
    @objc func flipV() { canvas.flipSelection(horizontal: false) }
    @objc func rotate90() { canvas.rotateSelection90() }
    @objc func applyColor() { canvas.applyToolToSelection(colorOnly: true) }
    @objc func applyTool() { canvas.applyToolToSelection(colorOnly: false) }
    @objc func extract() { canvas.extractSelectionToNewLayer() }

    // MARK: İçe / dışa aktarma

    @objc func importImage() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.png, .jpeg, .pdf, .heic, .tiff, .gif, .bmp]
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let u = p.url, let self else { return }
            guard let (data, size) = Self.loadImage(u) else { self.flash("Görsel açılamadı"); return }
            self.gallery.isHidden = true
            self.canvas.importImage(data: data, pixelSize: size, name: u.deletingPathExtension().lastPathComponent)
            self.refreshUI()
        }
    }

    /// PNG/JPG olduğu gibi saklanır; diğerleri (PDF'in ilk sayfası dahil) PNG'ye çevrilir
    static func loadImage(_ u: URL) -> (Data, CGSize)? {
        guard let data = try? Data(contentsOf: u) else { return nil }
        let ext = u.pathExtension.lowercased()
        if ext != "pdf", let src = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            let size = CGSize(width: img.width, height: img.height)
            if ["png", "jpg", "jpeg"].contains(ext) { return (data, size) }
            guard let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { return nil }
            return (png, size)
        }
        guard let ns = NSImage(data: data) else { return nil }
        let scale: CGFloat = 2
        let size = CGSize(width: ns.size.width * scale, height: ns.size.height * scale)
        guard size.width > 0, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
        ns.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return (png, size)
    }

    private func save(type: UTType, ext: String, accessory: NSView? = nil, produce: @escaping () -> Data?) {
        guard !doc.state.contentBounds.isNull else { flash("Dışa aktarılacak çizim yok"); return }
        let p = NSSavePanel()
        p.allowedContentTypes = [type]
        p.nameFieldStringValue = "\(doc.name).\(ext)"
        p.accessoryView = accessory
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let url = p.url else { return }
            guard let data = produce() else { self?.flash("Dışa aktarma başarısız"); return }
            do { try data.write(to: url); self?.flash("Dışa aktarıldı: \(url.lastPathComponent)") }
            catch { self?.flash("Yazılamadı: \(error.localizedDescription)") }
        }
    }

    @objc func exportPNG() {
        let transparent = NSButton(checkboxWithTitle: "Şeffaf arka plan", target: nil, action: nil)
        let acc = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        transparent.frame = NSRect(x: 20, y: 8, width: 200, height: 20)
        acc.addSubview(transparent)
        save(type: .png, ext: "png", accessory: acc) { [weak self] in
            guard let self, let img = Renderer.bitmap(self.doc, transparent: transparent.state == .on, scale: 2) else { return nil }
            return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        }
    }
    @objc func exportJPG() {
        save(type: .jpeg, ext: "jpg") { [weak self] in
            guard let self, let img = Renderer.bitmap(self.doc, transparent: false, scale: 2) else { return nil }
            return NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.92])
        }
    }
    @objc func exportPDF() { save(type: .pdf, ext: "pdf") { [weak self] in self.flatMap { Renderer.pdf($0.doc) } } }
    @objc func exportSVG() { save(type: .svg, ext: "svg") { [weak self] in self.flatMap { Renderer.svg($0.doc)?.data(using: .utf8) } } }
    @objc func exportCizil() {
        let p = NSSavePanel()
        p.allowedContentTypes = [UTType(filenameExtension: "cizil") ?? .json]
        p.nameFieldStringValue = "\(doc.name).cizil"
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let url = p.url, let data = self?.doc.encoded() else { return }
            try? data.write(to: url)
        }
    }
}
