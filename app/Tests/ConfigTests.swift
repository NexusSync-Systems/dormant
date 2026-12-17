import XCTest

// Zápis do ~/.dormant/config (5.5). Config je shell skript, který `dormant`
// načítá přes `.`, takže se do něj nesmí dostat nic spustitelného.

final class ConfigTests: XCTestCase {

    // MARK: - Nahrazení vs. připojení

    func testZachovaKomentareAPoradi() throws {
        let puvodni = """
        # Nastavení spánku
        # po kolika dnech uspat
        STALE_DAYS=30

        # macOS notifikace
        NOTIFY=1
        """
        let novy = try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0))
        XCTAssertEqual(novy, """
        # Nastavení spánku
        # po kolika dnech uspat
        STALE_DAYS=30

        # macOS notifikace
        NOTIFY=0

        """)
    }

    func testPripojiKdyzKlicChybi() throws {
        let puvodni = "# jen komentář\nSTALE_DAYS=30\n"
        let novy = try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0))
        XCTAssertEqual(novy, "# jen komentář\nSTALE_DAYS=30\nNOTIFY=0\n")
    }

    func testZakomentovanyRadekSeNepocita() throws {
        // config.example má #NOTIFY=1 — to není přiřazení, hodnota se připojí.
        let puvodni = "# macOS notifikace\n#NOTIFY=1\n"
        let novy = try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0))
        XCTAssertEqual(novy, "# macOS notifikace\n#NOTIFY=1\nNOTIFY=0\n")
    }

    func testNahradiPosledniPrirazeni() throws {
        // Shell použije poslední, takže se musí přepsat to poslední.
        let puvodni = "NOTIFY=1\nSTALE_DAYS=30\nNOTIFY=1\n"
        let novy = try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0))
        XCTAssertEqual(novy, "NOTIFY=1\nSTALE_DAYS=30\nNOTIFY=0\n")
    }

    func testPrazdnySoubor() throws {
        XCTAssertEqual(try ZapisConfigu.uprav("", klic: "NOTIFY", hodnota: .cislo(0)),
                       "NOTIFY=0\n")
    }

    func testSouborBezKoncovehoRadku() throws {
        XCTAssertEqual(try ZapisConfigu.uprav("STALE_DAYS=30", klic: "NOTIFY", hodnota: .cislo(0)),
                       "STALE_DAYS=30\nNOTIFY=0\n")
    }

    func testPoznaExportAOdsazeni() throws {
        let puvodni = "  export NOTIFY=1\n"
        XCTAssertEqual(try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0)),
                       "NOTIFY=0\n")
    }

    func testPodobnyKlicSeNeprepise() throws {
        let puvodni = "NOTIFY_EXTRA=1\n"
        XCTAssertEqual(try ZapisConfigu.uprav(puvodni, klic: "NOTIFY", hodnota: .cislo(0)),
                       "NOTIFY_EXTRA=1\nNOTIFY=0\n")
    }

    // MARK: - Hodnoty

    func testTextVJednoduchychUvozovkach() throws {
        XCTAssertEqual(try ZapisConfigu.zformatuj(.text("/Users/zdenek/Projects")),
                       "'/Users/zdenek/Projects'")
        XCTAssertEqual(try ZapisConfigu.zformatuj(.prazdno), "''")
        XCTAssertEqual(try ZapisConfigu.zformatuj(.cislo(45)), "45")
    }

    func testApostrofSeEskapuje() throws {
        XCTAssertEqual(try ZapisConfigu.zformatuj(.text("/Users/a'b/Projects")),
                       "'/Users/a'\\''b/Projects'")
    }

    func testNebezpecneHodnotySeOdmitnou() {
        for zla in ["$(rm -rf /)", "`whoami`", "prvni\ndruhy", "a\rb"] {
            XCTAssertThrowsError(try ZapisConfigu.zformatuj(.text(zla)),
                                 "mělo se odmítnout: \(zla)")
        }
    }

    func testObycejnyDolarProjde() throws {
        // Samotný $ je v jednoduchých uvozovkách neškodný.
        XCTAssertEqual(try ZapisConfigu.zformatuj(.text("/Users/a$b")), "'/Users/a$b'")
    }

    func testRozsahCisel() throws {
        XCTAssertEqual(try ZapisConfigu.cislo(45, klic: "STALE_DAYS", rozsah: 7...365),
                       .cislo(45))
        XCTAssertThrowsError(try ZapisConfigu.cislo(3, klic: "STALE_DAYS", rozsah: 7...365))
        XCTAssertThrowsError(try ZapisConfigu.cislo(400, klic: "STALE_DAYS", rozsah: 7...365))
    }

    func testNeplatnyKlic() {
        for klic in ["notify", "1NOTIFY", "NO-TIFY", "", "NOTIFY;rm"] {
            XCTAssertThrowsError(try ZapisConfigu.uprav("", klic: klic, hodnota: .cislo(0)),
                                 "mělo se odmítnout: \(klic)")
        }
    }

    // MARK: - Zápis na disk a ověření

    /// Falešný dormant, který buď projde, nebo spadne — abychom ověřili,
    /// že se při chybě vrátí původní soubor.
    private func pripravDomov(stavFunguje: Bool) throws -> (URL, DormantCLI) {
        let domov = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-config-" + UUID().uuidString)
        let bin = domov.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: domov.appendingPathComponent(".dormant"), withIntermediateDirectories: true)
        let json = #"{"version":"1.1.0","projects":[]}"#
        let skript = stavFunguje
            ? "#!/bin/bash\necho '\(json)'\n"
            : "#!/bin/bash\necho 'config: syntax error' >&2\nexit 1\n"
        let cesta = bin.appendingPathComponent("dormant")
        try skript.write(to: cesta, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cesta.path)
        return (domov, DormantCLI(domov: domov.path))
    }

    func testZapisAOvereniProjde() async throws {
        let (domov, cli) = try pripravDomov(stavFunguje: true)
        defer { try? FileManager.default.removeItem(at: domov) }
        let spravce = SpravceConfigu(cli: cli)
        try "# komentář\nNOTIFY=1\n".write(toFile: spravce.cesta, atomically: true, encoding: .utf8)

        try await spravce.nastav("NOTIFY", .cislo(0))
        XCTAssertEqual(spravce.text(), "# komentář\nNOTIFY=0\n")
    }

    func testPriChybeOvereniSeVratiPuvodniSoubor() async throws {
        let (domov, cli) = try pripravDomov(stavFunguje: false)
        defer { try? FileManager.default.removeItem(at: domov) }
        let spravce = SpravceConfigu(cli: cli)
        let puvodni = "# komentář\nNOTIFY=1\n"
        try puvodni.write(toFile: spravce.cesta, atomically: true, encoding: .utf8)

        do {
            try await spravce.nastav("NOTIFY", .cislo(0))
            XCTFail("ověření mělo selhat")
        } catch let chyba as ZapisConfigu.Chyba {
            guard case .overeniSelhalo = chyba else { return XCTFail("jiná chyba: \(chyba)") }
        }
        XCTAssertEqual(spravce.text(), puvodni, "soubor se měl vrátit do původního stavu")
    }

    func testKdyzConfigNebylAOvereniSelzeNezustaneNic() async throws {
        let (domov, cli) = try pripravDomov(stavFunguje: false)
        defer { try? FileManager.default.removeItem(at: domov) }
        let spravce = SpravceConfigu(cli: cli)
        XCTAssertFalse(FileManager.default.fileExists(atPath: spravce.cesta))

        _ = try? await spravce.nastav("NOTIFY", .cislo(0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: spravce.cesta),
                       "když tam config nebyl, nemá po neúspěchu zůstat")
    }
}

// MARK: - Klíče, které zapisuje Nastavení (5.5)

final class KliceNastaveniTests: XCTestCase {

    func testVsechnyRozsahyZeZadani() throws {
        // Obecné
        XCTAssertNoThrow(try ZapisConfigu.cislo(7, klic: "STALE_DAYS", rozsah: 7...365))
        XCTAssertNoThrow(try ZapisConfigu.cislo(365, klic: "STALE_DAYS", rozsah: 7...365))
        XCTAssertThrowsError(try ZapisConfigu.cislo(6, klic: "STALE_DAYS", rozsah: 7...365))

        XCTAssertNoThrow(try ZapisConfigu.cislo(1, klic: "WARN_DAYS", rozsah: 1...14))
        XCTAssertThrowsError(try ZapisConfigu.cislo(0, klic: "WARN_DAYS", rozsah: 1...14))
        XCTAssertThrowsError(try ZapisConfigu.cislo(15, klic: "WARN_DAYS", rozsah: 1...14))

        // 0 = mazat hned, takže nula projít musí
        XCTAssertNoThrow(try ZapisConfigu.cislo(0, klic: "QUARANTINE_DAYS", rozsah: 0...60))
        XCTAssertNoThrow(try ZapisConfigu.cislo(60, klic: "QUARANTINE_DAYS", rozsah: 0...60))
        XCTAssertThrowsError(try ZapisConfigu.cislo(61, klic: "QUARANTINE_DAYS", rozsah: 0...60))
    }

    func testPrepinaceSePisouJakoCisla() throws {
        // `dormant` testuje AUTO_APPLY i NOTIFY přes `= 1`.
        XCTAssertEqual(try ZapisConfigu.uprav("", klic: "AUTO_APPLY", hodnota: .cislo(1)),
                       "AUTO_APPLY=1\n")
        XCTAssertEqual(try ZapisConfigu.uprav("", klic: "AUTO_APPLY", hodnota: .cislo(0)),
                       "AUTO_APPLY=0\n")
    }

    func testSeznamSlozek() throws {
        XCTAssertEqual(
            try ZapisConfigu.zformatuj(
                try ZapisConfigu.seznam(["/Users/a/Projects", "/Users/a/Work"], klic: "ROOTS")),
            "'/Users/a/Projects /Users/a/Work'")
    }

    func testSeznamOdmitneMezeruVCeste() {
        // `dormant` dělí ROOTS podle mezer — cesta s mezerou by config rozbila.
        XCTAssertThrowsError(
            try ZapisConfigu.seznam(["/Users/a/Google Drive"], klic: "ROOTS")) { chyba in
            let popis = (chyba as? ZapisConfigu.Chyba)?.errorDescription ?? ""
            XCTAssertTrue(popis.contains("mezeru"), popis)
            XCTAssertTrue(popis.contains("ROOTS"), popis)
        }
    }

    func testSeznamPreskociPrazdneAOrezeMezery() throws {
        XCTAssertEqual(try ZapisConfigu.seznam(["  _archive ", "", "  "], klic: "EXCLUDE"),
                       .text("_archive"))
        XCTAssertEqual(try ZapisConfigu.seznam([], klic: "EXCLUDE"), .prazdno)
    }

    func testZapisSeznamuDoSouboru() throws {
        let puvodni = "# složky s projekty\nROOTS=\"$HOME/Projects\"\n"
        let novy = try ZapisConfigu.uprav(
            puvodni, klic: "ROOTS",
            hodnota: try ZapisConfigu.seznam(["/Users/a/Projects", "/Users/a/Work"], klic: "ROOTS"))
        XCTAssertEqual(novy, "# složky s projekty\nROOTS='/Users/a/Projects /Users/a/Work'\n")
    }
}
