import XCTest

/**
 * Wischen vom linken Rand blaettert zurueck, auch wo die Seite den
 * Standard-Zurueckknopf durch einen eigenen runden ersetzt.
 * Ohne Sitzung an "Passwort vergessen", mit Sitzung an Konto > Einstellungen.
 * Nur Konfiguration Lokal; schreibt nichts.
 */
final class ZurueckWischenUITests: XCTestCase {
    func testRandWischenBlaettertZurueck() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-TCMTab", "konto", "-TCMKontoRollen", "einstellungen"]
        app.launch()

        let email = app.textFields["E-Mail"]
        let zurueck = app.buttons["Zurück"].firstMatch
        if email.waitForExistence(timeout: 8) {
            app.buttons["Passwort vergessen?"].firstMatch.tap()
        }
        XCTAssertTrue(zurueck.waitForExistence(timeout: 30), "Keine Seite mit Zurückknopf")
        foto("vor-dem-wischen")

        // Vom linken Rand nach rechts wischen
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5))
        let ziel = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: ziel)

        let weg = NSPredicate(format: "exists == false")
        let erwartung = expectation(for: weg, evaluatedWith: zurueck)
        let ok = XCTWaiter().wait(for: [erwartung], timeout: 5) == .completed
        foto("nach-dem-wischen")
        XCTAssertTrue(ok, "Wischen vom Rand blättert nicht zurück")
    }

    private func foto(_ name: String) {
        let anhang = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        anhang.name = name
        anhang.lifetime = .keepAlways
        add(anhang)
    }
}
