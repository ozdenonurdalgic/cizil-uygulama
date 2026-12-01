import AppKit

/// Sonsuz kanvas. Trackpad: Option basılıyken parmak hareketi, imlecin olduğu yerden başlayarak
/// ivmesiz ve fiziksel olarak birebir uygulanır. Fareyle (tıkla-sürükle) de her araç çalışır.
final class CanvasView: NSView {
    let settings: Settings
    private(set) var doc: Document
    var onStateChange: (() -> Void)?
    var onHint: ((String) -> Void)?

    // Görünüm dönüşümü: görünüm = (kanvas − origin) · zoom
    private(set) var zoom: CGFloat = 1
    private var origin = CGPoint.zero

    // Dokunuşlar
    private struct TouchInfo { let id: NSObjectProtocol & NSCopying; let start: CGPoint }
    private var touches: [TouchInfo] = []
    private var primaryID: (NSObjectProtocol & NSCopying)?
    private var fingerNorm: CGPoint?          // kalem ucunun trackpad konumu (iki parmakta ortası)
    private var penCount = 1                  // kalem ucunu oluşturan parmak sayısı
    private var lastRawView = CGPoint.zero    // yumuşatılmamış son kalem konumu
    private(set) var trackpadSize = CGSize(width: 160 / 25.4 * 72, height: 100 / 25.4 * 72)
    private(set) var trackpadMeasured = false
    private var gestureStart = Date.distantPast
    private var gestureMaxCount = 0
    private var gestureMoved = false
    private var gestureDrew = false

    // Option ile çizim
    private(set) var optionDown = false
    private var cursorDetached = false
    private var touchActive = false
    private var anchorView = CGPoint.zero
    private var anchorNorm = CGPoint.zero
    private var penView: CGPoint?
    private var flagsMonitor: Any?
    private var forcePressure: Double = 0

    // İşlem
    private enum Op {
        case none
        case draw(Stroke)
        case erase
        case lasso
        case move
        case scale(anchor: CGPoint, start: CGPoint)
        case rotate(center: CGPoint, startAngle: CGFloat)
        case nudge(original: Stroke, grab: CGPoint)
        case slice
        case pick
        case dragVP(Int)
    }
    private var op = Op.none
    private var liveExclude: Set<UUID> = [] { didSet { if liveExclude != oldValue { cache = nil } } }
    private var liveStrokes: [Stroke] = []
    private var lassoPts: [CGPoint] = []
    private var rawPts: [CGPoint] = []
    private var startCanvas = CGPoint.zero
    private var smoothedView: CGPoint?
    private var lastPointerView: CGPoint?
    private var lastSampleTime: TimeInterval = 0
    private var lastSampleView = CGPoint.zero
    private var widthFactor: Double = 1
    private var recognized = false
    private var recognizedAt = CGPoint.zero
    private var preRecognize: [StrokePoint] = []
    // Ctrl: ızgaraya kilitli çizim
    private struct GridLock { var prefix: [StrokePoint]; var nodes: [CGPoint]; var angle: CGFloat?; var pending: CGPoint? }
    private var gridLock: GridLock?
    private var gridWarned = false
    private var holdTimer: Timer?
    private var liveMeasure: (String, CGPoint)?
    private var selTransform = CGAffineTransform.identity
    private(set) var selection: Set<UUID> = [] { didSet { onStateChange?(); needsDisplay = true } }

    // Önbellek: işlenmiş mürekkep görüntüsü
    private var cache: CGImage?
    private var hoverPoint: CGPoint?

    init(settings: Settings, doc: Document) {
        self.settings = settings
        self.doc = doc
        super.init(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setDocument(_ d: Document) {
        stopDrawingMode()
        doc = d
        selection = []
        zoom = d.view.zoom > 0 ? d.view.zoom : 1
        origin = d.view.origin
        cache = nil
        needsDisplay = true
        onStateChange?()
    }

    /// Belge içeriği değişti (geri al, katman vb.)
    func documentChanged() {
        let ids = Set(doc.state.layers.flatMap { $0.strokes.map(\.id) + $0.images.map(\.id) })
        if !selection.isSubset(of: ids) { selection = selection.intersection(ids) }
        cache = nil
        needsDisplay = true
    }

    // MARK: Yaşam döngüsü

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let m = flagsMonitor { NSEvent.removeMonitor(m); flagsMonitor = nil }
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in
            self?.handleFlags(e); return e
        }
        NotificationCenter.default.addObserver(self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(lostFocus), name: NSApplication.didResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(backingChanged), name: NSWindow.didChangeBackingPropertiesNotification, object: window)
    }

    @objc private func backingChanged() { cache = nil; needsDisplay = true }

    @objc private func lostFocus() {
        stopDrawingMode()
        touches.removeAll(); primaryID = nil; fingerNorm = nil
    }

    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); cache = nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        switch settings.activeTool {
        case .select: NSCursor.arrow.set()
        case .eyedropper, .slice: NSCursor.crosshair.set()
        default: NSCursor.crosshair.set()
        }
    }

    // MARK: Koordinatlar

    func toView(_ c: CGPoint) -> CGPoint { CGPoint(x: (c.x - origin.x) * zoom, y: (c.y - origin.y) * zoom) }
    func toCanvas(_ v: CGPoint) -> CGPoint { CGPoint(x: v.x / zoom + origin.x, y: v.y / zoom + origin.y) }
    func toView(_ r: CGRect) -> CGRect {
        let a = toView(r.origin)
        return CGRect(x: a.x, y: a.y, width: r.width * zoom, height: r.height * zoom)
    }
    var visibleCanvasRect: CGRect { CGRect(origin: toCanvas(.zero), size: CGSize(width: bounds.width / zoom, height: bounds.height / zoom)) }

    private var mouseInView: CGPoint? {
        guard let window else { return nil }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(p) ? p : nil
    }

    private var screenPointsPerMM: CGFloat {
        guard let screen = window?.screen ?? NSScreen.main,
              let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return 4 }
        let mm = CGDisplayScreenSize(CGDirectDisplayID(num.uint32Value))
        return mm.width > 0 ? screen.frame.width / mm.width : 4
    }

    private var normToView: CGSize {
        let k = screenPointsPerMM * 25.4 / 72 * CGFloat(settings.gain)
        return CGSize(width: trackpadSize.width * k, height: trackpadSize.height * k)
    }

    // MARK: Dokunuşlar

    private func isPrimary(_ t: NSTouch) -> Bool { primaryID.map { t.identity.isEqual($0) } ?? false }

    override func touchesBegan(with event: NSEvent) {
        pruneStaleTouches(event)
        if touches.isEmpty { gestureStart = Date(); gestureMaxCount = 0; gestureMoved = false; gestureDrew = false }
        for t in event.touches(matching: .began, in: self) {
            if t.deviceSize.width > 10 {
                trackpadSize = t.deviceSize
                if !trackpadMeasured { trackpadMeasured = true; onStateChange?() }
            }
            touches.append(TouchInfo(id: t.identity, start: t.normalizedPosition))
            guard primaryID == nil, !t.isResting else { continue }
            adoptPrimary(t, event)
        }
        gestureMaxCount = max(gestureMaxCount, touches.count)
        updatePen(event)
    }

    override func touchesMoved(with event: NSEvent) {
        pruneStaleTouches(event)
        for t in event.touches(matching: .moved, in: self) {
            if let info = touches.first(where: { t.identity.isEqual($0.id) }),
               hypot(t.normalizedPosition.x - info.start.x, t.normalizedPosition.y - info.start.y) > 0.02 { gestureMoved = true }
            if !touches.contains(where: { t.identity.isEqual($0.id) }) {
                touches.append(TouchInfo(id: t.identity, start: t.normalizedPosition))
            }
            // Dinlenirken başlayıp sonra hareket eden parmak da kalem olabilir
            if primaryID == nil, !t.isResting { adoptPrimary(t, event) }
        }
        updatePen(event)
    }

    private func adoptPrimary(_ t: NSTouch, _ event: NSEvent) {
        primaryID = t.identity
        if let (n, c) = penNorm(event) { fingerNorm = n; penCount = c } else { fingerNorm = t.normalizedPosition; penCount = 1 }
        if optionDown { beginTouchPointer() }
    }

    /// Kalem ucunun trackpad konumu. İki parmak seçeneği açıksa ve Option basılıyken
    /// kalem parmağının yanında ikinci bir parmak varsa ikisinin ortası kullanılır.
    private func penNorm(_ event: NSEvent) -> (CGPoint, Int)? {
        let live = event.touches(matching: .touching, in: self)
        guard let p = live.first(where: isPrimary) else { return nil }
        let a = p.normalizedPosition
        guard settings.twoFinger, optionDown else { return (a, 1) }
        let near = live.filter { !isPrimary($0) && !$0.isResting }
            .map(\.normalizedPosition)
            .filter { hypot($0.x - a.x, $0.y - a.y) < 0.4 }
            .min { hypot($0.x - a.x, $0.y - a.y) < hypot($1.x - a.x, $1.y - a.y) }
        guard let b = near else { return (a, 1) }
        return (CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), 2)
    }

    /// Parmaklar hareket edince kalemi yürütür. Parmak sayısı değişince (ikinci parmak inip kalkınca)
    /// orta nokta zıplamasın diye kalemi olduğu yerde bırakıp yeniden bağlar.
    private func updatePen(_ event: NSEvent) {
        guard let (n, count) = penNorm(event) else { return }
        fingerNorm = n
        guard touchActive else { penCount = count; return }
        if count != penCount {
            penCount = count
            anchorView = lastRawView
            anchorNorm = n
            return
        }
        let k = normToView
        let v = CGPoint(x: anchorView.x + (n.x - anchorNorm.x) * k.width, y: anchorView.y + (n.y - anchorNorm.y) * k.height)
        lastRawView = v
        pointerMoved(v)
    }

    override func touchesEnded(with event: NSEvent) { finish(event.touches(matching: .ended, in: self), event) }
    override func touchesCancelled(with event: NSEvent) { finish(event.touches(matching: .cancelled, in: self), event) }

    private func finish(_ ended: Set<NSTouch>, _ event: NSEvent) {
        for t in ended {
            touches.removeAll { t.identity.isEqual($0.id) }
            if isPrimary(t) {
                // İki parmakla çizerken önce kalem parmağı kalkarsa vuruş diğer parmakla sürer
                if touchActive, settings.twoFinger, optionDown,
                   let other = event.touches(matching: .touching, in: self).first(where: { !$0.isResting && !ended.contains($0) }) {
                    primaryID = other.identity
                    continue
                }
                endTouchPointer()
                primaryID = nil
                fingerNorm = nil
            }
        }
        updatePen(event)
        if touches.isEmpty {
            let quick = Date().timeIntervalSince(gestureStart) < 0.3
            if quick && !gestureMoved && !gestureDrew && !optionDown {
                if gestureMaxCount == 2 { doc.undo() } else if gestureMaxCount == 3 { doc.redo() }
            }
        }
    }

    /// Görünüm dışında biten (ve bize hiç bildirilmeyen) dokunuşları temizler.
    /// Aksi halde eski bir parmak "kalem" sanılır, yeni parmağın hareketi yok sayılır.
    private func pruneStaleTouches(_ event: NSEvent) {
        let live = event.touches(matching: .touching, in: self)
        touches.removeAll { info in !live.contains { $0.identity.isEqual(info.id) } }
        if let pid = primaryID, !live.contains(where: { $0.identity.isEqual(pid) }) {
            if touchActive {
                if case .draw(let s) = op, s.points.count <= 2 { cancelPointer() } else { endTouchPointer() }
            }
            primaryID = nil
            fingerNorm = nil
        }
    }

    /// Başlamış ama anlamı olmayan işlemi iz bırakmadan iptal eder
    private func cancelPointer() {
        touchActive = false
        holdTimer?.invalidate(); holdTimer = nil
        gridLock = nil
        op = .none
        liveExclude = []; liveStrokes = []; lassoPts = []; rawPts = []
        selTransform = .identity; liveMeasure = nil; smoothedView = nil; lastPointerView = nil
        penView = anchorView
        needsDisplay = true
    }

    private func beginTouchPointer() {
        guard let n = fingerNorm, !touchActive else { return }
        let start = penView ?? mouseInView ?? hoverPoint ?? CGPoint(x: bounds.midX, y: bounds.midY)
        anchorView = start
        anchorNorm = n
        lastRawView = start
        touchActive = true
        gestureDrew = true
        pointerBegan(start, shift: false)
    }

    private func endTouchPointer() {
        guard touchActive else { return }
        touchActive = false
        pointerEnded()
        if let p = lastPointerView { penView = p; warpCursor(to: p) }
    }

    override func rightMouseDown(with event: NSEvent) {}

    override func pressureChange(with event: NSEvent) {
        forcePressure = event.stage >= 1 ? Double(event.pressure) : 0
    }

    // MARK: Option

    private func handleFlags(_ e: NSEvent) {
        let down = e.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.option)
        guard down != optionDown else { return }
        if down {
            guard let window, window.isKeyWindow, window.firstResponder === self || !(window.firstResponder is NSTextView),
                  mouseInView != nil, !isMouseOverPanel else { return }
            optionDown = true
            detachCursor()
            if fingerNorm != nil { beginTouchPointer() }
        } else {
            stopDrawingMode()
        }
        onStateChange?()
    }

    private var isMouseOverPanel: Bool {
        guard let window, let content = window.contentView else { return false }
        let hit = content.hitTest(content.convert(window.mouseLocationOutsideOfEventStream, from: nil))
        return hit != nil && hit !== self
    }

    func stopDrawingMode() {
        endTouchPointer()
        optionDown = false
        attachCursor()
        penView = nil
        needsDisplay = true
        onStateChange?()
    }

    private func detachCursor() {
        guard !cursorDetached else { return }
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        cursorDetached = true
    }

    private func attachCursor() {
        guard cursorDetached else { return }
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        cursorDetached = false
    }

    private func warpCursor(to v: CGPoint) {
        guard let window, let screen = NSScreen.screens.first else { return }
        let s = window.convertPoint(toScreen: convert(v, to: nil))
        CGWarpMouseCursorPosition(CGPoint(x: s.x, y: screen.frame.maxY - s.y))
        hoverPoint = v
    }

    // MARK: Fare

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !touchActive else { return }
        pointerBegan(convert(event.locationInWindow, from: nil), shift: event.modifierFlags.contains(.shift))
        if event.clickCount == 2, settings.activeTool == .select, let id = hitItem(at: toCanvas(convert(event.locationInWindow, from: nil))) {
            selection = [id]
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard !touchActive else { return }
        let v = convert(event.locationInWindow, from: nil)
        hoverPoint = v
        pointerMoved(v)
    }
    override func mouseUp(with event: NSEvent) {
        guard !touchActive else { return }
        pointerEnded()
        forcePressure = 0
    }
    override func mouseMoved(with event: NSEvent) {
        let old = hoverPoint
        hoverPoint = convert(event.locationInWindow, from: nil)
        if !optionDown { penView = nil }
        redrawHover(old)
    }
    override func mouseExited(with event: NSEvent) { let old = hoverPoint; hoverPoint = nil; redrawHover(old) }

    private func redrawHover(_ old: CGPoint?) {
        let r = CGFloat(settings.current.size) / 2 + 6
        for p in [old, hoverPoint].compactMap({ $0 }) {
            setNeedsDisplay(CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
    }

    // MARK: İşaretçi akışı (fare ve trackpad ortak)

    private var activeLayerUsable: Bool {
        let l = doc.state.activeLayer
        if l.locked { onHint?("Etkin katman kilitli — Katmanlar panelinden kilidi aç"); return false }
        if !l.visible { onHint?("Etkin katman gizli — Katmanlar panelinden göster"); return false }
        return true
    }

    private func pointerBegan(_ v: CGPoint, shift: Bool) {
        let c = toCanvas(v)
        lastPointerView = v
        startCanvas = c
        let tool = settings.activeTool
        switch tool {
        case .pen, .pencil, .marker, .brush, .airbrush, .eraser:
            guard activeLayerUsable else { op = .none; return }
            var start = c
            if settings.snap, let sp = snapPoint(c) { start = sp }
            startCanvas = start
            rawPts = [start]
            smoothedView = toView(start)
            lastPointerView = smoothedView
            lastSampleTime = ProcessInfo.processInfo.systemUptime
            lastSampleView = toView(start)
            widthFactor = tool == .brush ? 0.6 : 1
            recognized = false
            gridLock = nil
            gridWarned = false
            let ts = settings.current
            let s = Stroke(tool: tool, color: ts.color, width: ts.size / Double(zoom), opacity: ts.opacity)
            s.points = [StrokePoint(start, w: tool == .brush ? 0.3 : 1)]
            op = .draw(s)
            if tool != .eraser { settings.noteColorUsed(ts.color) }
            invalidate(around: [toView(start)])
        case .strokeEraser:
            op = .erase
            eraseAt(c)
        case .select:
            if let i = vpHandle(at: v) { op = .dragVP(i); return }
            if !selection.isEmpty, let h = handle(at: v) { op = h; liveExclude = selection; return }
            if !selection.isEmpty, selectionBounds.insetBy(dx: -4 / zoom, dy: -4 / zoom).contains(c) {
                op = .move; liveExclude = selection; return
            }
            if let id = hitItem(at: c) {
                if shift { selection.formSymmetricDifference([id]) } else if !selection.contains(id) { selection = [id] }
                op = .move; liveExclude = selection
            } else {
                if !shift { selection = [] }
                op = .lasso
                lassoPts = [c]
            }
        case .nudge:
            let r = CGFloat(settings.current.size) / 2 / zoom
            if let s = nearestStroke(to: c, within: r) {
                op = .nudge(original: s, grab: c)
                liveExclude = [s.id]
                liveStrokes = [s]
            } else { op = .none }
        case .slice:
            op = .slice
        case .eyedropper:
            op = .pick
            pickColor(at: c)
        }
    }

    private func pointerMoved(_ v: CGPoint) {
        let c = toCanvas(v)
        switch op {
        case .draw(let s):
            if gridLock == nil, !recognized, s.tool != .eraser, settings.guide == .none,
               NSEvent.modifierFlags.contains(.control) { enterGridLock(s, at: c) }
            if gridLock != nil { updateGridLock(s, v); return }
            if recognized {
                // Tanınan şekilden sonra parmak yürümeye devam ederse serbest çizime dön
                guard Geo.dist(v, recognizedAt) > 12 else { return }
                let old = toView(s.bounds)
                s.points = preRecognize
                s.shape = .none
                s.invalidateBounds()
                recognized = false
                liveMeasure = nil
                setNeedsDisplay(old.union(toView(s.bounds)).insetBy(dx: -60, dy: -30))
            }
            guard let sm = smoothedView else { return }
            let a = 1 - 0.9 * CGFloat(settings.current.smoothing)
            let p = CGPoint(x: sm.x + (v.x - sm.x) * a, y: sm.y + (v.y - sm.y) * a)
            if Geo.dist(p, sm) < 0.35 { return }
            smoothedView = p
            lastPointerView = p
            let pc = toCanvas(p)
            rawPts.append(pc)
            if settings.guide != .none {
                let old = toView(s.bounds)
                var b = pc
                if settings.snap {
                    if let sp = snapPoint(b) { b = sp }
                    if settings.guide == .line { b = Geo.snapDirection(from: startCanvas, to: b, grid: doc.grid) }
                }
                s.points = Geo.guideShape(settings.guide, a: startCanvas, b: b, path: rawPts, step: 3 / zoom).map { StrokePoint($0) }
                s.shape = settings.guide
                s.invalidateBounds()
                updateLiveMeasure(s, end: b)
                setNeedsDisplay(old.union(toView(s.bounds)).insetBy(dx: -60, dy: -30))
            } else {
                let w = sampleWidth(at: p, tool: s.tool)
                s.points.append(StrokePoint(pc, w: w))
                s.invalidateBounds()
                invalidate(around: [sm, p])
                if settings.recognize && s.tool != .eraser { restartHoldTimer() }
            }
        case .erase:
            eraseAt(c)
            lastPointerView = v
        case .lasso:
            lassoPts.append(c)
            lastPointerView = v
            needsDisplay = true
        case .move:
            selTransform = CGAffineTransform(translationX: c.x - startCanvas.x, y: c.y - startCanvas.y)
            lastPointerView = v
            needsDisplay = true
        case .scale(let anchor, let start):
            let d0 = Geo.dist(start, anchor), d1 = Geo.dist(c, anchor)
            var f = d0 > 0.001 ? d1 / d0 : 1
            if (c.x - anchor.x) * (start.x - anchor.x) + (c.y - anchor.y) * (start.y - anchor.y) < 0 { f = -f }
            if abs(f) < 0.02 { f = f < 0 ? -0.02 : 0.02 }
            selTransform = CGAffineTransform(translationX: anchor.x, y: anchor.y).scaledBy(x: f, y: f).translatedBy(x: -anchor.x, y: -anchor.y)
            lastPointerView = v
            liveMeasure = (String(format: "%%%.0f", abs(f) * 100), v)
            needsDisplay = true
        case .rotate(let center, let startAngle):
            var ang = atan2(c.y - center.y, c.x - center.x) - startAngle
            if settings.snap { ang = (ang / (.pi / 12)).rounded() * (.pi / 12) }
            selTransform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: ang).translatedBy(x: -center.x, y: -center.y)
            var deg = Int((ang * 180 / .pi).rounded()) % 360
            if deg > 180 { deg -= 360 } else if deg < -180 { deg += 360 }
            liveMeasure = ("\(deg)°", v)
            lastPointerView = v
            needsDisplay = true
        case .nudge(let original, let grab):
            let r = CGFloat(settings.current.size) / 2 / zoom
            liveStrokes = [Geo.nudge(original, grab: grab, delta: CGPoint(x: c.x - grab.x, y: c.y - grab.y), radius: r)]
            lastPointerView = v
            needsDisplay = true
        case .dragVP(let i):
            doc.grid.vps[i] = CodablePoint(x: c.x, y: c.y)
            lastPointerView = v
            needsDisplay = true
        case .slice, .pick, .none:
            lastPointerView = v
        }
    }

    private func pointerEnded() {
        holdTimer?.invalidate(); holdTimer = nil
        let current = op
        op = .none
        switch current {
        case .draw(let s):
            if let gl = gridLock {
                var nodes = gl.nodes
                if let p = gl.pending { nodes.append(p) }
                s.points = gl.prefix + Geo.densify(nodes, step: 3 / zoom).map { StrokePoint($0) }
                s.invalidateBounds()
                gridLock = nil
            }
            finishStroke(s)
        case .erase:
            let gone = liveExclude
            if !gone.isEmpty {
                doc.mutate { st in
                    for i in st.layers.indices { st.layers[i].strokes.removeAll { gone.contains($0.id) } }
                }
            }
        case .lasso:
            let poly = lassoPts
            if poly.count > 2 {
                var found: Set<UUID> = []
                for l in doc.state.layers where l.visible && !l.locked {
                    for s in l.strokes where s.tool != .eraser && s.bounds.intersects(polyBounds(poly)) {
                        if s.points.contains(where: { Geo.pointInPolygon($0.cg, poly) }) { found.insert(s.id) }
                    }
                    for img in l.images where Geo.pointInPolygon(CGPoint(x: img.bounds.midX, y: img.bounds.midY), poly) { found.insert(img.id) }
                }
                selection.formUnion(found)
            }
        case .move, .scale, .rotate:
            let t = selTransform
            if !t.isIdentity { applySelectionTransform(t) }
        case .nudge(let original, _):
            if let live = liveStrokes.first, live !== original {
                doc.mutate { st in
                    for i in st.layers.indices {
                        if let j = st.layers[i].strokes.firstIndex(where: { $0.id == original.id }) { st.layers[i].strokes[j] = live }
                    }
                }
            }
        case .slice:
            sliceAt(startCanvas)
        case .dragVP:
            doc.scheduleSave()
        case .pick, .none:
            break
        }
        liveExclude = []
        liveStrokes = []
        lassoPts = []
        rawPts = []
        selTransform = .identity
        liveMeasure = nil
        smoothedView = nil
        cache = nil
        needsDisplay = true
        onStateChange?()
    }

    // MARK: Çizim yardımcıları

    private func sampleWidth(at p: CGPoint, tool: ToolKind) -> Double {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = max(now - lastSampleTime, 0.004)
        let speed = Geo.dist(p, lastSampleView) / screenPointsPerMM / dt      // ekranda mm/sn
        lastSampleTime = now; lastSampleView = p
        if settings.pressure && forcePressure > 0 && tool != .eraser {
            let target = 0.4 + forcePressure * 1.3
            widthFactor += (target - widthFactor) * 0.3
            return widthFactor
        }
        let useVelocity = tool == .brush || (settings.velocityWidth && (tool == .pen || tool == .pencil))
        guard useVelocity else { return 1 }
        let strength = tool == .brush ? 1.0 : 0.5
        let target = 1 + strength * (0.3 - min(speed / 180, 1) * 0.65)
        widthFactor += (target - widthFactor) * 0.2
        return widthFactor
    }

    private func restartHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in self?.recognizeNow() }
    }

    private func recognizeNow() {
        guard case .draw(let s) = op, !recognized, gridLock == nil else { return }
        guard Geo.length(rawPts) * zoom > 24 else { return }
        guard let (kind, pts) = Geo.recognize(rawPts, step: 3 / zoom) else { return }
        preRecognize = s.points
        recognizedAt = lastPointerView ?? .zero
        let old = toView(s.bounds)
        var shape = pts
        if settings.snap, kind == .line, let a = shape.first, var b = shape.last {
            let a2 = snapPoint(a) ?? a
            b = snapPoint(b) ?? b
            b = Geo.snapDirection(from: a2, to: b, grid: doc.grid)
            shape = Geo.densify([a2, b], step: 3 / zoom)
        }
        s.points = shape.map { StrokePoint($0) }
        s.shape = kind
        s.invalidateBounds()
        recognized = true
        if let e = shape.last { updateLiveMeasure(s, end: e) }
        setNeedsDisplay(old.union(toView(s.bounds)).insetBy(dx: -60, dy: -30))
    }

    private func finishStroke(_ s: Stroke) {
        guard !s.points.isEmpty else { return }
        if s.shape == .none {
            if s.tool == .brush, s.points.count > 4 {
                let n = s.points.count
                for i in 0..<min(6, n) { s.points[n - 1 - i].w *= 0.3 + 0.7 * Double(i) / 6 }
                for i in 0..<min(4, n) { s.points[i].w = max(s.points[i].w, 0.3 + 0.7 * Double(i) / 4) }
            }
            // Serbest vuruşun ucunu yakındaki noktaya yasla
            if settings.snap, s.points.count > 3, let last = s.points.last, let target = snapPoint(last.cg, excludeEndOf: s) {
                let dx = target.x - last.x, dy = target.y - last.y
                let k = min(10, s.points.count - 1)
                for j in 0..<k {
                    let i = s.points.count - 1 - j
                    let f = 1 - Double(j) / Double(k)
                    s.points[i].x += dx * f; s.points[i].y += dy * f
                }
            }
        }
        if s.points.count == 1 { s.points.append(s.points[0]) }
        s.invalidateBounds()
        let tool = s.tool
        let auto = settings.autoLayer && tool != .eraser
        doc.mutate { st in
            var li = st.active
            if auto {
                if let i = st.layers.firstIndex(where: { $0.name == tool.title }) { li = i }
                else { st.layers.append(Layer(name: tool.title)); li = st.layers.count - 1 }
            }
            st.layers[li].strokes.append(s)
        }
    }

    // MARK: Ctrl: ızgaraya kilitli çizim

    private func enterGridLock(_ s: Stroke, at c: CGPoint) {
        let g = doc.grid
        guard g.kind != .none else {
            if !gridWarned { gridWarned = true; onHint?("Ctrl ile ızgaraya çizmek için önce bir ızgara aç (sağ üstteki ızgara düğmesi)") }
            return
        }
        holdTimer?.invalidate(); holdTimer = nil
        let fresh = s.points.count < 6
        let base = fresh ? startCanvas : c
        let start = Geo.gridSnap(base, grid: g) ?? base
        if fresh { startCanvas = start }
        gridLock = GridLock(prefix: fresh ? [] : s.points, nodes: [start], angle: nil, pending: nil)
        s.shape = fresh ? .polyline : .none
    }

    private func updateGridLock(_ s: Stroke, _ v: CGPoint) {
        guard var gl = gridLock, let first = gl.nodes.last else { return }
        let c = toCanvas(v)
        let g = doc.grid
        let old = toView(s.bounds)
        var tail: CGPoint?
        gl.pending = nil
        if let dirs = Geo.latticeDirs(g) {
            // Parmak yeni bir düğüme belirgin biçimde yaklaşınca ızgara çizgileri üzerinden oraya yürü
            let sp = CGFloat(g.spacing)
            if let n = Geo.gridSnap(c, grid: g), Geo.dist(n, first) > 0.5, Geo.dist(c, n) < Geo.dist(c, first) - 0.15 * sp {
                for p in Geo.gridWalk(from: first, to: n, dirs: dirs) {
                    if gl.nodes.count >= 2, Geo.dist(gl.nodes[gl.nodes.count - 2], p) < 0.5 { gl.nodes.removeLast() } else { gl.nodes.append(p) }
                }
            }
            // Son düğümden parmağa doğru, ızgara çizgisi boyunca canlı uç
            let l = gl.nodes.last!
            var bt: CGFloat = 0, bd = CGVector.zero
            for d in dirs {
                let t = ((c.x - l.x) * d.dx + (c.y - l.y) * d.dy) / (d.dx * d.dx + d.dy * d.dy)
                if t > bt { bt = t; bd = d }
            }
            if bt > 0.05 {
                let t = min(bt, 1)
                tail = CGPoint(x: l.x + bd.dx * t, y: l.y + bd.dy * t)
                if t >= 0.5 { gl.pending = CGPoint(x: l.x + bd.dx, y: l.y + bd.dy) }
            }
        } else {
            // Perspektif: her parça yatay, dikey ya da bir kaçış noktasına doğru
            let a = first
            let cur = atan2(c.y - a.y, c.x - a.x)
            if let ang = gl.angle {
                if Geo.dist(a, c) > 14 / zoom, Geo.angleDiff(cur, ang) > 25 * .pi / 180,
                   let best = Geo.nearestAngle(cur, in: Geo.perspectiveAngles(from: a, grid: g)), Geo.angleDiff(best, ang) > 0.02 {
                    let proj = max(0, (c.x - a.x) * cos(ang) + (c.y - a.y) * sin(ang))
                    let corner = CGPoint(x: a.x + proj * cos(ang), y: a.y + proj * sin(ang))
                    if proj > 2 / zoom { gl.nodes.append(corner) }
                    let k = gl.nodes.last!
                    gl.angle = Geo.nearestAngle(atan2(c.y - k.y, c.x - k.x), in: Geo.perspectiveAngles(from: k, grid: g))
                }
            } else if Geo.dist(a, c) > 4 / zoom {
                gl.angle = Geo.nearestAngle(cur, in: Geo.perspectiveAngles(from: a, grid: g))
            }
            if let ang = gl.angle {
                let k = gl.nodes.last!
                let proj = max(0, (c.x - k.x) * cos(ang) + (c.y - k.y) * sin(ang))
                tail = CGPoint(x: k.x + proj * cos(ang), y: k.y + proj * sin(ang))
                gl.pending = tail
            }
        }
        gridLock = gl
        let pts = gl.nodes + (tail.map { [$0] } ?? [])
        s.points = gl.prefix + Geo.densify(pts, step: 3 / zoom).map { StrokePoint($0) }
        s.invalidateBounds()
        lastPointerView = toView(pts.last!)
        if s.shape == .polyline { updateLiveMeasure(s, end: pts.last!) }
        setNeedsDisplay(old.union(toView(s.bounds)).insetBy(dx: -60, dy: -30))
    }

    private func updateLiveMeasure(_ s: Stroke, end: CGPoint) {
        guard settings.measure else { liveMeasure = nil; return }
        liveMeasure = measureText(s).map { ($0, toView(end)) }
    }

    func measureText(_ s: Stroke) -> String? {
        let m = doc.measure
        guard let a = s.points.first?.cg, let b = s.points.last?.cg else { return nil }
        switch s.shape {
        case .line: return m.format(Double(Geo.dist(a, b)))
        case .rect:
            let r = s.points.reduce(CGRect.null) { $0.union(CGRect(origin: $1.cg, size: .zero)) }
            return "\(m.format(Double(r.width))) × \(m.format(Double(r.height)))"
        case .circle:
            let r = s.points.reduce(CGRect.null) { $0.union(CGRect(origin: $1.cg, size: .zero)) }
            return "⌀ " + m.format(Double(r.width))
        case .ellipse:
            let r = s.points.reduce(CGRect.null) { $0.union(CGRect(origin: $1.cg, size: .zero)) }
            return "\(m.format(Double(r.width))) × \(m.format(Double(r.height)))"
        case .arc, .curve, .polyline:
            return m.format(Double(Geo.length(s.points.map(\.cg))))
        case .none:
            return nil
        }
    }

    private func invalidate(around pts: [CGPoint]) {
        var r = CGRect.null
        for p in pts { r = r.union(CGRect(origin: p, size: .zero)) }
        let size = CGFloat(settings.current.size) * 1.4
        let pad = size * (settings.activeTool == .airbrush ? 2.5 : 1.2) + 6
        setNeedsDisplay(r.insetBy(dx: -pad, dy: -pad))
    }

    /// Izgara düğümü ya da başka bir vuruşun ucu
    private func snapPoint(_ c: CGPoint, excludeEndOf ex: Stroke? = nil) -> CGPoint? {
        guard settings.snap else { return nil }
        let r = 12 / zoom
        var best: CGPoint?, bd = r
        for l in doc.state.layers where l.visible {
            for s in l.strokes where s !== ex && s.tool != .eraser {
                for e in [s.points.first, s.points.last].compactMap({ $0?.cg }) {
                    let d = Geo.dist(e, c)
                    if d < bd { bd = d; best = e }
                }
            }
        }
        if best == nil, let g = Geo.gridSnap(c, grid: doc.grid), Geo.dist(g, c) < r { best = g }
        if best == nil, doc.grid.kind.isPerspective {
            for v in doc.grid.vps.prefix(doc.grid.kind.vpCount) where Geo.dist(v.cg, c) < r { best = v.cg }
        }
        return best
    }

    // MARK: Silgi, dilimleme, damlalık

    private func eraseAt(_ c: CGPoint) {
        let r = CGFloat(settings.current.size) / 2 / zoom
        var add: Set<UUID> = []
        for l in doc.state.layers where l.visible && !l.locked {
            for s in l.strokes where !liveExclude.contains(s.id) && s.bounds.insetBy(dx: -r, dy: -r).contains(c) {
                if Geo.distance(c, to: s) <= r + CGFloat(s.width) / 2 { add.insert(s.id) }
            }
        }
        if !add.isEmpty { liveExclude.formUnion(add); needsDisplay = true }
    }

    private func sliceAt(_ c: CGPoint) {
        guard let target = nearestStroke(to: c, within: 8 / zoom) else { return }
        let others = doc.state.layers.filter(\.visible).flatMap(\.strokes)
        let pieces = Geo.slice(target, others: others, at: c)
        doc.mutate { st in
            for i in st.layers.indices {
                if let j = st.layers[i].strokes.firstIndex(where: { $0.id == target.id }) {
                    st.layers[i].strokes.replaceSubrange(j...j, with: pieces)
                }
            }
        }
    }

    private func pickColor(at c: CGPoint) {
        guard let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(Renderer.paper); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.translateBy(x: -c.x + 0.5 / zoom, y: -c.y + 0.5 / zoom)
        Renderer.draw(doc.state, in: ctx, visible: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4), zoom: zoom)
        guard let data = ctx.data else { return }
        let px = data.bindMemory(to: UInt8.self, capacity: 4)
        let color = RGBA(r: Double(px[0]) / 255, g: Double(px[1]) / 255, b: Double(px[2]) / 255, a: 1)
        let t = settings.colorTool
        var ts = settings.tool(t)
        ts.color = color
        settings.setTool(t, ts)
        settings.noteColorUsed(color)
        settings.activeTool = t
        onHint?("Renk alındı: \(color.hex)")
    }

    // MARK: Seçim

    private func hitItem(at c: CGPoint) -> UUID? {
        let tol = 6 / zoom
        for l in doc.state.layers.reversed() where l.visible && !l.locked {
            for s in l.strokes.reversed() where s.tool != .eraser && Geo.hits(c, s, tolerance: tol) { return s.id }
            for img in l.images.reversed() where img.contains(c) { return img.id }
        }
        return nil
    }

    private func nearestStroke(to c: CGPoint, within r: CGFloat) -> Stroke? {
        var best: Stroke?, bd = r
        for l in doc.state.layers where l.visible && !l.locked {
            for s in l.strokes where s.tool != .eraser && s.bounds.insetBy(dx: -r, dy: -r).contains(c) {
                let d = Geo.distance(c, to: s)
                if d < bd { bd = d; best = s }
            }
        }
        return best
    }

    private func polyBounds(_ p: [CGPoint]) -> CGRect { p.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }

    var selectionBounds: CGRect {
        var r = CGRect.null
        for l in doc.state.layers {
            for s in l.strokes where selection.contains(s.id) { r = r.union(s.bounds) }
            for i in l.images where selection.contains(i.id) { r = r.union(i.bounds) }
        }
        return r
    }

    private struct Handles { var corners: [CGPoint]; var rotate: CGPoint }
    private var handlesView: Handles? {
        let b = selectionBounds
        guard !b.isNull else { return nil }
        let r = toView(b).insetBy(dx: -6, dy: -6)
        return Handles(corners: [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)],
                       rotate: CGPoint(x: r.midX, y: r.maxY + 26))
    }

    private func handle(at v: CGPoint) -> Op? {
        guard let h = handlesView else { return nil }
        let b = selectionBounds
        let center = CGPoint(x: b.midX, y: b.midY)
        if Geo.dist(v, h.rotate) < 10 {
            let c = toCanvas(v)
            return .rotate(center: center, startAngle: atan2(c.y - center.y, c.x - center.x))
        }
        for (i, p) in h.corners.enumerated() where Geo.dist(v, p) < 9 {
            let opposite = h.corners[(i + 2) % 4]
            return .scale(anchor: toCanvas(opposite), start: toCanvas(p))
        }
        return nil
    }

    private func vpHandle(at v: CGPoint) -> Int? {
        guard doc.grid.kind.isPerspective else { return nil }
        for (i, p) in doc.grid.vps.prefix(doc.grid.kind.vpCount).enumerated() where Geo.dist(toView(p.cg), v) < 10 { return i }
        return nil
    }

    func applySelectionTransform(_ t: CGAffineTransform) {
        let sel = selection
        doc.mutate { st in
            for i in st.layers.indices {
                st.layers[i].strokes = st.layers[i].strokes.map { sel.contains($0.id) ? Geo.transform($0, t) : $0 }
                st.layers[i].images = st.layers[i].images.map { img in
                    guard sel.contains(img.id) else { return img }
                    let n = img.copy(); n.transform = AffineCodable(img.transform.t.concatenating(t)); return n
                }
            }
        }
    }

    func deleteSelection() {
        let sel = selection
        guard !sel.isEmpty else { return }
        doc.mutate { st in
            for i in st.layers.indices {
                st.layers[i].strokes.removeAll { sel.contains($0.id) }
                st.layers[i].images.removeAll { sel.contains($0.id) }
            }
        }
        selection = []
    }

    func duplicateSelection() {
        let sel = selection
        guard !sel.isEmpty else { return }
        let off = CGAffineTransform(translationX: 20 / zoom, y: -20 / zoom)
        var newIDs: Set<UUID> = []
        doc.mutate { st in
            for i in st.layers.indices {
                let ns = st.layers[i].strokes.filter { sel.contains($0.id) }.map { s -> Stroke in
                    let c = Geo.transform(s.copy(newID: true), off); newIDs.insert(c.id); return c
                }
                let ni = st.layers[i].images.filter { sel.contains($0.id) }.map { img -> ImageItem in
                    let c = img.copy(newID: true); c.transform = AffineCodable(img.transform.t.concatenating(off)); newIDs.insert(c.id); return c
                }
                st.layers[i].strokes += ns
                st.layers[i].images += ni
            }
        }
        selection = newIDs
    }

    func flipSelection(horizontal: Bool) {
        let b = selectionBounds
        guard !b.isNull else { return }
        let t = CGAffineTransform(translationX: b.midX, y: b.midY).scaledBy(x: horizontal ? -1 : 1, y: horizontal ? 1 : -1).translatedBy(x: -b.midX, y: -b.midY)
        applySelectionTransform(t)
    }

    func rotateSelection90() {
        let b = selectionBounds
        guard !b.isNull else { return }
        applySelectionTransform(CGAffineTransform(translationX: b.midX, y: b.midY).rotated(by: -.pi / 2).translatedBy(x: -b.midX, y: -b.midY))
    }

    /// Seçili vuruşlara renk aracının ayarlarını uygular (renk, kalınlık, opaklık, araç türü)
    func applyToolToSelection(colorOnly: Bool) {
        let sel = selection
        let tool = settings.colorTool
        let ts = settings.tool(tool)
        let w = ts.size / Double(zoom)
        doc.mutate { st in
            for i in st.layers.indices {
                st.layers[i].strokes = st.layers[i].strokes.map { s in
                    guard sel.contains(s.id) else { return s }
                    let n = s.copy()
                    n.color = ts.color
                    if !colorOnly { n.tool = tool; n.width = w; n.opacity = ts.opacity; n.invalidateBounds() }
                    return n
                }
            }
        }
    }

    func extractSelectionToNewLayer() {
        let sel = selection
        guard !sel.isEmpty else { return }
        doc.mutate { st in
            var layer = Layer(name: "Katman \(st.layers.count + 1)")
            for i in st.layers.indices {
                layer.strokes += st.layers[i].strokes.filter { sel.contains($0.id) }
                layer.images += st.layers[i].images.filter { sel.contains($0.id) }
                st.layers[i].strokes.removeAll { sel.contains($0.id) }
                st.layers[i].images.removeAll { sel.contains($0.id) }
            }
            st.layers.append(layer)
            st.active = st.layers.count - 1
        }
    }

    func selectAll() {
        selection = Set(doc.state.layers.filter { $0.visible && !$0.locked }.flatMap { $0.strokes.filter { $0.tool != .eraser }.map(\.id) + $0.images.map(\.id) })
    }
    func deselect() { selection = [] }

    enum SameKind { case color, tool, layer }
    /// "Bu renktekilerin hepsini seç" vb. Seçim varsa ilk seçili vuruş, yoksa etkin araç ölçü alınır.
    func selectSame(_ k: SameKind) {
        let st = doc.state
        let ref = st.layers.flatMap(\.strokes).first { selection.contains($0.id) }
        let color = ref?.color ?? settings.tool(settings.colorTool).color
        let tool = ref?.tool ?? settings.colorTool
        let li = ref.flatMap { r in st.layerIndex(ofItem: r.id) } ?? st.active
        var out: Set<UUID> = []
        for (i, l) in st.layers.enumerated() where l.visible && !l.locked {
            for s in l.strokes where s.tool != .eraser {
                switch k {
                case .color: if s.color.close(to: color) { out.insert(s.id) }
                case .tool: if s.tool == tool { out.insert(s.id) }
                case .layer: if i == li { out.insert(s.id) }
                }
            }
            if k == .layer && i == li { out.formUnion(l.images.map(\.id)) }
        }
        selection = out
        if out.isEmpty { onHint?("Eşleşen bir şey yok") }
        else { settings.activeTool = .select }
    }

    // MARK: Kaydırma / yakınlaştırma

    override func scrollWheel(with event: NSEvent) {
        guard case .none = op else { return }
        if optionDown && settings.twoFinger { return }   // iki parmakla çizerken kanvas kaymasın
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            origin.x -= event.scrollingDeltaX / zoom
            origin.y += event.scrollingDeltaY / zoom
            viewChanged()
        } else {
            let f = pow(1.0015, event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 10))
            zoomBy(f, at: convert(event.locationInWindow, from: nil))
        }
    }

    override func magnify(with event: NSEvent) {
        if optionDown && settings.twoFinger { return }
        zoomBy(1 + event.magnification, at: convert(event.locationInWindow, from: nil))
    }

    func zoomBy(_ f: CGFloat, at v: CGPoint) {
        let before = toCanvas(v)
        zoom = min(max(zoom * f, 0.02), 200)
        let after = toCanvas(v)
        origin.x += before.x - after.x
        origin.y += before.y - after.y
        viewChanged()
    }

    func resetView() {
        zoom = 1
        let b = doc.state.contentBounds
        origin = b.isNull ? CGPoint(x: -bounds.width / 2, y: -bounds.height / 2) : CGPoint(x: b.midX - bounds.width / 2, y: b.midY - bounds.height / 2)
        viewChanged()
    }

    func fitAll() {
        let b = doc.state.contentBounds
        guard !b.isNull else { resetView(); return }
        let r = b.insetBy(dx: -60, dy: -60)
        zoom = min(max(min(bounds.width / r.width, bounds.height / r.height), 0.02), 8)
        origin = CGPoint(x: r.midX - bounds.width / 2 / zoom, y: r.midY - bounds.height / 2 / zoom)
        viewChanged()
    }

    private func viewChanged() {
        cache = nil
        needsDisplay = true
        doc.view = (origin, zoom)
        doc.scheduleSave()
        onStateChange?()
    }

    // MARK: Klavye

    override func keyDown(with event: NSEvent) {
        let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 51 || event.keyCode == 117 { deleteSelection(); return }
        if event.keyCode == 53 { deselect(); return }
        if let t = ToolKind.allCases.first(where: { $0.shortcut == ch }) {
            settings.activeTool = t
        } else if ch == "[" || ch == "]" {
            var ts = settings.current
            let r = settings.activeTool.sizeRange
            ts.size = min(max(ts.size * (ch == "]" ? 1.15 : 1 / 1.15), r.lowerBound), r.upperBound)
            settings.current = ts
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: Çizim

    private func ensureCache() {
        guard cache == nil, bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
        ctx.scaleBy(x: scale * zoom, y: scale * zoom)
        ctx.translateBy(x: -origin.x, y: -origin.y)
        Renderer.draw(doc.state, in: ctx, visible: visibleCanvasRect, zoom: zoom * scale, exclude: liveExclude)
        cache = ctx.makeImage()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(Renderer.paper)
        ctx.fill(dirtyRect)
        Renderer.drawGrid(doc.grid, in: ctx, rect: dirtyRect, toView: toView, toCanvas: toCanvas, zoom: zoom)

        ensureCache()
        if let c = cache { ctx.draw(c, in: bounds) }

        // Canlı içerik
        ctx.saveGState()
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.translateBy(x: -origin.x, y: -origin.y)
        if case .draw(let s) = op {
            if s.tool == .eraser {
                let ghost = s.copy(); ghost.tool = .pen; ghost.color = RGBA(Renderer.paper.nsColor); ghost.opacity = 1
                Renderer.draw(ghost, in: ctx, zoom: zoom)
            } else {
                Renderer.draw(s, in: ctx, zoom: zoom)
            }
        }
        for s in liveStrokes { Renderer.draw(s, in: ctx, zoom: zoom) }
        switch op {
        case .move, .scale, .rotate:
            ctx.saveGState()
            ctx.concatenate(selTransform)
            for l in doc.state.layers where l.visible {
                for img in l.images where selection.contains(img.id) { Renderer.draw(img, in: ctx) }
                for s in l.strokes where selection.contains(s.id) { Renderer.draw(s, in: ctx, zoom: zoom) }
            }
            ctx.restoreGState()
        default: break
        }
        ctx.restoreGState()

        drawOverlays(ctx)
    }

    private func drawOverlays(_ ctx: CGContext) {
        let accent = Theme.accent.cgColor

        // Ölçüler
        if settings.measure {
            for l in doc.state.layers where l.visible {
                for s in l.strokes where s.shape != .none && !liveExclude.contains(s.id) {
                    guard let t = measureText(s), s.bounds.intersects(visibleCanvasRect) else { continue }
                    let a = s.points.first!.cg, b = s.points.last!.cg
                    let at = s.shape == .line ? CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) : CGPoint(x: s.bounds.midX, y: s.bounds.maxY)
                    drawTag(t, at: toView(at), in: ctx, subtle: true)
                }
            }
        }

        // Seçim kutusu
        if !selection.isEmpty, var b = Optional(selectionBounds), !b.isNull {
            b = b.applying(selTransform)
            let r = toView(b).insetBy(dx: -6, dy: -6)
            ctx.saveGState()
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [5, 4])
            ctx.stroke(r)
            ctx.setLineDash(phase: 0, lengths: [])
            if case .none = op {
                let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
                for p in corners {
                    let h = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
                    ctx.setFillColor(.white); ctx.fill(h)
                    ctx.setStrokeColor(accent); ctx.stroke(h)
                }
                let rp = CGPoint(x: r.midX, y: r.maxY + 26)
                ctx.move(to: CGPoint(x: r.midX, y: r.maxY)); ctx.addLine(to: rp); ctx.strokePath()
                let rc = CGRect(x: rp.x - 6, y: rp.y - 6, width: 12, height: 12)
                ctx.setFillColor(.white); ctx.fillEllipse(in: rc)
                ctx.strokeEllipse(in: rc)
            }
            ctx.restoreGState()
        }

        // Kement
        if lassoPts.count > 1 {
            ctx.saveGState()
            ctx.setStrokeColor(accent)
            ctx.setFillColor(Theme.accent.withAlphaComponent(0.06).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.addLines(between: lassoPts.map(toView))
            ctx.closePath()
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }

        // Perspektif kaçış noktaları
        if doc.grid.kind.isPerspective {
            for v in doc.grid.vps.prefix(doc.grid.kind.vpCount) {
                let p = toView(v.cg)
                let r = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                ctx.setFillColor(.white); ctx.fillEllipse(in: r)
                ctx.setStrokeColor(doc.grid.color.cg.copy(alpha: 1) ?? accent); ctx.setLineWidth(1.5); ctx.strokeEllipse(in: r)
            }
        }

        if let (t, p) = liveMeasure { drawTag(t, at: CGPoint(x: p.x + 18, y: p.y + 18), in: ctx, subtle: false) }

        // İmleç halkası
        let tool = settings.activeTool
        if tool.showsRing {
            let tip: CGPoint? = optionDown ? (lastPointerView ?? penView ?? hoverPoint) : hoverPoint
            if let p = tip {
                let r = max(CGFloat(settings.current.size) / 2, 1.5)
                let ring = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                ctx.setLineWidth(1)
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
                ctx.strokeEllipse(in: ring.insetBy(dx: -1, dy: -1))
                ctx.setStrokeColor(CGColor(gray: 0.2, alpha: 0.7))
                ctx.strokeEllipse(in: ring)
                if optionDown && tool.usesColor {
                    ctx.setFillColor(settings.current.color.cg.copy(alpha: 0.35) ?? settings.current.color.cg)
                    ctx.fillEllipse(in: ring)
                }
            }
        } else if optionDown, let p = lastPointerView ?? penView ?? hoverPoint {
            // Seç/dilimle/damlalık: kalem ucunu küçük artı ile göster
            ctx.setStrokeColor(CGColor(gray: 0.15, alpha: 0.8)); ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: p.x - 7, y: p.y)); ctx.addLine(to: CGPoint(x: p.x + 7, y: p.y))
            ctx.move(to: CGPoint(x: p.x, y: p.y - 7)); ctx.addLine(to: CGPoint(x: p.x, y: p.y + 7))
            ctx.strokePath()
        }
    }

    private func drawTag(_ t: String, at p: CGPoint, in ctx: CGContext, subtle: Bool) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                                                    .foregroundColor: subtle ? Theme.text : NSColor.white]
        let s = NSAttributedString(string: t, attributes: attrs)
        let sz = s.size()
        let r = CGRect(x: p.x - sz.width / 2 - 6, y: p.y - sz.height / 2 - 3, width: sz.width + 12, height: sz.height + 6)
        let path = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        (subtle ? NSColor(white: 1, alpha: 0.85) : Theme.accent).setFill()
        path.fill()
        if subtle { NSColor(white: 0, alpha: 0.1).setStroke(); path.stroke() }
        s.draw(at: CGPoint(x: r.minX + 6, y: r.minY + 3))
    }

    // MARK: Görsel içe aktarma

    func importImage(data: Data, pixelSize: CGSize, name: String) {
        let maxSide: CGFloat = 600 / zoom
        var w = pixelSize.width / 2, h = pixelSize.height / 2
        let f = min(1, maxSide / max(w, h))
        w *= f; h *= f
        let c = toCanvas(CGPoint(x: bounds.midX, y: bounds.midY))
        let item = ImageItem(data: data, rect: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
        doc.mutate { st in
            var l = Layer(name: "Referans: \(name)")
            l.images = [item]
            l.opacity = 1
            st.layers.insert(l, at: 0)          // en alta: üzerine çizilebilsin
            st.active = min(st.active + 1, st.layers.count - 1)
        }
        selection = [item.id]
        settings.activeTool = .select
    }
}

private extension CGColor {
    var nsColor: NSColor { NSColor(cgColor: self) ?? .white }
}
