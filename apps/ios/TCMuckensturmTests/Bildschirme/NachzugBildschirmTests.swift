import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Was sich mit Teil 22 (docs/umbau/22-apps-nachzug.md) sichtbar aendert,
 * hell und dunkel: Zugang pausieren (N-a), Getraenke mit Minuten (N-b),
 * Zahler und Mandat (N-c, N-d), Mandat im Onboarding (N-d) und die
 * Startseite mit geteilten Terminen (N-i). Die Bilder gehen in den PR.
 */
final class NachzugBildschirmTests: BildschirmTestfall {
    private let eva = "00000000-0000-4000-a000-000000000007"
    private let kai = "00000000-0000-4000-a000-000000000008"
    /// Seit Konto „Familie“: Kais Seite statt des Umschalters.
    @MainActor private var kaisSeite = false

    /// Eva (ich-eltern) mit Kai und Lina; optional schon fuer Kai gewaehlt. Das Profil passt zur gewaehlten Person.
    @MainActor
    private func sitzung(_ a: Attrappe, fuerKai: Bool = false, pausiert: Bool = false, zugang: Bool = true) async throws -> Sitzung {
        a.setze("ich", json: try Beispiel.beispiel("ich-eltern"))
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { o in
            o["id"] = fuerKai ? self.kai : self.eva
            o["vorname"] = fuerKai ? "Kai" : "Eva"
            o["nachname"] = "Elternteil"
            o["minderjaehrig"] = fuerKai
            o["hat_zugang"] = zugang
            o["zugang_pausiert_am"] = pausiert ? "2026-12-10T09:00:00+00:00" : NSNull()
        })
        let s = a.sitzung()
        await s.ladeIch()
        kaisSeite = fuerKai
        return s
    }

    @MainActor
    private func konto(_ s: Sitzung, pfad: [KontoZiel] = []) -> some View {
        let zustand = KontoZustand()
        if !kaisSeite { zustand.pfad = pfad }
        let familie = kaisSeite ? FamilienLogik.eintraege(s.handeln.ich).first { $0.id == kai } : nil
        return KontoBildschirm(familie: familie, pfad: kaisSeite ? pfad : []).environment(zustand).environment(s)
    }

    private func kopf(_ a: Attrappe, _ rpc: String) -> String? {
        a.aufrufe(rpc).last?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    // MARK: - N-a Zugang pausieren

    func testKontoKaiZugangPausieren() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-konto-kai-pausieren", erwartet: [
            "‹ Mein Konto", KontoLogik.pausierenTitel,
            "Solange der Zugang pausiert ist, kann sich Kai nicht anmelden.",
        ]) { konto(s) }
    }

    func testKontoKaiPausiert() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, fuerKai: true, pausiert: true)
        await pruefe("nachzug-konto-kai-pausiert", schemata: [.hell], erwartet: [
            KontoLogik.pausierenTitel, "Kai kann sich gerade nicht anmelden. Buchungen und Daten bleiben.",
        ]) { konto(s) }
    }

    /// Ein Kind ohne eigenen Zugang: nichts zu pausieren (wie im Web).
    func testKontoKaiOhneZugang() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, fuerKai: true, zugang: false)
        await pruefe("nachzug-konto-kai-ohne-zugang", schemata: [.hell], erwartet: ["‹ Mein Konto", "Meine Daten"], nicht: [KontoLogik.pausierenTitel]) {
            konto(s)
        }
    }

    /// Fuer die eigene Person gibt es den Schalter nie.
    func testKontoEvaOhneSchalter() async throws {
        let a = Attrappe()
        let s = try await sitzung(a)
        await pruefe("nachzug-konto-eva", schemata: [.hell], erwartet: ["Meine Daten", "Abmelden"], nicht: [KontoLogik.pausierenTitel]) {
            konto(s)
        }
        XCTAssertTrue(a.aufrufe("kinderzugang_pausieren").isEmpty)
    }

    /// Ein Tipp auf den Schalter ruft kinderzugang_pausieren ohne Kopf mit Kais Kennung; danach die Meldung wie im Web.
    func testSchalterPausiert() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-konto-kai-geschaltet", schemata: [.hell], erwartet: [KontoLogik.pausierenTitel], danach: { b in
            XCTAssertTrue(b.tippe(KontoLogik.pausierenTitel, genau: false), "Schalter nicht gefunden: \(b.texte())")
            let fehlt = await b.warteAuf(["Der Zugang von Kai ist pausiert."])
            XCTAssertEqual(fehlt, [])
        }) { konto(s) }
        XCTAssertEqual(a.aufrufe("kinderzugang_pausieren").count, 1)
        XCTAssertNil(kopf(a, "kinderzugang_pausieren"), "kinderzugang_pausieren laeuft ohne Kopf")
        XCTAssertEqual(a.letzte("kinderzugang_pausieren")?["p_person_id"] as? String, kai)
        XCTAssertEqual(a.letzte("kinderzugang_pausieren")?["p_pausiert"] as? Bool, true)
    }

    /// Lehnt die Datenbank ab, springt der Schalter zurueck, und ihr Satz erscheint.
    func testSchalterAbgelehnt() async throws {
        let a = Attrappe()
        a.setze("kinderzugang_pausieren", .fehler("23514", "Pausieren lässt sich nur der Zugang einer minderjährigen Person."))
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-konto-kai-abgelehnt", schemata: [.hell], erwartet: [KontoLogik.pausierenTitel], danach: { b in
            XCTAssertTrue(b.tippe(KontoLogik.pausierenTitel, genau: false))
            let fehlt = await b.warteAuf([
                "Pausieren lässt sich nur der Zugang einer minderjährigen Person.",
                "Solange der Zugang pausiert ist, kann sich Kai nicht anmelden.",
            ])
            XCTAssertEqual(fehlt, [])
        }) { konto(s) }
    }

    // MARK: - N-c, N-d Zahler und Mandat

    /// Fuer Kai: wer zahlt und ob dafuer ein Mandat da ist (mein_beitrag mit Kais Kopf).
    func testAbrechnungFuerKai() async throws {
        let a = Attrappe()
        a.setze("mein_beitrag", json: try Beispiel.beispiel("mein_beitrag-kind"))
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-abrechnung-kai", erwartet: ["SEPA-Lastschrift", "Zahlt Eva Elternteil · Mandat aktiv"]) {
            konto(s, pfad: [.abrechnung])
        }
        XCTAssertEqual(kopf(a, "mein_beitrag"), kai)
    }

    /// Fuer Kai ohne Mandat des Zahlers.
    func testAbrechnungFuerKaiOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_beitrag", json: Beispiel.objekt("mein_beitrag-kind") { o in
            var z = o["zahler"] as! [String: Any]
            z["hat_mandat"] = false
            o["zahler"] = z
        })
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-abrechnung-kai-ohne-mandat", schemata: [.hell], erwartet: [KontoLogik.mandatFehlt], nicht: ["Zahlt Eva"]) {
            konto(s, pfad: [.abrechnung])
        }
    }

    /// Die eigene Abrechnung zeigt das eigene Mandat, keinen Zahler.
    func testAbrechnungEigeneOhneZahler() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        let s = try await sitzung(a)
        await pruefe("nachzug-abrechnung-eva", schemata: [.hell], erwartet: ["Abrechnung", "Mandat aktiv · IBAN •••• 0007"], nicht: ["Zahlt "]) {
            konto(s, pfad: [.abrechnung])
        }
    }

    /// Ohne eigenes Mandat: der Satz aus N-d, und kein „dein SEPA-Mandat“ unter den Posten.
    func testAbrechnungEigeneOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        let s = try await sitzung(a)
        await pruefe("nachzug-abrechnung-eva-ohne-mandat", schemata: [.hell], erwartet: [KontoLogik.mandatFehlt], nicht: ["dein SEPA-Mandat"]) {
            konto(s, pfad: [.abrechnung])
        }
    }

    /// Ohne aktives eigenes Mandat: der neue Satz statt des alten.
    func testBankOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        let s = try await sitzung(a)
        await pruefe("nachzug-bank-ohne-mandat", erwartet: [KontoLogik.mandatFehlt], nicht: ["Es liegt noch kein SEPA-Mandat vor"]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Mit eigenem aktiven Mandat: die Bankdaten wie bisher.
    func testBankMitMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        let s = try await sitzung(a)
        await pruefe("nachzug-bank-mandat", schemata: [.hell], erwartet: ["Mandat aktiv", "•••• •••• •••• 0007"], nicht: [KontoLogik.mandatFehlt]) {
            konto(s, pfad: [.blatt(.bank)])
        }
    }

    /// Fuer Kai: nicht Evas Bankdaten, nur wer zahlt.
    func testBankFuerKai() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        a.setze("mein_beitrag", json: try Beispiel.beispiel("mein_beitrag-kind"))
        let s = try await sitzung(a, fuerKai: true)
        await pruefe("nachzug-bank-kai", erwartet: ["Zahlt Eva Elternteil · Mandat aktiv"], nicht: ["0007", "Mandatsreferenz"]) {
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

    // MARK: - N-i Startseite

    /// Kai und Lina spielen im selben Termin: er steht einmal da, mit beiden Namen (termineImKreis).
    func testStartseiteGeteilterTermin() async throws {
        let a = Attrappe()
        // Nur die Buchungen: die Veranstaltungen der Kinder stehen in einem eigenen Abschnitt.
        a.setze("veranstaltungen_fuer_mich", json: "[]")
        let s = try await sitzung(a)
        await pruefe("nachzug-start-geteilt", erwartet: ["Hallo, Eva", "Für Kai, Lina"], nicht: ["Für Kai:", "Für Lina:"]) {
            HomeBildschirm().environment(s)
        }
        XCTAssertEqual(Set(a.aufrufe("meine_buchungen").map { $0.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value }),
                       [kai, "00000000-0000-4000-a000-000000000009"], "Eva ist kein Mitglied: fuer sie selbst wird nicht gefragt")
    }

    /// Nur Kai hat einen Termin, Eva keinen: die Karte gehoert Kai, mit seinem Namen.
    func testStartseiteNurKai() async throws {
        let a = Attrappe()
        a.setze("veranstaltungen_fuer_mich", json: "[]")
        a.setze("meine_buchungen") { anfrage in
            let fuer = anfrage.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
            return fuer == "00000000-0000-4000-a000-000000000008" ? .json(Beispiel.text("meine_buchungen")!) : .json("[]")
        }
        let s = try await sitzung(a)
        await pruefe("nachzug-start-nur-kai", erwartet: ["Hallo, Eva", "Für Kai"], nicht: ["Für Lina", "Noch nichts geplant"]) {
            HomeBildschirm().environment(s)
        }
    }
}
