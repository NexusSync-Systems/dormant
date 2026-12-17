import Foundation

// Zápis do ~/.dormant/config podle zadání 5.5. Config je shell skript, který
// `dormant` načítá přes `.`, takže se do něj nesmí dostat nic spustitelného:
// čísla jen ověřená, text vždy v jednoduchých uvozovkách s escapováním,
// a nikdy `$(…)`, zpětné apostrofy ani nové řádky.
//
// `uprav` je čistá funkce nad textem souboru, aby se dala otestovat bez disku.

enum ZapisConfigu {

    enum Hodnota: Equatable {
        case cislo(Int)
        case text(String)
        /// Prázdná hodnota, tedy `KLIC=''` (třeba „vypnuto“ u OBSIDIAN_DIR).
        case prazdno
    }

    enum Chyba: Error, LocalizedError, Equatable {
        case neplatnyKlic(String)
        case nebezpecnaHodnota(duvod: String)
        case cisloMimoRozsah(klic: String, rozsah: ClosedRange<Int>)
        case zapisSelhal(String)
        case overeniSelhalo(String)

        var errorDescription: String? {
            switch self {
            case .neplatnyKlic(let k):
                return String(localized: "Neplatný název nastavení „\(k)“.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case .nebezpecnaHodnota(let duvod):
                return String(localized: "Tuhle hodnotu do nastavení zapsat nejde: \(duvod)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case .cisloMimoRozsah(let klic, let rozsah):
                return String(localized: "\(klic) musí být mezi \(rozsah.lowerBound) a \(rozsah.upperBound).", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case .zapisSelhal(let detail):
                return String(localized: "Nastavení se nepodařilo uložit: \(detail)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            case .overeniSelhalo(let detail):
                return String(localized: "Nastavení jsem vrátil, protože by `dormant` přestal fungovat: \(detail)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
            }
        }
    }

    /// Povolené názvy: VELKÝMI, číslice a podtržítka.
    static func jeKlicPlatny(_ klic: String) -> Bool {
        guard let prvni = klic.first, prvni.isUppercase, prvni.isLetter else { return false }
        return klic.allSatisfy { $0.isUppercase && $0.isLetter || $0.isNumber || $0 == "_" }
    }

    /// Hodnota přepsaná do bezpečné podoby pro shell.
    static func zformatuj(_ hodnota: Hodnota) throws -> String {
        switch hodnota {
        case .cislo(let n):
            return String(n)
        case .prazdno:
            return "''"
        case .text(let text):
            try zkontroluj(text)
            // V jednoduchých uvozovkách je nebezpečný jen apostrof sám.
            return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
    }

    private static func zkontroluj(_ text: String) throws {
        if text.contains("\n") || text.contains("\r") {
            throw Chyba.nebezpecnaHodnota(duvod: String(localized: "je v ní nový řádek", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        if text.contains("\0") {
            throw Chyba.nebezpecnaHodnota(duvod: String(localized: "je v ní nulový bajt", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        if text.contains("$(") {
            throw Chyba.nebezpecnaHodnota(duvod: String(localized: "je v ní $( — to by shell spustil", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        if text.contains("`") {
            throw Chyba.nebezpecnaHodnota(duvod: String(localized: "je v ní zpětný apostrof — to by shell spustil", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
    }

    /// Mezerou oddělený seznam (ROOTS, EXCLUDE). `dormant` ho dělí podle mezer,
    /// takže položka s mezerou se do configu uložit nedá — radši to řekneme,
    /// než abychom zapsali nastavení, které by se rozpadlo.
    static func seznam(_ polozky: [String], klic: String) throws -> Hodnota {
        var ocistene: [String] = []
        for polozka in polozky {
            let orez = polozka.trimmingCharacters(in: .whitespaces)
            guard !orez.isEmpty else { continue }
            if orez.rangeOfCharacter(from: .whitespaces) != nil {
                throw Chyba.nebezpecnaHodnota(
                    duvod: String(localized: "„\(orez)“ obsahuje mezeru a `dormant` dělí \(klic) podle mezer", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
            }
            ocistene.append(orez)
        }
        return ocistene.isEmpty ? .prazdno : .text(ocistene.joined(separator: " "))
    }

    /// Ověří číslo proti rozsahu ze zadání (5.5).
    static func cislo(_ hodnota: Int, klic: String, rozsah: ClosedRange<Int>) throws -> Hodnota {
        guard rozsah.contains(hodnota) else {
            throw Chyba.cisloMimoRozsah(klic: klic, rozsah: rozsah)
        }
        return .cislo(hodnota)
    }

    /// Nahradí poslední nezakomentovaný řádek `KLIC=…`, jinak hodnotu připojí
    /// na konec. Komentáře a pořadí zůstanou.
    static func uprav(_ puvodni: String, klic: String, hodnota: Hodnota) throws -> String {
        guard jeKlicPlatny(klic) else { throw Chyba.neplatnyKlic(klic) }
        let zapis = "\(klic)=\(try zformatuj(hodnota))"

        var radky = puvodni.isEmpty ? [] : puvodni.components(separatedBy: "\n")
        // Koncový nový řádek dá prázdný poslední prvek — zahodíme ho a na
        // konci vrátíme, aby soubor vždy končil právě jedním novým řádkem.
        if radky.last == "" { radky.removeLast() }

        // Nahrazuje se **poslední** nezakomentované přiřazení, protože
        // při načtení shellem vyhrává to poslední.
        var naRadku: Int?
        for (i, radek) in radky.enumerated() where jePrirazeni(radek, klic: klic) {
            naRadku = i
        }

        if let i = naRadku {
            radky[i] = zapis
        } else {
            radky.append(zapis)
        }

        return radky.joined(separator: "\n") + "\n"
    }

    /// Je to nezakomentované přiřazení do `klic`?
    private static func jePrirazeni(_ radek: String, klic: String) -> Bool {
        let orez = radek.trimmingCharacters(in: .whitespaces)
        guard !orez.hasPrefix("#") else { return false }
        // Volitelné `export ` před názvem.
        var zbytek = orez
        if zbytek.hasPrefix("export ") {
            zbytek = String(zbytek.dropFirst("export ".count))
                .trimmingCharacters(in: .whitespaces)
        }
        return zbytek.hasPrefix(klic + "=")
    }
}

/// Čtení a bezpečný zápis souboru ~/.dormant/config.
struct SpravceConfigu {
    let cesta: String
    let cli: DormantCLI

    init(cli: DormantCLI, cesta: String? = nil) {
        self.cli = cli
        self.cesta = cesta ?? cli.dormantHome + "/config"
    }

    func text() -> String {
        (try? String(contentsOfFile: cesta, encoding: .utf8)) ?? ""
    }

    /// Zapíše klíč atomicky a pak ověří, že `dormant` pořád funguje.
    /// Když ne, vrátí původní soubor a vyhodí chybu (5.5).
    func nastav(_ klic: String, _ hodnota: ZapisConfigu.Hodnota) async throws {
        let puvodni = text()
        let novy = try ZapisConfigu.uprav(puvodni, klic: klic, hodnota: hodnota)
        try zapisAtomicky(novy)
        do {
            _ = try await cli.stav(rychle: true)
        } catch {
            // Vrátit, co tam bylo — i když tam dřív nebylo nic.
            if puvodni.isEmpty {
                try? FileManager.default.removeItem(atPath: cesta)
            } else {
                try? zapisAtomicky(puvodni)
            }
            throw ZapisConfigu.Chyba.overeniSelhalo(StavStore.popisChyby(error))
        }
    }

    private func zapisAtomicky(_ obsah: String) throws {
        let cil = URL(fileURLWithPath: cesta)
        do {
            try FileManager.default.createDirectory(
                at: cil.deletingLastPathComponent(), withIntermediateDirectories: true)
            let docasny = cil.appendingPathExtension("nove")
            try obsah.write(to: docasny, atomically: false, encoding: .utf8)
            if FileManager.default.fileExists(atPath: cesta) {
                _ = try FileManager.default.replaceItemAt(cil, withItemAt: docasny)
            } else {
                try FileManager.default.moveItem(at: docasny, to: cil)
            }
        } catch {
            throw ZapisConfigu.Chyba.zapisSelhal(error.localizedDescription)
        }
    }
}
