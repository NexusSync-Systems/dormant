import SwiftUI
import AppKit

/// Nabídne odstranění staré aplikace Spánek (docs/RENAME-SPEC.md, 3). Jen po
/// kliknutí a jen do Koše, odkud ji jde vrátit.
struct StaraAplikaceProuzek: View {
    let aplikace: URL
    let odstraneno: () -> Void
    @State private var chyba: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("V Aplikacích je ještě stará verze Spánek. Dormant ji nahradil.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            if let chyba {
                Text(chyba).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Přesunout starou verzi do Koše", action: odstran)
                .buttonStyle(.link).font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
    }

    private func odstran() {
        NSRunningApplication.runningApplications(withBundleIdentifier: Prevod.stareID)
            .forEach { $0.terminate() }
        NSWorkspace.shared.recycle([aplikace]) { _, problem in
            DispatchQueue.main.async {
                if let problem { chyba = problem.localizedDescription } else { odstraneno() }
            }
        }
    }
}
