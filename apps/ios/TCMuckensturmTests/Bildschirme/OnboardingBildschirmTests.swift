import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Der Onboarding-Assistent Schritt fuer Schritt (OnboardingBildfotoTest in apps/android).
final class OnboardingBildschirmTests: BildschirmTestfall {
    /// mein_onboarding-offen (packages/core/src/beispiele), bei dem alles vor `schritt` erledigt ist - der Assistent steht dann dort.
    private func zustand(bis schritt: OnboardingSchrittKey, _ aendern: ((inout [String: Any]) -> Void)? = nil) -> String {
        Beispiel.objekt("mein_onboarding-offen") { o in
            let reihenfolge = OnboardingSchrittKey.allCases.map(\.rawValue)
            let grenze = reihenfolge.firstIndex(of: schritt.rawValue)!
            o["schritte"] = (o["schritte"] as? [[String: Any]] ?? []).map { s in
                var s = s
                s["erledigt"] = (reihenfolge.firstIndex(of: s["schluessel"] as? String ?? "") ?? 99) < grenze
                // Der gezeigte Schritt ist Pflicht, sonst springt der Assistent zum naechsten Pflichtschritt.
                if s["schluessel"] as? String == schritt.rawValue { s["pflicht"] = true }
                return s
            }
            aendern?(&o)
        }
    }

    private func assistent(_ a: Attrappe) -> some View {
        OnboardingBildschirm().environment(a.sitzung())
    }

    private func titel(_ key: OnboardingSchrittKey) -> String { Onboarding.titel[key]! }

    func testPasswort() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .passwort))
        await pruefe("onboarding-passwort", schemata: [.hell], erwartet: [titel(.passwort), "Abmelden"]) { assistent(a) }
    }

    func testStammdaten() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .stammdaten))
        await pruefe("onboarding-stammdaten", erwartet: [titel(.stammdaten), "Noah", "Brandt", "Hauptstr. 15", "70374", "Stuttgart"]) {
            assistent(a)
        }
        XCTAssertEqual(Set(a.rpcs), ["mein_onboarding", "mein_profil", "meine_zustimmungen", "meine_merkmale"])
    }

    func testRechtliches() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .rechtliches))
        await pruefe("onboarding-rechtliches", erwartet: [titel(.rechtliches), "Satzung"]) { assistent(a) }
    }

    func testNotfallkontakt() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .notfallkontakt))
        await pruefe("onboarding-notfall", schemata: [.dunkel], erwartet: [titel(.notfallkontakt)]) { assistent(a) }
    }

    /// Der Mandatstext kommt aus mandat_vorschau.
    func testMandat() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .mandat))
        await pruefe("onboarding-mandat", erwartet: [titel(.mandat), "DE13ZZZ00000012345", "IBAN"]) { assistent(a) }
    }

    /// Ein Kind erteilt sein Mandat selbst (TCM-129): Kontoinhaber ohne Vorschlag, der Hinweis
    /// darunter, und ohne Namen bleibt "Mandat erteilen" gesperrt.
    func testMandatKind() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .mandat) { o in
            o["minderjaehrig"] = true
            var m = o["mandat_vorschau"] as! [String: Any]
            m["inhaber"] = NSNull()
            o["mandat_vorschau"] = m
        })
        await pruefe(
            "onboarding-mandat-kind", schemata: [.hell], erwartet: [titel(.mandat), Mandatregeln.inhaberKindHinweis, "IBAN"],
            danach: { b in
                let knopf = b.knoten().last { $0.label == "Mandat erteilen" }
                XCTAssertNotNil(knopf)
                XCTAssertTrue(knopf?.merkmale.contains(.notEnabled) ?? false, "Ohne Kontoinhaber nicht abschickbar")
            }
        ) { assistent(a) }
    }

    /// Ohne Mandatstext: der Satz aus der Entscheidung vom 10.12.2026, kein Formular.
    func testMandatOhneText() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .mandat) { o in
            var m = o["mandat_vorschau"] as! [String: Any]
            m["mandatstext"] = NSNull()
            o["mandat_vorschau"] = m
        })
        await pruefe("onboarding-mandat-gesperrt", schemata: [.hell], erwartet: [titel(.mandat), OnboardingLogik.mandatFehlt], nicht: ["IBAN"]) {
            assistent(a)
        }
    }

    // MARK: - Die freiwilligen Schritte (nach der Freischaltung), direkt gerendert

    private func schritt(_ name: String, _ key: OnboardingSchrittKey, erwartet: [String], schemata: [Schema] = Schema.allCases) async throws {
        let a = Attrappe()
        let geladen = try await Onboardingdaten(client: a.client()).laden()
        let zustand = try XCTUnwrap(geladen)
        let titel = titel(key)
        await pruefe(name, schemata: schemata, erwartet: [titel] + erwartet) {
            let sitzung = a.sitzung()
            let k = OnboardingKontext(
                zustand: zustand, daten: Onboardingdaten(client: sitzung.client), weiter: { .erfolg("") }, zurueck: {},
                ueberspringen: { .erfolg("") }, letzter: key == .einstellungen
            )
            OnboardingRahmen(kicker: OnboardingLogik.kicker, titel: titel) {
                switch key {
                case .einwilligungen: SchrittEinwilligungen(k: k)
                case .tennis: SchrittTennis(k: k)
                default: SchrittEinstellungen(k: k)
                }
            }
            .environment(sitzung)
        }
    }

    /// Nach dem Mandat: "Dein Konto ist freigeschaltet." mit den freiwilligen Schritten (Entwurf OnbFrei).
    func testFreigeschaltet() async throws {
        let a = Attrappe()
        let geladen = try await Onboardingdaten(client: a.client()).laden()
        let zustand = try XCTUnwrap(geladen)
        let schritte = OnboardingLogik.freiwillige(zustand)
        XCTAssertEqual(schritte.map(\.key), [.einwilligungen, .tennis, .einstellungen])
        XCTAssertEqual(OnboardingLogik.nochSchritte(3), "Noch drei kurze Schritte")
        XCTAssertEqual(OnboardingLogik.nochSchritte(1), "Noch ein kurzer Schritt")
        await pruefe("onboarding-freigeschaltet", erwartet: [
            OnboardingLogik.freigeschaltetTitel, "Noch drei kurze Schritte", titel(.tennis), "LK und nuLiga-ID", "Weiter", "Überspringen",
        ]) {
            FreigeschaltetSeite(schritte: schritte, weiter: {}, oeffnen: { _ in }, ueberspringen: {})
        }
    }

    func testEinwilligungen() async throws {
        try await schritt("onboarding-einwilligungen", .einwilligungen, erwartet: ["Fotos und Veröffentlichung"], schemata: [.hell])
    }

    func testTennis() async throws {
        try await schritt("onboarding-tennis", .tennis, erwartet: [], schemata: [.dunkel])
    }

    func testEinstellungen() async throws {
        try await schritt("onboarding-einstellungen", .einstellungen, erwartet: [PushSchalter.titel])
    }

    // MARK: - Laden

    func testLadefehler() async {
        let a = Attrappe()
        a.setze("mein_onboarding", .fehler("P0001", "Dein Konto ist noch nicht eingerichtet."))
        await pruefe("onboarding-fehler", schemata: [.hell], erwartet: ["Das hat nicht geklappt", "Dein Konto ist noch nicht eingerichtet.", "Noch einmal"]) {
            assistent(a)
        }
    }

    func testLaedt() async {
        let a = Attrappe()
        a.allesHaengt()
        await pruefe("onboarding-laedt", schemata: [.hell], erwartet: [], nicht: ["Abmelden", "Noch einmal"]) { assistent(a) }
    }

    /// Schon abgeschlossen (oder kein Mitglied): der Assistent verlaesst sich selbst in die Tabs.
    func testAbgeschlossenFuehrtInDieTabs() async {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.objekt("ich") { $0["onboarding_offen"] = true })
        let sitzung = a.sitzung()
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        let da = await buehne.warte { sitzung.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(sitzung.ziel)")
    }
}
