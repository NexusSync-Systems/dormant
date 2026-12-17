import SwiftUI
import AppKit

// Jeden řádek projektu se svými akcemi (5.2). Během akce řádek ukazuje
// průběh a jeho tlačítka jsou neaktivní. Nic se nedělá přímo — všechno
// jde přes `dormant`.

struct RadekProjektu: View {
    let store: StavStore
    let projekt: Projekt

    private var prubeh: String? { store.prubeh(projekt) }
    private var zablokovano: Bool { prubeh != nil }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                // Celý název je v nápovědě; v menu by se jinak zalamoval do několika řádků.
                Text(projekt.name).font(.callout).lineLimit(1).truncationMode(.middle)
                    .help(projekt.name)
                if let prubeh {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.6)
                            .frame(width: 10, height: 10)
                        Text(prubeh).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 6) {
                        Text(popisSVelikosti).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                            .help(popisSVelikosti)
                        StitekUctu(store: store, projekt: projekt)
                        if let k = Formatovani.karantena(projekt) {
                            Text(k)
                                .font(.caption2)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.yellow.opacity(0.25), in: Capsule())
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            // Tlačítka se nesmí smrsknout (anglický štítek karantény je delší):
            // ustoupí popis řádku, celý je v nápovědě.
            hlavniTlacitka
                .controlSize(.small)
                .fixedSize()
            Menu {
                nabidka
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(zablokovano)
            .accessibilityLabel("Další pro \(projekt.name)")
        }
        .padding(.vertical, 2)
        .contextMenu { nabidka }
    }

    private var popisSVelikosti: String {
        guard let kb = projekt.sizeKB else { return popis }
        return popis + " · " + Formatovani.velikost(kb: kb)
    }

    private var popis: String {
        switch projekt.state {
        case .brzy, .zastaraly: return Formatovani.kdyUspi(projekt)
        case .spi: return Formatovani.spiOd(projekt)
        case .chraneny: return String(localized: "chráněný · \(Formatovani.necinnost(projekt))")
        case .aktivni: return Formatovani.necinnost(projekt)
        case .neznamy(let raw):
            return raw.isEmpty ? String(localized: "neznámý stav") : String(localized: "neznámý stav „\(raw)“")
        }
    }

    // MARK: - Tlačítka v řádku

    @ViewBuilder private var hlavniTlacitka: some View {
        switch projekt.state {
        case .brzy, .zastaraly:
            Button("Nechat") { chran() }
                .help("Projekt se nikdy automaticky neuspí")
                .disabled(zablokovano)
            Button("Uspat teď") { otevriPlan() }
                .disabled(zablokovano)
        case .spi:
            Button("Probudit") { otevriProbuzeni() }
                .disabled(zablokovano)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var nabidka: some View {
        switch projekt.state {
        case .spi:
            if let shrnuti = projekt.summaryPath, !shrnuti.isEmpty {
                Button("Zobrazit shrnutí") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: shrnuti))
                }
            }
            webAFinder
        case .chraneny:
            Button("Zrušit ochranu") { odchran() }
            Divider()
            Button("Uspat…") { otevriPlan() }
            editorAFinder
        default:
            Button("Uspat…") { otevriPlan() }
            Button("Chránit") { chran() }
            Button("Shrnutí (AI)") { otevriShrnuti() }
            Divider()
            editorAFinder
        }
        Divider()
        Button("Zkopírovat cestu") { Externi.zkopiruj(projekt.path) }
    }

    @ViewBuilder private var webAFinder: some View {
        if let web = projekt.webovaAdresa {
            Button("Otevřít na GitHubu") { NSWorkspace.shared.open(web) }
        }
        Button("Ukázat ve Finderu") { Externi.veFinderu(projekt.path) }
    }

    @ViewBuilder private var editorAFinder: some View {
        if Externi.vsCode != nil {
            Button("Otevřít ve VS Code") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.vsCode)
            }
        }
        if let web = projekt.webovaAdresa {
            Button("Otevřít na GitHubu") { NSWorkspace.shared.open(web) }
        }
        Button("Ukázat ve Finderu") { Externi.veFinderu(projekt.path) }
    }

    // MARK: - Akce

    private func otevriPlan() {
        let id = "plan-" + projekt.path
        Okna.spolecna.otevri(id: id, titulek: String(localized: "Uspat \(projekt.name)"), vyska: 560) {
            PlanUspaniPohled(store: store, projekt: projekt, oknoId: id)
        }
    }

    private func otevriProbuzeni() {
        let id = "probuzeni-" + projekt.path
        Okna.spolecna.otevri(id: id, titulek: String(localized: "Probudit \(projekt.name)")) {
            ProbuzeniPohled(store: store, projekt: projekt, oknoId: id)
        }
    }

    private func otevriShrnuti() {
        let id = "shrnuti-" + projekt.path
        Okna.spolecna.otevri(id: id, titulek: String(localized: "Shrnutí \(projekt.name)"), vyska: 360) {
            ShrnutiPohled(store: store, projekt: projekt, oknoId: id)
        }
    }

    private func chran() {
        Task {
            store.smazChybuAkce()
            do { try await store.chran(projekt) } catch { store.nahlasChybu(error) }
        }
    }

    private func odchran() {
        Task {
            store.smazChybuAkce()
            do { try await store.odchran(projekt) } catch { store.nahlasChybu(error) }
        }
    }
}
