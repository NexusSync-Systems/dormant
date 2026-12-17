import XCTest

// Sledování ~/.dormant (zadání 7): po změně se obnoví stav se zpožděním
// a opakované změny se sloučí do jednoho spuštění.

final class SledovacTests: XCTestCase {
    private var slozka: URL!

    override func setUpWithError() throws {
        slozka = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dormant-sledovac-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: slozka, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: slozka)
    }

    private func zapis(_ nazev: String, _ obsah: String) throws {
        try obsah.write(to: slozka.appendingPathComponent(nazev),
                        atomically: false, encoding: .utf8)
    }

    func testZmenaSouboruSpustiAkci() throws {
        try zapis("registr.tsv", "start\n")
        let cekani = expectation(description: "akce se spustila")
        cekani.assertForOverFulfill = false
        let sledovac = Sledovac(slozka: slozka.path, zpozdeni: 0.2) { cekani.fulfill() }
        sledovac.spust()
        defer { sledovac.zastav() }

        // Chvíli, než se hlídače nasadí.
        Thread.sleep(forTimeInterval: 0.3)
        try zapis("registr.tsv", "start\nnovy radek\n")
        wait(for: [cekani], timeout: 5)
    }

    func testNovySouborVeSlozceSpustiAkci() throws {
        let cekani = expectation(description: "akce se spustila")
        cekani.assertForOverFulfill = false
        let sledovac = Sledovac(slozka: slozka.path, zpozdeni: 0.2) { cekani.fulfill() }
        sledovac.spust()
        defer { sledovac.zastav() }

        Thread.sleep(forTimeInterval: 0.3)
        // posledni-auto.txt zatím neexistoval — vznik se musí poznat.
        try zapis("posledni-auto.txt", "Uspáno: a\n")
        wait(for: [cekani], timeout: 5)
    }

    func testOpakovaneZmenySeSlouci() throws {
        try zapis("chranene.txt", "/a\n")
        let pocitadlo = Pocitadlo()
        let sledovac = Sledovac(slozka: slozka.path, zpozdeni: 0.5) { pocitadlo.pridej() }
        sledovac.spust()
        defer { sledovac.zastav() }
        Thread.sleep(forTimeInterval: 0.3)

        // Deset změn rychle po sobě se má sloučit do jednoho spuštění.
        for i in 0..<10 {
            try zapis("chranene.txt", "/a\n/b\(i)\n")
            Thread.sleep(forTimeInterval: 0.02)
        }
        let cekani = expectation(description: "doběhlo")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { cekani.fulfill() }
        wait(for: [cekani], timeout: 5)

        XCTAssertEqual(pocitadlo.hodnota, 1,
                       "deset změn za sebou má dát jedno obnovení, ne deset")
    }

    func testPoZastaveniSeNicNespusti() throws {
        try zapis("registr.tsv", "start\n")
        let pocitadlo = Pocitadlo()
        let sledovac = Sledovac(slozka: slozka.path, zpozdeni: 0.2) { pocitadlo.pridej() }
        sledovac.spust()
        Thread.sleep(forTimeInterval: 0.3)
        sledovac.zastav()
        Thread.sleep(forTimeInterval: 0.2)

        try zapis("registr.tsv", "start\nzmena\n")
        let cekani = expectation(description: "doběhlo")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { cekani.fulfill() }
        wait(for: [cekani], timeout: 5)
        XCTAssertEqual(pocitadlo.hodnota, 0)
    }

    func testChybejiciSlozkaNespadne() {
        let neexistuje = slozka.appendingPathComponent("jeste-neni")
        let sledovac = Sledovac(slozka: neexistuje.path, zpozdeni: 0.2) {
            XCTFail("akce se neměla spustit")
        }
        sledovac.spust()
        Thread.sleep(forTimeInterval: 0.4)
        sledovac.zastav()
    }
}

/// Počítá spuštění z hlavního vlákna.
private final class Pocitadlo {
    private var cislo = 0
    private let zamek = NSLock()

    func pridej() { zamek.lock(); cislo += 1; zamek.unlock() }
    var hodnota: Int { zamek.lock(); defer { zamek.unlock() }; return cislo }
}
