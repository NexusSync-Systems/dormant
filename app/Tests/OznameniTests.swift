import XCTest

// Notifikace (zadání 6): co se pošle, a hlavně že se každý projekt
// upozorní jen jednou za období (scénář 8).

/// Posbírá doručené notifikace místo systému.
private final class FalesnyDorucovatel: DorucovatelOznameni {
    var dorucene: [Oznameni] = []
    func doruc(_ oznameni: Oznameni) { dorucene.append(oznameni) }
}

final class HlaseniAutomatuTests: XCTestCase {

    func testRozborHlaseniSUspanim() {
        let text = """
        dormant auto — 11. 11. 2026 3:00
        Uspáno: trainer-app borgo-wine-feed
        Brzy uspím: skoro(2 dny) jiny(1 den)
        Nejde uspat: velky
        Karanténa smazána: stary
        """
        let h = HlaseniAutomatu.rozeber(text)
        XCTAssertEqual(h.uspano, ["trainer-app", "borgo-wine-feed"])
        XCTAssertEqual(h.brzy, ["skoro(2", "dny)", "jiny(1", "den)"])
        XCTAssertEqual(h.nejdeUspat, ["velky"])
        XCTAssertEqual(h.karantena, ["stary"])
        XCTAssertEqual(h.text, text)
    }

    func testUspalBychSeNepocitaJakoUspano() {
        // Bez --apply se nic neuspalo, takže se o tom nesmí hlásit.
        let text = """
        dormant auto — 11. 11. 2026 3:00 (jen přehled, nic se neměnilo)
        Uspal bych: trainer-app
        """
        let h = HlaseniAutomatu.rozeber(text)
        XCTAssertTrue(h.uspano.isEmpty)
    }

    func testPrazdneHlaseni() {
        let h = HlaseniAutomatu.rozeber("")
        XCTAssertTrue(h.uspano.isEmpty)
        XCTAssertTrue(h.nejdeUspat.isEmpty)
        XCTAssertTrue(h.brzy.isEmpty)
    }
}

final class PlanovacOznameniTests: XCTestCase {
    private var pamet: PametVPameti!
    private var planovac: PlanovacOznameni!

    override func setUp() {
        pamet = PametVPameti()
        planovac = PlanovacOznameni(pamet: pamet)
    }

    private func stav(_ projekty: [Projekt]) -> Stav {
        var s = Stav()
        s.projects = projekty
        return s
    }

    private func projekt(_ nazev: String, _ stav: StavProjektu,
                         za: Int? = nil, aktivita: Double = 1_794_000_000) -> Projekt {
        Projekt(name: nazev, path: "/Users/test/Projects/" + nazev, state: stav,
                sleepsInDays: za, lastActivity: Date(timeIntervalSince1970: aktivita))
    }

    // MARK: - Texty

    func testTextProSoon() {
        let o = planovac.proStav(stav([projekt("trainer-app", .brzy, za: 3)]))
        XCTAssertEqual(o.count, 1)
        XCTAssertEqual(o[0].text, "trainer-app se uspí za 3 dny")
        XCTAssertEqual(o[0].titulek, "Dormant")
        XCTAssertEqual(o[0].kategorie, Oznameni.kategorieBrzy, "musí mít Nechat a Ukázat")
        XCTAssertEqual(o[0].druh, .brzyUspim(cesta: "/Users/test/Projects/trainer-app",
                                             hnedKPlanu: false))
    }

    func testTextProStale() {
        let o = planovac.proStav(stav([projekt("velky", .zastaraly, za: 0)]))
        XCTAssertEqual(o[0].text, "velky se uspí při příští kontrole")
        XCTAssertEqual(o[0].druh, .brzyUspim(cesta: "/Users/test/Projects/velky",
                                             hnedKPlanu: true),
                       "u stale otevře Ukázat rovnou plán uspání")
    }

    func testAktivniAChranenySeNeoznamuji() {
        let o = planovac.proStav(stav([
            projekt("aktivni", .aktivni),
            projekt("chraneny", .chraneny),
            projekt("spici", .spi),
        ]))
        XCTAssertTrue(o.isEmpty)
    }

    // MARK: - Jen jednou za období (6, scénář 8)

    func testStejnyProjektJenJednou() {
        let s = stav([projekt("skoro", .brzy, za: 2)])
        XCTAssertEqual(planovac.proStav(s).count, 1)
        XCTAssertEqual(planovac.proStav(s).count, 0, "druhé upozornění už nepřijde")
        XCTAssertEqual(planovac.proStav(s).count, 0)
    }

    func testPoPraciNaProjektuSeOznamiZnovu() {
        XCTAssertEqual(planovac.proStav(stav([projekt("skoro", .brzy, za: 2,
                                                      aktivita: 1_794_000_000)])).count, 1)
        // Nová aktivita = nové období soon.
        XCTAssertEqual(planovac.proStav(stav([projekt("skoro", .brzy, za: 2,
                                                      aktivita: 1_794_900_000)])).count, 1)
    }

    func testPrechodSoonNaStaleNeoznamujeDvakrat() {
        let soon = stav([projekt("skoro", .brzy, za: 1)])
        XCTAssertEqual(planovac.proStav(soon).count, 1)
        let stale = stav([projekt("skoro", .zastaraly, za: 0)])
        XCTAssertEqual(planovac.proStav(stale).count, 0,
                       "pořád je to stejné období, stejná aktivita")
    }

    func testPoOchraneSeZapomeneAPristeOznamiZnovu() {
        // Scénář 8: notifikace → Nechat → projekt je chráněný a další nepřijde.
        let soon = stav([projekt("skoro", .brzy, za: 2)])
        XCTAssertEqual(planovac.proStav(soon).count, 1)

        let chraneny = stav([projekt("skoro", .chraneny)])
        XCTAssertEqual(planovac.proStav(chraneny).count, 0, "chráněný se nehlásí")

        // Když ochranu někdy zruší, je to nové období a upozornit se má.
        XCTAssertEqual(planovac.proStav(soon).count, 1)
    }

    func testProjektBezAktivityTakyJenJednou() {
        var p = projekt("bezdata", .brzy, za: 2)
        p.lastActivity = nil
        let s = stav([p])
        XCTAssertEqual(planovac.proStav(s).count, 1)
        XCTAssertEqual(planovac.proStav(s).count, 0)
    }

    // MARK: - Hlášení automatu

    func testPrvniNactaniNeoznamuje() {
        let h = HlaseniAutomatu.rozeber("Uspáno: a b\n")
        XCTAssertTrue(planovac.proHlaseni(h, predchozi: nil).isEmpty,
                      "hlášení může být včerejší — výchozí stav se jen zapamatuje")
    }

    func testZmenaUspanoOznami() {
        let stare = HlaseniAutomatu.rozeber("dormant auto — včera\n")
        let nove = HlaseniAutomatu.rozeber("dormant auto — dnes\nUspáno: a b\n")
        let o = planovac.proHlaseni(nove, predchozi: stare)
        XCTAssertEqual(o.count, 1)
        XCTAssertEqual(o[0].text, "Uspáno: a, b")
        XCTAssertEqual(o[0].druh, .uspano)
        XCTAssertEqual(o[0].kategorie, Oznameni.kategorieUkazat)
    }

    func testStejneHlaseniNeoznamujeZnovu() {
        let h = HlaseniAutomatu.rozeber("Uspáno: a b\n")
        XCTAssertTrue(planovac.proHlaseni(h, predchozi: h).isEmpty)
    }

    func testNejdeUspatOznami() {
        let stare = HlaseniAutomatu.rozeber("")
        let nove = HlaseniAutomatu.rozeber("Nejde uspat: velky\n")
        let o = planovac.proHlaseni(nove, predchozi: stare)
        XCTAssertEqual(o.count, 1)
        XCTAssertEqual(o[0].text, "velky nejde uspat — zobrazit proč")
        XCTAssertEqual(o[0].druh, .nejdeUspat)
    }

    func testObojiNaraz() {
        let o = planovac.proHlaseni(
            HlaseniAutomatu.rozeber("Uspáno: a\nNejde uspat: b\n"),
            predchozi: HlaseniAutomatu.rozeber(""))
        XCTAssertEqual(o.count, 2)
        XCTAssertEqual(o.map(\.druh), [.uspano, .nejdeUspat])
    }
}

final class PametOznameniTests: XCTestCase {

    func testUserDefaultsSiPamatujeCestuIAktivitu() throws {
        let obchod = try XCTUnwrap(UserDefaults(suiteName: "dormant-test-" + UUID().uuidString))
        let pamet = PametVUserDefaults(obchod: obchod)
        let aktivita = Date(timeIntervalSince1970: 1_794_000_000)

        XCTAssertFalse(pamet.jizOznameno(cesta: "/a", aktivita: aktivita))
        pamet.zapamatuj(cesta: "/a", aktivita: aktivita)
        XCTAssertTrue(pamet.jizOznameno(cesta: "/a", aktivita: aktivita))
        XCTAssertFalse(pamet.jizOznameno(cesta: "/a", aktivita: aktivita.addingTimeInterval(60)),
                       "jiná aktivita = jiné období")
        XCTAssertFalse(pamet.jizOznameno(cesta: "/b", aktivita: aktivita))

        pamet.zapomen(cesta: "/a")
        XCTAssertFalse(pamet.jizOznameno(cesta: "/a", aktivita: aktivita))
        obchod.removePersistentDomain(forName: obchod.description)
    }
}

final class DoruceniTests: XCTestCase {

    /// Store pošle notifikace jen když je to zapnuté.
    func testBezZapnutiSeNicNeposila() async throws {
        let (store, dorucovatel, slozka) = try pripravStore()
        defer { try? FileManager.default.removeItem(at: slozka) }
        await store.obnovRychle()
        XCTAssertTrue(dorucovatel.dorucene.isEmpty, "bez souhlasu se neposílá nic")
    }

    func testPoZapnutiSePosleBrzyUspim() async throws {
        let (store, dorucovatel, slozka) = try pripravStore()
        defer { try? FileManager.default.removeItem(at: slozka) }
        await store.obnovOznamovani(true)
        await store.obnovRychle()
        XCTAssertEqual(dorucovatel.dorucene.count, 1)
        XCTAssertEqual(dorucovatel.dorucene[0].text, "skoro se uspí za 2 dny")
        // Druhá obnova stavu už nic neposílá.
        await store.obnovRychle()
        XCTAssertEqual(dorucovatel.dorucene.count, 1)
    }

    func testHlaseniSeNejdrivZapamatuje() async throws {
        let (store, dorucovatel, slozka) = try pripravStore()
        defer { try? FileManager.default.removeItem(at: slozka) }
        let hlaseni = slozka.appendingPathComponent(".dormant/posledni-auto.txt")
        try "Uspáno: vcerejsi\n".write(to: hlaseni, atomically: true, encoding: .utf8)

        await store.obnovOznamovani(true)
        await store.prectiHlaseni(prvni: true)
        XCTAssertTrue(dorucovatel.dorucene.isEmpty, "včerejší hlášení se nehlásí")

        try "Uspáno: dnesni\n".write(to: hlaseni, atomically: true, encoding: .utf8)
        await store.prectiHlaseni()
        XCTAssertEqual(dorucovatel.dorucene.map(\.text), ["Uspáno: dnesni"])
    }

    /// Store nad falešným dormantem, který vrátí jeden projekt ve stavu soon.
    private func pripravStore() throws -> (StavStore, FalesnyDorucovatel, URL) {
        let slozka = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-doruceni-" + UUID().uuidString)
        let bin = slozka.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: slozka.appendingPathComponent(".dormant"), withIntermediateDirectories: true)
        let json = #"{"version":"1.1.0","projects":[{"name":"skoro","path":"/Users/test/Projects/skoro","state":"soon","sleepsInDays":2,"lastActivity":1794000000}]}"#
        let cesta = bin.appendingPathComponent("dormant")
        try "#!/bin/bash\necho '\(json)'\n".write(to: cesta, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cesta.path)

        let store = StavStore(
            cli: DormantCLI(domov: slozka.path),
            mezipamet: MezipametStavu(soubor: slozka.appendingPathComponent("mezipamet.json")),
            pamet: PametVPameti())
        let dorucovatel = FalesnyDorucovatel()
        store.dorucovatel = dorucovatel
        return (store, dorucovatel, slozka)
    }
}
