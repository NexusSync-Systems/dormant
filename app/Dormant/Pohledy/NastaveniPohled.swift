import SwiftUI
import AppKit

// Nastavení podle zadání 5.5. Hodnoty se čtou ze `dormant stav --json`
// (aplikace config sama nerozebírá) a zapisují přes `ZapisConfigu`:
// atomicky, s ověřením, že `dormant` pořád funguje.
//
// Jedinou výjimkou je spouštění po přihlášení — to není v configu,
// o tom rozhoduje systém (`SMAppService`, zadání 3).

/// Záložky Nastavení. Vlastní lišta, ne `TabView`: v obyčejném okně
/// (ne ve scéně `Settings`) vykreslí SwiftUI záložky jako segmentovaný
/// přepínač a ikony z `Label` zahodí.
enum ZalozkaNastaveni: String, CaseIterable, Identifiable {
    case obecne, slozky, github, ochrana, ai, notifikace

    var id: String { rawValue }

    var nazev: String {
        switch self {
        case .obecne: return String(localized: "Obecné")
        case .slozky: return String(localized: "Složky")
        case .github: return "GitHub"
        case .ochrana: return String(localized: "Ochrana")
        case .ai: return "AI"
        case .notifikace: return String(localized: "Notifikace")
        }
    }

    var ikona: String {
        switch self {
        case .obecne: return "gearshape"
        case .slozky: return "folder"
        case .github: return "person.crop.circle"
        case .ochrana: return "shield"
        case .ai: return "sparkles"
        case .notifikace: return "bell"
        }
    }
}

/// Vybraná záložka je mimo pohled, aby ji šlo přepnout i v už otevřeném okně.
@Observable
final class VyberNastaveni {
    static let spolecny = VyberNastaveni()
    var zalozka: ZalozkaNastaveni = .obecne
}

extension Okna {
    /// Otevře Nastavení, případně rovnou na dané záložce.
    func otevriNastaveni(_ store: StavStore, zalozka: ZalozkaNastaveni? = nil) {
        if let zalozka {
            VyberNastaveni.spolecny.zalozka = zalozka
        } else if !jeOtevrene("nastaveni") {
            VyberNastaveni.spolecny.zalozka = .obecne
        }
        otevri(id: "nastaveni", titulek: String(localized: "Nastavení"), sirka: 500, vyska: 440) {
            NastaveniPohled(store: store)
        }
    }
}

struct NastaveniPohled: View {
    let store: StavStore
    @Bindable private var vyber = VyberNastaveni.spolecny

    init(store: StavStore) { self.store = store }

    var body: some View {
        VStack(spacing: 0) {
            ListaZalozek(vybrana: $vyber.zalozka)
            Divider()
            obsah.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 500, height: 440)
    }

    @ViewBuilder private var obsah: some View {
        switch vyber.zalozka {
        case .obecne: ObecneZalozka(store: store)
        case .slozky: SlozkyZalozka(store: store)
        case .github: GitHubZalozka(store: store)
        case .ochrana: OchranaZalozka(store: store)
        case .ai: AIZalozka(store: store)
        case .notifikace: NotifikaceZalozka(store: store)
        }
    }
}

/// Lišta nahoře: ikona a pod ní název, vybraná je zvýrazněná.
struct ListaZalozek: View {
    @Binding var vybrana: ZalozkaNastaveni

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ZalozkaNastaveni.allCases) { z in
                let vybrano = z == vybrana
                Button { vybrana = z } label: {
                    VStack(spacing: 3) {
                        Image(systemName: z.ikona)
                            .font(.system(size: 17, weight: .regular))
                            .frame(height: 20)
                        Text(z.nazev).font(.caption)
                    }
                    .foregroundStyle(vybrano ? Color.accentColor : Color.primary)
                    .frame(width: 76, height: 48)
                    .background(vybrano ? Color.accentColor.opacity(0.15) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(z.nazev)
                .accessibilityAddTraits(vybrano ? [.isSelected] : [])
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

// MARK: - Obecné

struct ObecneZalozka: View {
    let store: StavStore
    @State private var chyba: String?

    private var n: Nastaveni? { store.stav?.settings }

    var body: some View {
        ZalozkaRam(chyba: chyba, pracuje: store.globalniAkce != nil) {
            if let n {
                Form {
                    PoleCisla(popis: String(localized: "Uspat po nečinnosti"), jednotka: String(localized: "dní"),
                              hodnota: n.staleDays, rozsah: 7...365) {
                        try await store.nastavCislo("STALE_DAYS", $0, rozsah: 7...365)
                    } chyba: { chyba = $0 }

                    PoleCisla(popis: String(localized: "Upozornit předem"), jednotka: String(localized: "dní"),
                              hodnota: n.warnDays, rozsah: 1...14) {
                        try await store.nastavCislo("WARN_DAYS", $0, rozsah: 1...14)
                    } chyba: { chyba = $0 }

                    PoleCisla(popis: String(localized: "Karanténa"), jednotka: String(localized: "dní"),
                              hodnota: n.quarantineDays, rozsah: 0...60,
                              napoveda: n.quarantineDays == 0
                                ? String(localized: "0 = mazat hned, probuzení pak vždy z GitHubu")
                                : String(localized: "do té doby je probuzení okamžité a bez internetu")) {
                        try await store.nastavCislo("QUARANTINE_DAYS", $0, rozsah: 0...60)
                    } chyba: { chyba = $0 }

                    Section {
                        Prepinac(popis: String(localized: "Automat opravdu uspává"), zapnuto: n.autoApply,
                                 napoveda: n.autoApply
                                    ? String(localized: "Denní kontrola projekty uspává.")
                                    : String(localized: "Denní kontrola jen upozorní, nic neuspí.")) {
                            try await store.nastavPrepinac("AUTO_APPLY", $0)
                        } chyba: { chyba = $0 }
                    }

                    Section {
                        PrihlaseniRadek(store: store)
                    }

                    Section {
                        AktualizaceRadek(aktualizace: store.aktualizace)
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("Stav se ještě nenačetl.").foregroundStyle(.secondary)
            }
        }
    }
}

/// Spouštění po přihlášení (scénář 11). Co se ukáže, rozhoduje jádro
/// (`Prihlaseni.vzhled`) podle stavu od systému a místa, odkud aplikace běží.
struct PrihlaseniRadek: View {
    let store: StavStore
    @State private var chyba: String?

    private var vzhled: VzhledPrihlaseni {
        Prihlaseni.vzhled(stav: store.stavPrihlaseni, cesta: store.cestaAplikace)
    }

    var body: some View {
        let v = vzhled
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Spouštět po přihlášení",
                   isOn: Binding(get: { v.zapnuto }, set: { prepni($0) }))
                .disabled(!v.jdePrepnout)
            Text(v.napoveda).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let varovani = v.varovani {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                        .accessibilityHidden(true)
                    Text(varovani).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Upozornění: \(varovani)")
            }
            if v.nabidnoutNastaveni {
                Button("Otevřít Položky při přihlášení") { Externi.polozkyPrihlaseni() }
                    .font(.caption)
            }
            if let chyba {
                Text(chyba).font(.caption).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { store.obnovPrihlaseni() }
    }

    private func prepni(_ zapnout: Bool) {
        chyba = nil
        do {
            try store.nastavPrihlaseni(zapnout)
        } catch {
            chyba = StavStore.popisChyby(error)
        }
    }
}

/// Automatické aktualizace přes Sparkle. Stav drží jádro (`Aktualizace`).
struct AktualizaceRadek: View {
    let aktualizace: Aktualizace
    var info: [String: Any]? = Bundle.main.infoDictionary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Automaticky hledat aktualizace",
                   isOn: Binding(get: { aktualizace.automaticky },
                                 set: { aktualizace.nastavAutomaticky($0) }))
                .disabled(!aktualizace.dostupne)
            Text(Aktualizace.napovedaAutomaticky(aktualizace.automaticky))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(Aktualizace.popisVerze(kratka: info?["CFBundleShortVersionString"] as? String,
                                            build: info?["CFBundleVersion"] as? String))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Zkontrolovat aktualizace…") { aktualizace.zkontroluj() }
                    .disabled(!aktualizace.dostupne || !aktualizace.jdeZkontrolovat)
            }
            .padding(.top, 4)
        }
    }
}

// MARK: - Složky

struct SlozkyZalozka: View {
    let store: StavStore
    @State private var chyba: String?
    @State private var novaVynechana = ""

    private var n: Nastaveni? { store.stav?.settings }

    var body: some View {
        ZalozkaRam(chyba: chyba, pracuje: store.globalniAkce != nil) {
            if let n {
                Form {
                    Section("Složky s projekty") {
                        ForEach(n.roots, id: \.self) { cesta in
                            HStack {
                                Image(systemName: FileManager.default.fileExists(atPath: cesta)
                                      ? "folder" : "exclamationmark.triangle")
                                    .foregroundStyle(FileManager.default.fileExists(atPath: cesta)
                                                     ? Color.secondary : Color.orange)
                                    .accessibilityLabel(
                                        FileManager.default.fileExists(atPath: cesta)
                                        ? "Složka" : "Složka neexistuje")
                                Text(cesta).font(.caption).lineLimit(1).truncationMode(.head)
                                Spacer()
                                Button("−") { uloz("ROOTS", n.roots.filter { $0 != cesta }) }
                                    .accessibilityLabel("Odebrat složku \(cesta)")
                                    .disabled(n.roots.count <= 1)
                                    .help(n.roots.count <= 1
                                          ? "Aspoň jedna složka tam zůstat musí" : "Odebrat")
                            }
                        }
                        Button("Přidat složku…") { pridejSlozku(n.roots) }
                    }

                    Section("Vynechat složky") {
                        ForEach(n.exclude, id: \.self) { nazev in
                            HStack {
                                Text(nazev).font(.caption)
                                Spacer()
                                Button("−") { uloz("EXCLUDE", n.exclude.filter { $0 != nazev }) }
                                    .accessibilityLabel("Přestat vynechávat \(nazev)")
                            }
                        }
                        HStack {
                            TextField("název složky", text: $novaVynechana)
                                .onSubmit { pridejVynechanou(n.exclude) }
                            Button("Přidat") { pridejVynechanou(n.exclude) }
                                .disabled(novaVynechana.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }

                    PoleCisla(popis: String(localized: "Limit lokálních souborů mimo git"), jednotka: "MB",
                              hodnota: n.preciousMaxMB ?? 200, rozsah: 1...100_000,
                              napoveda: String(localized: "Nad limit se projekt neuspí — mohlo by jít o data, která nejsou nikde jinde.")) {
                        try await store.nastavCislo("PRECIOUS_MAX_MB", $0, rozsah: 1...100_000)
                    } chyba: { chyba = $0 }
                }
                .formStyle(.grouped)
            } else {
                Text("Stav se ještě nenačetl.").foregroundStyle(.secondary)
            }
        }
    }

    private func pridejSlozku(_ stavajici: [String]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Přidat"
        guard panel.runModal() == .OK, let cesta = panel.url?.path else { return }
        guard !stavajici.contains(cesta) else { return }
        uloz("ROOTS", stavajici + [cesta])
    }

    private func pridejVynechanou(_ stavajici: [String]) {
        let nazev = novaVynechana.trimmingCharacters(in: .whitespaces)
        guard !nazev.isEmpty, !stavajici.contains(nazev) else { return }
        uloz("EXCLUDE", stavajici + [nazev])
        novaVynechana = ""
    }

    private func uloz(_ klic: String, _ polozky: [String]) {
        Task {
            chyba = nil
            do { try await store.nastavSeznam(klic, polozky) }
            catch { chyba = StavStore.popisChyby(error) }
        }
    }
}

// MARK: - Ochrana

struct OchranaZalozka: View {
    let store: StavStore
    @State private var chyba: String?
    @State private var zprava: String?

    var body: some View {
        ZalozkaRam(chyba: chyba, pracuje: false) {
            let chranene = store.stav?.chranene ?? []
            if chranene.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Žádný projekt není chráněný.").foregroundStyle(.secondary)
                    Text("Chránit projekt můžeš v menu u jeho řádku, nebo tlačítkem Nechat v notifikaci.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
            } else {
                Form {
                    ForEach(chranene) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name)
                                if let duvod = p.protectedBy {
                                    Text(duvod.popis).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if store.prubeh(p) != nil {
                                ProgressView().controlSize(.small)
                            } else if p.protectedBy?.jdeZrusit ?? true {
                                Button("Zrušit") { zrus(p) }
                            } else {
                                Button("Zrušit") {}
                                    .disabled(true)
                                    .help(p.protectedBy == .souborKeep
                                          ? String(localized: "Tuhle ochranu z aplikace zrušit nejde — smaž v projektu soubor .dormant-keep.")
                                          : String(localized: "Tuhle ochranu z aplikace zrušit nejde — uprav PROTECT v ~/.dormant/config."))
                            }
                        }
                    }
                    if let zprava {
                        Section {
                            Text(zprava).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
    }

    private func zrus(_ p: Projekt) {
        Task {
            chyba = nil
            zprava = nil
            do {
                let vypis = try await store.odchran(p)
                // `odchran` upozorní, když projekt drží ještě něco jiného.
                if vypis.contains("pozor") {
                    zprava = vypis.components(separatedBy: "\n")
                        .first { $0.contains("pozor") }?
                        .trimmingCharacters(in: .whitespaces)
                } else if store.projekt(cesta: p.path)?.state == .chraneny {
                    zprava = String(localized: "\(p.name) je pořád chráněný — drží ho vzor v PROTECT.")
                }
            } catch {
                chyba = StavStore.popisChyby(error)
            }
        }
    }
}

// MARK: - AI

/// Shrnutí „kde jsem skončil“ přes lokální Ollamu (5.5). Seznam modelů
/// i stav Ollamy dává `dormant modely` — aplikace pravidla nekopíruje.
struct AIZalozka: View {
    let store: StavStore
    @State private var chyba: String?
    @State private var vybranyProjekt: String = ""

    private var n: Nastaveni? { store.stav?.settings }

    var body: some View { nastaveni }

    private var nastaveni: some View {
        ZalozkaRam(chyba: chyba, pracuje: store.globalniAkce != nil) {
            if let n {
                Form {
                    Section {
                        Prepinac(popis: String(localized: "Shrnutí při uspání"), zapnuto: n.aiSummary,
                                 napoveda: n.aiSummary
                                    ? String(localized: "Při uspání se zapíše poznámka, kde jsi skončil. Kód ani podklady neopustí Mac.")
                                    : String(localized: "Projekty se uspí bez shrnutí.")) {
                            try await store.nastavPrepinac("AI_SUMMARY", $0)
                        } chyba: { chyba = $0 }
                    }

                    Section("Ollama") {
                        stavOllamy
                        Picker("Model", selection: Binding(
                            get: { n.ollamaModel },
                            set: { ulozModel($0) })) {
                            Text(RadyAI.automaticky(store.ollama)).tag("")
                            ForEach(modely(n), id: \.self) { Text(RadyAI.popis($0, v: store.ollama)).tag($0) }
                        }
                        if let varovani = RadyAI.varovani(vybrany: n.ollamaModel, o: store.ollama) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                    .accessibilityHidden(true)
                                Text(varovani).font(.caption)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let poznamka = RadyAI.poznamkaOPameti(store.ollama) {
                            Text(poznamka).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let rada = RadyAI.doporuceni(store.ollama) {
                            Text(rada).font(.caption).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Section("Poznámky v Obsidianu") {
                        if n.obsidianDir.isEmpty {
                            Text("Vypnuté — při uspání se poznámka nikam nezapisuje.")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(n.obsidianDir)
                                .font(.caption).lineLimit(1).truncationMode(.head)
                        }
                        HStack {
                            Button("Vybrat složku…") { vyberObsidian() }
                            if !n.obsidianDir.isEmpty {
                                Button("Vypnout") { ulozObsidian(nil) }
                            }
                        }
                    }

                    Section("Vyzkoušet") {
                        let bdele = store.stav?.projects.filter { $0.state != .spi } ?? []
                        if bdele.isEmpty {
                            Text("Žádný bdělý projekt, na kterém to zkusit.")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Picker("Projekt", selection: $vybranyProjekt) {
                                ForEach(bdele) { Text($0.name).tag($0.path) }
                            }
                            Button("Vyzkoušet shrnutí") { vyzkousej(bdele) }
                                .disabled(store.probihaAkce)
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("Stav se ještě nenačetl.").foregroundStyle(.secondary)
            }
        }
        .task { await store.zjistiOllamu() }
    }

    @ViewBuilder private var stavOllamy: some View {
        HStack(spacing: 6) {
            if store.ollamaZjistuji {
                ProgressView().controlSize(.small)
                Text("Zjišťuji…").font(.caption).foregroundStyle(.secondary)
            } else if let o = store.ollama {
                Circle()
                    .fill(o.bezi ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(o.bezi ? "Běží" : "Neběží")
                    Text(o.bezi
                         ? "\(o.url) · \(String(localized: "\(o.modely.count) modelů"))"
                         : (o.chyba ?? o.url))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Stav Ollamy neznámý").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Zkusit znovu") { Task { await store.zjistiOllamu() } }
                .disabled(store.ollamaZjistuji)
        }
    }

    /// Modely z Ollamy; nastavený model zůstane v seznamu, i když ho
    /// Ollama (zrovna) nehlásí, aby ho výběr neztratil.
    private func modely(_ n: Nastaveni) -> [String] {
        var seznam = store.ollama?.modely ?? []
        if !n.ollamaModel.isEmpty, !seznam.contains(n.ollamaModel) {
            seznam.append(n.ollamaModel)
        }
        return seznam
    }

    private func ulozModel(_ model: String) {
        Task {
            chyba = nil
            do {
                try await store.nastavConfig("OLLAMA_MODEL",
                                             model.isEmpty ? .prazdno : .text(model))
            } catch {
                chyba = StavStore.popisChyby(error)
            }
        }
    }

    private func vyberObsidian() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Vybrat")
        guard panel.runModal() == .OK, let cesta = panel.url?.path else { return }
        ulozObsidian(cesta)
    }

    private func ulozObsidian(_ cesta: String?) {
        Task {
            chyba = nil
            do {
                try await store.nastavConfig(
                    "OBSIDIAN_DIR", (cesta?.isEmpty ?? true) ? .prazdno : .text(cesta!))
            } catch {
                chyba = StavStore.popisChyby(error)
            }
        }
    }

    private func vyzkousej(_ bdele: [Projekt]) {
        let projekt = bdele.first { $0.path == vybranyProjekt } ?? bdele[0]
        let id = "shrnuti-" + projekt.path
        Okna.spolecna.otevri(id: id, titulek: String(localized: "Shrnutí \(projekt.name)"), vyska: 360) {
            ShrnutiPohled(store: store, projekt: projekt, oknoId: id)
        }
    }
}

// MARK: - Notifikace

struct NotifikaceZalozka: View {
    let store: StavStore
    @State private var chyba: String?
    @State private var pracuje = false
    /// Po odmítnutí systémem je Nastavení systému jediná cesta zpátky.
    @State private var nabidniSystem = false

    var body: some View {
        ZalozkaRam(chyba: chyba, pracuje: pracuje,
                   nazevAkce: nabidniSystem ? String(localized: "Otevřít Oznámení") : nil,
                   akce: nabidniSystem ? { Externi.oznameni() } : nil) {
            Form {
                Toggle("Notifikace posílá aplikace", isOn: Binding(
                    get: { Volby.oznamovaniVAplikaci },
                    set: { prepni($0) }))
                .disabled(pracuje)
                Text(popis)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let n = store.stav?.settings {
                    LabeledContent("NOTIFY v configu", value: n.notify ? "1" : "0")
                }
            }
            .formStyle(.grouped)
        }
    }

    /// Když aplikace neposílá a v configu je NOTIFY=0, nechodí nic — text to musí říct.
    private var popis: String {
        if Volby.oznamovaniVAplikaci {
            return String(localized: "Notifikace mají tlačítka Nechat a Ukázat. V configu je NOTIFY=0, aby je příkaz neposílal taky.")
        }
        if store.stav?.settings.notify == false {
            return String(localized: "Notifikace nechodí: aplikace je neposílá a v configu je NOTIFY=0.")
        }
        return String(localized: "Notifikace posílá příkaz dormant (NOTIFY=1), bez tlačítek.")
    }

    private func prepni(_ zapnout: Bool) {
        Task {
            pracuje = true
            defer { pracuje = false }
            chyba = nil
            nabidniSystem = false
            if zapnout, await !SystemoveOznameni.spolecne.jeDovoleno() {
                guard await SystemoveOznameni.spolecne.zadejOSouhlas() else {
                    chyba = String(localized: "Systém notifikace nepovolil. Zapnout je můžeš v Nastavení systému → Oznámení.")
                    nabidniSystem = true
                    return
                }
            }
            do {
                try await store.nastavOznamovani(zapnout)
                Volby.oznamovaniVAplikaci = zapnout
            } catch {
                chyba = StavStore.popisChyby(error)
            }
        }
    }
}

// MARK: - Společné prvky

/// Rám záložky: obsah, hlášení chyby a zámek během ukládání.
struct ZalozkaRam<Obsah: View>: View {
    let chyba: String?
    let pracuje: Bool
    /// Nepovinné tlačítko u chyby — třeba cesta do Nastavení systému.
    var nazevAkce: String? = nil
    var akce: (() -> Void)? = nil
    @ViewBuilder let obsah: () -> Obsah

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            obsah()
                .disabled(pracuje)
            if let chyba {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(chyba).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Chyba: \(chyba)")
                    Spacer()
                    if let nazevAkce, let akce {
                        Button(nazevAkce, action: akce).font(.caption)
                    }
                }
                .padding(10)
                .background(.orange.opacity(0.12))
            }
        }
    }
}

/// Číslo s krokováním. Zapisuje se až po potvrzení nebo po kliknutí na
/// krokování — ne při každém písmenu.
private struct PoleCisla: View {
    let popis: String
    let jednotka: String
    let hodnota: Int
    let rozsah: ClosedRange<Int>
    var napoveda: String?
    let zapis: (Int) async throws -> Void
    let chyba: (String?) -> Void

    @State private var text: String = ""
    @State private var nactene: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(popis)
                Spacer()
                TextField("", text: $text)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
                    .onSubmit { uloz(text) }
                Text(jednotka).foregroundStyle(.secondary)
                Stepper("") {
                    uloz(String(min(hodnota + 1, rozsah.upperBound)))
                } onDecrement: {
                    uloz(String(max(hodnota - 1, rozsah.lowerBound)))
                }
                .labelsHidden()
                .accessibilityLabel(popis)
            }
            if let napoveda {
                Text(napoveda).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Rozsah \(rozsah.lowerBound)–\(rozsah.upperBound)")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .onAppear { srovnej() }
        .onChange(of: hodnota) { srovnej() }
    }

    private func srovnej() {
        if nactene != hodnota {
            nactene = hodnota
            text = String(hodnota)
        }
    }

    private func uloz(_ novy: String) {
        guard let cislo = Int(novy.trimmingCharacters(in: .whitespaces)) else {
            chyba(String(localized: "\(popis): „\(novy)“ není celé číslo."))
            text = String(hodnota)
            return
        }
        guard cislo != hodnota else { chyba(nil); return }
        Task {
            chyba(nil)
            do {
                try await zapis(cislo)
            } catch {
                chyba(StavStore.popisChyby(error))
                text = String(hodnota)
            }
        }
    }
}

private struct Prepinac: View {
    let popis: String
    let zapnuto: Bool
    var napoveda: String?
    let zapis: (Bool) async throws -> Void
    let chyba: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(popis, isOn: Binding(get: { zapnuto }, set: { uloz($0) }))
            if let napoveda {
                Text(napoveda).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func uloz(_ novy: Bool) {
        Task {
            chyba(nil)
            do { try await zapis(novy) } catch { chyba(StavStore.popisChyby(error)) }
        }
    }
}
