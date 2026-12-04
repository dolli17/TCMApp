import XCTest

/**
 * Ziehen zum Aktualisieren darf keinen Fehler zeigen. Der Tennisball ueber der
 * Liste darf die laufende Aktualisierung nicht abbrechen; ein abgebrochener
 * Aufruf wuerde als "Keine Verbindung zum Server" erscheinen.
 * Nur Konfiguration Lokal, nie Dev oder Prod.
 */
final class AktualisierenUITests: XCTestCase {
    func testHomeZiehenOhneFehler() throws {
        try pruefe(tab: "home", argumente: [])
    }

    func testGetraenkeZiehenOhneFehler() throws {
        try pruefe(tab: "verein", argumente: ["-TCMVerein", "getraenke"])
    }

    private func pruefe(tab: String, argumente: [String]) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-TCMTab", tab] + argumente
        app.launch()

        let fehler = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Verbindung zum Server'")).firstMatch
        // Erst laden lassen, dann zweimal ziehen.
        sleep(4)
        XCTAssertFalse(fehler.exists, "Schon vor dem Ziehen ein Fehler")
        for runde in 1...2 {
            let oben = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            let unten = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            oben.press(forDuration: 0.05, thenDragTo: unten)
            sleep(4)
            let bild = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            bild.name = "\(tab)-nach-ziehen-\(runde)"
            bild.lifetime = .keepAlways
            add(bild)
            XCTAssertFalse(fehler.exists, "Nach dem Ziehen (\(runde)) erscheint „Keine Verbindung zum Server“")
        }
    }
}
