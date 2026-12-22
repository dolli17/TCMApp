import XCTest

/**
 * Abmelden und direkt wieder anmelden. Bilder als Anhaenge des Testlaufs.
 *
 * Braucht den lokalen Stack mit dem Seed-Konto (TCM_EMAIL, TCM_PASSWORT wie
 * in LokalAnmeldenUITests). Meldet ab und wieder an; schreibt sonst nichts.
 * Nur Konfiguration Lokal, nie Dev oder Prod.
 */
final class AnimationenUITests: XCTestCase {
    func testAbmeldenUndDirektAnmelden() throws {
        continueAfterFailure = false
        let umgebung = ProcessInfo.processInfo.environment
        let email = umgebung["TCM_EMAIL"] ?? "mitglied@tcm.local"
        let passwort = umgebung["TCM_PASSWORT"] ?? "tcm-lokal-2026"
        let app = XCUIApplication()
        app.launchArguments += ["-TCMTab", "konto"]
        app.launch()

        let feld = app.textFields["E-Mail"]
        if !feld.waitForExistence(timeout: 8) {
            // Angemeldet: im Konto ganz unten abmelden.
            let abmelden = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Abmelden'")).firstMatch
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "Konto erscheint nicht")
            for _ in 0..<10 where !(abmelden.exists && abmelden.isHittable) { app.swipeUp() }
            abmelden.tap()
            let wirklich = app.alerts.buttons["Abmelden"].firstMatch
            XCTAssertTrue(wirklich.waitForExistence(timeout: 5), "Rückfrage fehlt")
            wirklich.tap()
            XCTAssertTrue(feld.waitForExistence(timeout: 15), "Anmeldung erscheint nach dem Abmelden nicht")
        }
        foto("anmeldung")

        feld.tap()
        feld.typeText(email)
        let geheim = app.secureTextFields["Passwort"]
        geheim.tap()
        geheim.typeText(passwort)
        app.buttons["Anmelden"].firstMatch.tap()

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "Die Anmeldung soll direkt in die App führen")
        foto("nach-anmeldung")
    }

    private func foto(_ name: String) {
        let anhang = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        anhang.name = name
        anhang.lifetime = .keepAlways
        add(anhang)
    }
}
