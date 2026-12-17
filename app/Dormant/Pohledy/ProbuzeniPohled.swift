import SwiftUI

// Probuzení podle zadání 5.4: průběh podle toho, odkud se projekt vrací,
// pak okno „Kde jsi skončil“ se shrnutím, tipem na závislosti a odkazy.
// Při chybě se ukáže text chyby a projekt zůstane uspaný.

struct ProbuzeniPohled: View {
    let store: StavStore
    let projekt: Projekt
    let oknoId: String

    @State private var vysledek: VysledekProbuzeni?
    @State private var chyba: String?

    private var prubehText: String {
        projekt.inQuarantine ? String(localized: "Vracím z karantény…") : String(localized: "Stahuji z GitHubu…")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let chyba {
                chybaPohled(chyba)
            } else if let vysledek {
                hotovo(vysledek)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Probouzím \(projekt.name)").font(.headline)
                        Text(prubehText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(minWidth: 460, minHeight: 320, alignment: .topLeading)
        .task { await probud() }
    }

    private func probud() async {
        do {
            vysledek = try await store.probud(projekt)
        } catch {
            chyba = StavStore.popisChyby(error)
        }
    }

    @ViewBuilder private func hotovo(_ v: VysledekProbuzeni) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "sun.max.fill").foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Kde jsi skončil").font(.headline)
        }
        Text(v.zKarenteny ? String(localized: "\(projekt.name) je zpět z karantény") : String(localized: "\(projekt.name) je zpět z GitHubu"))
            .font(.caption).foregroundStyle(.secondary)

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let shrnuti = v.shrnuti {
                    MarkdownText(text: shrnuti)
                } else {
                    Text("Shrnutí „kde jsem skončil“ k tomuhle projektu není.")
                        .foregroundStyle(.secondary).font(.callout)
                }
                if !v.vraceneKlice.isEmpty {
                    Divider()
                    Text("Vráceno z trezoru: \(v.vraceneKlice.joined(separator: ", "))")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(v.zpravy.filter { $0.hasPrefix("GitHub") || $0.hasPrefix("větev") || $0.hasPrefix("branch") },
                        id: \.self) { z in
                    Text(z).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if let zavislosti = v.zavislosti {
            VStack(alignment: .leading, spacing: 4) {
                Text("Závislosti obnovíš:").font(.caption).bold()
                HStack(alignment: .top, spacing: 6) {
                    Text(zavislosti)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Kopírovat") { Externi.zkopiruj(zavislosti) }
                        .buttonStyle(.link).font(.caption)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        }

        HStack {
            Button("Otevřít ve VS Code") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.vsCode)
            }
            .disabled(Externi.vsCode == nil)
            Button("Ve Finderu") { Externi.veFinderu(projekt.path) }
            Button("V Terminálu") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.terminal)
            }
            .disabled(Externi.terminal == nil)
            Spacer()
            Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func chybaPohled(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Probuzení se nepovedlo").font(.headline)
        }
        Text("\(projekt.name) zůstává uspaný.")
            .font(.callout)
        ScrollView {
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack {
            Button("Ukázat ve Finderu") { Externi.veFinderu(projekt.path) }
            Button("V Terminálu") {
                Externi.otevri(cesta: projekt.path, aplikace: Externi.terminal)
            }
            .disabled(Externi.terminal == nil)
            Spacer()
            Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Okno s AI shrnutím bdělého projektu (`dormant shrnuti`).
struct ShrnutiPohled: View {
    let store: StavStore
    let projekt: Projekt
    let oknoId: String

    @State private var text: String?
    @State private var chyba: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shrnutí \(projekt.name)").font(.headline)
            if let chyba {
                Text(chyba)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            } else if let text {
                ScrollView {
                    MarkdownText(text: ocisti(text))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Lokální AI na tom pracuje, chvíli to trvá…")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack {
                if let text {
                    Button("Kopírovat") { Externi.zkopiruj(ocisti(text)) }
                }
                Spacer()
                Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 440, minHeight: 300, alignment: .topLeading)
        .task {
            do { text = try await store.shrnuti(projekt) }
            catch { chyba = StavStore.popisChyby(error) }
        }
    }

    /// První řádek je hlášení příkazu („📝 … shrnutí …“), do textu nepatří.
    private func ocisti(_ s: String) -> String {
        var radky = s.components(separatedBy: "\n")
        if radky.first?.hasPrefix("📝") == true { radky.removeFirst() }
        return radky.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
