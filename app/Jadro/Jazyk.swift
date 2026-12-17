import Foundation

// Jazyk aplikace a příkazu `dormant` (docs/EN-SPEC.md). Aplikace mluví jazykem,
// který jí vybral macOS z jejích lokalizací (jde přepnout v Nastavení systému →
// Jazyk a oblast → Aplikace), a stejný jazyk předává příkazu přes DORMANT_LANG.
// Díky tomu se hlášky z CLI (důvody blokací, chyby) nikdy nerozejdou s oknem.

enum Jazyk: String, CaseIterable {
    case cs, en

    /// Jazyk podle seznamu lokalizací (nejvhodnější první), stejně jako
    /// `jazyk_systemu` v CLI: první, který Dormant umí; jinak angličtina.
    static func z(lokalizaci: [String]) -> Jazyk {
        for l in lokalizaci {
            let kod = l.lowercased()
            if kod == "cs" || kod.hasPrefix("cs-") || kod.hasPrefix("cs_") { return .cs }
            if kod == "en" || kod.hasPrefix("en-") || kod.hasPrefix("en_") { return .en }
        }
        return .en
    }

    /// Jazyk, kterým právě mluví aplikace (`Bundle.preferredLocalizations`).
    static func aplikace(_ balicek: Bundle = .main) -> Jazyk {
        z(lokalizaci: balicek.preferredLocalizations)
    }
}

/// Kde jádro hledá překlady (docs/EN-SPEC.md, E4). Jádro se kompiluje do aplikace
/// i do testů: v aplikaci je katalog v hlavním balíčku a jazyk vybírá macOS, v testech
/// je katalog v testovacím balíčku a výchozí je čeština (testy porovnávají české texty).
/// Anglické testy přepnou `vynucenyJazyk` a po sobě ho vrátí na `nil`.
///
/// Každý text jádra se píše celý v místě použití:
/// `String(localized: "…", bundle: Lokalizace.balicek, locale: Lokalizace.locale)`
/// — jen literál přímo v `String(localized:)` najde `app/preklady.sh`.
enum Lokalizace {
    private final class Znacka {}
    private static let domovsky = Bundle(for: Znacka.self)
    static var vynucenyJazyk: Jazyk?

    /// Jazyk jádra: v aplikaci ten, který vybral macOS; v testech čeština.
    static var jazyk: Jazyk {
        if let vynucenyJazyk { return vynucenyJazyk }
        return domovsky === Bundle.main ? .aplikace(domovsky) : .cs
    }

    /// Lokalizační podbalíček jazyka (`cs.lproj`, `en.lproj`), aby text nezávisel
    /// na tom, co si myslí systém o jazyku procesu.
    static var balicek: Bundle {
        guard let cesta = domovsky.path(forResource: jazyk.rawValue, ofType: "lproj"),
              let b = Bundle(path: cesta) else { return domovsky }
        return b
    }

    /// Locale pro čísla, data a množná čísla — vždy stejného jazyka jako texty.
    static var locale: Locale {
        Locale(identifier: jazyk == .cs ? "cs_CZ" : "en_US")
    }
}
