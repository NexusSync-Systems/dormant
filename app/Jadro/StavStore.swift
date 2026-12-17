import Foundation
import Observation

// Jediný zdroj pravdy pro UI. Drží poslední známý stav, umí ho obnovit
// rychle (při otevření menu) i plně (velikosti, na pozadí) a při chybě
// si poslední data nechá (8).

@Observable
final class StavStore {
    private(set) var stav: Stav?
    private(set) var nacita = false
    private(set) var chyba: String?
    private(set) var podrobnostiChyby: String?
    private(set) var chybiPrikaz = false
    private(set) var verzePrikazu: String?
    private(set) var verzePribaleneho: String?
    private(set) var zStarychDat = false

    /// Co se právě s kterým projektem děje — řádek pak ukazuje průběh
    /// a jeho tlačítka jsou neaktivní (5.2). Klíčem je cesta projektu.
    private(set) var akceProjektu: [String: String] = [:]
    /// Akce, která nepatří jednomu projektu (kontrola, instalace příkazu).
    private(set) var globalniAkce: String?
    /// Chyba poslední akce, která nemá vlastní okno (chránit, instalace).
    private(set) var chybaAkce: String?

    var probihaAkce: Bool { globalniAkce != nil || !akceProjektu.isEmpty }

    func prubeh(_ p: Projekt) -> String? { akceProjektu[p.path] }

    @MainActor func nahlasChybu(_ chyba: Error) { chybaAkce = StavStore.popisChyby(chyba) }
    @MainActor func smazChybuAkce() { chybaAkce = nil }

    /// Zdroj posledního stavu — mezipaměť na disku, ne skutečný běh.
    private(set) var stavZMezipameti = false

    /// Stav Ollamy a dostupné modely (záložka AI).
    private(set) var ollama: StavOllamy?
    private(set) var ollamaZjistuji = false

    /// Poslední hlášení automatu (`~/.dormant/posledni-auto.txt`).
    private(set) var hlaseni: HlaseniAutomatu?
    /// Posílá aplikace notifikace sama? Zapne se po souhlasu v úvodu (6).
    private(set) var oznamovaniZapnuto = false

    /// Spouštění po přihlášení podle systému (scénář 11).
    private(set) var stavPrihlaseni: StavPrihlaseni = .vypnuto

    @ObservationIgnored let cli: DormantCLI
    @ObservationIgnored let config: SpravceConfigu
    /// Připojené GitHub účty.
    @ObservationIgnored let ucty: SpravceUctu
    /// Sekce „Na GitHubu“: repozitáře, které nejsou na disku.
    @ObservationIgnored let github: RepozitareNaGitHubu
    /// Aktualizace aplikace; Sparkle připojuje aplikace (`SparkleAktualizator`).
    @ObservationIgnored let aktualizace = Aktualizace()
    @ObservationIgnored private let mezipamet: MezipametStavu
    @ObservationIgnored private let pamet: PametOznameni
    @ObservationIgnored private let planovac: PlanovacOznameni
    @ObservationIgnored private var predchoziHlaseni: HlaseniAutomatu?
    @ObservationIgnored private var sledovac: Sledovac?

    /// Doručovatel notifikací; nastavuje ho aplikace.
    @ObservationIgnored weak var dorucovatel: DorucovatelOznameni?

    /// Položka při přihlášení; nastavuje ji aplikace (`SMAppService`).
    @ObservationIgnored var prihlaseni: PrihlasovaciPolozka?

    init(cli: DormantCLI = DormantCLI(), mezipamet: MezipametStavu? = nil,
         pamet: PametOznameni = PametVUserDefaults(),
         tokeny: UlozisteTokenu = VychoziTokeny.uloziste()) {
        self.cli = cli
        self.ucty = SpravceUctu(cli: cli, tokeny: tokeny)
        self.github = RepozitareNaGitHubu(nacti: { try await cli.repozitare() },
                                          naklonuj: { try await cli.naklonuj($0) })
        self.pamet = pamet
        self.config = SpravceConfigu(cli: cli)
        self.planovac = PlanovacOznameni(pamet: pamet)
        // Mezipaměť patří k domovu, se kterým se pracuje — při zkoušení
        // v dočasném HOME se tak nemíchá se skutečnými daty.
        let mezipamet = mezipamet ?? MezipametStavu(domov: cli.domov)
        self.mezipamet = mezipamet
        if let ulozeny = mezipamet.nacti() {
            stav = ulozeny
            stavZMezipameti = true
        }
        ucty.priOdhlaseni = { [weak self] ucet in
            guard let self, self.oznamovaniZapnuto else { return }
            self.dorucovatel?.doruc(.ucetOdhlasen(ucet))
        }
        github.poStazeni = { [weak self] in await self?.obnovRychle() }
    }

    var automatBezi: Bool { cli.automatBezi }

    /// Je nainstalovaný příkaz starší než přibalená kopie? (8)
    var jeKAktualizaci: Bool {
        if cli.jeJenStaraInstalace { return true }
        guard let a = verzePrikazu, let b = verzePribaleneho else { return false }
        return Verze(a) < Verze(b) || (Verze(a) == Verze(b) && prikazSeLisi)
    }

    /// Stejná verze, ale jiné sestavení — zjišťuje se spolu s verzemi.
    private(set) var prikazSeLisi = false

    /// Aktualizace jen kvůli novému sestavení stejné verze.
    var jeNoveSestaveni: Bool {
        guard let a = verzePrikazu, let b = verzePribaleneho else { return false }
        return Verze(a) == Verze(b) && prikazSeLisi
    }

    // MARK: - Obnovování (7)

    /// Při otevření menu: rychlý stav bez velikostí.
    @MainActor
    func obnovRychle() async { await obnov(rychle: true) }

    /// Na pozadí každých 6 hodin: plný stav s velikostmi.
    @MainActor
    func obnovPlny() async { await obnov(rychle: false) }

    @MainActor
    private func obnov(rychle: Bool) async {
        if nacita { return }
        nacita = true
        defer { nacita = false }

        guard cli.umisteni(znovu: chybiPrikaz) != nil else {
            chybiPrikaz = true
            return
        }
        chybiPrikaz = false

        do {
            let vysledek = try await cli.stav(rychle: rychle)
            stav = vysledek.stav
            stavZMezipameti = false
            chyba = nil
            podrobnostiChyby = nil
            mezipamet.uloz(vysledek.json)
            poslatZaStav(vysledek.stav)
        } catch {
            // Poslední data si necháme, jen řekneme, že jsou stará.
            chyba = String(localized: "Stav se nepodařilo načíst", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            podrobnostiChyby = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            zStarychDat = stav != nil
        }
        await zjistiVerze()
    }

    @MainActor
    private func zjistiVerze() async {
        if verzePrikazu == nil { verzePrikazu = await cli.verze() }
        if verzePribaleneho == nil { verzePribaleneho = await cli.verzePribaleneho() }
        let c = cli
        prikazSeLisi = await Task.detached { c.prikazSeLisiOdPribaleneho }.value
    }

    /// Znovu se podívat, jestli už příkaz existuje (po instalaci v Terminálu).
    @MainActor
    func hledejPrikazZnovu() async {
        chybiPrikaz = cli.umisteni(znovu: true) == nil
        verzePrikazu = nil
        if !chybiPrikaz { await obnovRychle() }
    }

    /// `dormant auto` bez `--apply` — jen přehled, projekty se nemění.
    @MainActor
    func kontrolaTed() async -> String {
        globalniAkce = "Kontroluji…"
        defer { globalniAkce = nil }
        do {
            let vypis = try await cli.kontrolaTed()
            await obnovRychle()
            return vypis
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Notifikace a sledování (M3)

    /// Zapne nebo vypne notifikace z aplikace. Když je zapne, přepíše
    /// `NOTIFY=0`, aby nepřicházely dvakrát (6).
    @MainActor
    func nastavOznamovani(_ zapnout: Bool) async throws {
        try await config.nastav("NOTIFY", .cislo(zapnout ? 0 : 1))
        oznamovaniZapnuto = zapnout
    }

    /// Nastaví jen vnitřní přepínač (po startu podle uložené volby).
    @MainActor
    func obnovOznamovani(_ zapnuto: Bool) { oznamovaniZapnuto = zapnuto }

    // MARK: - AI (M5)

    /// Zjistí, jestli Ollama běží, a jaké má modely.
    @MainActor
    func zjistiOllamu() async {
        guard !ollamaZjistuji else { return }
        ollamaZjistuji = true
        defer { ollamaZjistuji = false }
        do {
            ollama = try await cli.ollama()
        } catch {
            // I neúspěch příkazu znamená pro uživatele „neběží“.
            ollama = StavOllamy(url: stav?.settings.ollamaUrl ?? "", bezi: false,
                                modely: [], chyba: StavStore.popisChyby(error))
        }
    }

    // MARK: - Spouštění po přihlášení (M6)

    /// Co o položce při přihlášení říká systém. Zjišťuje se až na vyžádání
    /// (otevřením Nastavení), aplikace se systému při startu neptá.
    @MainActor
    func obnovPrihlaseni() {
        guard let prihlaseni else {
            stavPrihlaseni = .nejde(String(localized: "Spouštění po přihlášení tahle sestava neumí.", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
            return
        }
        stavPrihlaseni = prihlaseni.stav()
    }

    /// Zapne nebo vypne spouštění po přihlášení. Stav si pak vždy vezme
    /// od systému — ne z toho, co jsme chtěli nastavit.
    @MainActor
    func nastavPrihlaseni(_ zapnout: Bool) throws {
        guard let prihlaseni else {
            throw NSError(domain: "dormant", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Spouštění po přihlášení tahle sestava neumí.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
            ])
        }
        defer { obnovPrihlaseni() }
        if zapnout {
            try prihlaseni.zapni()
        } else {
            try prihlaseni.vypni()
        }
    }

    /// Odkud aplikace běží — kvůli varování, že mimo Aplikace to nevydrží.
    var cestaAplikace: String { prihlaseni?.cesta ?? "" }

    // MARK: - Nastavení (M4)

    /// Zapíše klíč do configu a pak znovu načte stav, aby se hodnoty
    /// přepočítaly (scénář 9).
    @MainActor
    func nastavConfig(_ klic: String, _ hodnota: ZapisConfigu.Hodnota) async throws {
        globalniAkce = String(localized: "Ukládám nastavení…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        defer { globalniAkce = nil }
        try await config.nastav(klic, hodnota)
        await obnovRychle()
    }

    @MainActor
    func nastavCislo(_ klic: String, _ cislo: Int, rozsah: ClosedRange<Int>) async throws {
        try await nastavConfig(klic, try ZapisConfigu.cislo(cislo, klic: klic, rozsah: rozsah))
    }

    @MainActor
    func nastavPrepinac(_ klic: String, _ zapnuto: Bool) async throws {
        try await nastavConfig(klic, .cislo(zapnuto ? 1 : 0))
    }

    @MainActor
    func nastavSeznam(_ klic: String, _ polozky: [String]) async throws {
        try await nastavConfig(klic, try ZapisConfigu.seznam(polozky, klic: klic))
    }

    private func poslatZaStav(_ stav: Stav) {
        guard oznamovaniZapnuto, let dorucovatel else { return }
        for oznameni in planovac.proStav(stav) { dorucovatel.doruc(oznameni) }
    }

    /// Přečte hlášení automatu. `prvni` = jen si zapamatovat, co v souboru je
    /// (může být včerejší), a nic neposílat.
    @MainActor
    func prectiHlaseni(prvni: Bool = false) {
        let cesta = cli.dormantHome + "/posledni-auto.txt"
        let text = (try? String(contentsOfFile: cesta, encoding: .utf8)) ?? ""
        let nove = HlaseniAutomatu.rozeber(text)
        let predchozi = prvni ? nil : predchoziHlaseni
        hlaseni = nove
        predchoziHlaseni = nove
        guard oznamovaniZapnuto, let dorucovatel else { return }
        for oznameni in planovac.proHlaseni(nove, predchozi: predchozi) {
            dorucovatel.doruc(oznameni)
        }
    }

    /// Sledovat ~/.dormant a po změně obnovit stav (7).
    @MainActor
    func spustSledovani() {
        guard sledovac == nil else { return }
        let novy = Sledovac(slozka: cli.dormantHome) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.prectiHlaseni()
                await self.obnovRychle()
            }
        }
        sledovac = novy
        novy.spust()
    }

    @MainActor
    func zastavSledovani() {
        sledovac?.zastav()
        sledovac = nil
    }

    /// Projekt podle cesty — z notifikace přichází jen cesta.
    func projekt(cesta: String) -> Projekt? {
        stav?.projects.first { $0.path == cesta }
    }

    // MARK: - Měnící akce (M2)

    /// Obalí akci průběhem na řádku projektu a po dokončení obnoví stav.
    @MainActor
    private func sAkci<T>(_ p: Projekt, _ popis: String,
                          obnovit: Bool = true,
                          _ prace: () async throws -> T) async throws -> T {
        akceProjektu[p.path] = popis
        do {
            let vysledek = try await prace()
            akceProjektu[p.path] = nil
            if obnovit { await obnovRychle() }
            return vysledek
        } catch {
            akceProjektu[p.path] = nil
            throw error
        }
    }

    /// Plán uspání (`uspi --zkouska`). Nic nemění, jen se zobrazí.
    @MainActor
    func plan(_ p: Projekt, reseni: ReseniBlokaci? = nil) async throws -> PlanUspani {
        try await sAkci(p, String(localized: "Připravuji plán…", bundle: Lokalizace.balicek, locale: Lokalizace.locale), obnovit: false) {
            try await cli.zkouskaUspani(p.path, reseni: reseni)
        }
    }

    @MainActor
    func zkouskaZalozeni(_ p: Projekt, vlastnik: String, nazev: String, soukrome: Bool) async throws -> PlanZalozeni {
        try await cli.zkouskaZalozeni(p.path, vlastnik: vlastnik, nazev: nazev, soukrome: soukrome)
    }

    /// Založí repo na GitHubu (po potvrzení v okně plánu) a obnoví stav.
    @MainActor
    func zalozRepo(_ p: Projekt, vlastnik: String, nazev: String, soukrome: Bool) async throws -> String {
        try await sAkci(p, String(localized: "Zakládám repo na GitHubu…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) {
            try await cli.zalozRepo(p.path, vlastnik: vlastnik, nazev: nazev, soukrome: soukrome)
        }
    }

    /// Skutečné uspání — volá se až po potvrzení v okně plánu (5.3).
    @MainActor
    func uspi(_ p: Projekt, reseni: ReseniBlokaci? = nil) async throws -> PlanUspani {
        try await sAkci(p, reseni == nil ? String(localized: "Uspávám…", bundle: Lokalizace.balicek, locale: Lokalizace.locale) : String(localized: "Posílám na GitHub a uspávám…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) {
            try await cli.uspi(p.path, reseni: reseni)
        }
    }

    /// Probuzení. Shrnutí se čte ze souboru předem, po probuzení už cedulka
    /// ve složce není (5.4).
    @MainActor
    func probud(_ p: Projekt) async throws -> VysledekProbuzeni {
        let shrnutiPredem = cli.shrnutiZeSouboru(p.summaryPath)
        let popis = p.inQuarantine ? String(localized: "Vracím z karantény…", bundle: Lokalizace.balicek, locale: Lokalizace.locale) : "Stahuji z GitHubu…"
        return try await sAkci(p, popis) {
            try await cli.probud(p.path, shrnutiPredem: shrnutiPredem)
        }
    }

    @MainActor
    func chran(_ p: Projekt) async throws {
        _ = try await sAkci(p, String(localized: "Chráním…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) { try await cli.chran(p.path) }
    }

    @MainActor
    @discardableResult
    func odchran(_ p: Projekt) async throws -> String {
        try await sAkci(p, String(localized: "Ruším ochranu…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) { try await cli.odchran(p.path) }
    }

    /// AI shrnutí bdělého projektu (`dormant shrnuti`).
    @MainActor
    func shrnuti(_ p: Projekt) async throws -> String {
        try await sAkci(p, String(localized: "Píšu shrnutí…", bundle: Lokalizace.balicek, locale: Lokalizace.locale), obnovit: false) { try await cli.shrnuti(p.path) }
    }

    /// Instalace nebo aktualizace příkazu přibaleným install.sh (4.1).
    @MainActor
    func nainstalujPrikaz() async throws -> String {
        globalniAkce = String(localized: "Instaluji příkaz…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        defer { globalniAkce = nil }
        let vypis = try await cli.nainstalujPrikaz()
        chybiPrikaz = cli.umisteni(znovu: true) == nil
        verzePrikazu = nil
        await obnovRychle()
        return vypis
    }

    /// Text chyby pro UI.
    static func popisChyby(_ chyba: Error) -> String {
        (chyba as? LocalizedError)?.errorDescription ?? chyba.localizedDescription
    }
}

/// Poslední stav na disku, aby menu po otevření ukázalo data hned (7).
struct MezipametStavu {
    let soubor: URL

    init(domov: String = DormantCLI.vychoziDomov(), soubor: URL? = nil) {
        if let soubor {
            self.soubor = soubor
        } else {
            let slozka = URL(fileURLWithPath: domov)
                .appendingPathComponent("Library/Application Support/eu.nexusstack.dormant",
                                        isDirectory: true)
            try? FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
            self.soubor = slozka.appendingPathComponent("posledni-stav.json")
        }
    }

    func nacti() -> Stav? {
        guard let data = try? Data(contentsOf: soubor) else { return nil }
        return try? Stav.zJSON(data)
    }

    func uloz(_ json: Data) {
        let docasny = soubor.appendingPathExtension("nove")
        guard (try? json.write(to: docasny)) != nil else { return }
        _ = try? FileManager.default.replaceItemAt(soubor, withItemAt: docasny)
    }
}
