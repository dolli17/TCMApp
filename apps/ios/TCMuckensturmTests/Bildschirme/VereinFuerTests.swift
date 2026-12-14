import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * „Für“ im Verein (Entscheidung 13.12.2026): Getraenke, Veranstaltungen und
 * Arbeitsdienst haben ihre eigene Wahl statt des Umschalters. Zur Wahl stehen
 * nur Personen mit Mitgliedschaft; vorgewaehlt ist man selbst, sonst das erste
 * Kind. Wie VereinFuerTest und das Foto verein-getraenke-fuer-kai in apps/android.
 */
final class VereinFuerTests: BildschirmTestfall {
    private let eva = "00000000-0000-4000-a000-000000000007"
    private let kai = "00000000-0000-4000-a000-000000000008"
    private let lina = "00000000-0000-4000-a000-000000000009"

    /// Eva mit Kai und Lina; evaMitglied: ob Eva selbst Mitglied ist (im Beispiel nicht).
    @MainActor
    private func sitzung(_ a: Attrappe, evaMitglied: Bool) async throws -> Sitzung {
        var o = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(try Beispiel.beispiel("ich-eltern").utf8)) as? [String: Any]
        )
        if evaMitglied {
            o["mitglied"] = true
            var personen = o["personen"] as? [[String: Any]] ?? []
            if !personen.isEmpty { personen[0]["mitglied"] = true }
            o["personen"] = personen
        }
        a.setze("ich", json: String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self))
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    private func kopf(_ anfrage: Attrappe.Anfrage?) -> String? {
        anfrage?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    // MARK: - Logik

    func testTexte() {
        XCTAssertEqual(VereinLogik.monatTitel(nil), "Dein Monat")
        XCTAssertEqual(VereinLogik.monatTitel("Kai"), "Monat von Kai")
        XCTAssertEqual(VereinLogik.standTitel("Kai"), "Stand von Kai")
        XCTAssertEqual(VereinLogik.eintragenText(nil), "Jetzt eintragen")
        XCTAssertEqual(VereinLogik.eintragenText("Kai"), "Für Kai eintragen")
        XCTAssertEqual(VereinLogik.anmeldenText("Kai", warteliste: false), "Kai anmelden")
        XCTAssertEqual(VereinLogik.anmeldenText("Kai", warteliste: true), "Kai auf die Warteliste")
        XCTAssertEqual(VereinLogik.anmeldenText(nil, warteliste: false), "Anmelden")
        XCTAssertEqual(VereinLogik.angemeldetText("Kai", wartet: false), "Kai ist angemeldet")
        XCTAssertEqual(VereinLogik.angemeldetText(nil, wartet: true), "Du stehst auf der Warteliste")
    }

    // MARK: - Wahl

    /// Eva ist Mitglied: „Ich“ vorgewaehlt, ohne Kopf; Kai gewaehlt: mit seinem Kopf, der Korb bleibt nicht.
    @MainActor
    func testMitgliedWaehltKai() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, evaMitglied: true)
        let z = VereinZustand()
        z.uebernehme(s.handeln.ich)
        XCTAssertEqual(z.kandidaten.map(\.id), [eva, kai, lina])
        XCTAssertEqual(z.fuerPerson?.id, eva)
        XCTAssertNil(z.fuerName)
        _ = try? await Vereinsdaten(z.rpc(s)).getraenkekarte()
        XCTAssertNil(kopf(a.aufrufe("getraenkekarte").last))

        z.korb = ["x": 1]
        z.waehle(kai)
        XCTAssertEqual(z.fuerName, "Kai")
        XCTAssertEqual(z.korb, [:], "Der Korb gehoert der vorigen Person")
        _ = try? await Vereinsdaten(z.rpc(s)).getraenkekarte()
        XCTAssertEqual(kopf(a.aufrufe("getraenkekarte").last), kai, "Wie im Web: der Kopf geht an jeden Aufruf")
        // Der Umschalter bleibt unberuehrt.
        XCTAssertNil(s.handeln.fuerAndere)
    }

    /// Eva ist kein Mitglied: Kai ist vorgewaehlt, „Ich“ steht nicht zur Wahl.
    @MainActor
    func testElternteilOhneMitgliedschaft() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, evaMitglied: false)
        let z = VereinZustand()
        z.uebernehme(s.handeln.ich)
        XCTAssertEqual(z.kandidaten.map(\.id), [kai, lina])
        XCTAssertEqual(z.fuerPerson?.id, kai)
        XCTAssertEqual(z.fuerName, "Kai")
    }

    /// Ein Termin eines Kindes auf Home oeffnet die Veranstaltung gleich fuer das Kind.
    @MainActor
    func testVeranstaltungFuerKind() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, evaMitglied: true)
        let z = VereinZustand()
        z.uebernehme(s.handeln.ich)
        z.oeffne(.veranstaltungFuer("e1", person: lina))
        XCTAssertEqual(z.reiter, .veranstaltungen)
        XCTAssertEqual(z.pfad, ["e1"])
        XCTAssertEqual(z.fuerName, "Lina")
    }

    /**
     * Derselbe Weg, bevor der Tab Verein je ich() uebernommen hat (Kaltstart, Prüfung 4 zu #274):
     * die Wahl von Home geht nicht verloren, sondern gilt, sobald ich() da ist.
     */
    @MainActor
    func testVeranstaltungFuerKindVorDemErstenLaden() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, evaMitglied: true)
        let z = VereinZustand()
        z.oeffne(.veranstaltungFuer("e1", person: lina))
        z.uebernehme(s.handeln.ich)
        XCTAssertEqual(z.reiter, .veranstaltungen)
        XCTAssertEqual(z.pfad, ["e1"])
        XCTAssertEqual(z.fuerPerson?.id, lina)
        XCTAssertEqual(z.fuerName, "Lina")
    }

    /// Anmelden fuer ein Kind: Satz ohne „du“, mit seinem Kopf.
    @MainActor
    func testAnmeldenFuerKind() async throws {
        let a = Attrappe()
        a.setze("veranstaltung_anmelden", json: "\"angemeldet\"")
        let s = try await sitzung(a, evaMitglied: true)
        let z = VereinZustand()
        z.uebernehme(s.handeln.ich)
        z.waehle(kai)
        let r = await Vereinsdaten(z.rpc(s)).meldeAn("e1", begleitpersonen: 0, bemerkung: "")
        XCTAssertEqual(r.ergebnis.meldung, "Angemeldet.")
        XCTAssertEqual(kopf(a.aufrufe("veranstaltung_anmelden").last), kai)
    }

    // MARK: - Bildschirme

    /// Getraenke fuer Kai: Zeile „Für“, die Monatskarte nennt ihn.
    func testGetraenkeFuerKai() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, evaMitglied: true)
        let z = await MainActor.run { () -> VereinZustand in
            let z = VereinZustand()
            z.uebernehme(s.handeln.ich)
            return z
        }
        // Nur hell: der Zustand ist nach dem ersten Durchgang schon auf Kai.
        await pruefe("verein-getraenke-fuer-kai", schemata: [.hell], erwartet: ["Für", "Ich", "Kai", "Lina"], danach: { b in
            // Antippen prueft der Simulator; hier waehlt der Zustand wie die Kapsel.
            await MainActor.run { z.waehle(self.kai) }
            for _ in 0..<40 where !b.texte().contains(where: { $0.hasPrefix("Summe von Kai diesen Monat") }) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertTrue(b.texte().contains { $0.hasPrefix("Summe von Kai diesen Monat") }, "\(b.texte())")
        }) { VereinBildschirm().environment(z).environment(s) }
    }

    /// Ohne Kind: keine Zeile „Für“.
    func testOhneKindKeineWahl() async {
        let a = Attrappe()
        await pruefe("verein-getraenke-ohne-fuer", schemata: [.hell], erwartet: ["Wasser still"], nicht: ["Monat von"]) {
            VereinBildschirm().environment(VereinZustand()).environment(a.sitzung())
        }
    }
}
