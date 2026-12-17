import Foundation
import Security

// Tokeny GitHub účtů v Klíčence (docs/GITHUB-SPEC.md, 3.4). Soubor se kompiluje
// do aplikace i do nástroje `dormant-credential`, proto nesmí záviset na ničem dalším
// (ani na `Lokalizace`: texty jdou přes hlavní balíček, tedy jazyk aplikace).
//
// Položka má přístupový seznam: aplikace, která ji založila, a `dormant-credential`.
// Seznam se váže na podpis, takže funguje i po aktualizaci nebo přesunu.

enum ChybaKlicenky: Error, LocalizedError, Equatable {
    case system(OSStatus)
    case chybiNastroj

    var errorDescription: String? {
        switch self {
        case .system(let kod):
            let text = SecCopyErrorMessageString(kod, nil) as String? ?? String(localized: "neznámá chyba")
            return String(localized: "Klíčenka: \(text) (\(kod))")
        case .chybiNastroj:
            return String(localized: "V aplikaci chybí nástroj dormant-credential. Stáhni Dormant znovu.")
        }
    }
}

/// Kam aplikace ukládá tokeny. Testy používají náhradu v paměti.
protocol UlozisteTokenu {
    func uloz(token: String, ucet: String) throws
    func smaz(ucet: String) throws
}

struct Klicenka: UlozisteTokenu {
    static let vychoziSluzba = "eu.nexusstack.dormant.github"

    var sluzba = Klicenka.vychoziSluzba
    /// Cesta k `dormant-credential`, který má token smět číst.
    var nastroj: String?

    private func dotaz(_ ucet: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: sluzba, kSecAttrAccount: ucet]
    }

    /// `ucet` je „hostitel/login“. Starší token stejného účtu se nahradí i s přístupovým seznamem.
    func uloz(token: String, ucet: String) throws {
        guard let nastroj, FileManager.default.isExecutableFile(atPath: nastroj) else {
            throw ChybaKlicenky.chybiNastroj
        }
        // Všechno, co může selhat, se připraví dřív, než se smaže starý token.
        var ja: SecTrustedApplication?, ctecka: SecTrustedApplication?, pristup: SecAccess?
        try over(SecTrustedApplicationCreateFromPath(nil, &ja))
        try over(SecTrustedApplicationCreateFromPath(nastroj, &ctecka))
        try over(SecAccessCreate("Dormant: \(ucet)" as CFString, [ja!, ctecka!] as CFArray, &pristup))

        try smaz(ucet: ucet)
        var polozka = dotaz(ucet)
        polozka[kSecAttrLabel] = "Dormant: \(ucet)"
        polozka[kSecValueData] = Data(token.utf8)
        polozka[kSecAttrAccess] = pristup!
        try over(SecItemAdd(polozka as CFDictionary, nil))
    }

    func smaz(ucet: String) throws {
        let kod = SecItemDelete(dotaz(ucet) as CFDictionary)
        if kod != errSecItemNotFound { try over(kod) }
    }

    /// Přečte token bez jakéhokoli dialogu — když přístup není, skončí chybou.
    func precti(ucet: String) throws -> String {
        try over(SecKeychainSetUserInteractionAllowed(false))
        defer { SecKeychainSetUserInteractionAllowed(true) }
        var vysledek: CFTypeRef?
        var d = dotaz(ucet)
        d[kSecReturnData] = true
        try over(SecItemCopyMatching(d as CFDictionary, &vysledek))
        guard let data = vysledek as? Data, let token = String(data: data, encoding: .utf8) else {
            throw ChybaKlicenky.system(errSecDecode)
        }
        return token
    }

    private func over(_ kod: OSStatus) throws {
        if kod != errSecSuccess { throw ChybaKlicenky.system(kod) }
    }
}
