import XCTest
@testable import TCMuckensturm

/// Die Weiche nach ich(): Zugang, Grund, offenes Onboarding.
final class StartLogikTests: XCTestCase {
    func testOhneSitzungZurAnmeldung() {
        XCTAssertEqual(StartLogik.ziel(angemeldet: false, ich: nil), .anmelden)
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: false, ich: Ich(zugang: true, grund: nil, onboardingOffen: false)),
            .anmelden
        )
    }

    func testMitZugangInDieTabs() {
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: true, ich: Ich(zugang: true, grund: nil, onboardingOffen: false)),
            .tabs
        )
    }

    func testOffenesOnboarding() {
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: true, ich: Ich(zugang: true, grund: nil, onboardingOffen: true)),
            .onboarding
        )
    }

    func testKeinZugangMitGrund() {
        for grund in ["geloescht", "gesperrt", "pausiert", "keine_person"] {
            XCTAssertEqual(
                StartLogik.ziel(angemeldet: true, ich: Ich(zugang: false, grund: grund, onboardingOffen: false)),
                .keinZugang(ZugangsGrund(rawValue: grund)!)
            )
        }
    }

    /// Kein Zugang schlaegt ein offenes Onboarding.
    func testKeinZugangVorOnboarding() {
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: true, ich: Ich(zugang: false, grund: "gesperrt", onboardingOffen: true)),
            .keinZugang(.gesperrt)
        )
    }

    func testUnbekannterGrund() {
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: true, ich: Ich(zugang: false, grund: "irgendwas", onboardingOffen: false)),
            .keinZugang(.unbekannt)
        )
        XCTAssertEqual(
            StartLogik.ziel(angemeldet: true, ich: Ich(zugang: false, grund: nil, onboardingOffen: false)),
            .keinZugang(.unbekannt)
        )
    }

    /// Faellt das Lesen aus, geht es in die Tabs - die Datenbank weist ein offenes Konto selbst ab.
    func testLesefehlerInDieTabs() {
        XCTAssertEqual(StartLogik.ziel(angemeldet: true, ich: nil), .tabs)
    }

    func testNachAbmeldenZurAnmeldung() {
        XCTAssertEqual(StartLogik.nachAbmelden(aktuell: .tabs), .anmelden)
        XCTAssertEqual(StartLogik.nachAbmelden(aktuell: .onboarding), .anmelden)
        XCTAssertEqual(StartLogik.nachAbmelden(aktuell: .laden), .anmelden)
    }

    func testKeinZugangBleibtNachAbmelden() {
        XCTAssertEqual(StartLogik.nachAbmelden(aktuell: .keinZugang(.geloescht)), .keinZugang(.geloescht))
    }

    func testIchLiestZugang() {
        let ich = IchLogik.ichLesen(Leser.parse(#"{"zugang":false,"grund":"geloescht","onboarding_offen":false}"#))
        XCTAssertEqual(StartLogik.ziel(angemeldet: true, ich: ich), .keinZugang(.geloescht))
        // Alte Gruende vor dem Umbau gelten als unbekannt.
        let alt = IchLogik.ichLesen(Leser.parse(#"{"zugang":false,"grund":"archiviert"}"#))
        XCTAssertEqual(StartLogik.ziel(angemeldet: true, ich: alt), .keinZugang(.unbekannt))
    }

    func testKeinZugangTexteWieInCore() {
        XCTAssertEqual(KeinZugang.titel, "Kein Zugang mehr")
        XCTAssertEqual(KeinZugang.text(.gesperrt), "Der Verein hat deinen Zugang gesperrt.")
        XCTAssertEqual(KeinZugang.text(.geloescht), "Dieses Konto wurde gelöscht.")
        XCTAssertNil(KeinZugang.kontakt(.pausiert))
        XCTAssertNotNil(KeinZugang.kontakt(.gesperrt))
        XCTAssertEqual(KeinZugang.text(.unbekannt), "Mit diesem Konto ist im Moment keine Anmeldung möglich.")
    }
}
