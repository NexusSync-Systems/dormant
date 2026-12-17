import XCTest
import SwiftUI

// `dormant uspi --zkouska --json` (GITHUB-SPEC 5.3). Fixtures plan-*.json jsou
// skutečné výstupy z `KEEP=1 bash tests/test_github.sh` s cestami za /Users/test.

final class BlokaceTests: XCTestCase {

    private func plan(_ nazev: String, kod: Int32) throws -> PlanUspani {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: "json"),
                              "chybí fixture \(nazev).json")
        return try PlanUspani.zJSON(try Data(contentsOf: u), kod: kod)
    }

    func testProjektKteryJdeUspat() throws {
        let p = try plan("plan-jde", kod: 0)
        XCTAssertTrue(p.jdeUspat)
        XCTAssertEqual(p.nazev, "soukrome")
        XCTAssertEqual(p.vetev, "main")
        XCTAssertEqual(p.klice, [".env"])
        XCTAssertTrue(p.blokace.isEmpty)
        XCTAssertNil(p.odeslani)
        XCTAssertEqual(p.radky.map(\.popis), ["celkem na disku", "build/závislosti", "kód + .git", "lokální soubory"])
        XCTAssertEqual(p.radky.last?.poznamka, "do trezoru")
        XCTAssertNil(p.karantena, "karanténa 0 dní se neukazuje")
    }

    func testNepushnuteVetveJdePushnout() throws {
        let p = try plan("plan-nepushnute", kod: 2)
        XCTAssertFalse(p.jdeUspat)
        XCTAssertEqual(p.blokace.compactMap(\.data?.branch), ["main", "nova"])
        XCTAssertEqual(p.blokace.compactMap(\.data?.commits), [1, 2])
        XCTAssertEqual(p.blokace.last?.data?.tags, ["v1"])
        XCTAssertEqual(p.duvody.count, 3)
        let r = try XCTUnwrap(ReseniBlokaci.pro(p.blokace))
        XCTAssertEqual(r.prepinace, ["--pushnout"])
        XCTAssertEqual(r.popisTlacitka, "Pushnout a uspat…")
        XCTAssertNil(RadaKBlokaci.pro(p.blokace))
    }

    func testZkouskaPushnutiRikaCoOdejde() throws {
        let p = try plan("plan-pushnout", kod: 0)
        XCTAssertTrue(p.jdeUspat)
        let o = try XCTUnwrap(p.odeslani)
        XCTAssertEqual(o.branches.map(\.name), ["main", "nova"])
        XCTAssertEqual(o.branches.last?.commits, 2)
        XCTAssertEqual(o.tags, ["v1"])
        XCTAssertNil(o.backupBranch)
    }

    func testRozdelanaPraceDoZalozniVetve() throws {
        let b = try plan("plan-rozdelane", kod: 2)
        XCTAssertEqual(b.blokace.first?.data?.files, [" M .gitignore", "?? novy.txt"])
        XCTAssertEqual(ReseniBlokaci.pro(b.blokace)?.prepinace, ["--zalozni-vetev"])

        let p = try plan("plan-zaloha", kod: 0)
        let o = try XCTUnwrap(p.odeslani)
        XCTAssertTrue(o.backupBranch?.hasPrefix("dormant/zaloha-") == true)
        XCTAssertEqual(o.backupFiles, ["M .gitignore", "A novy.txt"])
        XCTAssertTrue(o.branches.isEmpty)
    }

    func testNalezTajemstviNejdeObejit() throws {
        let p = try plan("plan-tajemstvi", kod: 2)
        XCTAssertFalse(p.jdeUspat)
        XCTAssertEqual(p.blokace.first?.code, "secret")
        XCTAssertEqual(p.blokace.first?.data?.file, "nastaveni.py")
        XCTAssertEqual(p.blokace.first?.data?.line, 2)
        XCTAssertTrue(p.blokace.first?.jeNalez == true)
        XCTAssertNil(ReseniBlokaci.pro(p.blokace), "na nález se nenabízí žádné „přesto pushnout“")
        XCTAssertFalse(p.duvody.joined().contains("AKIAQQ"), "hodnota tajemství nesmí být ve výstupu")
    }

    func testMapovaniKoduNaAkce() {
        func b(_ k: String...) -> [Blokace] { k.map { Blokace(code: $0, text: $0) } }
        XCTAssertEqual(ReseniBlokaci.pro(b("unpushed_branch", "dirty"))?.prepinace, ["--pushnout", "--zalozni-vetev"])
        XCTAssertEqual(ReseniBlokaci.pro(b("unpushed_tag"))?.popisTlacitka, "Pushnout a uspat…")
        XCTAssertEqual(ReseniBlokaci.pro(b("dirty", "unpushed_tag"))?.popisTlacitka, "Pushnout, zálohovat a uspat…")
        // Jediná blokace, kterou nejde vyřešit, znamená žádnou akci — nic se nepošle.
        for jina in ["stash", "worktree", "nested_repo", "submodule", "lfs", "too_large", "no_remote",
                     "detached", "fetch_failed", "no_access", "protected", "push_rejected"] {
            XCTAssertNil(ReseniBlokaci.pro(b("unpushed_branch", jina)), jina)
        }
        XCTAssertNil(ReseniBlokaci.pro([]))
        XCTAssertEqual(RadaKBlokaci.pro(b("fetch_failed", "login_required")), .prihlasit)
        XCTAssertEqual(RadaKBlokaci.pro(b("no_access")), .ucty)
        XCTAssertEqual(RadaKBlokaci.pro(b("no_push_access")), .zapis)
        XCTAssertNil(ReseniBlokaci.pro(b("unpushed_branch", "no_push_access")), "do cizího repa se nic nepošle")
        XCTAssertNil(RadaKBlokaci.pro(b("fetch_failed")))
    }

    func testOmezeniOrganizaceASSO() {
        var o = Blokace(code: "org_restricted", text: "x")
        o.data = DataBlokace(org: "firma", adminUrl: "https://github.com/orgs/firma/policies/applications",
                             requestUrl: "https://github.com/settings/connections/applications/Ov23liC5qMbmRjs55bMt")
        XCTAssertEqual(RadaKBlokaci.pro([o]), .povolitVOrganizaci(
            org: "firma", spravce: URL(string: "https://github.com/orgs/firma/policies/applications"),
            zadost: URL(string: "https://github.com/settings/connections/applications/Ov23liC5qMbmRjs55bMt")))
        var s = Blokace(code: "sso_required", text: "y")
        s.data = DataBlokace(org: "sso", url: "https://github.com/orgs/sso/sso?authorization_request=A")
        XCTAssertEqual(RadaKBlokaci.pro([o, s]), .autorizovatSSO(org: "sso", adresa: URL(string: "https://github.com/orgs/sso/sso?authorization_request=A")))
        s.data?.url = "file:///etc/passwd"
        XCTAssertEqual(RadaKBlokaci.pro([s]), .autorizovatSSO(org: "sso", adresa: nil), "jen webové odkazy")
        XCTAssertEqual(RadaKBlokaci.pro([Blokace(code: "org_restricted", text: "starý příkaz bez dat")]), .ucty)
        XCTAssertNil(ReseniBlokaci.pro([o]))
    }

    func testBlokaceOrganizaceZJSON() throws {
        let json = #"{"name":"zam","path":"/a","canSleep":false,"blockers":[{"code":"org_restricted","text":"t","data":{"org":"zamcena","account":"github.com/ja","adminUrl":"https://github.com/orgs/zamcena/policies/applications","requestUrl":null}}]}"#
        let p = try PlanUspani.zJSON(Data(json.utf8), kod: 2)
        XCTAssertEqual(p.blokace.first?.data?.org, "zamcena")
        XCTAssertEqual(RadaKBlokaci.pro(p.blokace), .povolitVOrganizaci(
            org: "zamcena", spravce: URL(string: "https://github.com/orgs/zamcena/policies/applications"), zadost: nil))
    }

    func testVystupPoPushiARozbor() {
        let v = """
        ⬆️  Na GitHub (https://github.com/ja/a.git) odejde:
           větev main: 1 commit(ů)
              abc1234 Práce
        ⬆️  Pushnuto. Rozdělaná práce je ve větvi dormant/zaloha-2026-12-15-0834.
        📦 a  (https://github.com/ja/a.git, větev main)
           celkem na disku:      132 KB
        💤 a uspán. Uvolněno 132 KB.
        """
        let p = PlanUspani.rozeber(v, kod: 0)
        XCTAssertEqual(p.radky.map(\.popis), ["celkem na disku"], "seznam toho, co odešlo, není řádek plánu")
        XCTAssertEqual(p.poznamky, ["Pushnuto. Rozdělaná práce je ve větvi dormant/zaloha-2026-12-15-0834."])
        XCTAssertNotNil(p.vysledek)
    }

    func testCommity() {
        XCTAssertEqual(Formatovani.commity(1), "1 commit")
        XCTAssertEqual(Formatovani.commity(3), "3 commity")
        XCTAssertEqual(Formatovani.commity(12), "12 commitů")
    }

    // MARK: - Okno uspání

    @MainActor
    func testOknoUspaniSAkcemi() throws {
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()))
        let projekt = Projekt(name: "g3a", path: "/Users/test/Projects/g3a", state: .zastaraly)
        let pripady: [(String, Int32, ReseniBlokaci?)] = [
            ("plan-nepushnute", 2, nil), ("plan-rozdelane", 2, nil), ("plan-tajemstvi", 2, nil),
            ("plan-pushnout", 0, ReseniBlokaci(pushnout: true)),
            ("plan-zaloha", 0, ReseniBlokaci(zalozniVetev: true)),
        ]
        for (nazev, kod, reseni) in pripady {
            let h = NSHostingView(rootView: PlanUspaniPohled(store: store, projekt: projekt, oknoId: "t",
                                                             plan: try plan(nazev, kod: kod), reseni: reseni))
            h.frame = NSRect(x: 0, y: 0, width: 480, height: 440)
            h.layoutSubtreeIfNeeded()
            XCTAssertLessThanOrEqual(h.fittingSize.width, 600, "\(nazev): okno je moc široké")
        }
    }

    /// Dlouhý seznam klíčů se posouvá; nadpis a tlačítka musí zůstat v okně.
    @MainActor
    func testDlouhyPlanSeVejdeDoOkna() throws {
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()))
        let projekt = Projekt(name: "velky", path: "/Users/test/Projects/velky", state: .zastaraly)
        var p = try plan("plan-pushnout", kod: 0)
        p.klice = (1...40).map { "android/app/klic-\($0).properties" }
        let c = NSHostingController(rootView: PlanUspaniPohled(store: store, projekt: projekt, oknoId: "t",
                                                               plan: p, reseni: ReseniBlokaci(pushnout: true)))
        let velikost = c.sizeThatFits(in: CGSize(width: 480, height: 440))
        XCTAssertLessThanOrEqual(velikost.height, 440, "obsah okno roztáhne a tlačítka zmizí pod okrajem")
    }
}
