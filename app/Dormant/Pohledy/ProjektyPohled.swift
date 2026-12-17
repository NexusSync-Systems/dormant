import SwiftUI

// Seznam projektů po sekcích (zadání 5.2) — stejný v menu i v okně Projekty.
// Okno je pro práci s větším počtem projektů: dá se zvětšit, má hledání
// a sekce jsou rozbalené.

struct SeznamProjektu: View {
    let store: StavStore
    /// Část názvu, podle které se filtruje (prázdné = všechno).
    var filtr: String = ""
    /// V okně jsou všechny sekce rozbalené, v menu se dlouhé sbalí (5.2).
    var vseRozbalene = false

    @State private var rozbalitAktivni = false
    @State private var rozbalitChranene = false

    var body: some View {
        if let s = store.stav {
            if s.projects.isEmpty {
                prazdno(s)
            } else {
                let brzy = vyber(s.brzyKUspani), spici = vyber(s.spici)
                let aktivni = vyber(s.aktivni), chranene = vyber(s.chranene)
                let nezname = vyber(s.neznameStavy)
                if !brzy.isEmpty {
                    Sekce(nazev: String(localized: "Brzy uspím"), pocet: brzy.count) {
                        ForEach(brzy) { RadekProjektu(store: store, projekt: $0) }
                    }
                }
                if !spici.isEmpty {
                    Sekce(nazev: String(localized: "Spí"), pocet: spici.count) {
                        ForEach(spici) { RadekProjektu(store: store, projekt: $0) }
                    }
                }
                if !aktivni.isEmpty {
                    SbalitelnaSekce(
                        nazev: String(localized: "Aktivní"), pocet: aktivni.count,
                        // V menu sbalené, když je jich víc než 8 (5.2).
                        rozbaleno: $rozbalitAktivni,
                        vychoziRozbaleno: vseRozbalene || aktivni.count <= 8
                    ) {
                        ForEach(aktivni) { RadekProjektu(store: store, projekt: $0) }
                    }
                }
                if !chranene.isEmpty {
                    SbalitelnaSekce(
                        nazev: String(localized: "Chráněné"), pocet: chranene.count,
                        rozbaleno: $rozbalitChranene, vychoziRozbaleno: vseRozbalene
                    ) {
                        ForEach(chranene) { RadekProjektu(store: store, projekt: $0) }
                    }
                }
                if !nezname.isEmpty {
                    Sekce(nazev: String(localized: "Neznámý stav"), pocet: nezname.count) {
                        ForEach(nezname) { RadekProjektu(store: store, projekt: $0) }
                    }
                }
                if !store.ucty.ucty.isEmpty {
                    NaGitHubuSekce(store: store, filtr: filtr, limit: vseRozbalene ? nil : 12)
                }
                if !filtr.isEmpty, brzy.isEmpty, spici.isEmpty, aktivni.isEmpty,
                   chranene.isEmpty, nezname.isEmpty {
                    Text("Žádný projekt neobsahuje „\(filtr)“.")
                        .font(.callout).foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    static func odpovida(_ p: Projekt, _ filtr: String) -> Bool {
        let f = filtr.trimmingCharacters(in: .whitespaces)
        return f.isEmpty || p.name.range(of: f, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func vyber(_ p: [Projekt]) -> [Projekt] { p.filter { Self.odpovida($0, filtr) } }

    @ViewBuilder private func prazdno(_ s: Stav) -> some View {
        let chybiSlozka = s.settings.roots.contains {
            !FileManager.default.fileExists(atPath: $0)
        }
        VStack(alignment: .leading, spacing: 6) {
            if chybiSlozka || s.settings.roots.isEmpty {
                Text("Složka s projekty neexistuje.").font(.callout)
                Text("Nastav ji v Nastavení → Složky.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("V \(s.settings.roots.joined(separator: ", ")) nejsou žádné git repozitáře.")
                    .font(.callout)
            }
        }
        .padding(.vertical, 8)
    }
}

/// Okno „Projekty“: stejný přehled jako menu, ale nezavře se kliknutím vedle.
struct ProjektyOkno: View {
    let store: StavStore
    @State private var filtr = ""
    @State private var vypisKontroly: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Projekty").font(.headline)
                    if let s = store.stav {
                        Text(Formatovani.souhrn(s)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if store.nacita { ProgressView().controlSize(.small) }
                TextField("Hledat projekt", text: $filtr)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            UcetProuzek(store: store)
            if let chyba = store.chybaAkce {
                HStack(spacing: 6) {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                        .accessibilityHidden(true)
                    Text(chyba).font(.caption).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Skrýt") { store.smazChybuAkce() }.buttonStyle(.link).font(.caption)
                }
                .padding(8)
                .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    SeznamProjektu(store: store, filtr: filtr, vseRozbalene: true)
                }
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let vypis = vypisKontroly {
                VysledekKontroly(vypis: vypis, skryt: { vypisKontroly = nil }, celeHlaseni: {
                    store.prectiHlaseni()
                    Okna.spolecna.otevri(id: "hlaseni", titulek: String(localized: "Hlášení automatu"), sirka: 520, vyska: 400) {
                        HlaseniPohled(store: store, oknoId: "hlaseni")
                    }
                })
            }
            Divider()
            HStack(spacing: 8) {
                Button { Task { await store.obnovRychle() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(store.nacita)
                .help("Obnovit stav")
                .accessibilityLabel("Obnovit stav")
                Button("Zkontrolovat teď") { Task { vypisKontroly = await store.kontrolaTed() } }
                    .disabled(store.probihaAkce)
                    .help("Projde projekty jako denní automat, ale nic neuspí ani nesmaže.")
                Spacer()
                Button { Okna.spolecna.otevriNastaveni(store) } label: {
                    Image(systemName: "gearshape")
                }
                .help("Nastavení")
                .accessibilityLabel("Nastavení")
            }
        }
        .padding(14)
        .frame(minWidth: 420, idealWidth: 560, minHeight: 360, idealHeight: 640, alignment: .topLeading)
        .task { await store.obnovRychle() }
    }
}

extension Okna {
    func otevriProjekty(_ store: StavStore) {
        otevri(id: "projekty", titulek: String(localized: "Dormant — projekty"), sirka: 560, vyska: 640) {
            ProjektyOkno(store: store)
        }
    }
}
