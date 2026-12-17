import SwiftUI
import AppKit

// Menu v liště je malé okno, které se zavírá kliknutím vedle, takže plán
// uspání a „Kde jsi skončil“ dostanou vlastní okna (zadání 5.3 a 5.4 to
// připouští). Používat jen z hlavního vlákna.

final class Okna {
    static let spolecna = Okna()
    private var okna: [String: NSWindow] = [:]
    /// Okno, které nepatří nám (Sparkle s aktualizací), ale musí jít najít stejně.
    private var cizeOkno = false

    /// `aktivovat` vypínají jen testy, aby okno nesebralo uživateli klávesnici.
    func otevri<V: View>(id: String, titulek: String,
                         sirka: CGFloat = 480, vyska: CGFloat = 440,
                         aktivovat: Bool = true,
                         priZavreni: (() -> Void)? = nil,
                         @ViewBuilder obsah: () -> V) {
        if let existujici = okna[id] {
            existujici.makeKeyAndOrderFront(nil)
            if aktivovat { NSApp.activate(ignoringOtherApps: true) }
            return
        }
        let okno = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: sirka, height: vyska),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        okno.title = titulek
        okno.isReleasedWhenClosed = false
        okno.contentViewController = NSHostingController(rootView: obsah())
        okno.setContentSize(NSSize(width: sirka, height: vyska))
        okno.center()
        okna[id] = okno
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: okno, queue: .main
        ) { [weak self] _ in
            self?.okna.removeValue(forKey: id)
            self?.nastavDock()
            priZavreni?()
        }
        nastavDock()
        okno.makeKeyAndOrderFront(nil)
        if aktivovat { NSApp.activate(ignoringOtherApps: true) }
    }

    func zavri(id: String) {
        okna[id]?.close()
    }

    /// Dokud je otevřené okno, má Dormant ikonu v Docku a v ⌘Tab, aby se okno
    /// dalo najít. Po zavření posledního zůstane jen ikona v liště (LSUIElement).
    static func zasadaDocku(pocetOken: Int) -> NSApplication.ActivationPolicy {
        pocetOken > 0 ? .regular : .accessory
    }

    private func nastavDock() {
        // Jen ve skutečné aplikaci — testy běží v xctest a ikonu do Docku nepatří.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let zasada = Self.zasadaDocku(pocetOken: okna.count + (cizeOkno ? 1 : 0))
        guard NSApp.activationPolicy() != zasada else { return }
        NSApp.setActivationPolicy(zasada)
        if zasada == .regular { NSApp.activate(ignoringOtherApps: true) }
    }

    /// Sparkle ukazuje okno s aktualizací: do Docku a dopředu, jako naše okna.
    func cizeOknoOtevreno(_ otevreno: Bool) {
        cizeOkno = otevreno
        nastavDock()
        if otevreno { NSApp.activate(ignoringOtherApps: true) }
    }

    /// Je okno s tímhle id otevřené?
    func jeOtevrene(_ id: String) -> Bool { okna[id] != nil }
}

/// Otevírání projektu v cizích aplikacích. Aplikace tím nic nemění.
enum Externi {
    static let vsCode: URL? = najdi([
        "com.microsoft.VSCode", "com.visualstudio.code.oss", "com.vscodium",
    ])

    static let terminal: URL? = najdi([
        "com.googlecode.iterm2", "com.apple.Terminal",
    ])

    private static func najdi(_ idecka: [String]) -> URL? {
        for id in idecka {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u }
        }
        return nil
    }

    static func otevri(cesta: String, aplikace: URL?) {
        guard let aplikace else { return }
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: cesta)], withApplicationAt: aplikace,
            configuration: NSWorkspace.OpenConfiguration())
    }

    static func veFinderu(_ cesta: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: cesta)])
    }

    /// Nastavení systému → Obecné → Položky při přihlášení (scénář 11).
    static let adresyPrihlaseni = [
        "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
        "x-apple.systempreferences:com.apple.preferences.users",
    ]

    /// Nastavení systému → Oznámení. Když systém notifikace jednou odmítne,
    /// aplikace se už znovu zeptat nemůže — zapnout je jde jen tady.
    static let adresyOznameni = [
        "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
        "x-apple.systempreferences:com.apple.preference.notifications",
    ]

    static func polozkyPrihlaseni() { otevriPrvni(adresyPrihlaseni) }

    static func oznameni() { otevriPrvni(adresyOznameni) }

    private static func otevriPrvni(_ adresy: [String]) {
        for a in adresy {
            if let u = URL(string: a), NSWorkspace.shared.open(u) { return }
        }
    }

    static func zkopiruj(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Jednoduché zobrazení Markdownu ze shrnutí — nadpisy, odrážky, tučné a kurzíva.
struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, radek in
                radekPohled(radek)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func radekPohled(_ radek: String) -> some View {
        let orez = radek.trimmingCharacters(in: .whitespaces)
        if orez.isEmpty {
            Color.clear.frame(height: 5)
        } else if orez.hasPrefix("### ") {
            Text(inline(String(orez.dropFirst(4)))).font(.subheadline).bold()
        } else if orez.hasPrefix("## ") {
            Text(inline(String(orez.dropFirst(3)))).font(.headline)
        } else if orez.hasPrefix("# ") {
            Text(inline(String(orez.dropFirst(2)))).font(.title3).bold()
        } else if orez.hasPrefix("- ") || orez.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundStyle(.secondary)
                Text(inline(String(orez.dropFirst(2))))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(inline(orez)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s)) ?? AttributedString(s)
    }
}
