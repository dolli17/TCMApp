import XCTest
@testable import TCMuckensturm

/**
 * Konto: Pruefung der Stammdaten (wie private.person_eingabe), Kuendigung
 * und Konto loeschen, CHARGE_KIND_LABEL und merkmalBeschreibung gegen die
 * Golden Files, das Lesen der Konto-Modelle und die View-Logik.
 */
final class KontoTests: XCTestCase {
    private func lies<T: Decodable>(_ json: String, als _: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    struct Fall<Input: Decodable, Output: Decodable>: Decodable {
        let name: String
        let input: Input
        let output: Output
    }

    private func faelle<I: Decodable, O: Decodable>(_ datei: String, _: I.Type, _: O.Type) throws -> [Fall<I, O>] {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: datei, withExtension: "json", subdirectory: "golden"),
            "\(datei).json fehlt im Testbundle"
        )
        let liste = try JSONDecoder().decode([Fall<I, O>].self, from: Data(contentsOf: url))
        XCTAssertFalse(liste.isEmpty, datei)
        return liste
    }

    // MARK: - Profil.pruefen (private.person_eingabe)

    private let gueltig: [String: String?] = [
        "vorname": "Anna", "nachname": "Meier", "titel": "", "telefon": "",
        "mobil": "0170 1234567", "strasse": "Bahnhofstr. 20", "plz": "70376", "ort": "Stuttgart",
    ]

    private func mit(_ feld: String, _ wert: String?) -> [String: String?] {
        var w = gueltig
        w[feld] = wert
        return w
    }

    func testNimmtVollstaendigenDatensatzAn() {
        XCTAssertNil(Profil.pruefen(gueltig))
    }

    func testErlaubtLeereOptionaleFelder() {
        var w = gueltig
        for f in ["mobil", "strasse", "plz", "ort"] { w[f] = "" }
        XCTAssertNil(Profil.pruefen(w))
    }

    func testBestehtAufVorUndNachname() {
        XCTAssertEqual(Profil.pruefen(mit("vorname", "   ")), .init(feld: "vorname", meldung: "Der Vorname fehlt oder ist zu lang."))
        XCTAssertEqual(Profil.pruefen(mit("nachname", "")), .init(feld: "nachname", meldung: "Der Nachname fehlt oder ist zu lang."))
    }

    func testAuswahlUndDatum() {
        XCTAssertEqual(Profil.pruefen(mit("geschlecht", "male"))?.meldung, "Bitte ein Geschlecht wählen.")
        XCTAssertNil(Profil.pruefen(mit("geschlecht", "divers")))
        XCTAssertEqual(Profil.pruefen(mit("geburtsdatum", "01.10.2014"))?.meldung, "Bitte ein Datum angeben.")
        XCTAssertEqual(Profil.pruefen(mit("geburtsdatum", "2030-01-01"), heute: "2026-12-10")?.meldung, "Das Geburtsdatum liegt in der Zukunft.")
        XCTAssertEqual(Profil.pruefen(mit("staatsangehoerigkeit", "DEU"))?.feld, "staatsangehoerigkeit")
    }

    func testLaengen() {
        XCTAssertNil(Profil.pruefen(mit("telefon", String(repeating: "1", count: 50))))
        XCTAssertEqual(Profil.pruefen(mit("telefon", String(repeating: "1", count: 51)))?.feld, "telefon")
        XCTAssertEqual(Profil.pruefen(mit("strasse", String(repeating: "a", count: 201)))?.meldung, "Höchstens 200 Zeichen.")
    }

    func testErsterFehlerInFeldReihenfolge() {
        var w = mit("telefon", String(repeating: "1", count: 51))
        w["vorname"] = ""
        XCTAssertEqual(Profil.pruefen(w)?.feld, "vorname")
    }

    func testSpeichernNurGeaenderteFelder() {
        XCTAssertEqual(Profil.speichern(eingabe: gueltig, bisher: gueltig), .nichtsGeaendert)
        // Nur Leerraum geaendert zaehlt nicht.
        XCTAssertEqual(Profil.speichern(eingabe: mit("ort", " Stuttgart "), bisher: gueltig), .nichtsGeaendert)
        XCTAssertEqual(Profil.speichern(eingabe: mit("ort", "  Ludwigsburg "), bisher: gueltig), .senden(["ort": "Ludwigsburg"]))
        // Leeren schickt null: person_aendern leert dann das Feld.
        XCTAssertEqual(Profil.speichern(eingabe: mit("mobil", ""), bisher: gueltig), .senden(["mobil": String?.none]))
        XCTAssertEqual(
            Profil.speichern(eingabe: mit("vorname", ""), bisher: gueltig),
            .fehler(.init(feld: "vorname", meldung: "Der Vorname fehlt oder ist zu lang."))
        )
    }

    /// Name und Telefon des Notfallkontakts: beides oder keins; aendert sich eins, gehen beide mit.
    func testNotfallkontakt() {
        XCTAssertEqual(
            Profil.pruefen(["notfall_name": " ", "notfall_telefon": "0711 1"]),
            .init(feld: "notfall_name", meldung: Profil.notfallPaarText)
        )
        XCTAssertNil(Profil.pruefen(["notfall_name": "", "notfall_telefon": ""]))
        XCTAssertEqual(Profil.pruefen(["notfall_name": "Eva", "notfall_telefon": ""])?.feld, "notfall_telefon")
        let bisher: [String: String?] = ["notfall_name": "Eva", "notfall_telefon": "0711 1"]
        XCTAssertEqual(
            Profil.speichern(eingabe: ["notfall_name": "Eva", "notfall_telefon": "0711 2"], bisher: bisher),
            .senden(["notfall_telefon": "0711 2", "notfall_name": "Eva"])
        )
    }

    // MARK: - Kuendigung und Konto loeschen

    func testKuendigungPruefen() {
        XCTAssertEqual(Kuendigung.pruefen(""), .ok(grund: nil))
        XCTAssertEqual(Kuendigung.pruefen("   "), .ok(grund: nil))
        XCTAssertEqual(Kuendigung.pruefen(nil), .ok(grund: nil))
        XCTAssertEqual(Kuendigung.pruefen("  Ich ziehe weg. "), .ok(grund: "Ich ziehe weg."))
        XCTAssertEqual(Kuendigung.pruefen(String(repeating: "a", count: 500)), .ok(grund: String(repeating: "a", count: 500)))
        XCTAssertEqual(Kuendigung.pruefen(String(repeating: "a", count: 501)), .fehler(Kuendigung.grundZuLang))
    }

    func testKontoLoeschenBestaetigung() {
        XCTAssertNil(KontoLoeschen.pruefen(" Brandt ", nachname: "Brandt"))
        XCTAssertEqual(KontoLoeschen.pruefen("Brand", nachname: "Brandt"), KontoLoeschen.bestaetigungFalsch)
        XCTAssertEqual(KontoLoeschen.pruefen("", nachname: "Brandt"), KontoLoeschen.bestaetigungFalsch)
    }

    // MARK: - Golden Files

    func testChargeKindLabel() throws {
        struct In: Decodable { let kind: String }
        let liste = try faelle("CHARGE_KIND_LABEL", In.self, String.self)
        for f in liste {
            XCTAssertEqual(Forderungen.chargeKindLabel(f.input.kind), f.output, f.name)
        }
        // Dieselbe Reihenfolge wie CHARGE_KINDS
        XCTAssertEqual(liste.map(\.input.kind), Forderungen.arten.map(\.0))
    }

    func testMerkmalBeschreibung() throws {
        struct In: Decodable { let code: String; let beschreibung: String; let sicht: Merkmaltexte.Sicht }
        for f in try faelle("merkmalBeschreibung", In.self, String.self) {
            XCTAssertEqual(
                Merkmaltexte.merkmalBeschreibung(code: f.input.code, beschreibung: f.input.beschreibung, sicht: f.input.sicht),
                f.output, f.name
            )
        }
    }

    // MARK: - Lesen und Anzeigen

    private func profil(_ json: String) -> MeinProfil { Profil.meinProfilLesen(Leser.parse(json)) }

    func testMeinProfil() {
        let p = profil("""
        {"id":"p1","vorname":"Max","nachname":"Muster","titel":null,"telefon":"0711 1","mitglied":true,
         "mitgliedschaft":{"nummer":"0042","beginn":"2019-04-01","ende":null,"gekuendigt_am":null}}
        """)
        XCTAssertNil(p.titel)
        XCTAssertEqual(p.telefon, "0711 1")
        XCTAssertEqual(KontoLogik.marken(p), ["Mitglied seit 2019"])
        XCTAssertEqual(KontoLogik.initialen(vorname: "max", nachname: "Muster"), "MM")
        XCTAssertEqual(KontoLogik.profilTitel(p), "Max Muster")
        XCTAssertEqual(KontoLogik.profilTitel(nil), "Persönlich und Einstellungen")

        // Kein Mitglied (nur Abrechnung): keine Marke.
        XCTAssertEqual(KontoLogik.marken(profil(#"{"id":"p2","vorname":"Eva","nachname":"E","mitglied":false}"#)), [])
    }

    private func forderungen(_ json: String) -> [ForderungZeile] { Abrechnung.meineForderungenLesen(Leser.parse(json)) }

    func testForderungenUndSumme() {
        let f = forderungen("""
        [{"id":"1","art":"beitrag","bezeichnung":"Beitrag","zeitraum":"2026","betrag_cent":12000,"faellig_ab":"2026-11-02",
          "einzugstag":"2026-12-18","stand":"angekuendigt","person":"Max","person_id":"p1","zahlt":"Max"},
         {"id":"2","art":"getraenke","bezeichnung":"Getränke September 2026","betrag_cent":850,"faellig_ab":"2026-10-01",
          "stand":"ruecklaeufer","person":"Max","person_id":"p1"},
         {"id":"3","art":"gastgebuehr","bezeichnung":"Gastgebühr","betrag_cent":500,"faellig_ab":"2026-10-01","stand":"eingezogen",
          "person":"Max","person_id":"p1"},
         {"id":"4","art":"neu","bezeichnung":"","betrag_cent":100,"faellig_ab":"2026-10-01","stand":"offen","person":"Max","person_id":"p1"}]
        """)
        let offen = KontoLogik.offen(f)
        XCTAssertEqual(offen.map(\.id), ["1", "2", "4"])
        XCTAssertEqual(KontoLogik.summe(offen: offen, getraenkeLaufend: 1250), 12000 + 850 + 100 + 1250)
        XCTAssertEqual(KontoLogik.posten(offen: offen, getraenkeLaufend: 1250), 4)
        XCTAssertEqual(KontoLogik.zurueck(offen), 1)
        XCTAssertEqual(KontoLogik.forderungTitel(f[0]), "Beitrag 2026")
        XCTAssertEqual(KontoLogik.forderungTitel(f[1]), "Getränke September 2026")
        XCTAssertEqual(KontoLogik.naechsterEinzug(f), "18.12.")
        XCTAssertEqual(KontoLogik.statusmarke(stand: "angekuendigt", einzugstag: "2026-11-02"), Statusmarke(text: "Einzug am 02.11.2026", ton: .gold))
        XCTAssertEqual(KontoLogik.statusmarke(stand: "ruecklaeufer", einzugstag: nil).ton, .rot)
        XCTAssertEqual(KontoLogik.statusmarke(stand: "laufend", einzugstag: nil).text, "läuft noch")
        XCTAssertNil(KontoLogik.zurueckText(0))
        XCTAssertNotNil(KontoLogik.zurueckText(1))
    }

    /// Ganze Stunden ohne Komma; Bruchteile werden nicht gerundet (wie Kern und Android).
    func testArbeitsdienst() {
        let offen = Arbeitsdienst(jahr: 2026, soll: 10, ist: 4, fehlend: 6)
        XCTAssertEqual(KontoLogik.dienstWert(offen), "4 / 10 h")
        XCTAssertEqual(KontoLogik.dienstText(offen), Arbeitsstunden.arbeitsdienstText(offen.stand).satz)
        XCTAssertEqual(KontoLogik.dienstAnteil(offen), 0.4, accuracy: 0.0001)
        let fertig = Arbeitsdienst(jahr: 2026, soll: 10, ist: 12, fehlend: 0)
        XCTAssertEqual(KontoLogik.dienstAnteil(fertig), 1)
        let ohne = Arbeitsdienst(jahr: 2026, soll: 0, ist: 2, fehlend: 0)
        XCTAssertEqual(KontoLogik.dienstWert(ohne), "2 h")
        XCTAssertEqual(KontoLogik.dienstAnteil(ohne), 0)
        let halb = Arbeitsdienst(jahr: 2026, soll: 1.5, ist: 0.5, fehlend: 1)
        XCTAssertEqual(KontoLogik.dienstWert(halb), "0,5 / 1,5 h")
        XCTAssertEqual(halb.stand.ist, 0.5)
    }

    func testMandat() {
        let m = Abrechnung.meinMandatLesen(Leser.parse("""
        {"mandat":{"id":"m1","referenz":"TCM-0042","erteilt_am":"2024-03-01","stand":"aktiv","inhaber":"Max Muster",
          "bank":null,"iban_ende":"4321","beendet_am":null},
         "zahlt_fuer":[{"id":"k1","vorname":"Lena","nachname":"Muster"},{"id":"k2","vorname":"Tom","nachname":"Muster"}],
         "braucht_mandat":true}
        """))
        let zeilen = KontoLogik.mandatZeilen(m)
        XCTAssertEqual(zeilen.map(\.0), ["Kontoinhaber", "IBAN", "Bank", "Mandatsreferenz", "Erteilt am"])
        XCTAssertEqual(zeilen.map(\.1), ["Max Muster", "•••• 4321", "–", "TCM-0042", "01.03.2024"])
        XCTAssertEqual(KontoLogik.ibanMaskiert(m), "•••• •••• •••• 4321")
        XCTAssertEqual(KontoLogik.zahltFuerText(m), "Gilt auch für Lena und Tom")
        let ohne = Abrechnung.meinMandatLesen(Leser.parse(#"{"mandat":null,"zahlt_fuer":[],"braucht_mandat":true}"#))
        XCTAssertEqual(KontoLogik.mandatZeilen(ohne).count, 0)
        XCTAssertNil(KontoLogik.zahltFuerText(ohne))
    }

    // MARK: - Teil 22 (N-a, N-c, N-d)

    private func zahler(selbst: Bool, mandat: Bool, vorname: String = "Eva", nachname: String = "Elternteil") -> BeitragsZahler {
        BeitragsZahler(personId: "e", vorname: vorname, nachname: nachname, selbst: selbst, hatMandat: mandat)
    }

    /// N-c: wer fuer die gewaehlte Person zahlt, wie konto/abrechnung im Web.
    func testZahlerText() {
        XCTAssertEqual(KontoLogik.zahlerText(zahler(selbst: false, mandat: true)), "Zahlt Eva Elternteil · Mandat aktiv")
        XCTAssertEqual(KontoLogik.zahlerText(zahler(selbst: true, mandat: true)), "Mandat aktiv")
        XCTAssertEqual(KontoLogik.zahlerText(zahler(selbst: false, mandat: false)), "Noch kein Mandat – der Vorstand meldet sich.")
        XCTAssertEqual(KontoLogik.zahlerText(zahler(selbst: true, mandat: false)), KontoLogik.mandatFehlt)
        XCTAssertEqual(KontoLogik.zahlerText(zahler(selbst: false, mandat: true, nachname: "")), "Zahlt Eva · Mandat aktiv")
        XCTAssertNil(KontoLogik.zahlerText(nil))
    }

    /// N-d: ohne aktives Mandat der neue Satz; fuer eine andere Person nur der Zahler, nie die eigenen Bankdaten.
    func testBankAnzeige() {
        let aktiv = Abrechnung.meinMandatLesen(Leser.parse(#"{"mandat":{"id":"m1","referenz":"R","erteilt_am":"2024-03-01","stand":"aktiv"}}"#))
        let beendet = Abrechnung.meinMandatLesen(Leser.parse(#"{"mandat":{"id":"m1","referenz":"R","erteilt_am":"2024-03-01","stand":"widerrufen"}}"#))
        let ohne = MeinMandat()
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(aktiv), beitrag: nil), .mandat(aktiv))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(ohne), beitrag: nil), .satz("Noch kein Mandat – der Vorstand meldet sich."))
        // Z-m (Teil 23): ein widerrufenes eigenes Mandat steht mit seiner Marke da, nicht als "Noch kein Mandat".
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(beendet), beitrag: nil), .mandat(beendet))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(nil), beitrag: nil), .satz(KontoLogik.mandatFehlt))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .fehler("weg"), beitrag: nil), .fehler("weg"))
        XCTAssertFalse(KontoLogik.mandatAktiv(beendet))
        XCTAssertTrue(KontoLogik.mandatAktiv(aktiv))
        // Fuer Kai: der Zahler aus mein_beitrag, das eigene Mandat zaehlt nicht.
        let kai = MeinBeitrag(personId: "k", zahler: zahler(selbst: false, mandat: true))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: false, mandat: .wert(aktiv), beitrag: .wert(kai)), .satz("Zahlt Eva Elternteil · Mandat aktiv"))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: false, mandat: .wert(aktiv), beitrag: .wert(MeinBeitrag())), .satz(KontoLogik.mandatFehlt))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: false, mandat: .wert(aktiv), beitrag: .fehler("nein")), .fehler("nein"))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: false, mandat: nil, beitrag: nil), .satz(KontoLogik.mandatFehlt))
    }

    /// N-a: der Schalter nur fuer ein gewaehltes, vertretenes, minderjaehriges Kind; nie fuer die eigene Person.
    func testZugangPausierenFuer() {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "E", minderjaehrig: true, art: "vertretung")
        let erwachsen = IchPerson(id: "opa", vorname: "Otto", nachname: "E", minderjaehrig: false, art: "vertretung")
        let pia = IchPerson(id: "pia", vorname: "Pia", nachname: "E", minderjaehrig: true, art: "zahler")
        let ich = testIch(id: "eva", vorname: "Eva", weitere: [kai, erwachsen, pia])
        let selbst = ich.personen[0]
        XCTAssertEqual(KontoLogik.pausierenFuer(ich, gewaehlt: kai), kai)
        XCTAssertNil(KontoLogik.pausierenFuer(ich, gewaehlt: selbst), "Nie für die eigene Person")
        XCTAssertNil(KontoLogik.pausierenFuer(ich, gewaehlt: erwachsen), "Nur Minderjährige")
        XCTAssertNil(KontoLogik.pausierenFuer(ich, gewaehlt: pia), "Nicht für Personen, für die man nur zahlt")
        XCTAssertNil(KontoLogik.pausierenFuer(nil, gewaehlt: kai))
        XCTAssertNil(KontoLogik.pausierenFuer(ich, gewaehlt: nil))
        // Auch ein minderjaehriges Kind, das selbst angemeldet ist, pausiert sich nicht selbst.
        let kaiSelbst = testIch(id: "kai", vorname: "Kai")
        XCTAssertNil(KontoLogik.pausierenFuer(kaiSelbst, gewaehlt: IchPerson(id: "kai", vorname: "Kai", nachname: "E", minderjaehrig: true, art: "selbst")))
    }

    /// N-c, N-d: die Zeile "SEPA-Lastschrift" und der Satz unter den Posten auf der Abrechnungsseite.
    func testAbrechnungSepaUndFuss() {
        let aktiv = Abrechnung.meinMandatLesen(Leser.parse(#"{"mandat":{"id":"m1","referenz":"R","erteilt_am":"2024-03-01","stand":"aktiv","iban_ende":"0007"}}"#))
        let ohne: Abschnitt<MeinMandat?> = .wert(MeinMandat())
        let kai: Abschnitt<MeinBeitrag?> = .wert(MeinBeitrag(personId: "k", zahler: zahler(selbst: false, mandat: true)))
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: true, mandat: .wert(aktiv), beitrag: .wert(nil)), "Mandat aktiv · IBAN •••• 0007")
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: true, mandat: ohne, beitrag: .wert(nil)), "Noch kein Mandat – der Vorstand meldet sich.")
        XCTAssertNil(KontoLogik.abrechnungSepa(eigene: true, mandat: .fehler("weg"), beitrag: .wert(nil)), "Nach einem Fehler keine Behauptung")
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: false, mandat: .wert(aktiv), beitrag: kai), "Zahlt Eva Elternteil · Mandat aktiv")
        XCTAssertNil(KontoLogik.abrechnungSepa(eigene: false, mandat: .wert(aktiv), beitrag: .wert(MeinBeitrag())), "Ohne Zahler keine Zeile, wie im Web")
        XCTAssertNil(KontoLogik.abrechnungSepa(eigene: false, mandat: .wert(aktiv), beitrag: .fehler("x")))

        let getraenke = "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug."
        XCTAssertEqual(KontoLogik.abrechnungFuss(eigene: true, mandat: .wert(aktiv)), "Der Einzug läuft über dein SEPA-Mandat. " + getraenke)
        XCTAssertEqual(KontoLogik.abrechnungFuss(eigene: true, mandat: ohne), getraenke, "Ohne Mandat kein „dein SEPA-Mandat“")
        XCTAssertEqual(KontoLogik.abrechnungFuss(eigene: false, mandat: .wert(aktiv)), getraenke, "Für Kai nicht Evas Mandat")
    }

    /// N-a: nur mit Zugang des Kindes und nur, wenn das Profil zum Kind gehoert (wie das Web).
    func testZeigePausieren() {
        let kai = IchPerson(id: "kai", vorname: "Kai", nachname: "E", minderjaehrig: true, art: "vertretung")
        XCTAssertTrue(KontoLogik.zeigePausieren(kind: kai, profil: MeinProfil(id: "kai", hatZugang: true)))
        XCTAssertFalse(KontoLogik.zeigePausieren(kind: kai, profil: MeinProfil(id: "kai", hatZugang: false)), "Ohne Zugang nichts zu pausieren")
        XCTAssertFalse(KontoLogik.zeigePausieren(kind: kai, profil: MeinProfil(id: "eva", hatZugang: true)), "Profil noch von der vorigen Person")
    }

    /// N-a: Texte wie ZugangPausieren.tsx und zugangPausieren (konto/aktionen.ts).
    func testZugangPausierenTexte() {
        XCTAssertEqual(KontoLogik.pausierenTitel, "Zugang pausieren")
        XCTAssertEqual(KontoLogik.pausierenBeschreibung(vorname: "Kai", pausiert: false), "Solange der Zugang pausiert ist, kann sich Kai nicht anmelden.")
        XCTAssertEqual(KontoLogik.pausierenBeschreibung(vorname: "Kai", pausiert: true), "Kai kann sich gerade nicht anmelden. Buchungen und Daten bleiben.")
        XCTAssertEqual(KontoLogik.pausierenMeldung(vorname: "Kai", pausiert: true), "Der Zugang von Kai ist pausiert.")
        XCTAssertEqual(KontoLogik.pausierenMeldung(vorname: "Kai", pausiert: false), "Kai kann sich wieder anmelden.")
    }

    func testTagDatum() {
        XCTAssertEqual(KontoLogik.tagDatum("2026-10-29"), "29.10.2026")
        // 23:30 UTC ist in Berlin schon der naechste Tag.
        XCTAssertEqual(KontoLogik.tagDatum("2026-06-30T23:30:00+00:00"), "01.07.2026")
        XCTAssertEqual(KontoLogik.tagDatum("kaputt"), "kaputt")
    }

    func testMerkmaleBuendeln() throws {
        let z: [MerkmalZeile] = try lies("""
        [{"code":"foto","name":"Fotos","beschreibung":"Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? Bei Minderjährigen erteilt der Elternteil die Einwilligung.",
          "wertart":"ja_nein","mehrfach":false,"optionen":[],"option_wert":"true","option_bezeichnung":null,"textwert":null,
          "gesetzt_am":"2026-05-01T10:00:00+00:00","selbst_aenderbar":true,"darf_ich":true},
         {"code":"bereich","name":"Bereiche","beschreibung":"","wertart":"liste","mehrfach":true,
          "optionen":[{"wert":"jugend","bezeichnung":"Jugend"},{"wert":"technik","bezeichnung":"Technik"}],
          "option_wert":"jugend","option_bezeichnung":"Jugend","textwert":null,"gesetzt_am":"2026-05-01T10:00:00+00:00","selbst_aenderbar":true,"darf_ich":true},
         {"code":"bereich","name":"Bereiche","beschreibung":"","wertart":"liste","mehrfach":true,
          "optionen":[{"wert":"jugend","bezeichnung":"Jugend"},{"wert":"technik","bezeichnung":"Technik"}],
          "option_wert":"technik","option_bezeichnung":"Technik","textwert":null,"gesetzt_am":"2026-05-02T10:00:00+00:00","selbst_aenderbar":true,"darf_ich":true},
         {"code":"mail","name":"Benachrichtigungen","wertart":"liste","mehrfach":false,
          "optionen":[{"wert":"alle","bezeichnung":"Alle"},{"wert":"keine","bezeichnung":"Keine"}],
          "option_wert":null,"option_bezeichnung":null,"textwert":null,"selbst_aenderbar":true,"darf_ich":true},
         {"code":"ehrung","name":"Ehrung","wertart":"text","mehrfach":false,"optionen":null,
          "option_wert":null,"textwert":"25 Jahre","gesetzt_am":"2020-01-01T10:00:00+00:00","selbst_aenderbar":true,"darf_ich":false},
         {"code":"intern","name":"Intern","wertart":"text","selbst_aenderbar":false,"darf_ich":false}]
        """)
        let m = KontoLogik.merkmale(z)
        XCTAssertEqual(m.map(\.code), ["foto", "bereich", "mail", "ehrung"])
        XCTAssertEqual(m[0].darstellung, .jaNein)
        XCTAssertTrue(m[0].gesetzt)
        XCTAssertTrue(m[0].beschreibung.hasPrefix("Dürfen wir dich"))
        XCTAssertEqual(m[1].darstellung, .liste)
        XCTAssertEqual(m[1].werte.map(\.option), ["jugend", "technik"])
        XCTAssertEqual(m[2].darstellung, .einzelwahl)
        XCTAssertFalse(m[2].gesetzt)
        XCTAssertEqual(m[3].darstellung, .nurLesen)
        XCTAssertEqual(KontoLogik.nurLesenText(m[3]), "25 Jahre · nur der Verein kann das ändern")
        XCTAssertTrue(KontoLogik.zeigeEinwilligungen(z))
        XCTAssertFalse(KontoLogik.zeigeEinwilligungen([z[5]]))
        XCTAssertFalse(KontoLogik.zeigeEinwilligungen(nil))
    }

    func testErscheinungsbild() {
        XCTAssertNil(Erscheinungsbild.system.farbschema)
        XCTAssertEqual(Erscheinungsbild.hell.farbschema, .light)
        XCTAssertEqual(Erscheinungsbild.dunkel.farbschema, .dark)
        XCTAssertEqual(Erscheinungsbild.allCases.map(\.label), ["System", "Hell", "Dunkel"])
    }
}

// MARK: - Teil 23 (Z-m)

extension KontoTests {
    private func mandat(_ stand: String, beendet: String? = nil, iban: String? = "0007") -> MeinMandat {
        let b = beendet.map { "\"\($0)\"" } ?? "null"
        let i = iban.map { "\"\($0)\"" } ?? "null"
        return Abrechnung.meinMandatLesen(Leser.parse("""
        {"mandat":{"id":"m1","referenz":"R-1","erteilt_am":"2024-03-01","stand":"\(stand)","iban_ende":\(i),"beendet_am":\(b),"inhaber":"Eva"}}
        """))
    }

    /// Die Marke wie /konto/bank im Web (MANDATSSTAND): "Mandat " und der Stand klein.
    func testMandatMarke() throws {
        XCTAssertEqual(KontoLogik.mandatMarke(try XCTUnwrap(mandat("aktiv").mandat)), "Mandat aktiv")
        XCTAssertEqual(KontoLogik.mandatMarke(try XCTUnwrap(mandat("widerrufen").mandat)), "Mandat widerrufen")
        XCTAssertEqual(KontoLogik.mandatMarke(try XCTUnwrap(mandat("erloschen").mandat)), "Mandat erloschen")
        XCTAssertEqual(KontoLogik.mandatMarke(try XCTUnwrap(mandat("gesperrt").mandat)), "Mandat gesperrt")
        // Ein unbekannter Stand bleibt lesbar.
        XCTAssertEqual(KontoLogik.mandatMarke(try XCTUnwrap(mandat("neu").mandat)), "Mandat neu")
        XCTAssertEqual(Set(KontoLogik.mandatsstand.keys), ["aktiv", "gesperrt", "widerrufen", "erloschen"])
    }

    /// Z-m: das letzte eigene Mandat mit seiner Marke; "Noch kein Mandat" nur, wenn es nie eines gab.
    func testWiderrufenesEigenesMandat() {
        let widerrufen = mandat("widerrufen", beendet: "2026-11-30")
        let erloschen = mandat("erloschen", iban: nil)
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(widerrufen), beitrag: nil), .mandat(widerrufen))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(erloschen), beitrag: nil), .mandat(erloschen))
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: true, mandat: .wert(MeinMandat()), beitrag: nil), .satz(KontoLogik.mandatFehlt))
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: true, mandat: .wert(widerrufen), beitrag: .wert(nil)), "Mandat widerrufen · IBAN •••• 0007")
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: true, mandat: .wert(erloschen), beitrag: .wert(nil)), "Mandat erloschen")
        XCTAssertEqual(KontoLogik.abrechnungSepa(eigene: true, mandat: .wert(MeinMandat()), beitrag: .wert(nil)), KontoLogik.mandatFehlt)
        // Der Einzug laeuft weiter nur ueber ein aktives Mandat.
        XCTAssertEqual(KontoLogik.abrechnungFuss(eigene: true, mandat: .wert(widerrufen)), "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug.")
        // Ein beendetes Mandat zeigt, seit wann (wie "Beendet am" auf /konto/bank).
        XCTAssertEqual(KontoLogik.mandatZeilen(widerrufen).last?.0, "Beendet am")
        XCTAssertEqual(KontoLogik.mandatZeilen(widerrufen).last?.1, "30.11.2026")
        XCTAssertFalse(KontoLogik.mandatZeilen(mandat("aktiv")).contains { $0.0 == "Beendet am" })
        // Fuer eine andere Person bleibt es beim Zahler (Z-m gilt nur fuer die eigene).
        XCTAssertEqual(KontoLogik.bankAnzeige(eigene: false, mandat: .wert(widerrufen), beitrag: .wert(MeinBeitrag())), .satz(KontoLogik.mandatFehlt))
    }
}
