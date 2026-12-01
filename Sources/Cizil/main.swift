import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.appearance = NSAppearance(named: .aqua)

func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let it = NSMenuItem()
    let m = NSMenu(title: title)
    items.forEach(m.addItem)
    it.submenu = m
    return it
}
func item(_ t: String, _ a: Selector, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
    let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
    i.keyEquivalentModifierMask = mods
    return i
}

typealias A = AppDelegate
let mainMenu = NSMenu()
mainMenu.addItem(menu("Çizil", [
    item("Çizil'i Gizle", #selector(NSApplication.hide(_:)), "h"),
    .separator(),
    item("Çizil'den Çık", #selector(NSApplication.terminate(_:)), "q"),
]))
let exportMenu = menu("Dışa Aktar", [
    item("PNG…", #selector(A.exportPNG), "e"),
    item("JPG…", #selector(A.exportJPG)),
    item("PDF…", #selector(A.exportPDF)),
    item("SVG…", #selector(A.exportSVG)),
    .separator(),
    item("Çizil belgesi (.cizil)…", #selector(A.exportCizil), "s", [.command, .shift]),
])
exportMenu.title = "Dışa Aktar"
mainMenu.addItem(menu("Dosya", [
    item("Yeni Çizim", #selector(A.newDocument), "n"),
    item("Galeri", #selector(A.showGallery), "g", [.command, .shift]),
    item("Aç…", #selector(A.openFile), "o"),
    .separator(),
    item("Kaydet", #selector(A.saveNow), "s"),
    item("Yeniden Adlandır…", #selector(A.renameDocument)),
    .separator(),
    item("Görsel İçe Aktar…", #selector(A.importImage), "i"),
    exportMenu,
]))
mainMenu.addItem(menu("Düzen", [
    item("Geri Al", #selector(A.undo), "z"),
    item("Yinele", #selector(A.redo), "z", [.command, .shift]),
    .separator(),
    item("Tümünü Seç", #selector(A.selectAll), "a"),
    item("Seçimi Bırak", #selector(A.deselect), "a", [.command, .shift]),
    item("Bu Renktekilerin Hepsini Seç", #selector(A.selectSameColor)),
    item("Bu Araçtakilerin Hepsini Seç", #selector(A.selectSameTool)),
    item("Bu Katmandakilerin Hepsini Seç", #selector(A.selectSameLayer)),
    .separator(),
    item("Çoğalt", #selector(A.duplicate), "d"),
    item("Sil", #selector(A.deleteSelection)),
    item("Yatay Aynala", #selector(A.flipH)),
    item("Dikey Aynala", #selector(A.flipV)),
    item("90° Döndür", #selector(A.rotate90), "r"),
    item("Geçerli Rengi Uygula", #selector(A.applyColor)),
    item("Geçerli Aracı Uygula", #selector(A.applyTool)),
    item("Yeni Katmana Taşı", #selector(A.extract)),
    .separator(),
    item("Kanvası Temizle", #selector(A.clearCanvas), "\u{8}", [.command]),
]))
mainMenu.addItem(menu("Görünüm", [
    item("Yakınlaştır", #selector(A.zoomIn), "+"),
    item("Uzaklaştır", #selector(A.zoomOut), "-"),
    item("%100 ve Ortala", #selector(A.resetView), "0"),
    item("Tümünü Sığdır", #selector(A.fitAll), "9"),
    .separator(),
    item("Araç Paneli", #selector(A.togglePanel), "t"),
    item("Katmanlar", #selector(A.toggleLayers), "l"),
]))
let windowItem = menu("Pencere", [
    item("Küçült", #selector(NSWindow.performMiniaturize(_:)), "m"),
    item("Tam Ekran", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
])
mainMenu.addItem(windowItem)
app.windowsMenu = windowItem.submenu
app.mainMenu = mainMenu

app.run()
