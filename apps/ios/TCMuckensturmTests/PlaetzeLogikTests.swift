import XCTest
@testable import TCMuckensturm

/// Texte und Entscheidungen des Tabs Plaetze (PlaetzeLogik, Verwalten) - wie plaetze/index.tsx und BuchungsFenster.tsx.
final class PlaetzeLogikTests: XCTestCase {
    private func belegung(_ felder: [String: Any?]) throws -> TagesBelegung {
        var json: [String: Any?] = [
            "belegung_id": "b1", "platz_id": "c1",
            "beginn": "2026-10-29T16:00:00Z", "ende": "2026-10-29T17:00:00Z", "sorte": "buchung",
        ]
        json.merge(felder) { _, neu in neu }
        let daten = try JSONSerialization.data(withJSONObject: json.mapValues { $0 ?? NSNull() })
        return try JSONDecoder().decode(TagesBelegung.self, from: daten)
    }

    /// Donnerstag, 29.10.2026, 15:00 Berlin (Winterzeit)
    private let jetzt = Zeit.datum("2026-10-29T14:00:00Z")!

    // MARK: - Tage

    func testTage() {
        XCTAssertEqual(PlaetzeLogik.tage(heute: "2026-10-29", vorlauf: 3), ["2026-10-29", "2026-10-30", "2026-10-31", "2026-11-01"])
        XCTAssertEqual(PlaetzeLogik.tage(heute: "2026-12-31", vorlauf: 1), ["2026-12-31", "2027-01-01"])
        // Ueber die Zeitumstellung hinweg bleibt es ein Kalendertag.
        XCTAssertEqual(PlaetzeLogik.verschiebe("2026-10-24", um: 1), "2026-10-25")
        XCTAssertEqual(PlaetzeLogik.verschiebe("2026-03-29", um: -1), "2026-03-28")
    }

    func testTageszeile() {
        XCTAssertEqual(PlaetzeLogik.kopfzeile(plaetze: 8, oeffnung: 480, schluss: 1260), "8 Plätze · 08 bis 21 Uhr")
        XCTAssertEqual(PlaetzeLogik.kopfzeile(plaetze: 1, oeffnung: 450, schluss: 1260), "1 Platz · 07:30 bis 21 Uhr")
        XCTAssertNil(PlaetzeLogik.kopfzeile(plaetze: 0, oeffnung: 480, schluss: 1260))
        XCTAssertEqual(PlaetzeLogik.tageszeile("2026-10-29", heute: "2026-10-29"), "Heute, 29.10.")
        XCTAssertEqual(PlaetzeLogik.tageszeile("2026-10-30", heute: "2026-10-29"), "Morgen, 30.10.")
        XCTAssertEqual(PlaetzeLogik.tageszeile("2026-10-31", heute: "2026-10-29"), "Sa., 31.10.")
        XCTAssertEqual(PlaetzeLogik.lesbar("2026-11-05"), "Donnerstag, 05. November")
        XCTAssertEqual(PlaetzeLogik.tagText("2026-09-28"), "Montag, 28.09.")
        XCTAssertEqual(PlaetzeLogik.kachel("2026-09-28").wochentag, "MO")
        XCTAssertEqual(PlaetzeLogik.kachel("2026-09-28").tag, 28)
        XCTAssertEqual(PlaetzeLogik.kachel("2026-09-28", heute: "2026-09-28").wochentag, "HEUTE")
    }

    // MARK: - Kontingent und Plan

    func testKontingent() {
        XCTAssertNil(PlaetzeLogik.kontingentText(Kontingent(belegt: 3, erlaubt: 0)))
        XCTAssertFalse(PlaetzeLogik.kontingentAus(Kontingent(belegt: 3, erlaubt: 0)))
        XCTAssertTrue(PlaetzeLogik.kontingentAus(Kontingent(belegt: 2, erlaubt: 2)))
        XCTAssertEqual(
            PlaetzeLogik.kontingentText(Kontingent(belegt: 1, erlaubt: 2)),
            "Kontingent: 1 von 2 offenen Buchungen. Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit."
        )
    }

    func testOeffnebar() throws {
        let sperre = try belegung(["sorte": "sperrung"])
        XCTAssertFalse(PlaetzeLogik.oeffnebar(sperre, darfPlaetze: false))
        XCTAssertTrue(PlaetzeLogik.oeffnebar(sperre, darfPlaetze: true))
        XCTAssertTrue(PlaetzeLogik.oeffnebar(try belegung([:]), darfPlaetze: false))
        // Ein Training ist eine Serie, keine Sperrung: ansehen darf jeder.
        XCTAssertTrue(PlaetzeLogik.oeffnebar(try belegung(["sorte": "sperrung", "serie_id": "s"]), darfPlaetze: false))
    }

    func testEingetragenIstEigen() throws {
        // Mitspieler gesucht, man hat sich eingetragen: im Plan "Du", nicht fremd.
        let voll = try belegung(["sucht_mitspieler": true, "frei": 0, "bin_dabei": true, "ist_eigene": false])
        XCTAssertEqual(Startseite.occupancyKind(voll), .eigen)
        XCTAssertEqual(Platzplan.occupancyLabel(voll).title, "Du")
        let offen = try belegung(["sucht_mitspieler": true, "frei": 1, "bin_dabei": true, "ist_eigene": false])
        XCTAssertEqual(Startseite.occupancyKind(offen), .eigen)
        XCTAssertEqual(Startseite.occupancyKind(try belegung(["bin_dabei": false])), .belegt)
    }

    func testVorbeiBis() {
        // 08:00 bis 21:00, jetzt 14:10
        func bis(_ tag: String, _ jetztMin: Int = 850) -> Int {
            PlaetzeLogik.vorbeiBis(tag: tag, heute: "2026-10-29", jetztMin: jetztMin, oeffnung: 480, schluss: 1260)
        }
        XCTAssertEqual(bis("2026-10-28"), 1260)
        XCTAssertEqual(bis("2026-10-29"), 850)
        XCTAssertEqual(bis("2026-10-30"), 480)
        // Vor der Oeffnung nichts, nach Schluss alles
        XCTAssertEqual(bis("2026-10-29", 400), 480)
        XCTAssertEqual(bis("2026-10-29", 1300), 1260)
    }

    func testStartzeitenUndStunde() throws {
        // 17:30-18:30 belegt: um 16 Uhr gehen beide Haelften, um 17 Uhr keine, um 18 Uhr nur 18:30.
        let b = try belegung(["beginn": "2026-10-29T16:30:00Z", "ende": "2026-10-29T17:30:00Z"])
        XCTAssertEqual(
            PlaetzeLogik.startzeiten(tag: "2026-10-29", courtId: "c1", stunde: 960, anzeige: 60, raster: 30, dauer: 60,
                                     schluss: 1260, belegung: [b], vorlauf: 7, jetzt: jetzt),
            [960, 990]
        )
        XCTAssertEqual(
            PlaetzeLogik.startzeiten(tag: "2026-10-29", courtId: "c1", stunde: 1020, anzeige: 60, raster: 30, dauer: 60,
                                     schluss: 1260, belegung: [b], vorlauf: 7, jetzt: jetzt),
            []
        )
        XCTAssertEqual(
            PlaetzeLogik.startzeiten(tag: "2026-10-29", courtId: "c1", stunde: 1080, anzeige: 60, raster: 30, dauer: 60,
                                     schluss: 1260, belegung: [b], vorlauf: 7, jetzt: jetzt),
            [1110]
        )
        XCTAssertEqual(PlaetzeLogik.stunde(von: 1050, oeffnung: 480, anzeige: 60), 1020)
        XCTAssertEqual(PlaetzeLogik.stunde(von: 1020, oeffnung: 480, anzeige: 60), 1020)
    }

    func testPlatzNummer() {
        XCTAssertEqual(PlaetzeLogik.platzNummer(name: "Platz 3", kurz: "P3"), "3")
        XCTAssertEqual(PlaetzeLogik.platzNummer(name: "Center Court", kurz: "CC"), "CC")
    }

    func testDrossel() {
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(PlaetzeLogik.drosselWartezeit(jetzt: t0, letzte: nil), 0)
        XCTAssertEqual(PlaetzeLogik.drosselWartezeit(jetzt: t0.addingTimeInterval(0.3), letzte: t0), 0.7, accuracy: 0.001)
        XCTAssertEqual(PlaetzeLogik.drosselWartezeit(jetzt: t0.addingTimeInterval(1.5), letzte: t0), 0)
    }

    func testFreiText() {
        XCTAssertEqual(PlaetzeLogik.freiText(0), "voll")
        XCTAssertEqual(PlaetzeLogik.freiText(2), "2 frei")
        XCTAssertEqual(PlaetzeLogik.freiLabel(1), "1 Platz frei")
        XCTAssertEqual(PlaetzeLogik.freiLabel(3), "3 Plätze frei")
    }

    // MARK: - Buchungsblatt

    private let einzel = BookingTypeInfo(code: "einzel", name: "Einzel", durationMinutes: 60, minPlayers: 2, maxPlayers: 2, requiresPartner: true)
    private let doppel = BookingTypeInfo(code: "doppel", name: "Doppel", durationMinutes: 90, minPlayers: 3, maxPlayers: 4, requiresPartner: true)

    func testBuchenHinweis() {
        XCTAssertEqual(
            PlaetzeLogik.buchenHinweis(art: einzel, mitglieder: 0, gaeste: 0, sucht: false),
            "Noch 1 Mitspieler wählen – oder „Mitspieler gesucht“ einschalten."
        )
        XCTAssertNil(PlaetzeLogik.buchenHinweis(art: einzel, mitglieder: 0, gaeste: 0, sucht: true))
        XCTAssertNil(PlaetzeLogik.buchenHinweis(art: einzel, mitglieder: 1, gaeste: 0, sucht: false))
        XCTAssertEqual(
            PlaetzeLogik.buchenHinweis(art: doppel, mitglieder: 1, gaeste: 0, sucht: false),
            "Noch 1 Mitspieler wählen – oder „Mitspieler gesucht“ einschalten."
        )
        XCTAssertNil(PlaetzeLogik.buchenHinweis(art: doppel, mitglieder: 1, gaeste: 1, sucht: false))
        XCTAssertNil(PlaetzeLogik.buchenHinweis(art: nil, mitglieder: 0, gaeste: 0, sucht: false))
    }

    func testKuerze() {
        let k = PlaetzeLogik.kuerze(mitglieder: ["a", "b"], gaeste: ["Gast"], maxPlayers: 2)
        XCTAssertEqual(k.mitglieder, ["a"])
        XCTAssertEqual(k.gaeste, [])
        let d = PlaetzeLogik.kuerze(mitglieder: ["a"], gaeste: ["Gast", "Gast", "Gast"], maxPlayers: 4)
        XCTAssertEqual(d.gaeste.count, 2)
    }

    func testTreffer() {
        let verzeichnis = [
            Mitglied(id: "1", vorname: "Eva", nachname: "Muster"),
            Mitglied(id: "2", vorname: "Max", nachname: "Mustermann"),
            Mitglied(id: "3", vorname: "Jonas", nachname: "Berg"),
        ]
        XCTAssertEqual(PlaetzeLogik.treffer("must", in: verzeichnis, ohne: []).map(\.id), ["1", "2"])
        XCTAssertEqual(PlaetzeLogik.treffer("Muster Eva", in: verzeichnis, ohne: []).map(\.id), ["1"])
        XCTAssertEqual(PlaetzeLogik.treffer("must", in: verzeichnis, ohne: ["1"]).map(\.id), ["2"])
        XCTAssertEqual(PlaetzeLogik.treffer("  ", in: verzeichnis, ohne: []), [])
    }

    func testInitialenUndGast() {
        XCTAssertEqual(PlaetzeLogik.initialen("eva", "Muster"), "EM")
        XCTAssertEqual(PlaetzeLogik.initialen(nil, nil), "?")
        XCTAssertEqual(PlaetzeLogik.initialen(name: "Eva Maria Muster"), "EM")
        XCTAssertEqual(PlaetzeLogik.gastText(gebuehrCents: 0), "Gast")
        XCTAssertEqual(PlaetzeLogik.gastText(gebuehrCents: 500), "Gast · 5,00\u{00A0}€")
    }

    func testSperrTexte() {
        XCTAssertEqual(PlaetzeLogik.kollisionen(aus: "3 Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen."), 3)
        XCTAssertNil(PlaetzeLogik.kollisionen(aus: "Dafür fehlt dir die Berechtigung."))
        XCTAssertEqual(PlaetzeLogik.verdraengenText(1), "1 Buchung verdrängen")
        XCTAssertEqual(PlaetzeLogik.verdraengenText(2), "2 Buchungen verdrängen")
        XCTAssertEqual(PlaetzeLogik.sperreGeaendert(verdraengt: 0), "Sperrung geändert.")
        XCTAssertEqual(PlaetzeLogik.sperreGeaendert(verdraengt: 1), "Sperrung geändert, 1 Buchung verdrängt.")
    }

    // MARK: - Verwalten

    func testEigeneBuchungVorBeginn() throws {
        let b = try belegung(["ist_eigene": true, "art_name": "Einzel", "sucht_mitspieler": true, "frei": 1])
        let v = Verwalten(b, darfPlaetze: false, jetzt: jetzt)
        XCTAssertTrue(v.darfVerwalten)
        XCTAssertFalse(v.kannMitspielen)
        XCTAssertFalse(v.kannUmsetzen)
        XCTAssertFalse(v.grundNoetig)
        XCTAssertEqual(v.untertitel, "Einzel · gebucht von dir")
        XCTAssertEqual(v.stornoText(bestaetigen: false), "Buchung stornieren")
        XCTAssertEqual(v.stornoText(bestaetigen: true), "Wirklich stornieren")
        XCTAssertEqual(Verwalten.suchtText(b), "Hier wird noch ein Mitspieler gesucht.")
    }

    func testFremdeBuchungMitspielen() throws {
        let b = try belegung(["bucher_name": "Eva Muster", "art_name": "Doppel", "sucht_mitspieler": true, "frei": 2])
        let v = Verwalten(b, darfPlaetze: false, jetzt: jetzt)
        XCTAssertFalse(v.darfVerwalten)
        XCTAssertTrue(v.kannMitspielen)
        XCTAssertEqual(v.untertitel, "Doppel · gebucht von Eva Muster")
        XCTAssertEqual(Verwalten.suchtText(b), "Hier werden noch 2 Mitspieler gesucht.")
        // Schon eingetragen: nicht noch einmal mitspielen.
        XCTAssertFalse(Verwalten(try belegung(["sucht_mitspieler": true, "frei": 1, "bin_dabei": true]), darfPlaetze: false, jetzt: jetzt).kannMitspielen)
    }

    func testPlatzrechte() throws {
        let fremd = try belegung(["bucher_name": "Eva Muster", "art_name": "Einzel"])
        let v = Verwalten(fremd, darfPlaetze: true, jetzt: jetzt)
        XCTAssertTrue(v.darfVerwalten)
        XCTAssertTrue(v.kannUmsetzen)
        XCTAssertTrue(v.grundNoetig)

        let sperre = try belegung(["sorte": "sperrung", "art_name": "Platzpflege", "titel": "Regen"])
        let s = Verwalten(sperre, darfPlaetze: true, jetzt: jetzt)
        XCTAssertTrue(s.nurStorno)
        XCTAssertTrue(s.kannSperreAendern)
        XCTAssertFalse(s.kannUmsetzen)
        XCTAssertFalse(s.grundNoetig)
        XCTAssertFalse(s.grundFeld)
        XCTAssertEqual(s.untertitel, "Gesperrt · Platzpflege")
        XCTAssertEqual(s.stornoText(bestaetigen: false), "Sperrung aufheben")

        let training = try belegung(["sorte": "sperrung", "serie_id": "s1", "titel": "Training", "art_name": "Training"])
        let t = Verwalten(training, darfPlaetze: true, jetzt: jetzt)
        XCTAssertTrue(t.serientermin)
        XCTAssertFalse(t.kannSperreAendern)
        XCTAssertTrue(t.grundFeld)
        XCTAssertEqual(t.untertitel, "Training · Serientermin")
        XCTAssertEqual(t.stornoText(bestaetigen: false), "Fällt diese Woche aus")
        XCTAssertEqual(t.stornoText(bestaetigen: true), "Termin wirklich absagen")
    }

    func testNachBeginn() throws {
        // Laeuft seit 14:30 Berlin: der Bucher darf nichts mehr, Platzrechte schon.
        let b = try belegung(["ist_eigene": true, "beginn": "2026-10-29T13:30:00Z", "ende": "2026-10-29T14:30:00Z"])
        XCTAssertFalse(Verwalten(b, darfPlaetze: false, jetzt: jetzt).darfVerwalten)
        XCTAssertTrue(Verwalten(b, darfPlaetze: false, jetzt: jetzt).laeuftSchon)
        XCTAssertTrue(Verwalten(b, darfPlaetze: true, jetzt: jetzt).darfVerwalten)
        XCTAssertTrue(Verwalten(b, darfPlaetze: true, jetzt: jetzt).kannUmsetzen)
    }

    func testSperrZeit() throws {
        let b = try belegung(["beginn": "2026-10-29T21:00:00Z", "ende": "2026-10-30T01:00:00Z"])
        let z = Platzplan.sperrZeit(b)
        XCTAssertEqual(z.von, 22 * 60)
        XCTAssertEqual(z.bis, 24 * 60)
    }

    // MARK: - Decoding

    func testKontingentUndMitglied() throws {
        let k = try JSONDecoder().decode([Kontingent].self, from: Data(#"[{"belegt":1,"erlaubt":2}]"#.utf8))
        XCTAssertEqual(k.first, Kontingent(belegt: 1, erlaubt: 2))
        let leer = try JSONDecoder().decode(Kontingent.self, from: Data(#"{"belegt":null,"erlaubt":null}"#.utf8))
        XCTAssertEqual(leer, .leer)
        let m = try JSONDecoder().decode([Mitglied].self, from: Data(#"[{"id":"x","vorname":"Eva","nachname":"Muster"}]"#.utf8))
        XCTAssertEqual(m.first?.name, "Eva Muster")
    }

    // MARK: - Buchen für (Entscheidung 13.12.2026)

    func testBuchenFuerTexte() {
        XCTAssertEqual(PlaetzeLogik.buchenKnopf("Platz 2", sucht: false, frei: 1, fuer: "Kai"), "Platz 2 für Kai buchen")
        XCTAssertEqual(PlaetzeLogik.buchenKnopf("Platz 2", sucht: true, frei: 1, fuer: "Kai"), "Platz 2 für Kai buchen · 1 gesucht")
        XCTAssertEqual(PlaetzeLogik.buchenKnopf("Platz 2", sucht: false, frei: 1), "Platz 2 buchen")
        XCTAssertEqual(PlaetzeLogik.kontingentVonText("Ich"), "Dein Kontingent ist ausgeschöpft.")
        XCTAssertEqual(PlaetzeLogik.kontingentVonText("Kai"), "Das Kontingent von Kai ist ausgeschöpft.")
        XCTAssertEqual(PlaetzeLogik.kontingentAusText(von: nil), PlaetzeLogik.kontingentAusText)
        XCTAssertEqual(
            PlaetzeLogik.kontingentText(Kontingent(belegt: 1, erlaubt: 3), von: "Kai"),
            "Kontingent von Kai: 1 von 3 offenen Buchungen. Buchungen, bei denen Kai als Mitspieler eingetragen ist, zählen mit."
        )
    }

    /// Der Plan eines Elternteils: Kais Buchung als eigene mit seinem Namen, ein Spiel mit Kai als "dabei".
    func testKreisPlan() {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "Beispiel", mitglied: true, art: "vertretung")
        let ich = testIch(weitere: [kai])
        func b(_ id: String, bucher: String, spieler: [String]) -> TagesBelegung {
            var t = TagesBelegung(belegungId: id, platzId: "p", beginn: "2026-12-15T10:00:00+00:00", ende: "2026-12-15T11:00:00+00:00")
            t.sorte = "buchung"
            t.bucherId = bucher
            t.spielerIds = spieler
            return t
        }
        let plan = [b("bucht", bucher: "kai", spieler: []), b("spielt", bucher: "x", spieler: ["kai"]), b("selbst", bucher: "ich", spieler: ["kai"]), b("fremd", bucher: "x", spieler: [])]
        let r = PlaetzeModell.kreisPlan(ich, plan)
        XCTAssertEqual(r.plan.map(\.istEigene), [true, false, true, false])
        XCTAssertEqual(r.plan.map(\.binDabei), [false, true, false, false])
        XCTAssertEqual(r.fuer.mapValues(\.vorname), ["bucht": "Kai", "spielt": "Kai"])
    }

    // MARK: - Namen verborgen (TCM-120)

    /// Eine fremde Buchung, wie tagesplan sie ohne Namen liefert.
    private func ohneNamen(_ felder: [String: Any?] = [:]) throws -> TagesBelegung {
        try belegung([
            "art_name": "Einzel", "bucher_id": nil, "bucher_name": nil, "spieler": [String](), "spieler_ids": [String](),
            "gaeste": [String](), "ist_eigene": false, "bin_dabei": false, "sucht_mitspieler": false, "frei": 0,
        ].merging(felder) { _, neu in neu })
    }

    func testVerwaltenOhneNamen() throws {
        let b = try ohneNamen()
        XCTAssertTrue(Platzplan.namenVerborgen(b))
        XCTAssertTrue(PlaetzeLogik.oeffnebar(b, darfPlaetze: false))
        let v = Verwalten(b, darfPlaetze: false, jetzt: jetzt)
        XCTAssertEqual(v.untertitel, "Gebucht · Einzel")
        XCTAssertTrue(v.namenVerborgen)
        XCTAssertFalse(v.darfVerwalten)
        XCTAssertFalse(v.kannMitspielen)
        XCTAssertFalse(v.kannUmsetzen)
        XCTAssertFalse(Verwalten(try ohneNamen(["ist_eigene": true]), darfPlaetze: false, jetzt: jetzt).namenVerborgen)
        XCTAssertEqual(Verwalten(try ohneNamen(["art_name": nil]), darfPlaetze: false, jetzt: jetzt).untertitel, "Gebucht")
        // Mit Namen bleibt die Zeile, wie sie war.
        XCTAssertEqual(
            Verwalten(try ohneNamen(["bucher_id": "x", "bucher_name": "Eva Muster"]), darfPlaetze: false, jetzt: jetzt).untertitel,
            "Einzel · gebucht von Eva Muster"
        )
    }

    /// Ist die Suche voll, sind die Namen wieder verborgen: im Plan "Gebucht", kein Mitspielen.
    func testVolleSucheOhneNamen() throws {
        let b = try ohneNamen(["sucht_mitspieler": true, "frei": 0])
        XCTAssertEqual(Platzplan.occupancyLabel(b).title, "Gebucht")
        XCTAssertFalse(Verwalten(b, darfPlaetze: false, jetzt: jetzt).kannMitspielen)
    }

    /// Ohne Bucher und Mitspieler gehoert eine Buchung niemandem aus dem Kreis, auch wenn die eigene Person fehlt.
    func testKreisPlanOhneNamen() throws {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "Beispiel", mitglied: true, art: "vertretung")
        var ohnePerson = testIch(weitere: [kai])
        ohnePerson.person = nil
        for ich in [testIch(weitere: [kai]), ohnePerson] {
            let r = PlaetzeModell.kreisPlan(ich, [try ohneNamen()])
            XCTAssertEqual(r.plan.map(\.istEigene), [false])
            XCTAssertEqual(r.plan.map(\.binDabei), [false])
            XCTAssertEqual(r.fuer, [:])
        }
    }
}
