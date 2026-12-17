import XCTest

// Stav Ollamy a seznam modelů (5.5). Fixtures jsou skutečné výstupy
// `dormant modely` — s napodobeninou Ollamy i bez ní.

final class OllamaTests: XCTestCase {

    private func fixture(_ nazev: String) throws -> StavOllamy {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: "json"))
        return try StavOllamy.zJSON(try Data(contentsOf: u))
    }

    func testOllamaBezi() throws {
        let o = try fixture("modely-bezi")
        XCTAssertTrue(o.bezi)
        XCTAssertNil(o.chyba)
        XCTAssertEqual(o.url, "http://127.0.0.1:29517")
        XCTAssertEqual(o.modely, ["velky:70b", "testmodel:1b", "llama3.2:3b"],
                       "embedding modely filtruje CLI, aplikace je nekopíruje")
        XCTAssertEqual(o.pametGB, 8)
        XCTAssertEqual(o.automaticky, "llama3.2:3b")
        XCTAssertEqual(o.doporucene, ["gemma3:4b", "llama3.2:3b"])
        XCTAssertEqual(o.infoModelu.first, .init(name: "velky:70b", sizeGB: 40, fits: false))
    }

    // MARK: - Rady k výběru modelu (RadyAI)

    func testPopisModeluSVelikostiAVarovanim() throws {
        let o = try fixture("modely-bezi")
        XCTAssertEqual(RadyAI.popis("testmodel:1b", v: o), "testmodel:1b · 1 GB")
        XCTAssertEqual(RadyAI.popis("velky:70b", v: o), "velky:70b · 40 GB — moc velký pro tento Mac")
        XCTAssertEqual(RadyAI.popis("neznamy", v: o), "neznamy")
        XCTAssertEqual(RadyAI.automaticky(o), "automaticky (llama3.2:3b)")
    }

    func testVarovaniJenUModeluCoSeNevejde() throws {
        let o = try fixture("modely-bezi")
        XCTAssertNil(RadyAI.varovani(vybrany: "", o: o), "automaticky vybere model, který se vejde")
        XCTAssertNil(RadyAI.varovani(vybrany: "testmodel:1b", o: o))
        let v = try XCTUnwrap(RadyAI.varovani(vybrany: "velky:70b", o: o))
        XCTAssertTrue(v.contains("velky:70b (40 GB)") && v.contains("(8 GB)"), v)
    }

    func testPoznamkaJenUMalePameti() throws {
        var o = try fixture("modely-bezi")
        XCTAssertTrue(try XCTUnwrap(RadyAI.poznamkaOPameti(o)).contains("8 GB"))
        o.pametGB = 32
        XCTAssertNil(RadyAI.poznamkaOPameti(o))
    }

    func testDoporuceniNabidneInstalaciJenKdyzZadnyNeni() throws {
        var o = try fixture("modely-bezi")
        XCTAssertEqual(RadyAI.doporuceni(o), "Pro Mac s 8 GB paměti doporučujeme gemma3:4b nebo llama3.2:3b.",
                       "llama3.2:3b je nainstalovaný, instalace se nenabízí")
        o.modely = ["testmodel:1b"]
        XCTAssertEqual(RadyAI.doporuceni(o), "Pro Mac s 8 GB paměti doporučujeme gemma3:4b nebo llama3.2:3b. Nainstaluješ ho v Terminálu: ollama pull gemma3:4b")
    }

    func testRadyAnglicky() throws {
        Lokalizace.vynucenyJazyk = .en
        defer { Lokalizace.vynucenyJazyk = nil }
        let o = try fixture("modely-bezi")
        XCTAssertEqual(RadyAI.popis("velky:70b", v: o), "velky:70b · 40 GB — too large for this Mac")
        XCTAssertEqual(RadyAI.automaticky(o), "automatic (llama3.2:3b)")
        XCTAssertEqual(RadyAI.doporuceni(o), "For a Mac with 8 GB of memory we recommend gemma3:4b or llama3.2:3b.")
    }

    /// Scénář 10: vypnutá Ollama se musí dát poznat.
    func testOllamaNebezi() throws {
        let o = try fixture("modely-nebezi")
        XCTAssertFalse(o.bezi)
        XCTAssertTrue(o.modely.isEmpty)
        let chyba = try XCTUnwrap(o.chyba)
        XCTAssertTrue(chyba.contains("Connection refused"), chyba)
    }

    func testChybejiciPoleNevadi() throws {
        let o = try StavOllamy.zJSON(Data("{}".utf8))
        XCTAssertFalse(o.bezi, "když se nic neví, bereme to jako neběží")
        XCTAssertEqual(o.url, "")
        XCTAssertTrue(o.modely.isEmpty)
        XCTAssertNil(o.chyba)
    }

    func testVadnyPrvekVSeznamuSePreskoci() throws {
        let o = try StavOllamy.zJSON(Data(
            #"{"running":true,"models":["a",7,"b"],"error":null}"#.utf8))
        XCTAssertEqual(o.modely, ["a", "b"])
    }

    func testRozbityJSONVyhodiChybu() {
        XCTAssertThrowsError(try StavOllamy.zJSON(Data("tohle není JSON".utf8)))
    }
}

final class OllamaPrikazTests: XCTestCase {
    private var domov: URL!
    private var bin: URL!

    override func setUpWithError() throws {
        domov = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-ollama-" + UUID().uuidString)
        bin = domov.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: domov)
    }

    /// Falešný dormant, který na `modely` odpoví daným textem a kódem.
    private func falesny(vystup: String, kod: Int32 = 0) throws {
        let cesta = bin.appendingPathComponent("dormant")
        let soubor = bin.appendingPathComponent("modely.out")
        try vystup.write(to: soubor, atomically: true, encoding: .utf8)
        try """
        #!/bin/bash
        cat '\(soubor.path)'
        exit \(kod)
        """.write(to: cesta, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: cesta.path)
    }

    private func fixtureText(_ nazev: String) throws -> String {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: "json"))
        return try String(contentsOf: u, encoding: .utf8)
    }

    func testPrikazVratiStav() async throws {
        try falesny(vystup: try fixtureText("modely-bezi"))
        let o = try await DormantCLI(domov: domov.path).ollama()
        XCTAssertTrue(o.bezi)
        XCTAssertEqual(o.modely, ["velky:70b", "testmodel:1b", "llama3.2:3b"])
    }

    func testVypnutaOllamaNeniChybaPrikazu() async throws {
        // `dormant modely` skončí nulou i když Ollama neběží — ať to aplikace
        // umí ukázat jako stav, ne jako chybu.
        try falesny(vystup: try fixtureText("modely-nebezi"))
        let o = try await DormantCLI(domov: domov.path).ollama()
        XCTAssertFalse(o.bezi)
        XCTAssertNotNil(o.chyba)
    }

    func testNenulovyKodJeChyba() async throws {
        try falesny(vystup: "rozbito", kod: 1)
        do {
            _ = try await DormantCLI(domov: domov.path).ollama()
            XCTFail("kód 1 má být chyba")
        } catch let chyba as ChybaCLI {
            guard case .nenulovyKod = chyba else { return XCTFail("jiná chyba: \(chyba)") }
        }
    }

    func testNeplatnyJSONJeChyba() async throws {
        try falesny(vystup: "{tohle není JSON")
        do {
            _ = try await DormantCLI(domov: domov.path).ollama()
            XCTFail("neplatný JSON má být chyba")
        } catch let chyba as ChybaCLI {
            guard case .neplatnyJSON = chyba else { return XCTFail("jiná chyba: \(chyba)") }
        }
    }

    /// Scénář 10 v aplikaci: ani když příkaz selže, nesmí UI zůstat bez
    /// odpovědi — pro uživatele to znamená „neběží“.
    @MainActor
    func testStoreUkazeNebeziIKdyzPrikazSelze() async throws {
        try falesny(vystup: "rozbito", kod: 1)
        let store = StavStore(
            cli: DormantCLI(domov: domov.path),
            mezipamet: MezipametStavu(soubor: domov.appendingPathComponent("m.json")),
            pamet: PametVPameti())
        await store.zjistiOllamu()
        let o = try XCTUnwrap(store.ollama)
        XCTAssertFalse(o.bezi)
        XCTAssertNotNil(o.chyba)
    }

    @MainActor
    func testStorePrecteBeziciOllamu() async throws {
        try falesny(vystup: try fixtureText("modely-bezi"))
        let store = StavStore(
            cli: DormantCLI(domov: domov.path),
            mezipamet: MezipametStavu(soubor: domov.appendingPathComponent("m.json")),
            pamet: PametVPameti())
        await store.zjistiOllamu()
        XCTAssertEqual(store.ollama?.modely, ["velky:70b", "testmodel:1b", "llama3.2:3b"])
        XCTAssertFalse(store.ollamaZjistuji)
    }
}
