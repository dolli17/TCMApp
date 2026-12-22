import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Segment "Mitglieder" der Verwaltung (TCM-134), hell und dunkel.
final class MitgliederBildschirmTests: BildschirmTestfall {
    static let hinweise = #"""
    [{"mitgliedschaft_id":"m9","person_id":"00000000-0000-4000-a000-000000000008","name":"Kai Elternteil","nummer":"7",
      "art":"zurueckzahlen","betrag_cent":5000,"seit":"2026-12-20"},
     {"mitgliedschaft_id":"m8","person_id":"p8","name":"Bernd Block","nummer":"5","art":"zurueckfordern","betrag_cent":0,"seit":"2026-12-21"}]
    """#

    private func attrappe() -> Attrappe {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        a.setze("pfand_hinweise", json: Self.hinweise)
        a.setze("forderungen_uebersicht", json: #"""
        [{"id":"f1","person_id":"p","person":"Kai Elternteil","art":"beitrag","zeitraum":"2026","bezeichnung":"Beitrag 2026",
          "betrag_cent":15000,"faellig_ab":"2026-03-01","stand":"bezahlt","storno_grund":null,"einzugstag":null,"hat_mandat":true}]
        """#)
        a.setze("beitragszuordnungen", json: #"""
        [{"id":"z1","beitragsart_id":"a","beitragsart_name":"Aktiv","gemeinschaft":"einzeln","gueltig_ab":"2021-04-01","gueltig_bis":null,
          "hinweis":null,"berechnet_bis":null,"jahr":2026,"preis_cent":15000,"betrag_cent":15000,"anteil_prozent":100}]
        """#)
        a.setze("personen_uebersicht", json: #"[{"id":"p2","vorname":"Eva","nachname":"Elternteil","nummer":"8"}]"#)
        a.setze("beitragsarten_uebersicht", json: #"""
        [{"id":"a","name":"Aktiv","aktiv":true,"gemeinschaft":"einzeln","reihenfolge":1,"preis_cent":15000,
          "staffel":[{"monat_von":7,"monat_bis":12,"anteil_prozent":50}]},
         {"id":"b","name":"Paar","aktiv":true,"gemeinschaft":"paar","reihenfolge":2,"preis_cent":24000,"staffel":[]}]
        """#)
        a.setze("rechtstexte_uebersicht", json: #"""
        [{"id":"r1","code":"satzung","fassung":1,"titel":"Satzung","gilt_fuer":"mitglieder","aktiv":false,"aenderbar":false,
          "gueltig_ab":"2020-01-01","angelegt_am":"2020-01-01T00:00:00+00:00","text_md":"# Satzung","zustimmungen":40},
         {"id":"r2","code":"satzung","fassung":2,"titel":"Satzung","gilt_fuer":"mitglieder","aktiv":true,"aenderbar":true,
          "gueltig_ab":"2026-10-01","angelegt_am":"2026-10-01T00:00:00+00:00",
          "text_md":"## § 1 Name\n\nDer Verein heißt **TC Muckensturm**.\n\n- eins\n- zwei","zustimmungen":0}]
        """#)
        return a
    }

    private func verwaltung(_ a: Attrappe, admin: Bool, start: VerwaltungAnsicht = .plaetze) -> some View {
        let zugang = VerwaltungZugang()
        zugang.sichtbar = true
        zugang.admin = admin
        return VerwaltungBildschirm(start: start).environment(zugang).environment(a.sitzung())
    }

    private func seite(_ a: Attrappe, _ ziel: VerwaltungZiel) -> some View {
        NavigationStack { VerwaltungZielSeite(ziel: ziel) }.environment(a.sitzung())
    }

    func testPlatzwartSiehtKeinNeuesSegment() async {
        let a = attrappe()
        await pruefe("verwaltung-platzwart-ohne-mitglieder", schemata: [.hell], erwartet: ["Plätze", "Serien", "Platz 1"], nicht: ["Mitglieder", "Zu erledigen"]) {
            verwaltung(a, admin: false)
        }
        XCTAssertFalse(a.rpcs.contains("pfand_hinweise"))
    }

    func testVorstandSiehtSegment() async {
        let a = attrappe()
        await pruefe("verwaltung-vorstand-segmente", schemata: [.hell], erwartet: ["Plätze", "Serien", "Mitglieder"]) {
            verwaltung(a, admin: true)
        }
    }

    func testSegmentMitglieder() async {
        let a = attrappe()
        await pruefe("verwaltung-mitglieder", erwartet: [
            "Zu erledigen", "Kai Elternteil", "Pfand zurückzahlen · 50,00\u{00A0}€", "seit 20.12.2026", "Bernd Block",
            "Schlüssel zurückfordern", "Alle Mitglieder", "Beitragsarten", "Anteil im Eintrittsjahr", "Rechtstexte",
            "Satzung, Beitragsordnung, Datenschutz", "Weitere Verwaltung am PC",
        ]) {
            verwaltung(a, admin: true, start: .mitglieder)
        }
    }

    func testSegmentOhneHinweise() async {
        let a = attrappe()
        a.setze("pfand_hinweise", json: "[]")
        await pruefe("verwaltung-mitglieder-leer", schemata: [.hell], erwartet: ["Alle Mitglieder", "Rechtstexte"], nicht: ["Zu erledigen"]) {
            verwaltung(a, admin: true, start: .mitglieder)
        }
    }

    func testAlleMitglieder() async {
        let a = attrappe()
        await pruefe("verwaltung-alle-mitglieder", erwartet: ["Alle Mitglieder", "Eva Elternteil", "Nr. 8"]) {
            seite(a, .alleMitglieder)
        }
        XCTAssertEqual(a.letzte("personen_uebersicht") as? [String: String], ["p_filter": "mitglieder"])
    }

    func testMitglied() async {
        let a = attrappe()
        await pruefe("verwaltung-mitglied", erwartet: [
            "Kai Elternteil", "Nr. 7", "Kein Schlüssel ausgegeben", "Schlüssel ausgeben", "Aktiv", "Beitragsgemeinschaft bilden",
            "TCM-2026-00005", "Aktiv", "Beitrag 2026", "Bezahlt",
        ]) {
            seite(a, .mitglied("00000000-0000-4000-a000-000000000008"))
        }
    }

    func testMitgliedMitSchluesselHinweisUndGesperrtemMandat() async {
        let a = attrappe()
        a.setze("person_akte", json: Beispiel.objekt("person_akte") { o in
            var ms = (o["mitgliedschaften"] as? [[String: Any]]) ?? []
            ms[0]["schluessel"] = true
            ms[0]["pfand_stand"] = "bezahlt"
            ms[0]["pfand_rueckgabe_am"] = "2026-12-20"
            ms[0]["beitragsgemeinschaft_id"] = "g1"
            ms[0]["partner"] = ["person_id": "p2", "mitgliedschaft_id": "m2", "name": "Eva Elternteil"]
            o["mitgliedschaften"] = ms
        })
        a.setze("person_finanzen", json: Beispiel.objekt("person_finanzen") { o in
            var md = (o["mandate"] as? [[String: Any]]) ?? []
            md[0]["stand"] = "gesperrt"
            md[0]["sperrgrund"] = "Rücklastschrift MD06"
            o["mandate"] = md
        })
        await pruefe("verwaltung-mitglied-hinweis", erwartet: [
            "Schlüssel ausgegeben, Pfand bezahlt", "Offen: Schlüssel zurückfordern und Pfand zurückzahlen", "Abhaken",
            "Schlüssel zurücknehmen", "Beitragsgemeinschaft mit Eva Elternteil", "Beitragsgemeinschaft auflösen",
            "Gesperrt", "Grund: Rücklastschrift MD06", "Sperre aufheben",
        ], nicht: ["Beitragsgemeinschaft bilden"]) {
            seite(a, .mitglied("00000000-0000-4000-a000-000000000008"))
        }
    }

    func testForderung() async {
        let a = attrappe()
        a.setze("forderung_akte", json: Beispiel.objekt("forderung_akte") { o in
            o["stand"] = "erlassen"
            o["zahlung_zuruecknehmbar"] = true
        })
        await pruefe("verwaltung-forderung", erwartet: ["Forderung", "25,00\u{00A0}€", "Erlassen", "Erlass zurücknehmen", "Verlauf", "Angelegt"]) {
            seite(a, .forderung("58cb4aa2-aa83-42f9-b6a4-41b7d7cac5d1"))
        }
    }

    func testBeitragsarten() async {
        let a = attrappe()
        await pruefe("verwaltung-beitragsarten", erwartet: [
            "Beitragsarten", "Aktiv", "150,00\u{00A0}€ im Jahr", "Eintritt Juli bis Dezember: 50 %", "Paar", "Voller Beitrag, egal in welchem Monat",
        ]) {
            seite(a, .beitragsarten)
        }
    }

    func testRechtstexte() async {
        let a = attrappe()
        await pruefe("verwaltung-rechtstexte", erwartet: [
            "Rechtstexte", "Satzung", "Fassung 2 · gültig ab 01.10.2026", "Niemand hat zugestimmt", "Neue Fassung", "Text bearbeiten",
            "Frühere Fassungen", "Fassung 1 · gültig ab 01.01.2020", "Beitragsordnung", "Noch kein Text", "Datenschutz",
        ]) {
            seite(a, .rechtstexte)
        }
    }

    func testRechtstextLesen() async {
        await pruefe("verwaltung-rechtstext-lesen", erwartet: ["§ 1 Name", "Der Verein heißt TC Muckensturm.", "eins", "zwei"]) {
            RechtstextAnsicht(md: "## § 1 Name\n\nDer Verein heißt **TC Muckensturm**.\n\n- eins\n- zwei")
                .padding()
                .background(Farbe.bg)
        }
    }
}
