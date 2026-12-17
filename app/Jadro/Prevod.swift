import Foundation

// Převod z verze 1.1, kdy se aplikace jmenovala Spánek (docs/RENAME-SPEC.md, 3).
// Data a spící projekty převádí příkaz `dormant`; tady je jen to, co patří
// aplikaci: její volby v UserDefaults a stará kopie v Aplikacích.

enum Prevod {
    static let stareID = "eu.nexusstack.spanek.app"
    static let staryNazev = "Spanek.app"

    /// `uvod-hotovy` tu schválně není: povolení notifikací patří starému
    /// bundle ID a přenést nejde, takže si o ně úvodní obrazovka řekne znovu.
    static let prenaseneKlice = ["oznamovani-v-aplikaci", "oznameno-brzy"]

    private static let klicHotovo = "prevod-ze-spanku"
    private static let klicPredchozi = "prevod-mel-starou-verzi"

    /// Jednou přenese volby staré aplikace. Co už uživatel nastavil v nové, nepřepíše.
    static func prenesVolby(ze stare: [String: Any]?, do nove: UserDefaults) {
        guard !nove.bool(forKey: klicHotovo) else { return }
        if let stare, !stare.isEmpty {
            for klic in prenaseneKlice where nove.object(forKey: klic) == nil {
                if let hodnota = stare[klic] { nove.set(hodnota, forKey: klic) }
            }
            nove.set(true, forKey: klicPredchozi)
        }
        nove.set(true, forKey: klicHotovo)
    }

    /// Používal tenhle uživatel starou aplikaci? Jestli měla zapnuté spouštění
    /// po přihlášení, systém cizí aplikaci neřekne — úvod se na něj proto zeptá.
    static func melStarouVerzi(_ obchod: UserDefaults = .standard) -> Bool {
        obchod.bool(forKey: klicPredchozi)
    }

    /// Stará aplikace v Aplikacích. Rozhoduje i bundle ID, ne jen název.
    static func staraAplikace(slozky: [String]) -> URL? {
        slozky.map { URL(fileURLWithPath: $0).appendingPathComponent(staryNazev) }
            .first { Bundle(url: $0)?.bundleIdentifier == stareID }
    }

    static func slozkyAplikaci(domov: String) -> [String] {
        ["/Applications", domov + "/Applications"]
    }
}
