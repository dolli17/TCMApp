import XCTest
@testable import TCMuckensturm

/// Texte und Auswahl von Home, Glocke und Neuigkeiten (HomeLogik) - wie home.tsx und Glocke.tsx.
final class HomeLogikTests: XCTestCase {
    private let jetzt = Zeit.datum("2026-09-28T12:00:00Z")!

    private func buchung(players: [String?]?, owner: String? = "Max", bucher: Bool? = nil) throws -> MeineBuchung {
        let json: [String: Any?] = [
            "belegung_id": "b1", "beginn": "2026-09-28T15:00:00Z", "ende": "2026-09-28T16:00:00Z",
            "platz_name": "Platz 3", "bucher_name": owner, "bin_bucher": bucher, "spieler": players,
        ]
        let daten = try JSONSerialization.data(withJSONObject: json.mapValues { $0 ?? NSNull() })
        return try JSONDecoder().decode(MeineBuchung.self, from: daten)
    }

    func testTitel() {
        XCTAssertEqual(HomeLogik.titel(vorname: "Max"), "Hallo, Max")
        XCTAssertEqual(HomeLogik.titel(vorname: ""), "Hallo")
        XCTAssertEqual(HomeLogik.titel(vorname: nil), "Hallo")
    }

    func testTerminkarte() throws {
        XCTAssertEqual(HomeLogik.mitText(try buchung(players: ["Erika", "Jonas"], bucher: true), ich: nil), "mit Erika, Jonas")
        XCTAssertEqual(HomeLogik.mitText(try buchung(players: [], bucher: true), ich: nil), "Du hast gebucht")
        XCTAssertEqual(HomeLogik.mitText(try buchung(players: [], owner: nil, bucher: false), ich: nil), "Du spielst mit")
        let t = try buchung(players: nil)
        XCTAssertEqual(HomeLogik.zeitSpanne(t), "17:00 – 18:00")
        XCTAssertEqual(HomeLogik.terminLabel(t, ich: nil, jetzt: jetzt), "Dein Termin: Heute · in 3 Stunden, 17:00 – 18:00, Platz 3 · mit Max")
        // Kicker links, gelber Marker rechts
        XCTAssertEqual(HomeLogik.terminKicker(t, jetzt: jetzt).tag, "Heute")
        XCTAssertEqual(HomeLogik.terminKicker(t, jetzt: jetzt).wann, "in 3 Stunden")
        XCTAssertEqual(HomeLogik.terminOrt(try buchung(players: ["Erika"], bucher: true), ich: nil), "Platz 3 · mit Erika")
        XCTAssertNil(HomeLogik.weitereTermine(0))
        XCTAssertEqual(HomeLogik.weitereTermine(1), "und 1 weiterer Termin")
        XCTAssertEqual(HomeLogik.weitereTermine(3), "und 3 weitere Termine")
        XCTAssertEqual(HomeLogik.eigeneBuchungen([try buchung(players: nil, bucher: true), try buchung(players: nil)]), ["b1"])
    }

    /// Wer mitspielt, sieht den Bucher und nicht sich selbst (TCM-140, wie termin.test.ts im Web).
    func testMitWemManSpielt() throws {
        let ich = MeinName(vorname: "Erika", nachname: "Muster")
        // Selbst gebucht: alle anderen, auch wenn jemand genauso heisst wie man selbst.
        XCTAssertEqual(HomeLogik.mitNamen(try buchung(players: ["Jonas", "", nil, "Max"], bucher: true), ich: ich), ["Jonas", "Max"])
        // Eingetragen: der Bucher zuerst, man selbst fehlt.
        let eingetragen = try buchung(players: ["Jonas", "Erika Muster"], bucher: false)
        XCTAssertEqual(HomeLogik.mitNamen(eingetragen, ich: ich), ["Max", "Jonas"])
        XCTAssertEqual(HomeLogik.mitText(eingetragen, ich: ich), "mit Max, Jonas")
        // Heisst noch jemand genauso, bleibt dieser Name stehen.
        XCTAssertEqual(HomeLogik.mitNamen(try buchung(players: ["Erika Muster", "Erika Muster"], bucher: false), ich: ich), ["Max", "Erika Muster"])
        // Eigener Name unbekannt: lieber nur der Bucher als man selbst.
        XCTAssertEqual(HomeLogik.mitNamen(eingetragen, ich: nil), ["Max"])
    }

    func testNeueTerminkarte() throws {
        let t = try buchung(players: ["Erika Mustermann", "Jonas"], bucher: true)
        XCTAssertEqual(HomeLogik.terminArt(t), "Platz 3")
        XCTAssertEqual(HomeLogik.initialen(name: "Erika Mustermann"), "EM")
        XCTAssertEqual(HomeLogik.initialen(name: "Jonas"), "J")
        XCTAssertEqual(HomeLogik.initialen(name: "Anna Lena Weber"), "AW")
        // 15:00 UTC ist im September 17:00 in Berlin, am selben Tag
        let k = HomeLogik.datumKachel(beginn: "2026-09-28T15:00:00Z")
        XCTAssertEqual(k.monat, "SEP")
        XCTAssertEqual(k.tag, "28")
        // Kurz vor Mitternacht UTC ist in Berlin schon der naechste Tag
        XCTAssertEqual(HomeLogik.datumKachel(beginn: "2026-11-30T23:30:00Z").tag, "01")
        XCTAssertEqual(HomeLogik.uhrzeit(t), "17:00")
        // Termin 15:00-16:00 UTC: vorher und nachher nil, zur Haelfte 0,5
        XCTAssertNil(HomeLogik.fortschritt(t, jetzt: Zeit.datum("2026-09-28T14:59:00Z")!))
        XCTAssertEqual(HomeLogik.fortschritt(t, jetzt: Zeit.datum("2026-09-28T15:30:00Z")!)!, 0.5, accuracy: 0.001)
        XCTAssertNil(HomeLogik.fortschritt(t, jetzt: Zeit.datum("2026-09-28T16:00:00Z")!))
    }

    func testJetztFrei() throws {
        let belegung = try JSONDecoder().decode([TagesBelegung].self, from: Data("""
        [{"belegung_id":"x","platz_id":"c1","beginn":"2026-09-28T14:00:00Z","ende":"2026-09-28T15:00:00Z","sorte":"buchung"}]
        """.utf8))
        let plaetze = try JSONDecoder().decode([AktiverPlatz].self, from: Data(#"[{"id":"c1","name":"Platz 1"},{"id":"c2","name":"Platz 2"}]"#.utf8))
        let einstellungen = try JSONDecoder().decode(Buchungsregeln.self, from: Data(
            #"{"oeffnung":"08:00:00","schluss":"21:00:00","raster_minuten":30,"vorlauf_tage":7}"#.utf8
        ))
        let d = FreiDaten(heute: "2026-09-28", plaetze: plaetze, belegung: belegung, einstellungen: einstellungen, dauer: 60)
        let karten = HomeLogik.jetztFreiKarten(d, jetzt: jetzt)
        // 14:00 Berlin: Platz 2 frei bis Schluss, Platz 1 bis 16:00 (Belegung 16-17 Uhr)
        XCTAssertEqual(karten.map(\.name), ["Platz 2", "Platz 1"])
        XCTAssertEqual(karten.map(\.bis), ["21:00", "16:00"])
        XCTAssertEqual(karten.first?.minute, 14 * 60)
        let spaeter = HomeLogik.naechsteZeit(
            FreiDaten(heute: d.heute, plaetze: [plaetze[0]], belegung: belegung, einstellungen: einstellungen, dauer: 60),
            jetzt: Zeit.datum("2026-09-28T14:05:00Z")!
        )
        XCTAssertEqual(spaeter?.platzId, "c1")
        XCTAssertEqual(spaeter?.minute, 17 * 60)
        XCTAssertEqual(HomeLogik.freiZaehler(karten.count), "2 Plätze")
        XCTAssertEqual(HomeLogik.freiZaehler(1), "1 Platz")
    }

    func testNachDemSpiel() throws {
        let liste = [try buchung(players: nil)]
        XCTAssertFalse(HomeLogik.nachSpiel(liste, jetzt: jetzt))
        XCTAssertTrue(HomeLogik.nachSpiel(liste, jetzt: Zeit.datum("2026-09-28T16:05:00Z")!))
        XCTAssertFalse(HomeLogik.nachSpiel(liste, jetzt: Zeit.datum("2026-09-28T17:30:00Z")!))
    }

    func testGlockeUndNachrichten() throws {
        XCTAssertEqual(HomeLogik.glockenZahl(3), "3")
        XCTAssertEqual(HomeLogik.glockenZahl(12), "9+")
        XCTAssertEqual(HomeLogik.glockenLabel(0), "Benachrichtigungen")
        XCTAssertEqual(HomeLogik.glockenLabel(2), "Benachrichtigungen, 2 ungelesen")

        let liste = try JSONDecoder().decode([Benachrichtigung].self, from: Data("""
        [{"id":"n1","art":"buchung_storniert","gruppe":"buchung","titel":"Storniert","text":"Platz 1 um 17 Uhr","angelegt_am":"2026-09-28T11:55:00Z","gelesen_am":null}]
        """.utf8))
        XCTAssertEqual(HomeLogik.nachrichtLabel(liste[0], neu: true, jetzt: jetzt), "Neu: Storniert. Platz 1 um 17 Uhr. vor 5 Min.")
    }

    func testInitialenUndJsZahl() {
        XCTAssertEqual(HomeLogik.initialen(MeinName(vorname: "max", nachname: "muster")), "MM")
        XCTAssertEqual(HomeLogik.initialen(nil), "")
        XCTAssertEqual(HomeLogik.jsZahl(3), "3")
        XCTAssertEqual(HomeLogik.jsZahl(2.5), "2,5")
    }
}
