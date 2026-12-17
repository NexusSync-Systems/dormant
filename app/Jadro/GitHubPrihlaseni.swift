import Foundation

// Přihlášení ke GitHubu přes Device Flow (docs/GITHUB-SPEC.md, 3.1). Uživatel potvrdí
// kód na webu GitHubu, aplikace jeho heslo nikdy nevidí a žádné tajemství neobsahuje.

/// Server, ke kterému se přihlašuje: github.com, nebo GitHub Enterprise Server (G6)
/// s vlastní OAuth aplikací, jejíž Client ID je v ~/.dormant/servery.tsv.
struct GitHubHostitel: Equatable {
    let nazev: String
    let clientID: String
    var schema = "https"

    /// Client ID je veřejné, do kódu smí.
    static let github = GitHubHostitel(nazev: "github.com", clientID: "Ov23liC5qMbmRjs55bMt")

    /// V ladicím sestavení jde aplikaci v pískovišti přesměrovat na falešný GitHub.
    static var vychozi: GitHubHostitel {
        #if DEBUG
        let p = ProcessInfo.processInfo.environment
        if p["DORMANT_TEST"] == "1", let h = p["DORMANT_TEST_GITHUB"], h.hasPrefix("127.0.0.1:") {
            return GitHubHostitel(nazev: h, clientID: "test", schema: "http")
        }
        #endif
        return github
    }

    func web(_ cesta: String) -> URL { URL(string: "\(schema)://\(nazev)\(cesta)")! }

    func api(_ cesta: String) -> URL {
        nazev == "github.com" ? URL(string: "https://api.github.com\(cesta)")! : web("/api/v3\(cesta)")
    }

    /// Kde uživatel odvolá přístup Dormantu.
    static let spravaPristupu = URL(string: "https://github.com/settings/applications")!

    var spravaPristupu: URL { web("/settings/applications") }

    /// Server pro účet na hostiteli: github.com, pískoviště, nebo Enterprise ze seznamu serverů.
    static func pro(_ nazev: String, servery: [GitHubHostitel]) -> GitHubHostitel? {
        let n = nazev.lowercased()
        if n == "github.com" { return .github }
        if n == vychozi.nazev { return vychozi }
        return servery.first { $0.nazev == n }
    }

    /// Adresa Enterprise serveru, jak ji uživatel napíše: „https://git.firma.cz/“ → „git.firma.cz“.
    /// Nil, když to není holý hostitel (s volitelným portem) nebo je to github.com.
    static func normalizuj(_ vstup: String) -> String? {
        var h = vstup.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["https://", "http://"] where h.hasPrefix(p) { h.removeFirst(p.count) }
        while h.hasSuffix("/") { h.removeLast() }
        guard h.range(of: "^[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$", options: .regularExpression) != nil,
              h.contains("."), h != "github.com", h != "api.github.com", !h.hasSuffix(".github.com")
        else { return nil }
        return h
    }

    static func platneClientID(_ id: String) -> Bool {
        id.range(of: "^[A-Za-z0-9._-]{4,80}$", options: .regularExpression) != nil
    }
}

/// ~/.dormant/servery.tsv: hostitel Enterprise serveru a Client ID jeho OAuth aplikace Dormant.
/// Píše jen aplikace; Client ID není tajemství.
struct SeznamServeru {
    let slozka: String
    private var soubor: String { slozka + "/servery.tsv" }
    private var tsv: SeznamUctu { SeznamUctu(slozka: slozka) }

    func nacti() -> [GitHubHostitel] {
        tsv.radky(soubor).compactMap { r in
            guard r.count >= 2, let h = GitHubHostitel.normalizuj(r[0]), GitHubHostitel.platneClientID(r[1])
            else { return nil }
            return GitHubHostitel(nazev: h, clientID: r[1])
        }
    }

    /// Přidá nebo přepíše server; vrátí ho, nebo vyhodí srozumitelnou chybu.
    @discardableResult
    func pridej(adresa: String, clientID: String) throws -> GitHubHostitel {
        guard let h = GitHubHostitel.normalizuj(adresa) else { throw ChybaServeru.adresa }
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard GitHubHostitel.platneClientID(id) else { throw ChybaServeru.clientID }
        let novy = GitHubHostitel(nazev: h, clientID: id)
        try tsv.zapis(soubor, (nacti().filter { $0.nazev != h } + [novy]).map { [$0.nazev, $0.clientID] })
        return novy
    }
}

enum ChybaServeru: Error, LocalizedError, Equatable {
    case adresa, clientID

    var errorDescription: String? {
        switch self {
        case .adresa: return String(localized: "Zadej adresu serveru, třeba github.firma.cz (bez cesty). Pro github.com použij Přidat účet.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .clientID: return String(localized: "Client ID vypadá jinak — zkopíruj ho z nastavení OAuth aplikace na serveru.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }
}

/// Kód, který uživatel opíše na webu GitHubu.
struct KodZarizeni: Equatable {
    let kodZarizeni: String
    let kodUzivatele: String
    let adresa: URL
    let platnost: TimeInterval
    let interval: TimeInterval
}

enum ChybaPrihlaseni: Error, LocalizedError, Equatable {
    case vyprselo
    case zamitnuto
    case sit(String)
    case github(String)

    var errorDescription: String? {
        switch self {
        case .vyprselo: return String(localized: "Kód vypršel. Zkus to znovu.", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .zamitnuto: return String(localized: "Přihlášení jsi na GitHubu zamítl(a).", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .sit(let detail): return String(localized: "GitHub neodpovídá: \(detail)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        case .github(let detail): return String(localized: "GitHub přihlášení odmítl: \(detail)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)
        }
    }
}

/// Co potřebuje okno přihlášení. Jiný způsob (třeba GitHub App) stačí dodat jako další typ.
protocol ZpusobPrihlaseni {
    var hostitel: GitHubHostitel { get }
    func vyzadejKod() async throws -> KodZarizeni
    func pockejNaToken(_ kod: KodZarizeni) async throws -> String
    func login(token: String) async throws -> String
}

struct DeviceFlow: ZpusobPrihlaseni {
    /// `workflow`: bez něj GitHub odmítne push commitu se změnou v .github/workflows.
    static let opravneni = "repo read:org workflow"

    let hostitel: GitHubHostitel
    var sit: URLSession = DeviceFlow.vychoziSit
    var cekej: (TimeInterval) async throws -> Void = {
        try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
    }

    /// Bez mezipaměti a cookies, ať se odpověď s tokenem nikam neuloží.
    static let vychoziSit: URLSession = {
        let k = URLSessionConfiguration.ephemeral
        k.urlCache = nil
        k.httpShouldSetCookies = false
        k.timeoutIntervalForRequest = 20
        return URLSession(configuration: k, delegate: BezPresmerovani(), delegateQueue: nil)
    }()

    func vyzadejKod() async throws -> KodZarizeni {
        struct Odpoved: Decodable {
            let device_code, user_code, verification_uri: String?
            let expires_in, interval: Double?
            let error, error_description: String?
        }
        let o: Odpoved = try await posli("/login/device/code", [
            "client_id": hostitel.clientID, "scope": Self.opravneni,
        ])
        guard let kod = o.device_code, let uzivatele = o.user_code else {
            throw ChybaPrihlaseni.github(o.error_description ?? o.error ?? String(localized: "nečekaná odpověď", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        // Otevřít se smí jen stránka téhož serveru, ať odpověď nemůže uživatele poslat jinam.
        var adresa = hostitel.web("/login/device")
        if let u = o.verification_uri.flatMap(URL.init(string:)),
           u.scheme == adresa.scheme, u.host == adresa.host, u.port == adresa.port { adresa = u }
        return KodZarizeni(kodZarizeni: kod, kodUzivatele: uzivatele, adresa: adresa,
                           platnost: o.expires_in ?? 900, interval: max(o.interval ?? 5, 1))
    }

    func pockejNaToken(_ kod: KodZarizeni) async throws -> String {
        struct Odpoved: Decodable {
            let access_token, error, error_description: String?
            let interval: Double?
        }
        var interval = kod.interval
        let konec = Date().addingTimeInterval(kod.platnost)
        while Date() < konec {
            try await cekej(interval)
            let o: Odpoved
            do {
                o = try await posli("/login/oauth/access_token", [
                    "client_id": hostitel.clientID, "device_code": kod.kodZarizeni,
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                ])
            } catch ChybaPrihlaseni.sit {
                continue    // krátký výpadek sítě nesmí shodit rozdělané přihlášení
            }
            if let token = o.access_token, !token.isEmpty { return token }
            switch o.error {
            case "authorization_pending": continue
            case "slow_down": interval = max(interval + 5, o.interval ?? 0)
            case "expired_token": throw ChybaPrihlaseni.vyprselo
            case "access_denied": throw ChybaPrihlaseni.zamitnuto
            default: throw ChybaPrihlaseni.github(o.error_description ?? o.error ?? String(localized: "nečekaná odpověď", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
            }
        }
        throw ChybaPrihlaseni.vyprselo
    }

    func login(token: String) async throws -> String {
        struct Odpoved: Decodable { let login: String }
        var z = URLRequest(url: hostitel.api("/user"))
        z.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        z.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        z.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let login = (try await proved(z) as Odpoved).login
        // Login jde do ucty.tsv a do názvu položky v Klíčence.
        guard SeznamUctu.platny(login) else { throw ChybaPrihlaseni.github(String(localized: "neplatné jméno účtu", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) }
        return login
    }

    private func posli<T: Decodable>(_ cesta: String, _ pole: [String: String]) async throws -> T {
        var z = URLRequest(url: hostitel.web(cesta))
        z.httpMethod = "POST"
        z.setValue("application/json", forHTTPHeaderField: "Accept")
        z.setValue("application/json", forHTTPHeaderField: "Content-Type")
        z.httpBody = try JSONEncoder().encode(pole)
        return try await proved(z)
    }

    private func proved<T: Decodable>(_ zadost: URLRequest) async throws -> T {
        var z = zadost
        let verze = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        z.setValue("Dormant/\(verze ?? "0")", forHTTPHeaderField: "User-Agent")
        let data: Data, odpoved: URLResponse
        do {
            (data, odpoved) = try await sit.data(for: z)
        } catch {
            try Task.checkCancellation()
            throw ChybaPrihlaseni.sit(error.localizedDescription)
        }
        let kod = (odpoved as? HTTPURLResponse)?.statusCode ?? 0
        if kod >= 500 || kod == 429 { throw ChybaPrihlaseni.sit(String(localized: "kód \(kod)", bundle: Lokalizace.balicek, locale: Lokalizace.locale)) }
        // Chybu Device Flow GitHub posílá jako JSON, i s kódem 4xx.
        guard let vysledek = try? JSONDecoder().decode(T.self, from: data) else {
            throw ChybaPrihlaseni.github(String(localized: "kód \(kod)", bundle: Lokalizace.balicek, locale: Lokalizace.locale))
        }
        return vysledek
    }
}

/// Token ani kód se nesmí dostat na jiný server.
private final class BezPresmerovani: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
