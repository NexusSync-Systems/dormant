import XCTest
import SwiftUI
import AppKit

// Kouřové testy UI: každý pohled se opravdu vykreslí (vyhodnotí se `body`
// a proběhne rozvržení). Nehledají vzhled, ale pády a chybějící data —
// třeba prázdný stav, neznámý stav projektu nebo chybějící velikosti.

final class PohledyTests: XCTestCase {
    private var slozka: URL!
    private var store: StavStore!

    override func setUpWithError() throws {
        slozka = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-pohledy-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
        store = try storeSFixture("stav-plny")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: slozka)
    }

    /// Store, který si poslední stav načte z fixture (stejnou cestou jako
    /// z mezipaměti po startu aplikace).
    private func storeSFixture(_ nazev: String) throws -> StavStore {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: "json"))
        let kopie = slozka.appendingPathComponent("\(nazev)-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: u, to: kopie)
        return StavStore(cli: DormantCLI(domov: slozka.path),
                         mezipamet: MezipametStavu(soubor: kopie))
    }

    /// Vykreslí pohled a vynutí rozvržení — tím se vyhodnotí celé `body`.
    private func vykresli<V: View>(_ pohled: V, sirka: CGFloat = 380,
                                   vyska: CGFloat = 700) {
        let hostitel = NSHostingView(rootView: pohled)
        hostitel.frame = NSRect(x: 0, y: 0, width: sirka, height: vyska)
        hostitel.layoutSubtreeIfNeeded()
        XCTAssertFalse(hostitel.fittingSize.width.isNaN)
    }

    // MARK: - Menu

    func testMenuSeVykresli() throws {
        XCTAssertNotNil(store.stav, "fixture se měla načíst z mezipaměti")
        vykresli(MenuPohled(store: store))
    }

    func testMenuSPrazdnymSeznamem() throws {
        let prazdny = try storeSFixture("stav-prazdny")
        XCTAssertEqual(prazdny.stav?.projects.count, 0)
        vykresli(MenuPohled(store: prazdny))
    }

    func testMenuSNeznamymStavem() throws {
        let neznamy = try storeSFixture("stav-neznamy-stav")
        vykresli(MenuPohled(store: neznamy))
    }

    func testMenuBezVelikosti() throws {
        let rychly = try storeSFixture("stav-rychly")
        vykresli(MenuPohled(store: rychly))
    }

    // MARK: - Řádky pro každý stav

    func testRadekProKazdyStav() {
        let stavy: [StavProjektu] = [.aktivni, .brzy, .zastaraly, .chraneny, .spi,
                                     .neznamy("frozen"), .neznamy("")]
        for stav in stavy {
            let p = Projekt(name: "projekt", path: "/Users/test/Projects/projekt",
                            state: stav, idleDays: 5, sleepsInDays: 2, sizeKB: 2048,
                            url: "git@github.com:a/b.git",
                            sleptAt: Date(), inQuarantine: true,
                            quarantineUntil: Date().addingTimeInterval(86400),
                            summaryPath: "/Users/test/Projects/projekt/DORMANT.md")
            vykresli(RadekProjektu(store: store, projekt: p), vyska: 60)
        }
    }

    func testRadekBezNepovinnychPoli() {
        let p = Projekt(name: "chudy", path: "/Users/test/Projects/chudy", state: .neznamy(""))
        vykresli(RadekProjektu(store: store, projekt: p), vyska: 60)
    }

    // MARK: - Okna akcí

    func testOknaAkciSeVykresli() throws {
        let p = try XCTUnwrap(store.stav?.projects.first)
        vykresli(PlanUspaniPohled(store: store, projekt: p, oknoId: "t"), sirka: 480, vyska: 440)
        vykresli(ProbuzeniPohled(store: store, projekt: p, oknoId: "t"), sirka: 480, vyska: 440)
        vykresli(ShrnutiPohled(store: store, projekt: p, oknoId: "t"), sirka: 440, vyska: 360)
    }

    func testKartaInstalaceANastaveni() {
        vykresli(KartaInstalace(store: store), vyska: 220)
        vykresli(NastaveniPohled(store: store), sirka: 480, vyska: 340)
        let aktualizace = Aktualizace()
        aktualizace.pripoj(FalesnyAktualizator())
        vykresli(AktualizaceRadek(aktualizace: aktualizace, info: ["CFBundleShortVersionString": "1.4.0"]),
                 sirka: 460, vyska: 120)
    }

    /// TabView vykreslí jen vybranou záložku, tak každou zvlášť.
    func testVsechnyZalozkyNastaveni() throws {
        for sirka in [480] {
            vykresli(ObecneZalozka(store: store), sirka: CGFloat(sirka), vyska: 340)
            vykresli(SlozkyZalozka(store: store), sirka: CGFloat(sirka), vyska: 340)
            vykresli(OchranaZalozka(store: store), sirka: CGFloat(sirka), vyska: 340)
            vykresli(AIZalozka(store: store), sirka: CGFloat(sirka), vyska: 380)
            vykresli(NotifikaceZalozka(store: store), sirka: CGFloat(sirka), vyska: 340)
        }
    }

    /// Lišta záložek: ikony musí v systému existovat a každá záložka se
    /// musí vykreslit jako vybraná i nevybraná.
    @MainActor
    func testListaZalozekMaIkony() {
        XCTAssertEqual(ZalozkaNastaveni.allCases.count, 6)
        for z in ZalozkaNastaveni.allCases {
            XCTAssertFalse(z.nazev.isEmpty)
            XCTAssertNotNil(NSImage(systemSymbolName: z.ikona, accessibilityDescription: nil),
                            "symbol \(z.ikona) v systému není")
            vykresli(ListaZalozek(vybrana: .constant(z)), sirka: 500, vyska: 60)
        }
    }

    func testZalozkyBezNactenehoStavu() throws {
        // Prázdná mezipaměť = žádný stav; záložky se nesmí rozsypat.
        let bezStavu = StavStore(
            cli: DormantCLI(domov: slozka.path),
            mezipamet: MezipametStavu(soubor: slozka.appendingPathComponent("nic.json")),
            pamet: PametVPameti())
        XCTAssertNil(bezStavu.stav)
        vykresli(ObecneZalozka(store: bezStavu), sirka: 480, vyska: 340)
        vykresli(SlozkyZalozka(store: bezStavu), sirka: 480, vyska: 340)
        vykresli(OchranaZalozka(store: bezStavu), sirka: 480, vyska: 340)
        vykresli(AIZalozka(store: bezStavu), sirka: 480, vyska: 380)
    }

    /// Záložka AI musí být čitelná, než se stav Ollamy zjistí.
    @MainActor
    func testZalozkaAIBezStavuOllamy() {
        XCTAssertNil(store.ollama)
        vykresli(AIZalozka(store: store), sirka: 500, vyska: 380)
    }

    @MainActor
    func testUvodAHlaseniSeVykresli() {
        vykresli(UvodniPohled(store: store, oknoId: "t"), sirka: 440, vyska: 320)
        vykresli(UvodniPohled(store: store, oknoId: "t", githubHotovy: true), sirka: 440, vyska: 320)
        // Hlášení ještě nenačtené i načtené.
        vykresli(HlaseniPohled(store: store, oknoId: "t"), sirka: 520, vyska: 400)
        store.prectiHlaseni()
        vykresli(HlaseniPohled(store: store, oknoId: "t"), sirka: 520, vyska: 400)
    }

    /// Výsledek „Zkontrolovat teď“ musí být v menu vidět: text se kreslí
    /// v plné výšce, ne v posuvné oblasti (ta uvnitř menu žádnou výšku
    /// nedostane a rámeček zůstane prázdný).
    @MainActor
    func testVysledekKontrolyRosteSTextem() {
        func vyska(_ vypis: String) -> CGFloat {
            let h = NSHostingView(
                rootView: VysledekKontroly(vypis: vypis, skryt: {}, celeHlaseni: {})
                    .frame(width: 336))
            h.layoutSubtreeIfNeeded()
            return h.fittingSize.height
        }
        let jeden = vyska("dormant auto — 12. 11. 2026 (jen přehled, nic se neměnilo)")
        let sest = vyska((1...6).map { "řádek \($0)" }.joined(separator: "\n"))
        XCTAssertGreaterThan(jeden, 30, "rámeček je prázdný, text se nevykreslil")
        XCTAssertGreaterThan(sest, jeden + 40, "rámeček neroste s textem")

        // Prázdný výpis má říct, že není co hlásit, a menu se s výsledkem vykreslí.
        vykresli(VysledekKontroly(vypis: "", skryt: {}, celeHlaseni: {}),
                 sirka: 336, vyska: 80)
        vykresli(MenuPohled(store: store, vypisKontroly: "dormant auto — test\nUspal bych: a"),
                 sirka: 380, vyska: 700)
    }

    /// Patička se musí vejít do menu širokého 360 px (12 px odsazení
    /// z každé strany), jinak se popisky tlačítek useknou.
    @MainActor
    func testPatickaSeVejdeDoMenu() {
        let hostitel = NSHostingView(
            rootView: PatickaMenu(store: store, vypisKontroly: .constant(nil)))
        hostitel.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(hostitel.fittingSize.width, 336,
                                 "patička je širší než menu, popisky se useknou")
    }

    /// Okno menu si bere velikost z obsahu. Seznam se v něm kdysi smrskl na jeden řádek.
    @MainActor
    func testSeznamVMenuMaVysku() async throws {
        let projekty = (1...25).map {
            #"{"name":"projekt-s-delsim-nazvem-\#($0)","path":"/p/\#($0)","state":"stale","idleDays":\#(30 + $0),"sleepsInDays":0,"sizeKB":\#($0 * 90000)}"#
        }.joined(separator: ",")
        let soubor = slozka.appendingPathComponent("mnoho.json")
        try "{\"version\":\"1.3.0\",\"projects\":[\(projekty)]}".write(to: soubor, atomically: true, encoding: .utf8)
        // Menu si stav obnoví samo, tak potřebuje příkaz, který vrátí totéž.
        let bin = slozka.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try "#!/bin/bash\n[ \"$1\" = verze ] && { echo dormant 1.3.0; exit; }\ncat '\(soubor.path)'\n"
            .write(to: bin.appendingPathComponent("dormant"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: bin.appendingPathComponent("dormant").path)
        let mnoho = StavStore(cli: DormantCLI(domov: slozka.path), mezipamet: MezipametStavu(soubor: soubor))
        let h = NSHostingView(rootView: MenuPohled(store: mnoho))
        let okno = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 360, height: 100),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        okno.isReleasedWhenClosed = false
        okno.contentView = h
        for _ in 0..<5 {
            h.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertGreaterThan(h.fittingSize.height, MenuPohled.maxVyskaSeznamu, "seznam se v menu smrskl")
        okno.close()
    }

    @MainActor
    func testOknoProjektu() throws {
        vykresli(ProjektyOkno(store: store), sirka: 560, vyska: 640)
        let p = try XCTUnwrap(store.stav?.projects.first)
        XCTAssertTrue(SeznamProjektu.odpovida(p, ""))
        XCTAssertTrue(SeznamProjektu.odpovida(p, String(p.name.prefix(3)).uppercased()))
        XCTAssertFalse(SeznamProjektu.odpovida(p, "zadny-takovy-projekt"))
        XCTAssertTrue(SeznamProjektu.odpovida(Projekt(name: "Účetnictví", path: "/u", state: .aktivni), "ucet"),
                      "hledání nemá záviset na diakritice")
    }

    @MainActor
    func testProuzekAktualizaceSeVejdeDoMenu() {
        for (stara, sestaveni) in [("1.2.0", false), (nil, false), ("10.10.10", true)] {
            let h = NSHostingView(rootView: ProuzekAktualizace(
                stara: stara, nova: "10.10.10", noveSestaveni: sestaveni, pracuje: false, aktualizuj: {}))
            h.layoutSubtreeIfNeeded()
            XCTAssertLessThanOrEqual(h.fittingSize.width, 336, "proužek je širší než menu")
        }
    }

    /// Karta instalace je první, co uživatel uvidí — a je v menu širokém
    /// 360 px. Tlačítka vedle sebe se musí vejít, jinak se popisky useknou.
    @MainActor
    func testKartaInstalaceSeVejdeDoMenu() {
        let hostitel = NSHostingView(
            rootView: TlacitkaInstalace(store: store, rucniPrikaz: "bash install.sh",
                                        nainstaluj: {}))
        hostitel.layoutSubtreeIfNeeded()
        // Karta má vlastní odsazení 10 px z každé strany.
        XCTAssertLessThanOrEqual(hostitel.fittingSize.width, 336 - 20,
                                 "tlačítka karty instalace se do menu nevejdou, popisky se useknou")
    }

    // MARK: - Spouštění po přihlášení (M6)

    /// Každý stav položky při přihlášení se musí vykreslit — i ten, kdy
    /// aplikace běží z dočasné kopie a přepínač je zamčený.
    @MainActor
    func testPrihlaseniVeVsechStavech() {
        let polozka = FalesnePrihlaseni()
        store.prihlaseni = polozka
        let stavy: [StavPrihlaseni] = [.zapnuto, .vypnuto, .cekaNaSouhlas,
                                       .nejde("Systém aplikaci nenašel.")]
        let cesty = ["/Applications/Dormant.app",
                     "/Users/test/Downloads/Dormant.app",
                     "/private/var/folders/ab/AppTranslocation/X/d/Dormant.app"]
        for stav in stavy {
            for cesta in cesty {
                polozka.stavPolozky = stav
                polozka.cesta = cesta
                store.obnovPrihlaseni()
                vykresli(PrihlaseniRadek(store: store), sirka: 480, vyska: 140)
                vykresli(ObecneZalozka(store: store), sirka: 480, vyska: 380)
            }
        }
    }

    // MARK: - Tmavý a světlý režim (scénář 13)

    /// Kouřový test obou režimů: pohledy se vyhodnotí i s tmavým schématem,
    /// takže se pozná chybějící barva nebo pád. Jak to vypadá, musí
    /// posoudit oko — tohle hlídá jen to, že se to vykreslí.
    @MainActor
    func testObaRezimySeVykresli() throws {
        let p = try XCTUnwrap(store.stav?.projects.first)
        store.prihlaseni = FalesnePrihlaseni()
        store.obnovPrihlaseni()
        for schema in [ColorScheme.light, .dark] {
            vykresli(MenuPohled(store: store).environment(\.colorScheme, schema))
            vykresli(RadekProjektu(store: store, projekt: p)
                        .environment(\.colorScheme, schema), vyska: 60)
            vykresli(NastaveniPohled(store: store).environment(\.colorScheme, schema),
                     sirka: 500, vyska: 380)
            vykresli(ObecneZalozka(store: store).environment(\.colorScheme, schema),
                     sirka: 500, vyska: 380)
            vykresli(AIZalozka(store: store).environment(\.colorScheme, schema),
                     sirka: 500, vyska: 380)
            vykresli(PlanUspaniPohled(store: store, projekt: p, oknoId: "t")
                        .environment(\.colorScheme, schema), sirka: 480, vyska: 440)
            vykresli(ProbuzeniPohled(store: store, projekt: p, oknoId: "t")
                        .environment(\.colorScheme, schema), sirka: 480, vyska: 440)
            vykresli(UvodniPohled(store: store, oknoId: "t")
                        .environment(\.colorScheme, schema), sirka: 440, vyska: 320)
            vykresli(UvodniPohled(store: store, oknoId: "t", predchoziVerze: true, githubHotovy: true)
                        .environment(\.colorScheme, schema), sirka: 440, vyska: 440)
            vykresli(StaraAplikaceProuzek(aplikace: URL(fileURLWithPath: "/nic"), odstraneno: {})
                        .environment(\.colorScheme, schema), vyska: 80)
            vykresli(HlaseniPohled(store: store, oknoId: "t")
                        .environment(\.colorScheme, schema), sirka: 520, vyska: 400)
            vykresli(KartaInstalace(store: store).environment(\.colorScheme, schema), vyska: 220)
        }
    }

    // MARK: - Markdown shrnutí

    func testMarkdownShrnutiSeVykresli() throws {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "shrnuti", withExtension: "md"))
        let text = try String(contentsOf: u, encoding: .utf8)
        vykresli(MarkdownText(text: text), sirka: 440)
        vykresli(MarkdownText(text: ""), sirka: 440, vyska: 40)
        vykresli(MarkdownText(text: "# Nadpis\n## Druhý\n- odrážka\n* druhá\n**tučně** a _kurzíva_"),
                 sirka: 440)
    }
}
