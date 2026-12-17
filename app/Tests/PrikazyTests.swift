import XCTest

// Měnící příkazy přes DormantCLI: návratové kódy, čekání na automat
// a to, že se do UI dostane text chyby. Místo skutečného `dormant`
// falešný skript v dočasném ~/.local/bin.

final class PrikazyTests: XCTestCase {
    private var domov: URL!
    private var bin: URL!

    override func setUpWithError() throws {
        domov = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-prikazy-" + UUID().uuidString)
        bin = domov.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: domov.appendingPathComponent(".dormant"), withIntermediateDirectories: true)

        // Falešný dormant: odpoví podle podpříkazu ze souborů <klic>.out/.err/.kod.
        let skript = """
        #!/bin/bash
        klic="$1"
        for a in "$@"; do
          case "$a" in --zkouska) klic="$1-zkouska";; esac
        done
        dir="$(dirname "$0")"
        [ -f "$dir/$klic.out" ] && cat "$dir/$klic.out"
        [ -f "$dir/$klic.err" ] && cat "$dir/$klic.err" >&2
        exit "$(cat "$dir/$klic.kod" 2>/dev/null || echo 0)"
        """
        let cesta = bin.appendingPathComponent("dormant")
        try skript.write(to: cesta, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cesta.path)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: domov)
    }

    /// Nastaví, co falešný dormant na daný podpříkaz odpoví.
    private func odpoved(_ klic: String, vystup: String = "", chyby: String = "", kod: Int32 = 0) throws {
        try vystup.write(to: bin.appendingPathComponent("\(klic).out"),
                         atomically: true, encoding: .utf8)
        try chyby.write(to: bin.appendingPathComponent("\(klic).err"),
                        atomically: true, encoding: .utf8)
        try "\(kod)".write(to: bin.appendingPathComponent("\(klic).kod"),
                           atomically: true, encoding: .utf8)
    }

    private func fixture(_ nazev: String, _ pripona: String) throws -> String {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: pripona))
        return try String(contentsOf: u, encoding: .utf8)
    }

    private var cli: DormantCLI { DormantCLI(domov: domov.path) }

    // MARK: - Uspání

    func testZkouskaVratiPlan() async throws {
        try odpoved("uspi-zkouska", vystup: try fixture("vystup-plan", "txt"), kod: 0)
        let plan = try await cli.zkouskaUspani("/Users/test/Projects/cisty")
        XCTAssertTrue(plan.jdeUspat)
        XCTAssertEqual(plan.klice, [".env", "podpis.jks"])
    }

    func testZkouskaSKodem2NeniChyba() async throws {
        try odpoved("uspi-zkouska", vystup: try fixture("vystup-blokovano", "txt"), kod: 2)
        let plan = try await cli.zkouskaUspani("/Users/test/Projects/blokovany")
        XCTAssertFalse(plan.jdeUspat, "blokováno je výsledek, ne chyba")
        XCTAssertEqual(plan.duvody.count, 2)
    }

    func testUspaniSKodem1Vyhodi() async throws {
        try odpoved("uspi", chyby: "❌ záloha lokálních souborů selhala — nic jsem nesmazal", kod: 1)
        do {
            _ = try await cli.uspi("/Users/test/Projects/cisty")
            XCTFail("kód 1 má být chyba")
        } catch let chyba as ChybaCLI {
            let popis = try XCTUnwrap(chyba.errorDescription)
            XCTAssertTrue(popis.contains("nic jsem nesmazal"))
        }
    }

    func testUspaniVratiVysledek() async throws {
        try odpoved("uspi", vystup: try fixture("vystup-uspano", "txt"), kod: 0)
        let plan = try await cli.uspi("/Users/test/Projects/cisty")
        XCTAssertTrue(plan.jdeUspat)
        XCTAssertTrue(try XCTUnwrap(plan.vysledek).contains("Uvolněno hned"))
    }

    // MARK: - Probuzení

    func testProbuzeniPouzijeShrnutiNactenePredem() async throws {
        try odpoved("probud", vystup: try fixture("vystup-probuzeno", "txt"), kod: 0)
        let v = try await cli.probud("/Users/test/Projects/cisty",
                                     shrnutiPredem: "# Předem načtené")
        XCTAssertEqual(v.shrnuti, "# Předem načtené")
        XCTAssertTrue(v.zKarenteny)
    }

    func testProbuzeniSCizimSouboremVyhodi() async throws {
        try odpoved("probud", chyby: try fixture("vystup-cizi-soubor", "txt"), kod: 1)
        do {
            _ = try await cli.probud("/Users/test/Projects/cisty", shrnutiPredem: nil)
            XCTFail("cizí soubor musí být chyba (scénář 7)")
        } catch let chyba as ChybaCLI {
            XCTAssertTrue(try XCTUnwrap(chyba.errorDescription).contains("cizí soubory"))
        }
    }

    // MARK: - Ochrana

    func testChranAOdchran() async throws {
        try odpoved("chran", vystup: "🛡  app se nikdy automaticky neuspí.", kod: 0)
        try odpoved("odchran", vystup: "app už není chráněný.", kod: 0)
        let zapnuto = try await cli.chran("/x")
        let vypnuto = try await cli.odchran("/x")
        XCTAssertTrue(zapnuto.contains("neuspí"))
        XCTAssertTrue(vypnuto.contains("už není chráněný"))
    }

    func testChranSChybouVyhodi() async throws {
        try odpoved("chran", chyby: "⚠️  projekt 'x' nenalezen", kod: 1)
        do {
            _ = try await cli.chran("/x")
            XCTFail("měla přijít chyba")
        } catch let chyba as ChybaCLI {
            XCTAssertTrue(try XCTUnwrap(chyba.errorDescription).contains("nenalezen"))
        }
    }

    // MARK: - Zámek automatu (4.2)

    func testBezZamkuSePokracujeHned() async throws {
        XCTAssertFalse(cli.automatBezi)
        try await cli.pockejNaZamek(limit: 1)
    }

    func testSeZamkemSeCeka() async throws {
        let zamek = domov.appendingPathComponent(".dormant/.zamek")
        try FileManager.default.createDirectory(at: zamek, withIntermediateDirectories: true)
        let klient = cli
        XCTAssertTrue(klient.automatBezi)

        // Zámek zmizí za chvíli — akce se pak musí rozběhnout.
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            try? FileManager.default.removeItem(at: zamek)
        }
        try await klient.pockejNaZamek(limit: 10)
        XCTAssertFalse(klient.automatBezi)
    }

    func testZamekKteryNezmiziSkonciChybou() async throws {
        let zamek = domov.appendingPathComponent(".dormant/.zamek")
        try FileManager.default.createDirectory(at: zamek, withIntermediateDirectories: true)
        do {
            try await cli.pockejNaZamek(limit: 1)
            XCTFail("mělo to skončit chybou")
        } catch let chyba as ChybaCLI {
            XCTAssertEqual(chyba, .automatBezi)
        }
    }

    func testMenciAkceCekaNaUvolneniZamku() async throws {
        try odpoved("chran", vystup: "🛡  app se nikdy automaticky neuspí.", kod: 0)
        let zamek = domov.appendingPathComponent(".dormant/.zamek")
        try FileManager.default.createDirectory(at: zamek, withIntermediateDirectories: true)
        let klient = cli
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            try? FileManager.default.removeItem(at: zamek)
        }
        let vypis = try await klient.chran("/x")
        XCTAssertTrue(vypis.contains("neuspí"), "akce se měla provést po uvolnění zámku")
    }

    // MARK: - Instalace příkazu (4.1)

    func testPlanovacPodlePlistu() throws {
        let klient = cli
        XCTAssertFalse(klient.planovacExistuje)
        let agenti = domov.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: agenti, withIntermediateDirectories: true)
        try "x".write(to: agenti.appendingPathComponent("eu.nexusstack.dormant.plist"),
                      atomically: true, encoding: .utf8)
        XCTAssertTrue(klient.planovacExistuje)
    }
}

// MARK: - Přepsání HOME pro zkoušení (4.2, 9.2)

final class DomovTests: XCTestCase {

    func testHOMEZProstrediMaPrednost() {
        XCTAssertEqual(DormantCLI.vychoziDomov(["HOME": "/tmp/pisek/home"]), "/tmp/pisek/home")
    }

    func testBezHOMESePouzijeDomovUctu() {
        XCTAssertEqual(DormantCLI.vychoziDomov([:]), NSHomeDirectory())
        XCTAssertEqual(DormantCLI.vychoziDomov(["HOME": ""]), NSHomeDirectory())
        XCTAssertEqual(DormantCLI.vychoziDomov(["HOME": "relativni/cesta"]), NSHomeDirectory(),
                       "nesmyslný HOME se ignoruje")
    }

    func testMezipametJdeZaDomovem() {
        let mezipamet = MezipametStavu(domov: "/tmp/pisek/home")
        XCTAssertEqual(
            mezipamet.soubor.path,
            "/tmp/pisek/home/Library/Application Support/eu.nexusstack.dormant/posledni-stav.json")
    }

    func testStorePrebereDomovZKlienta() {
        let store = StavStore(cli: DormantCLI(domov: "/tmp/pisek/home"))
        XCTAssertEqual(store.cli.domov, "/tmp/pisek/home")
    }
}
