import XCTest

// Rozbor skutečných výstupů `dormant`. Fixtures jsou zachycené v dočasném HOME
// (viz CLAUDE.md), takže testy kontrolují formát, který CLI opravdu vypisuje.

final class AkceTests: XCTestCase {

    private func text(_ nazev: String, _ priponaSoucastiJmena: Bool = true) throws -> String {
        let balicek = Bundle(for: Self.self)
        let casti = nazev.split(separator: ".")
        guard let u = balicek.url(forResource: String(casti[0]),
                                  withExtension: String(casti[1])) else {
            XCTFail("chybí fixture \(nazev)"); throw ChybaCLI.nenalezen
        }
        return try String(contentsOf: u, encoding: .utf8)
    }

    // MARK: - Plán uspání (5.3)

    func testPlanZeZkousky() throws {
        let p = PlanUspani.rozeber(try text("vystup-plan.txt"), kod: 0)
        XCTAssertTrue(p.jdeUspat)
        XCTAssertEqual(p.nazev, "cisty")
        XCTAssertEqual(p.url, "/Users/test/sandbox/gh/cisty.git")
        XCTAssertEqual(p.vetev, "main")
        XCTAssertNil(p.vysledek, "zkouška nic neuspí")

        XCTAssertEqual(p.radky.map(\.popis),
                       ["celkem na disku", "build/závislosti", "kód + .git", "lokální soubory"])
        let podle = Dictionary(uniqueKeysWithValues: p.radky.map { ($0.popis, $0) })
        XCTAssertEqual(podle["celkem na disku"]?.hodnota, "468 KB")
        XCTAssertNil(podle["celkem na disku"]?.poznamka)
        XCTAssertEqual(podle["build/závislosti"]?.hodnota, "300 KB")
        XCTAssertEqual(podle["build/závislosti"]?.poznamka, "smažu hned")
        XCTAssertEqual(podle["kód + .git"]?.poznamka, "je na GitHubu")
        XCTAssertEqual(podle["lokální soubory"]?.hodnota, "2 položek, 8 KB")
        XCTAssertEqual(podle["lokální soubory"]?.poznamka, "do trezoru")
    }

    func testPlanVypiseKliceJmenem() throws {
        let p = PlanUspani.rozeber(try text("vystup-plan.txt"), kod: 0)
        XCTAssertEqual(p.klice, [".env", "podpis.jks"],
                       "klíče musí být vidět jmenovitě (scénář 4)")
        XCTAssertTrue(p.karantena?.hasPrefix("7 dní") == true)
    }

    func testBlokovanoMaDuvodyANejdeUspat() throws {
        let p = PlanUspani.rozeber(try text("vystup-blokovano.txt"), kod: 2)
        XCTAssertFalse(p.jdeUspat, "kód 2 znamená blokováno")
        XCTAssertEqual(p.nazev, "blokovany")
        XCTAssertEqual(p.duvody.count, 2)
        XCTAssertTrue(p.duvody[0].contains("necommitnuté"))
        XCTAssertTrue(p.duvody[1].contains("stash"))
        XCTAssertTrue(p.klice.isEmpty)
        XCTAssertTrue(p.radky.isEmpty)
    }

    func testVysledekPoUspani() throws {
        let p = PlanUspani.rozeber(try text("vystup-uspano.txt"), kod: 0)
        XCTAssertTrue(p.jdeUspat)
        let vysledek = try XCTUnwrap(p.vysledek)
        XCTAssertTrue(vysledek.contains("Uvolněno hned 300 KB"))
        XCTAssertTrue(vysledek.contains("168 KB po 7 dnech karantény"))
        XCTAssertEqual(p.klice, [".env", "podpis.jks"])
        XCTAssertTrue(p.poznamky.contains { $0.contains("shrnutí") },
                      "poznámka o připraveném shrnutí: \(p.poznamky)")
    }

    func testPlanBezKlicuAKarenteny() {
        let vystup = """
        📦 holy  (git@github.com:a/b.git)
           celkem na disku:      100 KB
           build/závislosti:     0 KB  → smažu hned
        """
        let p = PlanUspani.rozeber(vystup, kod: 0)
        XCTAssertEqual(p.nazev, "holy")
        XCTAssertEqual(p.url, "git@github.com:a/b.git")
        XCTAssertNil(p.vetev)
        XCTAssertTrue(p.klice.isEmpty)
        XCTAssertNil(p.karantena)
        XCTAssertEqual(p.radky.count, 2)
    }

    func testPrazdnyVystupNespadne() {
        let p = PlanUspani.rozeber("", kod: 0)
        XCTAssertTrue(p.jdeUspat)
        XCTAssertEqual(p.nazev, "")
        XCTAssertTrue(p.radky.isEmpty)
    }

    // MARK: - Probuzení (5.4)

    func testProbuzeniZKarenteny() throws {
        let v = VysledekProbuzeni.rozeber(try text("vystup-probuzeno.txt"))
        XCTAssertTrue(v.zKarenteny, "průběh se píše podle toho, odkud se vrací")
        XCTAssertEqual(v.nazev, "cisty")
        XCTAssertEqual(v.vraceneKlice, [".env", "podpis.jks"])
        XCTAssertEqual(v.zavislosti,
                       "cd \"/Users/test/Projects/cisty\" && npm install")
        let shrnuti = try XCTUnwrap(v.shrnuti)
        XCTAssertTrue(shrnuti.contains("**Stav:**"))
        XCTAssertTrue(shrnuti.contains("dopsat testy"))
        XCTAssertFalse(shrnuti.hasPrefix("   "), "odsazení z výpisu se odstraní")
    }

    func testShrnutiNactenePredemMaPrednost() throws {
        let v = VysledekProbuzeni.rozeber(try text("vystup-probuzeno.txt"),
                                          shrnutiPredem: "# Moje shrnutí")
        XCTAssertEqual(v.shrnuti, "# Moje shrnutí",
                       "shrnutí se čte ze souboru před probuzením (5.4)")
    }

    func testProbuzeniZGitHubuBezShrnuti() {
        let vystup = """
        ☀️  Probouzím velky z GitHubu…
           GitHub je dál než při uspání (byl abc1234, teď def5678)
        ✅ velky je zpět v /Users/test/Projects/velky
        """
        let v = VysledekProbuzeni.rozeber(vystup)
        XCTAssertFalse(v.zKarenteny)
        XCTAssertEqual(v.nazev, "velky")
        XCTAssertNil(v.shrnuti)
        XCTAssertNil(v.zavislosti)
        XCTAssertTrue(v.zpravy.contains { $0.contains("GitHub je dál") })
    }

    // MARK: - Chyby

    func testCiziSouborJeChybaSPopisem() throws {
        // `probud` skončí kódem 1 a text chyby se musí dostat do UI (scénář 7).
        let chyby = try text("vystup-cizi-soubor.txt")
        let chyba = ChybaCLI.nenulovyKod(prikaz: "probud", kod: 1, chyby: chyby)
        let popis = try XCTUnwrap(chyba.errorDescription)
        XCTAssertTrue(popis.contains("cizí soubory"))
        XCTAssertTrue(popis.contains("cizi.txt"))
    }

    func testPopisCasovehoLimitu() throws {
        let chyba = ChybaCLI.casovyLimit(prikaz: "probud", limit: 900)
        let popis = try XCTUnwrap(chyba.errorDescription)
        XCTAssertTrue(popis.contains("probud"))
        XCTAssertTrue(popis.contains("900"))
    }

    // MARK: - Markdown shrnutí

    func testShrnutiZeSouboruSeNactePredProbuzenim() throws {
        let balicek = Bundle(for: Self.self)
        let u = try XCTUnwrap(balicek.url(forResource: "shrnuti", withExtension: "md"))
        let cli = DormantCLI(domov: NSTemporaryDirectory())
        let text = try XCTUnwrap(cli.shrnutiZeSouboru(u.path))
        XCTAssertTrue(text.contains("Kde jsem skončil"))
        XCTAssertNil(cli.shrnutiZeSouboru(nil))
        XCTAssertNil(cli.shrnutiZeSouboru(""))
        XCTAssertNil(cli.shrnutiZeSouboru("/neexistuje/shrnuti.md"))
    }
}
