import Foundation
import ServiceManagement

// Registrace aplikace jako položky při přihlášení (zadání 3: `SMAppService.mainApp`).
// Rozhodování o tom, co se uživateli ukáže, je v jádře (`Prihlaseni`) —
// tady je jen rozhovor se systémem.

struct SystemovePrihlaseni: PrihlasovaciPolozka {
    private var sluzba: SMAppService { .mainApp }

    var cesta: String {
        Bundle.main.bundleURL.resolvingSymlinksInPath().path
    }

    func stav() -> StavPrihlaseni {
        let s: SystemovyStavPrihlaseni
        switch sluzba.status {
        case .enabled: s = .enabled
        case .notRegistered: s = .notRegistered
        case .requiresApproval: s = .requiresApproval
        case .notFound: s = .notFound
        @unknown default: s = .neznamy
        }
        return .zeSystemu(s)
    }

    func zapni() throws {
        do {
            try sluzba.register()
        } catch {
            // Když si systém řekne o potvrzení, `register()` skončí chybou,
            // ale položka zaregistrovaná je — to není chyba k ukázání,
            // stav už řekne, že čeká na souhlas.
            if sluzba.status == .requiresApproval || sluzba.status == .enabled { return }
            throw error
        }
    }

    func vypni() throws {
        do {
            try sluzba.unregister()
        } catch {
            if sluzba.status == .notRegistered { return }
            throw error
        }
    }
}
