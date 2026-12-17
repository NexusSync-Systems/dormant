import Foundation
import Observation

// Automatické aktualizace aplikace. Stahuje, ověřuje a instaluje je Sparkle
// (`SparkleAktualizator` v aplikaci). Tady v jádře je jen to, co uživatel
// vidí, a je to otestované bez Sparklu.
//
// Dormant žije v liště, takže nalezenou aktualizaci z plánované kontroly
// neukazujeme oknem přes rozdělanou práci („gentle reminders“). Ukáže se
// jako proužek v menu a okno Sparklu se otevře, až na něj uživatel klikne.

/// To, co aplikace umí se Sparklem dělat. V testech je to `FalesnyAktualizator`.
protocol Aktualizator: AnyObject {
    /// Kontroluje Sparkle sám jednou denně?
    var automaticky: Bool { get set }
    /// Jde teď ručně zkontrolovat (neprobíhá jiná kontrola)?
    var jdeZkontrolovat: Bool { get }
    /// Ruční kontrola: Sparkle ukáže výsledek ve vlastním okně.
    func zkontroluj()
}

@Observable
final class Aktualizace {
    /// Verze, kterou našla kontrola na pozadí a uživatel ji ještě neviděl.
    private(set) var cekajici: String?
    /// Zrcadlo `Aktualizator.automaticky` kvůli vykreslení přepínače.
    private(set) var automaticky = false
    /// Je Sparkle v téhle sestavě vůbec k dispozici?
    private(set) var dostupne = false

    @ObservationIgnored private var aktualizator: Aktualizator?

    init() {}

    func pripoj(_ aktualizator: Aktualizator) {
        self.aktualizator = aktualizator
        dostupne = true
        automaticky = aktualizator.automaticky
    }

    var jdeZkontrolovat: Bool { aktualizator?.jdeZkontrolovat ?? false }

    /// Ruční kontrola, nebo otevření čekající aktualizace z proužku v menu.
    func zkontroluj() {
        aktualizator?.zkontroluj()
    }

    func nastavAutomaticky(_ zapnout: Bool) {
        guard let aktualizator else { return }
        aktualizator.automaticky = zapnout
        // Pravdu má Sparkle, ne to, co jsme chtěli nastavit.
        automaticky = aktualizator.automaticky
    }

    // MARK: - Události od Sparklu

    /// Sparkle se chystá ukázat aktualizaci.
    /// - Parameters:
    ///   - ukazeSam: ukáže ji Sparkle hned svým oknem (ruční kontrola, nebo
    ///     kontrola krátce po spuštění)?
    func nalezena(verze: String, ukazeSam: Bool) {
        cekajici = ukazeSam ? nil : verze
    }

    /// Uživatel okno s aktualizací viděl.
    func videna() { cekajici = nil }

    /// Sparkle relaci ukončil (nainstalováno, odloženo, přeskočeno).
    func konecRelace() { cekajici = nil }

    // MARK: - Texty

    static func textProuzku(_ verze: String) -> String {
        String(localized: "Je k dispozici Dormant \(verze)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    static func popisVerze(kratka: String?, build: String?) -> String {
        let k = kratka ?? "?"
        guard let build, !build.isEmpty, build != k else { return String(localized: "Verze \(k)", bundle: Lokalizace.balicek, locale: Lokalizace.locale) }
        return String(localized: "Verze \(k) (\(build))", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    static func napovedaAutomaticky(_ zapnuto: Bool) -> String {
        zapnuto
            ? String(localized: "Jednou denně se podívá na GitHub, jestli nevyšla nová verze. Než se cokoli nainstaluje, zeptá se.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            : String(localized: "Nové verze hledá jen po kliknutí na Zkontrolovat.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    /// Má Sparkle hledat jinde? Jen při zkouškách (`DORMANT_TEST=1`)
    /// a jen http(s) — skutečný seznam verzí je v Info.plist.
    static func zkusebniFeed(_ prostredi: [String: String]) -> String? {
        guard prostredi["DORMANT_TEST"] == "1",
              let feed = prostredi["DORMANT_FEED_URL"], !feed.isEmpty,
              let url = URL(string: feed),
              let schema = url.scheme?.lowercased(), schema == "http" || schema == "https",
              url.host != nil
        else { return nil }
        return feed
    }
}
