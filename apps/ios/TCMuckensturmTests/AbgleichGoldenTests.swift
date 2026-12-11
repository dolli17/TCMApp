import XCTest
@testable import TCMuckensturm

/**
 * Teil 24 (Y-a bis Y-c): Funktionen, die die App bisher nur mit eigenen
 * Faellen prueft, gegen jeden Fall von packages/core/golden/<funktion>.json.
 * Die Eingaben liest JSONSerialization, weil sie null enthalten koennen.
 */
final class AbgleichGoldenTests: XCTestCase {
    private func faelle(_ datei: String) throws -> [(name: String, input: [String: Any], output: Any)] {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: datei, withExtension: "json", subdirectory: "golden"),
            "\(datei).json fehlt im Testbundle"
        )
        let liste = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]], datei)
        XCTAssertFalse(liste.isEmpty, datei)
        return try liste.map { f in
            (try XCTUnwrap(f["name"] as? String), try XCTUnwrap(f["input"] as? [String: Any]), f["output"] as Any)
        }
    }

    /// Y-a: der Hinweis unter "Zuletzt" (entnahmeStornoHinweis), aus den Minuten der Karte.
    func testEntnahmeStornoHinweis() throws {
        for f in try faelle("entnahmeStornoHinweis") {
            let minuten = f.input["minuten"] as? Int
            XCTAssertEqual(VereinLogik.stornoHinweis(minuten: minuten), f.output as? String, f.name)
            // Dieselbe Regel ueber die Karte, wie die Getraenke-Ansicht sie aufruft.
            let karte = [Getraenk(id: "a", stornoMinuten: minuten)]
            XCTAssertEqual(VereinLogik.stornoHinweis(karte), f.output as? String, f.name)
        }
    }

    /// Y-c: die Marke einer Veranstaltung der Vertretenen (eventFuerText).
    func testEventFuerText() throws {
        for f in try faelle("eventFuerText") {
            let fuer = try XCTUnwrap(f.input["fuer"] as? [[String: Any]], f.name).map {
                (vorname: $0["vorname"] as? String ?? "", stand: $0["stand"] as? String)
            }
            XCTAssertEqual(Startseite.eventNamen(fuer), f.output as? String, f.name)
        }
    }

    /// Y-b: die Zeile "SEPA-Lastschrift" der eigenen Abrechnung (mandatZeile); haelt zugleich
    /// die Tabelle der Mandatsstaende (KontoLogik.mandatsstand) fest.
    func testMandatZeile() throws {
        for f in try faelle("mandatZeile") {
            var mandat: [String: Any] = ["mandat": NSNull()]
            if let m = f.input["mandat"] as? [String: Any] {
                // mein_mandat liefert mehr Spalten; fuer die Zeile zaehlen nur stand und iban_ende.
                mandat["mandat"] = m.merging(["id": "m1", "referenz": "R-1", "erteilt_am": "2024-03-01"]) { a, _ in a }
            }
            let json = String(decoding: try JSONSerialization.data(withJSONObject: mandat), as: UTF8.self)
            let gelesen = Abrechnung.meinMandatLesen(Leser.parse(json))
            XCTAssertEqual(
                KontoLogik.abrechnungSepa(eigene: true, mandat: .wert(gelesen), beitrag: .wert(nil)),
                f.output as? String,
                f.name
            )
        }
    }
}
