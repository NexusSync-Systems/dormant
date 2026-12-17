import XCTest
import SwiftUI
import AppKit

// Okna akcí a Nastavení. Aplikace je LSUIElement, takže okno, které
// se neukáže nahoře, vypadá jako že se po kliknutí nic nestalo —
// právě tak se chovala scéna `Settings` se `SettingsLink`. Tyhle testy
// hlídají, že okno vznikne a je vidět, že druhé kliknutí nezaloží další
// a že se po zavření zapomene. Aktivace se v testech vypíná, aby okno
// nesebralo uživateli klávesnici.

@MainActor
final class OknaTests: XCTestCase {

    /// Okno pro test, vždy s vlastním id i titulkem (zavřená okna
    /// zůstávají v `NSApp.windows`, protože se neuvolňují).
    private func noveId() -> (String, String) {
        let id = "test-" + UUID().uuidString
        return (id, "Okno " + id)
    }

    private func oknaSTitulkem(_ titulek: String) -> [NSWindow] {
        NSApp.windows.filter { $0.title == titulek }
    }

    /// Odkazy do Nastavení systému musí systém umět otevřít — překlep ve
    /// schématu by jinak jen tiše neudělal nic. Hlídá schéma, ne to,
    /// který panel se nakonec ukáže.
    func testOdkazyDoNastaveniSystemuJdouOtevrit() throws {
        for adresa in Externi.adresyPrihlaseni + Externi.adresyOznameni {
            let u = try XCTUnwrap(URL(string: adresa), "neplatná adresa \(adresa)")
            XCTAssertNotNil(NSWorkspace.shared.urlForApplication(toOpen: u),
                            "systém neumí otevřít \(adresa)")
        }
    }

    func testOknoVznikneAJeVidet() {
        let (id, titulek) = noveId()
        defer { Okna.spolecna.zavri(id: id) }

        Okna.spolecna.otevri(id: id, titulek: titulek, sirka: 500, vyska: 440,
                             aktivovat: false) { Text("obsah") }

        XCTAssertTrue(Okna.spolecna.jeOtevrene(id))
        let okna = oknaSTitulkem(titulek)
        XCTAssertEqual(okna.count, 1)
        XCTAssertEqual(okna.first?.isVisible, true,
                       "okno, které není vidět, vypadá jako že se nic nestalo")
        XCTAssertEqual(okna.first?.contentView?.frame.size,
                       NSSize(width: 500, height: 440))
    }

    func testDruheOtevreniNezdvoji() {
        let (id, titulek) = noveId()
        defer { Okna.spolecna.zavri(id: id) }

        for _ in 1...3 {
            Okna.spolecna.otevri(id: id, titulek: titulek, aktivovat: false) {
                Text("obsah")
            }
        }
        XCTAssertEqual(oknaSTitulkem(titulek).count, 1,
                       "další kliknutí má zvednout stávající okno, ne otevřít nové")
    }

    func testZavreneOknoSeZapomene() {
        let (id, titulek) = noveId()
        Okna.spolecna.otevri(id: id, titulek: titulek, aktivovat: false) {
            Text("obsah")
        }
        XCTAssertTrue(Okna.spolecna.jeOtevrene(id))

        Okna.spolecna.zavri(id: id)
        // Zapomenutí jde přes NSWindow.willCloseNotification na hlavní
        // frontě, takže se musí nechat protočit smyčka.
        let doslo = expectation(description: "okno se zapomene")
        DispatchQueue.main.async { doslo.fulfill() }
        wait(for: [doslo], timeout: 2)

        XCTAssertFalse(Okna.spolecna.jeOtevrene(id))
        XCTAssertEqual(oknaSTitulkem(titulek).first?.isVisible, false)

        // A po zavření se dá otevřít znovu.
        Okna.spolecna.otevri(id: id, titulek: titulek, aktivovat: false) {
            Text("obsah")
        }
        XCTAssertTrue(Okna.spolecna.jeOtevrene(id))
        Okna.spolecna.zavri(id: id)
    }

    func testIkonaVDockuJenSOtevrenymOknem() {
        XCTAssertEqual(Okna.zasadaDocku(pocetOken: 0), .accessory)
        XCTAssertEqual(Okna.zasadaDocku(pocetOken: 1), .regular)
        XCTAssertEqual(Okna.zasadaDocku(pocetOken: 3), .regular)
    }
}
