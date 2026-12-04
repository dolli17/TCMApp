import XCTest

/**
 * Getraenke eintragen: die Leiste "Rückgängig" nimmt zurueck und verschwindet
 * sonst nach acht Sekunden von selbst. Traegt zweimal ein, nimmt das erste
 * Mal zurueck; das zweite Mal bleibt im lokalen Stack stehen.
 * Nur Konfiguration Lokal, nie Dev oder Prod.
 */
final class RueckgaengigUITests: XCTestCase {
    func testLeisteNimmtZurueckUndVerschwindet() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-TCMTab", "verein", "-TCMVerein", "getraenke", "-TCMVereinKorb"]
        app.launch()

        let eintragen = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Eintragen'")).firstMatch
        let rueckgaengig = app.buttons["Rückgängig"]

        // Erstes Mal: zuruecknehmen
        XCTAssertTrue(eintragen.waitForExistence(timeout: 20), "Korbleiste fehlt")
        eintragen.tap()
        XCTAssertTrue(rueckgaengig.waitForExistence(timeout: 15), "Leiste „Rückgängig“ fehlt")
        rueckgaengig.tap()
        XCTAssertTrue(app.staticTexts["Zurückgenommen."].waitForExistence(timeout: 10), "Zurücknehmen meldet nichts")
        XCTAssertFalse(rueckgaengig.exists, "Leiste bleibt nach dem Zurücknehmen stehen")

        // Zweites Mal: nach acht Sekunden ist die Leiste weg
        app.terminate()
        app.launch()
        XCTAssertTrue(eintragen.waitForExistence(timeout: 20), "Korbleiste fehlt")
        eintragen.tap()
        XCTAssertTrue(rueckgaengig.waitForExistence(timeout: 15), "Leiste „Rückgängig“ fehlt")
        let vorher = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        vorher.name = "mit-leiste"
        vorher.lifetime = .keepAlways
        add(vorher)
        let weg = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: rueckgaengig)
        XCTAssertEqual(XCTWaiter().wait(for: [weg], timeout: 12), .completed, "Leiste verschwindet nicht nach acht Sekunden")
        let bild = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        bild.name = "nach-acht-sekunden"
        bild.lifetime = .keepAlways
        add(bild)
    }
}
