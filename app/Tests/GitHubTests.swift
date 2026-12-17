import XCTest
import SwiftUI

// GitHub účty (docs/GITHUB-SPEC.md, 8.2): Device Flow proti falešným odpovědím,
// seznam účtů a Klíčenka. Na skutečný GitHub se nesahá.

/// Odpovídá místo sítě připravenými odpověďmi podle cesty.
private final class FalesnaSit: URLProtocol {
    static var odpovedi: [String: [(Int, String)]] = [:]
    static var dotazy: [URLRequest] = []

    static func session() -> URLSession {
        odpovedi = [:]; dotazy = []
        let k = URLSessionConfiguration.ephemeral
        k.protocolClasses = [FalesnaSit.self]
        return URLSession(configuration: k)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.dotazy.append(request)
        let cesta = request.url!.path
        guard var fronta = Self.odpovedi[cesta], !fronta.isEmpty else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let (kod, telo) = fronta.removeFirst()
        Self.odpovedi[cesta] = fronta
        if kod == 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        let o = HTTPURLResponse(url: request.url!, statusCode: kod, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: o, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(telo.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class FalesneTokeny: UlozisteTokenu {
    var tokeny: [String: String] = [:]
    var chyba: Error?
    func uloz(token: String, ucet: String) throws {
        if let chyba { throw chyba }
        tokeny[ucet] = token
    }
    func smaz(ucet: String) throws {
        if let chyba { throw chyba }
        tokeny[ucet] = nil
    }
}

/// Přihlášení, které čeká, dokud ho test nezruší.
private struct NekonecnePrihlaseni: ZpusobPrihlaseni {
    let hostitel = GitHubHostitel.github
    func vyzadejKod() async throws -> KodZarizeni { GitHubTests.kod }
    func pockejNaToken(_ kod: KodZarizeni) async throws -> String {
        try? await Task.sleep(nanoseconds: 60_000_000_000)
        return "pozdni"     // jako by uživatel potvrdil kód až po zavření okna
    }
    func login(token: String) async throws -> String { "ja" }
}

@MainActor
final class GitHubTests: XCTestCase {
    nonisolated static let kod = KodZarizeni(
        kodZarizeni: "d", kodUzivatele: "WDJB-MJHT",
        adresa: URL(string: "https://github.com/login/device")!, platnost: 900, interval: 5)

    private var slozka: URL!
    private var cekani: [TimeInterval] = []
    private let tokeny = FalesneTokeny()
    private let cestaToken = "/login/oauth/access_token"

    override func setUpWithError() throws {
        slozka = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-github-" + UUID().uuidString)
        try FileManager.default.createDirectory(
            at: slozka.appendingPathComponent(".dormant"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: slozka) }

    private func flow() -> DeviceFlow {
        DeviceFlow(hostitel: .github, sit: FalesnaSit.session(), cekej: { [weak self] s in
            await MainActor.run { self?.cekani.append(s) }
        })
    }

    /// Místo skutečného příkazu skript, který vypíše daný JSON.
    private func spravce(vypis: String = #"{"accounts": []}"#) throws -> SpravceUctu {
        let bin = slozka.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let skript = bin.appendingPathComponent("dormant")
        try "#!/bin/bash\ncat <<'J'\n\(vypis)\nJ\n".write(to: skript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: skript.path)
        return SpravceUctu(cli: DormantCLI(domov: slozka.path), tokeny: tokeny)
    }

    private func soubor(_ nazev: String) -> String {
        (try? String(contentsOf: slozka.appendingPathComponent(".dormant/" + nazev), encoding: .utf8)) ?? ""
    }

    private func zapis(_ nazev: String, _ text: String) throws {
        try text.write(to: slozka.appendingPathComponent(".dormant/" + nazev), atomically: true, encoding: .utf8)
    }

    private func ocekavej<T>(_ chyba: ChybaPrihlaseni, _ prace: () async throws -> T) async {
        do { _ = try await prace(); XCTFail("mělo skončit chybou \(chyba)") }
        catch { XCTAssertEqual(error as? ChybaPrihlaseni, chyba) }
    }

    // MARK: - Device Flow

    func testKodSeVyzadaSPravymiOpravnenimi() async throws {
        let f = flow()
        FalesnaSit.odpovedi["/login/device/code"] = [(200, #"{"device_code":"d","user_code":"WDJB-MJHT","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#)]
        let kod = try await f.vyzadejKod()
        XCTAssertEqual(kod, Self.kod)
        XCTAssertEqual(FalesnaSit.dotazy.first?.url?.absoluteString, "https://github.com/login/device/code")
        XCTAssertEqual(DeviceFlow.opravneni, "repo read:org workflow")
    }

    func testAdresaZCizihoServeruSeNeotevre() async throws {
        let f = flow()
        FalesnaSit.odpovedi["/login/device/code"] = [(200, #"{"device_code":"d","user_code":"A","verification_uri":"https://zly.example/login/device"}"#)]
        let kod = try await f.vyzadejKod()
        XCTAssertEqual(kod.adresa, Self.kod.adresa)
    }

    func testCekaniSlowDownAVypadekSite() async throws {
        let f = flow()
        FalesnaSit.odpovedi[cestaToken] = [
            (200, #"{"error":"authorization_pending"}"#),
            (200, #"{"error":"slow_down","interval":12}"#),
            (0, ""),
            (502, "oops"),
            (200, #"{"access_token":"ghp_x"}"#),
        ]
        let token = try await f.pockejNaToken(Self.kod)
        XCTAssertEqual(token, "ghp_x")
        XCTAssertEqual(cekani, [5, 5, 12, 12, 12])
    }

    func testVyprseniAZamitnuti() async {
        let f = flow()
        FalesnaSit.odpovedi[cestaToken] = [(200, #"{"error":"expired_token"}"#), (200, #"{"error":"access_denied"}"#),
                                           (200, #"{"error":"device_flow_disabled","error_description":"vypnuto"}"#)]
        await ocekavej(.vyprselo) { try await f.pockejNaToken(Self.kod) }
        await ocekavej(.zamitnuto) { try await f.pockejNaToken(Self.kod) }
        await ocekavej(.github("vypnuto")) { try await f.pockejNaToken(Self.kod) }
        let prosly = KodZarizeni(kodZarizeni: "d", kodUzivatele: "A", adresa: Self.kod.adresa, platnost: 0, interval: 5)
        await ocekavej(.vyprselo) { try await f.pockejNaToken(prosly) }
    }

    func testLoginJdeJenNaApiANesmyslneJmenoSeOdmitne() async throws {
        let f = flow()
        FalesnaSit.odpovedi["/user"] = [(200, #"{"login":"ja"}"#), (200, #"{"login":"a\tb"}"#), (401, #"{"message":"Bad"}"#)]
        let login = try await f.login(token: "ghp_x")
        XCTAssertEqual(login, "ja")
        XCTAssertEqual(FalesnaSit.dotazy.first?.url?.absoluteString, "https://api.github.com/user")
        await ocekavej(.github("neplatné jméno účtu")) { try await f.login(token: "ghp_x") }
        await ocekavej(.github("kód 401")) { try await f.login(token: "ghp_x") }
    }

    func testZruseniUctuNeprida() async throws {
        let s = try spravce()
        let p = PrubehPrihlaseni(zpusob: NekonecnePrihlaseni(), ucty: s)
        p.zacni()
        while p.krok == .pripravuji { await Task.yield() }
        XCTAssertEqual(p.krok, .cekam(Self.kod))
        p.zrus()
        await p.dokonceno()
        XCTAssertTrue(s.ucty.isEmpty)
        XCTAssertTrue(tokeny.tokeny.isEmpty)
    }

    // MARK: - Účty

    func testPridaniOvereniAOdhlaseni() async throws {
        let s = try spravce(vypis: #"{"accounts":[{"host":"github.com","login":"ja","name":"Já","avatarUrl":"https://x/a.png","state":"ok","background":true,"orgs":["spolek"]}]}"#)
        try await s.pridej(hostitel: "github.com", login: "ja", token: "ghp_x")
        XCTAssertEqual(tokeny.tokeny, ["github.com/ja": "ghp_x"])
        XCTAssertEqual(soubor("ucty.tsv"), "github.com\tja\tok\t1\n")
        XCTAssertEqual(s.ucty.first?.stav, .vPoradku)
        XCTAssertEqual(s.ucty.first?.organizace, ["spolek"])

        // stejný účet podruhé jen vymění token
        try await s.pridej(hostitel: "github.com", login: "JA", token: "ghp_y")
        XCTAssertEqual(tokeny.tokeny, ["github.com/ja": "ghp_y"])
        XCTAssertEqual(s.ucty.count, 1)

        try s.nastavAutomat(s.ucty[0], false)
        XCTAssertEqual(soubor("ucty.tsv"), "github.com\tja\tok\t0\n")
        XCTAssertEqual(s.ucty.first?.proAutomat, false)

        try zapis("prirazeni.tsv", "/a\tgithub.com/ja\tauto\n/b\tgithub.com/firma\trucne\n")
        try zapis("organizace.tsv", "github.com/ja\tspolek\ngithub.com/firma\tspolek\n")
        try s.odhlas(s.ucty[0])
        XCTAssertTrue(s.ucty.isEmpty && tokeny.tokeny.isEmpty)
        XCTAssertEqual(soubor("ucty.tsv"), "")
        XCTAssertEqual(soubor("prirazeni.tsv"), "/b\tgithub.com/firma\trucne\n")
        XCTAssertEqual(soubor("organizace.tsv"), "github.com/firma\tspolek\n")
        for f in try FileManager.default.contentsOfDirectory(atPath: slozka.path + "/.dormant") {
            XCTAssertFalse(soubor(f).contains("ghp_"), "token v \(f)")
        }
    }

    func testChybaKlicenkyUcetNeprida() async throws {
        let s = try spravce()
        tokeny.chyba = ChybaKlicenky.chybiNastroj
        do { try await s.pridej(hostitel: "github.com", login: "ja", token: "x"); XCTFail("mělo selhat") } catch {}
        XCTAssertEqual(soubor("ucty.tsv"), "")
        XCTAssertTrue(s.ucty.isEmpty)
    }

    func testOdvolanyTokenUpozorniJednouAVypadekNic() async throws {
        try zapis("ucty.tsv", "github.com\tja\tok\t1\n")
        func vypis(_ stav: String) -> String { #"{"accounts":[{"host":"github.com","login":"ja","state":"\#(stav)"}]}"# }
        var upozorneni = 0
        for (stav, ocekavano, radek) in [("offline", 0, "ok"), ("rate_limited", 0, "ok"), ("no_token", 0, "ok"),
                                         ("login_required", 1, "login_required"), ("login_required", 1, "login_required"),
                                         ("offline", 1, "login_required"), ("ok", 1, "ok")] {
            let s = try spravce(vypis: vypis(stav))
            s.priOdhlaseni = { _ in upozorneni += 1 }
            await s.obnov()
            XCTAssertEqual(upozorneni, ocekavano, stav)
            XCTAssertEqual(soubor("ucty.tsv"), "github.com\tja\t\(radek)\t1\n", stav)
        }
    }

    // MARK: - Klíčenka (vlastní služba, po testu se uklidí)

    func testKlicenkaUloziNahradiASmaze() throws {
        let k = Klicenka(sluzba: "eu.nexusstack.dormant.test-" + UUID().uuidString, nastroj: "/bin/echo")
        defer { try? k.smaz(ucet: "github.com/ja") }
        try k.uloz(token: "prvni", ucet: "github.com/ja")
        XCTAssertEqual(try k.precti(ucet: "github.com/ja"), "prvni")
        try k.uloz(token: "druhy", ucet: "github.com/ja")
        XCTAssertEqual(try k.precti(ucet: "github.com/ja"), "druhy")
        try k.smaz(ucet: "github.com/ja")
        XCTAssertThrowsError(try k.precti(ucet: "github.com/ja"))
        XCTAssertNoThrow(try k.smaz(ucet: "github.com/ja"), "druhé smazání nevadí")
        XCTAssertThrowsError(try Klicenka(nastroj: "/neni").uloz(token: "x", ucet: "a/b"))
    }

    // MARK: - Pohledy

    private func vykresli<V: View>(_ pohled: V) {
        let h = NSHostingView(rootView: pohled)
        h.frame = NSRect(x: 0, y: 0, width: 500, height: 440)
        h.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(h.fittingSize.height, 0)
    }

    func testPohledySeVykresli() async throws {
        try zapis("ucty.tsv", "github.com\tja\tok\t1\ngithub.com\tfirma\tlogin_required\t0\n")
        let store = StavStore(cli: DormantCLI(domov: slozka.path), pamet: PametVPameti(), tokeny: tokeny)
        XCTAssertEqual(store.ucty.ucty.map(\.stav), [.overuji, .prihlasit])
        vykresli(GitHubZalozka(store: store))
        vykresli(UcetProuzek(store: store))
        vykresli(UvodGitHub(store: store, dal: {}))
        vykresli(StitekUctu(store: store, projekt: Projekt(name: "a", path: "/a", state: .aktivni, account: "github.com/ja")))

        // Okno ve stavu „připravuji“ spustí přihlášení samo (onAppear). Kdyby šlo přes falešnou
        // síť, mohly by odejít dva dotazy na jednu připravenou odpověď a druhý by dostal
        // „offline“ — podle toho, jestli onAppear stihne proběhnout. Proto tenhle stav kreslí
        // přihlášení, které síť nepotřebuje, a chyba se kreslí až po skončení přihlášení.
        let pripravuji = PrubehPrihlaseni(zpusob: NekonecnePrihlaseni(), ucty: store.ucty)
        vykresli(PrihlaseniPohled(prubeh: pripravuji, zavrit: {}))
        pripravuji.zrus()

        let f = flow()
        FalesnaSit.odpovedi["/login/device/code"] = [(200, #"{"error":"x","error_description":"nejde"}"#)]
        let p = PrubehPrihlaseni(zpusob: f, ucty: store.ucty)
        p.zacni()
        await p.dokonceno()
        XCTAssertEqual(p.krok, .chyba("GitHub přihlášení odmítl: nejde"))
        XCTAssertEqual(FalesnaSit.dotazy.count, 1, "přihlášení se má spustit jen jednou")
        vykresli(PrihlaseniPohled(prubeh: p, zavrit: {}))
        XCTAssertEqual(FalesnaSit.dotazy.count, 1, "okno s chybou nesmí přihlášení spustit znovu")
    }
}
