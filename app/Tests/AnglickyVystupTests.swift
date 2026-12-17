import XCTest

/// CLI píše v jazyce aplikace, automat v jazyce svého prostředí. Rozbor výstupů
/// proto musí znát české i anglické předpony (docs/EN-SPEC.md, E2). Anglické
/// fixtures odpovídají hláškám v `dormant`; test_cli hlídá, že je CLI opravdu píše.
final class AnglickyVystupTests: XCTestCase {
    private func text(_ jmeno: String) throws -> String {
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(jmeno)")
        return try String(contentsOf: u, encoding: .utf8)
    }

    func testPlanAnglicky() throws {
        let p = PlanUspani.rozeber(try text("vystup-plan-en.txt"), kod: 0)
        XCTAssertEqual(p.nazev, "cisty")
        XCTAssertEqual(p.url, "/Users/test/sandbox/gh/cisty.git")
        XCTAssertEqual(p.vetev, "main")
        XCTAssertEqual(p.klice, [".env", "podpis.jks"])
        XCTAssertTrue(p.karantena?.hasPrefix("7 days") == true)
        XCTAssertEqual(p.radky.map(\.popis),
                       ["total on disk", "build/dependencies", "code + .git", "local files"])
        XCTAssertEqual(p.radky.last?.poznamka, "to the vault")
    }

    func testBlokovanoAnglicky() throws {
        let p = PlanUspani.rozeber(try text("vystup-blokovano-en.txt"), kod: 2)
        XCTAssertFalse(p.jdeUspat)
        XCTAssertEqual(p.nazev, "blokovany")
        XCTAssertEqual(p.duvody.count, 2)
        XCTAssertTrue(p.duvody[1].contains("stash"))
    }

    func testPushnutoAnglickyJePoznamka() {
        let p = PlanUspani.rozeber("⬆️  Pushed. Work in progress is in branch dormant/zaloha-1.\n💤 x is asleep.", kod: 0)
        XCTAssertEqual(p.poznamky.first, "Pushed. Work in progress is in branch dormant/zaloha-1.")
        XCTAssertEqual(p.vysledek, "💤 x is asleep.")
    }

    func testProbuzeniAnglicky() throws {
        let v = VysledekProbuzeni.rozeber(try text("vystup-probuzeno-en.txt"))
        XCTAssertTrue(v.zKarenteny)
        XCTAssertEqual(v.nazev, "cisty")
        XCTAssertEqual(v.vraceneKlice, [".env", "podpis.jks"])
        XCTAssertEqual(v.zavislosti, "cd \"/Users/test/Projects/cisty\" && npm install")
        XCTAssertTrue(v.shrnuti?.contains("**Status:**") == true)
    }

    func testProbuzeniZGitHubuAnglicky() {
        let v = VysledekProbuzeni.rozeber("☀️  Waking velky from GitHub…\n✅ velky is back in /x")
        XCTAssertFalse(v.zKarenteny)
        XCTAssertEqual(v.nazev, "velky")
    }

    func testHlaseniAutomatuAnglicky() {
        let h = HlaseniAutomatu.rozeber("""
        dormant auto — Dec 15, 2026 10:07
        Slept: trainer-app borgo
        Sleeping soon: skoro(2 days)
        Can't sleep: velky
        Quarantine deleted: stary
        """)
        XCTAssertEqual(h.uspano, ["trainer-app", "borgo"])
        XCTAssertEqual(h.brzy, ["skoro(2", "days)"])
        XCTAssertEqual(h.nejdeUspat, ["velky"])
        XCTAssertEqual(h.karantena, ["stary"])
    }

    func testWouldSleepSeNepocita() {
        XCTAssertTrue(HlaseniAutomatu.rozeber("Would sleep: a").uspano.isEmpty)
    }
}
