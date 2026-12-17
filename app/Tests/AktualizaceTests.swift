import XCTest

/// Náhrada za Sparkle: testy nikdy nic nestahují ani neinstalují.
final class FalesnyAktualizator: Aktualizator {
    var automaticky = true
    var jdeZkontrolovat = true
    private(set) var kontrol = 0

    func zkontroluj() { kontrol += 1 }
}

final class AktualizaceTests: XCTestCase {
    private var korenApp: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    func testBezSparkluNicNejde() {
        let a = Aktualizace()
        XCTAssertFalse(a.dostupne)
        XCTAssertFalse(a.jdeZkontrolovat)
        a.zkontroluj()
        a.nastavAutomaticky(true)
        XCTAssertFalse(a.automaticky)
    }

    func testPripojeniPrevezmeStavOdSparklu() {
        let a = Aktualizace(), f = FalesnyAktualizator()
        f.automaticky = false
        a.pripoj(f)
        XCTAssertTrue(a.dostupne)
        XCTAssertFalse(a.automaticky)
        a.nastavAutomaticky(true)
        XCTAssertTrue(a.automaticky)
        XCTAssertTrue(f.automaticky)
    }

    func testRucniKontrolaJdeDoSparklu() {
        let a = Aktualizace(), f = FalesnyAktualizator()
        a.pripoj(f)
        a.zkontroluj()
        XCTAssertEqual(f.kontrol, 1)
        f.jdeZkontrolovat = false
        XCTAssertFalse(a.jdeZkontrolovat)
    }

    /// Kontrola na pozadí: proužek v menu, ne okno přes rozdělanou práci.
    func testNalezenaNaPozadiCekaVMenu() {
        let a = Aktualizace()
        a.nalezena(verze: "1.4.0", ukazeSam: false)
        XCTAssertEqual(a.cekajici, "1.4.0")
        XCTAssertEqual(Aktualizace.textProuzku("1.4.0"), "Je k dispozici Dormant 1.4.0")
        a.videna()
        XCTAssertNil(a.cekajici)
    }

    /// Když okno ukáže Sparkle sám (ruční kontrola), proužek být nemá.
    func testUkazanaSparklemProuzekNema() {
        let a = Aktualizace()
        a.nalezena(verze: "1.4.0", ukazeSam: false)
        a.nalezena(verze: "1.4.1", ukazeSam: true)
        XCTAssertNil(a.cekajici)
        a.nalezena(verze: "1.4.1", ukazeSam: false)
        a.konecRelace()
        XCTAssertNil(a.cekajici)
    }

    func testPopisVerze() {
        XCTAssertEqual(Aktualizace.popisVerze(kratka: "1.4.0", build: "1.4.0"), "Verze 1.4.0")
        XCTAssertEqual(Aktualizace.popisVerze(kratka: "1.4.0", build: "7"), "Verze 1.4.0 (7)")
        XCTAssertEqual(Aktualizace.popisVerze(kratka: nil, build: nil), "Verze ?")
    }

    func testZkusebniFeedJenPriZkousce() {
        let url = "http://127.0.0.1:8123/appcast.xml"
        XCTAssertNil(Aktualizace.zkusebniFeed(["DORMANT_FEED_URL": url]))
        XCTAssertEqual(Aktualizace.zkusebniFeed(["DORMANT_TEST": "1", "DORMANT_FEED_URL": url]), url)
        XCTAssertNil(Aktualizace.zkusebniFeed(["DORMANT_TEST": "1", "DORMANT_FEED_URL": "file:///tmp/a.xml"]))
        XCTAssertNil(Aktualizace.zkusebniFeed(["DORMANT_TEST": "1", "DORMANT_FEED_URL": ""]))
        XCTAssertNil(Aktualizace.zkusebniFeed(["DORMANT_TEST": "1"]))
    }

    /// Bez veřejného klíče a https seznamu verzí by Sparkle aktualizace
    /// neověřil; stávající instalace by pak nové verze nikdy nepřijaly.
    func testInfoPlistMaSeznamVerziAKlic() throws {
        let yml = try String(contentsOf: korenApp.appendingPathComponent("project.yml"), encoding: .utf8)
        XCTAssertTrue(yml.contains(
            "SUFeedURL: https://github.com/NexusSync-Systems/dormant-releases/releases/latest/download/appcast.xml"))
        let klic = yml.components(separatedBy: "\n")
            .first { $0.contains("SUPublicEDKey:") }?
            .components(separatedBy: "SUPublicEDKey:").last?
            .trimmingCharacters(in: .whitespaces) ?? ""
        XCTAssertEqual(Data(base64Encoded: klic)?.count, 32, "veřejný klíč Ed25519 má 32 bajtů")
        XCTAssertTrue(yml.contains("SURequireSignedFeed: true"))
        XCTAssertTrue(yml.contains("SUVerifyUpdateBeforeExtraction: true"))
        XCTAssertTrue(yml.contains("CURRENT_PROJECT_VERSION: \"$(MARKETING_VERSION)\""),
                      "Sparkle porovnává CFBundleVersion, musí růst s verzí")
    }
}
