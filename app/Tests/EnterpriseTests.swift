import XCTest

// GitHub Enterprise Server (GITHUB-SPEC 3.2): adresa serveru, Client ID a servery.tsv.

final class EnterpriseTests: XCTestCase {

    func testNormalizaceAdresy() {
        XCTAssertEqual(GitHubHostitel.normalizuj(" https://GitHub.Firma.cz/ "), "github.firma.cz")
        XCTAssertEqual(GitHubHostitel.normalizuj("git.firma.cz:8443"), "git.firma.cz:8443")
        for spatne in ["github.com", "https://github.com", "api.github.com", "x.github.com", "firma",
                       "git.firma.cz/cesta", "git firma.cz", "", "file:///etc", "git.firma.cz?x=1"] {
            XCTAssertNil(GitHubHostitel.normalizuj(spatne), spatne)
        }
    }

    func testAdresyServeru() {
        let h = GitHubHostitel(nazev: "git.firma.cz", clientID: "abc123")
        XCTAssertEqual(h.web("/login/device/code").absoluteString, "https://git.firma.cz/login/device/code")
        XCTAssertEqual(h.api("/user").absoluteString, "https://git.firma.cz/api/v3/user")
        XCTAssertEqual(h.spravaPristupu.absoluteString, "https://git.firma.cz/settings/applications")
        XCTAssertEqual(GitHubHostitel.github.api("/user").absoluteString, "https://api.github.com/user")
    }

    func testSeznamServeru() throws {
        let slozka = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: slozka) }
        let s = SeznamServeru(slozka: slozka)
        XCTAssertEqual(s.nacti(), [])
        try s.pridej(adresa: "https://git.firma.cz/", clientID: " Iv1.abcdef ")
        try s.pridej(adresa: "ghe.klient.eu", clientID: "klient42")
        try s.pridej(adresa: "git.firma.cz", clientID: "nove-id")
        XCTAssertEqual(s.nacti().map(\.nazev), ["ghe.klient.eu", "git.firma.cz"])
        XCTAssertEqual(s.nacti().last?.clientID, "nove-id", "přepíše, neduplikuje")
        XCTAssertThrowsError(try s.pridej(adresa: "github.com", clientID: "x1234")) {
            XCTAssertEqual($0 as? ChybaServeru, .adresa)
        }
        XCTAssertThrowsError(try s.pridej(adresa: "git.x.cz", clientID: "a b")) {
            XCTAssertEqual($0 as? ChybaServeru, .clientID)
        }
        let prava = try FileManager.default.attributesOfItem(atPath: slozka + "/servery.tsv")[.posixPermissions] as? Int
        XCTAssertEqual(prava, 0o600)
        XCTAssertEqual(GitHubHostitel.pro("GIT.firma.cz", servery: s.nacti())?.clientID, "nove-id")
        XCTAssertEqual(GitHubHostitel.pro("github.com", servery: []), .github)
        XCTAssertNil(GitHubHostitel.pro("neznamy.cz", servery: s.nacti()))
    }
}
