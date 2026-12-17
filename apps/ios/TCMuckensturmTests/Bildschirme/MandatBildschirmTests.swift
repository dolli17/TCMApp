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
    private let eva = "00000000-0000-4000-a000-000000000007"
    private let kai = "00000000-0000-4000-a000-000000000008"

    /// Eva ist angemeldet; sie zahlt selbst und fuer Kai.
    @MainActor
    private func sitzung(_ a: Attrappe, mandat: String) async throws -> Sitzung {
        a.setze("ich", json: try Beispiel.beispiel("ich-eltern"))
        a.setze("mein_mandat", json: mandat)
        a.setze("mein_beitrag", json: Beispiel.objekt("mein_beitrag") { o in
            o["zahler"] = ["person_id": self.eva, "vorname": "Eva", "nachname": "Elternteil", "selbst": true, "hat_mandat": false]
        })
        a.setze("mandat_vorschau", json: Beispiel.objekt("mandat_vorschau") { $0["inhaber"] = "Eva Elternteil" })
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    /// Evas aktives Mandat m-heute; ein Einzug steckt schon in einer Bankdatei, ueber das Mandat `ueber`.
    private func mandat(ueber: String) -> String {
        Beispiel.objekt("mein_mandat") { o in
            var m = o["mandat"] as! [String: Any]
            m["id"] = "m-heute"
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
        let s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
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
        let s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat"))
        await pruefe("mandat-konto-mit", schemata: [.hell], erwartet: ["Abrechnung ansehen"], nicht: ["Kein Mandat", Mandatregeln.hinzufuegen]) {
            konto(s)
        }
    }

    func testAbrechnungOhneMandat() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        await pruefe(
            "mandat-abrechnung-ohne", erwartet: [Mandatregeln.keinMandat, Mandatregeln.hinzufuegen, KontoLogik.mandatFehlt],
            nicht: ["Nächster Einzug", "Abrechnung ansehen"]
        ) { konto(s, pfad: [.abrechnung]) }
    }

    /// Auf Kais Seite fehlt Evas Mandat: Der Knopf schliesst sie und fuehrt in Evas Konto.
    func testKaiFuehrtInsEigeneKonto() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        let e = try XCTUnwrap(FamilienLogik.eintraege(s.handeln.ich).first { $0.id == kai })
        let zustand = KontoZustand()
        await pruefe("mandat-kai-ohne", schemata: [.hell], erwartet: [Mandatregeln.keinMandat], danach: { b in
            XCTAssertTrue(b.tippe(Mandatregeln.hinzufuegen))
        }) { KontoBildschirm(familie: e).environment(zustand).environment(s) }
        XCTAssertEqual(zustand.pfad, [.blatt(.mandat)])
    }

    /// Ohne Mandat auf der Bankseite: hinzufuegen.
    func testBankHinzufuegen() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        await pruefe("mandat-bank-ohne", schemata: [.hell], erwartet: [KontoLogik.mandatFehlt, Mandatregeln.hinzufuegen]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Nach dem Wechsel: was noch ueber das alte Mandat laeuft, und wechseln geht weiter.
    func testBankNachWechsel() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: mandat(ueber: "m-alt"))
        await pruefe("mandat-bank-gewechselt", schemata: [.hell], erwartet: [
            "Mandat aktiv", Mandatregeln.wechseln,
            "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: \(Geld.formatCents(18000)) am 21.12.2026 (IBAN •••• 0007).",
        ]) { konto(s, pfad: [.blatt(.bank)]) }
    }

    /// Laeuft der Einzug ueber das heutige Mandat, ist nichts zu sagen; im Formular vor dem Wechsel schon.
    func testWechselnNenntLaufendeEinzuege() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: mandat(ueber: "m-heute"))
        await pruefe("mandat-bank-laufend", schemata: [.hell], erwartet: [Mandatregeln.wechseln], nicht: ["Laufende Einzüge"]) {
            konto(s, pfad: [.blatt(.bank)])
        }
        await pruefe("mandat-wechseln", erwartet: [
            Mandatregeln.wechseln, KontoLogik.mandatErsetzt, "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet", "IBAN",
        ]) { konto(s, pfad: [.blatt(.bank), .blatt(.mandat)]) }
    }

    /// Wer bisher zahlt, steht vor dem Speichern da.
    func testHinweisAufBisherigenZahler() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, mandat: Beispiel.objekt("mein_mandat-ohne") { $0["braucht_mandat"] = false })
        a.setze("mein_beitrag", json: Beispiel.objekt("mein_beitrag") { o in
            o["zahler"] = ["person_id": "z", "vorname": "Paul", "nachname": "Zahler", "selbst": false, "hat_mandat": true]
        })
        await pruefe("mandat-zahler-wechsel", schemata: [.hell], erwartet: ["Paul Zahler zahlt bisher für dich."], nicht: [KontoLogik.mandatErsetzt]) {
            konto(s, pfad: [.blatt(.mandat)])
        }
    }

    /// Unter 18 und gesperrt: ein Satz statt des Knopfs.
    func testOhneKnopf() async throws {
        let a = Attrappe()
        var s = try await sitzung(a, mandat: Beispiel.objekt("mein_mandat") { o in
            var m = o["mandat"] as! [String: Any]
            m["stand"] = "gesperrt"
            o["mandat"] = m
        })
        await pruefe("mandat-bank-gesperrt", schemata: [.hell], erwartet: [Mandatregeln.gesperrt], nicht: [Mandatregeln.wechseln, Mandatregeln.hinzufuegen]) {
            konto(s, pfad: [.blatt(.bank)])
        }
        s = try await sitzung(a, mandat: try Beispiel.beispiel("mein_mandat-ohne"))
        a.setze("mandat_vorschau", json: Beispiel.objekt("mandat_vorschau") { $0["volljaehrig"] = false })
        await pruefe("mandat-unter-18", schemata: [.hell], erwartet: [Mandatregeln.ab18], nicht: ["IBAN"]) {
            konto(s, pfad: [.blatt(.mandat)])
        }
    }
}
