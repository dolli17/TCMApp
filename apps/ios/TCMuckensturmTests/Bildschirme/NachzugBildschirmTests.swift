import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Was sich mit Teil 22 (docs/umbau/22-apps-nachzug.md) sichtbar aendert,
 * hell und dunkel: Getraenke mit Minuten (N-b), das eigene Mandat in
 * Abrechnung und Bankverbindung (N-c, N-d) und das Mandat im Onboarding (N-d).
 */
final class NachzugBildschirmTests: BildschirmTestfall {
    @MainActor
    private func sitzung(_ a: Attrappe) async -> Sitzung {
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    @MainActor
    private func konto(_ s: Sitzung, pfad: [KontoZiel]) -> some View {
        let zustand = KontoZustand()
        zustand.pfad = pfad
        return KontoBildschirm().environment(zustand).environment(s)
    }

    // MARK: - N-c, N-d Mandat

    /// Die eigene Abrechnung zeigt das eigene Mandat, keinen Zahler.
    func testAbrechnungEigeneOhneZahler() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        let s = await sitzung(a)
        await pruefe("nachzug-abrechnung", schemata: [.hell], erwartet: ["Abrechnung", "Mandat aktiv · IBAN •••• 0007"], nicht: ["Zahlt "]) {
            konto(s, pfad: [.abrechnung])
        }
    }

    /// Ohne eigenes Mandat: der Satz aus N-d, und kein „dein SEPA-Mandat“ unter den Posten.
    func testAbrechnungEigeneOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        let s = await sitzung(a)
        await pruefe("nachzug-abrechnung-ohne-mandat", schemata: [.hell], erwartet: [KontoLogik.mandatFehlt], nicht: ["dein SEPA-Mandat"]) {
            konto(s, pfad: [.abrechnung])
        }
    }

    /// Ohne aktives eigenes Mandat: der neue Satz statt des alten.
    func testBankOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        let s = await sitzung(a)
        await pruefe("nachzug-bank-ohne-mandat", erwartet: [KontoLogik.mandatFehlt], nicht: ["Es liegt noch kein SEPA-Mandat vor"]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Mit eigenem aktiven Mandat: die Bankdaten wie bisher.
    func testBankMitMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        let s = await sitzung(a)
        await pruefe("nachzug-bank-mandat", schemata: [.hell], erwartet: ["Mandat aktiv", "•••• •••• •••• 0007"], nicht: [KontoLogik.mandatFehlt]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    // MARK: - N-d Onboarding

    /// moeglich = false (Glaeubigerdaten fehlen): derselbe neue Satz, der alte entfaellt.
    func testOnboardingMandatNichtMoeglich() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: Beispiel.objekt("mein_onboarding-offen") { o in
            o["schritte"] = (o["schritte"] as? [[String: Any]] ?? []).map { s in
                var s = s
                let vorher = ["passwort", "stammdaten", "rechtliches", "notfallkontakt"]
                s["erledigt"] = vorher.contains(s["schluessel"] as? String ?? "")
                if s["schluessel"] as? String == "mandat" { s["pflicht"] = true }
                return s
            }
            var m = o["mandat_vorschau"] as! [String: Any]
            m["moeglich"] = false
            o["mandat_vorschau"] = m
        })
        await pruefe(
            "nachzug-onboarding-mandat-nicht-moeglich", schemata: [.hell],
            erwartet: [Onboarding.titel[.mandat]!, OnboardingLogik.mandatFehlt], nicht: ["IBAN", "Gläubigerdaten"]
        ) {
            OnboardingBildschirm().environment(a.sitzung())
        }
    }

    // MARK: - N-b Getraenke

    /// Die Monatsseite nennt die Minuten aus getraenkekarte.storno_minuten.
    func testGetraenkeMitMinuten() async {
        let a = Attrappe()
        await pruefe("nachzug-getraenke-minuten", erwartet: ["Wasser still"], danach: { b in
            XCTAssertTrue(b.tippe("Summe diesen Monat", genau: false), "Monatszeile nicht gefunden: \(b.texte())")
            await b.rolle()
            let fehlt = await b.warteAuf(["Eine Entnahme lässt sich 15 Minuten lang selbst zurücknehmen. Danach hilft der Vorstand weiter."])
            XCTAssertEqual(fehlt, [])
        }) {
            VereinBildschirm().environment(VereinZustand()).environment(a.sitzung())
        }
    }
}
