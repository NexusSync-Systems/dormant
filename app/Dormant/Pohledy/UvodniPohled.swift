import SwiftUI

// Úvodní obrazovka při prvním spuštění (zadání 6). Se souhlasem přebere
// notifikace od příkazu: nastaví `NOTIFY=0`, aby nepřicházely dvakrát.
// Bez souhlasu zůstane `NOTIFY=1` a notifikace dál posílá `dormant`.

struct UvodniPohled: View {
    let store: StavStore
    let oknoId: String
    /// Přišel uživatel z verze 1.1 (aplikace Spánek)?
    let predchoziVerze: Bool

    /// První krok je GitHub, druhý notifikace.
    @State private var githubHotovy: Bool

    init(store: StavStore, oknoId: String, predchoziVerze: Bool = Prevod.melStarouVerzi(),
         githubHotovy: Bool = false) {
        self.store = store
        self.oknoId = oknoId
        self.predchoziVerze = predchoziVerze
        _githubHotovy = State(initialValue: githubHotovy)
    }

    @State private var pracuje = false
    @State private var chyba: String?
    /// Po odmítnutí systémem se aplikace zeptat znovu nemůže; jediná
    /// cesta zpátky vede přes Nastavení systému, tak na ni dáme tlačítko.
    @State private var nabidniSystem = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                    .resizable().frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                Text("Dormant").font(.headline)
            }
            Text("Projekty, na kterých dlouho nepracuješ, zmizí z disku, ale jejich složka zůstane jako rezervace. Vrátíš je jedním kliknutím.")
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            if githubHotovy {
                notifikace
            } else {
                UvodGitHub(store: store) { githubHotovy = true }
            }
        }
        .padding(18)
        .frame(minWidth: 420, minHeight: 300, alignment: .topLeading)
    }

    @ViewBuilder private var notifikace: some View {
        Text("Notifikace").font(.callout).bold()
        Text("Upozorní tě, než automat něco uspí. Posílat je může příkaz dormant (jak to je teď), nebo je převezme tahle aplikace — pak mají tlačítka Nechat a Ukázat. Dvakrát je dostávat nebudeš.")
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)

        if predchoziVerze {
            Divider()
            Text("Dormant je nový název aplikace Spánek. Projekty i nastavení zůstaly. Spouštění po přihlášení se přenést nedá, zapni ho prosím znovu.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            PrihlaseniRadek(store: store)
        }

        if let chyba {
            VStack(alignment: .leading, spacing: 6) {
                Text(chyba)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if nabidniSystem {
                    Button("Otevřít Oznámení v Nastavení systému") {
                        Externi.oznameni()
                    }
                    .font(.caption)
                }
            }
        }

        Spacer(minLength: 0)

        if pracuje {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Nastavuji…").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            HStack {
                Button("Nechat je na Terminálu") { dokonci(vAplikaci: false) }
                Spacer()
                Button("Notifikace v aplikaci") { dokonci(vAplikaci: true) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func dokonci(vAplikaci: Bool) {
        Task {
            pracuje = true
            defer { pracuje = false }
            chyba = nil
            nabidniSystem = false

            if vAplikaci {
                let dovoleno = await SystemoveOznameni.spolecne.zadejOSouhlas()
                guard dovoleno else {
                    chyba = String(localized: "Systém notifikace nepovolil. Zapnout je můžeš v Nastavení systému → Oznámení, nebo je nech na Terminálu.")
                    nabidniSystem = true
                    return
                }
                do {
                    try await store.nastavOznamovani(true)
                } catch {
                    chyba = StavStore.popisChyby(error)
                    return
                }
            }
            Volby.oznamovaniVAplikaci = vAplikaci
            Volby.uvodHotovy = true
            Okna.spolecna.zavri(id: oknoId)
        }
    }
}

/// Volby aplikace (ne nastavení `dormant` — to je v ~/.dormant/config).
enum Volby {
    private static let obchod = UserDefaults.standard

    static var uvodHotovy: Bool {
        get { obchod.bool(forKey: "uvod-hotovy") }
        set { obchod.set(newValue, forKey: "uvod-hotovy") }
    }

    static var oznamovaniVAplikaci: Bool {
        get { obchod.bool(forKey: "oznamovani-v-aplikaci") }
        set { obchod.set(newValue, forKey: "oznamovani-v-aplikaci") }
    }
}
