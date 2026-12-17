import Foundation
import UserNotifications
import AppKit
import SwiftUI

// Doručování notifikací a jejich tlačítka (zadání 6).
// Z notifikace se nikdy neuspává přímo — jen „Nechat“ (chran) a „Ukázat“.

final class SystemoveOznameni: NSObject, DorucovatelOznameni, UNUserNotificationCenterDelegate {
    static let spolecne = SystemoveOznameni()

    private var stredisko: UNUserNotificationCenter { .current() }

    /// Zaregistruje kategorie s tlačítky a převezme obsluhu akcí.
    func priprav() {
        let nechat = UNNotificationAction(
            identifier: Oznameni.akceNechat, title: String(localized: "Nechat"), options: [])
        let ukazat = UNNotificationAction(
            identifier: Oznameni.akceUkazat, title: String(localized: "Ukázat"), options: [.foreground])
        stredisko.setNotificationCategories([
            UNNotificationCategory(identifier: Oznameni.kategorieBrzy,
                                   actions: [nechat, ukazat], intentIdentifiers: []),
            UNNotificationCategory(identifier: Oznameni.kategorieUkazat,
                                   actions: [ukazat], intentIdentifiers: []),
        ])
        stredisko.delegate = self
    }

    /// Zeptá se systému na povolení. Vrací, jestli notifikace jdou posílat.
    func zadejOSouhlas() async -> Bool {
        (try? await stredisko.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func jeDovoleno() async -> Bool {
        let nastaveni = await stredisko.notificationSettings()
        return nastaveni.authorizationStatus == .authorized
            || nastaveni.authorizationStatus == .provisional
    }

    // MARK: - Doručení

    func doruc(_ oznameni: Oznameni) {
        let obsah = UNMutableNotificationContent()
        obsah.title = oznameni.titulek
        obsah.body = oznameni.text
        obsah.categoryIdentifier = oznameni.kategorie
        obsah.userInfo = Self.popis(oznameni)
        let zadost = UNNotificationRequest(
            identifier: oznameni.id, content: obsah, trigger: nil)
        stredisko.add(zadost)
    }

    private static func popis(_ oznameni: Oznameni) -> [String: Any] {
        switch oznameni.druh {
        case .brzyUspim(let cesta, let hnedKPlanu):
            return ["druh": "brzy", "cesta": cesta, "hnedKPlanu": hnedKPlanu]
        case .uspano:
            return ["druh": "uspano"]
        case .nejdeUspat:
            return ["druh": "nejde"]
        case .ucetOdhlasen:
            return ["druh": "ucet"]
        }
    }

    // MARK: - Obsluha tlačítek

    func userNotificationCenter(_ stredisko: UNUserNotificationCenter,
                                didReceive odpoved: UNNotificationResponse) async {
        let info = odpoved.notification.request.content.userInfo
        let druh = info["druh"] as? String ?? ""
        let cesta = info["cesta"] as? String
        let hnedKPlanu = info["hnedKPlanu"] as? Bool ?? false

        switch odpoved.actionIdentifier {
        case Oznameni.akceNechat:
            if let cesta { await ObsluhaOznameni.nechat(cesta: cesta) }
        default:
            // Kliknutí na notifikaci i tlačítko „Ukázat“ jen zobrazí; nikdy neuspí.
            await ObsluhaOznameni.ukazat(druh: druh, cesta: cesta, hnedKPlanu: hnedKPlanu)
        }
    }

    /// Ukázat notifikaci i když je aplikace vepředu.
    func userNotificationCenter(_ stredisko: UNUserNotificationCenter,
                                willPresent oznameni: UNNotification) async
    -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Co se stane po stisku tlačítka v notifikaci.
@MainActor
enum ObsluhaOznameni {

    /// „Nechat“ = `dormant chran`, tedy projekt se nikdy automaticky neuspí.
    static func nechat(cesta: String) async {
        let store = Spolecne.store
        await store.obnovRychle()
        guard let projekt = store.projekt(cesta: cesta) else {
            store.nahlasChybu(ChybaCLI.nenalezen)
            return
        }
        do { try await store.chran(projekt) } catch { store.nahlasChybu(error) }
    }

    /// „Ukázat“ — přehled projektů, u `stale` rovnou plán uspání (6).
    static func ukazat(druh: String, cesta: String?, hnedKPlanu: Bool) async {
        let store = Spolecne.store
        if druh == "ucet" {
            Okna.spolecna.otevriNastaveni(store, zalozka: .github)
            return
        }
        if druh == "nejde" {
            store.prectiHlaseni()
            Okna.spolecna.otevri(id: "hlaseni", titulek: String(localized: "Hlášení automatu"),
                                 sirka: 520, vyska: 400) {
                HlaseniPohled(store: store, oknoId: "hlaseni")
            }
            return
        }
        if hnedKPlanu, let cesta {
            await store.obnovRychle()
            if let projekt = store.projekt(cesta: cesta) {
                let id = "plan-" + cesta
                Okna.spolecna.otevri(id: id, titulek: String(localized: "Uspat \(projekt.name)"), vyska: 560) {
                    PlanUspaniPohled(store: store, projekt: projekt, oknoId: id)
                }
                return
            }
        }
        Okna.spolecna.otevri(id: "projekty", titulek: String(localized: "Projekty"), sirka: 380, vyska: 560) {
            MenuPohled(store: store)
        }
    }
}
