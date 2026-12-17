import Foundation
import Observation

// Sekce „Na GitHubu“ (GITHUB-SPEC 5.5, G5): repozitáře připojených účtů, které nejsou
// na disku, a jejich stažení. Seznam i to, co je na disku, dává `dormant repozitare --json`;
// stahuje `dormant naklonuj`. Načítá se jen na vyžádání a drží se v mezipaměti 1 h.

struct VypisRepozitaru: Decodable, Equatable {
    struct Ucet: Decodable, Equatable {
        var account: String
        var state: String
    }
    var accounts: [Ucet]
    var repos: [RepoNaGitHubu]
}

struct RepoNaGitHubu: Decodable, Equatable, Identifiable {
    var fullName: String
    var host: String
    var owner: String
    var name: String
    var account: String
    var `private`: Bool
    var archived: Bool
    var fork: Bool?
    var pushedAt: String?
    var description: String?
    var webUrl: String?
    var sizeKB: Int?
    var localPath: String?
    var localState: String?

    var id: String { (host + "/" + fullName).lowercased() }
    var naDisku: Bool { localPath != nil }

    var posledniPush: Date? {
        guard let p = pushedAt else { return nil }
        return ISO8601DateFormatter().date(from: p)
    }

    var webovaAdresa: URL? {
        webUrl.flatMap(URL.init(string:)).flatMap { ["https", "http"].contains($0.scheme ?? "") ? $0 : nil }
    }
}

/// Repozitáře jednoho vlastníka (účtu nebo organizace).
struct SkupinaRepozitaru: Equatable, Identifiable {
    var vlastnik: String
    var repa: [RepoNaGitHubu]
    var id: String { vlastnik.lowercased() }
}

extension SkupinaRepozitaru {
    /// Prvních `limit` repozitářů napříč skupinami (prázdné skupiny vypadnou).
    static func omez(_ skupiny: [SkupinaRepozitaru], na limit: Int?) -> [SkupinaRepozitaru] {
        guard var zbyva = limit else { return skupiny }
        var vysledek: [SkupinaRepozitaru] = []
        for s in skupiny where zbyva > 0 {
            let repa = Array(s.repa.prefix(zbyva))
            zbyva -= repa.count
            vysledek.append(SkupinaRepozitaru(vlastnik: s.vlastnik, repa: repa))
        }
        return vysledek
    }
}

extension VypisRepozitaru {
    /// Co ještě není na disku, podle hledání, bez archivovaných (když nejsou zapnuté).
    /// Skupiny podle vlastníka: nejdřív přihlášené účty, pak organizace podle abecedy;
    /// uvnitř podle posledního pushe.
    func keStazeni(filtr: String = "", archivovane: Bool = false) -> [SkupinaRepozitaru] {
        let f = filtr.trimmingCharacters(in: .whitespaces)
        let vybrana = repos.filter { r in
            !r.naDisku && (archivovane || !r.archived)
                && (f.isEmpty || [r.fullName, r.description ?? ""].contains {
                    $0.range(of: f, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                })
        }
        let loginy = Set(accounts.map { ($0.account.split(separator: "/").last.map(String.init) ?? "").lowercased() })
        let podleVlastnika = Dictionary(grouping: vybrana) { $0.owner.lowercased() }
        return podleVlastnika.values.map { repa in
            SkupinaRepozitaru(vlastnik: repa[0].owner,
                              repa: repa.sorted { ($0.pushedAt ?? "") > ($1.pushedAt ?? "") })
        }
        .sorted { a, b in
            let ua = loginy.contains(a.id), ub = loginy.contains(b.id)
            if ua != ub { return ua }
            return a.vlastnik.localizedCaseInsensitiveCompare(b.vlastnik) == .orderedAscending
        }
    }

    /// Účty, u kterých seznam chybí, s lidským důvodem.
    var problemyUctu: [String] {
        accounts.compactMap { u in
            let login = u.account.split(separator: "/").last.map(String.init) ?? u.account
            switch u.state {
            case "ok": return nil
            case "login_required": return String(localized: "\(login): přihlášení vypršelo nebo bylo odvoláno", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case "rate_limited": return String(localized: "\(login): GitHub dočasně omezil dotazy", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case "no_token": return String(localized: "\(login): přihlášení se nepodařilo přečíst z Klíčenky", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            default: return String(localized: "\(login): GitHub není dostupný (síť)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            }
        }
    }
}

@Observable
final class RepozitareNaGitHubu {
    private(set) var vypis: VypisRepozitaru?
    private(set) var nacita = false
    private(set) var chyba: String?
    /// Která repa se právě stahují (klíč `RepoNaGitHubu.id`).
    private(set) var stahuje: Set<String> = []
    /// Chyba posledního stažení podle repa.
    private(set) var chybyStazeni: [String: String] = [:]

    @ObservationIgnored private var nacteno: Date?
    @ObservationIgnored private let nacti: () async throws -> VypisRepozitaru
    @ObservationIgnored private let naklonuj: (RepoNaGitHubu) async throws -> String
    @ObservationIgnored private let ted: () -> Date
    /// Po stažení: obnovit stav projektů, ať se objeví v Aktivních.
    @ObservationIgnored var poStazeni: (() async -> Void)?

    static let platnost: TimeInterval = 3600

    init(nacti: @escaping () async throws -> VypisRepozitaru,
         naklonuj: @escaping (RepoNaGitHubu) async throws -> String,
         ted: @escaping () -> Date = Date.init) {
        self.nacti = nacti
        self.naklonuj = naklonuj
        self.ted = ted
    }

    /// Načte seznam, pokud není v mezipaměti mladší než hodinu (nebo když se vynutí).
    @MainActor
    func obnov(vynutit: Bool = false) async {
        if !vynutit, let n = nacteno, ted().timeIntervalSince(n) < Self.platnost, vypis != nil { return }
        guard !nacita else { return }
        nacita = true
        defer { nacita = false }
        do {
            vypis = try await nacti()
            nacteno = ted()
            chyba = nil
        } catch {
            chyba = StavStore.popisChyby(error)
        }
    }

    @MainActor
    func stahni(_ repo: RepoNaGitHubu) async {
        guard !stahuje.contains(repo.id) else { return }
        stahuje.insert(repo.id)
        chybyStazeni[repo.id] = nil
        defer { stahuje.remove(repo.id) }
        do {
            let vystup = try await naklonuj(repo)
            // V mezipaměti ho rovnou označit jako stažený, ať ze seznamu zmizí.
            if let i = vypis?.repos.firstIndex(where: { $0.id == repo.id }) {
                vypis?.repos[i].localPath = Self.cestaZVystupu(vystup) ?? repo.name
                vypis?.repos[i].localState = "active"
            }
            await poStazeni?()
        } catch {
            chybyStazeni[repo.id] = StavStore.popisChyby(error)
        }
    }

    /// „✅ Staženo: /cesta“ → cesta.
    static func cestaZVystupu(_ vystup: String) -> String? {
        for radek in vystup.split(separator: "\n") {
            if let r = radek.range(of: "Staženo: ") {
                return String(radek[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
