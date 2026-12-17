import XCTest
import SwiftUI

// Sekce „Na GitHubu“ (GITHUB-SPEC 5.5, 8.2): dekódování `repozitare --json`,
// výběr toho, co není na disku, mezipaměť 1 h a stažení.

final class RepozitareTests: XCTestCase {

    private func vypis() throws -> VypisRepozitaru {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "repozitare", withExtension: "json"))
        return try JSONDecoder().decode(VypisRepozitaru.self, from: Data(contentsOf: u))
    }

    func testDekodovani() throws {
        let v = try vypis()
        XCTAssertEqual(v.repos.count, 6)
        XCTAssertEqual(v.repos[0].localState, "active")
        XCTAssertNil(v.repos[1].localPath)
        XCTAssertNotNil(v.repos[1].posledniPush)
        XCTAssertNil(v.repos[3].webovaAdresa, "jen http(s) odkazy")
    }

    func testKeStazeniSkupinyARazeni() throws {
        let s = try vypis().keStazeni()
        XCTAssertEqual(s.map(\.vlastnik), ["Zdenekdi", "NexusSync-Systems"], "vlastní účet první, archiv ani stažené ne")
        XCTAssertEqual(s[0].repa.map(\.name), ["spanek-web", "trainer-app"], "podle posledního pushe")
        XCTAssertEqual(s[1].repa.map(\.name), ["nexus-backend"])
    }

    func testHledaniAArchiv() throws {
        let v = try vypis()
        XCTAssertEqual(v.keStazeni(filtr: "zlutoucky").flatMap(\.repa).map(\.name), ["trainer-app"],
                       "hledá i v popisu, bez diakritiky")
        XCTAssertEqual(v.keStazeni(filtr: "stare").count, 0)
        XCTAssertEqual(v.keStazeni(filtr: "stare", archivovane: true).flatMap(\.repa).map(\.name), ["stare"])
    }

    func testOmezeniProMenu() throws {
        let s = try vypis().keStazeni()
        let o = SkupinaRepozitaru.omez(s, na: 2)
        XCTAssertEqual(o.flatMap(\.repa).count, 2)
        XCTAssertEqual(o.map(\.vlastnik), ["Zdenekdi"])
        XCTAssertEqual(SkupinaRepozitaru.omez(s, na: nil), s)
    }

    func testProblemyUctu() throws {
        XCTAssertEqual(try vypis().problemyUctu, ["firma-bot: přihlášení vypršelo nebo bylo odvoláno"])
    }

    func testCestaZVystupu() {
        XCTAssertEqual(RepozitareNaGitHubu.cestaZVystupu("⬇️  Stahuji…\n✅ Staženo: /Users/x/Projects/a b\n"),
                       "/Users/x/Projects/a b")
        XCTAssertNil(RepozitareNaGitHubu.cestaZVystupu("nic"))
    }

    @MainActor
    func testMezipametHodinuAStazeni() async throws {
        let v = try vypis()
        var nacteni = 0, klony: [String] = [], obnoveno = 0
        var ted = Date(timeIntervalSince1970: 1_000_000)
        let gh = RepozitareNaGitHubu(nacti: { nacteni += 1; return v },
                                     naklonuj: { klony.append($0.fullName); return "✅ Staženo: /p/\($0.name)" },
                                     ted: { ted })
        gh.poStazeni = { obnoveno += 1 }
        await gh.obnov()
        await gh.obnov()
        XCTAssertEqual(nacteni, 1, "do hodiny z mezipaměti")
        ted += 3601
        await gh.obnov()
        XCTAssertEqual(nacteni, 2)
        await gh.obnov(vynutit: true)
        XCTAssertEqual(nacteni, 3)

        let repo = try XCTUnwrap(gh.vypis?.keStazeni().first?.repa.first)
        await gh.stahni(repo)
        XCTAssertEqual(klony, ["Zdenekdi/spanek-web"])
        XCTAssertEqual(obnoveno, 1)
        XCTAssertFalse(gh.vypis!.keStazeni().flatMap(\.repa).contains { $0.id == repo.id }, "stažené zmizí")
        XCTAssertTrue(gh.stahuje.isEmpty)
    }

    @MainActor
    func testChybaStazeni() async throws {
        let v = try vypis()
        let gh = RepozitareNaGitHubu(nacti: { v }, naklonuj: { _ in
            throw ChybaCLI.nenulovyKod(prikaz: "naklonuj", kod: 1, chyby: "složka už existuje")
        })
        await gh.obnov()
        let repo = v.repos[1]
        await gh.stahni(repo)
        XCTAssertTrue(gh.chybyStazeni[repo.id]?.contains("složka už existuje") ?? false)
        XCTAssertNil(gh.vypis?.repos[1].localPath)
    }

    func testRelativniDatum() {
        let ted = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(Formatovani.relativne(ted - 3 * 86400, vuci: ted).contains("3"))
    }

    @MainActor
    func testRadekSeVejdeDoMenu() throws {
        let store = StavStore(cli: DormantCLI(domov: NSTemporaryDirectory()))
        let h = NSHostingView(rootView: RadekRepa(store: store, repo: try vypis().repos[1]).frame(width: 336))
        h.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(h.fittingSize.width, 336)
        let s = NSHostingView(rootView: NaGitHubuSekce(store: store, limit: 12).frame(width: 336))
        s.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(s.fittingSize.width, 336)
    }
}
