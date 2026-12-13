import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Decoding der Home-Modelle mit Beispiel-JSON, wie PostgREST es liefert
 * (Zeitpunkte mit "+00:00", numeric als Zahl oder Text, fehlende und
 * null-Spalten), und die Uebersetzung der Fehler.
 */
final class StartdatenTests: XCTestCase {
    private func lies<T: Decodable>(_ json: String, als _: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testMeineBuchung() throws {
        let b: [MeineBuchung] = try lies("""
        [{"belegung_id":"b1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
          "platz_name":"Platz 1","sorte":"buchung","art_schluessel":"einzel","art_name":"Einzel","titel":null,
          "bucher_name":"Max Muster","bin_bucher":true,"spieler":["Max Muster",null,"Erika"]},
         {"belegung_id":"b2","beginn":"2026-10-30T15:00:00+00:00","ende":"2026-10-30T16:00:00+00:00"}]
        """)
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b[0].platzName, "Platz 1")
        XCTAssertEqual(HomeLogik.mitText(b[0]), "mit Erika")
        XCTAssertNil(b[1].spieler)
        XCTAssertNil(b[1].binBucher)
        XCTAssertEqual(Zeit.minutesOf(b[0].beginn), 16 * 60)
    }

    func testOffenesSpielUndBelegung() throws {
        let o: [OffenesSpiel] = try lies("""
        [{"belegung_id":"o1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:30:00+00:00",
          "platz_name":"Platz 2","art_name":"Doppel","bucher_name":"Erika","frei":2,"bin_dabei":false,"spieler":["Erika"]}]
        """)
        // 29.10.2026 16:00 in Berlin, einen Tag vorher gefragt
        XCTAssertEqual(HomeLogik.offenesSpielWann(o[0], jetzt: Zeit.datum("2026-10-28T10:00:00Z")!), "Morgen, 16:00")
        XCTAssertEqual(HomeLogik.offenesSpielZeile(o[0], eigenes: true), "Platz 2 · dein Spiel")
        XCTAssertEqual(HomeLogik.offenesSpielZeile(o[0]), "Platz 2 · Erika")

        let t: [TagesBelegung] = try lies("""
        [{"belegung_id":"t1","platz_id":"c1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
          "sorte":"sperrung","serie_id":"s1","ist_eigene":false,"sucht_mitspieler":false,"frei":0,
          "spieler":[],"spieler_ids":[],"gaeste":null}]
        """)
        XCTAssertEqual(Startseite.occupancyKind(t[0]), .serie)
    }

    func testEinstellungenArtenPlaetze() throws {
        let e: [Buchungsregeln] = try lies("""
        [{"oeffnung":"08:00:00","schluss":"21:00:00","raster_minuten":30,"vorlauf_tage":7,
          "max_offen":2,"anzeige_minuten":15,"gastgebuehr_cent":500}]
        """)
        XCTAssertEqual(Zeit.timeToMinutes(e[0].oeffnung ?? ""), 480)
        // belegungsarten_aktiv
        let a: [Buchungsart] = try lies("""
        [{"schluessel":"einzel","name":"Einzel","dauer_minuten":60,"mitspieler_pflicht":false,"min_spieler":2,
          "max_spieler":2,"position":1},{"schluessel":"neu"}]
        """)
        XCTAssertEqual(a.first?.dauerMinuten, 60)
        XCTAssertEqual(a.first?.position, 1)
        XCTAssertNil(a[1].dauerMinuten)
        // plaetze_aktiv
        let p: [AktiverPlatz] = try lies(#"[{"id":"c1","name":"Platz 1","kurzname":"P1","position":1},{"id":"c2"}]"#)
        XCTAssertEqual(p.first?.kurzname, "P1")
        XCTAssertEqual(p.first?.position, 1)
        XCTAssertNil(p[1].name)
    }

    func testBenachrichtigungGetraenkDienstName() throws {
        let n: [Benachrichtigung] = try lies("""
        [{"id":"n1","art":"buchung_storniert","gruppe":"buchung","titel":"Storniert","text":"Platz 1","angelegt_am":"2026-10-29T10:00:00.123456+00:00",
          "gelesen_am":null,"veranstaltung_id":null}]
        """)
        XCTAssertNil(n[0].gelesenAm)
        XCTAssertNotNil(Zeit.datum(n[0].angelegtAm))

        let g: [EigenesGetraenk] = try lies("""
        [{"id":"g1","getraenk_name":"Wasser","menge":2,"einzelpreis_cent":150,"summe_cent":300,
          "angelegt_am":"2026-10-28T18:00:00+00:00","storniert_am":null,"quelle":"app"},
         {"id":"g2","summe_cent":250,"storniert_am":"2026-10-28T18:05:00+00:00"}]
        """)
        XCTAssertEqual(Startseite.sumOpenDrinks(g), 300)

        let zahl: [Arbeitsdienst] = try lies(#"[{"jahr":2026,"soll":10,"ist":"2.5","fehlend":7.5}]"#)
        XCTAssertEqual(zahl.first?.ist, 2.5)
        XCTAssertEqual(zahl.first?.soll, 10)

    }

    func testIch() {
        let ich = IchLogik.ichLesen(Leser.parse("""
        {"person":{"id":"m1","vorname":"Max","nachname":null},"rollen":["vorstand"],"volle_rechte":true,
         "theke":false,"zugang":true,"grund":null,"onboarding_offen":false,"mitglied":true,"personen":[]}
        """))
        XCTAssertEqual(ich.person?.vorname, "Max")
        XCTAssertEqual(ich.person?.nachname, "")
        XCTAssertEqual(ich.rollen, ["vorstand"])
        XCTAssertTrue(ich.platzRechte)

        // Theke: ohne Person
        let theke = IchLogik.ichLesen(Leser.parse(#"{"person":null,"rollen":[],"theke":true,"zugang":true}"#))
        XCTAssertNil(theke.person)
        XCTAssertTrue(theke.theke)
        // Neue oder fehlende Spalten brechen nichts
        let knapp = IchLogik.ichLesen(Leser.parse(#"{"person":{"id":"m2","vorname":"Erika"},"neu":1}"#))
        XCTAssertEqual(knapp.person?.vorname, "Erika")
    }

    func testVeranstaltungMitNull() throws {
        let e: [MitgliedEvent] = try lies("""
        [{"id":"e1","art":"fest","stand":"veroeffentlicht","titel":"Saisonabschluss","beschreibung":null,"ort":"Clubhaus",
          "beginn":"2026-11-06T18:00:00+00:00","ende":null,"mit_anmeldung":true,"anmeldeschluss":null,
          "plaetze":null,"begleitpersonen_erlaubt":true,"gebuehr_cent":null,"stunden":null,"personen":3,"warteliste":0,
          "mein_stand":null,"meine_begleitpersonen":null,"meine_bemerkung":null}]
        """)
        XCTAssertNil(e[0].ende)
        XCTAssertNil(e[0].stunden)
        XCTAssertEqual(Veranstaltungen.eventKartenZeit(e[0]), "Fr 19 Uhr · Clubhaus")
    }

    func testFehlerGehenDurchTranslateDbError() {
        let rpc = PostgrestError(code: "P0001", message: "Dieser Platz ist zu der Zeit bereits belegt.")
        XCTAssertEqual(Meldung.aus(rpc).text, "Dieser Platz ist zu der Zeit bereits belegt.")
        let constraint = PostgrestError(code: "23505", message: "duplicate key value violates unique constraint \"personen_email_key\"")
        XCTAssertEqual(Meldung.aus(constraint).text, "Diese E-Mail-Adresse ist schon vergeben.")
        XCTAssertEqual(Meldung.aus(URLError(.notConnectedToInternet)).text, DbFehler.verbindungsfehlerText)
        let decodierfehler = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "The data is broken."))
        XCTAssertEqual(Meldung.aus(decodierfehler).text, DbFehler.allgemeinerFehlerText)
    }
}
