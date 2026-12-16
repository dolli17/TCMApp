import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Was sich mit Teil 23 (docs/umbau/23-schluss.md, Paket Z2) sichtbar
 * aendert, hell und dunkel: die Startseite mit Kindern (Z-i, Z-k, Z-l) und
 * das widerrufene eigene Mandat (Z-m). Die Bilder gehen in den PR.
 */
final class SchlussBildschirmTests: BildschirmTestfall {
    private let kai = "00000000-0000-4000-a000-000000000008"
    private let lina = "00000000-0000-4000-a000-000000000009"

    /// Eva (ich-eltern) mit Kai und Lina.
    @MainActor
    private func sitzung(_ a: Attrappe) async throws -> Sitzung {
        a.setze("ich", json: try Beispiel.beispiel("ich-eltern"))
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    nonisolated private static func kopf(_ anfrage: Attrappe.Anfrage) -> String? {
        anfrage.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    /// Eine Buchung `tage` Tage nach heute, 17 bis 18 Uhr Berliner Zeit (16 Uhr UTC im Winter).
    nonisolated private static func buchung(_ id: String, tage: Int) -> String {
        let tag = Zeit.berlinDay(Date().addingTimeInterval(Double(tage) * 86400))
        return #"{"belegung_id":"\#(id)","beginn":"\#(tag)T16:00:00+00:00","ende":"\#(tag)T17:00:00+00:00","platz_name":"Platz \#(tage)","sorte":"buchung","art_name":"Training","bucher_name":"Eva Elternteil"}"#
    }

    // MARK: - Z-i Startseite: je Person eine Zeile

    /// Kai hat drei Termine, Lina einen: unter der Karte steht Lina trotzdem, Kais weitere zaehlen in "weitere".
    func testStartseiteJeKindEineZeile() async throws {
        let a = Attrappe()
        a.setze("veranstaltungen_fuer_mich", json: "[]")
        a.setze("meine_buchungen") { anfrage in
            switch Self.kopf(anfrage) {
            case "00000000-0000-4000-a000-000000000008":
                .json("[\(Self.buchung("k1", tage: 1)),\(Self.buchung("k2", tage: 2)),\(Self.buchung("k3", tage: 3))]")
            case "00000000-0000-4000-a000-000000000009":
                .json("[\(Self.buchung("l1", tage: 5))]")
            default:
                .json("[]")
            }
        }
        let s = try await sitzung(a)
        await pruefe("schluss-start-je-kind", erwartet: ["Hallo, Eva", "Für Kai", "Für Lina", "und 1 weiterer Termin"]) {
            HomeBildschirm().environment(s)
        }
    }

    // MARK: - Z-k, Z-l Veranstaltung der Geschwister

    /// Kai wartet, Lina ist angemeldet: eine Zeile mit beiden, "Für Kai (Warteliste), Lina".
    func testStartseiteGeschwisterAnVeranstaltung() async throws {
        let a = Attrappe()
        a.setze("meine_buchungen", json: "[]")
        let sommerfest = "e0000000-0000-4000-8000-000000000001"
        a.setze("veranstaltungen_fuer_mich") { anfrage in
            guard let fuer = Self.kopf(anfrage) else { return .json("[]") }
            let stand = fuer == "00000000-0000-4000-a000-000000000008" ? "wartend" : "angemeldet"
            // Das Sommerfest eine Woche nach heute, fuer beide Kinder.
            let beginn = Zeit.berlinDay(Date().addingTimeInterval(7 * 86400))
            return .json(Beispiel.veraendert("veranstaltungen_fuer_mich") { zeilen in
                zeilen.filter { $0["id"] as? String == sommerfest }.map { z in
                    var z = z
                    z["mein_stand"] = stand
                    z["beginn"] = "\(beginn)T16:00:00+00:00"
                    z["ende"] = "\(beginn)T20:00:00+00:00"
                    z["anmeldeschluss"] = NSNull()
                    return z
                }
            })
        }
        let s = try await sitzung(a)
        await pruefe("schluss-start-geschwister-fest", erwartet: ["Sommerfest", "Für Kai (Warteliste), Lina"], nicht: ["Für Kai:", "Für Lina", " · Warteliste"], danach: { b in
            // Die Veranstaltungen stehen unten: fuer das Foto hinrollen.
            await b.rolle()
        }) {
            HomeBildschirm().environment(s)
        }
        XCTAssertEqual(Set(a.aufrufe("veranstaltungen_fuer_mich").map(Self.kopf)), [kai, lina], "Eva ist kein Mitglied: fuer sie selbst wird nicht gefragt")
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
        let s = try await sitzung(a)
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
        let s = try await sitzung(a)
        await pruefe(
            "schluss-abrechnung-widerrufen",
            erwartet: ["SEPA-Lastschrift", "Mandat widerrufen · IBAN •••• 0007"],
            nicht: [KontoLogik.mandatFehlt, "dein SEPA-Mandat"]
        ) {
            konto(s, pfad: [.abrechnung])
        }
    }
}
