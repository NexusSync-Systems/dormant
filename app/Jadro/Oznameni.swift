import Foundation

// Notifikace podle zadání 6. Rozhodování, co poslat, je tady v jádře
// a je otestované; samotné doručení řeší aplikace.
//
// Z notifikace se nikdy neuspává přímo — akce jsou jen „Nechat“ (chran)
// a „Ukázat“.

/// Co se v hlášení automatu stalo.
struct HlaseniAutomatu: Equatable {
    var uspano: [String] = []
    var brzy: [String] = []
    var nejdeUspat: [String] = []
    var karantena: [String] = []
    /// Celý text souboru — do okna „zobrazit proč“.
    var text: String = ""

    /// Rozebere `~/.dormant/posledni-auto.txt`.
    static func rozeber(_ text: String) -> HlaseniAutomatu {
        var h = HlaseniAutomatu()
        h.text = text
        for radek in text.components(separatedBy: "\n") {
            let orez = radek.trimmingCharacters(in: .whitespaces)
            // „Uspal bych:“ je jen přehled bez --apply, ten se nehlásí.
            // Automat píše v jazyce svého prostředí, ne nutně v jazyce aplikace.
            if let zbytek = zaPrefixem(orez, "Uspáno:", "Slept:") {
                h.uspano = jmena(zbytek)
            } else if let zbytek = zaPrefixem(orez, "Brzy uspím:", "Sleeping soon:") {
                h.brzy = jmena(zbytek)
            } else if let zbytek = zaPrefixem(orez, "Nejde uspat:", "Can't sleep:") {
                h.nejdeUspat = jmena(zbytek)
            } else if let zbytek = zaPrefixem(orez, "Karanténa smazána:", "Quarantine deleted:") {
                h.karantena = jmena(zbytek)
            }
        }
        return h
    }

    private static func zaPrefixem(_ radek: String, _ predpony: String...) -> String? {
        for prefix in predpony where radek.hasPrefix(prefix) {
            return String(radek.dropFirst(prefix.count))
        }
        return nil
    }

    private static func jmena(_ zbytek: String) -> [String] {
        zbytek.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }
}

/// Jedna notifikace k doručení.
struct Oznameni: Equatable, Identifiable {
    enum Druh: Equatable {
        /// Projekt se brzy uspí. `hnedKPlanu` = je už `stale`, takže
        /// „Ukázat“ otevře přímo plán uspání (5.3).
        case brzyUspim(cesta: String, hnedKPlanu: Bool)
        case uspano
        case nejdeUspat
        /// GitHub účet potřebuje nové přihlášení; „Ukázat“ otevře Nastavení → GitHub.
        case ucetOdhlasen
    }

    var druh: Druh
    var titulek: String
    var text: String
    var id: String

    /// Kategorie určuje, jaká tlačítka notifikace nabídne.
    var kategorie: String {
        switch druh {
        case .brzyUspim: return Oznameni.kategorieBrzy
        case .uspano, .nejdeUspat, .ucetOdhlasen: return Oznameni.kategorieUkazat
        }
    }

    static func ucetOdhlasen(_ ucet: Ucet) -> Oznameni {
        Oznameni(druh: .ucetOdhlasen, titulek: titulekAplikace,
                 text: String(localized: "Účet \(ucet.login) vyžaduje nové přihlášení. Do té doby se jeho projekty neuspí.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                 id: "ucet-" + ucet.id)
    }

    static let kategorieBrzy = "DORMANT_BRZY"
    static let kategorieUkazat = "DORMANT_UKAZAT"
    static let akceNechat = "DORMANT_NECHAT"
    static let akceUkazat = "DORMANT_UKAZAT_AKCE"
    static let titulekAplikace = "Dormant"
}

/// Pamatuje si, o kterých projektech už aplikace upozornila.
protocol PametOznameni: AnyObject {
    func jizOznameno(cesta: String, aktivita: Date?) -> Bool
    func zapamatuj(cesta: String, aktivita: Date?)
    func zapomen(cesta: String)
}

/// Klíč je cesta, hodnota poslední aktivita — když se na projektu zase
/// pracuje, `lastActivity` se změní a je to nové období (6).
final class PametVUserDefaults: PametOznameni {
    private let klic = "oznameno-brzy"
    private let obchod: UserDefaults

    init(obchod: UserDefaults = .standard) { self.obchod = obchod }

    private var mapa: [String: Double] {
        get { obchod.dictionary(forKey: klic) as? [String: Double] ?? [:] }
        set { obchod.set(newValue, forKey: klic) }
    }

    func jizOznameno(cesta: String, aktivita: Date?) -> Bool {
        guard let ulozena = mapa[cesta] else { return false }
        return ulozena == (aktivita?.timeIntervalSince1970 ?? 0)
    }

    func zapamatuj(cesta: String, aktivita: Date?) {
        var m = mapa
        m[cesta] = aktivita?.timeIntervalSince1970 ?? 0
        mapa = m
    }

    func zapomen(cesta: String) {
        var m = mapa
        m.removeValue(forKey: cesta)
        mapa = m
    }
}

/// Pamatuje si to jen v paměti — pro testy.
final class PametVPameti: PametOznameni {
    private var mapa: [String: Double] = [:]

    func jizOznameno(cesta: String, aktivita: Date?) -> Bool {
        mapa[cesta] == (aktivita?.timeIntervalSince1970 ?? 0)
    }

    func zapamatuj(cesta: String, aktivita: Date?) {
        mapa[cesta] = aktivita?.timeIntervalSince1970 ?? 0
    }

    func zapomen(cesta: String) { mapa.removeValue(forKey: cesta) }
}

/// Rozhoduje, co poslat.
struct PlanovacOznameni {
    let pamet: PametOznameni

    /// Projekty, které přešly do `soon` nebo `stale`. Každý jen jednou
    /// za období — pak až když se na něm zase pracovalo.
    func proStav(_ stav: Stav) -> [Oznameni] {
        var vysledek: [Oznameni] = []
        for p in stav.brzyKUspani {
            if pamet.jizOznameno(cesta: p.path, aktivita: p.lastActivity) { continue }
            pamet.zapamatuj(cesta: p.path, aktivita: p.lastActivity)
            let jeStale = p.state == .zastaraly
            let text = jeStale || (p.sleepsInDays ?? 0) <= 0
                ? String(localized: "\(p.name) se uspí při příští kontrole", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
                : String(localized: "\(p.name) se uspí za \(Formatovani.dny(p.sleepsInDays ?? 0))", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            vysledek.append(Oznameni(
                druh: .brzyUspim(cesta: p.path, hnedKPlanu: jeStale),
                titulek: Oznameni.titulekAplikace,
                text: text,
                id: "brzy-" + p.path))
        }
        // Projekty, které už brzy k uspání nejsou (uspaly se, nebo je někdo
        // ochránil), se z paměti zapomenou, aby příští období upozornilo znovu.
        let brzyCesty = Set(stav.brzyKUspani.map(\.path))
        for p in stav.projects where !brzyCesty.contains(p.path) {
            pamet.zapomen(cesta: p.path)
        }
        return vysledek
    }

    /// Změny v hlášení automatu. Při prvním načtení se `predchozi` nastaví
    /// na aktuální stav a nic se neposílá — hlášení může být včerejší.
    func proHlaseni(_ nove: HlaseniAutomatu, predchozi: HlaseniAutomatu?) -> [Oznameni] {
        guard let predchozi else { return [] }
        var vysledek: [Oznameni] = []

        if !nove.uspano.isEmpty, nove.uspano != predchozi.uspano {
            vysledek.append(Oznameni(
                druh: .uspano,
                titulek: Oznameni.titulekAplikace,
                text: String(localized: "Uspáno: \(nove.uspano.joined(separator: ", "))", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                id: "uspano-" + nove.uspano.joined(separator: "-")))
        }
        if !nove.nejdeUspat.isEmpty, nove.nejdeUspat != predchozi.nejdeUspat {
            vysledek.append(Oznameni(
                druh: .nejdeUspat,
                titulek: Oznameni.titulekAplikace,
                text: String(localized: "\(nove.nejdeUspat.joined(separator: ", ")) nejde uspat — zobrazit proč", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                id: "nejde-" + nove.nejdeUspat.joined(separator: "-")))
        }
        return vysledek
    }
}

/// Doručení notifikace zařizuje aplikace — jádro nezávisí na UserNotifications,
/// aby šlo rozhodování testovat bez systémového doručování.
protocol DorucovatelOznameni: AnyObject {
    func doruc(_ oznameni: Oznameni)
}
