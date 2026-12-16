import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Die hohen Befunde aus dem Klicktest vom 15.12.2026, je Befund der Ablauf,
 * der scheiterte: Waehler (TCM-113), Mitglied nach dem Onboarding (TCM-114),
 * Home ohne Mitgliedschaft (TCM-97), Kind im Onboarding (TCM-111) und der
 * neue Passwort-Link nach einem abgelaufenen (TCM-115).
 */
final class KlicktestHoheBefundeTests: BildschirmTestfall {
    // MARK: - TCM-113: Datums- und Zeitwaehler

    /// Ein Tipp auf das Feld zeigt einen Waehler, der vorher nicht da war.
    private func oeffnetWaehler(_ feld: String, file: StaticString = #filePath, line: UInt = #line) async {
        XCTAssertTrue(buehne.tippe(feld), "\(feld) laesst sich nicht antippen: \(buehne.texte())", file: file, line: line)
        let da = await buehne.warte { self.buehne.hatWaehler && self.buehne.enthaelt("Fertig") }
        XCTAssertTrue(da, "\(feld): kein Waehler offen", file: file, line: line)
        XCTAssertTrue(buehne.tippe("Fertig"), "\(feld): „Fertig“ laesst sich nicht antippen", file: file, line: line)
        let zu = await buehne.warte { !self.buehne.hatWaehler }
        XCTAssertTrue(zu, "\(feld): der Waehler schliesst nicht", file: file, line: line)
    }

    func testPlaetzeSperrenOeffnetDieWaehler() async {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        let m = VerwaltungModell(client: a.client())
        await m.laden()
        buehne.zeige(VerwaltungBlattInhalt(modell: m, blatt: .sperren))
        let fehlt = await buehne.warteAuf(["Plätze sperren", "Von", "Bis"])
        XCTAssertEqual(fehlt, [])
        for feld in ["Tag", "Von", "Bis"] { await oeffnetWaehler(feld) }
    }

    func testSerieOeffnetDieWaehler() async throws {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        let m = VerwaltungModell(client: a.client())
        await m.laden()
        buehne.zeige(VerwaltungBlattInhalt(modell: m, blatt: .serieAnlegen))
        var fehlt = await buehne.warteAuf(["Training", "Ab"])
        XCTAssertEqual(fehlt, [])
        await oeffnetWaehler("Ab")
        buehne.raeumeAb()
        let serie = try XCTUnwrap(m.stand?.serien.first)
        buehne.zeige(VerwaltungBlattInhalt(modell: m, blatt: .serie(serie)))
        fehlt = await buehne.warteAuf(["Läuft bis"])
        XCTAssertEqual(fehlt, [])
        await oeffnetWaehler("Läuft bis")
    }

    func testGeburtsdatumOeffnetDenWaehler() async {
        let a = Attrappe()
        a.setze("mein_onboarding", json: onboarding([("stammdaten", false)]))
        buehne.zeige(OnboardingBildschirm().environment(a.sitzung()))
        let fehlt = await buehne.warteAuf(["Geburtsdatum"])
        XCTAssertEqual(fehlt, [])
        await oeffnetWaehler("Geburtsdatum")
    }

    // MARK: - TCM-114: nach dem Onboarding Mitglied

    private func onboarding(_ schritte: [(String, Bool)], _ aendern: ((inout [String: Any]) -> Void)? = nil) -> String {
        Beispiel.objekt("mein_onboarding-offen") { o in
            o["schritte"] = schritte.map { ["schluessel": $0.0, "pflicht": true, "erledigt": $0.1] as [String: Any] }
            aendern?(&o)
        }
    }

    func testNachDemOnboardingGiltDieMitgliedschaft() async {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.objekt("ich") { o in
            o["onboarding_offen"] = true
            o["mitglied"] = false
            o["personen"] = (o["personen"] as? [[String: Any]] ?? []).map { $0.merging(["mitglied": false]) { $1 } }
        })
        a.setze("mein_onboarding", json: onboarding([("rechtliches", false)]))
        a.setze("meine_zustimmungen", json: "[]")
        a.setze("onboarding_abschliessen") { [unowned a] _ in
            a.setze("ich", json: Beispiel.text("ich")!)
            return .json(#""2026-12-16T10:00:00Z""#)
        }
        let sitzung = a.sitzung()
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        let fehlt = await buehne.warteAuf(["Weiter"])
        XCTAssertEqual(fehlt, [])
        XCTAssertEqual(sitzung.ich.map(IchLogik.buchbarePersonen)?.count, 0)
        XCTAssertTrue(buehne.tippe("Weiter"))
        let da = await buehne.warte { sitzung.ziel == .tabs }
        XCTAssertTrue(da, "Ziel: \(sitzung.ziel)")
        // Genau danach entscheiden Plaetze und Verein zwischen Inhalt und "können nur Mitglieder".
        await buehne.warte { sitzung.ich?.mitglied == true }
        XCTAssertEqual(sitzung.ich?.mitglied, true)
        XCTAssertEqual(sitzung.ich.map(IchLogik.buchbarePersonen)?.isEmpty, false)
        XCTAssertEqual(sitzung.ziel, .tabs)
    }

    // MARK: - TCM-97: Home ohne Mitgliedschaft

    /// Die Datenbank lehnt alles fuer Mitglieder ab, ausser mit dem Kopf eines Kindes.
    private func nurFuerMitglieder(_ a: Attrappe, ich: String) {
        a.setze("ich", json: ich)
        for rpc in ["meine_buchungen", "plaetze_aktiv", "tagesplan", "buchungsregeln", "belegungsarten_aktiv", "offene_spiele", "veranstaltungen_fuer_mich"] {
            a.setze(rpc) { anfrage in
                anfrage.kopf.contains { $0.key.lowercased() == IchLogik.handelnKopfName }
                    ? .json("[]") : .fehler("42501", "Das geht nur für Mitglieder.")
            }
        }
    }

    func testHomeElternteilOhneMitgliedschaft() async {
        let a = Attrappe()
        nurFuerMitglieder(a, ich: Beispiel.text("ich-eltern")!)
        await pruefe(
            "home-elternteil", erwartet: ["Hallo, Eva", "Noch nichts geplant", "Platz buchen", "können nur Mitglieder."],
            nicht: ["Das geht nur für Mitglieder.", "Noch einmal", "Jetzt frei", "Offene Spiele", "Getränk eintragen"]
        ) { HomeBildschirm().environment(a.sitzung()) }
        // Nur fuer die Kinder gefragt, nie fuer Eva selbst.
        XCTAssertTrue(a.aufrufe("plaetze_aktiv").isEmpty)
        XCTAssertFalse(a.aufrufe("meine_buchungen").isEmpty)
    }

    func testHomeAusgetreten() async {
        let a = Attrappe()
        nurFuerMitglieder(a, ich: Beispiel.objekt("ich-eltern") { o in
            o["personen"] = Array((o["personen"] as! [[String: Any]]).prefix(1))
        })
        await pruefe(
            "home-ohne-mitgliedschaft", erwartet: ["Hallo, Eva", "können nur Mitglieder."],
            nicht: ["Das geht nur für Mitglieder.", "Noch einmal", "Platz buchen", "Jetzt frei", "Offene Spiele", "Noch nichts geplant"]
        ) { HomeBildschirm().environment(a.sitzung()) }
        XCTAssertTrue(a.aufrufe("meine_buchungen").isEmpty)
    }

    func testHomeTheke() async {
        let a = Attrappe()
        nurFuerMitglieder(a, ich: Beispiel.text("ich-theke")!)
        await pruefe("home-theke", schemata: [.hell], erwartet: ["Hallo", "können nur Mitglieder."], nicht: ["Das geht nur für Mitglieder.", "Noch einmal"]) {
            HomeBildschirm().environment(a.sitzung())
        }
    }

    // MARK: - TCM-111: Kind mit eigenem Zugang

    private static let ida = "00000000-0000-4000-a000-000000000014"

    private func idaIch(fertig: Bool) -> String {
        #"{"zugang":true,"grund":null,"onboarding_offen":\#(!fertig),"mitglied":\#(fertig),"person":{"id":"\#(Self.ida)","vorname":"Ida","nachname":"Elternteil"},"personen":[{"id":"\#(Self.ida)","vorname":"Ida","nachname":"Elternteil","art":"selbst","mitglied":\#(fertig),"minderjaehrig":true,"onboarding_offen":\#(!fertig)}]}"#
    }

    /// Mit offenem Onboarding ist Ida noch kein Mitglied (private.ist_mitglied).
    private func kind(_ a: Attrappe, passwort: Bool = true) {
        a.setze("ich", json: idaIch(fertig: false))
        a.setze("mein_onboarding", json: onboarding([("passwort", passwort), ("stammdaten", false)]) { o in
            o["person_id"] = Self.ida
            o["minderjaehrig"] = true
        })
    }

    func testKindWartetAufDasElternteil() async {
        let a = Attrappe()
        kind(a)
        let sitzung = a.sitzung()
        sitzung.starten()
        await pruefe(
            "onboarding-kind-wartet", erwartet: ["Dein Elternteil richtet dein Konto ein", "Noch einmal prüfen", "Abmelden"],
            nicht: ["Geburtsdatum", "Vorname", "Weiter"]
        ) { StartAnsicht().environment(sitzung) }

        // Das Elternteil ist fertig: "Noch einmal prüfen" fuehrt in die App.
        buehne.zeige(StartAnsicht().environment(sitzung))
        let fehlt = await buehne.warteAuf(["Noch einmal prüfen"])
        XCTAssertEqual(fehlt, [])
        XCTAssertEqual(sitzung.ich?.mitglied, false)
        a.setze("ich", json: idaIch(fertig: true))
        a.setze("mein_onboarding", json: onboarding([("stammdaten", true)]) { $0["abgeschlossen_am"] = "2026-12-16T10:00:00Z" })
        XCTAssertTrue(buehne.tippe("Noch einmal prüfen"))
        _ = await buehne.warte { sitzung.ziel == .tabs }
        XCTAssertEqual(sitzung.ziel, .tabs)
        await buehne.warte { sitzung.ich?.mitglied == true }
        XCTAssertEqual(sitzung.ich?.mitglied, true)
        XCTAssertEqual(sitzung.ich.map(IchLogik.buchbarePersonen)?.count, 1)
    }

    /// Solange nichts fertig ist, bleibt der Hinweis nach "Noch einmal prüfen" stehen.
    func testKindPruefenOhneErgebnis() async {
        let a = Attrappe()
        kind(a)
        let sitzung = a.sitzung()
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        var fehlt = await buehne.warteAuf(["Noch einmal prüfen"])
        XCTAssertEqual(fehlt, [])
        let vorher = a.aufrufe("mein_onboarding").count
        buehne.tippe("Noch einmal prüfen")
        await buehne.warte { a.aufrufe("mein_onboarding").count > vorher }
        fehlt = await buehne.warteAuf(["Dein Konto ist noch nicht eingerichtet."])
        XCTAssertEqual(fehlt, [])
        XCTAssertEqual(sitzung.ziel, .onboarding)
    }

    /// Ohne Passwort kommt zuerst dieser Schritt, dann der Hinweis (wie im Web).
    func testKindSetztZuerstSeinPasswort() async {
        let a = Attrappe()
        kind(a, passwort: false)
        await pruefe("onboarding-kind-passwort", schemata: [.hell], erwartet: ["Neues Passwort", "Weiter"], nicht: ["Noch einmal prüfen"]) {
            OnboardingBildschirm().environment(a.sitzung())
        }
    }

    // MARK: - TCM-115: neuer Link nach einem abgelaufenen

    private let link = URL(string: "tcmlokal://passwort-setzen?token_hash=neu&type=recovery")!

    func testNeuerLinkNachAbgelaufenem() async {
        let a = Attrappe()
        a.setze("/auth/v1/verify", .authFehler("otp_expired", "Email link is invalid or has expired", status: 403))
        let sitzung = a.sitzung(.keine)
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        sitzung.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=alt&type=recovery")!)
        var fehlt = await buehne.warteAuf(["Link abgelaufen", "Neuen Link anfordern"])
        XCTAssertEqual(fehlt, [])
        buehne.tippe("Neuen Link anfordern")
        fehlt = await buehne.warteAuf(["Link anfordern", PasswortTexte.vergessenTitel])
        XCTAssertEqual(fehlt, [])
        await buehne.warte { self.buehne.tippe("Link anfordern") }
        fehlt = await buehne.warteAuf([PasswortTexte.postfachTitel])
        XCTAssertEqual(fehlt, [])

        a.setze("/auth/v1/verify", .json(Beispiel.text("auth-token")!))
        sitzung.linkOeffnen(link)
        await buehne.warte { if case .bereit = sitzung.passwort { true } else { false } }
        fehlt = await buehne.warteAuf(["Neues Passwort", PasswortTexte.setzenTitel])
        XCTAssertEqual(fehlt, [])
        await buehne.warte(hoechstens: 2) { !self.buehne.enthaelt(PasswortTexte.postfachTitel) }
        XCTAssertFalse(buehne.enthaelt(PasswortTexte.postfachTitel), "Die Seite vom alten Link steht noch darueber")
    }

    /// Ein zweiter Link, waehrend die Rueckfrage zum ersten offen ist: sie steht weiter da und laesst sich beantworten.
    func testZweiterLinkBeiOffenerRueckfrage() async {
        let a = Attrappe()
        let sitzung = a.sitzung()
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        await buehne.warte { sitzung.ziel == .tabs }
        sitzung.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=alt&type=recovery")!)
        var fehlt = await buehne.warteAuf(["Fortfahren"])
        XCTAssertEqual(fehlt, [])
        await buehne.atme(0.8)
        sitzung.linkOeffnen(link)
        await buehne.atme(1.5)
        fehlt = await buehne.warteAuf(["Fortfahren"])
        XCTAssertEqual(fehlt, [], "Nur noch ein Ladekreis: \(buehne.texte())")
        await buehne.atme(0.5)
        XCTAssertTrue(buehne.tippeImDialog("Fortfahren"), "„Fortfahren“ laesst sich nicht antippen")
        await buehne.warte { if case .bereit = sitzung.passwort { true } else { false } }
        XCTAssertEqual(a.eingeloest, ["neu"], "\(String(describing: sitzung.passwort))")
    }

    /// Waehrend "Passwort festlegen" speichert, kommt ein neuer Link: seine Rueckfrage bleibt stehen.
    func testNeuerLinkWaehrendDesSpeicherns() async {
        let a = Attrappe()
        let sitzung = a.sitzung(.keine)
        sitzung.starten()
        buehne.zeige(StartAnsicht().environment(sitzung))
        sitzung.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=alt&type=recovery")!)
        var fehlt = await buehne.warteAuf(["Neues Passwort"])
        XCTAssertEqual(fehlt, [])
        a.setze("/auth/v1/user", .spaeter(Beispiel.nutzer, nach: 0.8))
        await buehne.atme(0.8)
        buehne.tippeText("neuesPasswort1")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Passwort festlegen"))
        let laeuft = await buehne.warte { a.anfragen.contains { $0.pfad == "/auth/v1/user" } }
        XCTAssertTrue(laeuft, "Es wird nicht gespeichert: \(buehne.texte())")
        sitzung.linkOeffnen(link)
        await buehne.atme(1.5)
        fehlt = await buehne.warteAuf(["Fortfahren"])
        XCTAssertEqual(fehlt, [], "Die Rueckfrage ist weg: \(String(describing: sitzung.passwort))")
        XCTAssertTrue(buehne.tippeImDialog("Fortfahren"))
        await buehne.warte { a.eingeloest == ["alt", "neu"] }
        XCTAssertEqual(a.eingeloest, ["alt", "neu"])
    }

    // MARK: - Rechtstexte im Onboarding

    /// Nur Texte mit eigener Seite im Web bekommen einen Verweis (wie Web und Android).
    func testVerweisNurFuerBekannteRechtstexte() {
        XCTAssertEqual(OnboardingLogik.rechtstextPfad("satzung"), "/satzung")
        XCTAssertEqual(OnboardingLogik.rechtstextPfad("beitragsordnung"), "/beitragsordnung")
        XCTAssertEqual(OnboardingLogik.rechtstextPfad("datenschutz"), "/datenschutz")
        XCTAssertNil(OnboardingLogik.rechtstextPfad("platzordnung"))
    }
}
