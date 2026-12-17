import SwiftUI

// Okno „zobrazit proč“ — celý text posledního hlášení automatu
// (~/.dormant/posledni-auto.txt), včetně důvodů, proč projekt nejde uspat.

struct HlaseniPohled: View {
    let store: StavStore
    let oknoId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Poslední automatická kontrola").font(.headline)
            if let h = store.hlaseni, !h.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !h.nejdeUspat.isEmpty {
                    Text("Nejde uspat: \(h.nejdeUspat.joined(separator: ", "))")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    Text(h.text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Automat ještě nic nehlásil.").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            HStack {
                Button("Obnovit") { store.prectiHlaseni() }
                Spacer()
                Button("Zavřít") { Okna.spolecna.zavri(id: oknoId) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 480, minHeight: 320, alignment: .topLeading)
        .task { store.prectiHlaseni() }
    }
}
