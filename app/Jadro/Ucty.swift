import Foundation
import Observation

// Připojené GitHub účty (docs/GITHUB-SPEC.md, 3 a 5.1). Seznam v ~/.dormant/ucty.tsv
// píše jen aplikace, `dormant` ho čte. Token je v Klíčence a tady se nikdy nedrží.

enum StavUctu: Equatable {
    case overuji, vPoradku, prihlasit, omezeno, offline, bezTokenu
    case neznamy(String)

    init(raw: String) {
        switch raw {
        case "ok": self = .vPoradku
        case "login_required": self = .prihlasit
        case "rate_limited": self = .omezeno
        case "offline": self = .offline
        case "no_token": self = .bezTokenu
        default: self = .neznamy(raw)
        }
    }

    var popis: String {
        switch self {
        case .overuji: return String(localized: "ověřuji…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .vPoradku: return String(localized: "v pořádku", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .prihlasit: return String(localized: "vyžaduje nové přihlášení", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .omezeno: return String(localized: "GitHub dočasně omezil dotazy", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .offline: return String(localized: "nejde ověřit, GitHub neodpovídá", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .bezTokenu: return String(localized: "token v Klíčence nejde přečíst, přihlas se znovu", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .neznamy(let s): return String(localized: "neznámý stav „\(s)“", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }

    var potrebujePrihlaseni: Bool { self == .prihlasit || self == .bezTokenu }
}

struct Ucet: Equatable, Identifiable {
    var hostitel: String
    var login: String
    var jmeno: String?
    var avatar: URL?
    var organizace: [String] = []
    var stav: StavUctu = .overuji
    var proAutomat = true

    /// Stejný tvar používá `dormant` v prirazeni.tsv i název položky v Klíčence.
    var id: String { "\(hostitel)/\(login)" }
}

/// Soubor ucty.tsv: hostitel, login, stav, automat.
struct SeznamUctu {
    let slozka: String

    private var soubor: String { slozka + "/ucty.tsv" }

    static func platny(_ text: String) -> Bool {
        !text.isEmpty && text.range(of: "^[A-Za-z0-9_.:-]+$", options: .regularExpression) != nil
    }

    func nacti() -> [Ucet] {
        radky(soubor).compactMap { r in
            guard r.count >= 2, !r[0].isEmpty, !r[1].isEmpty else { return nil }
            return Ucet(hostitel: r[0], login: r[1],
                        stav: r.count > 2 && r[2] == "login_required" ? .prihlasit : .overuji,
                        proAutomat: !(r.count > 3 && r[3] == "0"))
        }
    }

    func uloz(_ ucty: [Ucet]) throws {
        try zapis(soubor, ucty.map {
            [$0.hostitel, $0.login, $0.stav == .prihlasit ? "login_required" : "ok", $0.proAutomat ? "1" : "0"]
        })
    }

    /// Po odhlášení: zapomenout i přiřazení projektů a organizace účtu (7).
    func zapomen(_ id: String) throws {
        for (nazev, sloupec) in [("prirazeni.tsv", 1), ("organizace.tsv", 0)] {
            let cesta = slozka + "/" + nazev
            let vsechny = radky(cesta)
            let zbyle = vsechny.filter { $0.count <= sloupec || $0[sloupec] != id }
            if zbyle.count != vsechny.count { try zapis(cesta, zbyle) }
        }
    }

    func radky(_ cesta: String) -> [[String]] {
        guard let text = try? String(contentsOfFile: cesta, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map { $0.components(separatedBy: "\t") }
    }

    func zapis(_ cesta: String, _ radky: [[String]]) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: slozka, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let text = radky.map { $0.joined(separator: "\t") + "\n" }.joined()
        try text.write(toFile: cesta, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cesta)
    }
}

/// Výstup `dormant ucty --json`.
struct VypisUctu: Decodable {
    struct Polozka: Decodable {
        let host, login, state: String
        let name, avatarUrl: String?
        let orgs: [String]?
    }
    let accounts: [Polozka]
}

/// Výstup `dormant pristup --json`: kolik zkoušených repozitářů je dostupných bez účtu.
struct PristupBezUctu: Decodable, Equatable {
    let checked, reachable: Int
    var staci: Bool { checked > 0 && checked == reachable }
}

@Observable
final class SpravceUctu {
    private(set) var ucty: [Ucet] = []
    private(set) var zjistuje = false
    private(set) var chyba: String?
    private(set) var bezUctu: PristupBezUctu?

    @ObservationIgnored private let cli: DormantCLI
    @ObservationIgnored private let tokeny: UlozisteTokenu
    /// Účet právě přišel o přihlášení — aplikace pošle jedno upozornění (6).
    @ObservationIgnored var priOdhlaseni: ((Ucet) -> Void)?
    @ObservationIgnored private var zmen = 0

    init(cli: DormantCLI, tokeny: UlozisteTokenu) {
        self.cli = cli
        self.tokeny = tokeny
        ucty = SeznamUctu(slozka: cli.dormantHome).nacti()
    }

    /// Složka se může při převodu z verze 1.1 změnit, proto se čte pokaždé.
    private var seznam: SeznamUctu { SeznamUctu(slozka: cli.dormantHome) }

    /// Zeptá se GitHubu na skutečný stav účtů (`dormant ucty --json`).
    @MainActor
    func obnov() async {
        guard !zjistuje else { return }
        zjistuje = true
        defer { zjistuje = false }
        repeat {
            sluc(seznam.nacti())
            chyba = nil
            guard !ucty.isEmpty else { return }
            let pred = zmen
            do {
                let vypis = try await cli.ucty()
                if pred == zmen { try prijmi(vypis); return }
                // Mezitím se účet přidal nebo odhlásil: odpověď je stará, zeptat se znovu.
            } catch {
                if pred == zmen { chyba = StavStore.popisChyby(error); return }
            }
        } while true
    }

    /// Nový seznam ze souboru, ale s tím, co už o účtech víme.
    private func sluc(_ nove: [Ucet]) {
        ucty = nove.map { n in
            guard var u = ucty.first(where: { $0.id == n.id }) else { return n }
            u.proAutomat = n.proAutomat
            if n.stav == .prihlasit { u.stav = .prihlasit }
            return u
        }
    }

    @MainActor
    private func prijmi(_ vypis: VypisUctu) throws {
        let pred = Dictionary(seznam.nacti().map { ($0.id, $0.stav) }, uniquingKeysWith: { a, _ in a })
        for p in vypis.accounts {
            guard let i = ucty.firstIndex(where: { $0.id == "\(p.host)/\(p.login)" }) else { continue }
            ucty[i].stav = StavUctu(raw: p.state)
            if ucty[i].stav == .vPoradku {
                ucty[i].jmeno = p.name
                ucty[i].avatar = p.avatarUrl.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
                ucty[i].organizace = p.orgs ?? []
            }
        }
        // Do souboru jen jisté změny: výpadek sítě nebo limit o přihlášení nic neříká.
        let zmenene = ucty.filter {
            ($0.stav == .prihlasit && pred[$0.id] != .prihlasit) || ($0.stav == .vPoradku && pred[$0.id] == .prihlasit)
        }
        guard !zmenene.isEmpty else { return }
        var ulozit = seznam.nacti()
        for i in ulozit.indices {
            if let u = zmenene.first(where: { $0.id == ulozit[i].id }) { ulozit[i].stav = u.stav }
        }
        try seznam.uloz(ulozit)
        for u in zmenene where u.stav == .prihlasit { priOdhlaseni?(u) }
    }

    /// Uloží token do Klíčenky a účet do seznamu. Stejný účet jen dostane nový token.
    @MainActor
    func pridej(hostitel: String, login: String, token: String) async throws {
        guard SeznamUctu.platny(hostitel), SeznamUctu.platny(login) else {
            throw ChybaPrihlaseni.github(String(localized: "neplatné jméno účtu", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        var vsechny = seznam.nacti()
        let novy = Ucet(hostitel: hostitel, login: login)
        let puvodni = vsechny.firstIndex { $0.id.lowercased() == novy.id.lowercased() }
        let id = puvodni.map { vsechny[$0].id } ?? novy.id
        try tokeny.uloz(token: token, ucet: id)
        if let puvodni { vsechny[puvodni].stav = .overuji } else { vsechny.append(novy) }
        do {
            try seznam.uloz(vsechny)
        } catch {
            if puvodni == nil { try? tokeny.smaz(ucet: id) }
            throw error
        }
        zmen += 1
        if let i = ucty.firstIndex(where: { $0.id == id }) { ucty[i].stav = .overuji }
        sluc(vsechny)
        await obnov()
    }

    /// Smaže token z Klíčenky a účet ze seznamu. Na GitHubu přístup zůstane, dokud ho
    /// uživatel neodvolá (odvolání přes API by potřebovalo tajemství aplikace).
    @MainActor
    func odhlas(_ ucet: Ucet) throws {
        try tokeny.smaz(ucet: ucet.id)
        try seznam.uloz(seznam.nacti().filter { $0.id != ucet.id })
        zmen += 1
        ucty.removeAll { $0.id == ucet.id }
        try seznam.zapomen(ucet.id)
    }

    @MainActor
    func nastavAutomat(_ ucet: Ucet, _ zapnout: Bool) throws {
        var vsechny = seznam.nacti()
        guard let i = vsechny.firstIndex(where: { $0.id == ucet.id }) else { return }
        vsechny[i].proAutomat = zapnout
        try seznam.uloz(vsechny)
        sluc(vsechny)
    }

    /// Fungují repozitáře i bez účtu? Pro úvodní obrazovku (5.2).
    @MainActor
    func zjistiPristupBezUctu() async {
        bezUctu = try? await cli.pristupBezUctu()
    }
}

/// Průběh jednoho přihlášení pro okno „Přidat účet“.
@Observable
final class PrubehPrihlaseni {
    enum Krok: Equatable {
        case pripravuji
        case cekam(KodZarizeni)
        case ukladam
        case hotovo(String)
        case chyba(String)
    }

    private(set) var krok: Krok = .pripravuji

    @ObservationIgnored private let zpusob: ZpusobPrihlaseni
    @ObservationIgnored private let ucty: SpravceUctu
    @ObservationIgnored private var uloha: Task<Void, Never>?

    init(zpusob: ZpusobPrihlaseni, ucty: SpravceUctu) {
        self.zpusob = zpusob
        self.ucty = ucty
    }

    @MainActor
    func zacni() {
        uloha?.cancel()
        krok = .pripravuji
        uloha = Task { @MainActor in await self.prihlas() }
    }

    /// Zavření okna přihlášení ukončí; pozdější potvrzení na webu už účet nepřidá.
    @MainActor
    func zrus() { uloha?.cancel() }

    @MainActor
    func dokonceno() async { await uloha?.value }

    @MainActor
    private func prihlas() async {
        do {
            let kod = try await zpusob.vyzadejKod()
            try Task.checkCancellation()
            krok = .cekam(kod)
            let token = try await zpusob.pockejNaToken(kod)
            try Task.checkCancellation()
            krok = .ukladam
            let login = try await zpusob.login(token: token)
            try Task.checkCancellation()
            try await ucty.pridej(hostitel: zpusob.hostitel.nazev, login: login, token: token)
            if !Task.isCancelled { krok = .hotovo(login) }
        } catch {
            if !Task.isCancelled { krok = .chyba(StavStore.popisChyby(error)) }
        }
    }
}

#if DEBUG
/// Náhrada Klíčenky pro pískoviště (DORMANT_TEST=1): soubor, který čte i `dormant`.
struct TokenyVSouboru: UlozisteTokenu {
    let soubor: String

    func uloz(token: String, ucet: String) throws {
        try zapis(radky().filter { !$0.hasPrefix(ucet + "\t") } + [ucet + "\t" + token])
    }

    func smaz(ucet: String) throws { try zapis(radky().filter { !$0.hasPrefix(ucet + "\t") }) }

    private func radky() -> [String] {
        ((try? String(contentsOfFile: soubor, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private func zapis(_ r: [String]) throws {
        try r.map { $0 + "\n" }.joined().write(toFile: soubor, atomically: true, encoding: .utf8)
    }
}
#endif

enum VychoziTokeny {
    static func uloziste(balicek: Bundle = .main) -> UlozisteTokenu {
        #if DEBUG
        let p = ProcessInfo.processInfo.environment
        if p["DORMANT_TEST"] == "1", let soubor = p["DORMANT_TEST_TOKEN_FILE"] {
            return TokenyVSouboru(soubor: soubor)
        }
        #endif
        return Klicenka(nastroj: balicek.url(forAuxiliaryExecutable: "dormant-credential")?.path)
    }
}
