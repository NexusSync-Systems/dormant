import SwiftUI

/// V okně plánu uspání u projektu bez remote: vytvořit repo na GitHubu (GITHUB-SPEC 5.3).
/// Nejdřív zkouška (`zaloz-repo --zkouska --json`) ukáže, co vznikne a co odejde;
/// teprve tlačítko repo opravdu založí. Pak se plán uspání načte znovu.
struct ZalozeniRepaPohled: View {
    let store: StavStore
    let projekt: Projekt
    /// Po založení: adresa nového repa (pro poznámku v okně).
    let poZalozeni: (String) async -> Void

    @State private var vlastnik: VlastnikRepa?
    @State private var nazev = ""
    @State private var soukrome = true
    @State private var navrh: PlanZalozeni?
    @State private var chyba: String?
    @State private var overuje = false
    @State private var zaklada = false

    private var moznosti: [VlastnikRepa] { VlastnikRepa.moznosti(store.ucty.ucty) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("Vytvořit repo na GitHubu").bold()
            }
            .font(.callout)
            if moznosti.isEmpty {
                HStack {
                    Text("Nejdřív připoj účet GitHubu, pod kterým repo vznikne.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Účty GitHubu…") { Okna.spolecna.otevriNastaveni(store, zalozka: .github) }
                }
            } else {
                formular
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .task(id: klicZkousky) { await zkus() }
    }

    private var klicZkousky: String { "\(vlastnik?.id ?? "-")|\(nazev)|\(soukrome)" }

    @ViewBuilder private var formular: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow {
                Text("Vlastník").foregroundStyle(.secondary)
                Picker("Vlastník", selection: $vlastnik) {
                    ForEach(moznosti) { v in Text(v.popis).tag(Optional(v)) }
                }
                .labelsHidden()
            }
            GridRow {
                Text("Název").foregroundStyle(.secondary)
                TextField("Název", text: $nazev, prompt: Text(navrh?.repo ?? projekt.name))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
            }
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                Toggle("Soukromé", isOn: $soukrome)
            }
        }
        .font(.callout)
        .onAppear { if vlastnik == nil { vlastnik = moznosti.first } }

        if let chyba {
            Text(chyba).font(.caption).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if let n = navrh {
            if n.canCreate {
                let adresa = n.url ?? n.owner + "/" + n.repo
                let vetve = n.branches.joined(separator: ", ")
                let tagy = n.tags.joined(separator: ", ")
                VStack(alignment: .leading, spacing: 2) {
                    Text(n.private ? "Vznikne soukromé repo \(adresa)" : "Vznikne veřejné repo \(adresa)")
                    Text(n.tags.isEmpty
                         ? String(localized: "Odejdou větve \(vetve). Soubory z .gitignore ne; tajemství ani soubory nad 50 MB jsem nenašel.")
                         : String(localized: "Odejdou větve \(vetve) a tagy \(tagy). Soubory z .gitignore ne; tajemství ani soubory nad 50 MB jsem nenašel."))
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            } else {
                ForEach(n.blockers) { b in
                    Text("• " + b.text).font(.caption).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        HStack {
            if !soukrome {
                Label("Veřejné repo uvidí kdokoli", systemImage: "eye")
                    .font(.caption).foregroundStyle(.orange)
            }
            Spacer()
            if overuje || zaklada {
                ProgressView().controlSize(.small)
            }
            Button("Vytvořit repo na GitHubu") { Task { await zaloz() } }
                .buttonStyle(.borderedProminent)
                .disabled(navrh?.canCreate != true || overuje || zaklada)
        }
    }

    private func zkus() async {
        guard let v = vlastnik else { return }
        // Psaní názvu: počkat, až uživatel dopíše.
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        overuje = true
        defer { overuje = false }
        do {
            let n = try await store.zkouskaZalozeni(projekt, vlastnik: v.login, nazev: nazev, soukrome: soukrome)
            guard !Task.isCancelled else { return }
            navrh = n
            chyba = nil
        } catch {
            guard !Task.isCancelled else { return }
            navrh = nil
            chyba = StavStore.popisChyby(error)
        }
    }

    private func zaloz() async {
        guard let v = vlastnik, let n = navrh, n.canCreate else { return }
        zaklada = true
        defer { zaklada = false }
        do {
            _ = try await store.zalozRepo(projekt, vlastnik: v.login, nazev: nazev, soukrome: soukrome)
            await poZalozeni(n.url ?? "\(n.owner)/\(n.repo)")
        } catch {
            chyba = StavStore.popisChyby(error)
        }
    }
}
