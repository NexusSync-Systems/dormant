import Foundation

// `dormant uspi <cesta> --zkouska --json` (GITHUB-SPEC 5.3): plán i blokace s kódy.
// Co se smí, říká návratový kód a `canSleep`; aplikace podle kódů blokací jen
// nabízí akce (pushnout, záložní větev), samotná pravidla jsou v CLI.

struct DataBlokace: Decodable, Equatable {
    var branch: String?
    var commits: Int?
    var tags: [String]?
    var files: [String]?
    var count: Int?
    var file: String?
    var line: Int?
    /// org_restricted / sso_required (GITHUB-SPEC 3.3)
    var org: String?
    var account: String?
    var adminUrl: String?
    var requestUrl: String?
    var url: String?
    var repo: String?
}

struct Blokace: Decodable, Equatable, Identifiable {
    var code: String
    var text: String
    var data: DataBlokace?
    var id: String { code + "|" + text }

    /// Nález v tom, co by odešlo na GitHub. Ten se nikdy nedá obejít (5.3).
    var jeNalez: Bool { ["secret", "secret_file", "large_file"].contains(code) }
}

struct OdeslaniNaGitHub: Decodable, Equatable {
    struct Vetev: Decodable, Equatable, Identifiable {
        var name: String
        var commits: Int
        var subjects: [String]
        var id: String { name }
    }
    var branches: [Vetev]
    var tags: [String]
    var backupBranch: String?
    var backupFiles: [String]
}

struct PlanJSON: Decodable, Equatable {
    var name: String
    var path: String
    var canSleep: Bool
    var asleep: Bool?
    var url: String?
    var branch: String?
    var sizeKB: Int?
    var regenKB: Int?
    var gitKB: Int?
    var localKB: Int?
    var localItems: Int?
    var quarantineDays: Int?
    var keys: [String]?
    var blockers: [Blokace]
    var push: OdeslaniNaGitHub?
}

/// Jak jde blokace vyřešit z aplikace.
struct ReseniBlokaci: Equatable {
    var pushnout = false
    var zalozniVetev = false

    /// Přepínače pro `dormant uspi`.
    var prepinace: [String] {
        (pushnout ? ["--pushnout"] : []) + (zalozniVetev ? ["--zalozni-vetev"] : [])
    }

    var popisTlacitka: String {
        switch (pushnout, zalozniVetev) {
        case (true, true): return String(localized: "Pushnout, zálohovat a uspat…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case (true, false): return String(localized: "Pushnout a uspat…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        default: return String(localized: "Uložit do záložní větve a uspat…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }

    /// Řešení existuje, jen když jde vyřešit **každá** blokace: jinak by se
    /// na GitHub poslalo něco, a projekt by stejně neusnul.
    static func pro(_ blokace: [Blokace]) -> ReseniBlokaci? {
        guard !blokace.isEmpty else { return nil }
        var r = ReseniBlokaci()
        for b in blokace {
            switch b.code {
            case "unpushed_branch", "unpushed_tag": r.pushnout = true
            case "dirty": r.zalozniVetev = true
            default: return nil
            }
        }
        return r
    }
}

/// Co ukázat u blokací, které se v aplikaci vyřešit nedají.
enum RadaKBlokaci: Equatable {
    case prihlasit
    case ucty
    /// Do repa nejde zapisovat (cizí repo, jen čtení): fork na GitHubu.
    case zapis
    /// Organizace omezuje OAuth aplikace: správce povolí Dormant, uživatel o to požádá.
    case povolitVOrganizaci(org: String, spravce: URL?, zadost: URL?)
    /// Organizace se SAML SSO: přihlášení je potřeba pro ni autorizovat.
    case autorizovatSSO(org: String, adresa: URL?)

    static func pro(_ blokace: [Blokace]) -> RadaKBlokaci? {
        let kody = Set(blokace.map(\.code))
        if let b = blokace.first(where: { $0.code == "sso_required" }) {
            return .autorizovatSSO(org: b.data?.org ?? "", adresa: odkaz(b.data?.url))
        }
        if let b = blokace.first(where: { $0.code == "org_restricted" }), b.data?.adminUrl != nil {
            return .povolitVOrganizaci(org: b.data?.org ?? "", spravce: odkaz(b.data?.adminUrl),
                                       zadost: odkaz(b.data?.requestUrl))
        }
        if kody.contains("no_push_access") { return .zapis }
        if kody.contains("login_required") { return .prihlasit }
        if kody.contains("no_access") || kody.contains("org_restricted") { return .ucty }
        return nil
    }

    /// Jen webové odkazy; cokoli jiného z výstupu příkazu se neotevře.
    static func odkaz(_ text: String?) -> URL? {
        guard let t = text, let u = URL(string: t), let s = u.scheme, ["https", "http"].contains(s),
              u.host != nil else { return nil }
        return u
    }
}

extension PlanUspani {
    static func zJSON(_ data: Data, kod: Int32) throws -> PlanUspani {
        let j = try JSONDecoder().decode(PlanJSON.self, from: data)
        var p = PlanUspani(jdeUspat: kod == 0 && j.canSleep)
        p.nazev = j.name
        p.url = j.url
        p.vetev = j.branch
        p.klice = j.keys ?? []
        p.blokace = j.blockers
        p.odeslani = j.push
        p.duvody = j.blockers.map(\.text)
        if let celkem = j.sizeKB {
            p.radky.append(RadekPlanu(popis: String(localized: "celkem na disku", bundle: Lokalizace.balicek, locale: Lokalizace.locale), hodnota: Formatovani.velikost(kb: celkem)))
            p.radky.append(RadekPlanu(popis: String(localized: "build/závislosti", bundle: Lokalizace.balicek, locale: Lokalizace.locale), hodnota: Formatovani.velikost(kb: j.regenKB),
                                      poznamka: String(localized: "smažu hned", bundle: Lokalizace.balicek, locale: Lokalizace.locale)))
            p.radky.append(RadekPlanu(popis: String(localized: "kód + .git", bundle: Lokalizace.balicek, locale: Lokalizace.locale), hodnota: Formatovani.velikost(kb: j.gitKB),
                                      poznamka: String(localized: "je na GitHubu", bundle: Lokalizace.balicek, locale: Lokalizace.locale)))
            p.radky.append(RadekPlanu(popis: String(localized: "lokální soubory", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                                      hodnota: "\(Formatovani.polozky(j.localItems ?? 0)), \(Formatovani.velikost(kb: j.localKB))",
                                      poznamka: String(localized: "do trezoru", bundle: Lokalizace.balicek, locale: Lokalizace.locale)))
        }
        if let dny = j.quarantineDays, dny > 0 {
            p.karantena = String(localized: "\(dny) dní (do té doby probuzení okamžitě a bez internetu)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        return p
    }
}
