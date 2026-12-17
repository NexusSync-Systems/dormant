import SwiftUI

// Plán uspání podle zadání 5.3:
//  1. `uspi --zkouska` a čitelný výpis (velikosti, klíče zvýrazněné),
//  2. kód 2 → „Nejde bezpečně uspat“ se seznamem důvodů, bez možnosti uspat i tak,
//  3. kód 0 → Uspat / Zrušit, po potvrzení `uspi --ano` a výsledek.
// GITHUB-SPEC 5.3: když jdou všechny blokace vyřešit (nepushnuté větve a tagy,
// rozdělaná práce), nabídne se akce. Nejdřív zkouška s přepínači (co přesně
// odejde, kontrola tajemství), pak potvrzení a teprve potom push.

struct PlanUspaniPohled: View {
    let store: StavStore
    let projekt: Projekt
    let oknoId: String

    @State private var plan: PlanUspani?
    @State private var poUspani: PlanUspani?
    @State private var chyba: String?
    @State private var pracuje = true
    /// Řešení, které uživatel zvolil; plán pak ukazuje, co odejde na GitHub.
    @State private var reseni: ReseniBlokaci?
    /// Po založení repa v tomhle okně: jeho adresa (G4).
    @State private var zalozeno: String?

    init(store: StavStore, projekt: Projekt, oknoId: String,
         plan: PlanUspani? = nil, reseni: ReseniBlokaci? = nil) {
        self.store = store
        self.projekt = projekt
        self.oknoId = oknoId
        _plan = State(initialValue: plan)
        _reseni = State(initialValue: reseni)
        _pracuje = State(initialValue: plan == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let poUspani {
                hotovo(poUspani)
            } else if let chyba {
                chybaPohled(chyba)
            } else if let plan {
                if plan.jdeUspat { planPohled(plan) } else { blokovano(plan) }
            } else {
                prubeh(String(localized: "Zjišťuji, co by se stalo…"))
            }
        }
        .padding(16)
        // Pevná ideální šířka: dlouhé důvody a seznamy souborů se zalomí,
        // místo aby okno roztáhly přes celou obrazovku.
        .frame(minWidth: 460, idealWidth: 480, maxWidth: 720, minHeight: 300, alignment: .topLeading)
        .task { if plan == nil { await pripravPlan() } }
    }

    // MARK: - Kroky

    private func pripravPlan() async {
        pracuje = true
        do {
            plan = try await store.plan(projekt)
        } catch {
            chyba = StavStore.popisChyby(error)
        }
        pracuje = false
    }

    /// Zkouška s přepínači: nic nepošle, jen řekne, co by odešlo, a zkontroluje tajemství.
    private func pripravReseni(_ r: ReseniBlokaci) async {
        pracuje = true
        do {
            let p = try await store.plan(projekt, reseni: r)
            reseni = p.jdeUspat ? r : nil
            plan = p
        } catch {
            chyba = StavStore.popisChyby(error)
        }
        pracuje = false
    }

    private func uspi() async {
        pracuje = true
        chyba = nil
        do {
            let vysledek = try await store.uspi(projekt, reseni: reseni)
            if vysledek.jdeUspat {
                poUspani = vysledek
            } else {
                // Mezitím se něco změnilo (nebo GitHub push odmítl) — ukážeme důvody.
                reseni = nil
                plan = vysledek
            }
        } catch {
            chyba = StavStore.popisChyby(error)
        }
        pracuje = false
    }

    // MARK: - Obrazovky

    private func prubeh(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func planPohled(_ plan: PlanUspani) -> some View {
        Text(reseni == nil ? "Uspat \(projekt.name)?" : "Poslat na GitHub a uspat \(projekt.name)?")
            .font(.headline)
        if let zalozeno { zalozenoPohled(zalozeno) }
        if let url = plan.url {
            Text(plan.vetev.map { String(localized: "\(url) · větev \($0)") } ?? url)
                .font(.caption).foregroundStyle(.secondary)
                .textSelection(.enabled).lineLimit(2)
        }

        // Obsah se posouvá, nadpis a tlačítka zůstávají vidět (dlouhé seznamy klíčů a souborů).
        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(plan.radky) { r in
                HStack(alignment: .firstTextBaseline) {
                    Text(r.popis).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(r.hodnota).monospacedDigit()
                    if let p = r.poznamka {
                        Text("→ \(p)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))

        if reseni != nil, let o = plan.odeslani { odeslaniPohled(o) }

        if !plan.klice.isEmpty { klicePohled(plan.klice) }

        if let karantena = plan.karantena {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .accessibilityHidden(true)
                Text("Karanténa \(karantena)").font(.caption)
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        }
        .padding(.trailing, 4)
        }

        if pracuje {
            prubeh(String(localized: "Uspávám \(projekt.name)…"))
        } else {
            HStack {
                Spacer()
                Button("Zrušit") { Okna.spolecna.zavri(id: oknoId) }
                    .keyboardShortcut(.cancelAction)
                Button(reseni.map { Self.potvrzeni($0) } ?? String(localized: "Uspat")) { Task { await uspi() } }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    static func potvrzeni(_ r: ReseniBlokaci) -> String {
        switch (r.pushnout, r.zalozniVetev) {
        case (true, true): return String(localized: "Pushnout, zálohovat a uspat")
        case (true, false): return String(localized: "Pushnout a uspat")
        default: return String(localized: "Zálohovat a uspat")
        }
    }

    /// Souhrn toho, co přesně odejde na GitHub (5.3: „každá měnící akce má potvrzení“).
    private func odeslaniPohled(_ o: OdeslaniNaGitHub) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.circle.fill").foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("Na GitHub odejde").bold()
            }
            .font(.callout)
            ForEach(o.branches) { v in
                VStack(alignment: .leading, spacing: 1) {
                    Text("větev \(v.name): \(Formatovani.commity(v.commits))").font(.callout)
                    ForEach(v.subjects, id: \.self) { s in
                        Text(s).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
            }
            if !o.tags.isEmpty {
                Text("tagy: \(o.tags.joined(separator: ", "))").font(.callout)
            }
            if let z = o.backupBranch {
                VStack(alignment: .leading, spacing: 1) {
                    Text("rozdělaná práce do nové větve \(z)").font(.callout)
                    ForEach(o.backupFiles.prefix(12), id: \.self) { f in
                        Text(f).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    if o.backupFiles.count > 12 {
                        Text("… a dalších \(o.backupFiles.count - 12)").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Tvoje větev zůstane, jak je. Po probuzení ti Dormant řekne, kde práce je.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("Nikdy s --force. Soubory jsem zkontroloval: žádná tajemství ani soubory nad 50 MB.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private func klicePohled(_ klice: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .accessibilityHidden(true)
                Text("Klíče a tajemství půjdou do trezoru").bold()
            }
            .font(.callout)
            ForEach(klice, id: \.self) { k in
                Text(k).font(.system(.caption, design: .monospaced))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.yellow.opacity(0.5)))
    }

    @ViewBuilder private func blokovano(_ plan: PlanUspani) -> some View {
        let nalez = plan.blokace.contains(where: \.jeNalez)
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.red)
                .accessibilityHidden(true)
            Text(nalez ? "Na GitHub jsem nic neposlal" : "Nejde bezpečně uspat").font(.headline)
        }
        Text(nalez ? String(localized: "\(projekt.name) — v tom, co by odešlo, je tajemství nebo příliš velký soubor. Odstraň ho z commitů (nebo přidej do .gitignore) a zkus to znovu.")
                   : projekt.name)
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(plan.duvody, id: \.self) { d in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                    Text(d).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
            if plan.duvody.isEmpty {
                Text(plan.vystup).font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))

        if let zalozeno { zalozenoPohled(zalozeno) }
        if ZalozeniRepa.nabidnout(plan.blokace) {
            ZalozeniRepaPohled(store: store, projekt: projekt) { url in
                zalozeno = url
                self.plan = nil
                await pripravPlan()
            }
        } else if !nalez, let r = ReseniBlokaci.pro(plan.blokace) {
            reseniPohled(r)
        } else if plan.blokace.isEmpty, store.jeKAktualizaci {
            // Starý příkaz neumí `--json`, takže aplikace nezná kódy blokací
            // a nemůže nabídnout řešení.
            aktualizacePohled
        }
        if case .autorizovatSSO(let org, let adresa)? = RadaKBlokaci.pro(plan.blokace) {
            radaOrganizace(text: String(localized: "Organizace \(org) používá jednotné přihlášení (SAML SSO). Přihlášení Dormantu pro ni autorizuj na GitHubu a zkus to znovu."),
                           tlacitko: String(localized: "Autorizovat pro \(org)"), adresa: adresa)
        } else if case .povolitVOrganizaci(let org, let spravce, let zadost)? = RadaKBlokaci.pro(plan.blokace) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Organizace \(org) musí aplikaci Dormant povolit. Když jsi její správce, povol ji v nastavení organizace (Third-party access → Dormant → Grant). Jinak o to požádej — správce dostane upozornění.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    if let zadost { Button("Požádat o povolení") { NSWorkspace.shared.open(zadost) } }
                    if let spravce { Button("Nastavení organizace") { NSWorkspace.shared.open(spravce) } }
                }
            }
            .padding(10)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        } else if RadaKBlokaci.pro(plan.blokace) == .zapis, let web = projekt.webovaAdresa {
            HStack {
                Text("Na GitHubu si můžeš udělat vlastní fork a commity poslat tam.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Otevřít na GitHubu") { NSWorkspace.shared.open(web) }
            }
        } else if let rada = RadaKBlokaci.pro(plan.blokace) {
            HStack {
                Text(rada == .prihlasit ? "Přihlášení ke GitHubu vypršelo nebo bylo odvoláno."
                                        : "Přístup k repozitáři má jiný účet, nebo ho zatím nepřipojil.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(rada == .prihlasit ? "Přihlásit znovu…" : "Účty GitHubu…") {
                    Okna.spolecna.otevriNastaveni(store, zalozka: .github)
                }
            }
        }
        }
        .padding(.trailing, 4)
        }

        HStack {
            Button("Otevřít v Terminálu") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.terminal)
            }
            .disabled(Externi.terminal == nil)
            Button("Otevřít ve VS Code") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.vsCode)
            }
            .disabled(Externi.vsCode == nil)
            Spacer()
            Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func zalozenoPohled(_ url: String) -> some View {
        Label("Repo je na GitHubu: \(url)", systemImage: "checkmark.circle.fill")
            .font(.callout).foregroundStyle(.green)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func radaOrganizace(text: String, tlacitko: String, adresa: URL?) -> some View {
        HStack {
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let adresa {
                Button(tlacitko) { NSWorkspace.shared.open(adresa) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private var aktualizacePohled: some View {
        HStack(spacing: 8) {
            Text("Pushnout nebo uložit do záložní větve umí až novější příkaz dormant, který je v aplikaci.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if pracuje {
                ProgressView().controlSize(.small)
            } else {
                Button("Aktualizovat a zkusit znovu") { Task { await aktualizujAZkus() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private func aktualizujAZkus() async {
        pracuje = true
        do {
            _ = try await store.nainstalujPrikaz()
            plan = nil
            await pripravPlan()
        } catch {
            chyba = StavStore.popisChyby(error)
            pracuje = false
        }
    }

    private func reseniPohled(_ r: ReseniBlokaci) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r.zalozniVetev
                 ? (r.pushnout
                    ? String(localized: "Rozdělanou práci uložím do nové větve dormant/zaloha-… a pošlu na GitHub spolu s nepushnutými commity. Tvoje větev i složka zůstanou, jak jsou, dokud projekt neusne.")
                    : String(localized: "Rozdělanou práci uložím do nové větve dormant/zaloha-… a pošlu na GitHub. Tvoje větev i složka zůstanou, jak jsou, dokud projekt neusne."))
                 : String(localized: "Commity a tagy, které chybí na GitHubu, tam pošlu (bez --force) a projekt uspím."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Nejdřív ukážu, co přesně odejde.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if pracuje {
                    ProgressView().controlSize(.small)
                } else {
                    Button(r.popisTlacitka) { Task { await pripravReseni(r) } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder private func hotovo(_ plan: PlanUspani) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill").foregroundStyle(.indigo)
                .accessibilityHidden(true)
            Text("\(projekt.name) spí").font(.headline)
        }
        if let vysledek = plan.vysledek {
            Text(vysledek.replacingOccurrences(of: "💤", with: "")
                    .trimmingCharacters(in: .whitespaces))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !plan.klice.isEmpty {
            Text("V trezoru: \(plan.klice.joined(separator: ", "))")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(plan.poznamky, id: \.self) { p in
            Text(p).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        HStack {
            Button("Ukázat ve Finderu") { Externi.veFinderu(projekt.path) }
            Spacer()
            Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func chybaPohled(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Uspání se nepovedlo").font(.headline)
        }
        ScrollView {
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer(minLength: 0)
        HStack {
            Button("Otevřít v Terminálu") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.terminal)
            }
            .disabled(Externi.terminal == nil)
            Spacer()
            Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                .keyboardShortcut(.defaultAction)
        }
    }
}
