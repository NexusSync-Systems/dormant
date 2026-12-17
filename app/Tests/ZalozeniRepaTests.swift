import XCTest
import SwiftUI

// Založení repa pro projekt bez remote (GITHUB-SPEC 5.3, G4). Fixtures zalozeni-*.json
// mají tvar výstupu `dormant zaloz-repo --zkouska --json` z tests/test_github.sh.

final class ZalozeniRepaTests: XCTestCase {

    private func fixture(_ nazev: String) throws -> PlanZalozeni {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: nazev, withExtension: "json"))
        return try JSONDecoder().decode(PlanZalozeni.self, from: Data(contentsOf: u))
    }

    func testZkouskaKteraProjde() throws {
        let p = try fixture("zalozeni-jde")
        XCTAssertTrue(p.canCreate)
        XCTAssertTrue(p.private)
        XCTAssertEqual(p.repo, "Kun-novy")
        XCTAssertEqual(p.branches, ["main", "pokus"])
        XCTAssertEqual(p.tags, ["v1"])
        XCTAssertEqual(p.account, "github.com/ja")
    }

    func testExistujiciRepo() throws {
        let p = try fixture("zalozeni-existuje")
        XCTAssertFalse(p.canCreate)
        XCTAssertEqual(p.blockers.map(\.code), ["repo_exists"])
    }

    func testVlastniciNejdrivUctyPakOrganizaceBezDuplicit() {
        var ja = Ucet(hostitel: "github.com", login: "Zdenekdi")
        ja.stav = .vPoradku
        ja.organizace = ["NexusSync-Systems", "alfa"]
        var firma = Ucet(hostitel: "github.com", login: "firma-bot")
        firma.stav = .vPoradku
        firma.organizace = ["nexussync-systems"]
        var stary = Ucet(hostitel: "github.com", login: "stary")
        stary.stav = .prihlasit
        stary.organizace = ["beta"]
        let m = VlastnikRepa.moznosti([ja, firma, stary])
        XCTAssertEqual(m.map(\.login), ["Zdenekdi", "firma-bot", "alfa", "NexusSync-Systems"])
        XCTAssertEqual(m.map(\.jeOrganizace), [false, false, true, true])
        XCTAssertEqual(m.last?.ucet, "github.com/Zdenekdi", "organizace pod prvním účtem, který v ní je")
        XCTAssertEqual(m.last?.popis, "NexusSync-Systems (organizace)")
    }

    func testArgumenty() {
        XCTAssertEqual(ZalozeniRepa.argumenty(cesta: "/p/a b", vlastnik: "ja", nazev: " ", soukrome: true),
                       ["zaloz-repo", "/p/a b", "--vlastnik", "ja"])
        XCTAssertEqual(ZalozeniRepa.argumenty(cesta: "/p", vlastnik: "spolek", nazev: "lib", soukrome: false),
                       ["zaloz-repo", "/p", "--vlastnik", "spolek", "--nazev", "lib", "--verejne"])
    }

    func testNabiziSeJenBezRemote() {
        XCTAssertTrue(ZalozeniRepa.nabidnout([Blokace(code: "no_remote", text: "x"),
                                              Blokace(code: "dirty", text: "y")]))
        XCTAssertFalse(ZalozeniRepa.nabidnout([Blokace(code: "dirty", text: "y")]))
        XCTAssertNil(ReseniBlokaci.pro([Blokace(code: "no_remote", text: "x")]),
                     "bez remote se pushovat nedá: nejdřív založit repo")
    }

    @MainActor
    func testOknoProjektuBezRemote() throws {
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()))
        let projekt = Projekt(name: "novy", path: "/Users/test/Projects/novy", state: .zastaraly)
        var p = PlanUspani(jdeUspat: false)
        p.blokace = [Blokace(code: "no_remote", text: "nemá remote (není na GitHubu)")]
        p.duvody = p.blokace.map(\.text)
        let c = NSHostingController(rootView: PlanUspaniPohled(store: store, projekt: projekt, oknoId: "t", plan: p))
        let v = c.sizeThatFits(in: CGSize(width: 480, height: 560))
        XCTAssertLessThanOrEqual(v.width, 600)
        let z = NSHostingView(rootView: ZalozeniRepaPohled(store: store, projekt: projekt) { _ in })
        z.frame = NSRect(x: 0, y: 0, width: 448, height: 200)
        z.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(z.fittingSize.width, 460, "formulář se musí vejít do okna plánu")
    }
}
