import XCTest
import SwiftUI
import AppKit

// Přístupnost (scénář 12: „VoiceOver projde menu“).
//
// Vykreslený strom pro VoiceOver se z testu přečíst nedá — SwiftUI ho na
// macOS postaví teprve, když se připojí odečítač obrazovky, takže
// `accessibilityChildren()` u `NSHostingView` mimo obrazovku nic nevrací.
// Proto se hlídá zdroj: **u každé ikony v UI musí být popisek, nebo musí
// být z VoiceOveru výslovně skrytá.** Bez toho odečítač přečte „image“
// a uživatel se nedozví nic. Jak to zní naživo, musí posoudit VoiceOver —
// tenhle test jen brání tomu, aby se ikona bez popisku přidala znovu.

final class PristupnostTests: XCTestCase {
    /// Kořen složky `app` — testy běží z checkoutu, tak se zdroje vezmou od sebe.
    private var korenApp: URL {
        URL(fileURLWithPath: #filePath)      // app/Tests/PristupnostTests.swift
            .deletingLastPathComponent()     // app/Tests
            .deletingLastPathComponent()     // app
    }

    /// Soubory s UI: pohledy a scéna aplikace.
    private func zdrojeUI() throws -> [URL] {
        let fm = FileManager.default
        let pohledy = korenApp.appendingPathComponent("Dormant/Pohledy")
        let soubory = try fm.contentsOfDirectory(at: pohledy, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThanOrEqual(soubory.count, 8, "pohledy se nenašly, cesta se rozbila")
        return soubory + [korenApp.appendingPathComponent("Dormant/DormantApp.swift")]
    }

    /// Řádky, ve kterých se u ikony hledá popisek: od ikony po prázdný
    /// řádek (dál už je jiný prvek), nejvýš 20 řádků.
    private func okolo(_ radky: [String], od: Int) -> String {
        var konec = od
        while konec + 1 < radky.count, konec - od < 20,
              !radky[konec + 1].trimmingCharacters(in: .whitespaces).isEmpty {
            konec += 1
        }
        return radky[od...konec].joined(separator: "\n")
    }

    func testKazdaIkonaMaPopisekNeboJeSkryta() throws {
        var ikon = 0
        var bezPopisku: [String] = []

        for soubor in try zdrojeUI() {
            let radky = try String(contentsOf: soubor, encoding: .utf8)
                .components(separatedBy: "\n")
            for (i, radek) in radky.enumerated() where radek.contains("Image(systemName:") || radek.contains("Image(nsImage:") {
                ikon += 1
                let blok = okolo(radky, od: i)
                let osetrena = blok.contains("accessibilityLabel(")
                    || blok.contains("accessibilityHidden(")
                if !osetrena {
                    bezPopisku.append("\(soubor.lastPathComponent):\(i + 1) "
                                      + radek.trimmingCharacters(in: .whitespaces))
                }
            }
        }

        XCTAssertGreaterThan(ikon, 10, "ikony se nenašly, test by nic nehlídal")
        XCTAssertTrue(bezPopisku.isEmpty,
                      "ikona bez popisku pro VoiceOver (přidej .accessibilityLabel(…), "
                      + "nebo .accessibilityHidden(true), když je jen ozdoba):\n"
                      + bezPopisku.joined(separator: "\n"))
    }

    /// Ikona v liště má popisek v každém stavu — je to jediný ovládací
    /// prvek, přes který se uživatel k aplikaci dostane.
    func testIkonaVListeMaPopisVKazdemStavu() throws {
        XCTAssertFalse(Formatovani.popisIkony(nil).isEmpty)
        for pocet in [0, 1, 3] {
            let stav = Stav(generatedAt: Date(),
                            projects: (0..<pocet).map {
                                Projekt(name: "p\($0)", path: "/Users/test/Projects/p\($0)",
                                        state: .brzy, sleepsInDays: 1)
                            })
            let popis = Formatovani.popisIkony(stav)
            XCTAssertFalse(popis.isEmpty, "ikona v liště bez popisku")
            if pocet > 0 {
                XCTAssertTrue(popis.contains("\(pocet)"),
                              "popisek neříká, kolik projektů čeká: \(popis)")
            }
        }
    }
}
