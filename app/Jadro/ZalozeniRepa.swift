import Foundation

// Založení repozitáře pro projekt bez remote (GITHUB-SPEC 4.3 a 5.3, etapa G4).
// Pravidla (název, kontrola existence, tajemství, účet pro vlastníka) jsou v CLI
// (`dormant zaloz-repo`); aplikace jen nabízí vlastníky a ukazuje výsledek zkoušky.

/// `dormant zaloz-repo <p> --vlastnik X --zkouska --json`.
struct PlanZalozeni: Decodable, Equatable {
    var name: String
    var path: String
    var owner: String
    var repo: String
    var `private`: Bool
    var account: String?
    var url: String?
    var canCreate: Bool
    var branches: [String]
    var tags: [String]
    var blockers: [Blokace]
}

/// Komu může repo patřit: přihlášený účet nebo organizace, kde je členem.
struct VlastnikRepa: Equatable, Identifiable, Hashable {
    var login: String
    var ucet: String
    var jeOrganizace: Bool
    var id: String { login.lowercased() }

    var popis: String { jeOrganizace ? "\(login) (organizace)" : login }

    /// Nejdřív vlastní účty, pak organizace; každý vlastník jen jednou.
    static func moznosti(_ ucty: [Ucet]) -> [VlastnikRepa] {
        let platne = ucty.filter { $0.stav == .vPoradku }
        var videno = Set<String>()
        var vysledek: [VlastnikRepa] = []
        for u in platne where videno.insert(u.login.lowercased()).inserted {
            vysledek.append(VlastnikRepa(login: u.login, ucet: u.id, jeOrganizace: false))
        }
        for u in platne {
            for o in u.organizace.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
            where videno.insert(o.lowercased()).inserted {
                vysledek.append(VlastnikRepa(login: o, ucet: u.id, jeOrganizace: true))
            }
        }
        return vysledek
    }
}

enum ZalozeniRepa {
    /// Nabízí se, jen když projekt nemá remote.
    static func nabidnout(_ blokace: [Blokace]) -> Bool {
        blokace.contains { $0.code == "no_remote" }
    }

    static func argumenty(cesta: String, vlastnik: String, nazev: String, soukrome: Bool) -> [String] {
        var a = ["zaloz-repo", cesta, "--vlastnik", vlastnik]
        let n = nazev.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { a += ["--nazev", n] }
        if !soukrome { a.append("--verejne") }
        return a
    }
}
