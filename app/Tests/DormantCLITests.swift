import XCTest

// Spouštění příkazů (9.2). Místo skutečného `dormant` falešný skript,
// který vrátí daný kód, stdout, stderr a případně se zdrží.

final class DormantCLITests: XCTestCase {
    private var slozka: URL!

    override func setUpWithError() throws {
        slozka = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-app-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: slozka)
    }

    /// Falešný `dormant`: vypíše dané soubory na stdout a stderr,
    /// případně se nejdřív zdrží, a skončí daným kódem.
    private func falesnyPrikaz(vystup: String = "", chyby: String = "",
                               kod: Int = 0, zdrzeni: Double = 0,
                               nazev: String = "dormant") throws -> String {
        let souborVystup = try uloz(vystup, nazev + "-vystup")
        let souborChyby = try uloz(chyby, nazev + "-chyby")
        var radky = ["#!/bin/bash"]
        if zdrzeni > 0 { radky.append("sleep \(zdrzeni)") }
        radky += [
            "cat '\(souborVystup)'",
            "cat '\(souborChyby)' >&2",
            "exit \(kod)",
        ]
        let cesta = slozka.appendingPathComponent(nazev)
        try radky.joined(separator: "\n").appending("\n")
            .write(to: cesta, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cesta.path)
        return cesta.path
    }

    private func uloz(_ text: String, _ nazev: String) throws -> String {
        let u = slozka.appendingPathComponent(nazev + ".txt")
        try text.write(to: u, atomically: true, encoding: .utf8)
        return u.path
    }

    // MARK: - Kódy a výstupy

    func testKodNula() async throws {
        let p = try falesnyPrikaz(vystup: "hotovo", kod: 0)
        let v = try await DormantCLI.spustNaPozadi(
            cesta: p, argumenty: ["stav"], limit: 10, domov: slozka.path)
        XCTAssertEqual(v.kod, 0)
        XCTAssertEqual(v.vystup, "hotovo")
        XCTAssertEqual(v.chyby, "")
    }

    func testKodDvaJeBlokovano() async throws {
        let p = try falesnyPrikaz(vystup: "plan", chyby: "nejde", kod: 2)
        let v = try await DormantCLI.spustNaPozadi(
            cesta: p, argumenty: ["uspi", "/x", "--zkouska"], limit: 10, domov: slozka.path)
        XCTAssertEqual(v.kod, 2, "kód 2 znamená blokováno, ne chybu spuštění")
        XCTAssertEqual(v.vystup, "plan")
        XCTAssertEqual(v.chyby, "nejde")
    }

    func testStdoutAStderrSeNemichaji() async throws {
        let p = try falesnyPrikaz(vystup: "na vystup", chyby: "na chyby", kod: 1)
        let v = try await DormantCLI.spustNaPozadi(
            cesta: p, argumenty: [], limit: 10, domov: slozka.path)
        XCTAssertEqual(v.kod, 1)
        XCTAssertEqual(v.vystup, "na vystup")
        XCTAssertEqual(v.chyby, "na chyby")
    }

    func testVelkyVystupSeNezasekne() async throws {
        // Víc, než se vejde do roury (64 KB) — bez čtení na pozadí by se proces zasekl.
        let velky = String(repeating: "x", count: 400_000)
        let p = try falesnyPrikaz(vystup: velky)
        let v = try await DormantCLI.spustNaPozadi(
            cesta: p, argumenty: [], limit: 30, domov: slozka.path)
        XCTAssertEqual(v.vystup.count, velky.count)
    }

    func testCasovyLimitUkonciProces() async throws {
        let p = try falesnyPrikaz(vystup: "pozde", zdrzeni: 10)
        do {
            _ = try await DormantCLI.spustNaPozadi(
                cesta: p, argumenty: ["stav"], limit: 0.5, domov: slozka.path)
            XCTFail("měl vypršet časový limit")
        } catch let chyba as ChybaCLI {
            guard case .casovyLimit(let prikaz, _) = chyba else {
                return XCTFail("jiná chyba: \(chyba)")
            }
            XCTAssertEqual(prikaz, "stav")
        }
    }

    func testProstrediPodleZadani() {
        let p = DormantCLI.prostredi(domov: "/tmp/domov")
        XCTAssertEqual(p["HOME"], "/tmp/domov")
        XCTAssertEqual(p["LANG"], "cs_CZ.UTF-8")
        XCTAssertEqual(p["PATH"],
                       "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
    }

    // MARK: - Nalezení příkazu (4.1)

    func testNajdeVLocalBin() throws {
        let bin = slozka.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let cil = bin.appendingPathComponent("dormant")
        try "#!/bin/bash\nexit 0\n".write(to: cil, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cil.path)

        let cli = DormantCLI(domov: slozka.path)
        let u = cli.umisteni()
        XCTAssertEqual(u?.zdroj, .lokalniBin)
        XCTAssertEqual(u?.cesta, cil.path)
    }

    func testUmisteniSeKesuje() throws {
        let bin = slozka.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let cil = bin.appendingPathComponent("dormant")
        try "#!/bin/bash\nexit 0\n".write(to: cil, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cil.path)

        let cli = DormantCLI(domov: slozka.path)
        XCTAssertNotNil(cli.umisteni())
        try FileManager.default.removeItem(at: cil)
        XCTAssertNotNil(cli.umisteni(), "z mezipaměti")
        XCTAssertNil(cli.umisteni(znovu: true), "po vynuceném hledání už ne")
    }

    func testAutomatBeziPodleZamku() throws {
        let dormantHome = slozka.appendingPathComponent(".dormant")
        try FileManager.default.createDirectory(at: dormantHome, withIntermediateDirectories: true)
        let cli = DormantCLI(domov: slozka.path)
        XCTAssertFalse(cli.automatBezi)
        try FileManager.default.createDirectory(
            at: dormantHome.appendingPathComponent(".zamek"), withIntermediateDirectories: true)
        XCTAssertTrue(cli.automatBezi)
    }

    // MARK: - Sériová fronta (4.2)

    func testFrontaDrziPoradi() async throws {
        let fronta = SerialovaFronta()
        let zapis = Zapisovac()
        await withTaskGroup(of: Void.self) { skupina in
            for i in 0..<5 {
                skupina.addTask {
                    try? await fronta.proved {
                        await zapis.pridej("start\(i)")
                        try? await Task.sleep(nanoseconds: 20_000_000)
                        await zapis.pridej("konec\(i)")
                    }
                }
            }
        }
        let poradi = await zapis.vse
        XCTAssertEqual(poradi.count, 10)
        // Žádné dvě akce se nesmí prolnout: po „start“ musí hned být jeho „konec“.
        for i in stride(from: 0, to: poradi.count, by: 2) {
            let cislo = poradi[i].dropFirst("start".count)
            XCTAssertTrue(poradi[i].hasPrefix("start"), "čekal start, je \(poradi[i])")
            XCTAssertEqual(poradi[i + 1], "konec\(cislo)")
        }
    }

    func testFrontaVratiHodnotuAPropustiChybu() async throws {
        let fronta = SerialovaFronta()
        let hodnota = try await fronta.proved { 42 }
        XCTAssertEqual(hodnota, 42)

        do {
            _ = try await fronta.proved { () -> Int in throw ChybaCLI.nenalezen }
            XCTFail("chyba měla projít dál")
        } catch let chyba as ChybaCLI {
            XCTAssertEqual(chyba, .nenalezen)
        }

        // Fronta po chybě dál funguje.
        let dalsi = try await fronta.proved { 7 }
        XCTAssertEqual(dalsi, 7)
    }
}

/// Sbírá pořadí kroků z víc úloh.
private actor Zapisovac {
    private(set) var vse: [String] = []
    func pridej(_ s: String) { vse.append(s) }
}

final class MezipametTests: XCTestCase {

    func testUlozeniANacteni() throws {
        let soubor = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-mezipamet-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: soubor) }

        let mezipamet = MezipametStavu(soubor: soubor)
        XCTAssertNil(mezipamet.nacti(), "prázdná mezipaměť nevrací nic")

        let json = Data("""
        {"version":"1.1.0","quarantineKB":5,"projects":
         [{"name":"a","path":"/a","state":"asleep"}]}
        """.utf8)
        mezipamet.uloz(json)

        let nactene = try XCTUnwrap(mezipamet.nacti())
        XCTAssertEqual(nactene.version, "1.1.0")
        XCTAssertEqual(nactene.quarantineKB, 5)
        XCTAssertEqual(nactene.spici.map(\.name), ["a"])
    }

    func testPoskozenaMezipametNespadne() throws {
        let soubor = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-mezipamet-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: soubor) }
        try "{ne-json".write(to: soubor, atomically: true, encoding: .utf8)
        XCTAssertNil(MezipametStavu(soubor: soubor).nacti())
    }

    /// Stejné číslo verze, jiné sestavení: aplikace musí nabídnout aktualizaci,
    /// jinak zůstane starý příkaz, který neumí `uspi --json`.
    func testPoznaJineSestaveniSeStejnouVerzi() throws {
        let fm = FileManager.default
        let koren = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dormant-sestaveni-\(UUID())")
        defer { try? fm.removeItem(at: koren) }
        let balicek = koren.appendingPathComponent("Balicek.bundle")
        let bin = koren.appendingPathComponent("domov/.local/bin")
        try fm.createDirectory(at: balicek, withIntermediateDirectories: true)
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let novy = "#!/bin/bash\necho dormant 1.3.0 # nove\n"
        try novy.write(to: balicek.appendingPathComponent("dormant"), atomically: true, encoding: .utf8)
        try "#!/bin/bash\necho dormant 1.3.0 # stare\n".write(to: bin.appendingPathComponent("dormant"), atomically: true, encoding: .utf8)
        for u in [balicek.appendingPathComponent("dormant"), bin.appendingPathComponent("dormant")] {
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        let cli = DormantCLI(domov: koren.appendingPathComponent("domov").path,
                             balicek: try XCTUnwrap(Bundle(url: balicek)))
        XCTAssertTrue(cli.prikazSeLisiOdPribaleneho)
        try novy.write(to: bin.appendingPathComponent("dormant"), atomically: true, encoding: .utf8)
        XCTAssertFalse(cli.prikazSeLisiOdPribaleneho)
    }
}
