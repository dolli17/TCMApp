import XCTest
@testable import TCMuckensturm

/// Umschalter "Für wen?" (Entscheidung von Lucas, 10.12.2026): Personen und Texte aus dem Kern.
final class UmschalterTests: XCTestCase {
    func testEintraegeAusDemBeispiel() throws {
        let eltern = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-eltern")))
        let e = UmschalterLogik.eintraege(eltern)
        XCTAssertEqual(e.count, 3)
        XCTAssertEqual(e.map(\.text), IchLogik.abrechnungsPersonen(eltern).map { IchLogik.umschalterText(eltern, $0) })
        XCTAssertFalse(e.contains { $0.nurAbrechnung })
        XCTAssertEqual(UmschalterLogik.gewaehlt(e, nil)?.id, eltern.person?.id)
        XCTAssertEqual(UmschalterLogik.gewaehlt(e, "fremd")?.id, eltern.person?.id)
        XCTAssertEqual(UmschalterLogik.gewaehlt(e, e[1].id), e[1])
    }

    func testZahlerStehtUnterNurAbrechnung() throws {
        let zahler = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-zahler")))
        let e = UmschalterLogik.eintraege(zahler)
        XCTAssertTrue(e.contains { $0.nurAbrechnung })
        XCTAssertEqual(UmschalterLogik.nurAbrechnung, "Nur Abrechnung")
    }

    /// Ohne weitere Person gibt es nichts zu waehlen; dann steht kein Umschalter da.
    func testOhneWeiterePersonKeinUmschalter() throws {
        XCTAssertEqual(UmschalterLogik.eintraege(testIch()), [])
        XCTAssertEqual(UmschalterLogik.eintraege(nil), [])
        XCTAssertEqual(UmschalterLogik.eintraege(IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-theke")))), [])
    }

    func testTexte() {
        XCTAssertEqual(UmschalterLogik.titel, "Für wen?")
        XCTAssertEqual(UmschalterLogik.zurueck, "Zurück zu mir")
        XCTAssertEqual(UmschalterLogik.hinweis("Kai"), "Du handelst für Kai")
        XCTAssertEqual(NurMitglieder.knopf, "Mitglied werden")
    }

    func testNurMitglieder() {
        let ben = IchPerson(id: "ben", vorname: "Ben", nachname: "M", minderjaehrig: true, mitglied: false, art: "vertretung")
        let ich = testIch(id: "anna", weitere: [ben])
        XCTAssertEqual(NurMitglieder.istMitglied(ich, nil), true)
        XCTAssertEqual(NurMitglieder.istMitglied(ich, "ben"), false)
        XCTAssertNil(NurMitglieder.istMitglied(nil, nil))
    }
}
