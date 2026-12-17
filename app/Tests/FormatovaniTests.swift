import XCTest

// Texty v menu. Velikosti musí vycházet stejně jako `hsize()` v CLI,
// aby aplikace a Terminál nehlásily jiná čísla.

final class FormatovaniTests: XCTestCase {

    func testVelikostJakoVCLI() {
        XCTAssertEqual(Formatovani.velikost(kb: 4), "4 KB")
        XCTAssertEqual(Formatovani.velikost(kb: 1023), "1023 KB")
        XCTAssertEqual(Formatovani.velikost(kb: 1024), "1 MB")
        XCTAssertEqual(Formatovani.velikost(kb: 204_800), "200 MB")
        XCTAssertEqual(Formatovani.velikost(kb: 1_048_576), "1,0 GB")
        XCTAssertEqual(Formatovani.velikost(kb: 1_887_437), "1,8 GB")
        XCTAssertEqual(Formatovani.velikost(kb: 0), "0 KB")
    }

    func testNeznamaVelikostJePomlcka() {
        XCTAssertEqual(Formatovani.velikost(kb: nil), "—")
        XCTAssertEqual(Formatovani.velikost(kb: -1), "—")
    }

    func testSklonovaniDnu() {
        XCTAssertEqual(Formatovani.dny(1), "1 den")
        XCTAssertEqual(Formatovani.dny(2), "2 dny")
        XCTAssertEqual(Formatovani.dny(4), "4 dny")
        XCTAssertEqual(Formatovani.dny(5), "5 dní")
        XCTAssertEqual(Formatovani.dny(0), "0 dní")
        XCTAssertEqual(Formatovani.dny(30), "30 dní")
    }

    func testKdyUspi() {
        let soon = Projekt(name: "a", path: "/a", state: .brzy, sleepsInDays: 2)
        XCTAssertEqual(Formatovani.kdyUspi(soon), "uspím za 2 dny")

        let stale = Projekt(name: "b", path: "/b", state: .zastaraly, sleepsInDays: 2)
        XCTAssertEqual(Formatovani.kdyUspi(stale), "při příští kontrole")

        let bezLhuty = Projekt(name: "c", path: "/c", state: .brzy)
        XCTAssertEqual(Formatovani.kdyUspi(bezLhuty), "při příští kontrole")
    }

    func testNecinnost() {
        XCTAssertEqual(
            Formatovani.necinnost(Projekt(name: "a", path: "/a", state: .aktivni, idleDays: 5)),
            "nečinný 5 dní")
        XCTAssertEqual(
            Formatovani.necinnost(Projekt(name: "a", path: "/a", state: .aktivni, idleDays: 0)),
            "pracuješ dnes")
        XCTAssertEqual(
            Formatovani.necinnost(Projekt(name: "a", path: "/a", state: .aktivni)),
            "nečinnost neznámá")
    }

    func testKarantenaJenKdyzPlati() {
        let v = Projekt(name: "a", path: "/a", state: .spi,
                        inQuarantine: true,
                        quarantineUntil: Date(timeIntervalSince1970: 1_794_500_000))
        XCTAssertNotNil(Formatovani.karantena(v))
        let mimo = Projekt(name: "b", path: "/b", state: .spi, inQuarantine: false)
        XCTAssertNil(Formatovani.karantena(mimo))
    }

    func testSouhrnVHlavicce() {
        var s = Stav()
        s.projects = [
            Projekt(name: "a", path: "/a", state: .aktivni),
            Projekt(name: "b", path: "/b", state: .aktivni),
            Projekt(name: "c", path: "/c", state: .spi),
        ]
        s.quarantineKB = 1_258_291
        XCTAssertEqual(Formatovani.souhrn(s), "2 bdělé · 1 spí · karanténa 1,2 GB")

        var bezKarenteny = Stav()
        bezKarenteny.projects = [Projekt(name: "a", path: "/a", state: .aktivni)]
        XCTAssertEqual(Formatovani.souhrn(bezKarenteny), "1 bdělý")

        s.freedKB = 8_808_038
        XCTAssertEqual(Formatovani.souhrn(s), "2 bdělé · 1 spí · uvolněno 8,4 GB · karanténa 1,2 GB")
        s.freedKB = 0
        XCTAssertEqual(Formatovani.souhrn(s), "2 bdělé · 1 spí · karanténa 1,2 GB")
    }

    func testPopisIkonyProVoiceOver() {
        var s = Stav()
        s.projects = [
            Projekt(name: "a", path: "/a", state: .brzy),
            Projekt(name: "b", path: "/b", state: .zastaraly),
        ]
        XCTAssertEqual(Formatovani.popisIkony(s), "Dormant, 2 brzy k uspání")
        XCTAssertEqual(Formatovani.popisIkony(nil), "Dormant")
        XCTAssertEqual(Formatovani.popisIkony(Stav()), "Dormant")
    }
}

final class VerzeTests: XCTestCase {

    func testZVypisuPrikazu() {
        XCTAssertEqual(Verze.zVypisu("dormant 1.1.0"), "1.1.0")
        XCTAssertEqual(Verze.zVypisu("dormant 1.1.0\n"), "1.1.0")
        XCTAssertEqual(Verze.zVypisu("  dormant 2.0 \n"), "2.0")
        XCTAssertNil(Verze.zVypisu("dormant"))
        XCTAssertNil(Verze.zVypisu(""))
    }

    func testPorovnani() {
        XCTAssertTrue(Verze("1.1.0") < Verze("1.2.0"))
        XCTAssertTrue(Verze("1.9.0") < Verze("1.10.0"), "číselně, ne abecedně")
        XCTAssertTrue(Verze("1.1") < Verze("1.1.1"))
        XCTAssertFalse(Verze("1.1.0") < Verze("1.1"))
        XCTAssertFalse(Verze("1.1.0") < Verze("1.1.0"))
        XCTAssertTrue(Verze("1.1.0") < Verze("2.0.0"))
    }
}
