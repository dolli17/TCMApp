import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Verwaltung: Plaetze, Serien und die drei Blaetter (VerwaltungBildschirmfotoTest in apps/android).
final class VerwaltungBildschirmTests: BildschirmTestfall {
    private func attrappe() -> Attrappe {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        return a
    }

    private func verwaltung(_ a: Attrappe, admin: Bool? = true, start: VerwaltungAnsicht = .plaetze) -> some View {
        let zugang = VerwaltungZugang()
        zugang.sichtbar = true
        zugang.admin = admin
        return VerwaltungBildschirm(start: start).environment(zugang).environment(a.sitzung())
    }

    func testPlaetze() async {
        let a = attrappe()
        await pruefe("verwaltung-plaetze", erwartet: ["Verwaltung", "Plätze", "Serien", "Platz 1", "Platz 8", "Platz 9", "Sandplatz"]) {
            verwaltung(a)
        }
        XCTAssertTrue(Set(a.rpcs).isSuperset(of: ["plaetze_uebersicht", "belegungsarten_aktiv", "serien_uebersicht", "tagesplan", "buchungsregeln"]))
    }

    func testSerien() async {
        let a = attrappe()
        // Das Segment ist ein UISegmentedControl; der Test oeffnet gleich bei den Serien.
        await pruefe("verwaltung-serien", erwartet: ["Verwaltung", "Serien", "Jugendtraining", "Herren 30"]) {
            verwaltung(a, start: .serien)
        }
    }

    /// Volle Rechte und Platzwart sehen dasselbe. Nur der Satz ganz unten, was es im Web gibt, unterscheidet sich.
    func testUmfangJeRolle() async {
        let alles = "Mitglieder, Finanzen und alles Weitere verwaltest du im Web am Rechner."
        let plaetze = "Alles Weitere zu den Plätzen verwaltest du im Web am Rechner."
        for (name, admin, satz) in [("vorstand", true, alles), ("platzwart", false, plaetze), ("ohne-antwort", nil, nil)] as [(String, Bool?, String?)] {
            await pruefe("verwaltung-\(name)", schemata: [.hell], erwartet: ["Verwaltung", "Platz 1"] + [satz].compactMap { $0 }, danach: { buehne in
                await buehne.rolle()
                let knoten = buehne.knoten()
                XCTAssertEqual(knoten.map(\.label).filter { ["Plätze", "Serien", "Mitglieder"].contains($0) }, ["Plätze", "Serien"], name)
                XCTAssertEqual(knoten.map(\.label).filter { $0.contains("im Web") }, [satz].compactMap { $0 }, name)
                XCTAssertFalse(knoten.contains { $0.merkmale.contains(.link) }, name)
            }) { verwaltung(attrappe(), admin: admin) }
        }
    }

    func testLadefehler() async {
        let a = attrappe()
        a.setze("plaetze_uebersicht", .fehler("42501", "permission denied for function court_overview"))
        await pruefe("verwaltung-fehler", schemata: [.dunkel], erwartet: ["Verwaltung", "Dafür fehlt dir die Berechtigung.", "Noch einmal"]) {
            verwaltung(a)
        }
    }

    /// Faellt nur der Tagesplan aus, behauptet keine Zeile, ihr Platz sei frei. Stillgelegt ist Platz 9 trotzdem.
    func testOhneTagesplanIstKeinPlatzFrei() async {
        let a = attrappe()
        a.setze("tagesplan", .fehler("P0001", "Kaputt."))
        await pruefe("verwaltung-ohne-tagesplan", erwartet: ["Platz 1", "stillgelegt", "unbekannt"], nicht: ["frei"]) { verwaltung(a) }
    }

    func testLaedt() async {
        let a = attrappe()
        a.allesHaengt()
        await pruefe("verwaltung-laedt", schemata: [.hell], erwartet: ["Verwaltung"], nicht: ["Platz 1", "Noch einmal"]) { verwaltung(a) }
    }

    func testGrosseSchrift() async {
        let a = attrappe()
        await pruefe("verwaltung-schrift-gross", schemata: [.hell], schrift: .accessibility2, erwartet: ["Verwaltung", "Platz 1"]) { verwaltung(a) }
    }

    // MARK: - Blaetter

    private func modell(_ a: Attrappe) async -> VerwaltungModell {
        let m = VerwaltungModell(client: a.client())
        await m.laden()
        XCTAssertNil(m.fehler)
        XCTAssertEqual(m.stand?.plaetze.count, 9)
        XCTAssertEqual(m.stand?.aktivePlaetze.count, 8)
        XCTAssertEqual(m.stand?.serien.count, 2)
        XCTAssertEqual(m.stand?.blockungsarten.map(\.schluessel), ["training", "verbandsspiel", "platzpflege"])
        XCTAssertEqual(m.stand?.oeffnung, "08:00")
        XCTAssertEqual(m.stand?.schluss, "21:00")
        return m
    }

    func testBlattSperren() async {
        let m = await modell(attrappe())
        await pruefe("verwaltung-sperren", erwartet: ["Plätze sperren", "Alle Plätze wählen", "Plätze 1", "Plätze 8", "Sperren"]) {
            VerwaltungBlattInhalt(modell: m, blatt: .sperren)
        }
    }

    func testBlattSerieAnlegen() async {
        let m = await modell(attrappe())
        await pruefe("verwaltung-serie-anlegen", erwartet: ["Platz 1", "Training"]) {
            VerwaltungBlattInhalt(modell: m, blatt: .serieAnlegen)
        }
    }

    func testBlattSerie() async throws {
        let m = await modell(attrappe())
        let serie = try XCTUnwrap(m.stand?.serien.first)
        await pruefe("verwaltung-serie", erwartet: ["Jugendtraining", "Platz 8"]) {
            VerwaltungBlattInhalt(modell: m, blatt: .serie(serie))
        }
    }
}
