import XCTest

/// Výběr jazyka a hlídání katalogu překladů (docs/EN-SPEC.md, E0).
final class JazykTests: XCTestCase {
    private var korenApp: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Stejná pravidla jako `jazyk_systemu` v CLI (test_cli: „Jazyk hlášek“).
    func testJazykPodleLokalizaci() {
        XCTAssertEqual(Jazyk.z(lokalizaci: ["cs"]), .cs)
        XCTAssertEqual(Jazyk.z(lokalizaci: ["cs-CZ", "en"]), .cs)
        XCTAssertEqual(Jazyk.z(lokalizaci: ["en-CZ", "cs-CZ"]), .en)
        XCTAssertEqual(Jazyk.z(lokalizaci: ["de-DE", "cs-CZ"]), .cs, "nepodporovaný se přeskočí")
        XCTAssertEqual(Jazyk.z(lokalizaci: ["de", "fr"]), .en)
        XCTAssertEqual(Jazyk.z(lokalizaci: []), .en)
        XCTAssertEqual(Jazyk.z(lokalizaci: ["CS_cz"]), .cs)
        XCTAssertEqual(Jazyk.z(lokalizaci: ["csb"]), .en, "kašubština není čeština")
    }

    /// Příkaz musí dostat jazyk aplikace, jinak by důvody blokací byly
    /// v jiném jazyce než okno.
    func testProstrediPredavaJazyk() {
        XCTAssertEqual(DormantCLI.prostredi(domov: "/tmp/d", jazyk: .en)["DORMANT_LANG"], "en")
        XCTAssertEqual(DormantCLI.prostredi(domov: "/tmp/d", jazyk: .cs)["DORMANT_LANG"], "cs")
        let vychozi = DormantCLI.prostredi(domov: "/tmp/d")["DORMANT_LANG"]
        XCTAssertNotNil(vychozi.flatMap(Jazyk.init(rawValue:)))
    }

    func testNastaveniCteJazyk() throws {
        let json = #"{"staleDays":30,"language":"en","languageSetting":"auto"}"#
        let n = try JSONDecoder().decode(Nastaveni.self, from: Data(json.utf8))
        XCTAssertEqual(n.language, "en")
        XCTAssertEqual(n.languageSetting, "auto")
        let stary = try JSONDecoder().decode(Nastaveni.self, from: Data(#"{"staleDays":30}"#.utf8))
        XCTAssertNil(stary.language, "starší CLI pole nemá")
    }

    /// Každý text v katalogu musí mít hotový anglický překlad (i množná čísla).
    /// Nové texty do katalogu doplní `app/preklady.sh`.
    func testKatalogMaAnglickyPreklad() throws {
        let url = korenApp.appendingPathComponent("Dormant/Resources/Localizable.xcstrings")
        let d = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(d["sourceLanguage"] as? String, "cs")
        let texty = try XCTUnwrap(d["strings"] as? [String: [String: Any]])
        for (klic, polozka) in texty {
            if polozka["shouldTranslate"] as? Bool == false { continue }
            if polozka["extractionState"] as? String == "stale" { continue }
            let en = (polozka["localizations"] as? [String: Any])?["en"] as? [String: Any]
            XCTAssertTrue(Self.prelozeno(en), "chybí anglický překlad: \(klic)")
        }
    }

    static func prelozeno(_ lok: [String: Any]?) -> Bool {
        guard let lok else { return false }
        var jednotky: [[String: Any]] = []
        if let j = lok["stringUnit"] as? [String: Any] { jednotky.append(j) }
        for varianty in (lok["variations"] as? [String: [String: Any]] ?? [:]).values {
            for v in varianty.values {
                jednotky.append((v as? [String: Any])?["stringUnit"] as? [String: Any] ?? [:])
            }
        }
        return !jednotky.isEmpty && jednotky.allSatisfy {
            $0["state"] as? String == "translated"
                && !(($0["value"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    /// Formátovací značky (%@, %lld) musí v překladu sedět s klíčem, jinak by
    /// aplikace dosadila hodnotu na špatné místo nebo spadla.
    func testPrekladMaStejneZnacky() throws {
        let url = korenApp.appendingPathComponent("Dormant/Resources/Localizable.xcstrings")
        let d = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let texty = try XCTUnwrap(d["strings"] as? [String: [String: Any]])
        for (klic, polozka) in texty {
            let en = (polozka["localizations"] as? [String: Any])?["en"] as? [String: Any]
            guard let hodnota = (en?["stringUnit"] as? [String: Any])?["value"] as? String else { continue }
            XCTAssertEqual(Self.znacky(hodnota), Self.znacky(klic), "značky nesedí: \(klic) → \(hodnota)")
        }
    }

    static func znacky(_ text: String) -> [String] {
        let r = try! NSRegularExpression(pattern: "%(lld|@|d)")
        return r.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { (text as NSString).substring(with: $0.range) }
    }

    /// Anglická lokalizace je v balíčku a dává anglické texty (i množná čísla).
    func testAnglickaLokalizaceVBalicku() throws {
        let balicek = Bundle(for: Self.self)
        let en = try XCTUnwrap(balicek.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        let cs = try XCTUnwrap(balicek.path(forResource: "cs", ofType: "lproj").flatMap(Bundle.init(path:)))
        XCTAssertEqual(en.localizedString(forKey: "Uspat teď", value: nil, table: nil), "Sleep Now")
        XCTAssertEqual(cs.localizedString(forKey: "Uspat teď", value: nil, table: nil), "Uspat teď")
        let modely = en.localizedString(forKey: "%lld modelů", value: nil, table: nil)
        XCTAssertEqual(String.localizedStringWithFormat(modely, 1), "1 model")
        XCTAssertEqual(String.localizedStringWithFormat(modely, 3), "3 models")
        let modelyCs = cs.localizedString(forKey: "%lld modelů", value: nil, table: nil)
        XCTAssertEqual(String(format: modelyCs, locale: Locale(identifier: "cs"), 3), "3 modely")
    }

    /// Jádro nesmí mít český text mimo `String(localized:)` (E4). Výjimkou jsou
    /// předpony, podle kterých se čte výstup CLI — ty musí zůstat přesně jako v CLI.
    func testJadroNemaNeprelozenyText() throws {
        let cestina = try NSRegularExpression(pattern: "\"[^\"]*[áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ][^\"]*\"")
        let cteniVystupu = ["zaPrefixem(", "zaPredponou(", "range(of:", "replacingOccurrences(",
                            "hasPrefix(", "contains("]
        let slozka = korenApp.appendingPathComponent("Jadro")
        var nalezy: [String] = []
        for soubor in try FileManager.default.contentsOfDirectory(atPath: slozka.path) where soubor.hasSuffix(".swift") {
            let text = try String(contentsOf: slozka.appendingPathComponent(soubor), encoding: .utf8)
            for (i, radek) in text.components(separatedBy: "\n").enumerated() {
                let r = radek.trimmingCharacters(in: .whitespaces)
                if r.hasPrefix("//") || radek.contains("String(localized:") { continue }
                if cteniVystupu.contains(where: radek.contains) { continue }
                if cestina.firstMatch(in: radek, range: NSRange(radek.startIndex..., in: radek)) != nil {
                    nalezy.append("\(soubor):\(i + 1): \(r)")
                }
            }
        }
        XCTAssertEqual(nalezy, [], "český text v jádru patří do String(localized:, bundle: Lokalizace.balicek, …)")
    }

    /// Parametry typu `String` (titulek okna, popis, nápověda…) se do katalogu nedostanou:
    /// český literál v nich zůstane česky i v anglické aplikaci. Patří do `String(localized:)`.
    func testParametryOkenNejsouCeskeLiteraly() throws {
        let vzor = try NSRegularExpression(pattern:
            "\\b(titulek|nazev|ceka|prubeh|popis|napoveda):\\s*\"[^\"]*[a-zA-ZáčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ][^\"]*\"")
        let povolene = ["\"GitHub Enterprise Server\""]
        let slozka = korenApp.appendingPathComponent("Dormant")
        var nalezy: [String] = []
        let soubory = FileManager.default.enumerator(atPath: slozka.path)?.compactMap { $0 as? String } ?? []
        for soubor in soubory where soubor.hasSuffix(".swift") {
            let text = try String(contentsOf: slozka.appendingPathComponent(soubor), encoding: .utf8)
            for (i, radek) in text.components(separatedBy: "\n").enumerated() {
                if radek.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                if povolene.contains(where: radek.contains) { continue }
                if vzor.firstMatch(in: radek, range: NSRange(radek.startIndex..., in: radek)) != nil {
                    nalezy.append("\(soubor):\(i + 1): \(radek.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertEqual(nalezy, [], "text v parametru typu String patří do String(localized:)")
    }

    /// Test katalogu musí opravdu chytit chybějící překlad.
    func testKontrolaPrekladuNeniNaprazdno() {
        XCTAssertFalse(Self.prelozeno(nil))
        XCTAssertFalse(Self.prelozeno(["stringUnit": ["state": "new", "value": "Sleep"]]))
        XCTAssertFalse(Self.prelozeno(["stringUnit": ["state": "translated", "value": " "]]))
        XCTAssertTrue(Self.prelozeno(["stringUnit": ["state": "translated", "value": "Sleep"]]))
        let mnozne: [String: Any] = ["variations": ["plural": [
            "one": ["stringUnit": ["state": "translated", "value": "%lld day"]],
            "other": ["stringUnit": ["state": "needs_review", "value": "%lld days"]],
        ]]]
        XCTAssertFalse(Self.prelozeno(mnozne))
    }
}
