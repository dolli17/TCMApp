import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Verein: Getraenke, Veranstaltungen und das Detail (VereinBildschirmfotoTest in apps/android).
final class VereinBildschirmTests: BildschirmTestfall {
    private func verein(_ a: Attrappe, _ zustand: VereinZustand = VereinZustand()) -> some View {
        VereinBildschirm().environment(zustand).environment(a.sitzung())
    }

    // MARK: - Getraenke

    func testGetraenke() async {
        let a = Attrappe()
        await pruefe("verein-getraenke", erwartet: ["Verein", "Getränke", "Veranstaltungen", "Wasser still", "Apfelschorle"]) { verein(a) }
        XCTAssertEqual(Set(a.rpcs), ["getraenkekarte", "meine_entnahmen", "meine_ungelesenen"])
    }

    /// Zwei Artikel im Korb: unten steht die Leiste mit Summe und "Eintragen".
    func testGetraenkeMitKorb() async throws {
        let a = Attrappe()
        let karte: [Getraenk] = try JSONDecoder().decode([Getraenk].self, from: Beispiel.daten("getraenkekarte"))
        let zustand = VereinZustand()
        zustand.getraenke.karte = karte
        zustand.getraenke.korb = [karte[0].id: 2, karte[1].id: 1]
        let summe = Geld.formatCents(Getraenke.basketSummary(karte, zustand.getraenke.korb).totalCents)
        await pruefe("verein-getraenke-korb", erwartet: ["Wasser still", summe]) { verein(a, zustand) }
    }

    func testGetraenkeLeer() async {
        let a = Attrappe()
        a.setze("getraenkekarte", json: "[]")
        a.setze("meine_entnahmen", json: "[]")
        await pruefe("verein-getraenke-leer", schemata: [.hell], erwartet: ["Verein"], nicht: ["Wasser still"]) { verein(a) }
    }

    func testGetraenkeOhneBestaetigungZeigenKeinenAltenMonat() async throws {
        let a = Attrappe()
        a.setze("meine_entnahmen", json: "[]")
        let z = VereinZustand()
        z.getraenke.karte = try JSONDecoder().decode([Getraenk].self, from: Beispiel.daten("getraenkekarte"))
        z.getraenke.korb = [z.getraenke.karte[0].id: 1]
        await pruefe("verein-getraenke-offline", schemata: [.hell], erwartet: ["Summe diesen Monat", "noch nicht eingetragen. Eintragen"],
                     nicht: ["Summe diesen Monat"], danach: { b in
            a.setze("entnahme_buchen", .netzfehler(.networkConnectionLost))
            a.setze("meine_entnahmen", .netzfehler(.notConnectedToInternet))
            XCTAssertTrue(b.tippe("noch nicht eingetragen. Eintragen", genau: false))
            let fehlt = await b.warteAuf(["Noch einmal", "Wasser still", "Entnahmen ansehen"], hoechstens: 20)
            XCTAssertTrue(fehlt.isEmpty, "\(fehlt)")
            XCTAssertTrue(z.getraenke.korb.isEmpty)
        }) { verein(a, z) }
    }

    func testGetraenkeFehler() async {
        let a = Attrappe()
        a.netzAus()
        await pruefe("verein-getraenke-fehler", schemata: [.dunkel], erwartet: ["Verein", DbFehler.verbindungsfehlerText, "Noch einmal"]) {
            verein(a)
        }
    }

    func testGetraenkeLaedt() async {
        let a = Attrappe()
        a.allesHaengt()
        await pruefe("verein-getraenke-laedt", schemata: [.hell], erwartet: ["Verein"], nicht: ["Wasser still", "Noch einmal"]) { verein(a) }
    }

    // MARK: - Veranstaltungen

    private func liste() -> VereinZustand {
        let z = VereinZustand()
        z.reiter = .veranstaltungen
        return z
    }

    func testVeranstaltungen() async {
        let a = Attrappe()
        let z = liste()
        // Arbeitsdienste stehen im eigenen Reiter, nicht unter den Veranstaltungen.
        await pruefe("verein-veranstaltungen", erwartet: ["Verein", "Sommerfest", "Weihnachtsfeier", "Mitgliederversammlung"], nicht: ["Plätze winterfest machen"]) {
            verein(a, z)
        }
        XCTAssertEqual(Set(a.rpcs), ["veranstaltungen_fuer_mich", "meine_ungelesenen"])
    }

    func testVeranstaltungenLeer() async {
        let a = Attrappe()
        a.setze("veranstaltungen_fuer_mich", json: "[]")
        let z = liste()
        await pruefe("verein-veranstaltungen-leer", schemata: [.hell], erwartet: ["Gerade ist nichts geplant."]) { verein(a, z) }
    }

    func testVeranstaltungenFehler() async {
        let a = Attrappe()
        a.alleRpcsScheitern("Die Veranstaltungen sind gerade nicht erreichbar.")
        let z = liste()
        await pruefe("verein-veranstaltungen-fehler", schemata: [.dunkel], erwartet: ["Die Veranstaltungen sind gerade nicht erreichbar.", "Noch einmal"]) {
            verein(a, z)
        }
    }

    func testVeranstaltungenGrosseSchrift() async {
        let a = Attrappe()
        let z = liste()
        await pruefe("verein-schrift-gross", schemata: [.hell], schrift: .accessibility2, erwartet: ["Sommerfest"]) { verein(a, z) }
    }

    // MARK: - Detail

    private func detail(_ id: String, _ a: Attrappe) -> some View {
        NavigationStack { VeranstaltungBildschirm(id: id) }.environment(a.sitzung())
    }

    /// Angemeldet mit Begleitung, Bemerkung und offener Forderung.
    func testVeranstaltungAngemeldet() async {
        let a = Attrappe()
        let id = "e0000000-0000-4000-8000-000000000001"
        // Die Beschreibung steht weiter unten; oben Kalender, Teilen und die eigene Anmeldung.
        await pruefe("verein-veranstaltung", erwartet: ["Sommerfest", "Clubhaus", "Zum Kalender", "Teilen", "Anmeldung ändern"]) {
            detail(id, a)
        }
        // Die Liste kommt ganz; die App sucht die Veranstaltung darin (wie Android).
        XCTAssertFalse(a.aufrufe("veranstaltungen_fuer_mich").isEmpty)
        XCTAssertEqual(a.letzte("mein_wartelistenplatz")?["p_veranstaltung"] as? String, id)
    }

    /// Der dritte Reiter: eigener Stand und die Einsaetze der Art "arbeitsdienst".
    func testArbeitsdienst() async {
        let a = Attrappe()
        let z = VereinZustand()
        z.reiter = .arbeitsdienst
        await pruefe("verein-arbeitsdienst-liste", erwartet: ["Verein", "Arbeitsdienst", "Plätze winterfest machen"], nicht: ["Sommerfest"]) {
            verein(a, z)
        }
        XCTAssertTrue(Set(a.rpcs).isSuperset(of: ["veranstaltungen_fuer_mich", "mein_arbeitsdienst"]))
    }

    func testVeranstaltungArbeitsdienstAnmelden() async {
        let a = Attrappe()
        await pruefe("verein-arbeitsdienst", schemata: [.hell], erwartet: ["Plätze winterfest machen", "Anlage"]) {
            detail("e0000000-0000-4000-8000-000000000002", a)
        }
    }

    /// Das Anmeldeblatt wie im Entwurf: "Wer kommt", Bemerkung und unten der grosse Knopf.
    func testAnmeldeblatt() async {
        let a = Attrappe()
        await pruefe("verein-anmelden", schemata: [.hell], erwartet: ["Plätze winterfest machen"], danach: { b in
            XCTAssertTrue(b.tippe("Anmelden"))
            let fehlt = await b.warteAuf(["Wer kommt", "Bemerkung (freiwillig)", "Schließen"])
            XCTAssertEqual(fehlt, [])
            await b.atme(0.6)
        }) {
            detail("e0000000-0000-4000-8000-000000000002", a)
        }
    }

    func testVeranstaltungWarteliste() async {
        let a = Attrappe()
        await pruefe("verein-warteliste", schemata: [.dunkel], erwartet: ["Weihnachtsfeier", "Warteliste"]) {
            detail("e0000000-0000-4000-8000-000000000003", a)
        }
    }

    func testVeranstaltungOhneAnmeldung() async {
        let a = Attrappe()
        await pruefe("verein-versammlung", schemata: [.hell], erwartet: ["Mitgliederversammlung"]) {
            detail("e0000000-0000-4000-8000-000000000004", a)
        }
    }

    func testVeranstaltungAbgesagt() async {
        let a = Attrappe()
        await pruefe("verein-abgesagt", schemata: [.hell], erwartet: ["Schleifchenturnier"]) {
            detail("e0000000-0000-4000-8000-000000000006", a)
        }
    }

    func testVeranstaltungGibtEsNicht() async {
        let a = Attrappe()
        await pruefe("verein-veranstaltung-fehlt", schemata: [.hell], erwartet: ["Diese Veranstaltung gibt es nicht (mehr)."]) {
            detail("00000000-0000-4000-8000-00000000dead", a)
        }
    }

    func testVeranstaltungFehler() async {
        let a = Attrappe()
        a.netzAus()
        await pruefe("verein-veranstaltung-fehler", schemata: [.dunkel], erwartet: [DbFehler.verbindungsfehlerText]) {
            detail("e0000000-0000-4000-8000-000000000001", a)
        }
    }
}
