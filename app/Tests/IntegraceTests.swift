import XCTest

// Integrační test podle 9.2: v dočasném HOME se založí dva projekty
// s lokálním „GitHubem“ (bare repo), pak se skutečným `dormant` jeden
// uspí a probudí a ověří se stavy v JSON.
//
// Skutečných projektů v ~/Projects se test nedotkne — HOME je dočasné.

final class IntegraceTests: XCTestCase {
    private var t: URL!
    private var domov: URL!
    private var dormant: String!

    /// Kořen repozitáře — soubor je app/Tests/IntegraceTests.swift.
    private var korenRepa: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    override func setUpWithError() throws {
        dormant = korenRepa.appendingPathComponent("dormant").path
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: dormant),
                          "příkaz dormant v kořeni repa nenalezen")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/git"),
                          "git není k dispozici")

        t = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-integrace-" + UUID().uuidString)
        domov = t.appendingPathComponent("home")
        for slozka in [domov.appendingPathComponent("Projects"),
                       t.appendingPathComponent("gh"),
                       domov.appendingPathComponent(".dormant")] {
            try FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
        }
        // Bez AI shrnutí — test nemá záviset na Ollamě.
        try "AI_SUMMARY=0\nNOTIFY=0\n".write(
            to: domov.appendingPathComponent(".dormant/config"),
            atomically: true, encoding: .utf8)
        for (klic, hodnota) in ["user.email": "test@example.com", "user.name": "Test",
                                "init.defaultBranch": "main"] {
            try git(["config", "--global", klic, hodnota])
        }
    }

    override func tearDownWithError() throws {
        if let t { try? FileManager.default.removeItem(at: t) }
    }

    // MARK: - Pomocné

    @discardableResult
    private func spust(_ program: String, _ argumenty: [String],
                       vePracovni: URL? = nil,
                       dalsiProstredi: [String: String] = [:]) throws -> VysledekPrikazu {
        let proces = Process()
        proces.executableURL = URL(fileURLWithPath: program)
        proces.arguments = argumenty
        proces.currentDirectoryURL = vePracovni
        var prostredi = [
            "HOME": domov.path,
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/usr/sbin:/sbin:/bin",
            "GIT_CONFIG_NOSYSTEM": "1",
            "LANG": "cs_CZ.UTF-8",
            // Testy kontrolují české hlášky; jazyk Macu je řídit nesmí (EN-SPEC).
            "DORMANT_LANG": "cs",
        ]
        prostredi.merge(dalsiProstredi) { _, nove in nove }
        proces.environment = prostredi
        let vystup = Pipe(), chyby = Pipe()
        proces.standardOutput = vystup
        proces.standardError = chyby
        proces.standardInput = FileHandle(forReadingAtPath: "/dev/null")
        try proces.run()
        let o = vystup.fileHandleForReading.readDataToEndOfFile()
        let e = chyby.fileHandleForReading.readDataToEndOfFile()
        proces.waitUntilExit()
        return VysledekPrikazu(
            kod: proces.terminationStatus,
            vystup: String(data: o, encoding: .utf8) ?? "",
            chyby: String(data: e, encoding: .utf8) ?? "")
    }

    @discardableResult
    private func git(_ argumenty: [String], v slozka: URL? = nil,
                     dalsi: [String: String] = [:]) throws -> VysledekPrikazu {
        try spust("/usr/bin/git", argumenty, vePracovni: slozka, dalsiProstredi: dalsi)
    }

    /// Projekt s lokálním bare repem a prvním commitem (jako tests/test_cli.sh).
    private func zalozProjekt(_ nazev: String) throws {
        let bare = t.appendingPathComponent("gh/\(nazev).git")
        let prace = domov.appendingPathComponent("Projects/\(nazev)")
        try git(["init", "-q", "--bare", bare.path])
        try git(["clone", "-q", bare.path, prace.path])
        try ".env\n".write(to: prace.appendingPathComponent(".gitignore"),
                           atomically: true, encoding: .utf8)
        try "print(1)\n".write(to: prace.appendingPathComponent("app.py"),
                               atomically: true, encoding: .utf8)
        // Lokální soubor mimo git — po probuzení musí být zpátky.
        try "TOKEN=tajne\n".write(to: prace.appendingPathComponent(".env"),
                                  atomically: true, encoding: .utf8)
        try git(["add", "-A"], v: prace)
        try git(["commit", "-qm", "Založení"], v: prace)
        try git(["push", "-q", "-u", "origin", "main"], v: prace)
    }

    private func stav() throws -> Stav {
        let v = try spust(dormant, ["stav", "--json"])
        XCTAssertEqual(v.kod, 0, "stav --json: \(v.chyby)")
        return try Stav.zJSON(Data(v.vystup.utf8))
    }

    private func projekt(_ nazev: String, _ s: Stav) throws -> Projekt {
        try XCTUnwrap(s.projects.first { $0.name == nazev }, "projekt \(nazev) chybí")
    }

    /// Posune veškerou aktivitu projektu o `dni` do minulosti — stejně
    /// jako `age()` v tests/test_cli.sh.
    private func zestarni(_ nazev: String, dni: Int) throws {
        let prace = domov.appendingPathComponent("Projects/\(nazev)")
        let kdy = Int(Date().timeIntervalSince1970) - dni * 86400
        try git(["commit", "-q", "--allow-empty", "-m", "starsi"], v: prace,
                dalsi: ["GIT_COMMITTER_DATE": "\(kdy) +0000",
                        "GIT_AUTHOR_DATE": "\(kdy) +0000"])
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMddHHmm.ss"
        let stopka = f.string(from: Date(timeIntervalSince1970: Double(kdy)))
        try spust("/usr/bin/find", [prace.path, "-exec", "/usr/bin/touch", "-h", "-t", stopka,
                                    "{}", "+"])
    }

    // MARK: - Test

    func testUspaniAProbuzeniJednohoProjektu() throws {
        try zalozProjekt("prvni")
        try zalozProjekt("druhy")

        // 1) oba bdělé
        var s = try stav()
        XCTAssertEqual(s.projects.count, 2)
        XCTAssertEqual(try projekt("prvni", s).state, .aktivni)
        XCTAssertEqual(try projekt("druhy", s).state, .aktivni)

        // 2) zkouška nic nemění
        let zkouska = try spust(dormant, ["uspi", "prvni", "--zkouska"])
        XCTAssertEqual(zkouska.kod, 0, "čistý projekt má jít uspat: \(zkouska.vystup)")
        let plan = PlanUspani.rozeber(zkouska.vystup, kod: zkouska.kod)
        XCTAssertTrue(plan.jdeUspat)
        XCTAssertEqual(plan.klice, [".env"], "lokální soubor mimo git je vidět v plánu")
        XCTAssertEqual(try projekt("prvni", try stav()).state, .aktivni,
                       "po zkoušce musí být projekt pořád bdělý")

        // 3) uspání
        let uspani = try spust(dormant, ["uspi", "prvni", "--ano"])
        XCTAssertEqual(uspani.kod, 0, "uspání selhalo: \(uspani.chyby)")
        s = try stav()
        let spici = try projekt("prvni", s)
        XCTAssertEqual(spici.state, .spi)
        XCTAssertNotNil(spici.sleptAt)
        XCTAssertTrue(spici.inQuarantine, "výchozí karanténa je 7 dní")
        XCTAssertEqual(try projekt("druhy", s).state, .aktivni,
                       "druhý projekt se nesměl dotknout")

        // ve složce zůstala jen cedulka
        let obsah = try FileManager.default.contentsOfDirectory(
            atPath: domov.appendingPathComponent("Projects/prvni").path)
        XCTAssertFalse(obsah.contains("app.py"), "kód měl z disku zmizet: \(obsah)")
        XCTAssertTrue(obsah.contains("DORMANT.md"), "cedulka chybí: \(obsah)")

        // 4) probuzení — shrnutí se čte před probuzením
        let klient = DormantCLI(domov: domov.path)
        _ = klient.shrnutiZeSouboru(spici.summaryPath)
        let probuzeni = try spust(dormant, ["probud", "prvni"])
        XCTAssertEqual(probuzeni.kod, 0, "probuzení selhalo: \(probuzeni.chyby)")
        let vysledek = VysledekProbuzeni.rozeber(probuzeni.vystup)
        XCTAssertTrue(vysledek.zKarenteny, "do 7 dnů se budí z karantény")
        XCTAssertEqual(vysledek.nazev, "prvni")

        s = try stav()
        XCTAssertEqual(try projekt("prvni", s).state, .aktivni)
        let poProbuzeni = domov.appendingPathComponent("Projects/prvni")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: poProbuzeni.appendingPathComponent("app.py").path), "kód se nevrátil")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: poProbuzeni.appendingPathComponent(".env").path),
            "lokální soubor z trezoru se nevrátil")
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: poProbuzeni.appendingPathComponent("DORMANT.md").path), "cedulka zůstala")
    }

    func testNecommitnutaZmenaZablokujeUspani() throws {
        try zalozProjekt("prvni")
        let prace = domov.appendingPathComponent("Projects/prvni")
        try "print(2)\n".write(to: prace.appendingPathComponent("app.py"),
                               atomically: true, encoding: .utf8)

        let v = try spust(dormant, ["uspi", "prvni", "--zkouska"])
        XCTAssertEqual(v.kod, 2, "necommitnutá změna musí blokovat (scénář 3)")
        let plan = PlanUspani.rozeber(v.vystup, kod: v.kod)
        XCTAssertFalse(plan.jdeUspat)
        XCTAssertTrue(plan.duvody.contains { $0.contains("necommitnuté") },
                      "důvody: \(plan.duvody)")
        XCTAssertEqual(try projekt("prvni", try stav()).state, .aktivni,
                       "nic se nesmělo stát")
    }

    func testOchranaAJejiZruseni() throws {
        try zalozProjekt("prvni")
        let klient = DormantCLI(domov: domov.path)

        let zapni = try spust(dormant, ["chran", "prvni"])
        XCTAssertEqual(zapni.kod, 0)
        XCTAssertEqual(try projekt("prvni", try stav()).state, .chraneny)

        // Chráněný projekt nejde uspat žádnou cestou z UI (12).
        let zkouska = try spust(dormant, ["uspi", "prvni", "--zkouska"])
        XCTAssertEqual(zkouska.kod, 2)
        XCTAssertTrue(PlanUspani.rozeber(zkouska.vystup, kod: 2).duvody
                        .contains { $0.contains("chráněný") })

        let vypni = try spust(dormant, ["odchran", "prvni"])
        XCTAssertEqual(vypni.kod, 0, "odchran musí vracet kód 0, jinak UI hlásí chybu")
        XCTAssertEqual(try projekt("prvni", try stav()).state, .aktivni)
        XCTAssertNotNil(klient)
    }
}


// MARK: - Scénář 9: změna nastavení (M4)

final class NastaveniIntegraceTests: XCTestCase {
    private var t: URL!
    private var domov: URL!
    private var dormant: String!

    private var korenRepa: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    override func setUpWithError() throws {
        dormant = korenRepa.appendingPathComponent("dormant").path
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: dormant),
                          "příkaz dormant v kořeni repa nenalezen")
        t = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-nastaveni-" + UUID().uuidString)
        domov = t.appendingPathComponent("home")
        for slozka in [domov.appendingPathComponent("Projects"),
                       domov.appendingPathComponent(".dormant"),
                       domov.appendingPathComponent(".local/bin")] {
            try FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
        }
        // Skutečný dormant jako nainstalovaný příkaz, aby ho našel DormantCLI.
        try FileManager.default.createSymbolicLink(
            atPath: domov.appendingPathComponent(".local/bin/dormant").path,
            withDestinationPath: dormant)
    }

    override func tearDownWithError() throws {
        if let t { try? FileManager.default.removeItem(at: t) }
    }

    private var configCesta: String { domov.appendingPathComponent(".dormant/config").path }

    /// Scénář 9: změna STALE_DAYS v Nastavení — config má novou hodnotu,
    /// komentáře zůstaly a stav se přepočítal.
    @MainActor
    func testZmenaStaleDaysPrepocitaStav() async throws {
        let puvodniConfig = """
        # Nastavení spánku — ruční komentář, který musí zůstat
        AI_SUMMARY=0
        NOTIFY=0

        # po kolika dnech nečinnosti uspat
        STALE_DAYS=60
        """
        try puvodniConfig.write(toFile: configCesta, atomically: true, encoding: .utf8)

        // Projekt bez remote je sice blokovaný k uspání, ale stav se počítá
        // jen z nečinnosti — na přepočet stavů to stačí.
        let prace = domov.appendingPathComponent("Projects/stary")
        try FileManager.default.createDirectory(at: prace, withIntermediateDirectories: true)
        try spustGit(["init", "-q"], v: prace)
        try "print(1)\n".write(to: prace.appendingPathComponent("app.py"),
                                atomically: true, encoding: .utf8)
        try spustGit(["config", "user.email", "t@e.cz"], v: prace)
        try spustGit(["config", "user.name", "T"], v: prace)
        try spustGit(["add", "-A"], v: prace)
        let kdy = Int(Date().timeIntervalSince1970) - 20 * 86400
        try spustGit(["commit", "-qm", "stary"], v: prace,
                     dalsi: ["GIT_COMMITTER_DATE": "\(kdy) +0000",
                             "GIT_AUTHOR_DATE": "\(kdy) +0000"])
        try zestarni(prace, kdy: kdy)

        let store = StavStore(
            cli: DormantCLI(domov: domov.path),
            mezipamet: MezipametStavu(soubor: t.appendingPathComponent("mezipamet.json")),
            pamet: PametVPameti())

        await store.obnovRychle()
        XCTAssertEqual(store.stav?.settings.staleDays, 60)
        XCTAssertEqual(store.stav?.projects.first?.state, .aktivni,
                       "20 dní nečinnosti při STALE_DAYS=60 je aktivní")

        // Změna v Nastavení.
        try await store.nastavCislo("STALE_DAYS", 14, rozsah: 7...365)

        let novyConfig = try String(contentsOfFile: configCesta, encoding: .utf8)
        XCTAssertTrue(novyConfig.contains("STALE_DAYS=14"), novyConfig)
        XCTAssertFalse(novyConfig.contains("STALE_DAYS=60"))
        XCTAssertTrue(novyConfig.contains("# Nastavení spánku — ruční komentář, který musí zůstat"),
                      "komentáře musí zůstat")
        XCTAssertTrue(novyConfig.contains("# po kolika dnech nečinnosti uspat"))
        XCTAssertTrue(novyConfig.contains("NOTIFY=0"), "ostatní klíče zůstanou")

        XCTAssertEqual(store.stav?.settings.staleDays, 14, "stav se přepočítal")
        XCTAssertEqual(store.stav?.projects.first?.state, .zastaraly,
                       "20 dní nečinnosti při STALE_DAYS=14 je stale")
    }

    @MainActor
    func testHodnotaMimoRozsahSeNezapise() async throws {
        try "STALE_DAYS=30\n".write(toFile: configCesta, atomically: true, encoding: .utf8)
        let store = StavStore(
            cli: DormantCLI(domov: domov.path),
            mezipamet: MezipametStavu(soubor: t.appendingPathComponent("mezipamet.json")),
            pamet: PametVPameti())

        do {
            try await store.nastavCislo("STALE_DAYS", 3, rozsah: 7...365)
            XCTFail("3 dny jsou mimo rozsah 7–365")
        } catch let chyba as ZapisConfigu.Chyba {
            guard case .cisloMimoRozsah = chyba else { return XCTFail("jiná chyba: \(chyba)") }
        }
        XCTAssertEqual(try String(contentsOfFile: configCesta, encoding: .utf8),
                       "STALE_DAYS=30\n", "config se nesměl změnit")
    }

    // MARK: - Pomocné

    @discardableResult
    private func spustGit(_ argumenty: [String], v slozka: URL,
                          dalsi: [String: String] = [:]) throws -> VysledekPrikazu {
        let proces = Process()
        proces.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proces.arguments = argumenty
        proces.currentDirectoryURL = slozka
        var prostredi = [
            "HOME": domov.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "GIT_CONFIG_NOSYSTEM": "1",
        ]
        prostredi.merge(dalsi) { _, nove in nove }
        proces.environment = prostredi
        let vystup = Pipe(), chyby = Pipe()
        proces.standardOutput = vystup
        proces.standardError = chyby
        try proces.run()
        let o = vystup.fileHandleForReading.readDataToEndOfFile()
        let e = chyby.fileHandleForReading.readDataToEndOfFile()
        proces.waitUntilExit()
        return VysledekPrikazu(kod: proces.terminationStatus,
                               vystup: String(data: o, encoding: .utf8) ?? "",
                               chyby: String(data: e, encoding: .utf8) ?? "")
    }

    private func zestarni(_ slozka: URL, kdy: Int) throws {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMddHHmm.ss"
        let stopka = f.string(from: Date(timeIntervalSince1970: Double(kdy)))
        let proces = Process()
        proces.executableURL = URL(fileURLWithPath: "/usr/bin/find")
        proces.arguments = [slozka.path, "-exec", "/usr/bin/touch", "-h", "-t", stopka, "{}", "+"]
        try proces.run()
        proces.waitUntilExit()
    }
}
