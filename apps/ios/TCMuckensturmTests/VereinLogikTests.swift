import XCTest
@testable import TCMuckensturm

/**
 * Verein: Decoding der Modelle mit Beispiel-JSON, die Texte der Bildschirme
 * (VereinLogik, wortgleich mit dem Web) und
 * der Korb im VereinZustand mit seiner Erinnerung.
 */
final class VereinLogikTests: XCTestCase {
    private func lies<T: Decodable>(_ json: String, als _: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private let fest = """
    {"id":"fest","art":"fest","titel":"Saisonabschlussfest","beschreibung":null,"ort":"Clubhaus",
     "stand":"veroeffentlicht","beginn":"2026-11-06T18:00:00+00:00","ende":"2026-11-06T22:30:00+00:00",
     "mit_anmeldung":true,"anmeldeschluss":"2026-10-30T22:59:00+00:00","plaetze":80,
     "begleitpersonen_erlaubt":true,"gebuehr_cent":1800,"stunden":null,"personen":62,"warteliste":0,
     "mein_stand":"angemeldet","meine_begleitpersonen":1,"meine_bemerkung":"vegetarisch",
     "meine_gebuehr_cent":3600,"meine_forderung_stand":"offen"}
    """

    private func event(_ aenderung: [String: Any] = [:]) throws -> MitgliedEvent {
        var objekt = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fest.utf8)) as? [String: Any])
        for (k, v) in aenderung { objekt[k] = v }
        return try JSONDecoder().decode(MitgliedEvent.self, from: JSONSerialization.data(withJSONObject: objekt))
    }

    private let vorher = Zeit.datum("2026-10-20T10:00:00Z")!
    private let nachSchluss = Zeit.datum("2026-11-02T10:00:00Z")!
    private let danach = Zeit.datum("2026-11-08T10:00:00Z")!

    // MARK: - Decoding

    func testEventMitEigenerForderung() throws {
        let e = try event()
        XCTAssertEqual(e.meineGebuehrCent, 3600)
        XCTAssertEqual(e.meineForderungStand, "offen")
        XCTAssertEqual(e.meineBegleitpersonen, 1)
    }

    func testEventOhneForderungsspalten() throws {
        // Aeltere Server liefern die Spalten nicht; die App bleibt trotzdem lesbar.
        let e: MitgliedEvent = try lies(#"{"id":"x","beginn":"2026-11-06T18:00:00Z","stunden":"2.5"}"#)
        XCTAssertNil(e.meineGebuehrCent)
        XCTAssertEqual(e.stunden, 2.5)
    }

    func testGetraenkekarte() throws {
        let karte: [Getraenk] = try lies("""
        [{"id":"a","name":"Bier","kategorie":"getraenk","beschreibung":"0,5 l","preis_cent":250,"position":1},
         {"id":"b","name":"Wasser","kategorie":null,"beschreibung":null,"preis_cent":null,"position":null}]
        """)
        XCTAssertEqual(karte.map(\.name), ["Bier", "Wasser"])
        XCTAssertEqual(VereinLogik.artikelZeile(karte[0]), "2,50\u{00A0}€ · 0,5 l")
        XCTAssertEqual(VereinLogik.artikelZeile(karte[1]), "0,00\u{00A0}€")
    }

    // MARK: - Getraenke

    func testEntnahme() throws {
        let g: EigenesGetraenk = try lies("""
        {"id":"g","getraenk_name":"Bier","menge":2,"einzelpreis_cent":250,"summe_cent":500,
         "angelegt_am":"2026-10-29T17:05:00+00:00","storniert_am":null,"quelle":"theke"}
        """)
        XCTAssertEqual(VereinLogik.entnahmeTitel(g), "2× Bier")
        XCTAssertEqual(VereinLogik.entnahmeZeile(g), "Do., 29.10., 18:05 · Theke")
        let zurueck: EigenesGetraenk = try lies("""
        {"id":"h","getraenk_name":"Wasser","menge":1,"angelegt_am":"2026-07-01T08:00:00Z","storniert_am":"2026-07-01T08:01:00Z","quelle":"neu"}
        """)
        XCTAssertEqual(VereinLogik.entnahmeTitel(zurueck), "Wasser")
        XCTAssertEqual(VereinLogik.entnahmeZeile(zurueck), "Mi., 01.07., 10:00 · App · zurückgenommen")
    }

    func testQuelle() {
        XCTAssertEqual(VereinLogik.quelleText("theke"), "Theke")
        XCTAssertEqual(VereinLogik.quelleText("verwaltung"), "Verwaltung")
        XCTAssertEqual(VereinLogik.quelleText("app"), "App")
        XCTAssertEqual(VereinLogik.quelleText(nil), "App")
    }

    func testMonatUndLeiste() {
        XCTAssertEqual(VereinLogik.monatKicker(vorher), "Oktober · läuft noch")
        XCTAssertEqual(VereinLogik.entnahmenText(1), "1 Entnahme · wird mit der Monatsabrechnung eingezogen")
        XCTAssertEqual(VereinLogik.entnahmenText(0), "0 Entnahmen · wird mit der Monatsabrechnung eingezogen")
        XCTAssertEqual(VereinLogik.korbZeile(stueck: 1, sorten: 1, betrag: 250), "1 Getränk · 1 Sorte · 2,50\u{00A0}€")
        XCTAssertEqual(VereinLogik.korbZeile(stueck: 3, sorten: 2, betrag: 650), "3 Getränke · 2 Sorten · 6,50\u{00A0}€")
        XCTAssertEqual(
            VereinLogik.erinnerung(stueck: 2, betrag: 500),
            "2 Getränke (5,00\u{00A0}€) sind noch nicht eingetragen. Gebucht wird erst mit „Eintragen“ – die Auswahl bleibt gemerkt."
        )
    }

    /// N-b: Die Minuten kommen aus getraenkekarte.storno_minuten (Wortlaut wie im Web); ohne Wert ohne Zahl.
    func testStornoHinweisMitMinuten() throws {
        let karte = try JSONDecoder().decode([Getraenk].self, from: Data(Beispiel.text("getraenkekarte")!.utf8))
        XCTAssertEqual(karte.first?.stornoMinuten, 15)
        XCTAssertEqual(
            VereinLogik.stornoHinweis(karte),
            "Eine Entnahme lässt sich 15 Minuten lang selbst zurücknehmen. Danach hilft der Vorstand weiter."
        )
        let ohne = [Getraenk(id: "a", name: "Wasser"), Getraenk(id: "b", name: "Saft", stornoMinuten: nil)]
        XCTAssertEqual(
            VereinLogik.stornoHinweis(ohne),
            "Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen. Danach hilft der Vorstand weiter."
        )
        XCTAssertEqual(VereinLogik.stornoHinweis([]), VereinLogik.stornoHinweis(ohne), "Leere Karte: ohne Zahl")
        // Teil 24, Y-a: bei 0 laesst sich nichts selbst zuruecknehmen; eine Minute in der Einzahl.
        XCTAssertEqual(VereinLogik.stornoHinweis([Getraenk(id: "a", stornoMinuten: 0)]), "Eine Entnahme nimmt der Vorstand zurück.")
        XCTAssertEqual(
            VereinLogik.stornoHinweis([Getraenk(id: "a", stornoMinuten: 1)]),
            "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter."
        )
        // Ein Getraenk ohne Wert vorn, eines mit Wert dahinter: die Zahl zaehlt.
        XCTAssertTrue(VereinLogik.stornoHinweis([Getraenk(id: "a"), Getraenk(id: "b", stornoMinuten: 30)]).contains("30 Minuten lang"))
    }

    /// Kaputte Eingabe: storno_minuten als Text oder null bricht die Karte nicht.
    func testStornoMinutenKaputt() throws {
        let json = #"[{"id":"a","name":"Wasser","storno_minuten":null},{"id":"b","name":"Saft"},{"id":"c","preis_cent":200,"storno_minuten":"viel"}]"#
        let karte = try JSONDecoder().decode([Getraenk].self, from: Data(json.utf8))
        XCTAssertEqual(karte.map(\.stornoMinuten), [nil, nil, nil])
        XCTAssertEqual(karte[2].preisCent, 200, "Der Rest der Zeile bleibt lesbar")
        XCTAssertFalse(VereinLogik.stornoHinweis(karte).contains("Minuten lang"))
    }

    /**
     * N-f: Seit Teil 21 (S5) nimmt die Datenbank nur ganze Stunden an; sie
     * kommen als numeric ("3.00", 3 oder "3"). Die App zeigt sie ohne Komma.
     * Bruchteile aus Altbestand zeigt sie wie der Kern (Golden File
     * arbeitsdienstText, Fall "halbe Stunden"), die Golden Files entscheiden.
     */
    func testGanzeStundenOhneKomma() throws {
        for roh in ["3.00", "3", "\"3\"", "\"3.00\""] {
            let e = try JSONDecoder().decode(ArbeitsdienstEintrag.self, from: Data(#"{"id":"a","stunden":\#(roh)}"#.utf8))
            XCTAssertEqual(e.stundenText, "3", roh)
        }
        XCTAssertEqual(Veranstaltungen.stundenText(4), "4")
        XCTAssertEqual(Veranstaltungen.stundenText(12.0), "12")
        let dienst = try JSONDecoder().decode(Arbeitsdienst.self, from: Data(#"{"jahr":2026,"soll":10.00,"ist":6.00,"fehlend":4.00}"#.utf8))
        XCTAssertEqual(KontoLogik.dienstWert(dienst), "6 / 10 h")
        XCTAssertFalse(Arbeitsstunden.arbeitsdienstText(dienst.stand).kurz.contains(","))
        // Altbestand mit Bruchteil: wie der Kern, nicht gerundet.
        XCTAssertEqual(Veranstaltungen.stundenText(2.5), "2,5")
        // Kaputt: Text statt Zahl gibt keinen Absturz.
        let kaputt = try JSONDecoder().decode(ArbeitsdienstEintrag.self, from: Data(#"{"id":"a","stunden":"viel"}"#.utf8))
        XCTAssertEqual(kaputt.stundenText, "0")
    }

    func testCanVoidSelfOhneZeitpunkt() {
        XCTAssertFalse(Getraenke.canVoidSelf(storniertAm: nil, stornierbarBis: nil, now: vorher))
        XCTAssertFalse(Getraenke.canVoidSelf(storniertAm: nil, stornierbarBis: "kaputt", now: vorher))
        XCTAssertTrue(Getraenke.canVoidSelf(storniertAm: nil, stornierbarBis: "2026-10-20T10:05:00Z", now: vorher))
        XCTAssertFalse(Getraenke.canVoidSelf(storniertAm: "2026-10-20T09:59:00Z", stornierbarBis: "2026-10-20T10:05:00Z", now: vorher))
    }

    // MARK: - Veranstaltung im Detail

    func testBelegungAnteil() throws {
        XCTAssertEqual(try XCTUnwrap(Veranstaltungen.eventBelegungAnteil(try event())), 0.775, accuracy: 0.0001)
        XCTAssertNil(Veranstaltungen.eventBelegungAnteil(try event(["plaetze": NSNull()])))
        XCTAssertEqual(Veranstaltungen.eventBelegungAnteil(try event(["personen": 90])), 1)
    }

    func testDabeiNurOhneAbsage() throws {
        XCTAssertTrue(VereinLogik.dabei(try event()))
        XCTAssertFalse(VereinLogik.dabei(try event(["stand": "abgesagt"])))
        XCTAssertFalse(VereinLogik.dabei(try event(["mein_stand": "abgemeldet"])))
        XCTAssertTrue(VereinLogik.dabei(try event(["mein_stand": "wartend"])))
    }

    func testGebuehrErstNachSchlussUndBeiTeilnahme() throws {
        XCTAssertEqual(VereinLogik.meineGebuehr(try event()), "36,00 € · Offen")
        XCTAssertEqual(VereinLogik.meineGebuehr(try event(["meine_forderung_stand": "bezahlt"])), "36,00 € · Bezahlt")
        XCTAssertEqual(VereinLogik.meineGebuehr(try event(["meine_forderung_stand": "ruecklaeufer"])), "36,00 € · Rückläufer")
        XCTAssertEqual(VereinLogik.meineGebuehr(try event(["meine_forderung_stand": NSNull()])), "36,00 € · wird nach dem Anmeldeschluss am 30.10. fällig")
        let wartet = try event(["mein_stand": "wartend"])
        XCTAssertNil(VereinLogik.meineGebuehr(wartet))
        XCTAssertTrue(VereinLogik.preisHinweis(wartet, now: vorher)?.contains("nur, wenn du nachrückst") == true)
        XCTAssertNil(VereinLogik.preisHinweis(wartet, now: nachSchluss))
        XCTAssertNil(VereinLogik.preisHinweis(try event(["personen": 80, "mein_stand": NSNull()]), now: danach))
    }

    func testKnoepfeUndFragen() throws {
        let e = try event()
        XCTAssertEqual(VereinLogik.aenderungKnopf(e, begleitpersonen: 2), "Änderung sichern · 54,00\u{00A0}€")
        XCTAssertEqual(VereinLogik.aenderungKnopf(try event(["mein_stand": "wartend"]), begleitpersonen: 2), "Änderung sichern")
        XCTAssertEqual(VereinLogik.abmeldenFrage(e, now: vorher), "Wirklich abmelden?")
        XCTAssertEqual(
            VereinLogik.abmeldenFrage(e, now: nachSchluss),
            "Der Anmeldeschluss ist vorbei – die Gebühr bleibt trotzdem fällig. Wirklich abmelden?"
        )
        XCTAssertEqual(VereinLogik.abmeldenFrage(try event(["mein_stand": "wartend"]), now: nachSchluss), "Wirklich abmelden?")
        XCTAssertEqual(VereinLogik.begleitHinweis(e), "je 18,00\u{00A0}€")
        XCTAssertEqual(VereinLogik.begleitHinweis(try event(["gebuehr_cent": NSNull()])), "Familie, Freunde")
        XCTAssertEqual(
            VereinLogik.preisHinweis(e, now: vorher),
            "Auch für Begleitpersonen. Die Gebühr wird nach dem Anmeldeschluss fällig und per Lastschrift eingezogen."
        )
        XCTAssertTrue(VereinLogik.wartelisteVorab(begleitpersonen: 2).hasPrefix("Für euch alle ist gerade kein Platz frei"))
        XCTAssertTrue(VereinLogik.wartelisteVorab(begleitpersonen: 0).hasPrefix("Für dich ist gerade kein Platz frei"))
    }

    func testNichtsZuTun() throws {
        XCTAssertEqual(VereinLogik.nichtsZuTun(try event(["stand": "abgesagt"]), now: vorher), "Diese Veranstaltung ist abgesagt.")
        XCTAssertEqual(VereinLogik.nichtsZuTun(try event(), now: danach), "Diese Veranstaltung ist vorbei.")
        XCTAssertEqual(
            VereinLogik.nichtsZuTun(try event(["mit_anmeldung": false]), now: vorher),
            "Ohne Anmeldung – komm einfach vorbei."
        )
        XCTAssertEqual(VereinLogik.nichtsZuTun(try event(), now: nachSchluss), "Der Anmeldeschluss ist vorbei.")
        XCTAssertEqual(
            VereinLogik.nichtsZuTun(try event(), now: Zeit.datum("2026-11-06T19:00:00Z")!),
            "Die Veranstaltung läuft schon."
        )
    }

    func testMarken() throws {
        XCTAssertEqual(VereinLogik.marken(try event(), now: vorher).map(\.text), ["Fest"])
        XCTAssertEqual(VereinLogik.marken(try event(), now: danach).map(\.text), ["Fest", "Abgeschlossen"])
        XCTAssertEqual(VereinLogik.marken(try event(["stand": "abgesagt"]), now: vorher).map(\.text), ["Fest", "Abgesagt"])
    }

    func testGeplanteStunden() throws {
        func dienst(_ werte: [String: Any] = [:]) throws -> MitgliedEvent {
            try event(werte.merging(["art": "arbeitseinsatz", "stunden": 3]) { alt, _ in alt })
        }
        let liste = try [
            dienst(), dienst(["mein_stand": "wartend"]), dienst(["stand": "abgesagt"]),
            dienst(["beginn": "2026-10-19T12:00:00Z"]), dienst(["beginn": "2026-12-31T23:30:00Z"])
        ]
        XCTAssertEqual(ArbeitsdienstLogik.geplanteStunden(liste, jahr: 2026, jetzt: vorher), 3)
    }

    /// Ohne Mitgliedschaft steht der eigene Stand nur da, wenn es einen gibt.
    func testStandOhneMitgliedschaft() throws {
        let leer = Abschnitt<Arbeitsdienst?>.wert(Arbeitsdienst(jahr: 2026, soll: 0, ist: 0, fehlend: 0))
        let soll = Abschnitt<Arbeitsdienst?>.wert(Arbeitsdienst(jahr: 2026, soll: 8, ist: 0, fehlend: 8))
        let abgerechnet = Abschnitt<Arbeitsdienst?>.wert(Arbeitsdienst(jahr: 2026, soll: 0, ist: 0, fehlend: 0, abgerechnet: true))
        let eintrag: [ArbeitsdienstEintrag] = try lies(#"[{"id":"a","tag":"2026-03-15","stunden":3}]"#)
        XCTAssertFalse(ArbeitsdienstLogik.hatStand(leer, eintraege: .wert([])))
        XCTAssertFalse(ArbeitsdienstLogik.hatStand(.wert(nil), eintraege: .wert([])))
        XCTAssertTrue(ArbeitsdienstLogik.hatStand(soll, eintraege: .wert([])))
        XCTAssertTrue(ArbeitsdienstLogik.hatStand(abgerechnet, eintraege: .wert([])))
        XCTAssertTrue(ArbeitsdienstLogik.hatStand(leer, eintraege: .wert(eintrag)))
        XCTAssertTrue(ArbeitsdienstLogik.hatStand(.fehler("Keine Verbindung."), eintraege: .wert([])))
    }

    /// Wort fuer Wort wie Android (`VereinLogik.kt`).
    func testErgebnisDerAnmeldung() throws {
        let frei = try event(["mein_stand": NSNull(), "personen": 78, "plaetze": 80])
        XCTAssertEqual(VereinLogik.erwartet(Anmeldung(.neu, begleitpersonen: 1), frei), "angemeldet")
        XCTAssertEqual(VereinLogik.erwartet(Anmeldung(.neu, begleitpersonen: 2), frei), "wartend")
        XCTAssertEqual(VereinLogik.erwartet(Anmeldung(.aendern), try event(["mein_stand": "wartend"])), "wartend")
        XCTAssertEqual(VereinLogik.erwartet(Anmeldung(.ab), try event()), "abgemeldet")

        for (art, mit, stand, erwartet, satz) in [
            (.neu, 0, "angemeldet", "angemeldet", "Du bist angemeldet."),
            (.neu, 0, "wartend", "wartend", "Du stehst auf der Warteliste."),
            (.neu, 0, "wartend", "angemeldet", "Für dich war kein Platz mehr frei. Du stehst auf der Warteliste."),
            (.neu, 1, "wartend", "angemeldet", "Für euch alle war kein Platz mehr frei. Du stehst auf der Warteliste."),
            (.neu, 0, "angemeldet", "wartend", "Es war doch noch Platz: Du bist angemeldet."),
            (.aendern, 0, "angemeldet", "angemeldet", "Deine Anmeldung ist geändert."),
            (.aendern, 0, "wartend", "wartend", "Geändert – du stehst weiter auf der Warteliste."),
            (.aendern, 0, "angemeldet", "wartend", "Geändert – du bist jetzt angemeldet."),
            (.ab, 0, "abgemeldet", "abgemeldet", "Du bist abgemeldet."),
        ] as [(Anmeldung.Art, Int, String, String, String)] {
            XCTAssertEqual(VereinLogik.ergebnisSatz(Anmeldung(art, begleitpersonen: mit), stand: stand, erwartet: erwartet), satz)
        }
    }

    func testEigenerStandInEinemSatz() throws {
        XCTAssertNil(VereinLogik.standSatz(try event(["mein_stand": NSNull()])))
        XCTAssertEqual(VereinLogik.standSatz(try event()), "Du bist angemeldet.")
        XCTAssertEqual(VereinLogik.standSatz(try event(["mein_stand": "wartend"])), "Du stehst auf der Warteliste.")
        XCTAssertEqual(VereinLogik.standSatz(try event(["mein_stand": "abgemeldet"])), "Du bist abgemeldet.")
        XCTAssertEqual(VereinLogik.standSatz(try event(["stand": "abgesagt"])), "Diese Veranstaltung ist abgesagt.")
    }

    /// Nur genau das Abgeschickte beweist, dass es ankam.
    func testStehtInDerDatenbank() throws {
        let e = try event(["meine_begleitpersonen": 1, "meine_bemerkung": "vegetarisch"])
        XCTAssertTrue(Anmeldung(.neu, begleitpersonen: 1, bemerkung: " vegetarisch\n").steht(e))
        XCTAssertFalse(Anmeldung(.neu, begleitpersonen: 0, bemerkung: "vegetarisch").steht(e))
        XCTAssertFalse(Anmeldung(.aendern, begleitpersonen: 1).steht(e))
        XCTAssertFalse(Anmeldung(.ab).steht(e))
        let weg = try event(["mein_stand": "abgemeldet", "meine_begleitpersonen": 1, "meine_bemerkung": "vegetarisch"])
        XCTAssertTrue(Anmeldung(.ab).steht(weg))
        XCTAssertFalse(Anmeldung(.neu, begleitpersonen: 1, bemerkung: "vegetarisch").steht(weg))
        XCTAssertEqual(Anmeldung(aus: weg), Anmeldung(.neu))
    }

    // MARK: - Korb und Erinnerung

    @MainActor
    func testErinnerungNurMitVollemKorb() throws {
        UserDefaults.standard.removeObject(forKey: VereinZustand.reiterSchluessel)
        let z = VereinZustand()
        XCTAssertEqual(z.reiter, .getraenke)
        z.karte = try lies(#"[{"id":"bier","name":"Bier","preis_cent":250},{"id":"wasser","name":"Wasser","preis_cent":150}]"#)

        z.wechsle(zu: .veranstaltungen)
        XCTAssertNil(z.erinnerung, "leerer Korb: keine Rueckfrage")

        z.wechsle(zu: .getraenke)
        z.korb = ["bier": 2, "wasser": 1, "weg": 3]
        XCTAssertEqual(z.korbSumme.stueck, 3)
        XCTAssertEqual(z.korbSumme.sorten, 2)
        XCTAssertEqual(z.korbSumme.betrag, 650)
        z.wechsle(zu: .veranstaltungen)
        XCTAssertEqual(z.erinnerung, VereinLogik.erinnerung(stueck: 3, betrag: 650))
        XCTAssertEqual(z.korb["bier"], 2, "der Korb bleibt")
        XCTAssertEqual(UserDefaults.standard.string(forKey: VereinZustand.reiterSchluessel), "veranstaltungen")

        z.erinnerung = nil
        z.oeffne(.veranstaltung("e1"))
        XCTAssertEqual(z.pfad, ["e1"])
        XCTAssertNil(z.erinnerung, "schon auf den Veranstaltungen: keine neue Rueckfrage")
        z.oeffne(.getraenke)
        XCTAssertEqual(z.reiter, .getraenke)
        XCTAssertEqual(z.pfad, [])
        UserDefaults.standard.removeObject(forKey: VereinZustand.reiterSchluessel)
    }
}
