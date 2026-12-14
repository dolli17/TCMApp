import XCTest
@testable import TCMuckensturm

/// Konto „Familie“ statt Umschalter (Entscheidung 13.12.2026): Personen und Texte; dazu NurMitglieder.
final class FamilienLogikTests: XCTestCase {
    func testEintraegeAusDemBeispiel() throws {
        let eltern = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-eltern")))
        let e = FamilienLogik.eintraege(eltern)
        XCTAssertEqual(e.map(\.vorname), ["Kai", "Lina"])
        XCTAssertFalse(e.contains { $0.id == eltern.person?.id }, "Man selbst steht nicht unter Familie")
        XCTAssertFalse(e.contains { $0.nurAbrechnung })
        XCTAssertEqual(FamilienLogik.seitenTitel(e[0]), "Konto von Kai")
    }

    func testZahlerStehtUnterNurAbrechnung() throws {
        let zahler = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-zahler")))
        let e = FamilienLogik.eintraege(zahler)
        let nur = try XCTUnwrap(e.first { $0.nurAbrechnung })
        XCTAssertEqual(FamilienLogik.seitenTitel(nur), "Abrechnung von \(nur.vorname)")
        XCTAssertEqual(FamilienLogik.nurAbrechnung, "Nur Abrechnung")
    }

    /// Ohne weitere Person gibt es keine Gruppe „Familie“.
    func testOhneWeiterePersonKeineFamilie() throws {
        XCTAssertEqual(FamilienLogik.eintraege(testIch()), [])
        XCTAssertEqual(FamilienLogik.eintraege(nil), [])
        XCTAssertEqual(FamilienLogik.eintraege(IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-theke")))), [])
    }

    func testTexte() {
        XCTAssertEqual(FamilienLogik.titel, "Familie")
        XCTAssertEqual(FamilienLogik.zurueck, "Mein Konto")
        XCTAssertEqual(NurMitglieder.knopf, "Mitglied werden")
    }

    func testNurMitglieder() {
        let ben = IchPerson(id: "ben", vorname: "Ben", nachname: "M", minderjaehrig: true, mitglied: false, art: "vertretung")
        let ich = testIch(id: "anna", weitere: [ben])
        XCTAssertEqual(NurMitglieder.istMitglied(ich, nil), true)
        XCTAssertEqual(NurMitglieder.istMitglied(ich, "ben"), false)
        XCTAssertNil(NurMitglieder.istMitglied(nil, nil))
    }

    /// Handeln.fest: Kopf an jedem Aufruf ausser nieKopf; fuer eine Person, fuer die man nur zahlt, nur die Abrechnung.
    @MainActor
    func testFestFuerKindUndZahler() throws {
        let eltern = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-eltern")))
        let kai = try XCTUnwrap(FamilienLogik.eintraege(eltern).first)
        let h = Handeln.fest(eltern, kai.id)
        XCTAssertEqual(h.kopf("mein_profil")[IchLogik.handelnKopfName], kai.id)
        XCTAssertEqual(h.kopf("plaetze_aktiv")[IchLogik.handelnKopfName], kai.id)
        XCTAssertEqual(h.kopf("ich"), [:])

        let zahler = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-zahler")))
        let pia = try XCTUnwrap(FamilienLogik.eintraege(zahler).first { $0.nurAbrechnung })
        let z = Handeln.fest(zahler, pia.id)
        XCTAssertEqual(z.kopf("meine_forderungen")[IchLogik.handelnKopfName], pia.id)
        XCTAssertEqual(z.kopf("mein_profil"), [:], "Fuer wen man nur zahlt, handelt man nicht")
    }
}
