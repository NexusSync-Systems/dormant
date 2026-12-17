import Foundation

// Rozbor textových výstupů `dormant` do podoby, kterou umí zobrazit UI.
// Aplikace z výstupu nikdy nic nedovozuje o tom, co se smí nebo nesmí —
// o tom rozhoduje návratový kód příkazu (0 jde, 2 blokováno, 1 chyba).

/// Jeden řádek plánu: „build/závislosti · 300 KB · smažu hned“.
struct RadekPlanu: Equatable, Identifiable {
    var popis: String
    var hodnota: String
    var poznamka: String?
    var id: String { popis }
}

/// Výstup `dormant uspi <cesta> --zkouska` nebo `--ano` (5.3).
struct PlanUspani: Equatable {
    var jdeUspat: Bool
    var nazev: String = ""
    var url: String?
    var vetev: String?
    var radky: [RadekPlanu] = []
    var klice: [String] = []
    var karantena: String?
    /// Při blokování: důvody, které CLI vypsalo odrážkami.
    var duvody: [String] = []
    /// Poznámky typu „(bez AI shrnutí: …)“.
    var poznamky: [String] = []
    /// Závěrečná věta po skutečném uspání: „💤 … Uvolněno hned …“.
    var vysledek: String?
    /// Celý původní výstup — do „Podrobnosti“.
    var vystup: String = ""
    /// Z `--json`: blokace s kódy a co by odešlo na GitHub.
    var blokace: [Blokace] = []
    var odeslani: OdeslaniNaGitHub?

    static func rozeber(_ vystup: String, kod: Int32) -> PlanUspani {
        var p = PlanUspani(jdeUspat: kod == 0)
        p.vystup = vystup
        var vKlicich = false
        var vOdeslani = false

        for radek in vystup.components(separatedBy: "\n") {
            let orez = radek.trimmingCharacters(in: .whitespaces)
            if orez.isEmpty { continue }

            // „⬆️ Na GitHub … odejde:“ a odsazený seznam; „⬆️ Pushnuto.“ je poznámka.
            if orez.hasPrefix("⬆️") {
                vOdeslani = !orez.contains("Pushnuto") && !orez.contains("Pushed")
                if !vOdeslani {
                    p.poznamky.append(orez.replacingOccurrences(of: "⬆️", with: "")
                        .trimmingCharacters(in: .whitespaces))
                }
                continue
            }
            if vOdeslani {
                if radek.hasPrefix("   ") { continue }
                vOdeslani = false
            }

            // Blokováno: „🚫 <název> nejde bezpečně uspat:“ a odrážky.
            if orez.hasPrefix("🚫") {
                p.jdeUspat = false
                p.nazev = orez.replacingOccurrences(of: "🚫", with: "")
                    .replacingOccurrences(of: "nejde bezpečně uspat:", with: "")
                    .replacingOccurrences(of: "can't be put to sleep safely:", with: "")
                    .trimmingCharacters(in: .whitespaces)
                continue
            }
            if orez.hasPrefix("•") {
                p.duvody.append(orez.dropFirst(1).trimmingCharacters(in: .whitespaces))
                continue
            }

            // Hlavička plánu: „📦 <název>  (<url>[, větev <v>])“.
            if orez.hasPrefix("📦") {
                vKlicich = false
                p.prectiHlavicku(orez)
                continue
            }

            if orez.hasPrefix("💤") {
                p.vysledek = orez
                continue
            }

            // Seznam klíčů začíná vlastní hlavičkou a pokračuje odsazenými řádky.
            if orez.hasPrefix("🔑") {
                vKlicich = true
                continue
            }
            if vKlicich {
                // Klíče jsou odsazené o 6 mezer; cokoli jiného seznam ukončí.
                if radek.hasPrefix("      ") {
                    p.klice.append(orez)
                    continue
                }
                vKlicich = false
            }

            // CLI píše v jazyce aplikace (DORMANT_LANG); předpony čteme v obou.
            if let zbytek = Self.zaPredponou(orez, ["karanténa:", "quarantine:"]) {
                p.karantena = zbytek
                continue
            }

            if orez.hasPrefix("(") || orez.hasPrefix("📝") {
                p.poznamky.append(orez)
                continue
            }

            // Zbytek: „popis:   hodnota  → poznámka“.
            if let dvojtecka = orez.firstIndex(of: ":") {
                let popis = String(orez[orez.startIndex..<dvojtecka])
                    .trimmingCharacters(in: .whitespaces)
                var zbytek = String(orez[orez.index(after: dvojtecka)...])
                    .trimmingCharacters(in: .whitespaces)
                var poznamka: String?
                if let sipka = zbytek.range(of: "→") {
                    poznamka = String(zbytek[sipka.upperBound...])
                        .trimmingCharacters(in: .whitespaces)
                    zbytek = String(zbytek[zbytek.startIndex..<sipka.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                }
                guard !popis.isEmpty, !zbytek.isEmpty else { continue }
                p.radky.append(RadekPlanu(popis: popis, hodnota: zbytek, poznamka: poznamka))
            }
        }
        return p
    }

    private mutating func prectiHlavicku(_ radek: String) {
        var text = radek
        text.removeFirst()  // 📦
        text = text.trimmingCharacters(in: .whitespaces)
        guard text.hasSuffix(")"), let otevrena = text.range(of: "  (") else {
            nazev = text
            return
        }
        nazev = String(text[text.startIndex..<otevrena.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        var vnitrek = String(text[otevrena.upperBound...])
        vnitrek.removeLast()  // )
        if let vetevRozsah = vnitrek.range(of: ", větev ") ?? vnitrek.range(of: ", branch ") {
            vetev = String(vnitrek[vetevRozsah.upperBound...])
            vnitrek = String(vnitrek[vnitrek.startIndex..<vetevRozsah.lowerBound])
        }
        url = vnitrek.isEmpty ? nil : vnitrek
    }

    /// Zbytek řádku za první z předpon (česká, anglická), bez okrajových mezer.
    static func zaPredponou(_ radek: String, _ predpony: [String]) -> String? {
        for p in predpony where radek.hasPrefix(p) {
            return String(radek.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

/// Výstup `dormant probud <cesta>` (5.4).
struct VysledekProbuzeni: Equatable {
    /// Odkud se projekt vrátil — podle toho se píše průběh.
    var zKarenteny = false
    var nazev: String = ""
    /// Shrnutí „kde jsem skončil“ jako Markdown.
    var shrnuti: String?
    /// Příkaz z řádku „Závislosti obnovíš: …“ — ke zkopírování.
    var zavislosti: String?
    var vraceneKlice: [String] = []
    var zpravy: [String] = []
    var vystup: String = ""

    static func rozeber(_ vystup: String, shrnutiPredem: String? = nil) -> VysledekProbuzeni {
        var v = VysledekProbuzeni()
        v.vystup = vystup
        v.shrnuti = shrnutiPredem

        var vShrnuti = false
        var radkyShrnuti: [String] = []

        for radek in vystup.components(separatedBy: "\n") {
            if vShrnuti {
                // Shrnutí je ve výstupu odsazené o tři mezery.
                radkyShrnuti.append(radek.hasPrefix("   ") ? String(radek.dropFirst(3)) : radek)
                continue
            }
            let orez = radek.trimmingCharacters(in: .whitespaces)
            if orez.isEmpty { continue }

            if orez.hasPrefix("☀️") {
                v.zKarenteny = orez.contains("z karantény") || orez.contains("from quarantine")
                let bez = orez.replacingOccurrences(of: "☀️", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if let jmeno = PlanUspani.zaPredponou(bez, ["Probouzím ", "Waking "]) {
                    v.nazev = jmeno
                        .replacingOccurrences(of: "z karantény…", with: "")
                        .replacingOccurrences(of: "z GitHubu…", with: "")
                        .replacingOccurrences(of: "from quarantine…", with: "")
                        .replacingOccurrences(of: "from GitHub…", with: "")
                        .trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            if orez.hasPrefix("📝 Kde jsi skončil") || orez.hasPrefix("📝 Where you left off") {
                vShrnuti = true
                continue
            }
            if let klice = PlanUspani.zaPredponou(orez, ["🔑 vráceno:", "🔑 restored:"]) {
                v.vraceneKlice = klice.split(whereSeparator: { $0 == " " }).map(String.init)
                continue
            }
            if let prikaz = PlanUspani.zaPredponou(orez, ["Závislosti obnovíš:", "Restore dependencies:"]) {
                v.zavislosti = prikaz
                continue
            }
            v.zpravy.append(orez)
        }

        if v.shrnuti == nil {
            let text = radkyShrnuti.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { v.shrnuti = text }
        }
        return v
    }
}
