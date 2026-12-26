import Foundation
import Supabase
import XCTest
@testable import TCMuckensturm

/// Dieselben Faelle wie packages/core/src/anmeldefehler.test.ts.
final class AnmeldefehlerTests: XCTestCase {
    private func text(_ form: AuthFehlerForm?) -> String { Anmeldefehler.anmeldeFehlerText(form) }

    func testFalscheDatenBleibenEinSatz() {
        XCTAssertEqual(text(AuthFehlerForm(code: "invalid_credentials", status: 400)), Anmeldefehler.anmeldedatenFalsch)
        XCTAssertEqual(text(nil), Anmeldefehler.anmeldedatenFalsch)
        XCTAssertEqual(text(AuthFehlerForm(code: "user_not_found", status: 400)), Anmeldefehler.anmeldedatenFalsch)
    }

    func testFehlendeVerbindung() {
        XCTAssertEqual(text(AuthFehlerForm(status: 0, ohneAntwort: true)), Anmeldefehler.verbindung)
        // Auch nur am Text erkannt
        XCTAssertEqual(text(AuthFehlerForm(nachricht: "TypeError: fetch failed")), Anmeldefehler.verbindung)
    }

    func testServerfehlerIstKeinFalschesPasswort() {
        XCTAssertEqual(text(AuthFehlerForm(status: 503, ohneAntwort: true)), Anmeldefehler.server)
        XCTAssertEqual(text(AuthFehlerForm(status: 500, nachricht: "boom")), Anmeldefehler.server)
    }

    func testZuVieleVersuche() {
        XCTAssertEqual(text(AuthFehlerForm(code: "over_request_rate_limit", status: 429)), Anmeldefehler.zuVieleVersuche)
        XCTAssertEqual(text(AuthFehlerForm(status: 429)), Anmeldefehler.zuVieleVersuche)
        XCTAssertEqual(text(AuthFehlerForm(code: "over_email_send_rate_limit", status: 400)), Anmeldefehler.zuVieleVersuche)
    }

    func testGesperrtUndNichtBestaetigt() {
        XCTAssertEqual(text(AuthFehlerForm(code: "user_banned", status: 400)), Anmeldefehler.gesperrt)
        XCTAssertEqual(text(AuthFehlerForm(code: "email_not_confirmed", status: 400)), Anmeldefehler.nichtBestaetigt)
    }

    func testTexteWieInCore() {
        XCTAssertEqual(Anmeldefehler.anmeldedatenFalsch, "E-Mail-Adresse oder Passwort stimmt nicht.")
        XCTAssertEqual(
            Anmeldefehler.verbindung,
            "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut."
        )
    }

    // MARK: Swift-Fehler -> Form

    func testURLErrorOhneNetz() {
        let form = AuthFehlerForm.aus(URLError(.notConnectedToInternet))
        XCTAssertTrue(form.ohneAntwort)
        XCTAssertEqual(text(form), Anmeldefehler.verbindung)
    }

    func testURLErrorZeitueberschreitung() {
        XCTAssertEqual(text(.aus(URLError(.timedOut))), Anmeldefehler.verbindung)
    }

    func testAuthApiFehlerTraegtCodeUndStatus() throws {
        let antwort = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://beispiel.supabase.co/auth/v1/token")!,
            statusCode: 429, httpVersion: nil, headerFields: nil
        ))
        let fehler = AuthError.api(
            message: "Request rate limit reached",
            errorCode: .overRequestRateLimit,
            underlyingData: Data(),
            underlyingResponse: antwort
        )
        let form = AuthFehlerForm.aus(fehler)
        XCTAssertEqual(form.code, "over_request_rate_limit")
        XCTAssertEqual(form.status, 429)
        XCTAssertEqual(text(form), Anmeldefehler.zuVieleVersuche)
    }

    func testAuthApiFalschesPasswort() throws {
        let antwort = try XCTUnwrap(HTTPURLResponse(
            url: URL(string: "https://beispiel.supabase.co/auth/v1/token")!,
            statusCode: 400, httpVersion: nil, headerFields: nil
        ))
        let fehler = AuthError.api(
            message: "Invalid login credentials",
            errorCode: .invalidCredentials,
            underlyingData: Data(),
            underlyingResponse: antwort
        )
        XCTAssertEqual(text(.aus(fehler)), Anmeldefehler.anmeldedatenFalsch)
    }

    func testUnbekannterFehlerIstFalscheDaten() {
        struct Irgendwas: Error {}
        XCTAssertEqual(text(.aus(Irgendwas())), Anmeldefehler.anmeldedatenFalsch)
    }

    // MARK: - passwortFehlerText (wie packages/core/src/anmeldefehler.test.ts)

    func testPasswortFehlerBekannteFaelle() {
        XCTAssertTrue(Anmeldefehler.passwortFehlerText(AuthFehlerForm(code: "same_password", status: 422)).contains("unterscheiden"))
        XCTAssertTrue(Anmeldefehler.passwortFehlerText(AuthFehlerForm(code: "weak_password", status: 422)).contains("zu schwach"))
        XCTAssertEqual(Anmeldefehler.passwortFehlerText(AuthFehlerForm(status: 429)), Anmeldefehler.zuVieleVersuche)
        XCTAssertEqual(
            Anmeldefehler.passwortFehlerText(AuthFehlerForm(status: 0, ohneAntwort: true)),
            Anmeldefehler.verbindung
        )
        XCTAssertTrue(Anmeldefehler.passwortFehlerText(AuthFehlerForm(status: 401)).contains("abgelaufen"))
        XCTAssertTrue(Anmeldefehler.passwortFehlerText(.aus(AuthError.sessionMissing)).contains("abgelaufen"))
        // Im Konto gibt es keinen Link: dort heisst es neu anmelden.
        XCTAssertEqual(Anmeldefehler.passwortFehlerText(AuthFehlerForm(status: 401), imKonto: true), Anmeldefehler.neuAnmelden)
        XCTAssertEqual(
            Anmeldefehler.passwortFehlerText(AuthFehlerForm(code: "session_not_found", status: 403), imKonto: true),
            Anmeldefehler.neuAnmelden
        )
        XCTAssertEqual(Anmeldefehler.passwortFehlerText(.aus(AuthError.sessionMissing), imKonto: true), Anmeldefehler.neuAnmelden)
        XCTAssertTrue(Anmeldefehler.passwortFehlerText(AuthFehlerForm(code: "weak_password", status: 422), imKonto: true).contains("zu schwach"))
    }

    func testPasswortFehlerOhneEnglischenRohtext() {
        let text = Anmeldefehler.passwortFehlerText(
            AuthFehlerForm(code: "unexpected_failure", status: 400, nachricht: "Something broke")
        )
        XCTAssertFalse(text.contains("Something"))
    }

    // MARK: - Absage: nein oder keine Antwort

    private func absage(status: Int, _ code: ErrorCode = .init("x"), _ inhalt: String = "") -> Absage {
        Absage(AuthError.api(
            message: "x", errorCode: code, underlyingData: Data(inhalt.utf8),
            underlyingResponse: HTTPURLResponse(url: URL(string: "http://127.0.0.1")!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )) { _ in "Nein" }
    }

    /// Auth hat geantwortet: Es gilt sein Grund.
    func testServerSagtNein() {
        for status in [400, 401, 403, 422, 429, 500, 501] {
            XCTAssertEqual(absage(status: status), Absage(text: "Nein", ohneAntwort: false), "\(status)")
        }
        XCTAssertFalse(Absage(AuthError.sessionMissing) { _ in "Nein" }.ohneAntwort)
    }

    /// Die Aktion kann trotzdem angekommen sein, auch wenn nur ein Gateway antwortet oder die Antwort nicht zu lesen ist.
    func testAntwortFehlt() {
        struct Unlesbar: Error {}
        for fehler: any Error in [URLError(.timedOut), URLError(.notConnectedToInternet), URLError(.badServerResponse), Unlesbar()] {
            XCTAssertEqual(Absage(fehler) { _ in "Nein" }, Absage(text: Anmeldefehler.verbindung, ohneAntwort: true), "\(fehler)")
        }
        for status in [502, 503, 504, 520, 522, 530, 544] {
            XCTAssertEqual(absage(status: status), Absage(text: Anmeldefehler.server, ohneAntwort: true), "\(status)")
        }
        XCTAssertTrue(absage(status: 408).ohneAntwort)
    }

    /// Was supabase-swift nicht lesen kann, nennt es `unexpected_failure`. So heisst aber auch ein Fehler von Auth selbst.
    func testNurJsonKommtVonAuth() {
        for status in [403, 500] {
            for inhalt in ["<html><body>Forbidden</body></html>", "", "null", "[]", "\"Forbidden\""] {
                XCTAssertTrue(absage(status: status, .unexpectedFailure, inhalt).ohneAntwort, "\(status) \(inhalt)")
            }
            for inhalt in [#"{"code":"unexpected_failure","message":"x"}"#, #"{"code":\#(status),"msg":"x"}"#] {
                XCTAssertEqual(absage(status: status, .unexpectedFailure, inhalt), Absage(text: "Nein", ohneAntwort: false), "\(status) \(inhalt)")
            }
        }
    }
}
