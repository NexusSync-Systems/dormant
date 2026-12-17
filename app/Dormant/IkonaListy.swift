import AppKit
import Observation

/// Ikona v liště: šablona z katalogu, takže si barvu podle lišty určí systém.
/// Při běžící akci pulzuje průhledností. Popisek lišty SwiftUI převádí na
/// obrázek a `.opacity` s animací na něm nefunguje, proto se kreslí sem.
@Observable
final class IkonaListy {
    private(set) var ztlumena = false
    @ObservationIgnored private var casovac: Timer?

    static let plna = obrazek(kryti: 1)
    static let slaba = obrazek(kryti: 0.4)

    var obrazek: NSImage { ztlumena ? Self.slaba : Self.plna }

    func pulzuj(_ bezi: Bool) {
        casovac?.invalidate()
        casovac = nil
        ztlumena = bezi
        // Při omezeném pohybu zůstane jen ztlumená.
        guard bezi, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.ztlumena.toggle() }
        RunLoop.main.add(t, forMode: .common)
        casovac = t
    }

    static func obrazek(kryti: CGFloat, zdroj: NSImage? = NSImage(named: "MenuBarIcon")) -> NSImage {
        let velikost = NSSize(width: 18, height: 18)
        let vysledek = NSImage(size: velikost, flipped: false) { ram in
            zdroj?.draw(in: ram, from: .zero, operation: .sourceOver, fraction: kryti)
            return true
        }
        vysledek.isTemplate = true
        return vysledek
    }
}
