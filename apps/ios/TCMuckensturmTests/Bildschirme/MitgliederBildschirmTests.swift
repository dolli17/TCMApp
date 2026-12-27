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
        [{"id":"z1","beitragsart_id":"a","beitragsart_name":"Aktiv","gemeinschaft":"keine","gueltig_ab":"2021-04-01","gueltig_bis":null,
          "hinweis":null,"berechnet_bis":null,"jahr":2026,"preis_cent":15000,"betrag_cent":15000,"anteil_prozent":100}]
        """#)
        a.setze("personen_uebersicht", json: #"[{"id":"p2","vorname":"Eva","nachname":"Elternteil","nummer":"8"}]"#)
        a.setze("beitragsarten_uebersicht", json: #"""
        [{"id":"a","name":"Aktiv","aktiv":true,"gemeinschaft":"keine","reihenfolge":1,"preis_cent":15000,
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
            "gilt", "früher", "Fassung 1 · gültig ab 01.01.2020", "Beitragsordnung", "Noch kein Text", "Datenschutz",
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

    // MARK: Laden und Ergebnis am Knopf (docs/design/bewegung.md, Abschnitt 3)

    private lazy var uhr = stelleUhr()
    private static let person = "00000000-0000-4000-a000-000000000008"

    /// Kreis und Haken ganz ablaufen lassen.
    private func bisZumWechsel() async {
        await uhr.ablauf(340)
        await uhr.ablauf(240)
        await buehne.atme(0.8)
    }

    /// Der rote Kreis, danach steht der Grund am Knopf und ist gelesen.
    private func bisZumGrund() async {
        await uhr.ablauf(220)
        await uhr.vor(320)
        await uhr.vor(400)
        await buehne.atme(0.6)
    }

    private func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    /// Oeffnet ein Blatt ueber seinen Knopf auf der Seite (den ersten mit diesem Anfang).
    private func oeffne(_ a: Attrappe, _ ziel: VerwaltungZiel, _ knopf: String, _ imBlatt: String) async {
        hoereMit()
        _ = uhr
        buehne.zeige(seite(a, ziel))
        await buehne.warteAuf([knopf])
        await buehne.atme(0.3)
        await oeffne(knopf, imBlatt)
    }

    private func oeffne(_ knopf: String, _ imBlatt: String) async {
        XCTAssertEqual(buehne.knoten().first { $0.label.hasPrefix(knopf) }?.objekt.accessibilityActivate(), true, "\(buehne.texte())")
        let da = await buehne.warte { self.buehne.enthaelt(imBlatt) }
        XCTAssertTrue(da, "\(buehne.texte())")
        await buehne.atme(0.8)
    }

    /// Was im Blatt steht, ohne die Seite dahinter.
    private var imBlatt: [String] { Array(buehne.texte().drop { $0 != "Schließen" }) }

    /// Wartet, bis die Anfrage ankam.
    private func bisGesendet(_ rpc: String, _ a: Attrappe, mal: Int = 1) async {
        let da = await buehne.warte { a.aufrufe(rpc).count == mal }
        XCTAssertTrue(da, "\(rpc): \(a.aufrufe(rpc).count)")
        await buehne.atme(0.4)
    }

    private static func akte(schluessel: Bool) -> String {
        Beispiel.objekt("person_akte") { o in
            var ms = (o["mitgliedschaften"] as? [[String: Any]]) ?? []
            ms[0]["schluessel"] = schluessel
            if schluessel { ms[0]["pfand_stand"] = "offen" }
            o["mitgliedschaften"] = ms
        }
    }

    /// Schluessel ausgeben: Die Seite laedt unter dem Haken neu, das Blatt aendert sich dabei nicht.
    func testAusgebenMitHaken() async {
        let a = attrappe()
        a.setze("person_akte", json: Self.akte(schluessel: false))
        await oeffne(a, .mitglied(Self.person), "Schlüssel ausgeben", "Ausgeben")
        a.setze("schluessel_setzen") { [unowned a, neu = Self.akte(schluessel: true)] _ in
            a.setze("person_akte", json: neu)
            return .leer
        }
        let (vorher, geladen) = (imBlatt, a.aufrufe("person_akte").count)
        XCTAssertTrue(buehne.tippe("Ausgeben"))
        await bisGesendet("schluessel_setzen", a)
        await uhr.bis(340)
        XCTAssertEqual(a.aufrufe("person_akte").count, geladen + 1, "Laedt sofort neu.")
        XCTAssertFalse(frei("Ausgeben"))
        await uhr.ablauf(340)
        buehne.tippe("Ausgeben")
        await buehne.atme(0.4)
        XCTAssertEqual(imBlatt, vorher, "Das Blatt behaelt Inhalt und Knopfnamen.")
        haengeAn(buehne.bild(), name: "haken-schluessel")
        await uhr.ablauf(240)
        await buehne.atme(0.8)
        XCTAssertFalse(buehne.enthaelt("Ausgeben"))
        XCTAssertTrue(buehne.enthaelt("Schlüssel zurücknehmen"), "\(buehne.texte())")
        XCTAssertFalse(buehne.texte().contains("Schlüssel ausgegeben."), "Das hat schon der Haken gesagt.")
        XCTAssertEqual(a.aufrufe("schluessel_setzen").count, 1)
        XCTAssertEqual(angesagt, ["Schlüssel ausgegeben."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Waehrend des Hakens geschlossen und wieder geoeffnet: Der alte Wechsel schliesst das neue Blatt nicht.
    func testSchliessenWaehrendDesHakens() async {
        let a = attrappe()
        let zeile = "Aktiv, 150,00"
        await oeffne(a, .beitragsarten, zeile, "Speichern")
        // Aus 50 % werden 5 %.
        await buehne.tippeText("", feld: "Anteil in %")
        buehne.aktivesFeld?.deleteBackward()
        await buehne.atme(0.3)
        guard frei("Speichern") else { return XCTFail("\(buehne.texte())") }
        XCTAssertTrue(buehne.tippe("Speichern"))
        await bisGesendet("beitragsstaffel_setzen", a)
        await uhr.ablauf(340)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await buehne.atme(0.8)
        XCTAssertFalse(buehne.enthaelt("Änderungen verwerfen?"))
        XCTAssertFalse(buehne.enthaelt("Speichern"))
        XCTAssertFalse(buehne.enthaelt("Anteil im Eintrittsjahr gespeichert."), "Den Haken sieht man noch im Zugehen: \(buehne.texte())")
        await oeffne(zeile, "Speichern")
        await uhr.vor(240)
        await buehne.atme(0.8)
        XCTAssertTrue(buehne.enthaelt("Speichern"))
        XCTAssertEqual(angesagt, ["Anteil im Eintrittsjahr gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Passt das Blatt noch, steht der Grund am Knopf. Passt es nicht mehr, sagt ihn die Seite.
    func testAusgebenScheitert() async {
        let a = attrappe()
        a.setze("person_akte", json: Self.akte(schluessel: false))
        a.setze("schluessel_setzen", .fehler("P0001", "Das geht gerade nicht."))
        await oeffne(a, .mitglied(Self.person), "Schlüssel ausgeben", "Ausgeben")
        XCTAssertTrue(buehne.tippe("Ausgeben"))
        await bisGesendet("schluessel_setzen", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt("Das geht gerade nicht."), "\(buehne.texte())")
        XCTAssertTrue(frei("Ausgeben"))
        haengeAn(buehne.bild(), name: "haken-schluessel-grund")

        a.setze("schluessel_setzen", .netzfehler(.timedOut))
        XCTAssertTrue(buehne.tippe("Ausgeben"))
        let ohne = await buehne.warte { a.aufrufe("schluessel_setzen").count >= 2 }
        XCTAssertTrue(ohne)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt(MitgliederLogik.schluesselOhneAntwort), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
        haengeAn(buehne.bild(), name: "haken-schluessel-ohne-antwort")

        let bisher = a.aufrufe("schluessel_setzen").count
        a.setze("schluessel_setzen", .fehler("P0001", "Schon ausgegeben."))
        a.setze("person_akte", json: Self.akte(schluessel: true))
        XCTAssertTrue(buehne.tippe("Ausgeben"))
        await bisGesendet("schluessel_setzen", a, mal: bisher + 1)
        await buehne.atme(0.8)
        XCTAssertFalse(buehne.enthaelt("Ausgeben"))
        XCTAssertTrue(buehne.enthaelt("Schon ausgegeben."), "\(buehne.texte())")
        await uhr.vor(580)
        XCTAssertEqual(angesagt, ["Das geht gerade nicht.", MitgliederLogik.schluesselOhneAntwort, "Schon ausgegeben."])
        XCTAssertEqual(haptik, [.error, .error, .error])
    }

    func testErlassZuruecknehmenMitHaken() async {
        let a = attrappe()
        a.setze("forderung_akte", json: Beispiel.objekt("forderung_akte") { ($0["stand"], $0["zahlung_zuruecknehmbar"]) = ("erlassen", true) })
        a.setze("zahlung_zuruecknehmen", .leer)
        await oeffne(a, .forderung("58cb4aa2-aa83-42f9-b6a4-41b7d7cac5d1"), "Erlass zurücknehmen", "Grund")
        await buehne.tippeText("Vertan", feld: "Grund")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Erlass zurücknehmen"))
        await bisGesendet("zahlung_zuruecknehmen", a)
        XCTAssertTrue(buehne.enthaelt("Grund"))
        haengeAn(buehne.bild(), name: "haken-erlass")
        await bisZumWechsel()
        XCTAssertFalse(buehne.texte().contains("Grund"), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Erlass zurückgenommen."))
        XCTAssertEqual(angesagt, ["Erlass zurückgenommen."])
        XCTAssertEqual(haptik, [.success])
    }

    // MARK: Neue Fassung

    private static let kennung = #""c0000000-0000-4000-8000-000000000009""#

    /// „Neue Fassung“ mit neuem Titel, bereit zum Veroeffentlichen.
    private func neueFassung(_ a: Attrappe) async {
        await oeffne(a, .rechtstexte, "Neue Fassung", "Veröffentlichen")
        await buehne.tippeText(" 2027", feld: "Titel")
        await buehne.atme(0.3)
    }

    /// Tippt „Veröffentlichen“ und bestaetigt die Rueckfrage.
    private func veroeffentliche(_ frage: String) async {
        XCTAssertTrue(buehne.tippe("Veröffentlichen"))
        await buehne.atme(0.8)
        XCTAssertTrue(buehne.enthaelt("Neue Fassung veröffentlichen?"))
        XCTAssertTrue(buehne.enthaelt(frage), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippeImDialog("Veröffentlichen"))
    }

    /// Ohne Antwort, und dann gilt der Entwurf doch: Haken, ohne ihn doppelt anzulegen. Auch nach einem Umweg ueber einen
    /// anderen Text und die Rueckfrage dazu.
    func testNeueFassungDochGespeichert() async {
        let a = attrappe()
        await neueFassung(a)
        a.setze("rechtstext_anlegen", .fehler("503", "", status: 503))
        await veroeffentliche("Sie ersetzt sofort Fassung 2.")
        XCTAssertEqual(haptik, [], "Vor der Rueckfrage kein Haken.")
        await bisGesendet("rechtstext_anlegen", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt(MitgliederLogik.neueFassungOhneAntwort), "\(buehne.texte())")
        haengeAn(buehne.bild(), name: "haken-fassung-ohne-antwort")

        a.setze("rechtstexte_uebersicht", json: Self.rechtstexte(neuerTitel: "Satzung 2027"))
        await buehne.tippeText("x", feld: "Titel")
        await buehne.atme(0.3)
        await veroeffentliche("Sie ersetzt sofort Fassung 2.")
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt("Inzwischen gilt Fassung 3."), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Veröffentlichen"))
        await buehne.atme(0.8)
        XCTAssertTrue(buehne.enthaelt("Sie ersetzt sofort Fassung 3."), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippeImDialog("Doch nicht"))
        await buehne.atme(0.8)
        await buehne.tippeText("", feld: "Titel")
        buehne.aktivesFeld?.deleteBackward()
        await buehne.atme(0.3)
        await veroeffentliche("Sie ersetzt sofort Fassung 3.")
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Veröffentlichen"), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("Satzung 2027"))
        XCTAssertEqual(a.aufrufe("rechtstext_anlegen").count, 1)
        XCTAssertEqual(angesagt, [
            MitgliederLogik.neueFassungOhneAntwort, MitgliederLogik.neuereFassung(3), "Die neue Fassung gilt jetzt.",
        ])
        XCTAssertEqual(haptik, [.error, .error, .success])
    }

    /// Der erste Versuch kam erst an, als das Blatt schon zu war. Aus einem neuen entsteht derselbe Text nicht noch einmal.
    func testNeueFassungAusNeuemBlatt() async {
        let a = attrappe()
        await neueFassung(a)
        a.setze("rechtstext_anlegen", .fehler("503", "", status: 503))
        await veroeffentliche("Sie ersetzt sofort Fassung 2.")
        await bisGesendet("rechtstext_anlegen", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.tippe("Schließen"))
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.tippeImDialog("Verwerfen"))
        let zu = await buehne.warte { !self.buehne.enthaelt("Veröffentlichen") }
        XCTAssertTrue(zu)
        await buehne.atme(0.8)

        await oeffne("Neue Fassung", "Veröffentlichen")
        a.setze("rechtstexte_uebersicht", json: Self.rechtstexte(neuerTitel: "Satzung 2027"))
        await buehne.tippeText(" 2027", feld: "Titel")
        await buehne.atme(0.3)
        await veroeffentliche("Sie ersetzt sofort Fassung 2.")
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Veröffentlichen"), "\(buehne.texte())")
        XCTAssertEqual(a.aufrufe("rechtstext_anlegen").count, 1)
        XCTAssertEqual(angesagt, [MitgliederLogik.neueFassungOhneAntwort, "Die neue Fassung gilt jetzt."])
        XCTAssertEqual(haptik, [.error, .success])
    }

    /// Waehrend die Rueckfrage offen steht, veroeffentlicht jemand anderes: Bestaetigt war nur, Fassung 2 zu ersetzen.
    func testNeueFassungErsetztNurDieBestaetigte() async {
        let a = attrappe()
        await neueFassung(a)
        XCTAssertTrue(buehne.tippe("Veröffentlichen"))
        await buehne.atme(0.8)
        XCTAssertTrue(buehne.enthaelt("Sie ersetzt sofort Fassung 2."), "\(buehne.texte())")
        a.setze("rechtstexte_uebersicht", json: Self.rechtstexte(neuerTitel: "Satzung 2028"))
        XCTAssertTrue(buehne.tippeImDialog("Veröffentlichen"))
        await bisZumGrund()
        XCTAssertEqual(a.aufrufe("rechtstext_anlegen").count, 0)
        XCTAssertTrue(buehne.enthaelt("Inzwischen gilt Fassung 3."), "\(buehne.texte())")
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Satzung 2027"), "Die Eingabe bleibt.")
        haengeAn(buehne.bild(), name: "haken-fassung-neuer")
        a.setze("rechtstext_anlegen", json: Self.kennung)
        await veroeffentliche("Sie ersetzt sofort Fassung 3.")
        await bisGesendet("rechtstext_anlegen", a)
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Veröffentlichen"), "\(buehne.texte())")
        XCTAssertEqual(haptik, [.error, .success])
    }

    /// Steht nicht fest, was gilt, geht nichts hinaus: kein Netz, eine Seite von davor, oder der Text fehlt in der Antwort.
    func testNeueFassungOhneAuskunft() async {
        let a = attrappe()
        await neueFassung(a)
        for antwort in [Attrappe.Antwort.netzfehler(.timedOut), .json("<html>Wartung</html>"), .json("[]")] {
            a.setze("rechtstexte_uebersicht", antwort)
            await veroeffentliche("Sie ersetzt sofort Fassung 2.")
            await bisZumGrund()
            XCTAssertEqual(a.aufrufe("rechtstext_anlegen").count, 0)
            XCTAssertTrue(buehne.knoten().map(\.wert).contains("Satzung 2027"), "Die Eingabe bleibt.")
        }
        XCTAssertEqual(haptik, [.error, .error, .error])
        a.setze("rechtstexte_uebersicht", json: Self.rechtstexte())
        a.setze("rechtstext_anlegen", json: Self.kennung)
        await veroeffentliche("Sie ersetzt sofort Fassung 2.")
        await bisGesendet("rechtstext_anlegen", a)
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Veröffentlichen"), "\(buehne.texte())")
    }

    /// Beim Oeffnen gab es noch keinen Text, inzwischen gilt einer. Fehlt er in den Antworten danach, auch zweimal, gilt er weiter.
    func testNeueFassungErsterTextVerschwindetNicht() async {
        let a = attrappe()
        a.setze("rechtstexte_uebersicht", json: "[]")
        await neueFassung(a)
        await buehne.tippeText("Neu", feld: "Text")
        await buehne.atme(0.3)
        a.setze("rechtstexte_uebersicht", json: Self.rechtstexte())
        a.setze("rechtstext_anlegen", json: Self.kennung)
        await veroeffentliche(MitgliederLogik.neueFassungFrage(aktiveFassung: nil))
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt("Inzwischen gilt Fassung 2."), "\(buehne.texte())")
        a.setze("rechtstexte_uebersicht", json: "[]")
        for _ in 1...2 {
            await veroeffentliche("Sie ersetzt sofort Fassung 2.")
            await bisZumGrund()
            XCTAssertEqual(a.aufrufe("rechtstext_anlegen").count, 0)
        }
    }

    /// Nur die Antwort ging verloren: Das Nachladen zeigt den Entwurf, also ist es gelungen.
    func testTextGespeichertOhneAntwort() async {
        let a = attrappe()
        await oeffne(a, .rechtstexte, "Text bearbeiten", "Speichern")
        await buehne.tippeText(" 2027", feld: "Titel")
        await buehne.atme(0.3)
        a.setze("rechtstext_aendern") { [unowned a, neu = Self.rechtstexte(geaenderterTitel: "Satzung 2027")] _ in
            a.setze("rechtstexte_uebersicht", json: neu)
            return .fehler("503", "", status: 503)
        }
        XCTAssertTrue(buehne.tippe("Speichern"))
        await bisGesendet("rechtstext_aendern", a)
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Speichern"), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("Satzung 2027"))
        XCTAssertEqual(angesagt, ["Text gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    private static let text = "## § 1 Name\n\nDer Verein heißt **TC Muckensturm**.\n\n- eins\n- zwei"

    private static func rechtstexte(neuerTitel: String? = nil, geaenderterTitel: String = "Satzung") -> String {
        func zeile(_ id: String, _ fassung: Int, _ titel: String, aktiv: Bool) -> [String: Any] {
            ["id": id, "code": "satzung", "fassung": fassung, "titel": titel, "gilt_fuer": "mitglieder", "aktiv": aktiv, "aenderbar": aktiv,
             "gueltig_ab": "2026-10-01", "angelegt_am": "2026-10-01T00:00:00+00:00", "text_md": text, "zustimmungen": 0]
        }
        let zeilen = [zeile("r2", geaenderterTitel == "Satzung" ? 2 : 3, geaenderterTitel, aktiv: neuerTitel == nil)] + (neuerTitel.map { [zeile("r3", 3, $0, aktiv: true)] } ?? [])
        return String(decoding: (try? JSONSerialization.data(withJSONObject: zeilen)) ?? Data(), as: UTF8.self)
    }
}
