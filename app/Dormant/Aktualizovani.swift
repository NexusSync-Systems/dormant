import AppKit
import Sparkle

// Rozhovor se Sparklem. Co se uživateli ukáže, je v jádře (`Aktualizace`);
// tady se jen předávají události. Testy Sparkle nikdy nespouštějí.
//
// Dormant je aplikace v liště (LSUIElement). Aktualizaci nalezenou kontrolou
// na pozadí proto Sparkle neukazuje sám přes rozdělanou práci: jádro z ní
// udělá proužek v menu a okno Sparklu se otevře až po kliknutí na něj.

@MainActor
final class SparkleAktualizator: NSObject, @preconcurrency Aktualizator {
    private let stav: Aktualizace
    private let feed: String?
    private var ovladac: SPUStandardUpdaterController!

    init(stav: Aktualizace,
         prostredi: [String: String] = ProcessInfo.processInfo.environment) {
        self.stav = stav
        self.feed = Aktualizace.zkusebniFeed(prostredi)
        super.init()
        ovladac = SPUStandardUpdaterController(startingUpdater: false,
                                              updaterDelegate: self,
                                              userDriverDelegate: self)
    }

    /// Spustí Sparkle. Při zkoušce s vlastním seznamem verzí hned zkontroluje.
    func spust() {
        ovladac.startUpdater()
        if feed != nil { ovladac.updater.checkForUpdatesInBackground() }
    }

    var automaticky: Bool {
        get { ovladac.updater.automaticallyChecksForUpdates }
        set { ovladac.updater.automaticallyChecksForUpdates = newValue }
    }

    var jdeZkontrolovat: Bool { ovladac.updater.canCheckForUpdates }

    func zkontroluj() {
        Okna.spolecna.cizeOknoOtevreno(true)
        ovladac.checkForUpdates(nil)
    }
}

extension SparkleAktualizator: SPUUpdaterDelegate {
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        MainActor.assumeIsolated { feed }
    }
}

extension SparkleAktualizator: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Krátce po spuštění to Sparkle ukázat smí, jinak jen proužek v menu.
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let verze = update.displayVersionString
        let ukazeSam = handleShowingUpdate || state.userInitiated
        MainActor.assumeIsolated {
            stav.nalezena(verze: verze, ukazeSam: ukazeSam)
            if ukazeSam { Okna.spolecna.cizeOknoOtevreno(true) }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { stav.videna() }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            stav.konecRelace()
            Okna.spolecna.cizeOknoOtevreno(false)
        }
    }
}
