import Foundation

// Spouštění po přihlášení (zadání 3 a 5.5). Rozhodování je tady v jádře
// a je otestované; samotná registrace přes `SMAppService` je v aplikaci
// (`SystemovePrihlaseni`), stejně jako u notifikací.
//
// Automat v 10:07 běží přes launchd i bez aplikace — tenhle přepínač
// řeší jen ikonu v liště.

/// Co o položce při přihlášení říká systém.
enum StavPrihlaseni: Equatable {
    /// Systém aplikaci po přihlášení spustí.
    case zapnuto
    /// Zaregistrovaná není.
    case vypnuto
    /// Zaregistrovaná je, ale uživatel ji v Nastavení systému vypnul.
    case cekaNaSouhlas
    /// Nejde to vůbec — třeba aplikace není tam, kde ji systém hledá.
    case nejde(String)
}

/// Stav `SMAppService.Status` bez závislosti jádra na ServiceManagement.
enum SystemovyStavPrihlaseni {
    case enabled, notRegistered, requiresApproval, notFound, neznamy
}

extension StavPrihlaseni {
    /// Co systém hlásí → co ukážeme. `notFound` vrací `SMAppService.mainApp` i u aplikace,
    /// která v Aplikacích je, jen ještě nebyla zaregistrovaná (a taky když LaunchServices znají
    /// víc kopií se stejným identifikátorem). Přepínač proto musí jít zapnout; kdyby registrace
    /// opravdu selhala, ukáže se chyba systému. Na špatné místo upozorňuje `varovaniOMiste`.
    static func zeSystemu(_ s: SystemovyStavPrihlaseni) -> StavPrihlaseni {
        switch s {
        case .enabled: return .zapnuto
        case .notRegistered, .notFound: return .vypnuto
        case .requiresApproval: return .cekaNaSouhlas
        case .neznamy:
            return .nejde(String(localized: "Systém hlásí stav, který Dormant nezná.", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
    }
}

/// Jak má přepínač vypadat a co k němu napsat.
struct VzhledPrihlaseni: Equatable {
    var zapnuto: Bool
    var jdePrepnout: Bool
    var napoveda: String
    var varovani: String?
    /// Má se nabídnout tlačítko do Nastavení systému?
    var nabidnoutNastaveni: Bool
}

enum Prihlaseni {
    /// Běží aplikace z místa, odkud ji systém po přihlášení najde?
    /// Mimo Aplikace (nebo z dočasné kopie z DMG) se registrace rozbije,
    /// jakmile se aplikace přesune.
    static func jeNaSvemMiste(_ cesta: String) -> Bool {
        if cesta.isEmpty { return false }
        if cesta.contains("/AppTranslocation/") { return false }
        if cesta.hasPrefix("/Applications/") { return true }
        let domov = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        return cesta.hasPrefix(domov + "/Applications/")
    }

    /// Běží aplikace z dočasné kopie, kterou macOS udělá při spuštění
    /// přímo z DMG nebo ze Stažených?
    static func jeDocasnaKopie(_ cesta: String) -> Bool {
        cesta.contains("/AppTranslocation/")
    }

    static func vzhled(stav: StavPrihlaseni, cesta: String) -> VzhledPrihlaseni {
        let misto = varovaniOMiste(cesta)

        switch stav {
        case .nejde(let duvod):
            return VzhledPrihlaseni(
                zapnuto: false, jdePrepnout: false,
                napoveda: String(localized: "Dormant po přihlášení nespustí.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                varovani: misto ?? duvod, nabidnoutNastaveni: false)

        case .cekaNaSouhlas:
            return VzhledPrihlaseni(
                zapnuto: false, jdePrepnout: true,
                napoveda: String(localized: "Dormant je zaregistrovaný, ale systém ho nespustí.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                varovani: String(localized: "Povol ho v Nastavení systému → Obecné → Položky při přihlášení.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                nabidnoutNastaveni: true)

        case .zapnuto:
            return VzhledPrihlaseni(
                zapnuto: true, jdePrepnout: true,
                napoveda: String(localized: "Ikona Dormantu bude v liště hned po přihlášení.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                varovani: misto, nabidnoutNastaveni: false)

        case .vypnuto:
            return VzhledPrihlaseni(
                zapnuto: false, jdePrepnout: true,
                napoveda: String(localized: "Dormant po přihlášení nespustí. Denní kontrola běží dál i bez aplikace.", bundle: Lokalizace.balicek, locale: Lokalizace.locale),
                varovani: misto, nabidnoutNastaveni: false)
        }
    }

    private static func varovaniOMiste(_ cesta: String) -> String? {
        if jeDocasnaKopie(cesta) {
            return String(localized: "Aplikace běží z dočasné kopie (otevřená přímo z DMG). Přetáhni Dormant do Aplikací a spusť ho odtud.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        if !jeNaSvemMiste(cesta) {
            return String(localized: "Aplikace není v Aplikacích. Po přesunutí jinam přestane spouštění po přihlášení platit — přetáhni Dormant do Aplikací.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        return nil
    }
}

/// Položka při přihlášení. Aplikace dodá `SMAppService`, testy napodobeninu.
protocol PrihlasovaciPolozka {
    /// Odkud aplikace běží (kvůli varování o místě).
    var cesta: String { get }
    func stav() -> StavPrihlaseni
    func zapni() throws
    func vypni() throws
}
