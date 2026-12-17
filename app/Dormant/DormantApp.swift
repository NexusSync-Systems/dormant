import SwiftUI
import AppKit

// Aplikace bez ikony v Docku (LSUIElement), jen ikona v horní liště.
// Denní automat běží dál přes launchd, i když aplikace neběží.

@main
struct DormantApp: App {
    @NSApplicationDelegateAdaptor(Delegat.self) private var delegat
    @State private var store = Spolecne.store
    @State private var ikona = IkonaListy()

    var body: some Scene {
        MenuBarExtra {
            MenuPohled(store: store)
        } label: {
            if let s = store.stav, s.pocetKUspani > 0 {
                Label { Text("\(s.pocetKUspani)") } icon: { Image(nsImage: ikona.obrazek) }
                    .labelStyle(.titleAndIcon)
                    .accessibilityLabel(Formatovani.popisIkony(s))
            } else {
                Image(nsImage: ikona.obrazek)
                    .accessibilityLabel(Formatovani.popisIkony(store.stav))
            }
        }
        .menuBarExtraStyle(.window)
        .onChange(of: store.probihaAkce) { _, bezi in ikona.pulzuj(bezi) }
    }
}

final class Delegat: NSObject, NSApplicationDelegate {
    private var casovac: Timer?
    private var aktualizator: SparkleAktualizator?

    func applicationDidFinishLaunching(_ oznameni: Notification) {
        Prevod.prenesVolby(ze: UserDefaults.standard.persistentDomain(forName: Prevod.stareID),
                           do: .standard)
        SystemoveOznameni.spolecne.priprav()

        Task { @MainActor in
            let store = Spolecne.store
            store.dorucovatel = SystemoveOznameni.spolecne
            store.prihlaseni = SystemovePrihlaseni()

            let aktualizator = SparkleAktualizator(stav: store.aktualizace)
            self.aktualizator = aktualizator
            store.aktualizace.pripoj(aktualizator)
            aktualizator.spust()

            if !Volby.uvodHotovy {
                Okna.spolecna.otevri(id: "uvod", titulek: String(localized: "Vítej"), sirka: 440, vyska: Prevod.melStarouVerzi() ? 440 : 320) {
                    UvodniPohled(store: store, oknoId: "uvod")
                }
            } else if Volby.oznamovaniVAplikaci,
                      await SystemoveOznameni.spolecne.jeDovoleno() {
                store.obnovOznamovani(true)
            }

            // Co je v hlášení teď, bereme jako výchozí stav — může být včerejší,
            // takže se o tom neupozorňuje (6).
            store.prectiHlaseni(prvni: true)
            await store.obnovRychle()
            store.spustSledovani()
            await store.obnovPlny()
            await store.ucty.obnov()
        }

        // Plný stav s velikostmi každých 6 hodin na pozadí (7).
        casovac = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in
                await Spolecne.store.obnovPlny()
                await Spolecne.store.ucty.obnov()
            }
        }
    }

    func applicationWillTerminate(_ oznameni: Notification) {
        MainActor.assumeIsolated { Spolecne.store.zastavSledovani() }
    }
}
