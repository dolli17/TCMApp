import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * "Mandat erteilen" samt Freischaltung (OnboardingServerAblaufTest in apps/android). `mandat_erteilen` legt bei jedem
 * Aufruf ein neues Mandat an und widerruft das alte: Deshalb zaehlt hier vor allem, wie oft es hinausgeht.
 */
final class OnboardingMandatTests: BildschirmTestfall {
    private nonisolated static let knopf = "Mandat erteilen"
    private nonisolated static let iban = "DE89370400440532013000"
    private nonisolated static let zustimmung = "Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis."
    private nonisolated static let kennung = #""c0000000-0000-4000-8000-000000000009""#
    private nonisolated static let html = "<html><body>Wartung</body></html>"

    private let a = Attrappe()
    private lazy var s = a.sitzung()

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        stand(mandat: false)
        // Die Datenbank: Ab hier nennt mein_onboarding das Mandat.
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .json(Self.kennung) }
        a.setze("onboarding_abschliessen", json: #""2026-12-28T10:00:00+00:00""#)
    }

    // MARK: Hilfen

    /// Alles vor dem Mandat ist erledigt.
    private nonisolated static func onboarding(mandat: Bool, text: String? = nil) -> String {
        Beispiel.objekt("mein_onboarding-offen") { o in
            let davor = ["passwort", "stammdaten", "rechtliches", "notfallkontakt"] + (mandat ? ["mandat"] : [])
            o["schritte"] = (o["schritte"] as! [[String: Any]]).map {
                var s = $0
                s["erledigt"] = davor.contains(s["schluessel"] as! String)
                return s
            }
            if let text {
                var m = o["mandat_vorschau"] as! [String: Any]
                m["mandatstext"] = text
                o["mandat_vorschau"] = m
            }
        }
    }

    private nonisolated static func stand(_ a: Attrappe, mandat: Bool, text: String? = nil) {
        a.setze("mein_onboarding", json: onboarding(mandat: mandat, text: text))
    }

    private func stand(mandat: Bool, text: String? = nil) { Self.stand(a, mandat: mandat, text: text) }

    private var mandate: Int { a.aufrufe("mandat_erteilen").count }

    private func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    private func erreicht(_ was: String, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(bis: bedingung)
        XCTAssertTrue(da, "\(was): \(buehne.texte())", line: line)
    }

    /// Bis der Schritt fertig ausgefuellt dasteht.
    private func ausgefuellt(iban: String = iban) async {
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Formular") { self.buehne.enthaelt("IBAN") }
        for (text, feld) in [("Eva Beispiel", "Kontoinhaber"), (iban, "IBAN")] {
            let da = await buehne.tippeText(text, feld: feld)
            XCTAssertTrue(da, feld)
        }
        await stimmeZu()
    }

    private func stimmeZu() async {
        XCTAssertTrue(buehne.tippe(Self.zustimmung))
        await erreicht("Zugestimmt") { self.zugestimmt && self.frei(Self.knopf) }
    }

    private var zugestimmt: Bool { buehne.knoten().contains { $0.label == Self.zustimmung && $0.merkmale.contains(.selected) } }

    /// Der Knopf, wie er gerade heisst, sobald er etwas annimmt.
    private func tippeNochmal() async {
        let namen = [Self.knopf, "Erneut versuchen", "Weiter"]
        await erreicht("Knopf ist frei") { namen.contains(where: self.frei) }
        XCTAssertTrue(buehne.tippe(namen.first(where: frei) ?? Self.knopf))
    }

    /// Nichts ist mehr unterwegs, und der Knopf nimmt wieder etwas an.
    private func ruhe() async {
        await erreicht("Ergebnis") { !self.haptik.isEmpty || !self.angesagt.isEmpty || self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        await buehne.atme(0.8)
    }

    // MARK: Nie ein zweites Mandat

    /// Das Mandat steht, erst danach bricht es ab. Der naechste Tipp holt nur den Rest nach.
    func testNachDemMandatHoltDerNaechsteTippNurDenRest() async {
        a.setze("mandat_erteilen") { [unowned a] _ in
            a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet))
            return .json(Self.kennung)
        }
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertEqual(mandate, 1)
        XCTAssertTrue(a.aufrufe("onboarding_abschliessen").isEmpty)

        stand(mandat: true)
        await tippeNochmal()
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1, "Das gerade erteilte Mandat bleibt.")
        XCTAssertEqual(a.aufrufe("onboarding_abschliessen").count, 1)
    }

    /// Das Mandat kam an, nur die Antwort nicht. Die App laedt neu und sieht es.
    func testOhneAntwortEntscheidetDerNeueStand() async {
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .netzfehler(.timedOut) }
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
    }

    /// Eine Seite von davor mit Status 200 ist keine Antwort der Datenbank.
    func testHtmlGiltNichtAlsMandat() async {
        a.setze("mandat_erteilen", json: Self.html)
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.freigeschaltetTitel), "\(buehne.texte())")
        XCTAssertTrue(a.aufrufe("onboarding_abschliessen").isEmpty)
        XCTAssertTrue(buehne.enthaelt(OnboardingLogik.mandatOffen), "\(buehne.texte())")
    }

    func testHtmlGiltNichtAlsFreischaltung() async {
        a.setze("onboarding_abschliessen", json: Self.html)
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.freigeschaltetTitel), "\(buehne.texte())")
        a.setze("onboarding_abschliessen", json: #""2026-12-28T10:00:00+00:00""#)
        await tippeNochmal()
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
    }

    func testDoppeltipp() async {
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        buehne.tippe(Self.knopf)
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
        XCTAssertEqual(a.aufrufe("onboarding_abschliessen").count, 1)
    }

    /// Inzwischen im Web erteilt: Die App ersetzt es nicht.
    func testVorDemSendenSiehtDieAppNach() async {
        await ausgefuellt()
        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertEqual(mandate, 0)
    }

    /// Ohne brauchbare Antwort ist nicht nachgesehen, und dann geht nichts hinaus.
    func testOhneNachsehenGehtNichtsHinaus() async {
        let faelle: [(String, Attrappe.Antwort)] = [
            ("keine Person", .json("{}")), ("null", .json("null")), ("HTML", .json(Self.html)), ("kein Netz", .netzfehler(.notConnectedToInternet)),
            ("leere Person", .json(Beispiel.objekt("mein_onboarding-offen") { $0["person_id"] = NSNull() })),
        ]
        await ausgefuellt()
        for (fall, antwort) in faelle {
            a.setze("mein_onboarding", antwort)
            let bisher = haptik.count
            await tippeNochmal()
            await erreicht(fall) { self.haptik.count > bisher }
            await buehne.atme(0.8)
            XCTAssertEqual(mandate, 0, fall)
            XCTAssertTrue(buehne.enthaelt("IBAN"), "\(fall): \(buehne.texte())")
        }
    }
}
