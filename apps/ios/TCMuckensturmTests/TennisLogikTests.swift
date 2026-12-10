import XCTest
@testable import TCMuckensturm

/**
 * Konto, Bereich "Tennis": Uebersicht aus mein_profil (lk, nuliga_id), Pruefung
 * vor person_aendern (Profil.tennisEingabePruefen, LK normalisiert wie im
 * Onboarding) und der Entwurf.
 */
final class TennisLogikTests: XCTestCase {
    private func profil(_ lk: String?, _ nuliga: String?) -> MeinProfil {
        var o: [String: Any] = ["id": "p1", "vorname": "Anna", "nachname": "Aufschlag"]
        o["lk"] = lk ?? NSNull()
        o["nuliga_id"] = nuliga ?? NSNull()
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
        return Profil.meinProfilLesen(Leser.parse(text))
    }

    func testUebersichtAlles() {
        XCTAssertEqual(TennisLogik.uebersicht(profil("LK14,5", "12345678")), "LK14,5 · nuLiga 12345678")
    }

    func testUebersichtTeilweise() {
        XCTAssertEqual(TennisLogik.uebersicht(profil("LK12", nil)), "LK12,0")
        XCTAssertEqual(TennisLogik.uebersicht(profil(nil, " 987 ")), "nuLiga 987")
    }

    func testUebersichtLeer() {
        XCTAssertEqual(TennisLogik.uebersicht(nil), "Noch keine Angaben")
        XCTAssertEqual(TennisLogik.uebersicht(profil(nil, nil)), "Noch keine Angaben")
        XCTAssertEqual(TennisLogik.uebersicht(profil("  ", "")), "Noch keine Angaben")
    }

    /// Vom Vorstand anders geschrieben: lesbar wird normalisiert, sonst wie gespeichert.
    func testUebersichtFremdeSchreibweise() {
        XCTAssertEqual(TennisLogik.uebersicht(profil("14.5", nil)), "LK14,5")
    }

    func testPruefeNormalisiert() {
        XCTAssertEqual(Profil.tennisEingabePruefen(lk: " lk 14.5 ", nuligaId: " 12345678 "), .ok(lk: "LK14,5", nuligaId: "12345678"))
    }

    /// Leer geht als nil mit und loescht.
    func testPruefeLeer() {
        XCTAssertEqual(Profil.tennisEingabePruefen(lk: "", nuligaId: "  "), .ok(lk: nil, nuligaId: nil))
    }

    func testPruefeNuligaLaenge() {
        let genau = String(repeating: "1", count: 40)
        XCTAssertEqual(Profil.tennisEingabePruefen(lk: "", nuligaId: genau), .ok(lk: nil, nuligaId: genau))
        XCTAssertEqual(Profil.tennisEingabePruefen(lk: "", nuligaId: genau + "1"), .fehler(Profil.nuligaIdFehler))
    }

    func testEntwurf() {
        let e = TennisLogik.entwurf(profil("LK14,5", "123"))
        XCTAssertEqual(e.lk, "LK14,5")
        XCTAssertEqual(e.nuliga, "123")
        let leer = TennisLogik.entwurf(nil)
        XCTAssertEqual(leer.lk, "")
        XCTAssertEqual(leer.nuliga, "")
    }
}
