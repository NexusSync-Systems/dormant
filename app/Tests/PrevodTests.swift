import XCTest

// Převod z verze 1.1, kdy se aplikace jmenovala Spánek. Data převádí příkaz
// a testuje je tests/test_cli.sh; tady jsou jen věci aplikace.

final class PrevodTests: XCTestCase {
    private var obchod: UserDefaults!
    private var jmeno: String!
    private var domov: URL!

    override func setUpWithError() throws {
        jmeno = "dormant-prevod-" + UUID().uuidString
        obchod = try XCTUnwrap(UserDefaults(suiteName: jmeno))
        domov = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(jmeno)
        try FileManager.default.createDirectory(at: domov, withIntermediateDirectories: true)
    }

    override func tearDown() {
        obchod.removePersistentDomain(forName: jmeno)
        try? FileManager.default.removeItem(at: domov)
    }

    private let stare: [String: Any] = [
        "uvod-hotovy": true, "oznamovani-v-aplikaci": true,
        "oznameno-brzy": ["/Users/test/Projects/a": 5.0],
    ]

    func testVolbySePrenesouAleUvodSeUkazeZnovu() {
        Prevod.prenesVolby(ze: stare, do: obchod)
        XCTAssertTrue(obchod.bool(forKey: "oznamovani-v-aplikaci"))
        XCTAssertEqual(obchod.dictionary(forKey: "oznameno-brzy") as? [String: Double],
                       ["/Users/test/Projects/a": 5.0])
        XCTAssertFalse(obchod.bool(forKey: "uvod-hotovy"), "o notifikace se musí požádat znovu")
        XCTAssertTrue(Prevod.melStarouVerzi(obchod))
    }

    func testVolbySePrenasejiJenJednou() {
        Prevod.prenesVolby(ze: stare, do: obchod)
        obchod.set(false, forKey: "oznamovani-v-aplikaci")
        Prevod.prenesVolby(ze: stare, do: obchod)
        XCTAssertFalse(obchod.bool(forKey: "oznamovani-v-aplikaci"))
    }

    func testBezStareVerzeSeNicNeprenese() {
        Prevod.prenesVolby(ze: nil, do: obchod)
        XCTAssertFalse(Prevod.melStarouVerzi(obchod))
        XCTAssertNil(obchod.object(forKey: "oznamovani-v-aplikaci"))
    }

    func testStaraAplikaceSePoznaPodleBundleID() throws {
        func zaloz(_ slozka: String, id: String) throws -> String {
            let s = domov.appendingPathComponent(slozka)
            let obsah = s.appendingPathComponent("Spanek.app/Contents")
            try FileManager.default.createDirectory(at: obsah, withIntermediateDirectories: true)
            let plist = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"],
                format: .xml, options: 0)
            try plist.write(to: obsah.appendingPathComponent("Info.plist"))
            return s.path
        }
        let cizi = try zaloz("cizi", id: "com.example.jina")
        XCTAssertNil(Prevod.staraAplikace(slozky: [cizi, domov.path]))
        let nase = try zaloz("nase", id: Prevod.stareID)
        XCTAssertEqual(Prevod.staraAplikace(slozky: [cizi, nase])?.path, nase + "/Spanek.app")
    }

    /// Než příkaz data převede, musí aplikace hlídat zámek ve staré složce.
    func testDatovaSlozkaPredPrevodemAPoNem() throws {
        let cli = DormantCLI(domov: domov.path)
        XCTAssertEqual(cli.dormantHome, domov.path + "/.dormant")
        let stara = domov.appendingPathComponent(".spanek")
        try FileManager.default.createDirectory(
            at: stara.appendingPathComponent(".zamek"), withIntermediateDirectories: true)
        XCTAssertEqual(cli.dormantHome, stara.path)
        XCTAssertTrue(cli.automatBezi)
        try FileManager.default.createDirectory(
            at: domov.appendingPathComponent(".dormant"), withIntermediateDirectories: true)
        XCTAssertEqual(cli.dormantHome, domov.path + "/.dormant")
    }
}
