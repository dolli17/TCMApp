import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Anmeldung, Passwort vergessen/setzen, Kein Zugang, die Weiche und die Tabs (BildschirmfotoTest in apps/android).
final class AnmeldungBildschirmTests: BildschirmTestfall {
    func testVereinsbilderImAppBundle() {
        for name in ["tcm_ball", "tcm_zeichen", "tcm_platz", "tcm_postfach", "tcm_abgelaufen", "tcm_tor"] {
            XCTAssertNotNil(UIImage(named: "\(name).png", in: .main, compatibleWith: nil), name)
        }
    }

    func testPanoramenImAppBundle() {
        for motiv in Vereinsmotiv.allCases {
            XCTAssertNotNil(UIImage(named: "tcm_\(motiv.rawValue).jpg", in: .main, compatibleWith: nil), motiv.rawValue)
        }
    }

    func testAnmelden() async {
        let a = Attrappe()
        await pruefe("anmelden", erwartet: ["Willkommen zurück auf dem Platz.", "E-Mail", "Passwort", "Passwort vergessen?", "Anmelden", "Antrag stellen"]) {
            AnmeldenBildschirm().environment(a.sitzung(.keine))
        }
        XCTAssertTrue(a.anfragen.isEmpty, "Die Anmeldeseite fragt nichts ab")
    }

    /// Falsches Passwort: die Meldung steht unter den Feldern (Aufzeichnung: 400 invalid_credentials).
    func testAnmeldenMitFehler() async {
        let a = Attrappe()
        a.setze("/auth/v1/token", .authFehler("invalid_credentials", "Invalid login credentials", status: 400))
        await pruefe("anmelden-fehler", schemata: [.dunkel], erwartet: ["Anmelden"], danach: { b in
            XCTAssertTrue(b.tippe("Anmelden"))
            let fehlt = await b.warteAuf([Anmeldefehler.anmeldedatenFalsch])
            XCTAssertEqual(fehlt, [])
        }) {
            AnmeldenBildschirm().environment(a.sitzung(.keine))
        }
        XCTAssertEqual(a.anfragen.last?.pfad, "/auth/v1/token")
    }

    func testPasswortVergessen() async {
        let a = Attrappe()
        await pruefe("passwort-vergessen", erwartet: [PasswortTexte.vergessenTitel, "E-Mail"]) {
            NavigationStack { PasswortVergessenBildschirm {} }.environment(a.sitzung(.keine))
        }
    }

    /// Jeder Fehlversuch wird einmal angesagt. Kommt die Antwort erst nach dem Verlassen der Seite, bleibt es still.
    func testPasswortVergessenAnsage() async {
        hoereMit()
        let a = Attrappe()
        let sitzung = a.sitzung(.keine)
        buehne.zeige(NavigationStack { PasswortVergessenBildschirm(email: "keine Adresse") {} }.environment(sitzung))
        await buehne.warteAuf(["Link anfordern"])
        for versuch in 1...2 {
            XCTAssertTrue(buehne.tippe("Link anfordern"))
            await buehne.warte { self.angesagt.count == versuch }
            await buehne.atme()
        }
        let fehler = PasswortRegeln.adressePruefen("keine Adresse") ?? ""
        XCTAssertEqual(angesagt, [fehler, fehler])

        a.setzeFuerAlle { _ in .spaeter(#"{"code":"unexpected_failure","message":"Fehler"}"#, status: 500, nach: 0.5) }
        buehne.zeige(NavigationStack { PasswortVergessenBildschirm(email: "noah.brandt@example.com") {} }.environment(sitzung))
        await buehne.warteAuf(["Link anfordern"])
        XCTAssertTrue(buehne.tippe("Link anfordern"))
        let beginn = Date()
        await buehne.warte(hoechstens: 15) { self.angesagt.count == 4 }
        let dauer = Date().timeIntervalSince(beginn)
        XCTAssertEqual(angesagt, [fehler, fehler, "Wird geladen", Anmeldefehler.server], "Seite steht noch")

        // Zurueck, bevor die Antwort da ist: der Hinweis gehoert nicht mehr auf die naechste Seite.
        let vorher = a.anfragen.count
        XCTAssertTrue(buehne.tippe("Link anfordern"))
        await buehne.warte { a.anfragen.count > vorher }
        buehne.zeige(Text("Anmelden"))
        await buehne.atme(dauer + 1)
        XCTAssertEqual(angesagt.count, 4, "Nach dem Verlassen")
    }

    /// Nach "Link anfordern" die eigene Seite "Schau in dein Postfach" (Entwurf AnmeldenUnterwegs).
    func testPasswortVergessenPostfach() async {
        let a = Attrappe()
        await pruefe("passwort-postfach", erwartet: ["Link anfordern"], danach: { b in
            XCTAssertTrue(b.tippe("Link anfordern"))
            let fehlt = await b.warteAuf([PasswortTexte.postfachTitel, "Zurück zur Anmeldung", "Noch einmal"])
            XCTAssertEqual(fehlt, [])
        }) {
            NavigationStack { PasswortVergessenBildschirm(email: "noah.brandt@example.com") {} }.environment(a.sitzung(.keine))
        }
        XCTAssertEqual(a.anfragen.last?.pfad, "/auth/v1/recover")
    }

    func testPasswortSetzenBereit() async {
        let a = Attrappe()
        await pruefe("passwort-setzen", erwartet: [PasswortTexte.setzenTitel, "mitglied@tcm.local"]) {
            PasswortSetzenBildschirm(zustand: .bereit(konto: "mitglied@tcm.local")).environment(a.sitzung(.keine))
        }
    }

    func testPasswortSetzenFehlerUndLaden() async {
        let a = Attrappe()
        let text = PasswortAblauf.einloeseFehlerText(nil, zeitUeberschritten: true)
        // Eigene Seite wie im Entwurf "Link abgelaufen".
        XCTAssertEqual(PasswortTexte.fehlerTitel(PasswortTexte.abgelaufen), "Link abgelaufen")
        await pruefe("passwort-setzen-fehler", erwartet: [PasswortTexte.fehlerTitel(text), text, "Neuen Link anfordern", "Zur Anmeldung"]) {
            PasswortSetzenBildschirm(zustand: .fehler(text)).environment(a.sitzung(.keine))
        }
        await pruefe("passwort-setzen-laedt", schemata: [.dunkel], erwartet: [PasswortTexte.setzenTitel], nicht: [text]) {
            PasswortSetzenBildschirm(zustand: .laden).environment(a.sitzung(.keine))
        }
    }

    /// Ein anderes Konto ist angemeldet: die Rueckfrage liegt als Dialog darueber.
    func testPasswortSetzenRueckfrage() async {
        let a = Attrappe()
        await pruefe("passwort-setzen-rueckfrage", schemata: [.hell], erwartet: [PasswortTexte.rueckfrage(email: "anna@example.org")]) {
            PasswortSetzenBildschirm(zustand: .rueckfrage(email: "anna@example.org")).environment(a.sitzung())
        }
    }

    func testKeinZugang() async {
        let a = Attrappe()
        for grund in ZugangsGrund.allCases {
            await pruefe("kein-zugang-\(grund.rawValue)", schemata: [grund == .gesperrt ? .dunkel : .hell], erwartet: [
                KeinZugang.titel, KeinZugang.text(grund), "Vorstand kontaktieren", "Mit einem anderen Konto anmelden",
            ]) {
                KeinZugangBildschirm(grund: grund).environment(a.sitzung(.keine))
            }
        }
    }

    // MARK: - Weiche und Tabs

    /// Vor dem ersten Ereignis: der Ladekreis auf dem Startgrund.
    func testStartLaedt() async {
        let a = Attrappe()
        await pruefe("start-laedt", schemata: [.hell], erwartet: [], nicht: ["Anmelden", "Start"]) {
            StartAnsicht().environment(a.sitzung())
        }
    }

    /// Mit Sitzung und Zugang fuehrt die Weiche in die Tabs; die vier Tabs stehen in der Leiste.
    func testStartFuehrtInDieTabs() async {
        let a = Attrappe()
        let sitzung = a.sitzung()
        sitzung.starten()
        await pruefe("tabs", erwartet: ["Hallo, Noah", "Start", "Plätze", "Verein", "Konto"], nicht: ["Verwaltung"]) {
            StartAnsicht().environment(sitzung)
        }
        XCTAssertEqual(sitzung.ziel, .tabs)
    }

    /// Mit Platzrechten kommt der fuenfte Tab dazu.
    func testTabsMitVerwaltung() async {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        await pruefe("tabs-verwaltung", schemata: [.hell], erwartet: ["Start", "Plätze", "Verein", "Konto", "Verwaltung"]) {
            HauptTabs().environment(a.sitzung())
        }
    }

    func testStartOhneSitzungZeigtAnmeldung() async {
        let a = Attrappe()
        let sitzung = a.sitzung(.keine)
        sitzung.starten()
        await pruefe("start-anmelden", schemata: [.hell], erwartet: ["Willkommen zurück auf dem Platz."]) {
            StartAnsicht().environment(sitzung)
        }
        XCTAssertEqual(sitzung.ziel, .anmelden)
    }

    func testStartMitOffenemOnboarding() async {
        let a = Attrappe()
        a.setze("ich", json: #"{"zugang":true,"grund":null,"onboarding_offen":true,"person":{"id":"e2e00000-0000-4000-8000-000000000012","vorname":"Kian","nachname":"Neumitglied"}}"#)
        a.setze("mein_onboarding", json: Beispiel.roh("mein_onboarding-offen")!)
        let sitzung = a.sitzung()
        sitzung.starten()
        await pruefe("start-onboarding", schemata: [.hell], erwartet: ["Abmelden", "Konto einrichten"]) {
            StartAnsicht().environment(sitzung)
        }
        XCTAssertEqual(sitzung.ziel, .onboarding)
    }
}
