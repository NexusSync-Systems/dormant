import XCTest

/// Jádro anglicky (docs/EN-SPEC.md, E4): texty, množná čísla, data a velikosti.
/// Ostatní testy běží česky (`Lokalizace` v testech vychází z češtiny); tady se
/// jazyk vynutí a po každém testu vrátí.
final class JadroAnglickyTests: XCTestCase {
    override func setUp() { Lokalizace.vynucenyJazyk = .en }
    override func tearDown() { Lokalizace.vynucenyJazyk = nil }

    private func den(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = 12
        return Calendar(identifier: .gregorian).date(from: c)!
    }

    func testTestyJinakBeziCesky() {
        Lokalizace.vynucenyJazyk = nil
        XCTAssertEqual(Lokalizace.jazyk, .cs)
        XCTAssertEqual(Formatovani.dny(2), "2 dny")
        XCTAssertEqual(DormantCLI.prostredi(domov: "/tmp")["DORMANT_LANG"], "cs",
                       "CLI dostane stejný jazyk jako jádro")
    }

    func testMnozneCislo() {
        XCTAssertEqual(Formatovani.dny(1), "1 day")
        XCTAssertEqual(Formatovani.dny(3), "3 days")
        XCTAssertEqual(Formatovani.dny(30), "30 days")
        XCTAssertEqual(Formatovani.commity(1), "1 commit")
        XCTAssertEqual(Formatovani.commity(4), "4 commits")
        XCTAssertEqual(Formatovani.polozky(1), "1 item")
        XCTAssertEqual(Formatovani.polozky(12), "12 items")
    }

    func testVelikostSDesetinnouTeckou() {
        XCTAssertEqual(Formatovani.velikost(kb: 1_887_437), "1.8 GB")
        XCTAssertEqual(Formatovani.velikost(kb: 204_800), "200 MB")
        Lokalizace.vynucenyJazyk = .cs
        XCTAssertEqual(Formatovani.velikost(kb: 1_887_437), "1,8 GB")
    }

    func testDatum() {
        XCTAssertEqual(Formatovani.kratkeDatum(den(2026, 11, 3)), "Nov 3")
        Lokalizace.vynucenyJazyk = .cs
        XCTAssertEqual(Formatovani.kratkeDatum(den(2026, 11, 3)), "3. 11.")
    }

    func testRelativne() {
        let ted = den(2026, 12, 15)
        XCTAssertEqual(Formatovani.relativne(ted - 3 * 86400, vuci: ted), "3 days ago")
    }

    func testRadkyProjektu() {
        XCTAssertEqual(Formatovani.kdyUspi(Projekt(name: "a", path: "/a", state: .brzy, sleepsInDays: 2)),
                       "sleeps in 2 days")
        XCTAssertEqual(Formatovani.kdyUspi(Projekt(name: "a", path: "/a", state: .zastaraly)),
                       "at the next check")
        XCTAssertEqual(Formatovani.necinnost(Projekt(name: "a", path: "/a", state: .aktivni, idleDays: 1)),
                       "idle 1 day")
        XCTAssertEqual(Formatovani.necinnost(Projekt(name: "a", path: "/a", state: .aktivni, idleDays: 0)),
                       "worked on today")
        XCTAssertEqual(Formatovani.spiOd(Projekt(name: "a", path: "/a", state: .spi, sleptAt: den(2026, 11, 3))),
                       "since Nov 3")
        XCTAssertEqual(StavProjektu.spi.nazev, "Asleep")
        XCTAssertEqual(StavProjektu.zastaraly.nazev, "Sleeping soon")
    }

    func testSouhrnAIkona() {
        var s = Stav()
        s.projects = [
            Projekt(name: "a", path: "/a", state: .aktivni),
            Projekt(name: "b", path: "/b", state: .brzy),
            Projekt(name: "c", path: "/c", state: .spi),
        ]
        s.quarantineKB = 1_258_291
        XCTAssertEqual(Formatovani.souhrn(s), "2 awake · 1 asleep · quarantine 1.2 GB")
        s.freedKB = 8_808_038
        XCTAssertEqual(Formatovani.souhrn(s), "2 awake · 1 asleep · 8.4 GB freed · quarantine 1.2 GB")
        XCTAssertEqual(Formatovani.popisIkony(s), "Dormant, 1 going to sleep soon")
    }

    func testOznameni() {
        let planovac = PlanovacOznameni(pamet: PametVPameti())
        var s = Stav()
        s.projects = [Projekt(name: "trainer-app", path: "/p/trainer-app", state: .brzy, sleepsInDays: 3,
                              lastActivity: Date(timeIntervalSince1970: 1_794_000_000))]
        XCTAssertEqual(planovac.proStav(s).first?.text, "trainer-app goes to sleep in 3 days")
        var h = HlaseniAutomatu.rozeber("")
        let predchozi = h
        h.uspano = ["a", "b"]
        XCTAssertEqual(planovac.proHlaseni(h, predchozi: predchozi).first?.text, "Slept: a, b")
    }

    /// Plán z anglického `uspi --zkouska --json`: řádky skládá jádro, důvody blokací
    /// přicházejí z CLI už přeložené (fixtures z `DORMANT_LANG=en`).
    func testPlanZAnglickehoJSON() throws {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plan-klice-en", withExtension: "json"))
        let p = try PlanUspani.zJSON(Data(contentsOf: u), kod: 0)
        XCTAssertEqual(p.radky.map(\.popis), ["total on disk", "build/dependencies", "code + .git", "local files"])
        XCTAssertEqual(p.radky.last?.hodnota, "2 items, 8 KB")
        XCTAssertEqual(p.radky.last?.poznamka, "to the vault")
        XCTAssertEqual(p.karantena, "7 days (until then, waking is instant and works offline)")

        let b = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plan-rozdelany-en", withExtension: "json"))
        let blok = try PlanUspani.zJSON(Data(contentsOf: b), kod: 2)
        XCTAssertFalse(blok.jdeUspat)
        XCTAssertEqual(blok.blokace.map(\.code), ["dirty"])
        XCTAssertTrue(blok.duvody[0].hasPrefix("uncommitted or untracked files"))
        XCTAssertEqual(ReseniBlokaci.pro(blok.blokace)?.popisTlacitka, "Save to a Backup Branch and Sleep…")
    }

    func testChyby() {
        XCTAssertEqual(ChybaCLI.nenulovyKod(prikaz: "stav", kod: 3, chyby: "").errorDescription,
                       "The command “dormant stav” exited with code 3.")
        XCTAssertEqual(StavUctu.prihlasit.popis, "needs to sign in again")
    }
}
