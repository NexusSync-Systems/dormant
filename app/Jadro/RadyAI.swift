import Foundation

// Texty k výběru modelu v záložce AI: velikost, varování u malé paměti
// a doporučení. Co se do paměti vejde a co je doporučené, rozhoduje CLI
// (`dormant modely`); tady jsou jen věty pro uživatele.

enum RadyAI {
    /// Mac s menší pamětí: model se načítá dlouho a zpomalí ostatní aplikace.
    static let malaPametGB = 12.0

    static func gb(_ hodnota: Double) -> String {
        hodnota.formatted(.number.precision(.fractionLength(0...1)).locale(Lokalizace.locale)) + " GB"
    }

    /// Položka v nabídce modelů: název, velikost a varování, když je moc velký.
    static func popis(_ nazev: String, v o: StavOllamy?) -> String {
        guard let info = o?.infoModelu.first(where: { $0.name == nazev }) else { return nazev }
        if info.fits {
            return String(localized: "\(nazev) · \(gb(info.sizeGB))", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        return String(localized: "\(nazev) · \(gb(info.sizeGB)) — moc velký pro tento Mac", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    /// Položka „automaticky“ i s tím, co by se vybralo.
    static func automaticky(_ o: StavOllamy?) -> String {
        if let a = o?.automaticky {
            return String(localized: "automaticky (\(a))", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        return String(localized: "automaticky", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    /// Varování k vybranému modelu (prázdný = automaticky), nebo nil.
    static func varovani(vybrany: String, o: StavOllamy?) -> String? {
        guard let o, let pamet = o.pametGB else { return nil }
        let model = vybrany.isEmpty ? o.automaticky : vybrany
        guard let model, let info = o.infoModelu.first(where: { $0.name == model }), !info.fits else { return nil }
        return String(localized: "Model \(model) (\(gb(info.sizeGB))) zabere víc než polovinu paměti tohoto Macu (\(gb(pamet))). Mac začne odkládat paměť na disk: načtení modelu může trvat minuty a ostatní aplikace mezitím zpomalí. Vyber menší model.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    /// Obecná poznámka pro Macy s menší pamětí, nebo nil.
    static func poznamkaOPameti(_ o: StavOllamy?) -> String? {
        guard let pamet = o?.pametGB, pamet < malaPametGB else { return nil }
        return String(localized: "Tenhle Mac má \(gb(pamet)) paměti. Model se načte až při uspání a zabere část paměti; dokud shrnutí běží, ostatní aplikace mohou zpomalit. Když se shrnutí nestihne do 5 minut, projekt se uspí bez něj.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }

    /// Doporučené modely pro tento Mac a jak nainstalovat ten, který chybí.
    static func doporuceni(_ o: StavOllamy?) -> String? {
        guard let o, !o.doporucene.isEmpty else { return nil }
        let seznam = o.doporucene.formatted(.list(type: .or).locale(Lokalizace.locale))
        let veta: String
        if let pamet = o.pametGB {
            veta = String(localized: "Pro Mac s \(gb(pamet)) paměti doporučujeme \(seznam).", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        } else {
            veta = String(localized: "Doporučujeme \(seznam).", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
        guard o.bezi, let chybi = o.doporucene.first(where: { !o.modely.contains($0) }),
              !o.doporucene.contains(where: { o.modely.contains($0) }) else { return veta }
        return String(localized: "\(veta) Nainstaluješ ho v Terminálu: ollama pull \(chybi)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
    }
}
