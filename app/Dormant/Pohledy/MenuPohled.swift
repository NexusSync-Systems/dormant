import SwiftUI

// Okno menu podle zadání 5.2. Sekce v daném pořadí, prázdné se nezobrazují.
// Měnící akce (uspat, probudit, chránit) přidá etapa M2 — tahle etapa jen čte
// `dormant stav --json`, takže tu jsou pouze akce, které nic nemění.

struct MenuPohled: View {
    let store: StavStore
    @State private var vypisKontroly: String?

    /// `vypisKontroly` předvyplňují jen testy, aby šlo změřit, že je
    /// výsledek kontroly v menu opravdu vidět.
    init(store: StavStore, vypisKontroly: String? = nil) {
        self.store = store
        _vypisKontroly = State(initialValue: vypisKontroly)
    }

    @State private var vyskaSeznamu: CGFloat = 0

    /// Kolik výšky může seznam zabrat, aby se menu i s proužky vešlo na obrazovku.
    static var maxVyskaSeznamu: CGFloat {
        min(600, (NSScreen.main?.visibleFrame.height ?? 800) * 0.6)
    }

    @State private var ukazatPodrobnosti = false
    @State private var staraAplikace: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            hlavicka

            if store.chybiPrikaz {
                KartaInstalace(store: store)
            } else {
                prouzky
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        obsah
                    }
                    .padding(.bottom, 4)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: VyskaSeznamu.self, value: g.size.height)
                    })
                }
                .onPreferenceChange(VyskaSeznamu.self) { vyskaSeznamu = $0 }
                // Posuvná oblast sama o výšku neříká a okno menu by ji smrsklo na jeden řádek.
                .frame(height: min(max(vyskaSeznamu, 40), Self.maxVyskaSeznamu))

                if let vypis = vypisKontroly {
                    VysledekKontroly(vypis: vypis,
                                     skryt: { vypisKontroly = nil },
                                     celeHlaseni: { otevriHlaseni() })
                }

                Divider()
                PatickaMenu(store: store, vypisKontroly: $vypisKontroly)
            }
        }
        .padding(12)
        .frame(width: 360)
        .task {
            staraAplikace = Prevod.staraAplikace(
                slozky: Prevod.slozkyAplikaci(domov: store.cli.domov))
            await store.obnovRychle()
        }
    }

    // MARK: - Hlavička

    private var hlavicka: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Projekty").font(.headline)
                Spacer()
                if store.nacita { ProgressView().controlSize(.small) }
                if !store.chybiPrikaz {
                    // Popisek místo jen ikony: v okně menu se nápověda
                    // po najetí myší neukáže, dokud aplikace není aktivní.
                    Button { Okna.spolecna.otevriProjekty(store) } label: {
                        Label("V okně", systemImage: "macwindow")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("Otevřít přehled projektů v okně")
                    .accessibilityLabel("Otevřít přehled projektů v okně")
                }
            }
            if let globalni = store.globalniAkce {
                Text(globalni).font(.caption).foregroundStyle(.secondary)
            } else if store.automatBezi {
                Text("Probíhá automatická kontrola…")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let s = store.stav {
                Text(Formatovani.souhrn(s))
                    .font(.caption).foregroundStyle(.secondary)
            } else if !store.chybiPrikaz {
                Text("Načítám stav…").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Proužky s chybou a aktualizací (8)

    @ViewBuilder private var prouzky: some View {
        if let verze = store.aktualizace.cekajici {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
                    .accessibilityHidden(true)
                Text(Aktualizace.textProuzku(verze)).font(.caption)
                Spacer()
                Button("Zobrazit") { store.aktualizace.zkontroluj() }
                    .buttonStyle(.link).font(.caption)
            }
            .padding(8)
            .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        }

        if let chyba = store.chyba {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(chyba).font(.caption)
                        .accessibilityLabel("Chyba: \(chyba)")
                    Spacer()
                    Button(ukazatPodrobnosti ? "Skrýt" : "Podrobnosti") {
                        ukazatPodrobnosti.toggle()
                    }
                    .buttonStyle(.link).font(.caption)
                }
                if ukazatPodrobnosti, let detail = store.podrobnostiChyby {
                    Text(detail)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxHeight: 90)
                }
            }
            .padding(8)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }

        if let chybaAkce = store.chybaAkce {
            HStack(spacing: 6) {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    .accessibilityHidden(true)
                Text(chybaAkce).font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Chyba: \(chybaAkce)")
                Spacer()
                Button("Skrýt") { store.smazChybuAkce() }
                    .buttonStyle(.link).font(.caption)
            }
            .padding(8)
            .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }

        if let staraAplikace {
            StaraAplikaceProuzek(aplikace: staraAplikace) { self.staraAplikace = nil }
        }

        UcetProuzek(store: store)

        if store.cli.chybiInstalace {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .accessibilityHidden(true)
                Text("Denní kontrola není nastavená").font(.caption)
                Spacer()
                Button("Nastavit") { nainstaluj() }
                    .buttonStyle(.link).font(.caption)
                    .help("Nainstaluje příkaz dormant a denní kontrolu v 10:07")
                    .disabled(store.probihaAkce)
            }
            .foregroundStyle(.secondary)
        }

        if store.jeKAktualizaci {
            ProuzekAktualizace(stara: store.cli.jeJenStaraInstalace ? nil : store.verzePrikazu,
                               nova: store.verzePribaleneho ?? "",
                               noveSestaveni: store.jeNoveSestaveni,
                               pracuje: store.probihaAkce, aktualizuj: nainstaluj)
        }
    }

    // MARK: - Sekce

    @ViewBuilder private var obsah: some View {
        SeznamProjektu(store: store)
    }

    // MARK: - Výsledek kontroly

    private func otevriHlaseni() {
        store.prectiHlaseni()
        Okna.spolecna.otevri(id: "hlaseni", titulek: String(localized: "Hlášení automatu"),
                             sirka: 520, vyska: 400) {
            HlaseniPohled(store: store, oknoId: "hlaseni")
        }
    }

    /// Instalace nebo aktualizace přibaleného příkazu (4.1).
    private func nainstaluj() {
        Task {
            store.smazChybuAkce()
            do { _ = try await store.nainstalujPrikaz() }
            catch { store.nahlasChybu(error) }
        }
    }

}

private struct VyskaSeznamu: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Je k dispozici novější příkaz. Starý nemusí umět, co aplikace nabízí
/// (třeba GitHub účty), proto má být vidět na první pohled.
struct ProuzekAktualizace: View {
    /// `nil` = nainstalovaný je ještě spanek z verze 1.1.
    let stara: String?
    let nova: String
    /// Stejná verze, jiné sestavení (vývojová verze aplikace).
    var noveSestaveni = false
    let pracuje: Bool
    let aktualizuj: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title2).foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(noveSestaveni ? "Nové sestavení příkazu" : "Nová verze \(nova)").font(.callout).bold()
                Text(noveSestaveni ? String(localized: "Nainstalovaný je starší sestavení")
                     : stara.map { String(localized: "Nainstalovaný je příkaz \($0)") }
                        ?? String(localized: "Nainstalovaný je ještě spanek 1.1"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Aktualizovat", action: aktualizuj)
                .buttonStyle(.borderedProminent)
                .disabled(pracuje)
        }
        .padding(8)
        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Výsledek „Zkontrolovat teď“. Text se vykresluje v plné výšce, ne
/// v posuvné oblasti — ta uvnitř menu (které je samo posuvné) nedostane
/// žádnou výšku a rámeček zůstane prázdný. Dlouhý výpis se ořízne
/// a odkáže do hlášení, kde je místo.
struct VysledekKontroly: View {
    let vypis: String
    let skryt: () -> Void
    let celeHlaseni: () -> Void

    /// Kolik řádků se do menu vejde, než se odkáže na celé hlášení.
    static let maxRadku = 12

    private var text: String { vypis.isEmpty ? String(localized: "Není co hlásit.") : vypis }
    private var dlouhy: Bool {
        text.components(separatedBy: "\n").count > Self.maxRadku
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Kontrola nanečisto").font(.caption).bold()
                Spacer()
                Button("Skrýt", action: skryt).buttonStyle(.link).font(.caption)
            }
            Text(text)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(Self.maxRadku)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if dlouhy {
                Button("Celé hlášení", action: celeHlaseni)
                    .buttonStyle(.link).font(.caption)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        .help("Projde projekty jako denní automat, ale nic neuspí ani nesmaže.")
    }
}

/// Patička menu. Menu je široké 360 px, takže se sem čtyři popisky
/// nevejdou — obnovení a nastavení jsou ikony s nápovědou a popiskem
/// pro VoiceOver. Šířku hlídá test.
struct PatickaMenu: View {
    let store: StavStore
    @Binding var vypisKontroly: String?

    var body: some View {
        HStack(spacing: 8) {
            Button { Task { await store.obnovRychle() } } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(store.nacita)
            .help("Obnovit stav")
            .accessibilityLabel("Obnovit stav")

            Button("Zkontrolovat teď") {
                Task { vypisKontroly = await store.kontrolaTed() }
            }
            .disabled(store.probihaAkce)
            .help("Projde projekty jako denní automat, ale nic neuspí ani nesmaže.")

            Spacer(minLength: 8)

            Button { otevriNastaveni() } label: {
                Image(systemName: "gearshape")
            }
            .help("Nastavení")
            .accessibilityLabel("Nastavení")

            Button("Ukončit") { NSApplication.shared.terminate(nil) }
                .help("Ukončit Dormant")
        }
        .font(.callout)
    }

    /// Vlastní okno, ne `SettingsLink`: aplikace je LSUIElement, takže
    /// okno ze scény `Settings` zůstane za ostatními a kliknutí vypadá,
    /// jako by se nic nestalo. `Okna` okno zvedne a aplikaci aktivuje.
    private func otevriNastaveni() {
        Okna.spolecna.otevriNastaveni(store)
    }
}

// MARK: - Pomocné sekce

struct Sekce<Obsah: View>: View {
    let nazev: String
    let pocet: Int
    @ViewBuilder let obsah: () -> Obsah

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(nazev) (\(pocet))")
                .font(.caption).bold().foregroundStyle(.secondary)
            obsah()
        }
    }
}

struct SbalitelnaSekce<Obsah: View>: View {
    let nazev: String
    let pocet: Int
    @Binding var rozbaleno: Bool
    let vychoziRozbaleno: Bool
    @ViewBuilder let obsah: () -> Obsah
    @State private var nastaveno = false

    var body: some View {
        DisclosureGroup(isExpanded: $rozbaleno) {
            obsah()
        } label: {
            Text("\(nazev) (\(pocet))")
                .font(.caption).bold().foregroundStyle(.secondary)
        }
        .onAppear {
            guard !nastaveno else { return }
            nastaveno = true
            rozbaleno = vychoziRozbaleno
        }
    }
}
