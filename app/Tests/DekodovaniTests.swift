import XCTest

// Dekódování `dormant stav --json`. Fixtures v Tests/Fixtures jsou skutečné
// výstupy CLI z tests/test_cli.sh (KEEP=1) plus ručně zkažené případy.

final class DekodovaniTests: XCTestCase {

    private func fixture(_ nazev: String) throws -> Stav {
        let balicek = Bundle(for: Self.self)
        guard let u = balicek.url(forResource: nazev, withExtension: "json") else {
            XCTFail("chybí fixture \(nazev).json"); throw ChybaCLI.nenalezen
        }
        return try Stav.zJSON(try Data(contentsOf: u))
    }

    // MARK: - Skutečný výstup CLI

    func testPlnyStavMaVsechnyStavy() throws {
        let s = try fixture("stav-plny")
        XCTAssertEqual(s.version, "1.1.0")
        XCTAssertNotNil(s.generatedAt)
        XCTAssertEqual(s.settings.staleDays, 30)
        XCTAssertEqual(s.settings.warnDays, 3)
        XCTAssertEqual(s.settings.quarantineDays, 7)
        XCTAssertFalse(s.settings.aiSummary, "testy běží s AI_SUMMARY=0")
        XCTAssertEqual(s.settings.roots, ["/Users/test/Projects"])
        XCTAssertEqual(s.projects.count, 6)

        let podleJmena = Dictionary(uniqueKeysWithValues: s.projects.map { ($0.name, $0) })
        XCTAssertEqual(podleJmena["aktivni"]?.state, .spi)
        XCTAssertEqual(podleJmena["app"]?.state, .aktivni)
        XCTAssertEqual(podleJmena["chraneny"]?.state, .chraneny)
        XCTAssertEqual(podleJmena["skoro"]?.state, .brzy)
        XCTAssertEqual(podleJmena["velky"]?.state, .zastaraly)
        // „stary“ testy na konci probudily, takže je zase aktivní.
        XCTAssertEqual(podleJmena["stary"]?.state, .aktivni)
    }

    func testUvolneneMisto() throws {
        let s = try fixture("stav-plny")
        XCTAssertEqual(s.freedKB, 3144)
        let podleJmena = Dictionary(uniqueKeysWithValues: s.projects.map { ($0.name, $0) })
        XCTAssertEqual(podleJmena["aktivni"]?.originalKB, 3300)
        XCTAssertNil(podleJmena["app"]?.originalKB, "bdělý projekt velikost před uspáním nemá")

        // Výstup starší verze pole nemá: nic se nezobrazí, nic nespadne.
        let stary = try fixture("stav-chybejici-pole")
        XCTAssertNil(stary.freedKB)
    }

    func testSpiciProjektMaCasAKarantenu() throws {
        let s = try fixture("stav-plny")
        let spici = try XCTUnwrap(s.spici.first)
        XCTAssertEqual(spici.name, "aktivni")
        XCTAssertNotNil(spici.sleptAt, "uspaný projekt musí mít čas uspání")
        XCTAssertTrue(spici.inQuarantine)
        XCTAssertNotNil(spici.quarantineUntil)
        // Testy běží bez Ollamy, takže shrnutí není — a to je platný stav (4.4).
        XCTAssertNil(spici.summaryPath)
    }

    func testSpiciProjektSeShrnutim() throws {
        let s = try fixture("stav-spici-se-shrnutim")
        let p = try XCTUnwrap(s.spici.first)
        XCTAssertEqual(p.summaryPath, "/Users/test/Projects/spici-s-shrnutim/DORMANT.md")
        XCTAssertFalse(p.inQuarantine, "karanténa 0 dní znamená mazat hned")
        XCTAssertNil(p.quarantineUntil)
        XCTAssertEqual(p.webovaAdresa?.absoluteString, "https://github.com/Zdenekdi/spici")
    }

    func testBrzyKUspaniMaLhutu() throws {
        let s = try fixture("stav-plny")
        let brzy = try XCTUnwrap(s.projects.first { $0.name == "skoro" })
        XCTAssertNotNil(brzy.sleepsInDays, "u soon musí být za kolik dní")
    }

    func testRychlyStavNemaVelikostiBdelych() throws {
        let s = try fixture("stav-rychly")
        for p in s.projects where p.state != .spi {
            XCTAssertNil(p.sizeKB, "u bdělého projektu \(p.name) má být sizeKB null")
        }
        // Uspaný projekt velikost má — je to velikost rezervované složky.
        XCTAssertNotNil(s.spici.first?.sizeKB)
    }

    func testNastaveniProAplikaci() throws {
        let s = try fixture("stav-plny")
        XCTAssertTrue(s.settings.autoApply)
        XCTAssertFalse(s.settings.notify, "testy běží s NOTIFY=0")
        XCTAssertEqual(s.settings.preciousMaxMB, 200)
        XCTAssertEqual(s.settings.exclude, ["_archive"])
    }

    func testNastaveniAI() throws {
        let s = try fixture("stav-plny")
        XCTAssertEqual(s.settings.ollamaUrl, "http://localhost:11434")
        XCTAssertEqual(s.settings.ollamaModel, "testmodel:1b")
        XCTAssertEqual(s.settings.obsidianDir, "/Users/test/Vault/Dormant")
    }

    func testDuvodOchrany() throws {
        let s = try fixture("stav-plny")
        let chraneny = try XCTUnwrap(s.chranene.first)
        XCTAssertEqual(chraneny.protectedBy, .seznam)
        XCTAssertTrue(try XCTUnwrap(chraneny.protectedBy).jdeZrusit)

        for p in s.projects where p.state != .chraneny {
            XCTAssertNil(p.protectedBy, "\(p.name) chráněný není")
        }
    }

    func testDuvodyOchranyKtereNejdouZrusit() {
        XCTAssertEqual(DuvodOchrany(raw: "keep"), .souborKeep)
        XCTAssertFalse(DuvodOchrany.souborKeep.jdeZrusit)
        XCTAssertEqual(DuvodOchrany(raw: "pattern"), .vzor)
        XCTAssertFalse(DuvodOchrany.vzor.jdeZrusit)
        XCTAssertEqual(DuvodOchrany(raw: "neco-noveho"), .jiny("neco-noveho"))
        XCTAssertFalse(DuvodOchrany.jiny("x").jdeZrusit)
        XCTAssertNil(DuvodOchrany(raw: nil))
        XCTAssertNil(DuvodOchrany(raw: ""))
    }

    // MARK: - Tolerance (4.4)

    func testChybejiciPoleNevadi() throws {
        let s = try fixture("stav-chybejici-pole")
        XCTAssertEqual(s.version, "1.2.0")
        XCTAssertNil(s.generatedAt)
        XCTAssertEqual(s.quarantineKB, 0, "chybějící quarantineKB je 0")
        XCTAssertEqual(s.settings.staleDays, 30, "chybějící settings mají výchozí hodnoty")
        XCTAssertTrue(s.settings.autoApply, "chybějící autoApply je zapnuté")
        XCTAssertTrue(s.settings.notify)
        XCTAssertNil(s.settings.preciousMaxMB)
        XCTAssertTrue(s.settings.exclude.isEmpty)
        XCTAssertEqual(s.settings.ollamaUrl, "", "chybějící ollamaUrl je prázdné")
        XCTAssertEqual(s.settings.ollamaModel, "", "prázdné = automaticky")
        XCTAssertEqual(s.settings.obsidianDir, "", "prázdné = Obsidian vypnutý")
        XCTAssertEqual(s.projects.count, 3)

        // Jméno se doplní z cesty.
        let jenCesta = try XCTUnwrap(s.projects.first)
        XCTAssertEqual(jenCesta.name, "jen-cesta")
        XCTAssertEqual(jenCesta.state, .neznamy(""), "chybějící stav je neznámý")
        XCTAssertFalse(jenCesta.inQuarantine)

        let nully = try XCTUnwrap(s.projects.last)
        XCTAssertEqual(nully.name, "null-vsude")
        XCTAssertNil(nully.sizeKB)
        XCTAssertNil(nully.lastActivity)
        XCTAssertFalse(nully.inQuarantine, "null u inQuarantine je false")
    }

    func testNeznamyStavSeZachova() throws {
        let s = try fixture("stav-neznamy-stav")
        let zmrazeny = try XCTUnwrap(s.projects.first { $0.name == "zmrazeny" })
        XCTAssertEqual(zmrazeny.state, .neznamy("frozen"))
        XCTAssertTrue(zmrazeny.state.jeNeznamy)
        XCTAssertEqual(zmrazeny.state.nazev, "Neznámý")
        XCTAssertEqual(s.neznameStavy.map(\.name), ["spatne-typy", "zmrazeny"])
    }

    func testUcetProjektu() throws {
        let json = #"{"projects":[{"path":"/a","state":"active","account":"github.com/ja"},{"path":"/b","account":null},{"path":"/c"}]}"#
        XCTAssertEqual(try Stav.zJSON(Data(json.utf8)).projects.map(\.account), ["github.com/ja", nil, nil])
    }

    func testVadnyProjektSePreskoci() throws {
        let s = try fixture("stav-neznamy-stav")
        // Projekt bez cesty i prvek, který není objekt, se zahodí;
        // zbytek seznamu se přečte.
        XCTAssertEqual(s.projects.count, 3)
        XCTAssertFalse(s.projects.contains { $0.name == "bez-cesty-se-preskoci" })
        XCTAssertTrue(s.projects.contains { $0.name == "normalni" })
    }

    func testSpatneTypySePrepnouNaVychozi() throws {
        let s = try fixture("stav-neznamy-stav")
        let p = try XCTUnwrap(s.projects.first { $0.name == "spatne-typy" })
        XCTAssertEqual(p.state, .neznamy(""), "číslo místo stavu je neznámý stav")
        XCTAssertNil(p.idleDays, "text místo čísla se zahodí")
        XCTAssertNil(p.sizeKB)
        XCTAssertFalse(p.inQuarantine, "text místo bool je false")
    }

    func testPrazdnySeznam() throws {
        let s = try fixture("stav-prazdny")
        XCTAssertTrue(s.projects.isEmpty)
        XCTAssertEqual(s.pocetBdelych, 0)
        XCTAssertEqual(s.pocetSpicich, 0)
        XCTAssertEqual(s.pocetKUspani, 0)
        XCTAssertTrue(s.brzyKUspani.isEmpty)
    }

    func testUplneRozbityJSONVyhodiChybu() {
        XCTAssertThrowsError(try Stav.zJSON(Data("tohle není JSON".utf8)))
    }

    // MARK: - Sekce a počty (5.2)

    func testSekceAPocty() throws {
        let s = try fixture("stav-plny")
        XCTAssertEqual(s.brzyKUspani.map(\.name), ["velky", "skoro"],
                       "nejdřív to, co se uspí nejdřív")
        XCTAssertEqual(s.spici.map(\.name), ["aktivni"])
        XCTAssertEqual(s.chranene.map(\.name), ["chraneny"])
        XCTAssertEqual(s.pocetSpicich, 1)
        XCTAssertEqual(s.pocetBdelych, 5)
        XCTAssertEqual(s.pocetKUspani, 2, "počet vedle ikony v liště")
    }

    func testAktivniJsouOdNejdeleNecinnych() throws {
        let s = try fixture("stav-plny")
        let dny = s.aktivni.map { $0.idleDays ?? 0 }
        XCTAssertEqual(dny, dny.sorted(by: >))
    }

    // MARK: - Webová adresa

    func testWebovaAdresaZGitUrl() {
        func projekt(_ url: String?) -> Projekt {
            Projekt(name: "x", path: "/x", state: .aktivni, url: url)
        }
        XCTAssertEqual(projekt("https://github.com/Zdenekdi/dormant.git").webovaAdresa?.absoluteString,
                       "https://github.com/Zdenekdi/dormant")
        XCTAssertEqual(projekt("git@github.com:Zdenekdi/dormant.git").webovaAdresa?.absoluteString,
                       "https://github.com/Zdenekdi/dormant")
        XCTAssertNil(projekt(nil).webovaAdresa)
        XCTAssertNil(projekt("").webovaAdresa)
        XCTAssertNil(projekt("/Users/test/sandbox/gh/app.git").webovaAdresa,
                     "lokální bare repo není webová adresa")
    }
}
