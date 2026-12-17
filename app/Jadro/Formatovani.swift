import Foundation

// Texty a čísla v jazyce aplikace (Lokalizace). Velikosti počítáme stejně jako
// `hsize()` v CLI, aby aplikace a Terminál hlásily totéž. Množná čísla jsou
// v katalogu (Localizable.xcstrings) jako varianty, ne v kódu.

enum Formatovani {
    private static var b: Bundle { Lokalizace.balicek }
    private static var l: Locale { Lokalizace.locale }

    /// Kilobajty čitelně: „1,8 GB“ (anglicky „1.8 GB“), „200 MB“, „4 KB“.
    /// `nil` (neznámá velikost) je „—“.
    static func velikost(kb: Int?) -> String {
        guard let kb, kb >= 0 else { return "—" }
        if kb >= 1_048_576 {
            return String(format: "%.1f GB", locale: l, Double(kb) / 1_048_576)
        }
        if kb >= 1024 {
            return String(format: "%.0f MB", locale: l, Double(kb) / 1024)
        }
        return "\(kb) KB"
    }

    /// Skloňování dnů jako `dny()` v CLI: 1 den, 2–4 dny, jinak dní; 1 day, 2 days.
    static func dny(_ n: Int) -> String {
        String(localized: "\(n) dní", bundle: b, locale: l)
    }

    /// „před 3 dny“ / „3 days ago“.
    static func relativne(_ d: Date, vuci ted: Date = Date()) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = l
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: ted)
    }

    static func polozky(_ n: Int) -> String {
        String(localized: "\(n) položek", bundle: b, locale: l)
    }

    /// 1 commit, 2–4 commity, jinak commitů; 1 commit, 2 commits.
    static func commity(_ n: Int) -> String {
        String(localized: "\(n) commitů", bundle: b, locale: l)
    }

    /// „3. 11.“ / „Nov 3“ — na štítky typu „spí od 3. 11.“
    static func kratkeDatum(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = l
        if Lokalizace.jazyk == .cs {
            f.dateFormat = "d. M."
        } else {
            f.setLocalizedDateFormatFromTemplate("MMMd")
        }
        return f.string(from: d)
    }

    /// „3. 11. 2026 14:05“ — na podrobnosti.
    static func dlouheDatum(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = l
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }

    /// Popis řádku v sekci „Brzy uspím“.
    static func kdyUspi(_ p: Projekt) -> String {
        guard p.state != .zastaraly, let d = p.sleepsInDays, d > 0 else {
            return String(localized: "při příští kontrole", bundle: b, locale: l)
        }
        return String(localized: "uspím za \(dny(d))", bundle: b, locale: l)
    }

    /// Popis řádku v sekci „Aktivní“.
    static func necinnost(_ p: Projekt) -> String {
        guard let d = p.idleDays else { return String(localized: "nečinnost neznámá", bundle: b, locale: l) }
        return d == 0
            ? String(localized: "pracuješ dnes", bundle: b, locale: l)
            : String(localized: "nečinný \(dny(d))", bundle: b, locale: l)
    }

    /// Popis řádku v sekci „Spí“.
    static func spiOd(_ p: Projekt) -> String {
        guard let d = p.sleptAt else { return String(localized: "spí", bundle: b, locale: l) }
        return String(localized: "spí od \(kratkeDatum(d))", bundle: b, locale: l)
    }

    /// Štítek karantény, nebo `nil`, když projekt v karanténě není.
    static func karantena(_ p: Projekt) -> String? {
        guard p.inQuarantine, let do_ = p.quarantineUntil else { return nil }
        return String(localized: "v karanténě do \(kratkeDatum(do_))", bundle: b, locale: l)
    }

    /// Souhrn v hlavičce: „12 bdělých · 4 spí · uvolněno 8,4 GB · karanténa 1,2 GB“.
    static func souhrn(_ s: Stav) -> String {
        var casti = [String(localized: "\(s.pocetBdelych) bdělých", bundle: b, locale: l)]
        if s.pocetSpicich > 0 { casti.append(String(localized: "\(s.pocetSpicich) spí", bundle: b, locale: l)) }
        if let volne = s.freedKB, volne > 0 {
            casti.append(String(localized: "uvolněno \(velikost(kb: volne))", bundle: b, locale: l))
        }
        if s.quarantineKB > 0 {
            casti.append(String(localized: "karanténa \(velikost(kb: s.quarantineKB))", bundle: b, locale: l))
        }
        return casti.joined(separator: " · ")
    }

    /// Popisek ikony v liště pro VoiceOver (5.1).
    static func popisIkony(_ s: Stav?) -> String {
        guard let s, s.pocetKUspani > 0 else { return "Dormant" }
        return String(localized: "Dormant, \(s.pocetKUspani) brzy k uspání", bundle: b, locale: l)
    }
}
