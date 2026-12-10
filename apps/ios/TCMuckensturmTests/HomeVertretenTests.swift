import XCTest
@testable import TCMuckensturm

/**
 * Die Startseite zeigt auch die naechsten Termine der vertretenen Personen
 * (Entscheidung von Lucas, 10.12.2026): je Kind mit Kopf abgefragt, mit dem
 * Namen am Termin. Personen mit art = zahler erscheinen dort nicht.
 */
@MainActor
final class HomeVertretenTests: XCTestCase {
    private let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "Meier", minderjaehrig: true, art: "vertretung")
    private let lina = IchPerson(id: "lina", vorname: "Lina", nachname: "Meier", minderjaehrig: true, art: "vertretung")
    private let paul = IchPerson(id: "paul", vorname: "Paul", nachname: "Meier", art: "zahler")
    private let jetzt = Zeit.datum("2026-10-29T14:00:00Z")!

    private func buchung(_ id: String, _ beginn: String, _ ende: String) throws -> MeineBuchung {
        let json = #"{"belegung_id":"\#(id)","beginn":"\#(beginn)","ende":"\#(ende)","platz_name":"Platz 2","sorte":"buchung","art_name":"Einzel"}"#
        return try JSONDecoder().decode(MeineBuchung.self, from: Data(json.utf8))
    }

    func testJeKindDerNaechsteTerminNachBeginn() throws {
        let je = [
            VertreteneTermine(person: kai, buchungen: [
                try buchung("k2", "2026-10-31T15:00:00Z", "2026-10-31T16:00:00Z"),
                try buchung("k1", "2026-10-30T15:00:00Z", "2026-10-30T16:00:00Z"),
                // Vorbei: zaehlt nicht.
                try buchung("k0", "2026-10-28T15:00:00Z", "2026-10-28T16:00:00Z"),
            ]),
            VertreteneTermine(person: lina, buchungen: [try buchung("l1", "2026-10-29T16:00:00Z", "2026-10-29T17:00:00Z")]),
            VertreteneTermine(person: paul, buchungen: []),
        ]
        let t = HomeLogik.vertreteneBuchungen(je, jetzt: jetzt)
        XCTAssertEqual(t.map(\.termin.belegungId), ["l1", "k1"])
        XCTAssertEqual(t.map(\.person.id), ["lina", "kai"])
        XCTAssertEqual(HomeLogik.fuerText(kai), "Für Kai")
        XCTAssertTrue(HomeLogik.vertretenLabel(t[1], jetzt: jetzt).hasPrefix("Für Kai: "))
    }

    func testVeranstaltungenNurAngemeldetOderWartend() throws {
        let events = try JSONDecoder().decode([MitgliedEvent].self, from: Data(Beispiel.text("veranstaltungen_fuer_mich")!.utf8))
        let t = HomeLogik.vertreteneEvents([VertreteneTermine(person: kai, events: events)], jetzt: Date())
        XCTAssertFalse(t.isEmpty)
        XCTAssertLessThanOrEqual(t.count, 3)
        XCTAssertTrue(t.allSatisfy { Veranstaltungen.eventIchDabei($0.termin) && $0.person.id == "kai" })
        XCTAssertTrue(HomeLogik.vertretenLabel(t[0]).hasPrefix("Für Kai: "))
    }

    /// Je vertretene Person ein Aufruf mit ihrem Kopf; wer nur bezahlt wird, wird nicht gefragt.
    func testLadenMitKopfJeKind() async {
        let a = Attrappe()
        let ich = testIch(id: "anna", vorname: "Anna", nachname: "Meier", weitere: [kai, paul])
        let je = await HomeBildschirm.ladeVertretene(ich, client: a.client())
        XCTAssertEqual(je.map(\.person.id), ["kai"])
        let koepfe = a.aufrufe("meine_buchungen").map { $0.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value }
        XCTAssertEqual(koepfe, ["kai"])
        let eventKoepfe = a.aufrufe("veranstaltungen_fuer_mich").map { $0.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value }
        XCTAssertEqual(eventKoepfe, ["kai"])
        XCTAssertFalse(je[0].buchungen.isEmpty)
    }

    func testOhneKinderKeinAufruf() async {
        let a = Attrappe()
        let je = await HomeBildschirm.ladeVertretene(testIch(), client: a.client())
        XCTAssertTrue(je.isEmpty)
        XCTAssertTrue(a.anfragen.isEmpty)
    }
}

extension HomeVertretenTests {
    /// Spielen zwei Geschwister zusammen, stehen beide Namen da (eigene Kennung je Person).
    func testGeschwisterImSelbenTermin() throws {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "M", art: "vertretung")
        let lina = IchPerson(id: "lina", vorname: "Lina", nachname: "M", art: "vertretung")
        let b = try JSONDecoder().decode(MeineBuchung.self, from: Data(#"{"belegung_id":"b1","beginn":"2026-10-30T15:00:00Z","ende":"2026-10-30T16:00:00Z"}"#.utf8))
        let t = HomeLogik.vertreteneBuchungen([VertreteneTermine(person: kai, buchungen: [b]), VertreteneTermine(person: lina, buchungen: [b])], jetzt: Zeit.datum("2026-10-29T14:00:00Z")!)
        XCTAssertEqual(Set(t.map(\.id)).count, 2)
        XCTAssertEqual(Set(t.map(\.person.vorname)), ["Kai", "Lina"])
    }
}
