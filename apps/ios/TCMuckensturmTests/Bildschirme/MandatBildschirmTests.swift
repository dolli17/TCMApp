import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Das eigene Mandat im Konto (TCM-123): ohne Mandat die rote Karte mit dem
 * Knopf "Mandat hinzufügen", unter "Bankverbindung & Mandat" hinzufuegen und
 * wechseln. Wie konto-ohne-mandat-*.png und konto-mandat-wechseln-*.png in
 * apps/android und mandat-konto.spec.ts im Web.
 */
final class MandatBildschirmTests: BildschirmTestfall {
    /// Noah ist angemeldet; jede Person zahlt selbst (TCM-129).
    @MainActor
    private func sitzung(_ a: Attrappe, mandat: String) async -> Sitzung {
        a.setze("mein_mandat", json: mandat)
        a.setze("mandat_vorschau", json: Beispiel.roh("mandat_vorschau")!)
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    private static let heute = "c0000000-0000-4000-8000-000000000001"

    /// Noahs aktives Mandat `heute`; ein Einzug steckt schon in einer Bankdatei, ueber das Mandat `ueber`.
    private func mandat(ueber: String) -> String {
        Beispiel.objekt("mein_mandat") { o in
            var m = o["mandat"] as! [String: Any]
            m["id"] = Self.heute
            o["mandat"] = m
            o["laufende_lastschriften"] = [["einzugstag": "2026-12-21", "betrag_cent": 18000, "mandat_id": ueber, "iban_ende": "0007"]]
        }
    }

    @MainActor
    private func konto(_ s: Sitzung, _ zustand: KontoZustand = KontoZustand(), pfad: [KontoZiel] = []) -> some View {
        zustand.pfad = pfad
        return KontoBildschirm().environment(zustand).environment(s)
    }

    /// Die Karte sagt, was fehlt, und fuehrt zum Formular; ueberwiesen wird nicht.
    func testKontoOhneMandat() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        let zustand = KontoZustand()
        await pruefe(
            "mandat-konto-ohne", erwartet: [Mandatregeln.keinMandat, Mandatregeln.hinzufuegen, "Abrechnung ansehen"],
            nicht: ["überweis", "per Lastschrift"]
        ) { konto(s, zustand) }
        await pruefe("mandat-konto-ohne-getippt", schemata: [.hell], erwartet: [Mandatregeln.hinzufuegen], danach: { b in
            XCTAssertTrue(b.tippe(Mandatregeln.hinzufuegen))
            let fehlt = await b.warteAuf(["IBAN", "Ich erteile dieses Mandat"])
            XCTAssertEqual(fehlt, [])
        }) { konto(s, zustand) }
        XCTAssertEqual(zustand.pfad, [.blatt(.mandat)])
    }

    /// Mit Mandat bleibt die Karte, wie sie war.
    func testKontoMitMandat() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat"))
        await pruefe("mandat-konto-mit", schemata: [.hell], erwartet: ["Abrechnung ansehen"], nicht: ["Kein Mandat", Mandatregeln.hinzufuegen]) {
            konto(s)
        }
    }

    func testAbrechnungOhneMandat() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        await pruefe(
            "mandat-abrechnung-ohne", erwartet: [Mandatregeln.keinMandat, Mandatregeln.hinzufuegen, KontoLogik.mandatFehlt],
            nicht: ["Nächster Einzug", "Abrechnung ansehen"]
        ) { konto(s, pfad: [.abrechnung]) }
    }

    /// Ohne Mandat auf der Bankseite: hinzufuegen.
    func testBankHinzufuegen() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        await pruefe("mandat-bank-ohne", schemata: [.hell], erwartet: [KontoLogik.mandatFehlt, Mandatregeln.hinzufuegen]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Nach dem Wechsel: was noch ueber das alte Mandat laeuft, und wechseln geht weiter.
    func testBankNachWechsel() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: mandat(ueber: "m-alt"))
        await pruefe("mandat-bank-gewechselt", schemata: [.hell], erwartet: [
            "Mandat aktiv", Mandatregeln.wechseln,
            "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: \(Geld.formatCents(18000)) am 21.12.2026 (IBAN •••• 0007).",
        ]) { konto(s, pfad: [.blatt(.bank)]) }
    }

    /// Laeuft der Einzug ueber das heutige Mandat, ist nichts zu sagen; im Formular vor dem Wechsel schon.
    func testWechselnNenntLaufendeEinzuege() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: mandat(ueber: Self.heute))
        await pruefe("mandat-bank-laufend", schemata: [.hell], erwartet: [Mandatregeln.wechseln], nicht: ["Laufende Einzüge"]) {
            konto(s, pfad: [.blatt(.bank)])
        }
        await pruefe("mandat-wechseln", erwartet: [
            Mandatregeln.wechseln, KontoLogik.mandatErsetzt, "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet", "IBAN",
        ]) { konto(s, pfad: [.blatt(.bank), .blatt(.mandat)]) }
    }

    /// Der Kontoinhaber ist fuer jede Person Pflicht und beginnt leer, ohne Vorschlag (Entscheidung
    /// Lucas, 19.12.2026): darunter der Hinweis. Mit IBAN und Zustimmung, aber ohne Namen bleibt
    /// der Knopf gesperrt und nichts geht an mandat_erteilen; mit Namen geht er.
    func testKontoinhaberOhneVorschlag() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        let zustimmung = "Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis."
        await pruefe(
            "mandat-kontoinhaber", schemata: [.hell], erwartet: ["Kontoinhaber", Mandatregeln.inhaberHinweis, "IBAN"],
            nicht: ["Noah Brandt"], danach: { b in
                @MainActor func knopf() -> Buehne.Knoten? { b.knoten().last { $0.label == Mandatregeln.hinzufuegen && $0.merkmale.contains(.button) } }
                let iban = await b.tippeText("DE89370400440532013000", feld: "IBAN")
                XCTAssertTrue(iban, "IBAN-Feld")
                await b.rolle()
                XCTAssertTrue(b.tippe(zustimmung), "Zustimmung")
                let zugestimmt = await b.warte { b.knoten().contains { $0.label == zustimmung && $0.merkmale.contains(.selected) } }
                XCTAssertTrue(zugestimmt, "Zustimmung gesetzt")
                XCTAssertNotNil(knopf())
                XCTAssertTrue(knopf()?.merkmale.contains(.notEnabled) ?? false, "Ohne Kontoinhaber nicht abschickbar")
                b.tippe(Mandatregeln.hinzufuegen)
                await b.atme(0.3)
                XCTAssertTrue(a.aufrufe("mandat_erteilen").isEmpty, "Ohne Kontoinhaber kein RPC")
                // Gegenprobe: mit Namen ist der Knopf frei - es lag nur am Kontoinhaber.
                let inhaber = await b.tippeText("Eva Beispiel", feld: "Kontoinhaber")
                XCTAssertTrue(inhaber, "Feld Kontoinhaber")
                let frei = await b.warte { knopf().map { !$0.merkmale.contains(.notEnabled) } ?? false }
                XCTAssertTrue(frei, "Mit Kontoinhaber, IBAN und Zustimmung abschickbar")
            }
        ) { konto(s, pfad: [.blatt(.mandat)]) }
        XCTAssertTrue(a.aufrufe("mandat_erteilen").isEmpty)
    }

    /// Gesperrt: ein Satz statt des Knopfs.
    func testOhneKnopf() async throws {
        let a = Attrappe()
        let s = await sitzung(a, mandat: Beispiel.objekt("mein_mandat") { o in
            var m = o["mandat"] as! [String: Any]
            m["stand"] = "gesperrt"
            o["mandat"] = m
        })
        await pruefe("mandat-bank-gesperrt", schemata: [.hell], erwartet: [Mandatregeln.gesperrt], nicht: [Mandatregeln.wechseln, Mandatregeln.hinzufuegen]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }
}
