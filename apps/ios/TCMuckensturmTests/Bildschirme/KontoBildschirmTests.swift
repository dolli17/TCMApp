import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Konto und seine Blaetter (KontoBildfotoTest in apps/android).
final class KontoBildschirmTests: BildschirmTestfall {
    /// `pfad` oeffnet gleich eine Unterseite, etwa das Profil hinter der Kopfkarte.
    private func konto(_ a: Attrappe, pfad: [KontoZiel] = []) -> some View {
        let zustand = KontoZustand()
        zustand.pfad = pfad
        return KontoBildschirm().environment(zustand).environment(a.sitzung())
    }

    /// Die Hauptseite wie im Entwurf: Name, blaue Karte mit dem Offenen, "Persönlich", Rechtliches, Abmelden und Kuendigen.
    func testKonto() async {
        let a = Attrappe()
        await pruefe("konto", erwartet: [
            "Noah Brandt", "Abrechnung ansehen", "Persönlich", "Meine Daten", "Notfallkontakt", "Bankverbindung & Mandat", "Einstellungen",
            "Datenschutz", "Impressum", "Abmelden", Kuendigung.titel,
        ]) { konto(a) }
        // Die Glocke steht wie auf allen Tabs auch im Konto: meine_ungelesenen.
        XCTAssertEqual(
            Set(a.rpcs),
            ["mein_profil", "meine_forderungen", "meine_entnahmen", "mein_arbeitsdienst", "mein_mandat",
             "mandat_vorschau", "meine_merkmale", "meine_ungelesenen"]
        )
        // Die Merkmale gelten der angemeldeten Person, nicht mehr ueber einen Parameter.
        XCTAssertNil(a.letzte("meine_merkmale")?["p_member_id"])
    }

    /// Ein Abschnitt faellt aus, der Rest steht.
    func testKontoMitFehlern() async {
        let a = Attrappe()
        a.setze("meine_forderungen", .fehler("P0001", "Die Abrechnung ist gerade gesperrt."))
        a.setze("mein_arbeitsdienst", .netzfehler(.timedOut))
        await pruefe("konto-fehler", schemata: [.hell], erwartet: ["Noah Brandt", "Die Abrechnung ist gerade gesperrt."], danach: { b in
            // Abmelden steht unter der Abrechnungskarte, weiter unten.
            await b.rolle()
            let fehlt = await b.warteAuf(["Abmelden"])
            XCTAssertEqual(fehlt, [])
        }) {
            konto(a)
        }
    }

    func testKontoOhneNetz() async {
        let a = Attrappe()
        a.netzAus()
        // Ohne Profil fehlt die Karte samt Abmelden; jeder Abschnitt zeigt seinen Fehler.
        await pruefe("konto-ohne-netz", schemata: [.dunkel], erwartet: ["Meine Daten", DbFehler.verbindungsfehlerText, "Noch einmal"]) { konto(a) }
    }

    func testKontoLaedt() async {
        let a = Attrappe()
        a.allesHaengt()
        await pruefe("konto-laedt", schemata: [.hell], erwartet: ["Benachrichtigungen"], nicht: ["Abmelden", "Meine Daten"]) { konto(a) }
    }

    func testKontoGrosseSchrift() async {
        let a = Attrappe()
        await pruefe("konto-schrift-gross", schemata: [.hell], schrift: .accessibility2, erwartet: ["Noah Brandt", "Abrechnung ansehen"]) { konto(a) }
    }

    /// Die Einstellungen: Erscheinungsbild, Mitteilungen, Einwilligungen, Passwort.
    func testKontoProfil() async {
        let a = Attrappe()
        await pruefe("konto-einstellungen", erwartet: [
            "Einstellungen", "Erscheinungsbild", "Erscheinungsbild System", "Mitteilungen aufs Handy", "Passwort ändern",
        ]) { konto(a, pfad: [.einstellungen]) }
    }

    /// "Abmelden" fragt erst nach (U28).
    func testAbmeldenFragtNach() async {
        let a = Attrappe()
        await pruefe("konto-abmelden", schemata: [.hell], erwartet: ["Abmelden"], danach: { b in
            XCTAssertTrue(b.tippe("Abmelden"))
            let fehlt = await b.warteAuf(["Wirklich abmelden?", "Abbrechen"])
            XCTAssertEqual(fehlt, [])
        }) { konto(a) }
        XCTAssertFalse(a.anfragen.contains { $0.pfad.hasSuffix("/auth/v1/logout") }, "Ohne Bestaetigung wird nicht abgemeldet")
    }

    // MARK: - Blaetter

    /// `werte`: was in den Feldern steht. Ein Hinweis darunter ("z. B. 18,5") zaehlt dafuer nicht.
    private func blatt(_ art: KontoBlatt, _ a: Attrappe, erwartet: [String], werte: [String] = [], schemata: [Schema] = Schema.allCases, danach: ((Buehne) async -> Void)? = nil) async {
        let client = a.client()
        let inhalt = await KontoBildschirm.lade(Kontodaten(client: client), Startdaten(client: client))
        await pruefe("konto-blatt-\(art.rawValue)", schemata: schemata, erwartet: erwartet, danach: { b in
            let vorhanden = b.knoten().map(\.wert)
            for wert in werte { XCTAssertTrue(vorhanden.contains(wert), "„\(wert)“ steht in keinem Feld: \(vorhanden)") }
            await danach?(b)
        }) {
            KontoBlattInhalt(art: art, inhalt: inhalt, erneut: Erneut(laeuft: false) {}, zu: {}, gespeichert: { _, _ in }, gescheitert: { _ in }, geaendert: { Task { nil } })
                .environment(a.sitzung())
        }
    }

    func testBlattMeineDaten() async {
        await blatt(.daten, Attrappe(), erwartet: ["Meine Daten", "Vorname", "Nachname", "Straße", "PLZ", "Ort", "Noah", "Hauptstr. 15", "Speichern"])
    }

    func testBlattNotfallkontakt() async {
        await blatt(.notfall, Attrappe(), erwartet: ["Notfallkontakt", "Erika Mustermann", "Mutter", "Speichern"], werte: ["Mutter"])
    }

    /// Die Meldung bleibt zwischen den Versuchen stehen; angesagt wird trotzdem jeder, auch wenn sich der Grund aendert.
    func testPasswortAendernSagtJedenVersuchAn() async {
        hoereMit()
        await blatt(.passwort, Attrappe(), erwartet: ["Passwort ändern", "Speichern"], schemata: [.hell]) { b in
            for feld in ["Neues Passwort", "Passwort wiederholen"] {
                let da = await b.tippeText("1234567", feld: feld)
                XCTAssertTrue(da, feld)
            }
            await b.warte { !(b.knoten().last { $0.label == "Speichern" }?.merkmale.contains(.notEnabled) ?? true) }
            for versuch in 1...2 {
                XCTAssertTrue(b.tippe("Speichern"))
                await b.warte { self.angesagt.count == versuch }
            }
            // iOS leert ein Passwortfeld beim erneuten Antippen.
            await b.tippeText("12345678", feld: "Neues Passwort")
            await b.atme()
            XCTAssertTrue(b.tippe("Speichern"))
            await b.warte { self.angesagt.count == 3 }
            XCTAssertEqual(self.angesagt, [PasswortTexte.zuKurz, PasswortTexte.zuKurz, PasswortTexte.ungleich])
        }
    }

    /// Der Fehler steht am Feld, bis es sich aendert: Antippen allein nimmt ihn nicht weg, und er taucht danach nicht oben wieder auf.
    func testFeldfehlerBleibtBisZurKorrektur() async {
        let a = Attrappe()
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            for feld in ["notfall_name", "notfall_telefon", "notfall_beziehung"] { $0[feld] = NSNull() }
        })
        hoereMit()
        await blatt(.notfall, a, erwartet: ["Notfallkontakt", "Speichern"], schemata: [.hell]) { b in
            @MainActor func fehler() -> Int { b.knoten().filter { $0.label == Profil.notfallPaarText }.count }
            let name = await b.tippeText("Eva", feld: "Name")
            XCTAssertTrue(name, "Feld Name")
            await b.warte { !(b.knoten().last { $0.label == "Speichern" }?.merkmale.contains(.notEnabled) ?? true) }
            XCTAssertTrue(b.tippe("Speichern"))
            await b.warte { fehler() > 0 }
            XCTAssertEqual(fehler(), 1, "\(b.texte())")
            XCTAssertTrue(b.tippe("Speichern"))
            await b.warte { self.angesagt.count > 1 }
            XCTAssertEqual(self.angesagt, [Profil.notfallPaarText, Profil.notfallPaarText], "Je Versuch einmal angesagt")
            let telefon = await b.tippeText("", feld: "Telefon")
            XCTAssertTrue(telefon, "Feld Telefon")
            await b.atme()
            XCTAssertEqual(fehler(), 1, "Nach dem Antippen")
            b.aktivesFeld?.insertText(" ")
            await b.atme()
            XCTAssertEqual(fehler(), 1, "Ein Leerzeichen ist keine Nummer")
            b.aktivesFeld?.insertText("1")
            let weg = await b.warte { fehler() == 0 }
            XCTAssertTrue(weg, "Nach der Korrektur: \(b.texte())")

            // Seite zu, bevor die Pruefung fertig ist.
            b.aktivesFeld?.deleteBackward()
            await b.atme()
            XCTAssertTrue(b.tippe("Speichern"))
            b.zeige(Text("Konto"))
            await b.atme(1)
            XCTAssertEqual(self.angesagt.count, 2, "Nach dem Verlassen")
        }
    }

    func testBlattTennis() async {
        await blatt(.tennis, Attrappe(), erwartet: ["Tennis", "Speichern"])
    }

    /// Mit LK und nuLiga-ID - das Formular zeigt die gespeicherten Werte.
    func testBlattTennisGefuellt() async {
        let a = Attrappe()
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            $0["lk"] = "LK14,5"
            $0["nuliga_id"] = "12345678"
        })
        await blatt(.tennis, a, erwartet: ["Tennis", "14,5", "12345678"], werte: ["LK14,5", "12345678"], schemata: [.hell])
    }

    func testBlattEinwilligungen() async {
        await blatt(.einwilligungen, Attrappe(), erwartet: [
            "Einwilligungen", "Fotos und Veröffentlichung", "Vereinsnachrichten per E-Mail", "E-Mails zu Buchungen", "Nur Wichtiges",
        ])
    }

    func testBlattBank() async {
        await blatt(.bank, Attrappe(), erwartet: ["Bankverbindung & Mandat", "TCM-2026-00006", "Eva Elternteil", "0007"])
    }

    func testBlattBankOhneMandat() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        await blatt(.bank, a, erwartet: ["Bankverbindung & Mandat"], schemata: [.hell])
    }

    func testBlattPasswort() async {
        await blatt(.passwort, Attrappe(), erwartet: ["Passwort ändern"])
    }

    func testLoeschenOhneMitgliedschaftPrueftVorRueckfrage() async {
        let a = Attrappe()
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            $0["mitglied"] = false
            $0["mitgliedschaft"] = NSNull()
        })
        a.setze("konto_loeschen_pruefen", json: "[]")
        let client = a.client()
        let inhalt = await KontoBildschirm.lade(Kontodaten(client: client), Startdaten(client: client))
        await pruefe("konto-loeschen", schemata: [.hell], erwartet: [KontoLoeschen.bestaetigungLabel],
                     nicht: ["Kündige sie zuerst"], danach: { b in
            XCTAssertTrue(b.tippe(KontoLoeschen.absenden))
            let fehlt = await b.warteAuf([KontoLoeschen.bestaetigungFalsch])
            XCTAssertEqual(fehlt, [])
            XCTAssertFalse(b.texte().contains(KontoLoeschen.bestaetigungFrage))
        }) {
            KontoBlattInhalt(art: .loeschen, inhalt: inhalt, erneut: Erneut(laeuft: false) {}, zu: {}, gespeichert: { _, _ in }, gescheitert: { _ in }, geaendert: { Task { nil } })
                .environment(a.sitzung())
        }
    }

    func testBlattKuendigung() async {
        await blatt(.loeschen, Attrappe(), erwartet: [Kuendigung.titel])
    }

    /// Profil nicht ladbar: das Formular hat keine Werte und sagt das.
    func testBlattOhneProfil() async {
        let a = Attrappe()
        a.setze("mein_profil", .fehler("P0001", "Dein Profil ist gerade nicht lesbar."))
        await blatt(.daten, a, erwartet: ["Meine Daten"], schemata: [.hell])
    }

    // MARK: - Push-Schalter

    func testPushSchalter() async {
        let a = Attrappe()
        await pruefe("push-schalter", schemata: [.hell], erwartet: [PushSchalter.titel]) {
            VStack {
                PushSchalter(symbol: "bell")
                PushSchalter(beschreibung: "Wenn sich an deinen Buchungen etwas ändert.")
            }
            .background(Farbe.bg)
            .environment(a.sitzung())
        }
        // Ohne gemerkte Marke fragt der Schalter die Datenbank gar nicht erst.
        XCTAssertTrue(a.aufrufe("push_geraet_aktiv").isEmpty)
    }

}
