import SwiftUI
import AppKit

// GitHub účty v Nastavení, okno přihlášení a části pro úvod a menu
// (docs/GITHUB-SPEC.md, 3.1 a 5). Stav účtů dává `dormant ucty --json`.

// MARK: - Nastavení → GitHub

struct GitHubZalozka: View {
    let store: StavStore
    @State private var chyba: String?
    @State private var kOdhlaseni: Ucet?

    private var ucty: SpravceUctu { store.ucty }

    var body: some View {
        ZalozkaRam(chyba: chyba ?? ucty.chyba, pracuje: false) {
            Form {
                Section {
                    if ucty.ucty.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Žádný účet není připojený.")
                            Text("Dormant teď používá přihlášení, které máš nastavené v gitu. S připojeným účtem dosáhne i na soukromé repozitáře.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(ucty.ucty) { ucet in
                        RadekUctu(ucet: ucet,
                                  automat: { zapnout in proved { try ucty.nastavAutomat(ucet, zapnout) } },
                                  prihlasit: { Okna.spolecna.otevriPrihlaseni(store, ucet: ucet) },
                                  odhlasit: { kOdhlaseni = ucet })
                    }
                    HStack {
                        Menu("Přidat účet…") {
                            Button("Přidat GitHub Enterprise…") { Okna.spolecna.otevriEnterprise(store) }
                        } primaryAction: {
                            Okna.spolecna.otevriPrihlaseni(store)
                        }
                        .fixedSize()
                        Spacer()
                        if ucty.zjistuje {
                            ProgressView().controlSize(.small)
                        } else if !ucty.ucty.isEmpty {
                            Button("Ověřit znovu") { Task { await ucty.obnov() } }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dormant nic nepushuje bez tvého kliknutí. Automat jen čte. Přihlášení je uložené v Klíčence tohohle Macu.")
                        Link("Spravovat přístup Dormantu na GitHubu", destination: GitHubHostitel.spravaPristupu)
                            .foregroundStyle(Color.accentColor)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
        }
        .task { await ucty.obnov() }
        .alert("Odhlásit účet \(kOdhlaseni?.login ?? "")?",
               isPresented: Binding(get: { kOdhlaseni != nil }, set: { if !$0 { kOdhlaseni = nil } }),
               presenting: kOdhlaseni) { ucet in
            Button("Odhlásit", role: .destructive) { proved { try ucty.odhlas(ucet) } }
            Button("Zrušit", role: .cancel) {}
        } message: { _ in
            Text("Přihlášení se smaže z Klíčenky, projekty zůstanou, jak jsou. Povolení na GitHubu tím nezanikne, zrušíš ho na github.com/settings/applications.")
        }
    }

    private func proved(_ prace: () throws -> Void) {
        chyba = nil
        do { try prace() } catch { chyba = StavStore.popisChyby(error) }
    }
}

private struct RadekUctu: View {
    let ucet: Ucet
    let automat: (Bool) -> Void
    let prihlasit: () -> Void
    let odhlasit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Avatar(ucet: ucet, velikost: 32)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(ucet.login).bold()
                        if let jmeno = ucet.jmeno, jmeno != ucet.login {
                            Text(jmeno).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Text("\(ucet.hostitel) · \(ucet.stav.popis)")
                        .font(.caption)
                        .foregroundStyle(ucet.stav.potrebujePrihlaseni ? Color.orange : Color.secondary)
                    if !ucet.organizace.isEmpty {
                        Text("Organizace: \(ucet.organizace.joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                if ucet.stav.potrebujePrihlaseni { Button("Přihlásit", action: prihlasit) }
                Button("Odhlásit…", action: odhlasit)
            }
            Toggle("Použít pro automat na pozadí",
                   isOn: Binding(get: { ucet.proAutomat }, set: automat))
                .font(.callout)
        }
    }
}

struct Avatar: View {
    let ucet: Ucet
    let velikost: CGFloat

    var body: some View {
        AsyncImage(url: ucet.avatar) { $0.resizable() } placeholder: {
            Circle().fill(.quaternary)
                .overlay(Text(ucet.login.prefix(1).uppercased()).font(.system(size: velikost / 2)))
        }
        .frame(width: velikost, height: velikost)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Přihlášení

extension Okna {
    /// Nové přihlášení k účtu: na jeho serveru (Enterprise podle servery.tsv).
    func otevriPrihlaseni(_ store: StavStore, ucet: Ucet) {
        let servery = SeznamServeru(slozka: store.cli.dormantHome).nacti()
        if let h = GitHubHostitel.pro(ucet.hostitel, servery: servery) {
            otevriPrihlaseni(store, zpusob: DeviceFlow(hostitel: h))
        } else {
            otevriEnterprise(store, adresa: ucet.hostitel)
        }
    }

    func otevriEnterprise(_ store: StavStore, adresa: String = "") {
        otevri(id: "enterprise", titulek: "GitHub Enterprise Server", sirka: 440, vyska: 330) {
            EnterprisePohled(store: store, adresa: adresa)
        }
    }

    func otevriPrihlaseni(_ store: StavStore, zpusob: ZpusobPrihlaseni = DeviceFlow(hostitel: .vychozi)) {
        let prubeh = PrubehPrihlaseni(zpusob: zpusob, ucty: store.ucty)
        otevri(id: "prihlaseni", titulek: String(localized: "Připojit GitHub"), sirka: 400, vyska: 300,
               priZavreni: { MainActor.assumeIsolated { prubeh.zrus() } }) {
            PrihlaseniPohled(prubeh: prubeh, zavrit: { Okna.spolecna.zavri(id: "prihlaseni") })
        }
    }
}

struct PrihlaseniPohled: View {
    let prubeh: PrubehPrihlaseni
    let zavrit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            obsah
            Spacer(minLength: 0)
            tlacitka
        }
        .padding(20)
        .frame(minWidth: 380, minHeight: 280)
        .onAppear { if prubeh.krok == .pripravuji { prubeh.zacni() } }
    }

    @ViewBuilder private var obsah: some View {
        switch prubeh.krok {
        case .pripravuji:
            ceka(String(localized: "Připravuji přihlášení…"))
        case .cekam(let kod):
            Text("Zadej na GitHubu tento kód:")
            Text(kod.kodUzivatele)
                .font(.system(size: 34, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
                .accessibilityLabel(String(localized: "Kód \(kod.kodUzivatele.map(String.init).joined(separator: " "))"))
            Button("Zkopírovat a otevřít GitHub") {
                Externi.zkopiruj(kod.kodUzivatele)
                NSWorkspace.shared.open(kod.adresa)
            }
            .keyboardShortcut(.defaultAction)
            ceka(String(localized: "Čekám na potvrzení…"))
            Text("Další účet připojíš tak, že se na GitHubu nejdřív přepneš na něj.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        case .ukladam:
            ceka(String(localized: "Ukládám přihlášení do Klíčenky…"))
        case .hotovo(let login):
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 36)).foregroundStyle(.green)
                .accessibilityHidden(true)
            Text("Připojeno jako \(login)").font(.headline)
        case .chyba(let text):
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30)).foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Chyba: \(text)")
        }
    }

    @ViewBuilder private var tlacitka: some View {
        HStack {
            switch prubeh.krok {
            case .hotovo:
                Spacer()
                Button("Hotovo", action: zavrit).keyboardShortcut(.defaultAction)
            case .chyba:
                Button("Zavřít", action: zavrit)
                Spacer()
                Button("Zkusit znovu") { prubeh.zacni() }.keyboardShortcut(.defaultAction)
            default:
                Button("Zrušit", action: zavrit).keyboardShortcut(.cancelAction)
                Spacer()
            }
        }
    }

    private func ceka(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Úvodní krok

struct UvodGitHub: View {
    let store: StavStore
    let dal: () -> Void

    private var pripojeny: Bool { !store.ucty.ucty.isEmpty }
    private var volitelne: Bool { store.ucty.bezUctu?.staci == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GitHub").font(.callout).bold()
            if pripojeny {
                Text("Připojeno: \(store.ucty.ucty.map(\.login).joined(separator: ", "))")
                Text("Další účty přidáš v Nastavení → GitHub.").font(.caption).foregroundStyle(.secondary)
            } else {
                if volitelne {
                    Text("Tvoje repozitáře jsou dostupné i bez přihlášení. Účet připojit můžeš, ale nemusíš.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Než Dormant projekt uspí, ověří, že je celý na GitHubu. S připojeným účtem to zvládne i u soukromých repozitářů. Bez tvého kliknutí nic nepushuje.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                if pripojeny {
                    Spacer()
                    Button("Pokračovat", action: dal).keyboardShortcut(.defaultAction)
                } else {
                    Button("Přeskočit", action: dal)
                        .help("Použije se přihlášení, které máš nastavené v gitu")
                    Spacer()
                    Button("Připojit GitHub…") { Okna.spolecna.otevriPrihlaseni(store) }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .task { await store.ucty.zjistiPristupBezUctu() }
    }
}

// MARK: - Menu

/// Proužek v menu: účet přišel o přihlášení, jeho projekty se neuspí.
struct UcetProuzek: View {
    let store: StavStore

    var body: some View {
        if let ucet = store.ucty.ucty.first(where: { $0.stav.potrebujePrihlaseni }) {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.badge.exclamationmark").foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text("Účet \(ucet.login) vyžaduje nové přihlášení").font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Přihlásit") { Okna.spolecna.otevriNastaveni(store, zalozka: .github) }
                    .buttonStyle(.link).font(.caption)
            }
            .padding(8)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// Štítek účtu na řádku projektu. Jen když je účtů víc, jinak nic neříká.
struct StitekUctu: View {
    let store: StavStore
    let projekt: Projekt

    var body: some View {
        if store.ucty.ucty.count > 1, let ucet = store.ucty.ucty.first(where: { $0.id == projekt.account }) {
            HStack(spacing: 3) {
                Avatar(ucet: ucet, velikost: 12)
                Text(ucet.login).font(.caption2).lineLimit(1)
            }
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(.quaternary.opacity(0.5), in: Capsule())
            .help("Účet \(ucet.id)")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Účet \(ucet.login)")
        }
    }
}

// MARK: - GitHub Enterprise Server (GITHUB-SPEC 3.2)

/// Adresa serveru a Client ID OAuth aplikace Dormant, kterou na serveru zaregistroval správce.
/// Pak stejné přihlášení přes Device Flow jako na github.com.
struct EnterprisePohled: View {
    let store: StavStore
    @State var adresa: String
    @State private var clientID = ""
    @State private var chyba: String?

    init(store: StavStore, adresa: String = "") {
        self.store = store
        _adresa = State(initialValue: adresa)
        if let h = GitHubHostitel.normalizuj(adresa),
           let s = SeznamServeru(slozka: store.cli.dormantHome).nacti().first(where: { $0.nazev == h }) {
            _clientID = State(initialValue: s.clientID)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Připojit GitHub Enterprise Server").font(.headline)
            Text("Správce serveru musí zaregistrovat OAuth aplikaci Dormant se zapnutým Device Flow (Settings → Developer settings → OAuth Apps) a dát ti její Client ID. Client ID není tajné.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Server").foregroundStyle(.secondary)
                    TextField("Server", text: $adresa, prompt: Text("github.firma.cz"))
                        .textFieldStyle(.roundedBorder).labelsHidden()
                }
                GridRow {
                    Text("Client ID").foregroundStyle(.secondary)
                    TextField("Client ID", text: $clientID, prompt: Text("Ov23li…"))
                        .textFieldStyle(.roundedBorder).labelsHidden()
                        .font(.system(.body, design: .monospaced))
                }
            }
            if let chyba {
                Text(chyba).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Zrušit") { Okna.spolecna.zavri(id: "enterprise") }
                    .keyboardShortcut(.cancelAction)
                Button("Pokračovat k přihlášení") { pokracuj() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(adresa.isEmpty || clientID.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 300)
    }

    private func pokracuj() {
        do {
            let h = try SeznamServeru(slozka: store.cli.dormantHome).pridej(adresa: adresa, clientID: clientID)
            Okna.spolecna.zavri(id: "enterprise")
            Okna.spolecna.otevriPrihlaseni(store, zpusob: DeviceFlow(hostitel: h))
        } catch {
            chyba = StavStore.popisChyby(error)
        }
    }
}
