import SwiftUI

/// Sekce „Na GitHubu“ pod projekty (GITHUB-SPEC 5.5): repozitáře připojených účtů,
/// které nejsou na disku. Načte se až po rozbalení; Stáhnout volá `dormant naklonuj`
/// a projekt se pak objeví v Aktivních.
struct NaGitHubuSekce: View {
    let store: StavStore
    var filtr: String = ""
    /// V menu jen prvních pár, celý seznam je v okně Projekty.
    var limit: Int?

    @State private var rozbaleno = false
    @State private var archivovane = false

    private var gh: RepozitareNaGitHubu { store.github }

    var body: some View {
        DisclosureGroup(isExpanded: $rozbaleno) {
            obsah
        } label: {
            HStack(spacing: 6) {
                Text(nadpis).font(.caption).bold().foregroundStyle(.secondary)
                if gh.nacita { ProgressView().controlSize(.mini) }
            }
        }
        .onChange(of: rozbaleno) { _, ano in
            if ano { Task { await gh.obnov() } }
        }
    }

    private var nadpis: String {
        guard let v = gh.vypis else { return String(localized: "Na GitHubu") }
        let pocet = v.keStazeni(filtr: filtr, archivovane: archivovane).reduce(0) { $0 + $1.repa.count }
        return String(localized: "Na GitHubu (\(pocet))")
    }

    @ViewBuilder private var obsah: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let chyba = gh.chyba {
                Text(chyba).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let v = gh.vypis {
                ForEach(v.problemyUctu, id: \.self) { p in
                    Label(p, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let skupiny = v.keStazeni(filtr: filtr, archivovane: archivovane)
                if skupiny.isEmpty {
                    Text(filtr.isEmpty ? "Všechny repozitáře už máš na disku."
                                       : "Na GitHubu není nic s „\(filtr)“, co bys neměl na disku.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                seznam(skupiny)
                HStack {
                    Toggle("Archivované", isOn: $archivovane)
                        .toggleStyle(.checkbox).font(.caption)
                    Spacer()
                    Button("Načíst znovu") { Task { await gh.obnov(vynutit: true) } }
                        .buttonStyle(.link).font(.caption)
                        .disabled(gh.nacita)
                }
            } else if gh.nacita {
                Text("Načítám repozitáře z GitHubu…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func seznam(_ skupiny: [SkupinaRepozitaru]) -> some View {
        let celkem = skupiny.reduce(0) { $0 + $1.repa.count }
        ForEach(SkupinaRepozitaru.omez(skupiny, na: limit)) { s in
            VStack(alignment: .leading, spacing: 4) {
                Text(s.vlastnik).font(.caption2).foregroundStyle(.secondary)
                ForEach(s.repa) { RadekRepa(store: store, repo: $0) }
            }
        }
        if let limit, celkem > limit {
            Button("Všech \(celkem) v okně…") { Okna.spolecna.otevriProjekty(store) }
                .buttonStyle(.link).font(.caption)
        }
    }
}

struct RadekRepa: View {
    let store: StavStore
    let repo: RepoNaGitHubu

    private var gh: RepozitareNaGitHubu { store.github }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(repo.name).font(.callout).lineLimit(1).truncationMode(.middle)
                        .help(repo.fullName)
                    if repo.private {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("soukromé")
                            .help("Soukromé repo")
                    }
                    if repo.archived {
                        Text("archiv").font(.caption2)
                            .padding(.horizontal, 4)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(popis).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(repo.description ?? "")
                if let chyba = gh.chybyStazeni[repo.id] {
                    Text(chyba).font(.caption).foregroundStyle(.red).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            if gh.stahuje.contains(repo.id) {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Stahuji")
            } else {
                Button("Stáhnout") { Task { await gh.stahni(repo) } }
                    .controlSize(.small)
                    .help("Naklonuje \(repo.fullName) do složky s projekty")
            }
        }
        .contextMenu {
            if let web = repo.webovaAdresa {
                Button("Otevřít na GitHubu") { NSWorkspace.shared.open(web) }
            }
            Button("Zkopírovat název") { Externi.zkopiruj(repo.fullName) }
        }
    }

    private var popis: String {
        var casti: [String] = []
        if let d = repo.posledniPush { casti.append(String(localized: "push \(Formatovani.relativne(d))")) }
        if let d = repo.description, !d.isEmpty { casti.append(d) }
        return casti.isEmpty ? repo.fullName : casti.joined(separator: " · ")
    }
}
