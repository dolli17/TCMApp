import XCTest
@testable import TCMuckensturm

/**
 * Die Ansichtslogik des Onboardings, dieselben Faelle wie OnboardingLogikTest
 * in apps/android. Schritte und was Pflicht ist, kommen aus mein_onboarding
 * (packages/core/src/beispiele/mein_onboarding-offen.json); die App ordnet nur ein.
 */
final class OnboardingTests: XCTestCase {
    /// Ein Kind mit offenem Onboarding: nur das Passwort ist erledigt.
    private var kind: OnboardingZustand {
        let onboarding = Onboarding.meinOnboardingLesen(Leser.parse(try! Beispiel.beispiel("mein_onboarding-offen")))
        let profil = Profil.meinProfilLesen(Leser.parse("""
        {"id":"k1","vorname":"Kian","nachname":"Neumitglied","geburtsdatum":"2014-09-19","geschlecht":"maennlich",
         "telefon":null,"mobil":"0170 1","strasse":"Hauptstr. 1","plz":"70372","ort":"Stuttgart"}
        """))
        return OnboardingZustand(
            onboarding: onboarding, profil: profil,
            dokumente: [Zustimmung(code: "satzung", titel: "Satzung", fassung: 1)],
            merkmale: [Einwilligung(code: "foto", name: "Fotos und Veröffentlichung", beschreibung: nil, gesetzt: false, darfIch: true)]
        )
    }

    private func erledigt(_ z: OnboardingZustand, _ keys: OnboardingSchrittKey...) -> OnboardingZustand {
        var z = z
        z.onboarding.schritte = z.onboarding.schritte.map { s in
            keys.contains { $0.rawValue == s.schluessel }
                ? OnboardingSchritt(schluessel: s.schluessel, pflicht: s.pflicht, erledigt: true, titel: s.titel) : s
        }
        return z
    }

    // MARK: - Stammdaten

    private let gueltig: [String: String] = [
        "vorname": "Nora", "nachname": "Neumitglied", "titel": "", "geburtsdatum": "19.09.1992", "geschlecht": "weiblich",
        "strasse": "Hauptstr. 1", "plz": "70372", "ort": "Stuttgart", "telefon": "", "mobil": "0170 1234567",
    ]

    func testStammdatenGueltig() {
        XCTAssertEqual(OnboardingLogik.pruefeStammdaten(gueltig, heute: "2026-10-29"), .ok("1992-09-19"))
    }

    func testStammdatenNennenDasFeld() {
        let faelle: [(String, String, String, String)] = [
            ("vorname", " ", "vorname", "Vorname fehlt."),
            ("nachname", "", "nachname", "Nachname fehlt."),
            ("geburtsdatum", "", "geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben."),
            ("geburtsdatum", "31.02.2000", "geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben."),
            ("geburtsdatum", "01.01.85", "geburtsdatum", "Das Geburtsdatum liegt in der Zukunft. Bitte das Jahr vierstellig angeben."),
            ("geburtsdatum", "01.01.1899", "geburtsdatum", "Bitte ein gültiges Geburtsdatum angeben."),
            ("geschlecht", "", "geschlecht", "Bitte das Geschlecht wählen."),
            ("strasse", "", "strasse", "Straße fehlt."),
            ("plz", "", "plz", "Postleitzahl fehlt."),
            ("ort", "", "ort", "Ort fehlt."),
            ("mobil", "", "telefon", "Bitte Telefon oder Mobil angeben."),
        ]
        for (feld, wert, erwartetesFeld, meldung) in faelle {
            var w = gueltig
            w[feld] = wert
            XCTAssertEqual(
                OnboardingLogik.pruefeStammdaten(w, heute: "2026-10-29"),
                .fehler(.init(feld: erwartetesFeld, meldung: meldung)),
                "\(feld)=\(wert)"
            )
        }
    }

    /// Die Werte des Enums geschlecht, nicht mehr male/female.
    func testGeschlechter() {
        XCTAssertEqual(OnboardingLogik.geschlechter.map(\.wert), ["weiblich", "maennlich", "divers"])
    }

    func testStammdatenWerteAusDemProfil() {
        let w = OnboardingLogik.stammdatenWerte(kind.profil)
        XCTAssertEqual(Set(w.keys), Set(OnboardingLogik.stammdatenFelder))
        XCTAssertEqual(w["geburtsdatum"], "19.09.2014")
        XCTAssertEqual(w["geschlecht"], "maennlich")
        XCTAssertEqual(w["telefon"], "")
    }

    func testDatum() {
        XCTAssertEqual(OnboardingLogik.isoZuDeutsch("2026-09-29"), "29.09.2026")
        XCTAssertEqual(OnboardingLogik.isoZuDeutsch("2026-09-29T10:00:00+00:00"), "29.09.2026")
        XCTAssertEqual(OnboardingLogik.isoZuDeutsch(nil), "")
        XCTAssertEqual(OnboardingLogik.deutschZuIso("29.09.2026"), "2026-09-29")
        XCTAssertEqual(OnboardingLogik.deutschZuIso("29.9.26"), "2026-09-29")
        XCTAssertEqual(OnboardingLogik.deutschZuIso(" 2026-09-29 "), "2026-09-29")
        XCTAssertNil(OnboardingLogik.deutschZuIso("29.02.2026"))
        XCTAssertNil(OnboardingLogik.deutschZuIso("29.09.026"))
        XCTAssertNil(OnboardingLogik.deutschZuIso("gestern"))
        let d = OnboardingLogik.datum(ausDeutsch: "19.09.2014")!
        XCTAssertEqual(OnboardingLogik.deutsch(d), "19.09.2014")
    }

    // MARK: - Ablauf

    func testAktuellerSchritt() {
        // Ohne Wahl der erste offene Pflichtschritt, mit Wahl dieser.
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: kind).key, .stammdaten)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: kind).index, 1)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: .tennis, zustand: kind).index, 6)
        XCTAssertEqual(OnboardingLogik.kopfKicker(index: 1, anzahl: kind.schritte.count), "Konto einrichten · Schritt 2 von 8")
        XCTAssertEqual(Array(OnboardingLogik.fortschritt(kind.schritte, index: 1).prefix(3)), [.erledigt, .jetzt, .offen])
        // Alles Pflichtige erledigt: der letzte Schritt vor der Freischaltung.
        let fertig = erledigt(kind, .stammdaten, .rechtliches, .notfallkontakt, .mandat)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: fertig).key, .mandat)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: fertig).index, 4)
    }

    /// Nach dem Mandat schaltet onboarding_abschliessen frei; danach kein Weg zurueck in die Pflicht.
    func testLetzterVorAbschluss() {
        XCTAssertEqual(OnboardingLogik.letzterVorAbschluss(kind.schritte), 4)
        XCTAssertEqual(OnboardingLogik.ersterErreichbarer(kind.schritte, freigeschaltet: false), 0)
        XCTAssertEqual(OnboardingLogik.ersterErreichbarer(kind.schritte, freigeschaltet: true), 5)
        // Ohne Mandat (etwa wenn kein Beitrag faellig ist) endet die Pflicht frueher.
        XCTAssertEqual(OnboardingLogik.letzterVorAbschluss(kind.schritte.filter { $0.key != .mandat }), 3)
        // Nur freiwillige Schritte: alles ist nach der Freischaltung.
        let nurFreiwillig = kind.schritte.filter { [.tennis, .einstellungen].contains($0.key) }
        XCTAssertEqual(OnboardingLogik.letzterVorAbschluss(nurFreiwillig), -1)
        XCTAssertEqual(OnboardingLogik.ersterErreichbarer(nurFreiwillig, freigeschaltet: true), 0)
    }

    /// Faellt der gewaehlte Schritt weg, der erste; ganz ohne Schritte die Stammdaten.
    func testGewaehlterSchrittFaelltWeg() {
        var z = kind
        z.onboarding.schritte = z.onboarding.schritte.filter { $0.key != .notfallkontakt }
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: .notfallkontakt, zustand: z).key, .passwort)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: .notfallkontakt, zustand: z).index, 0)
        z.onboarding.schritte = []
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: z).key, .stammdaten)
    }

    /// Die Seite "freigeschaltet" nennt die freiwilligen Schritte nach dem Mandat.
    func testFreiwilligeSchritte() {
        let f = OnboardingLogik.freiwillige(kind)
        XCTAssertEqual(f.map(\.key), [.einwilligungen, .tennis, .einstellungen])
        XCTAssertEqual(f.map(\.unterzeile), ["Fotos und Veröffentlichung", "LK und nuLiga-ID", "E-Mails und Mitteilungen"])
        var ohne = kind
        ohne.merkmale = []
        XCTAssertEqual(OnboardingLogik.freiwillige(ohne).first?.unterzeile, "Freiwillige Angaben")
        XCTAssertEqual(OnboardingLogik.nochSchritte(1), "Noch ein kurzer Schritt")
        XCTAssertEqual(OnboardingLogik.nochSchritte(3), "Noch drei kurze Schritte")
        XCTAssertEqual(OnboardingLogik.nochSchritte(7), "Noch 7 kurze Schritte")
    }

    func testNotfallAusDemProfil() {
        XCTAssertTrue(OnboardingLogik.notfall(kind.profil) == ("", "", ""))
        var p = kind.profil
        p.notfallName = "Opa"
        p.notfallBeziehung = "Großvater"
        XCTAssertTrue(OnboardingLogik.notfall(p) == ("Opa", "", "Großvater"))
    }

    func testTexte() {
        XCTAssertEqual(OnboardingLogik.zustimmungstext(code: "satzung", titel: "Satzung"), "Ich akzeptiere die Satzung.")
        XCTAssertEqual(
            OnboardingLogik.zustimmungstext(code: "datenschutz", titel: "Datenschutzerklärung"),
            "Ich habe die Datenschutzerklärung zur Kenntnis genommen."
        )
        XCTAssertEqual(
            OnboardingLogik.einleitung(.notfallkontakt, minderjaehrig: false),
            "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Freiwillig – du kannst den Schritt überspringen."
        )
        XCTAssertTrue(OnboardingLogik.einleitung(.notfallkontakt, minderjaehrig: true).hasSuffix("Pflicht."))
        let d = Zustimmung(code: "satzung", titel: "Satzung", fassung: 1)
        XCTAssertEqual(OnboardingLogik.fassung(d), "Fassung 1")
        XCTAssertEqual(OnboardingLogik.fassung(Zustimmung(code: "satzung", titel: "Satzung", fassung: nil, offen: false)), "Fassung – · bereits zugestimmt")
    }

    /// Den Mandatstext liefert mandat_vorschau; ohne ihn der Satz aus der Entscheidung vom 10.12.2026.
    func testMandatstext() {
        var m = MandatVorschau(moeglich: true, glaeubigerName: "TC", glaeubigerId: "DE98", inhaber: "Eva", volljaehrig: true, mandatstext: "aus der Datenbank")
        XCTAssertEqual(OnboardingLogik.mandatstext(m), "aus der Datenbank")
        m.mandatstext = " "
        XCTAssertNil(OnboardingLogik.mandatstext(m))
        XCTAssertNil(OnboardingLogik.mandatstext(nil))
        XCTAssertEqual(OnboardingLogik.mandatFehlt, "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.")
        // Der Text aus dem Beispiel kommt beim Lesen mit.
        XCTAssertNotNil(OnboardingLogik.mandatstext(kind.mandat))
    }

    /// N-d: ohne Mandatstext, mit moeglich = false oder ganz ohne Vorschau derselbe Satz und ein gesperrter Knopf.
    func testMandatSchritt() {
        let gut = MandatVorschau(moeglich: true, glaeubigerName: "TC", glaeubigerId: "DE98", inhaber: "Eva", volljaehrig: true, mandatstext: "aus der Datenbank")
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: false, vorschau: gut), .formular(mandatstext: "aus der Datenbank"))
        var ohneText = gut
        ohneText.mandatstext = nil
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: false, vorschau: ohneText), .gesperrt)
        var unmoeglich = gut
        unmoeglich.moeglich = false
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: false, vorschau: unmoeglich), .gesperrt, "Gläubigerdaten fehlen: derselbe Satz")
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: false, vorschau: nil), .gesperrt, "Ohne Vorschau")
        // Liegt eines vor, zaehlt die Vorschau nicht.
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: true, vorschau: nil), .liegtVor)
        XCTAssertEqual(OnboardingLogik.mandatSchritt(erledigt: true, vorschau: gut), .liegtVor)
    }

    /**
     * N-e: Fuer ein vertretenes oder minderjaehriges Kind liefert die Datenbank
     * keinen Schritt mandat mehr (Teil 21, S8). Die Schrittliste laeuft dann
     * ohne Luecke: der Notfallkontakt ist der letzte Pflichtschritt, danach
     * schaltet onboarding_abschliessen frei, ein gewaehltes "mandat" faellt
     * auf den ersten Schritt zurueck.
     */
    func testSchrittlisteOhneMandat() throws {
        let json = Beispiel.objekt("mein_onboarding-offen") { o in
            o["schritte"] = (o["schritte"] as? [[String: Any]] ?? []).filter { ($0["schluessel"] as? String) != "mandat" }
            o["minderjaehrig"] = true
        }
        var z = kind
        z.onboarding = Onboarding.meinOnboardingLesen(Leser.parse(json))
        let keys = z.schritte.compactMap(\.key)
        XCTAssertFalse(keys.contains(.mandat))
        XCTAssertEqual(keys, [.passwort, .stammdaten, .rechtliches, .notfallkontakt, .einwilligungen, .tennis, .einstellungen])
        XCTAssertNil(z.schritt(.mandat))
        XCTAssertFalse(z.erledigt(.mandat))
        // Der letzte Pflichtschritt ist der Notfallkontakt.
        XCTAssertEqual(OnboardingLogik.letzterVorAbschluss(z.schritte), 3)
        XCTAssertEqual(z.schritte[3].key, .notfallkontakt)
        XCTAssertEqual(OnboardingLogik.freiwillige(z).map(\.key), [.einwilligungen, .tennis, .einstellungen])
        // Alles Pflichtige erledigt: kein offener Pflichtschritt, der Assistent steht am Notfallkontakt.
        let fertig = erledigt(z, .passwort, .stammdaten, .rechtliches, .notfallkontakt)
        XCTAssertNil(fertig.naechsterPflichtschritt)
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: nil, zustand: fertig).key, .notfallkontakt)
        // Ein alter Verweis auf "mandat" (etwa aus einer gemerkten Wahl) faellt auf den ersten Schritt zurueck.
        XCTAssertEqual(OnboardingLogik.aktuell(gewaehlt: .mandat, zustand: fertig).index, 0)
        XCTAssertEqual(OnboardingLogik.ersterErreichbarer(fertig.schritte, freigeschaltet: true), 4)
        XCTAssertEqual(OnboardingLogik.fortschritt(fertig.schritte, index: 3).count, 7)
    }

    func testMailbenachrichtigung() {
        let optionen = ["alle", "wichtige", "keine"]
        XCTAssertEqual(OnboardingLogik.mailWert(nil, optionen: optionen), "wichtige")
        XCTAssertEqual(OnboardingLogik.mailWert("alle", optionen: optionen), "alle")
        XCTAssertEqual(OnboardingLogik.mailWert("quatsch", optionen: optionen), "wichtige")
        // Noch nichts gesetzt: speichern, auch wenn die Vorgabe bleibt.
        XCTAssertTrue(OnboardingLogik.mailSpeichern(gewaehlt: "wichtige", gespeichert: nil))
        XCTAssertFalse(OnboardingLogik.mailSpeichern(gewaehlt: "alle", gespeichert: "alle"))
        XCTAssertTrue(OnboardingLogik.mailSpeichern(gewaehlt: "keine", gespeichert: "alle"))
    }

    // MARK: - IBAN

    func testIban() {
        for gut in ["DE89370400440532013000", "DE89 3704 0044 0532 0130 00", "de89370400440532013000",
                    "GB82WEST12345698765432", "AT611904300234573201", "CH9300762011623852957", "DE89-3704-0044-0532-0130-00"] {
            XCTAssertTrue(Iban.istGueltig(gut), gut)
        }
        for schlecht in ["DE88370400440532013000", "DE00370400440532013000", "DE89370400440532010300",
                         "DE8937040044053201300", "DE893704004405320130000", "", "keine iban", "1234567890"] {
            XCTAssertFalse(Iban.istGueltig(schlecht), schlecht)
        }
        XCTAssertFalse(Iban.istGueltig(nil))
        XCTAssertEqual(Iban.normalisiert(" de89 3704-0044 "), "DE8937040044")
    }

    // MARK: - Kind wartet auf das Elternteil (TCM-111), dieselben Faelle wie onboarding.test.ts

    func testWartetAufElternteil() {
        let ida = MeinOnboarding(personId: "ida", minderjaehrig: true, offeneRechtstexte: ["beitragsordnung", "datenschutz", "satzung"])
        let vorgabe = ["plaetze_buchen", "getraenke", "veranstaltungen"]
        func wartet(_ o: MeinOnboarding, _ erlaubt: [String], von id: String? = "ida") -> Bool {
            Onboarding.wartetAufElternteil(o, eigeneId: id, erlaubt: erlaubt)
        }
        XCTAssertTrue(wartet(ida, vorgabe))
        XCTAssertTrue(wartet(ida, []), "Einstellung nicht lesbar")
        XCTAssertFalse(wartet(ida, vorgabe + ["daten_aendern", "einwilligungen"]))
        XCTAssertTrue(wartet(ida, ["daten_aendern"]), "Rechtstexte offen, Einwilligungen nicht erlaubt")
        var ohneTexte = ida
        ohneTexte.offeneRechtstexte = []
        XCTAssertFalse(wartet(ohneTexte, ["daten_aendern"]))
        XCTAssertTrue(wartet(ohneTexte, ["einwilligungen"]), "Abschliessen braucht daten_aendern")
        var fertig = ida
        fertig.abgeschlossenAm = "2026-12-15T10:00:00Z"
        XCTAssertFalse(wartet(fertig, []))
        var erwachsen = ida
        erwachsen.minderjaehrig = false
        XCTAssertFalse(wartet(erwachsen, []))
        XCTAssertFalse(wartet(ida, [], von: "eva"), "Das Elternteil richtet es ein")
        XCTAssertFalse(wartet(ida, [], von: nil))
    }

    /// Das Passwort setzt das Kind selbst, erst danach steht der Hinweis da.
    func testOffenesPasswortGehtDemWartenVor() {
        func ida(passwort: Bool) -> MeinOnboarding {
            MeinOnboarding(
                personId: "ida", minderjaehrig: true,
                schritte: Onboarding.onboardingSchritte([("passwort", true, passwort), ("stammdaten", true, false)])
            )
        }
        XCTAssertFalse(OnboardingLogik.zeigtWarten(ida(passwort: false), eigeneId: "ida"))
        XCTAssertTrue(OnboardingLogik.zeigtWarten(ida(passwort: true), eigeneId: "ida"))
    }
}
