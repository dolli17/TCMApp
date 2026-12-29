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

    func testPasswortFehlerWirdAngesagt() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .passwort))
        hoereMit()
        await pruefe("onboarding-passwort-fehler", schemata: [.hell], erwartet: [titel(.passwort), "Weiter"], danach: { b in
            for versuch in 1...2 {
                XCTAssertTrue(b.tippe("Weiter"))
                await b.warte { self.angesagt.count == versuch }
            }
            XCTAssertEqual(self.angesagt, [PasswortTexte.zuKurz, PasswortTexte.zuKurz])
        }) { assistent(a) }
    }

    func testStammdaten() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .stammdaten))
        await pruefe("onboarding-stammdaten", erwartet: [titel(.stammdaten), "Noah", "Brandt", "Hauptstr. 15", "70374", "Stuttgart"]) {
            assistent(a)
        }
        XCTAssertEqual(Set(a.rpcs), ["mein_onboarding", "mein_profil", "meine_zustimmungen", "meine_merkmale"])
    }

    /// Was die App selbst prueft, wird genauso je Versuch einmal angesagt.
    func testStammdatenFehlerWirdAngesagt() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .stammdaten))
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["strasse"] = NSNull() })
        hoereMit()
        await pruefe("onboarding-stammdaten-fehler", schemata: [.hell], erwartet: [titel(.stammdaten), "Brandt", "Weiter"], danach: { b in
            for versuch in 1...2 {
                XCTAssertTrue(b.tippe("Weiter"))
                await b.warte { self.angesagt.count == versuch }
            }
            XCTAssertEqual(self.angesagt, ["Straße fehlt.", "Straße fehlt."])
        }) { assistent(a) }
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

    /// Fehlt zum Namen die Nummer, steht der Fehler am Telefon, wird je Versuch einmal angesagt und geht weg, sobald sie da ist oder der Name wieder leer.
    func testNotfallkontaktFehlerAmTelefon() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .notfallkontakt))
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            for feld in ["notfall_name", "notfall_telefon", "notfall_beziehung"] { $0[feld] = NSNull() }
        })
        hoereMit()
        await pruefe("onboarding-notfall-fehler", schemata: [.hell], erwartet: [titel(.notfallkontakt), "Weiter"], danach: { b in
            @MainActor func fehler() -> Int { b.knoten().filter { $0.label == Profil.notfallPaarText }.count }
            let name = await b.tippeText("Eva", feld: "Name")
            XCTAssertTrue(name, "Feld Name")
            XCTAssertTrue(b.tippe("Weiter"))
            await b.warte { fehler() > 0 }
            XCTAssertEqual(fehler(), 1, "\(b.texte())")

            for _ in 1...3 { b.aktivesFeld?.deleteBackward() }
            let keins = await b.warte { fehler() == 0 }
            XCTAssertTrue(keins, "Beide leer: \(b.texte())")

            b.aktivesFeld?.insertText("Eva")
            await b.atme()
            for versuch in 2...3 {
                XCTAssertTrue(b.tippe("Weiter"))
                await b.warte { self.angesagt.count == versuch }
            }
            XCTAssertEqual(self.angesagt, Array(repeating: Profil.notfallPaarText, count: 3), "Je Versuch einmal angesagt")
            XCTAssertEqual(fehler(), 1, "\(b.texte())")
            let telefon = await b.tippeText(" ", feld: "Telefon")
            XCTAssertTrue(telefon, "Feld Telefon")
            await b.atme()
            XCTAssertEqual(fehler(), 1, "Ein Leerzeichen ist keine Nummer")
            b.aktivesFeld?.insertText("1")
            let beides = await b.warte { fehler() == 0 }
            XCTAssertTrue(beides, "Beide ausgefuellt: \(b.texte())")

            // Abgemeldet, bevor die Pruefung fertig ist.
            b.aktivesFeld?.deleteBackward()
            await b.atme()
            XCTAssertTrue(b.tippe("Weiter"))
            b.zeige(Text("Anmelden"))
            await b.atme(1)
            XCTAssertEqual(self.angesagt.count, 3, "Nach dem Verlassen")
        }) { assistent(a) }
    }

    /// Auf dem kleinen Geraet laegen Feld und Fehler unter der Leiste: Die Seite rollt, bis der Fehler zu sehen ist.
    func testFeldfehlerRolltInsBild() async {
        let faelle: [(OnboardingSchrittKey, leer: [String], feld: String, fehler: String)] = [
            (.notfallkontakt, ["notfall_telefon"], "Telefon", Profil.notfallPaarText),
            (.stammdaten, ["geburtsdatum"], "Geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben."),
            (.stammdaten, ["geschlecht"], "weiblich", "Bitte das Geschlecht wählen."),
        ]
        for (schritt, leer, feld, fehler) in faelle {
            let a = Attrappe()
            a.setze("mein_onboarding", json: zustand(bis: schritt))
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { p in
                p["notfall_name"] = "Eva"
                leer.forEach { p[$0] = NSNull() }
            })
            // So viel laesst die Tastatur auf dem kleinen Geraet.
            buehne.zeige(assistent(a).frame(width: 375, height: 364))
            await buehne.warteAuf(["Weiter"])
            func lage(_ text: String) -> CGRect { buehne.knoten().last { $0.label == text }?.objekt.accessibilityFrame ?? .null }
            XCTAssertGreaterThan(lage(feld).maxY, lage("Weiter").minY, "\(feld) ist schon zu sehen")
            XCTAssertTrue(buehne.tippe("Weiter"))
            let gerollt = await buehne.warte {
                !lage(fehler).isNull && lage(fehler).minY >= lage("Abmelden").maxY && lage(fehler).maxY <= lage("Weiter").minY
            }
            XCTAssertTrue(gerollt, "\(fehler) \(lage(fehler)) zwischen \(lage("Abmelden")) und \(lage("Weiter"))")
            buehne.raeumeAb()
        }
    }

    /// Der Mandatstext kommt aus mandat_vorschau. Der Kontoinhaber ist fuer jede Person Pflicht und beginnt leer, ohne Vorschlag (Entscheidung
    /// Lucas, 19.12.2026): kein vorbelegter Name, der Hinweis darunter, und ohne Namen bleibt
    /// "Mandat erteilen" gesperrt.
    func testMandat() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: zustand(bis: .mandat))
        await pruefe(
            "onboarding-mandat", erwartet: [titel(.mandat), "DE13ZZZ00000012345", Mandatregeln.inhaberHinweis, "IBAN"],
            nicht: ["Noah Brandt"], danach: { b in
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
                zustand: zustand, daten: Onboardingdaten(client: sitzung.client), zurueck: {}, freiwillig: true,
                letzter: key == .einstellungen, naechstes: { .geschafft(nil, freigeschaltet: false) {} },
                wechsle: { _, _, _, _ in nil }, zeige: { _ in }, gescheitert: {}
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
        await pruefe("onboarding-freigeschaltet", erwartet: [
            OnboardingLogik.freigeschaltetTitel, "Freiwillige Angaben", titel(.tennis), "LK und nuLiga-ID", "Weiter", "Direkt zum Start",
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
