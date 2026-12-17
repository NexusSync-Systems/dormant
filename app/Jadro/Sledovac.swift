import Foundation

// Sledování ~/.dormant podle zadání 7: po změně `registr.tsv`,
// `posledni-auto.txt` nebo `chranene.txt` se obnoví stav, se dvěma
// sekundami zpoždění a se sloučením opakovaných změn.
//
// Hlídá se složka (vznik, přejmenování, smazání souborů) i jednotlivé
// soubory (zápis na místě — `dormant` přepisuje `posledni-auto.txt` přes `>`).

final class Sledovac {
    let slozka: String
    let soubory: [String]
    private let zpozdeni: TimeInterval
    private let akce: () -> Void

    private let fronta = DispatchQueue(label: "eu.nexusstack.dormant.sledovac")
    private var zdrojSlozky: DispatchSourceFileSystemObject?
    private var zdrojeSouboru: [String: DispatchSourceFileSystemObject] = [:]
    private var cekajici: DispatchWorkItem?
    private var bezi = false

    /// Kolikrát se akce spustila — pro testy.
    private(set) var pocetSpusteni = 0

    init(slozka: String,
         soubory: [String] = ["registr.tsv", "posledni-auto.txt", "chranene.txt"],
         zpozdeni: TimeInterval = 2,
         akce: @escaping () -> Void) {
        self.slozka = slozka
        self.soubory = soubory
        self.zpozdeni = zpozdeni
        self.akce = akce
    }

    deinit { zastavVnitrne() }

    func spust() {
        fronta.async { [self] in
            guard !bezi else { return }
            bezi = true
            nasadSlozku()
        }
    }

    func zastav() {
        fronta.async { [self] in zastavVnitrne() }
    }

    private func zastavVnitrne() {
        bezi = false
        cekajici?.cancel(); cekajici = nil
        zdrojSlozky?.cancel(); zdrojSlozky = nil
        for (_, z) in zdrojeSouboru { z.cancel() }
        zdrojeSouboru = [:]
    }

    // MARK: - Nasazení hlídačů

    private func nasadSlozku() {
        guard bezi else { return }
        let fd = open(slozka, O_EVTONLY)
        guard fd >= 0 else {
            // ~/.dormant ještě není (příkaz není nainstalovaný) — zkusit později.
            fronta.asyncAfter(deadline: .now() + 5) { [self] in nasadSlozku() }
            return
        }
        let zdroj = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: fronta)
        zdroj.setEventHandler { [self] in
            let udalost = zdroj.data
            if udalost.contains(.delete) || udalost.contains(.rename) {
                // Složka zmizela — začít znovu od začátku.
                zdrojSlozky?.cancel(); zdrojSlozky = nil
                fronta.asyncAfter(deadline: .now() + 1) { [self] in nasadSlozku() }
            } else {
                nasadSoubory()
            }
            naplanuj()
        }
        zdroj.setCancelHandler { close(fd) }
        zdrojSlozky = zdroj
        zdroj.resume()
        nasadSoubory()
    }

    private func nasadSoubory() {
        guard bezi else { return }
        for nazev in soubory where zdrojeSouboru[nazev] == nil {
            let cesta = slozka + "/" + nazev
            let fd = open(cesta, O_EVTONLY)
            guard fd >= 0 else { continue }
            let zdroj = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .link],
                queue: fronta)
            zdroj.setEventHandler { [self] in
                let udalost = zdroj.data
                if udalost.contains(.delete) || udalost.contains(.rename) {
                    // Soubor byl vyměněn (`mv`) — hlídat ten nový.
                    zdrojeSouboru[nazev]?.cancel()
                    zdrojeSouboru[nazev] = nil
                    fronta.asyncAfter(deadline: .now() + 0.2) { [self] in nasadSoubory() }
                }
                naplanuj()
            }
            zdroj.setCancelHandler { close(fd) }
            zdrojeSouboru[nazev] = zdroj
            zdroj.resume()
        }
    }

    /// Sloučí opakované změny do jednoho spuštění po `zpozdeni`.
    private func naplanuj() {
        cekajici?.cancel()
        let prace = DispatchWorkItem { [self] in
            guard bezi else { return }
            pocetSpusteni += 1
            let akce = akce
            DispatchQueue.main.async { akce() }
        }
        cekajici = prace
        fronta.asyncAfter(deadline: .now() + zpozdeni, execute: prace)
    }
}
