import Foundation

// Model výstupu `dormant stav --json`.
//
// Dekóduje se záměrně tolerantně: chybějící pole dostanou výchozí hodnotu,
// neznámý `state` se zachová jako `.neznamy`, a projekt, který se nepodaří
// přečíst, se přeskočí místo toho, aby shodil celý stav. Rozhraní CLI se smí
// rozšiřovat (pole se jen přidávají), takže aplikace nesmí být na pořadí ani
// na úplnosti polí závislá.

/// Stav projektu, jak ho hlásí CLI v poli `state`.
enum StavProjektu: Equatable, Hashable {
    case aktivni        // active
    case brzy           // soon
    case zastaraly      // stale
    case chraneny       // protected
    case spi            // asleep
    case neznamy(String)

    init(raw: String?) {
        switch raw {
        case "active": self = .aktivni
        case "soon": self = .brzy
        case "stale": self = .zastaraly
        case "protected": self = .chraneny
        case "asleep": self = .spi
        default: self = .neznamy(raw ?? "")
        }
    }

    /// Hodnota, kterou posílá CLI.
    var raw: String {
        switch self {
        case .aktivni: return "active"
        case .brzy: return "soon"
        case .zastaraly: return "stale"
        case .chraneny: return "protected"
        case .spi: return "asleep"
        case .neznamy(let s): return s
        }
    }

    var nazev: String {
        switch self {
        case .aktivni: return String(localized: "Aktivní", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .brzy: return String(localized: "Brzy uspím", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .zastaraly: return String(localized: "Brzy uspím", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .chraneny: return String(localized: "Chráněný", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .spi: return String(localized: "Spí", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .neznamy: return String(localized: "Neznámý", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }

    var jeNeznamy: Bool {
        if case .neznamy = self { return true }
        return false
    }
}

/// Nastavení, se kterým CLI stav spočítalo. Aplikace config sama nečte —
/// hodnoty bere odsud a zapisuje je přes `ZapisConfigu`.
struct Nastaveni: Equatable {
    var staleDays: Int = 30
    var warnDays: Int = 3
    var quarantineDays: Int = 7
    var aiSummary: Bool = true
    var roots: [String] = []
    var autoApply: Bool = true
    var notify: Bool = true
    /// `null`, když je v configu místo čísla překlep.
    var preciousMaxMB: Int?
    var exclude: [String] = []
    var ollamaUrl: String = ""
    /// Prázdné = „automaticky“, tedy první dostupný model.
    var ollamaModel: String = ""
    /// Prázdné = poznámky v Obsidianu vypnuté.
    var obsidianDir: String = ""
    /// Jazyk hlášek příkazu (`cs`/`en`) a volba z configu (`auto`/`cs`/`en`).
    /// Starší CLI pole nemá; pak `nil`.
    var language: String?
    var languageSetting: String?
}

/// Výstup `dormant modely` — stav Ollamy a modely, které jde použít.
/// Pravidla (přeskakování `embed` modelů) jsou v CLI, aplikace je nekopíruje.
struct StavOllamy: Equatable {
    struct InfoModelu: Equatable, Decodable {
        var name: String
        var sizeGB: Double
        var fits: Bool
    }

    var url: String = ""
    var bezi: Bool = false
    var modely: [String] = []
    var chyba: String?
    /// Paměť Macu v GB (`memoryGB`), když ji CLI zjistí.
    var pametGB: Double?
    /// Co by vybralo „automaticky“ (`auto`) — rozhoduje CLI.
    var automaticky: String?
    /// Doporučené modely pro paměť tohoto Macu (`recommended`).
    var doporucene: [String] = []
    /// Velikost a jestli se model vejde do paměti (`modelInfo`).
    var infoModelu: [InfoModelu] = []

    static func zJSON(_ data: Data) throws -> StavOllamy {
        try JSONDecoder().decode(StavOllamy.self, from: data)
    }
}

/// Čím je projekt chráněný. Zrušit jde jen ochranu ze seznamu
/// (`~/.dormant/chranene.txt`) — ostatní se mění v projektu nebo v configu.
enum DuvodOchrany: Equatable {
    case seznam        // list — chranene.txt, jde zrušit přes `odchran`
    case souborKeep    // keep — .dormant-keep v projektu
    case vzor          // pattern — PROTECT v configu
    case jiny(String)

    init?(raw: String?) {
        switch raw {
        case "list": self = .seznam
        case "keep": self = .souborKeep
        case "pattern": self = .vzor
        case .some(let s) where !s.isEmpty: self = .jiny(s)
        default: return nil
        }
    }

    /// Jde ochranu zrušit z aplikace?
    var jdeZrusit: Bool { self == .seznam }

    var popis: String {
        switch self {
        case .seznam: return String(localized: "ze seznamu chráněných", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .souborKeep: return String(localized: "soubor .dormant-keep v projektu", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .vzor: return String(localized: "odpovídá vzoru v PROTECT", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .jiny(let s): return s
        }
    }
}

/// Jeden projekt ve složce s projekty.
struct Projekt: Equatable, Identifiable {
    var name: String
    var path: String
    var state: StavProjektu
    var idleDays: Int?
    var sleepsInDays: Int?
    var sizeKB: Int?
    /// Velikost spícího projektu před uspáním (cedulky před 1.7 ji nemají).
    var originalKB: Int?
    var url: String?
    var lastActivity: Date?
    var sleptAt: Date?
    var inQuarantine: Bool = false
    var quarantineUntil: Date?
    var summaryPath: String?
    var protectedBy: DuvodOchrany?
    /// GitHub účet projektu jako „hostitel/login“, když ho jde určit bez dotazu na GitHub.
    var account: String?

    /// Cesta je jediné opravdu povinné pole — identifikuje projekt napříč obnovami.
    var id: String { path }

    /// Adresa repozitáře na webu (z `url`, které je ve formátu pro git).
    var webovaAdresa: URL? {
        guard var s = url, !s.isEmpty else { return nil }
        if s.hasSuffix(".git") { s = String(s.dropLast(4)) }
        if s.hasPrefix("git@") {
            s = s.replacingOccurrences(of: ":", with: "/")
                 .replacingOccurrences(of: "git@", with: "https://")
        }
        guard s.hasPrefix("http") else { return nil }
        return URL(string: s)
    }
}

/// Celý výstup `dormant stav --json`.
struct Stav: Equatable {
    var version: String = ""
    var generatedAt: Date?
    var settings = Nastaveni()
    var quarantineKB: Int = 0
    /// Kolik místa spící projekty uvolnily (bez toho, co ještě drží karanténa).
    var freedKB: Int?
    var projects: [Projekt] = []
}

// MARK: - Tolerantní dekódování

/// Obal, který místo vyhození chyby vrátí `nil`, takže vadný prvek
/// v poli nezahodí celé pole.
private struct Volne<T: Decodable>: Decodable {
    let hodnota: T?
    init(from dekoder: Decoder) throws {
        hodnota = try? T(from: dekoder)
    }
}

private extension KeyedDecodingContainer {
    /// Hodnota, nebo výchozí, když pole chybí, je `null` nebo má jiný typ.
    func hodnota<T: Decodable>(_ klic: Key, _ vychozi: T) -> T {
        guard let v = try? decodeIfPresent(T.self, forKey: klic) else { return vychozi }
        return v ?? vychozi
    }

    func volitelna<T: Decodable>(_ typ: T.Type, _ klic: Key) -> T? {
        guard let v = try? decodeIfPresent(T.self, forKey: klic) else { return nil }
        return v
    }

    /// Unixové sekundy na `Date`; `null` i nesmysl dají `nil`.
    func cas(_ klic: Key) -> Date? {
        guard let s: Double = volitelna(Double.self, klic), s > 0 else { return nil }
        return Date(timeIntervalSince1970: s)
    }

    /// Pole, které přeskočí prvky, jež se nepodařilo dekódovat.
    func volnePole<T: Decodable>(_ typ: T.Type, _ klic: Key) -> [T] {
        let obaly: [Volne<T>] = hodnota(klic, [])
        return obaly.compactMap { $0.hodnota }
    }
}

extension Nastaveni: Decodable {
    enum CodingKeys: String, CodingKey {
        case staleDays, warnDays, quarantineDays, aiSummary, roots
        case autoApply, notify, preciousMaxMB, exclude
        case ollamaUrl, ollamaModel, obsidianDir
        case language, languageSetting
    }

    init(from dekoder: Decoder) throws {
        let k = try dekoder.container(keyedBy: CodingKeys.self)
        self.init()
        staleDays = k.hodnota(.staleDays, 30)
        warnDays = k.hodnota(.warnDays, 3)
        quarantineDays = k.hodnota(.quarantineDays, 7)
        aiSummary = k.hodnota(.aiSummary, true)
        roots = k.volnePole(String.self, .roots)
        autoApply = k.hodnota(.autoApply, true)
        notify = k.hodnota(.notify, true)
        preciousMaxMB = k.volitelna(Int.self, .preciousMaxMB)
        exclude = k.volnePole(String.self, .exclude)
        ollamaUrl = k.hodnota(.ollamaUrl, "")
        ollamaModel = k.hodnota(.ollamaModel, "")
        obsidianDir = k.hodnota(.obsidianDir, "")
        language = k.volitelna(String.self, .language)
        languageSetting = k.volitelna(String.self, .languageSetting)
    }
}

extension Projekt: Decodable {
    enum CodingKeys: String, CodingKey {
        case name, path, state, idleDays, sleepsInDays, sizeKB, originalKB
        case url, lastActivity, sleptAt, inQuarantine, quarantineUntil, summaryPath
        case protectedBy, account
    }

    init(from dekoder: Decoder) throws {
        let k = try dekoder.container(keyedBy: CodingKeys.self)
        let cesta: String = k.hodnota(.path, "")
        guard !cesta.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .path, in: k, debugDescription: "projekt bez cesty")
        }
        path = cesta
        let jmeno: String = k.hodnota(.name, "")
        name = jmeno.isEmpty ? (cesta as NSString).lastPathComponent : jmeno
        state = StavProjektu(raw: k.volitelna(String.self, .state))
        idleDays = k.volitelna(Int.self, .idleDays)
        sleepsInDays = k.volitelna(Int.self, .sleepsInDays)
        sizeKB = k.volitelna(Int.self, .sizeKB)
        originalKB = k.volitelna(Int.self, .originalKB)
        url = k.volitelna(String.self, .url)
        lastActivity = k.cas(.lastActivity)
        sleptAt = k.cas(.sleptAt)
        inQuarantine = k.hodnota(.inQuarantine, false)
        quarantineUntil = k.cas(.quarantineUntil)
        summaryPath = k.volitelna(String.self, .summaryPath)
        protectedBy = DuvodOchrany(raw: k.volitelna(String.self, .protectedBy))
        account = k.volitelna(String.self, .account)
    }
}

extension Stav: Decodable {
    enum CodingKeys: String, CodingKey {
        case version, generatedAt, settings, quarantineKB, freedKB, projects
    }

    init(from dekoder: Decoder) throws {
        let k = try dekoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = k.hodnota(.version, "")
        generatedAt = k.cas(.generatedAt)
        settings = k.hodnota(.settings, Nastaveni())
        quarantineKB = k.hodnota(.quarantineKB, 0)
        freedKB = k.volitelna(Int.self, .freedKB)
        projects = k.volnePole(Projekt.self, .projects)
    }

    /// Načte stav z výstupu CLI.
    static func zJSON(_ data: Data) throws -> Stav {
        try JSONDecoder().decode(Stav.self, from: data)
    }
}

// MARK: - Rozdělení do sekcí podle zadání (5.2)

extension Stav {
    /// „Brzy uspím“ — `soon` i `stale`, nejdřív to, co se uspí nejdřív.
    var brzyKUspani: [Projekt] {
        projects.filter { $0.state == .brzy || $0.state == .zastaraly }
            .sorted { a, b in
                let x = a.sleepsInDays ?? -1, y = b.sleepsInDays ?? -1
                return x == y ? a.name.localizedStandardCompare(b.name) == .orderedAscending : x < y
            }
    }

    /// „Spí“ — naposledy uspané nahoře.
    var spici: [Projekt] {
        projects.filter { $0.state == .spi }
            .sorted { ($0.sleptAt ?? .distantPast) > ($1.sleptAt ?? .distantPast) }
    }

    /// „Aktivní“ — nejdéle nečinné nahoře.
    var aktivni: [Projekt] {
        projects.filter { $0.state == .aktivni }
            .sorted { ($0.idleDays ?? 0) > ($1.idleDays ?? 0) }
    }

    var chranene: [Projekt] {
        projects.filter { $0.state == .chraneny }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Projekty se stavem, který tahle verze aplikace nezná.
    var neznameStavy: [Projekt] {
        projects.filter { $0.state.jeNeznamy }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Bdělé = všechno, co nespí.
    var pocetBdelych: Int { projects.filter { $0.state != .spi }.count }
    var pocetSpicich: Int { projects.filter { $0.state == .spi }.count }

    /// Počet vedle ikony v liště (5.1).
    var pocetKUspani: Int { brzyKUspani.count }
}


extension StavOllamy: Decodable {
    enum CodingKeys: String, CodingKey {
        case url, running, models, error, memoryGB, auto, recommended, modelInfo
    }

    init(from dekoder: Decoder) throws {
        let k = try dekoder.container(keyedBy: CodingKeys.self)
        self.init()
        url = k.hodnota(.url, "")
        bezi = k.hodnota(.running, false)
        modely = k.volnePole(String.self, .models)
        chyba = k.volitelna(String.self, .error)
        pametGB = k.volitelna(Double.self, .memoryGB)
        automaticky = k.volitelna(String.self, .auto)
        doporucene = k.volnePole(String.self, .recommended)
        infoModelu = k.volnePole(InfoModelu.self, .modelInfo)
    }
}
