import XCTest

// Spouštění po přihlášení (scénář 11). Testuje se rozhodování v jádře
// a chování store s napodobeninou položky — skutečný `SMAppService`
// se v testech nevolá, aby testy nesahaly na položky při přihlášení.

/// Napodobenina položky při přihlášení.
final class FalesnePrihlaseni: PrihlasovaciPolozka {
    var cesta: String
    var stavPolozky: StavPrihlaseni
    /// Co se má stát při zapnutí/vypnutí (nil = povede se).
    var chybaZapnuti: Error?
    var pocetZapnuti = 0
    var pocetVypnuti = 0

    init(cesta: String = "/Applications/Dormant.app", stav: StavPrihlaseni = .vypnuto) {
        self.cesta = cesta
        self.stavPolozky = stav
    }

    func stav() -> StavPrihlaseni { stavPolozky }

    func zapni() throws {
        pocetZapnuti += 1
        if let chybaZapnuti { throw chybaZapnuti }
        stavPolozky = .zapnuto
    }

    func vypni() throws {
        pocetVypnuti += 1
        stavPolozky = .vypnuto
    }
}

final class PrihlaseniTests: XCTestCase {
    private let vAplikacich = "/Applications/Dormant.app"

    // MARK: - Místo, odkud aplikace běží

    func testVAplikacichJeNaSvemMiste() {
        XCTAssertTrue(Prihlaseni.jeNaSvemMiste(vAplikacich))
    }

    func testVDomovskychAplikacichJeTakyNaSvemMiste() {
        let domov = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        XCTAssertTrue(Prihlaseni.jeNaSvemMiste(domov + "/Applications/Dormant.app"))
    }

    func testVeStazenychNeniNaSvemMiste() {
        XCTAssertFalse(Prihlaseni.jeNaSvemMiste("/Users/test/Downloads/Dormant.app"))
    }

    func testDocasnaKopieZDMGNeniNaSvemMiste() {
        let cesta = "/private/var/folders/ab/AppTranslocation/XYZ/d/Dormant.app"
        XCTAssertTrue(Prihlaseni.jeDocasnaKopie(cesta))
        XCTAssertFalse(Prihlaseni.jeNaSvemMiste(cesta))
    }

    func testPrazdnaCestaNeniNaSvemMiste() {
        XCTAssertFalse(Prihlaseni.jeNaSvemMiste(""))
    }

    // MARK: - Co se ukáže

    func testZapnutoVAplikacichNevaruje() {
        let v = Prihlaseni.vzhled(stav: .zapnuto, cesta: vAplikacich)
        XCTAssertTrue(v.zapnuto)
        XCTAssertTrue(v.jdePrepnout)
        XCTAssertNil(v.varovani)
        XCTAssertFalse(v.nabidnoutNastaveni)
    }

    func testZapnutoMimoAplikaceVaruje() {
        let v = Prihlaseni.vzhled(stav: .zapnuto, cesta: "/Users/test/Downloads/Dormant.app")
        XCTAssertTrue(v.zapnuto)
        XCTAssertTrue(v.jdePrepnout, "přepnout se to smí, jen to nemusí vydržet")
        XCTAssertEqual(v.varovani?.contains("Aplikacích"), true)
    }

    func testZDocasneKopieJeVarovaniOPretazeni() {
        let cesta = "/private/var/folders/ab/AppTranslocation/XYZ/d/Dormant.app"
        let v = Prihlaseni.vzhled(stav: .vypnuto, cesta: cesta)
        XCTAssertEqual(v.varovani?.contains("dočasné kopie"), true)
    }

    func testVypnutoRikaZeAutomatBeziDal() {
        let v = Prihlaseni.vzhled(stav: .vypnuto, cesta: vAplikacich)
        XCTAssertFalse(v.zapnuto)
        XCTAssertTrue(v.napoveda.contains("Denní kontrola"),
                      "uživatel se nesmí bát, že vypnutím vypne uspávání")
        XCTAssertNil(v.varovani)
    }

    func testCekaNaSouhlasNabidneNastaveniSystemu() {
        let v = Prihlaseni.vzhled(stav: .cekaNaSouhlas, cesta: vAplikacich)
        XCTAssertFalse(v.zapnuto, "systém ho nespustí, takže přepínač nesmí tvrdit, že je hotovo")
        XCTAssertTrue(v.jdePrepnout)
        XCTAssertTrue(v.nabidnoutNastaveni)
        XCTAssertEqual(v.varovani?.contains("Položky při přihlášení"), true)
    }

    /// `notFound` hlásí systém i u aplikace v Aplikacích, která ještě nebyla zaregistrovaná.
    /// Přepínač dřív zůstal zamčený s hláškou „není v Aplikacích“ a nešel zapnout.
    func testNotFoundJdeZapnout() {
        XCTAssertEqual(StavPrihlaseni.zeSystemu(.notFound), .vypnuto)
        let v = Prihlaseni.vzhled(stav: .zeSystemu(.notFound), cesta: "/Applications/Dormant.app")
        XCTAssertTrue(v.jdePrepnout)
        XCTAssertNil(v.varovani, "v Aplikacích se nevaruje")
        XCTAssertEqual(StavPrihlaseni.zeSystemu(.enabled), .zapnuto)
        XCTAssertEqual(StavPrihlaseni.zeSystemu(.notRegistered), .vypnuto)
        XCTAssertEqual(StavPrihlaseni.zeSystemu(.requiresApproval), .cekaNaSouhlas)
        if case .nejde = StavPrihlaseni.zeSystemu(.neznamy) {} else { XCTFail("neznámý stav nejde přepnout") }
    }

    func testNejdePrepnoutNejde() {
        let v = Prihlaseni.vzhled(stav: .nejde("Systém aplikaci nenašel."), cesta: vAplikacich)
        XCTAssertFalse(v.zapnuto)
        XCTAssertFalse(v.jdePrepnout)
        XCTAssertEqual(v.varovani, "Systém aplikaci nenašel.")
    }

    func testNejdeMimoAplikaceRadiPretazeni() {
        let v = Prihlaseni.vzhled(stav: .nejde("Systém aplikaci nenašel."),
                                  cesta: "/Users/test/Downloads/Dormant.app")
        XCTAssertEqual(v.varovani?.contains("Aplikacích"), true,
                       "u 'nenašel' je užitečnější rada než hlášení systému")
    }

    // MARK: - Store

    @MainActor
    func testStoreZapneAVypne() throws {
        let polozka = FalesnePrihlaseni()
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()),
                              mezipamet: MezipametStavu(
                                soubor: URL(fileURLWithPath: NSTemporaryDirectory())
                                    .appendingPathComponent("dormant-prihlaseni-\(UUID()).json")),
                              pamet: PametVPameti())
        store.prihlaseni = polozka

        store.obnovPrihlaseni()
        XCTAssertEqual(store.stavPrihlaseni, .vypnuto)

        try store.nastavPrihlaseni(true)
        XCTAssertEqual(polozka.pocetZapnuti, 1)
        XCTAssertEqual(store.stavPrihlaseni, .zapnuto)

        try store.nastavPrihlaseni(false)
        XCTAssertEqual(polozka.pocetVypnuti, 1)
        XCTAssertEqual(store.stavPrihlaseni, .vypnuto)
    }

    @MainActor
    func testStorePoChybeVezmeStavOdSystemu() throws {
        let polozka = FalesnePrihlaseni()
        polozka.chybaZapnuti = NSError(domain: "SMAppServiceErrorDomain", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Operation not permitted",
        ])
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()),
                              mezipamet: MezipametStavu(
                                soubor: URL(fileURLWithPath: NSTemporaryDirectory())
                                    .appendingPathComponent("dormant-prihlaseni-\(UUID()).json")),
                              pamet: PametVPameti())
        store.prihlaseni = polozka

        XCTAssertThrowsError(try store.nastavPrihlaseni(true))
        XCTAssertEqual(store.stavPrihlaseni, .vypnuto,
                       "stav se bere od systému, ne z toho, co jsme chtěli")
    }

    @MainActor
    func testStoreBezPolozkyToPrizna() {
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()),
                              mezipamet: MezipametStavu(
                                soubor: URL(fileURLWithPath: NSTemporaryDirectory())
                                    .appendingPathComponent("dormant-prihlaseni-\(UUID()).json")),
                              pamet: PametVPameti())
        store.obnovPrihlaseni()
        guard case .nejde = store.stavPrihlaseni else {
            return XCTFail("bez položky má být .nejde, je \(store.stavPrihlaseni)")
        }
        XCTAssertThrowsError(try store.nastavPrihlaseni(true))
        XCTAssertEqual(store.cestaAplikace, "")
    }
}
