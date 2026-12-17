import SwiftUI
import AppKit

// Když `dormant` chybí, ukáže se místo seznamu jen tahle karta (8).
// Instalaci provede přibalený install.sh; plánovač se znovu nenastavuje,
// pokud už existuje (4.1).

struct KartaInstalace: View {
    let store: StavStore

    private var rucniPrikaz: String {
        guard let instalator = store.cli.pribalenyInstalator else { return "bash install.sh" }
        return "bash '\(instalator)'"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .accessibilityHidden(true)
                Text("Příkaz dormant není nainstalovaný").font(.callout).bold()
            }
            Text(store.cli.planovacExistuje
                 ? String(localized: "Aplikace je jen obal nad příkazem dormant. Nainstaluju ho do ~/.local/bin (plánovač už existuje, nechám ho být).")
                 : String(localized: "Aplikace je jen obal nad příkazem dormant. Nainstaluju ho do ~/.local/bin a nastavím denní kontrolu."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let chyba = store.chybaAkce {
                Text(chyba)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            }

            TlacitkaInstalace(store: store, rucniPrikaz: rucniPrikaz,
                              nainstaluj: nainstaluj)
        }
        .padding(10)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }

    private func nainstaluj() {
        Task {
            store.smazChybuAkce()
            do { _ = try await store.nainstalujPrikaz() }
            catch { store.nahlasChybu(error) }
        }
    }
}

/// Tlačítka karty ve dvou řádcích: čtyři vedle sebe se do menu širokého
/// 360 px nevejdou a popisky se usekávaly. Šířku hlídá test.
struct TlacitkaInstalace: View {
    let store: StavStore
    let rucniPrikaz: String
    let nainstaluj: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if store.globalniAkce != nil {
                    ProgressView().controlSize(.small)
                    Text("Instaluji…").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Nainstalovat příkaz", action: nainstaluj)
                        .keyboardShortcut(.defaultAction)
                }
                Spacer()
                Button("Ukončit") { NSApplication.shared.terminate(nil) }
            }
            .font(.callout)

            if store.globalniAkce == nil {
                HStack(spacing: 12) {
                    Button("Zkopírovat příkaz") { Externi.zkopiruj(rucniPrikaz) }
                        .help("Zkopíruje příkaz, který instalaci udělá v Terminálu")
                    Button("Zkusit znovu") { Task { await store.hledejPrikazZnovu() } }
                        .help("Hledat příkaz dormant znovu")
                    Spacer()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }
}
