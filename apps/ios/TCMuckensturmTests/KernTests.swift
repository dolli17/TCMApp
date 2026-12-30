import XCTest
@testable import TCMuckensturm

/**
 * Was der Kern ueber die Golden Files hinaus fuer Home braucht. Die Faelle
 * stammen aus packages/core/src/home.test.ts und veranstaltungen-*.test.ts.
 * JETZT ist Montag, 28.09.2026, 14:00 in Berlin.
 */
final class KernTests: XCTestCase {
    private let jetzt = Zeit.datum("2026-09-28T12:00:00Z")!

    private func um(_ tag: String, _ uhr: String) -> String {
        Zeit.iso(Zeit.berlinTime(day: tag, minutes: Zeit.timeToMinutes(uhr)))
    }

    func testDatumLiestPostgrestUndJavaScript() {
        let soll = Zeit.datum("2026-07-15T16:30:00.000Z")
        XCTAssertNotNil(soll)
        XCTAssertEqual(Zeit.datum("2026-07-15T16:30:00+00:00"), soll)
        XCTAssertEqual(Zeit.datum("2026-07-15T18:30:00+02:00"), soll)
        XCTAssertEqual(Zeit.datum("2026-07-15 16:30:00+00"), soll)
        XCTAssertEqual(Zeit.datum("2026-07-15T16:30:00Z"), soll)
        XCTAssertEqual(Zeit.iso(Zeit.datum("2026-07-15T16:30:00.123456+00:00")!), "2026-07-15T16:30:00.123Z")
        XCTAssertEqual(Zeit.iso(Zeit.datum("2026-09-01")!), "2026-09-01T00:00:00.000Z")
        XCTAssertNil(Zeit.datum("gestern"))
    }

    /// Der schnelle Leser gibt genau dasselbe wie der alte Weg, den ein Leerzeichen davor erzwingt.
    func testDatumFesteFormWieDerAlteWeg() {
        var tage = ["1582-10-10", "1900-02-29", "2026-02-31", "2026-13-01", "0000-01-01"]
        for jahr in [1583, 1900, 1970, 2000, 2024, 2026, 2100] {
            for monat in 1...12 { for tag in [1, 28, 29, 30, 31] { tage.append(String(format: "%04d-%02d-%02d", jahr, monat, tag)) } }
        }
        let uhren = ["00:00", "23:59:59", "24:00:00", "12:30:60", "16:30:05.123456", "16:30:00.", "16:30:00.1234567890123"]
        for tag in tage { for uhr in uhren { for zone in ["Z", "+00:00", "+00", "+0200", "-05:30", "+2", ""] {
            let text = "\(tag)T\(uhr)\(zone)"
            XCTAssertEqual(Zeit.datum(text), Zeit.datum(" " + text), text)
        } } }
    }

    /// Die Geraetezeitzone spielt keine Rolle - gerechnet wird in Berlin.
    func testUnabhaengigVonGeraetezeitzone() {
        let alt = NSTimeZone.default
        defer { NSTimeZone.default = alt }
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertEqual(Zeit.minutesOf("2026-07-15T16:30:00Z"), 1110)
        XCTAssertEqual(Zeit.berlinDay(Zeit.datum("2026-09-27T22:30:00Z")!), "2026-09-28")
        XCTAssertEqual(Startseite.dayLabel(beginn: um("2026-10-01", "19:00"), now: jetzt), "Donnerstag, 01.10.")
    }

    func testBookingKicker() {
        let k = { (tag: String, von: String, bis: String) in
            Startseite.bookingKicker(beginn: self.um(tag, von), ende: self.um(tag, bis), now: self.jetzt)
        }
        XCTAssertEqual(k("2026-09-28", "17:00", "18:00"), "Heute · in 3 Stunden")
        XCTAssertEqual(k("2026-09-28", "15:00", "16:00"), "Heute · in 1 Stunde")
        XCTAssertEqual(k("2026-09-28", "14:30", "15:30"), "Heute · in 30 Minuten")
        XCTAssertEqual(k("2026-09-28", "13:30", "14:30"), "Heute · läuft gerade")
        XCTAssertEqual(k("2026-09-29", "09:00", "10:00"), "Morgen")
        XCTAssertEqual(k("2026-09-30", "18:00", "19:00"), "Mittwoch · 30.09.")
    }

    func testRelativeTimeLabel() {
        let vor = { (minuten: Double) in Zeit.iso(self.jetzt.addingTimeInterval(-minuten * 60)) }
        XCTAssertEqual(Startseite.relativeTimeLabel(vor(0), now: jetzt), "gerade eben")
        XCTAssertEqual(Startseite.relativeTimeLabel(vor(5), now: jetzt), "vor 5 Min.")
        XCTAssertEqual(Startseite.relativeTimeLabel(vor(125), now: jetzt), "vor 2 Std.")
        XCTAssertEqual(Startseite.relativeTimeLabel(um("2026-09-27", "20:00"), now: jetzt), "gestern")
        XCTAssertEqual(Startseite.relativeTimeLabel(um("2026-09-26", "10:00"), now: jetzt), "Sa")
        XCTAssertEqual(Startseite.relativeTimeLabel(um("2026-09-10", "10:00"), now: jetzt), "10.09.")
    }

    struct N: Benachrichtigungsdaten {
        let id: String
        let angelegtAm: String
        let gelesenAm: String?
    }

    func testStartseitenNeuigkeiten() {
        let n = { (id: String, tage: Double, gelesen: Bool) in
            N(id: id, angelegtAm: Zeit.iso(self.jetzt.addingTimeInterval(-tage * 86_400)), gelesenAm: gelesen ? "2026-09-28T12:00:00Z" : nil)
        }
        let ids = { (liste: [N]) in Startseite.startseitenNeuigkeiten(liste, now: self.jetzt).map(\.id) }
        XCTAssertEqual(ids([n("frisch", 1, true), n("grenze", 7, true), n("alt", 7.01, true)]), ["frisch", "grenze"])
        XCTAssertEqual(ids([n("uralt", 40, false)]), ["uralt"])
        XCTAssertEqual(ids(["a", "b", "c", "d"].map { n($0, 0, false) }), ["a", "b", "c"])
        XCTAssertEqual(ids([n("alt", 8, true)]), [])
    }

    func testGroupNotifications() {
        let jetzt = Zeit.datum("2026-09-28T08:00:00Z")!
        let liste = ["2026-09-28T07:00:00Z", "2026-09-27T22:30:00Z", "2026-09-27T10:00:00Z", "2026-09-23T10:00:00Z", "2026-09-10T10:00:00Z"]
            .map { N(id: $0, angelegtAm: $0, gelesenAm: nil) }
        let g = Startseite.groupNotifications(liste, now: jetzt)
        XCTAssertEqual(g.map(\.label), ["Heute", "Gestern", "Diese Woche", "Früher"])
        XCTAssertEqual(g.map(\.items.count), [2, 1, 1, 1])
        XCTAssertTrue(Startseite.groupNotifications([N](), now: jetzt).isEmpty)
    }

    struct B: Zeitraum, Belegungsmerkmale {
        let beginn: String
        let ende: String
        var sorte: String? = "buchung"
        var istEigene: Bool?
        var binDabei: Bool?
        var suchtMitspieler: Bool?
        var frei: Int?
        var serieId: String?
    }

    func testTimelineSegmenteUndPosition() {
        let b = { (von: String, bis: String) in B(beginn: self.um("2026-09-28", von), ende: self.um("2026-09-28", bis)) }
        let s = Startseite.timelineSegments([b("08:00", "09:00")], openingMinutes: 480, closingMinutes: 1260)
        XCTAssertEqual(s.first?.left, 0)
        XCTAssertEqual(s.first?.width ?? 0, 100 / 13, accuracy: 0.0001)
        let rand = Startseite.timelineSegments([b("20:30", "22:00")], openingMinutes: 480, closingMinutes: 1260)
        XCTAssertEqual((rand.first?.left ?? 0) + (rand.first?.width ?? 0), 100, accuracy: 0.0001)
        var serie = b("16:00", "19:00")
        serie.serieId = "s1"
        serie.istEigene = true
        XCTAssertEqual(Startseite.timelineSegments([serie], openingMinutes: 480, closingMinutes: 1260).first?.art, .serie)
        XCTAssertEqual(Startseite.timelinePosition(360, openingMinutes: 480, closingMinutes: 1260), 0)
        XCTAssertEqual(Startseite.timelinePosition(870, openingMinutes: 480, closingMinutes: 1260), 50)
        XCTAssertEqual(Startseite.timelinePosition(1320, openingMinutes: 480, closingMinutes: 1260), 100)
    }

    func testNotificationSymbolUndZiel() {
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "buchung_storniert", gruppe: "buchung"), .storno)
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "buchung_eingetragen", gruppe: "buchung"), .platz)
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "lastschrift_angekuendigt", gruppe: "geld"), .geld)
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "antrag_angenommen", gruppe: "mitgliedschaft"), .person)
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "veranstaltung_abgesagt", gruppe: "veranstaltung"), .storno)
        XCTAssertEqual(Benachrichtigungen.notificationSymbol(art: "sonstwas", gruppe: "unbekannt"), .glocke)
        XCTAssertNil(Benachrichtigungen.notificationZiel(veranstaltungId: nil))
        XCTAssertEqual(Benachrichtigungen.notificationZiel(veranstaltungId: "e1")?.app, "/verein/veranstaltung/e1")
    }

    func testFormatCentsMitTausenderpunktUndMinus() {
        XCTAssertEqual(Geld.formatCents(12_345_670), "123.456,70\u{00A0}€")
        XCTAssertEqual(Geld.formatCents(-250), "-2,50\u{00A0}€")
    }

    // MARK: - Veranstaltungen

    private func event(_ felder: [String: Any]) throws -> MitgliedEvent {
        var basis: [String: Any] = [
            "id": "e1", "art": "fest", "stand": "veroeffentlicht", "titel": "Sommerfest",
            "beginn": "2026-11-06T18:00:00+00:00", "ende": "2026-11-06T22:30:00+00:00",
            "mit_anmeldung": true, "personen": 7,
        ]
        basis.merge(felder) { $1 }
        return try JSONDecoder().decode(MitgliedEvent.self, from: JSONSerialization.data(withJSONObject: basis))
    }

    func testEventKarte() throws {
        let e = try event(["ort": "Clubhaus", "gebuehr_cent": 1800, "plaetze": 25])
        XCTAssertEqual(Veranstaltungen.eventKartenZeit(e), "Fr 19–23:30 Uhr · Clubhaus")
        XCTAssertEqual(Veranstaltungen.eventKartenZeile(e, now: jetzt), "18,00\u{00A0}€ p. P. · noch 18 Plätze frei")
        XCTAssertEqual(Veranstaltungen.eventDatumKachel(e.beginn).tag, "06")
        XCTAssertEqual(Veranstaltungen.eventDatumKachel(e.beginn).monat, "Nov")
        XCTAssertEqual(Veranstaltungen.eventMeineMarke(e, now: jetzt, aufforderung: true), MeineMarke(text: "Anmelden", ton: .gelb))
        XCTAssertNil(Veranstaltungen.eventMeineMarke(e, now: jetzt))

        let dienst = try event(["art": "arbeitseinsatz", "stunden": "2.5", "plaetze": 10, "personen": 4])
        XCTAssertEqual(Veranstaltungen.eventKartenZeile(dienst, now: jetzt), "2,5 Std. Arbeitsdienst · 4 von 10 Plätzen")

        let voll = try event(["mein_stand": "angemeldet", "plaetze": 7])
        XCTAssertEqual(Veranstaltungen.eventKartenZeile(voll, now: jetzt), "ausgebucht")
        let dabei = try event(["mein_stand": "angemeldet", "meine_begleitpersonen": 1])
        XCTAssertEqual(Veranstaltungen.eventMeineMarke(dabei, now: jetzt), MeineMarke(text: "Angemeldet · 2", ton: .gruen))

        XCTAssertEqual(Veranstaltungen.eventKartenZeile(try event(["stand": "abgesagt"]), now: jetzt), "Abgesagt")
        XCTAssertEqual(Veranstaltungen.eventKartenZeile(try event(["mit_anmeldung": false]), now: jetzt), "Ohne Anmeldung")
    }

    func testEventDemnaechst() throws {
        let liste = [
            try event(["id": "spaeter", "beginn": "2026-12-01T18:00:00Z", "ende": NSNull()]),
            try event(["id": "vorbei", "beginn": "2026-09-01T18:00:00Z", "ende": "2026-09-01T20:00:00Z"]),
            try event(["id": "entwurf", "stand": "entwurf"]),
            try event(["id": "bald"]),
            try event(["id": "noch spaeter", "beginn": "2027-01-01T18:00:00Z", "ende": NSNull()]),
        ]
        XCTAssertEqual(Veranstaltungen.eventDemnaechst(liste, now: jetzt).map(\.id), ["bald", "spaeter"])
    }
}
