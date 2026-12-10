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

    private let eva = TerminPerson(id: "eva", vorname: "Eva", selbst: true)

    /// N-i: die eigenen und die Termine der Kinder in einer Liste nach Beginn (termineImKreis); Vorbei zaehlt nicht.
    func testKreisNachBeginn() throws {
        let je = [
            VertreteneTermine(person: kai, buchungen: [
                try buchung("k2", "2026-10-31T15:00:00Z", "2026-10-31T16:00:00Z"),
                try buchung("k1", "2026-10-30T15:00:00Z", "2026-10-30T16:00:00Z"),
                // Vorbei: zaehlt nicht.
                try buchung("k0", "2026-10-28T15:00:00Z", "2026-10-28T16:00:00Z"),
            ]),
            VertreteneTermine(person: lina, buchungen: [try buchung("l1", "2026-10-29T16:00:00Z", "2026-10-29T17:00:00Z")]),
        ]
        let eigene = [try buchung("e1", "2026-10-30T08:00:00Z", "2026-10-30T09:00:00Z")]
        let t = HomeLogik.kreisTermine(eigene: eigene, selbst: eva, vertreten: je, jetzt: jetzt)
        XCTAssertEqual(t.map(\.termin.belegungId), ["l1", "e1", "k1", "k2"])
        XCTAssertEqual(t.map(\.namen), ["Lina", nil, "Kai", "Kai"])
        XCTAssertEqual(HomeLogik.fuerText(kai), "Für Kai")
        XCTAssertTrue(HomeLogik.terminLabel(t[0], jetzt: jetzt).hasPrefix("Für Lina: "))
        XCTAssertTrue(HomeLogik.terminLabel(t[1], jetzt: jetzt).hasPrefix("Dein Termin: "))

        // Die Karte zeigt den ersten, darunter bis zu drei mit Namen, eigene zaehlen als "weitere".
        let a = HomeLogik.kreisAnzeige(t)
        XCTAssertEqual(a.erster?.termin.belegungId, "l1")
        XCTAssertEqual(a.mitNamen.map(\.termin.belegungId), ["k1", "k2"])
        XCTAssertEqual(a.weitere, 1)
        XCTAssertEqual(HomeLogik.kreisAnzeige(t, zeilen: 1).mitNamen.count, 1)
        XCTAssertEqual(HomeLogik.kreisAnzeige(t, zeilen: 1).weitere, 2)
        XCTAssertNil(HomeLogik.kreisAnzeige([]).erster)
    }

    /// Ein Tipp wechselt nur, wenn der Termin einer anderen Person gehoert als der gewaehlten.
    func testWechselUndGebucht() throws {
        var b = try buchung("k1", "2026-10-30T15:00:00Z", "2026-10-30T16:00:00Z")
        b.binBucher = true
        let fuerKai = TerminImKreis(schluessel: "k1", termin: b, person: HomeLogik.terminPerson(kai))
        let meiner = TerminImKreis(schluessel: "k1", termin: b, person: eva)
        XCTAssertEqual(HomeLogik.wechselZu(fuerKai, handelnd: "eva"), "kai")
        XCTAssertNil(HomeLogik.wechselZu(fuerKai, handelnd: "kai"))
        XCTAssertEqual(HomeLogik.wechselZu(meiner, handelnd: "kai"), "eva", "Zurück zu mir, wenn gerade für Kai gehandelt wird")
        XCTAssertNil(HomeLogik.wechselZu(meiner, handelnd: "eva"))
        XCTAssertEqual(HomeLogik.gebuchtText(fuerKai), "Kai hat gebucht")
        XCTAssertEqual(HomeLogik.gebuchtText(meiner), "Du hast gebucht")
        b.binBucher = false
        XCTAssertNil(HomeLogik.gebuchtText(TerminImKreis(schluessel: "k1", termin: b, person: eva)))
    }

    /// Ohne eigene Termine (oder nach einem Fehler) stehen die der Kinder trotzdem da.
    func testNurKinder() throws {
        let je = [VertreteneTermine(person: kai, buchungen: [try buchung("k1", "2026-10-30T15:00:00Z", "2026-10-30T16:00:00Z")])]
        let a = HomeLogik.kreisAnzeige(HomeLogik.kreisTermine(eigene: [], selbst: eva, vertreten: je, jetzt: jetzt))
        XCTAssertEqual(a.erster?.namen, "Kai")
        XCTAssertEqual(a.weitere, 0)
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
    /// N-i: Spielen zwei Geschwister zusammen, steht der Termin einmal da, mit beiden Namen (termineImKreis).
    func testGeschwisterImSelbenTermin() throws {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "M", art: "vertretung")
        let lina = IchPerson(id: "lina", vorname: "Lina", nachname: "M", art: "vertretung")
        let b = try JSONDecoder().decode(MeineBuchung.self, from: Data(#"{"belegung_id":"b1","beginn":"2026-10-30T15:00:00Z","ende":"2026-10-30T16:00:00Z"}"#.utf8))
        let t = HomeLogik.kreisTermine(
            eigene: [], selbst: TerminPerson(id: "eva", vorname: "Eva", selbst: true),
            vertreten: [VertreteneTermine(person: kai, buchungen: [b]), VertreteneTermine(person: lina, buchungen: [b])],
            jetzt: Zeit.datum("2026-10-29T14:00:00Z")!
        )
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(t[0].person.id, "kai")
        XCTAssertEqual(t[0].auch.map(\.id), ["lina"])
        XCTAssertEqual(t[0].namen, "Kai, Lina")
        XCTAssertTrue(HomeLogik.terminLabel(t[0], jetzt: Zeit.datum("2026-10-29T14:00:00Z")!).hasPrefix("Für Kai, Lina: Morgen"))
    }

    /// Spielt der Elternteil mit einem Kind, steht der Termin bei ihm, mit dem Namen des Kindes.
    func testElternteilUndKindImSelbenTermin() throws {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "M", art: "vertretung")
        let b = try JSONDecoder().decode(MeineBuchung.self, from: Data(#"{"belegung_id":"b1","beginn":"2026-10-30T15:00:00Z","ende":"2026-10-30T16:00:00Z","bin_bucher":true}"#.utf8))
        let t = HomeLogik.kreisTermine(
            eigene: [b], selbst: TerminPerson(id: "eva", vorname: "Eva", selbst: true),
            vertreten: [VertreteneTermine(person: kai, buchungen: [b])], jetzt: Zeit.datum("2026-10-29T14:00:00Z")!
        )
        XCTAssertEqual(t.count, 1)
        XCTAssertTrue(t[0].person.selbst)
        XCTAssertEqual(t[0].namen, "Kai")
        XCTAssertEqual(HomeLogik.gebuchtText(t[0]), "Du hast gebucht")
    }
}
