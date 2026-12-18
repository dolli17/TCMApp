import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Was sich mit Teil 23 (docs/umbau/23-schluss.md, Paket Z2) sichtbar
 * aendert, hell und dunkel: das widerrufene eigene Mandat (Z-m).
 */
final class SchlussBildschirmTests: BildschirmTestfall {
    @MainActor
    private func sitzung(_ a: Attrappe) async -> Sitzung {
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    // MARK: - Z-m Widerrufenes eigenes Mandat

    private func widerrufen(_ a: Attrappe) throws {
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat").replacingOccurrences(of: #""stand": "aktiv""#, with: #""stand": "widerrufen""#)
            .replacingOccurrences(of: #""beendet_am": null"#, with: #""beendet_am": "2026-11-30""#))
    }

    @MainActor
    private func konto(_ s: Sitzung, pfad: [KontoZiel]) -> some View {
        let zustand = KontoZustand()
        zustand.pfad = pfad
        return KontoBildschirm().environment(zustand).environment(s)
    }

    /// Bankverbindung: das widerrufene Mandat mit Marke und "Beendet am", nicht "Noch kein Mandat".
    func testBankWiderrufenesMandat() async throws {
        let a = Attrappe()
        try widerrufen(a)
        let s = await sitzung(a)
        await pruefe(
            "schluss-bank-widerrufen",
            erwartet: ["Mandat widerrufen", "•••• •••• •••• 0007", "Beendet am", "30.11.2026"],
            nicht: [KontoLogik.mandatFehlt, "Mandat aktiv"]
        ) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Abrechnung: die Zeile "SEPA-Lastschrift" nennt das widerrufene Mandat; kein "dein SEPA-Mandat" unter den Posten.
    func testAbrechnungWiderrufenesMandat() async throws {
        let a = Attrappe()
        try widerrufen(a)
        let s = await sitzung(a)
        await pruefe(
            "schluss-abrechnung-widerrufen",
            erwartet: ["SEPA-Lastschrift", "Mandat widerrufen · IBAN •••• 0007"],
            nicht: [KontoLogik.mandatFehlt, "dein SEPA-Mandat"]
        ) {
            konto(s, pfad: [.abrechnung])
        }
    }
}
