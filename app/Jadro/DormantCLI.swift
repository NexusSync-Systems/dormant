import Foundation

// Spouštění příkazu `dormant`. Aplikace nesmí sama sahat na soubory projektů,
// volat git ani znovu implementovat pravidla — všechno jde přes tyhle funkce.
//
// Pravidla ze zadání (4.2):
//  * vždy `Process` s polem argumentů, nikdy shell řetězec,
//  * stdin je /dev/null (žádné interaktivní dotazy),
//  * stdout a stderr se čtou zvlášť,
//  * každý příkaz má svůj časový limit,
//  * měnící příkazy jdou přes jednu sériovou frontu.

/// Odkud se vzal příkaz `dormant`.
enum ZdrojCLI: Equatable {
    case lokalniBin     // ~/.local/bin/dormant
    case cestaShellu    // PATH přihlašovacího shellu
    case pribaleny      // kopie v Resources aplikace
}

struct UmisteniCLI: Equatable {
    let cesta: String
    let zdroj: ZdrojCLI
}

struct VysledekPrikazu: Equatable {
    let kod: Int32
    let vystup: String
    let chyby: String
}

enum ChybaCLI: Error, LocalizedError, Equatable {
    case nenalezen
    case automatBezi
    case casovyLimit(prikaz: String, limit: TimeInterval)
    case nenulovyKod(prikaz: String, kod: Int32, chyby: String)
    case neplatnyJSON(String)

    var errorDescription: String? {
        switch self {
        case .nenalezen:
            return String(localized: "Příkaz dormant se nenašel.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .automatBezi:
            return String(localized: "Automatická kontrola běží moc dlouho. Zkus to za chvíli.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .casovyLimit(let p, let l):
            return String(localized: "Příkaz „dormant \(p)“ nestihl odpovědět do \(Int(l)) s.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .nenulovyKod(let p, let kod, let chyby):
            let text = chyby.trimmingCharacters(in: .whitespacesAndNewlines)
            return String(localized: "Příkaz „dormant \(p)“ skončil s kódem \(kod).", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
                + (text.isEmpty ? "" : "\n\(text)")
        case .neplatnyJSON(let detail):
            return String(localized: "Stav se nepodařilo přečíst: \(detail)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }
}

/// Limity z tabulky 4.3.
enum Limit {
    static let stavRychly: TimeInterval = 30
    static let stavPlny: TimeInterval = 300
    static let zkouskaUspani: TimeInterval = 120
    static let uspaniSPushem: TimeInterval = 1800
    static let uspani: TimeInterval = 600
    static let probuzeni: TimeInterval = 900
    static let ochrana: TimeInterval = 10
    static let kontrola: TimeInterval = 600
    static let shrnuti: TimeInterval = 360   // AI_TIMEOUT 300 s + rezerva
    static let verze: TimeInterval = 5
    static let instalace: TimeInterval = 120
    /// `dormant modely` se Ollamy ptá s dvousekundovým limitem (5.5),
    /// tady je jen rezerva na rozběh příkazu.
    static let modely: TimeInterval = 15
    static let ucty: TimeInterval = 120
    static let pristup: TimeInterval = 90
    static let repozitare: TimeInterval = 120
    static let naklonovani: TimeInterval = 1800
    /// Jak dlouho měnící akce čeká, než se automat (~/.dormant/.zamek) uvolní.
    static let cekaniNaZamek: TimeInterval = 600
}

/// Fronta, která nechá měnící příkazy běžet jeden po druhém.
actor SerialovaFronta {
    private var posledni: Task<Void, Never>?

    func proved<T>(_ prace: @escaping @Sendable () async throws -> T) async throws -> T {
        let predchozi = posledni
        let uloha = Task<T, Error> {
            await predchozi?.value
            return try await prace()
        }
        posledni = Task { _ = try? await uloha.value }
        return try await uloha.value
    }
}

final class DormantCLI {
    let domov: String
    private let balicek: Bundle
    private let fronta = SerialovaFronta()
    private var mezipametUmisteni: UmisteniCLI?
    private let zamek = NSLock()

    /// `domov` se dá přepsat, aby šly testy spustit v dočasném HOME (9.2).
    init(domov: String = DormantCLI.vychoziDomov(), balicek: Bundle = .main) {
        self.domov = domov
        self.balicek = balicek
    }

    /// Domovská složka. `NSHomeDirectory()` u aplikace v balíčku bere domov
    /// z účtu a `HOME` z prostředí ignoruje — zadání ale vyžaduje, aby šel
    /// `HOME` pro zkoušení přepsat (4.2, 9.2), tak se čte nejdřív z prostředí.
    static func vychoziDomov(
        _ prostredi: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        if let domov = prostredi["HOME"], !domov.isEmpty, domov.hasPrefix("/") {
            return domov
        }
        return NSHomeDirectory()
    }

    var dormantHome: String {
        let p = ProcessInfo.processInfo.environment
        if let vlastni = p["DORMANT_HOME"] ?? p["SPANEK_HOME"] { return vlastni }
        // Dokud příkaz data z verze 1.1 nepřevede, jsou (i se zámkem) ve staré složce.
        let nova = domov + "/.dormant", stara = domov + "/.spanek"
        let fm = FileManager.default
        return !fm.fileExists(atPath: nova) && fm.fileExists(atPath: stara) ? stara : nova
    }

    /// Běží právě automat? Pak měnící akce čekají (4.2).
    var automatBezi: Bool {
        FileManager.default.fileExists(atPath: dormantHome + "/.zamek")
    }

    // MARK: - Nalezení příkazu (4.1)

    var pribalenyPrikaz: String? {
        balicek.url(forResource: "dormant", withExtension: nil)?.path
    }

    /// Nainstalovaný příkaz je jiné sestavení než přibalený, i když má stejné číslo
    /// verze (vývojové sestavení). Pak nemusí umět, co aplikace volá (`uspi --json`).
    var prikazSeLisiOdPribaleneho: Bool {
        guard let m = umisteni(), m.zdroj != .pribaleny, let p = pribalenyPrikaz else { return false }
        let cesta = (m.cesta as NSString).resolvingSymlinksInPath
        return !FileManager.default.contentsEqual(atPath: cesta, andPath: p)
    }

    var pribalenyInstalator: String? {
        balicek.url(forResource: "install.sh", withExtension: nil)?.path
    }

    /// Najde `dormant`: nejdřív výchozí instalace, pak PATH přihlašovacího
    /// shellu, nakonec přibalená kopie.
    func umisteni(znovu: Bool = false) -> UmisteniCLI? {
        zamek.lock()
        if !znovu, let m = mezipametUmisteni { zamek.unlock(); return m }
        zamek.unlock()

        var nalezene: UmisteniCLI?
        let lokalni = domov + "/.local/bin/dormant"
        if FileManager.default.isExecutableFile(atPath: lokalni) {
            nalezene = UmisteniCLI(cesta: lokalni, zdroj: .lokalniBin)
        } else if let zShellu = vPathuShellu(),
                  FileManager.default.isExecutableFile(atPath: zShellu) {
            nalezene = UmisteniCLI(cesta: zShellu, zdroj: .cestaShellu)
        } else if let p = pribalenyPrikaz,
                  FileManager.default.isExecutableFile(atPath: p) {
            nalezene = UmisteniCLI(cesta: p, zdroj: .pribaleny)
        }

        zamek.lock(); mezipametUmisteni = nalezene; zamek.unlock()
        return nalezene
    }

    private func vPathuShellu() -> String? {
        let v = try? Self.spustSync(
            cesta: "/bin/zsh", argumenty: ["-lc", "command -v dormant"],
            limit: Limit.verze, domov: domov)
        guard let v, v.kod == 0 else { return nil }
        let cesta = v.vystup.trimmingCharacters(in: .whitespacesAndNewlines)
        return cesta.isEmpty ? nil : cesta
    }

    // MARK: - Čtecí příkazy (mohou běžet souběžně)

    /// `dormant stav --json [--rychle]`. Vrací i původní JSON, aby šel uložit
    /// do mezipaměti a při příštím startu zobrazit okamžitě.
    func stav(rychle: Bool) async throws -> (stav: Stav, json: Data) {
        var argumenty = ["stav", "--json"]
        if rychle { argumenty.append("--rychle") }
        let v = try await spust(argumenty, limit: rychle ? Limit.stavRychly : Limit.stavPlny)
        guard v.kod == 0 else {
            throw ChybaCLI.nenulovyKod(prikaz: argumenty.joined(separator: " "),
                                       kod: v.kod, chyby: v.chyby)
        }
        let data = Data(v.vystup.utf8)
        do {
            return (try Stav.zJSON(data), data)
        } catch {
            throw ChybaCLI.neplatnyJSON(error.localizedDescription)
        }
    }

    /// `dormant verze` → „1.1.0“.
    func verze() async -> String? {
        guard let v = try? await spust(["verze"], limit: Limit.verze), v.kod == 0 else { return nil }
        return Verze.zVypisu(v.vystup)
    }

    /// Verze přibalené kopie, pro proužek „Aktualizovat příkaz“ (8).
    func verzePribaleneho() async -> String? {
        guard let p = pribalenyPrikaz else { return nil }
        guard let v = try? await Self.spustNaPozadi(
            cesta: p, argumenty: ["verze"], limit: Limit.verze, domov: domov),
              v.kod == 0 else { return nil }
        return Verze.zVypisu(v.vystup)
    }

    /// `dormant modely` — stav Ollamy a dostupné modely (5.5).
    /// Když Ollama neběží, vrátí se `bezi: false` s popisem, ne chyba.
    func ollama() async throws -> StavOllamy {
        let v = try await spust(["modely"], limit: Limit.modely)
        guard v.kod == 0 else {
            throw ChybaCLI.nenulovyKod(prikaz: "modely", kod: v.kod,
                                       chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
        }
        do {
            return try StavOllamy.zJSON(Data(v.vystup.utf8))
        } catch {
            throw ChybaCLI.neplatnyJSON(error.localizedDescription)
        }
    }

    /// `dormant ucty --json` — připojené účty a jejich stav podle GitHubu.
    func ucty() async throws -> VypisUctu { try await jsonPrikaz(["ucty", "--json"], Limit.ucty) }

    /// `dormant pristup --json` — fungují repozitáře i bez připojeného účtu?
    func pristupBezUctu() async throws -> PristupBezUctu {
        try await jsonPrikaz(["pristup", "--json"], Limit.pristup)
    }

    private func jsonPrikaz<T: Decodable>(_ argumenty: [String], _ limit: TimeInterval) async throws -> T {
        let v = try await spust(argumenty, limit: limit)
        guard v.kod == 0 else {
            throw ChybaCLI.nenulovyKod(prikaz: argumenty.joined(separator: " "), kod: v.kod, chyby: v.chyby)
        }
        do { return try JSONDecoder().decode(T.self, from: Data(v.vystup.utf8)) }
        catch { throw ChybaCLI.neplatnyJSON(error.localizedDescription) }
    }

    /// Shrnutí uspaného projektu se čte ze souboru, který po probuzení zmizí (5.4).
    func shrnutiZeSouboru(_ cesta: String?) -> String? {
        guard let cesta, !cesta.isEmpty,
              let text = try? String(contentsOfFile: cesta, encoding: .utf8) else { return nil }
        return text
    }

    // MARK: - Příkazy přes sériovou frontu

    /// `dormant auto` bez `--apply` — jen přehled, nic nemění.
    func kontrolaTed() async throws -> String {
        try await vFronte { [self] in
            let v = try await spust(["auto"], limit: Limit.kontrola)
            return v.vystup + (v.chyby.isEmpty ? "" : "\n" + v.chyby)
        }
    }

    // MARK: - Měnící příkazy (4.2 — jeden po druhém, až po uvolnění zámku)

    /// `dormant uspi <cesta> --zkouska --json`. Nic nemění (ani s přepínači řešení
    /// nic nepošle); kód 2 znamená blokováno. Starší `dormant` bez `--json` dostane
    /// textovou zkoušku.
    func zkouskaUspani(_ cesta: String, reseni: ReseniBlokaci? = nil) async throws -> PlanUspani {
        try await vFronte {
            let prepinace = reseni?.prepinace ?? []
            let v = try await self.spust(["uspi", cesta, "--zkouska", "--json"] + prepinace,
                                         limit: Limit.zkouskaUspani)
            if v.kod == 0 || v.kod == 2, let data = v.vystup.data(using: .utf8),
               let plan = try? PlanUspani.zJSON(data, kod: v.kod) {
                return plan
            }
            guard prepinace.isEmpty else {
                throw ChybaCLI.nenulovyKod(prikaz: "uspi --zkouska --json", kod: v.kod,
                                           chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
            }
            let t = try await self.spust(["uspi", cesta, "--zkouska"], limit: Limit.zkouskaUspani)
            return try Self.planNeboChyba(t, prikaz: "uspi --zkouska")
        }
    }

    /// `dormant uspi <cesta> --ano [--pushnout] [--zalozni-vetev]`. Volá se až po
    /// potvrzení v aplikaci; s řešením to **pošle na GitHub**.
    func uspi(_ cesta: String, reseni: ReseniBlokaci? = nil) async throws -> PlanUspani {
        try await vFronte {
            let v = try await self.spust(["uspi", cesta, "--ano"] + (reseni?.prepinace ?? []),
                                         limit: reseni == nil ? Limit.uspani : Limit.uspaniSPushem)
            return try Self.planNeboChyba(v, prikaz: "uspi --ano")
        }
    }

    /// `dormant repozitare --json` — repozitáře připojených účtů a co z nich je na disku.
    func repozitare() async throws -> VypisRepozitaru {
        try await jsonPrikaz(["repozitare", "--json"], Limit.repozitare)
    }

    /// `dormant naklonuj <vlastník/repo> --hostitel H` — stáhne repo do první složky s projekty.
    func naklonuj(_ repo: RepoNaGitHubu) async throws -> String {
        try await jednoduchy(["naklonuj", repo.fullName, "--hostitel", repo.host], limit: Limit.naklonovani)
    }

    /// `dormant zaloz-repo … --zkouska --json`: nic nezaloží, jen řekne, co by vzniklo.
    func zkouskaZalozeni(_ cesta: String, vlastnik: String, nazev: String,
                         soukrome: Bool) async throws -> PlanZalozeni {
        try await vFronte {
            let a = ZalozeniRepa.argumenty(cesta: cesta, vlastnik: vlastnik, nazev: nazev, soukrome: soukrome)
            let v = try await self.spust(a + ["--zkouska", "--json"], limit: Limit.zkouskaUspani)
            if v.kod == 0 || v.kod == 2, let data = v.vystup.data(using: .utf8),
               let plan = try? JSONDecoder().decode(PlanZalozeni.self, from: data) {
                return plan
            }
            throw ChybaCLI.nenulovyKod(prikaz: "zaloz-repo --zkouska", kod: v.kod,
                                       chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
        }
    }

    /// `dormant zaloz-repo … --ano`: **založí repo na GitHubu** a pošle do něj větve.
    func zalozRepo(_ cesta: String, vlastnik: String, nazev: String, soukrome: Bool) async throws -> String {
        try await jednoduchy(ZalozeniRepa.argumenty(cesta: cesta, vlastnik: vlastnik, nazev: nazev,
                                                    soukrome: soukrome) + ["--ano"],
                             limit: Limit.uspaniSPushem)
    }

    /// Rozebraný plán pro kód 0 i 2; kód 1 je chyba.
    private static func planNeboChyba(_ v: VysledekPrikazu, prikaz: String) throws -> PlanUspani {
        switch v.kod {
        case 0, 2:
            return PlanUspani.rozeber(v.vystup, kod: v.kod)
        default:
            throw ChybaCLI.nenulovyKod(prikaz: prikaz, kod: v.kod,
                                       chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
        }
    }

    /// `dormant probud <cesta>`. Shrnutí se čte ze souboru **předem**, protože
    /// po probuzení už cedulka ve složce není (5.4).
    func probud(_ cesta: String, shrnutiPredem: String?) async throws -> VysledekProbuzeni {
        try await vFronte {
            let v = try await self.spust(["probud", cesta], limit: Limit.probuzeni)
            guard v.kod == 0 else {
                throw ChybaCLI.nenulovyKod(prikaz: "probud", kod: v.kod,
                                           chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
            }
            return VysledekProbuzeni.rozeber(v.vystup, shrnutiPredem: shrnutiPredem)
        }
    }

    func chran(_ cesta: String) async throws -> String {
        try await jednoduchy(["chran", cesta], limit: Limit.ochrana)
    }

    func odchran(_ cesta: String) async throws -> String {
        try await jednoduchy(["odchran", cesta], limit: Limit.ochrana)
    }

    /// `dormant shrnuti <cesta>` — AI shrnutí bdělého projektu. Nic nemění,
    /// ale trvá dlouho, tak jde taky přes frontu.
    func shrnuti(_ cesta: String) async throws -> String {
        try await jednoduchy(["shrnuti", cesta], limit: Limit.shrnuti)
    }

    private func jednoduchy(_ argumenty: [String], limit: TimeInterval) async throws -> String {
        try await vFronte {
            let v = try await self.spust(argumenty, limit: limit)
            guard v.kod == 0 else {
                throw ChybaCLI.nenulovyKod(prikaz: argumenty.joined(separator: " "),
                                           kod: v.kod,
                                           chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
            }
            return v.vystup
        }
    }

    /// Instalace nebo aktualizace příkazu přibaleným `install.sh` (4.1).
    /// Plánovač se znovu nenastavuje, pokud už existuje.
    func nainstalujPrikaz() async throws -> String {
        guard let instalator = pribalenyInstalator else { throw ChybaCLI.nenalezen }
        var argumenty = [instalator]
        if planovacExistuje { argumenty.append("--bez-planovace") }
        let v = try await Self.spustNaPozadi(cesta: "/bin/bash", argumenty: argumenty,
                                             limit: Limit.instalace, domov: domov)
        guard v.kod == 0 else {
            throw ChybaCLI.nenulovyKod(prikaz: "install.sh", kod: v.kod,
                                       chyby: v.chyby.isEmpty ? v.vystup : v.chyby)
        }
        _ = umisteni(znovu: true)
        return v.vystup
    }

    /// Nainstalovaná je jen verze 1.1 (`spanek`) a aplikace zatím jede na
    /// přibalené kopii. Instalátor ji nahradí i s plánovačem.
    var jeJenStaraInstalace: Bool {
        umisteni()?.zdroj == .pribaleny
            && FileManager.default.isExecutableFile(atPath: domov + "/.local/bin/spanek")
    }

    /// Aplikace z DMG jede na přibalené kopii a denní kontrola nikde neběží.
    var chybiInstalace: Bool {
        umisteni()?.zdroj == .pribaleny && !jeJenStaraInstalace && !planovacExistuje
    }

    var planovacExistuje: Bool {
        FileManager.default.fileExists(
            atPath: domov + "/Library/LaunchAgents/eu.nexusstack.dormant.plist")
    }

    /// Obálka pro měnící akce: jedna po druhé a až když neběží automat.
    private func vFronte<T>(_ prace: @escaping @Sendable () async throws -> T) async throws -> T {
        try await fronta.proved { [self] in
            try await pockejNaZamek()
            return try await prace()
        }
    }

    /// Dokud existuje ~/.dormant/.zamek, běží automat a měnící akce čeká (4.2).
    func pockejNaZamek(limit: TimeInterval = Limit.cekaniNaZamek) async throws {
        guard automatBezi else { return }
        let konec = Date().addingTimeInterval(limit)
        while automatBezi {
            if Date() >= konec { throw ChybaCLI.automatBezi }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    // MARK: - Spouštění

    func spust(_ argumenty: [String], limit: TimeInterval) async throws -> VysledekPrikazu {
        guard let u = umisteni() else { throw ChybaCLI.nenalezen }
        return try await Self.spustNaPozadi(
            cesta: u.cesta, argumenty: argumenty, limit: limit, domov: domov)
    }

    static func spustNaPozadi(cesta: String, argumenty: [String],
                              limit: TimeInterval, domov: String) async throws -> VysledekPrikazu {
        try await withCheckedThrowingContinuation { pokracovani in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let v = try spustSync(cesta: cesta, argumenty: argumenty,
                                          limit: limit, domov: domov)
                    pokracovani.resume(returning: v)
                } catch {
                    pokracovani.resume(throwing: error)
                }
            }
        }
    }

    /// Prostředí podle 4.2. `DORMANT_LANG` drží hlášky příkazu ve stejném
    /// jazyce, jakým mluví aplikace (docs/EN-SPEC.md).
    static func prostredi(domov: String, jazyk: Jazyk = Lokalizace.jazyk) -> [String: String] {
        var p = [
            "HOME": domov,
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "cs_CZ.UTF-8",
            "DORMANT_LANG": jazyk.rawValue,
        ]
        // Vlastní umístění dat předáme dál (SPANEK_HOME je název z verze 1.1).
        for klic in ["DORMANT_HOME", "SPANEK_HOME"] {
            if let hodnota = ProcessInfo.processInfo.environment[klic] { p[klic] = hodnota }
        }
        #if DEBUG
        for klic in ["DORMANT_TEST", "DORMANT_TEST_TOKEN_FILE"] {
            if let hodnota = ProcessInfo.processInfo.environment[klic] { p[klic] = hodnota }
        }
        #endif
        return p
    }

    static func spustSync(cesta: String, argumenty: [String],
                          limit: TimeInterval, domov: String) throws -> VysledekPrikazu {
        let proces = Process()
        proces.executableURL = URL(fileURLWithPath: cesta)
        proces.arguments = argumenty
        proces.environment = prostredi(domov: domov)
        proces.standardInput = FileHandle(forReadingAtPath: "/dev/null")

        let rouraVystup = Pipe()
        let rouraChyby = Pipe()
        proces.standardOutput = rouraVystup
        proces.standardError = rouraChyby

        // Obě roury čteme zvlášť a do konce, jinak se proces zasekne na plném bufferu.
        var vystup = Data()
        var chyby = Data()
        let zamek = NSLock()
        let skupina = DispatchGroup()
        for (roura, jeVystup) in [(rouraVystup, true), (rouraChyby, false)] {
            skupina.enter()
            DispatchQueue.global(qos: .utility).async {
                let d = roura.fileHandleForReading.readDataToEndOfFile()
                zamek.lock()
                if jeVystup { vystup = d } else { chyby = d }
                zamek.unlock()
                skupina.leave()
            }
        }

        let dobehl = DispatchSemaphore(value: 0)
        proces.terminationHandler = { _ in dobehl.signal() }
        try proces.run()

        var vyprselo = false
        if dobehl.wait(timeout: .now() + limit) == .timedOut {
            vyprselo = true
            proces.terminate()
            if dobehl.wait(timeout: .now() + 5) == .timedOut, proces.isRunning {
                kill(proces.processIdentifier, SIGKILL)
                _ = dobehl.wait(timeout: .now() + 5)
            }
        }
        skupina.wait()

        if vyprselo {
            throw ChybaCLI.casovyLimit(prikaz: argumenty.joined(separator: " "), limit: limit)
        }
        zamek.lock(); defer { zamek.unlock() }
        return VysledekPrikazu(
            kod: proces.terminationStatus,
            vystup: text(vystup),
            chyby: text(chyby))
    }
}

/// Výstup příkazu jako text; neplatné UTF-8 se nahradí, nic se nezahodí.
private func text(_ data: Data) -> String {
    String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
}

/// Porovnávání verzí typu „1.1.0“.
struct Verze: Comparable, Equatable, CustomStringConvertible {
    let casti: [Int]

    init(_ text: String) {
        casti = text.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    /// Z výpisu `dormant verze`, tedy „dormant 1.1.0“.
    static func zVypisu(_ vypis: String) -> String? {
        let slova = vypis.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "\n" })
        guard let posledni = slova.last(where: { $0.first?.isNumber == true }) else { return nil }
        return String(posledni)
    }

    var description: String { casti.map(String.init).joined(separator: ".") }

    static func < (a: Verze, b: Verze) -> Bool {
        let n = max(a.casti.count, b.casti.count)
        for i in 0..<n {
            let x = i < a.casti.count ? a.casti[i] : 0
            let y = i < b.casti.count ? b.casti[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}
