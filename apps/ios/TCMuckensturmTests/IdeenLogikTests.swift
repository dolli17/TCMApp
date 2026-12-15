import XCTest
@testable import TCMuckensturm

/// Ideen & Fehler ohne Oberflaeche: Texte, Datum und die optimistische Stimme (IdeenLogik).
final class IdeenLogikTests: XCTestCase {
    private func idee(_ id: String, stimmen: Int?, meine: Bool?) -> Idee {
        Idee(id: id, titel: "Titel \(id)", beschreibung: nil, angelegtAm: nil, stimmen: stimmen, meineStimme: meine, istEigene: false)
    }

    private lazy var liste = [idee("a", stimmen: 24, meine: true), idee("b", stimmen: 18, meine: false)]

    // MARK: - Modell

    func testBeispielLesen() throws {
        let ideen = try JSONDecoder().decode([Idee].self, from: Beispiel.daten("ideen"))
        XCTAssertEqual(ideen.count, 3)
        XCTAssertEqual(ideen[0].titel, "Warteliste für ausgebuchte Plätze")
        XCTAssertEqual(ideen[0].stimmen, 24)
        XCTAssertEqual(ideen[0].meineStimme, true)
        XCTAssertEqual(ideen[0].istEigene, false)
        // Ohne Beschreibung (null) bleibt das Feld leer.
        XCTAssertNil(ideen[2].beschreibung)
        XCTAssertEqual(ideen[2].istEigene, true)
    }

    /// Fehlende Felder brechen das Lesen nicht (app-api.md, "Nullbarkeit").
    func testNurKennung() throws {
        let ideen = try JSONDecoder().decode([Idee].self, from: Data(#"[{"id":"x"}]"#.utf8))
        XCTAssertEqual(ideen, [Idee(id: "x")])
    }

    // MARK: - Optimistische Stimme

    func testStimmeGeben() {
        let neu = IdeenLogik.stimmeGeben(liste, id: "b", dafuer: true)
        XCTAssertEqual(neu[1].meineStimme, true)
        XCTAssertEqual(neu[1].stimmen, 19)
        XCTAssertEqual(neu[0], liste[0], "Andere Ideen bleiben")
    }

    func testStimmeZuruecknehmen() {
        let neu = IdeenLogik.stimmeGeben(liste, id: "a", dafuer: false)
        XCTAssertEqual(neu[0].meineStimme, false)
        XCTAssertEqual(neu[0].stimmen, 23)
    }

    /// Steht die Stimme schon so, zaehlt nichts doppelt; die Zahl faellt nie unter null.
    func testStimmeOhneWechselUndNieNegativ() {
        XCTAssertEqual(IdeenLogik.stimmeGeben(liste, id: "a", dafuer: true), liste)
        let leer = [idee("c", stimmen: nil, meine: true)]
        XCTAssertEqual(IdeenLogik.stimmeGeben(leer, id: "c", dafuer: false)[0].stimmen, 0)
        XCTAssertEqual(IdeenLogik.stimmeGeben([idee("d", stimmen: nil, meine: nil)], id: "d", dafuer: true)[0].stimmen, 1)
    }

    /// Die Zahl der Datenbank gilt; eine Ablehnung stellt den alten Stand her.
    func testBestaetigenUndZuruecksetzen() {
        let optimistisch = IdeenLogik.stimmeGeben(liste, id: "b", dafuer: true)
        let bestaetigt = IdeenLogik.zahlSetzen(optimistisch, id: "b", zahl: 21, dafuer: true)
        XCTAssertEqual(bestaetigt[1].stimmen, 21)
        XCTAssertEqual(bestaetigt[1].meineStimme, true)
        // Inzwischen neu geladen: die Liste zeigt noch den Stand vor der Stimme. Zahl und Herz kommen mit der Antwort.
        let nachgeladen = IdeenLogik.zahlSetzen(liste, id: "b", zahl: 19, dafuer: true)
        XCTAssertEqual(nachgeladen[1].stimmen, 19)
        XCTAssertEqual(nachgeladen[1].meineStimme, true)
        XCTAssertEqual(IdeenLogik.zahlSetzen(liste, id: "a", zahl: 23, dafuer: false)[0].meineStimme, false)
        XCTAssertEqual(nachgeladen[0], liste[0], "Andere Ideen bleiben")
        let zurueck = IdeenLogik.zuruecksetzen(optimistisch, alt: liste[1])
        XCTAssertEqual(zurueck, liste)
    }

    // MARK: - Texte

    func testTexteFolgenDerArt() {
        XCTAssertEqual(IdeenLogik.blattTitel(.idee), "Idee vorschlagen")
        XCTAssertEqual(IdeenLogik.blattTitel(.fehler), "Fehler melden")
        XCTAssertEqual(IdeenLogik.sendenKnopf(.idee), "Idee senden")
        XCTAssertEqual(IdeenLogik.sendenKnopf(.fehler), "Fehler senden")
        XCTAssertEqual(IdeenLogik.danke(.idee), "Danke, deine Idee steht jetzt in der Liste.")
        XCTAssertEqual(IdeenLogik.danke(.fehler), "Danke, dein Fehler ist beim Vorstand angekommen.")
        // Gleich in iOS, Android und Web (TCM-99).
        XCTAssertEqual(IdeenLogik.titelPlatzhalter(.idee), "Kurz, worum es geht")
        XCTAssertEqual(IdeenLogik.titelPlatzhalter(.fehler), "Kurz, was nicht geht")
        XCTAssertEqual(IdeenLogik.beschreibungPlatzhalter(.idee), "Was wünschst du dir, und wobei würde es dir helfen?")
        XCTAssertEqual(IdeenLogik.beschreibungPlatzhalter(.fehler), "Was hast du gemacht, und was ist passiert?")
    }

    func testTitelPflicht() {
        XCTAssertFalse(IdeenLogik.kannSenden(titel: ""))
        XCTAssertFalse(IdeenLogik.kannSenden(titel: "  \n "))
        // Zu kurz ist Sache der Datenbank, nicht der App.
        XCTAssertTrue(IdeenLogik.kannSenden(titel: "a"))
    }

    func testDatumInBerlin() {
        XCTAssertEqual(IdeenLogik.datum("2026-12-11T09:00:00+00:00"), "11.12.2026")
        // 23:30 UTC ist in Berlin schon der naechste Tag.
        XCTAssertEqual(IdeenLogik.datum("2026-12-10T23:30:00+00:00"), "11.12.2026")
        XCTAssertNil(IdeenLogik.datum(nil))
        XCTAssertNil(IdeenLogik.datum("kein Datum"))
    }

    func testHerzLabel() {
        XCTAssertEqual(IdeenLogik.herzLabel(dafuer: false, zahl: 1), "Dafür stimmen, 1 Herz")
        XCTAssertEqual(IdeenLogik.herzLabel(dafuer: true, zahl: 24), "Dafür gestimmt, 24 Herzen")
        XCTAssertEqual(IdeenLogik.herzLabel(dafuer: false, zahl: 0), "Dafür stimmen, 0 Herzen")
    }
}
