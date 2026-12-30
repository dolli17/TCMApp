import XCTest
@testable import TCMuckensturm

/// Was die Startseite aus dem letzten Stand macht und was stehen bleibt, wenn das Nachladen scheitert.
final class HomeStandTests: XCTestCase {
    private func um(_ zeit: String) -> Date { Zeit.datum(zeit)! }
    private lazy var mittag = um("2026-09-28T12:00:00Z")

    private let termine = [
        MeineBuchung(belegungId: "b1", beginn: "2026-09-28T15:00:00Z", ende: "2026-09-28T16:00:00Z", platzName: "Platz 3"),
        MeineBuchung(belegungId: "b2", beginn: "2026-09-30T15:00:00Z", ende: "2026-09-30T16:00:00Z", platzName: "Platz 5"),
    ]
    private let offen = [
        OffenesSpiel(belegungId: "o1", beginn: "2026-09-28T16:00:00Z", ende: "2026-09-28T17:00:00Z"),
        OffenesSpiel(belegungId: "o2", beginn: "2026-09-29T16:00:00Z", ende: "2026-09-29T17:00:00Z"),
    ]

    private func stand(_ termine: [MeineBuchung]? = nil, _ offen: [OffenesSpiel]? = nil) throws -> LetzterStand {
        try testStand(termine: termine ?? self.termine, offen: offen ?? self.offen, geladen: mittag)
    }

    private func frisch(
        _ termine: Abschnitt<[MeineBuchung]>? = nil, offen: Abschnitt<[OffenesSpiel]>? = nil, geladen: Date? = nil, mitglied: Bool = true
    ) -> HomeInhalt {
        HomeInhalt(
            name: testIch().name, termine: termine ?? .wert(self.termine), frei: .fehler("x"), offen: offen ?? .wert(self.offen),
            events: .wert([]), mitglied: mitglied, ich: testIch(), geladen: geladen ?? mittag
        )
    }

    private func ausfall(_ geladen: Date) -> HomeInhalt {
        let t = DbFehler.verbindungsfehlerText
        return HomeInhalt(
            name: nil, termine: .fehler(t, ohneAntwort: true), frei: .fehler(t, ohneAntwort: true), offen: .fehler(t, ohneAntwort: true),
            events: .fehler(t, ohneAntwort: true), geladen: geladen
        )
    }

    /// Termine und offene Spiele.
    private func ids(_ h: HomeInhalt) -> [String?] {
        [h.termine.wert?.map(\.belegungId).joined(separator: ","), h.offen.wert?.map(\.belegungId).joined(separator: ",")]
    }

    func testAllesStehtDaNurJetztFreiWartet() throws {
        let stand = try stand()
        let h = HomeInhalt.aus(stand, jetzt: mittag)
        XCTAssertEqual(h.name?.vorname, "Lucas")
        XCTAssertEqual(ids(h), ["b1,b2", "o1,o2"])
        XCTAssertEqual(h.events.wert, stand.events)
        guard case .laedt = h.frei else { return XCTFail("Jetzt frei erst nach der frischen Antwort") }
        XCTAssertFalse(h.vollstaendig)
    }

    /// b1 endet um 16:00 UTC und zaehlt noch 90 Minuten als "gerade gespielt"; o1 beginnt um 16:00 UTC.
    func testVergangenesFaelltWeg() throws {
        let stand = try stand()
        func um(_ zeit: String) -> [String?] { ids(HomeInhalt.aus(stand, jetzt: self.um(zeit))) }
        XCTAssertEqual(um("2026-09-28T15:59:59Z"), ["b1,b2", "o1,o2"])
        XCTAssertEqual(um("2026-09-28T16:00:00Z"), ["b1,b2", "o2"])
        XCTAssertEqual(um("2026-09-28T17:30:00Z"), ["b2", "o2"])
        let spaet = HomeInhalt.aus(stand, jetzt: self.um("2026-10-04T12:00:00Z"))
        XCTAssertEqual(spaet.termine, .laedt, "nicht: Noch nichts geplant")
        XCTAssertEqual(spaet.offen, .laedt, "nicht: Gerade sucht niemand")
    }

    /// "Noch nichts geplant" gilt bis Mitternacht in Berlin (22:00 UTC im Sommer), danach weiss es erst die frische Antwort.
    func testLeerGiltNurAmSelbenBerlinerTag() throws {
        let leer = try stand([], [])
        XCTAssertEqual(HomeInhalt.aus(leer, jetzt: um("2026-09-28T21:59:00Z")).termine, .wert([]))
        let morgen = HomeInhalt.aus(leer, jetzt: um("2026-09-28T22:00:00Z"))
        XCTAssertEqual(morgen.termine, .laedt)
        XCTAssertEqual(morgen.offen, .laedt)
    }

    func testOhneAntwortBleibtDerStandNurJetztFreiNicht() throws {
        let alt = HomeInhalt.aus(try stand(), jetzt: mittag)
        let h = ausfall(mittag + 600).ueber(alt)
        XCTAssertEqual(ids(h), ["b1,b2", "o1,o2"])
        XCTAssertEqual(h.frei.fehler, DbFehler.verbindungsfehlerText)
        XCTAssertEqual(h.veraltet, .init(seit: mittag, fehler: DbFehler.verbindungsfehlerText))
        XCTAssertTrue(h.ohneAntwort)
        XCTAssertEqual(ausfall(mittag + 1200).ueber(h).veraltet?.seit, mittag, "bleibt beim ersten Zeitpunkt")
        let teils = frisch(.fehler("weg", ohneAntwort: true), geladen: mittag + 600).ueber(alt)
        XCTAssertEqual(teils.termine, .wert(termine))
        XCTAssertFalse(teils.vollstaendig, "Altes wird nicht als frisch gemerkt")
        XCTAssertNil(frisch(geladen: mittag + 1200).ueber(h).veraltet, "wieder da")
    }

    /// Lehnt die Datenbank ab (gesperrt, kein Mitglied mehr), verschwindet der alte Stand.
    func testEineAbsageGilt() {
        let absage = "Dafür fehlt dir die Berechtigung."
        let h = frisch(.fehler(absage), offen: .fehler(absage)).ueber(frisch())
        XCTAssertEqual(h.termine, .fehler(absage))
        XCTAssertEqual(h.offen, .fehler(absage))
        XCTAssertNil(h.veraltet)
        let ausgetreten = HomeInhalt.ohneMitgliedschaft(name: nil, ich: testIch()).ueber(frisch())
        XCTAssertFalse(ausgetreten.mitglied)
        XCTAssertEqual(ausgetreten.termine, .wert([]))
    }

    /// Begonnene offene Spiele und beendete Termine bleiben auch ohne Netz nicht stehen, auch nicht ueber Mitternacht.
    func testVergangenesBleibtNichtStehen() {
        XCTAssertEqual(ids(ausfall(um("2026-09-28T16:00:00Z")).ueber(frisch())), ["b1,b2", "o2"])
        XCTAssertEqual(ids(ausfall(um("2026-09-28T18:00:00Z")).ueber(frisch())), ["b2", "o2"])
        XCTAssertNotNil(ausfall(um("2026-09-30T09:00:00Z")).ueber(frisch()).offen.fehler)
        let leer = frisch(.wert([]))
        XCTAssertEqual(ausfall(um("2026-09-28T21:59:00Z")).ueber(leer).termine, .wert([]))
        XCTAssertNotNil(ausfall(um("2026-09-28T22:00:00Z")).ueber(leer).termine.fehler)
    }

    func testDerZeitpunktInBerlinerZeit() {
        let seit = um("2026-09-28T21:50:00Z")
        XCTAssertEqual(HomeLogik.standText(seit: seit, jetzt: um("2026-09-28T21:59:00Z")), "Du siehst den Stand von heute, 23:50 Uhr.")
        XCTAssertEqual(HomeLogik.standText(seit: seit, jetzt: um("2026-09-28T22:01:00Z")), "Du siehst den Stand von gestern, 23:50 Uhr.")
        XCTAssertEqual(HomeLogik.standText(seit: seit, jetzt: um("2026-10-01T10:00:00Z")), "Du siehst den Stand vom 28.09., 23:50 Uhr.")
    }
}
