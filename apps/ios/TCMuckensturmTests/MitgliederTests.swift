import XCTest
@testable import TCMuckensturm

/**
 * Segment "Mitglieder" der Verwaltung (TCM-134): die Leser gegen die
 * Beispiele aus packages/core, die Saetze und Knoepfe (MitgliederLogik) und
 * je Aktion Name und Parameter der RPC gegen die Attrappe.
 */
final class MitgliederLeserTests: XCTestCase {
    private func beispiel(_ name: String) throws -> JSONWert {
        Leser.parse(try Beispiel.beispiel(name))
    }

    private let kaputt: [JSONWert?] = [
        nil, .null, .zahl(3), .text("x"), .liste([.zahl(1)]),
        .objekt(["mitgliedschaften": .text("keine Liste"), "mandate": .zahl(1), "verlauf": .wahr(true), "person": .liste([])]),
    ]

    func testPersonAkte() throws {
        let a = Verwaltung.personAkteLesen(try beispiel("person_akte"))
        XCTAssertEqual(a.personId, "00000000-0000-4000-a000-000000000008")
        XCTAssertEqual(a.name, "Kai Elternteil")
        XCTAssertTrue(a.mitglied)
        XCTAssertEqual(a.pfandCent, 5000)
        let m = try XCTUnwrap(a.mitgliedschaften.first)
        XCTAssertEqual(m.id, "ce97b61f-86ae-4105-9291-bb91014ba72b")
        XCTAssertEqual(m.nummer, "7")
        XCTAssertEqual(m.beginn, "2021-04-01")
        XCTAssertNil(m.ende)
        XCTAssertFalse(m.schluessel)
        XCTAssertFalse(m.pfandVorApp)
        XCTAssertNil(m.pfandStand)
        XCTAssertNil(m.partner)
        XCTAssertNil(m.beitragsgemeinschaftId)
        XCTAssertEqual(Verwaltung.schluesselStand(m, heute: "2026-12-22").aktionen, [.ausgeben])
    }

    func testPersonAkteMitPartner() {
        let json = Leser.parse(#"""
        {"person":{"id":"p1","vorname":"Anna","nachname":"Paar"},"mitglied":true,"pfand_cent":0,
         "mitgliedschaften":[{"id":"m1","nummer":"12","beginn":"2020-01-01","ende":null,"schluessel":true,"pfand_vor_app":true,
           "pfand_rueckgabe_am":"2026-12-20","pfand_erledigt_am":null,"pfand_stand":"bezahlt","beitragsgemeinschaft_id":"g1",
           "partner":{"person_id":"p2","mitgliedschaft_id":"m2","name":"Bert Paar"}}]}
        """#)
        let m = Verwaltung.personAkteLesen(json).mitgliedschaften[0]
        XCTAssertEqual(m.partner, AktePartner(personId: "p2", mitgliedschaftId: "m2", name: "Bert Paar"))
        XCTAssertEqual(m.beitragsgemeinschaftId, "g1")
        XCTAssertEqual(m.pfandRueckgabeAm, "2026-12-20")
        XCTAssertEqual(m.pfandStand, "bezahlt")
        XCTAssertTrue(m.pfandVorApp)
    }

    func testPersonFinanzen() throws {
        let f = Verwaltung.personFinanzenLesen(try beispiel("person_finanzen"))
        XCTAssertTrue(f.brauchtMandat)
        let m = try XCTUnwrap(f.mandate.first)
        XCTAssertEqual(m.referenz, "TCM-2026-00005")
        XCTAssertEqual(m.stand, "aktiv")
        XCTAssertFalse(m.online)
        XCTAssertNil(m.sperrgrund)
        XCTAssertEqual(m.bankverbindungId, f.bankverbindungen.first?.id)
        XCTAssertEqual(f.bankverbindungen.first?.ibanEnde, "0005")
        XCTAssertEqual(f.bankverbindungen.first?.inhaber, "Bernd Block")
        XCTAssertEqual(f.lastschriften.first?.betragCent, 2850)
        XCTAssertEqual(f.lastschriften.first?.einzugstag, "2027-01-04")
    }

    func testForderungAkte() throws {
        let a = Verwaltung.forderungAkteLesen(try beispiel("forderung_akte"))
        XCTAssertEqual(a.zeile.id, "58cb4aa2-aa83-42f9-b6a4-41b7d7cac5d1")
        XCTAssertEqual(a.zeile.bezeichnung, "Umlage Platzpflege")
        XCTAssertEqual(a.zeile.betragCent, 2500)
        XCTAssertEqual(a.zeile.stand, "angekuendigt")
        XCTAssertEqual(a.person, "Bernd Block")
        XCTAssertEqual(a.mitgliedschaftId, "a00ba8cd-8770-4801-b785-63a198b7ad65")
        XCTAssertFalse(a.zahlungZuruecknehmbar)
        XCTAssertNil(a.ruecknehmbareZahlungId)
        XCTAssertEqual(Verwaltung.forderungAkteLesen(.objekt(["ruecknehmbare_zahlung_id": .text("z1")])).ruecknehmbareZahlungId, "z1")
        XCTAssertNil(MitgliederLogik.zuruecknehmenKnopf(a))
        XCTAssertEqual(a.verlauf.map(\.art), ["angelegt", "lastschrift", "lastschrift", "zahlung", "rueckgabe", "zahlung"])
        XCTAssertEqual(a.verlauf[1].gilt, false)
        XCTAssertEqual(a.verlauf[4].bankgebuehrCent, 350)
        XCTAssertEqual(a.verlauf[5].betragCent, -2500)
    }

    func testStaffelLesen() {
        let s = Verwaltung.staffelLesen(Leser.parse(#"""
        [{"monat_von":10,"monat_bis":12,"anteil_prozent":25},{"monat_von":7,"monat_bis":9,"anteil_prozent":50},
         {"monat_von":13,"monat_bis":14,"anteil_prozent":1},{"monat_von":5,"monat_bis":4,"anteil_prozent":1}]
        """#))
        XCTAssertEqual(s.map(\.monatVon), [7, 10])
    }

    func testLeserWerfenNie() {
        for k in kaputt {
            _ = Verwaltung.personAkteLesen(k)
            _ = Verwaltung.personFinanzenLesen(k)
            _ = Verwaltung.forderungAkteLesen(k)
            _ = Verwaltung.forderungenUebersichtLesen(k)
            _ = Verwaltung.staffelLesen(k)
        }
        XCTAssertEqual(Verwaltung.personAkteLesen(nil), PersonAkte())
    }
}

final class MitgliederLogikTests: XCTestCase {
    func testSegmentNurMitVollenRechten() {
        XCTAssertEqual(MitgliederLogik.ansichten(volleRechte: true), [.plaetze, .serien, .mitglieder])
        XCTAssertEqual(MitgliederLogik.ansichten(volleRechte: false), [.plaetze, .serien])
        XCTAssertEqual(MitgliederLogik.ansichten(volleRechte: nil), [.plaetze, .serien])
        XCTAssertEqual(VerwaltungAnsicht.mitglieder.label, "Mitglieder")
    }

    func testZuErledigen() {
        let zahlen = PfandHinweis(mitgliedschaftId: "m", personId: "p", name: "Kai", art: "zurueckzahlen", betragCent: 5000, seit: "2026-12-20")
        let fordern = PfandHinweis(mitgliedschaftId: "m", personId: "p", name: "Kai", art: "zurueckfordern", betragCent: 0, seit: "2026-12-20")
        XCTAssertEqual(MitgliederLogik.hinweisText(zahlen), "Pfand zurückzahlen · 50,00\u{00A0}€")
        XCTAssertEqual(MitgliederLogik.hinweisText(fordern), "Schlüssel zurückfordern")
        // Schluessel noch draussen und Pfand bezahlt: pfandHinweisText (Golden File) nennt beides.
        let beides = PfandHinweis(mitgliedschaftId: "m", personId: "p", art: "zurueckzahlen", betragCent: 5000, schluessel: true)
        XCTAssertEqual(MitgliederLogik.hinweisText(beides), "Schlüssel zurückfordern und Pfand zurückzahlen · 50,00\u{00A0}€")
        XCTAssertEqual(MitgliederLogik.seitText("2026-12-20"), "seit 20.12.2026")
        XCTAssertNil(MitgliederLogik.seitText(nil))
        // In der Liste wie im Web mit Namen vorn: wessen Hinweis abgehakt wird.
        XCTAssertEqual(MitgliederLogik.abhakenText(zahlen), "Kai, Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.")
        // Die Rueckfrage nennt wie die Zeile auch den ausstehenden Schluessel (pfand_erledigen hakt beides ab).
        XCTAssertEqual(
            MitgliederLogik.abhakenText(beides),
            "Schlüssel zurückfordern und Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist."
        )
        // Pfand vor der App bei Pfand 0: kein "· 0,00 €" (Web: nur Betrag > 0).
        let null = PfandHinweis(mitgliedschaftId: "m", personId: "p", art: "zurueckzahlen", betragCent: 0)
        XCTAssertEqual(MitgliederLogik.hinweisText(null), "Pfand zurückzahlen")
    }

    func testFruehereMitgliedschaftMitHinweis() {
        let jetzt = AkteMitgliedschaft(id: "neu", schluessel: false)
        var alt = AkteMitgliedschaft(id: "alt", ende: "2025-12-31", schluessel: true)
        alt.pfandRueckgabeAm = "2025-12-31"
        let ohne = AkteMitgliedschaft(id: "ohne", ende: "2020-12-31", schluessel: false)
        // Die juengste zaehlt nicht mit; nur fruehere mit offenem Hinweis bekommen eine Karte.
        XCTAssertEqual(MitgliederLogik.fruehereMitHinweis([jetzt, alt, ohne], heute: "2026-12-22").map(\.id), ["alt"])
        XCTAssertEqual(MitgliederLogik.fruehererSchluesselTitel(alt), "Schlüssel, Mitgliedschaft bis 31.12.2025")
    }

    func testSchluesselAusgebenSatz() {
        let fordern = MitgliederLogik.pfandFall(pfandCent: 5000, keinNeuesPfand: nil)
        XCTAssertEqual(fordern, .fordern(cent: 5000))
        XCTAssertEqual(MitgliederLogik.pfandSatz(fordern, ohneForderung: false), "Der Verein fordert 50,00\u{00A0}€ Schlüsselpfand, fällig heute.")
        XCTAssertEqual(MitgliederLogik.pfandSatz(fordern, ohneForderung: true), "Es entsteht keine Forderung.")
        XCTAssertTrue(MitgliederLogik.ohneForderung(fordern, schalter: true))
        XCTAssertFalse(MitgliederLogik.ohneForderung(fordern, schalter: false))

        // Den Satz liefert schluesselStand (Golden File); das Blatt zeigt genau ihn, ohne Schalter.
        let satz = "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue."
        let liegtVor = MitgliederLogik.pfandFall(pfandCent: 5000, keinNeuesPfand: satz)
        XCTAssertEqual(liegtVor, .keinNeues(satz))
        XCTAssertEqual(MitgliederLogik.pfandSatz(liegtVor, ohneForderung: true), satz)
        XCTAssertFalse(MitgliederLogik.ohneForderung(liegtVor, schalter: true))

        let ohne = MitgliederLogik.pfandFall(pfandCent: 0, keinNeuesPfand: nil)
        XCTAssertEqual(MitgliederLogik.pfandSatz(ohne, ohneForderung: false), "Zurzeit verlangt der Verein kein Pfand.")
        XCTAssertFalse(MitgliederLogik.ohneForderung(ohne, schalter: true))
    }

    func testBeitragsgemeinschaft() {
        // Am 31.12. um 23:30 ist es in Berlin noch 2026: der naechste 01.01. ist der von 2027.
        let silvester = Zeit.berlinTime(day: "2026-12-31", minutes: 23 * 60 + 30)
        XCTAssertEqual(MitgliederLogik.naechsterJahreswechsel(silvester), "01.01.2027")
        XCTAssertEqual(
            MitgliederLogik.gemeinschaftSatz(korrektur: false, jetzt: silvester),
            "Der Beitrag wechselt für beide zum 01.01.2027. Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft."
        )
        XCTAssertEqual(
            MitgliederLogik.gemeinschaftSatz(korrektur: true, jetzt: silvester),
            "Die Beitragsart gilt für beide schon in diesem Jahr. Beide brauchen dafür schon eine Beitragsart. "
                + "Ein offener Beitrag wird neu berechnet. Ist er bezahlt, erlassen oder bei der Bank, bleibt er stehen, "
                + "und du gleichst den Unterschied von Hand aus."
        )
        let neujahr = Zeit.berlinTime(day: "2027-01-01", minutes: 0)
        XCTAssertEqual(MitgliederLogik.naechsterJahreswechsel(neujahr), "01.01.2028")

        let arten = [
            Beitragsart(id: "a", name: "Paar", aktiv: true, gemeinschaft: "paar"),
            Beitragsart(id: "b", name: "Einzeln", aktiv: true, gemeinschaft: "keine"),
            Beitragsart(id: "c", name: "Paar alt", aktiv: false, gemeinschaft: "paar"),
        ]
        let paar = MitgliederLogik.paarArten(arten)
        XCTAssertEqual(paar.map(\.id), ["a"])
        XCTAssertEqual(MitgliederLogik.vorgewaehlteArt(paar), "a")
        XCTAssertNil(MitgliederLogik.vorgewaehlteArt(paar + paar))

        let ich = VerwaltetePerson(id: "p1", vorname: "Kai")
        let du = VerwaltetePerson(id: "p2", vorname: "Eva")
        XCTAssertEqual(MitgliederLogik.partnerAuswahl([ich, du], ohne: "p1"), [du])

        var m = AkteMitgliedschaft(id: "m1")
        XCTAssertTrue(MitgliederLogik.kannGemeinschaftBilden(m, heute: "2026-12-22"))
        m.ende = "2026-12-01"
        XCTAssertFalse(MitgliederLogik.kannGemeinschaftBilden(m, heute: "2026-12-22"))
        m.ende = nil
        m.beitragsgemeinschaftId = "g1"
        XCTAssertFalse(MitgliederLogik.kannGemeinschaftBilden(m, heute: "2026-12-22"))
        XCTAssertFalse(MitgliederLogik.kannGemeinschaftBilden(nil, heute: "2026-12-22"))
    }

    func testAktuelleZuordnung() {
        let alt = Beitragszuordnung(id: "1", beitragsartName: "Jugend", gueltigAb: "2020-01-01", gueltigBis: "2025-12-31")
        let jetzt = Beitragszuordnung(id: "2", beitragsartName: "Aktiv", gueltigAb: "2026-01-01", jahr: 2026, anteilProzent: 50, betragCent: 6000)
        let neu = Beitragszuordnung(id: "3", beitragsartName: "Paar", gueltigAb: "2027-01-01")
        let z = [alt, jetzt, neu]
        XCTAssertEqual(MitgliederLogik.aktuelleZuordnung(z, heute: "2026-12-22")?.id, "2")
        XCTAssertEqual(MitgliederLogik.kuenftigeZuordnung(z, aktuell: jetzt, heute: "2026-12-22")?.id, "3")
        XCTAssertEqual(MitgliederLogik.kuenftigText(neu), "Ab 01.01.2027: Paar")
        XCTAssertEqual(MitgliederLogik.betragText(jetzt), "60,00\u{00A0}€ im Jahr 2026 (50 %)")
        // Beginnt die erste Zuordnung erst kuenftig, gilt heute keine (wie im Web);
        // die geplante bleibt mit ihrem Datum sichtbar.
        XCTAssertNil(MitgliederLogik.aktuelleZuordnung([neu], heute: "2026-12-22"))
        XCTAssertEqual(MitgliederLogik.kuenftigeZuordnung([neu], aktuell: nil, heute: "2026-12-22")?.id, "3")
        XCTAssertNil(MitgliederLogik.aktuelleZuordnung([], heute: "2026-12-22"))
        XCTAssertEqual(MitgliederLogik.ohneZuordnungTitel([]), "Noch keine Beitragsart")
        // Abgelaufen und nichts geplant: heute gilt keine (Web), die letzte steht mit Ende darunter.
        XCTAssertNil(MitgliederLogik.aktuelleZuordnung([alt], heute: "2026-12-22"))
        XCTAssertEqual(MitgliederLogik.ohneZuordnungTitel([alt]), "Heute gilt keine Beitragsart")
        XCTAssertEqual(MitgliederLogik.vergangenText([alt], heute: "2026-12-22"), "Bis 31.12.2025: Jugend")
        XCTAssertNil(MitgliederLogik.vergangenText([jetzt], heute: "2026-12-22"))
        // Ohne Preis fuer das Jahr kein "0,00 €" (das hiesse beitragsfrei).
        XCTAssertNil(MitgliederLogik.betragText(neu))
        XCTAssertEqual(MitgliederLogik.preisText(nil), "—")
    }

    /// Scheitert beim Nachladen nur ein Teil, bleibt der alte Teil stehen und der Fehler wird Meldung.
    func testNachladenBehaeltTeile() {
        let z = [Beitragszuordnung(id: "1", beitragsartName: "Aktiv", gueltigAb: "2026-01-01")]
        let alt = MitgliedStand(akte: PersonAkte(), finanzen: .fehler("x"), forderungen: .wert([]), zuordnungen: .wert(z))
        let neu = MitgliedStand(akte: PersonAkte(), finanzen: .fehler("y"), forderungen: .wert([]), zuordnungen: .fehler("Keine Verbindung"))
        let (s, f) = MitgliederLogik.zusammenfuehren(alt: alt, neu: neu)
        XCTAssertEqual(s.zuordnungen, .wert(z))
        // Was vorher schon fehlte, zeigt den neuen Fehler im Abschnitt.
        XCTAssertEqual(s.finanzen, .fehler("y"))
        XCTAssertEqual(f, "Keine Verbindung")
        // Beim ersten Laden gibt es nichts zu behalten.
        XCTAssertEqual(MitgliederLogik.zusammenfuehren(alt: nil, neu: neu).stand, neu)
        XCTAssertNil(MitgliederLogik.zusammenfuehren(alt: nil, neu: neu).fehler)
        // Inzwischen eine andere Mitgliedschaft (wieder aufgenommen): nichts Altes behalten.
        var andere = neu
        andere.akte.mitgliedschaften = [AkteMitgliedschaft(id: "neu")]
        XCTAssertEqual(MitgliederLogik.zusammenfuehren(alt: alt, neu: andere).stand.zuordnungen, .fehler("Keine Verbindung"))
        XCTAssertNil(MitgliederLogik.zusammenfuehren(alt: alt, neu: andere).fehler)
    }

    func testMandat() {
        XCTAssertEqual(MitgliederLogik.mandatStand("gesperrt").text, "Gesperrt")
        XCTAssertEqual(MitgliederLogik.mandatStand("aktiv").text, "Aktiv")
        XCTAssertEqual(MitgliederLogik.mandatStand("neu").text, "neu")
        let m = VerwaltungMandat(
            id: "m", referenz: "TCM-1", stand: "aktiv", erteiltAm: "2026-10-19", online: false, beendetAm: nil, sperrgrund: nil,
            zuletztGenutztAm: nil, bankverbindungId: "b"
        )
        let b = VerwaltungBankverbindung(id: "b", ibanEnde: "0005", inhaber: "Bernd Block", bankName: nil, aktiv: true, angelegtAm: "")
        XCTAssertEqual(MitgliederLogik.mandatZeile(m, bank: b), "Bernd Block, IBAN …0005 · erteilt am 19.10.2026 · auf Papier")
    }

    private func akte(stand: String, zuruecknehmbar: Bool) -> ForderungAkte {
        ForderungAkte(
            zeile: ForderungZeile(id: "f", art: "beitrag", zeitraum: nil, bezeichnung: "Beitrag", betragCent: 100, faelligAb: "", stand: stand, einzugstag: nil),
            person: "", personId: "", stornoGrund: nil, mitgliedschaftId: nil, zahlungZuruecknehmbar: zuruecknehmbar,
            storniertAm: nil, verlauf: []
        )
    }

    func testZahlungZuruecknehmen() {
        XCTAssertEqual(MitgliederLogik.zuruecknehmenKnopf(akte(stand: "bezahlt", zuruecknehmbar: true)), "Zahlung zurücknehmen")
        XCTAssertEqual(MitgliederLogik.zuruecknehmenKnopf(akte(stand: "erlassen", zuruecknehmbar: true)), "Erlass zurücknehmen")
        XCTAssertNil(MitgliederLogik.zuruecknehmenKnopf(akte(stand: "bezahlt", zuruecknehmbar: false)))
        XCTAssertEqual(MitgliederLogik.zuruecknehmenErfolg("erlassen"), "Erlass zurückgenommen.")
        XCTAssertEqual(MitgliederLogik.zuruecknehmenErfolg("bezahlt"), "Zahlung zurückgenommen.")
        XCTAssertEqual(MitgliederLogik.zuruecknehmenSatz("beitrag"), "Danach ist die Forderung wieder offen.")
        XCTAssertEqual(
            MitgliederLogik.zuruecknehmenSatz("schluesselpfand"),
            "Danach ist die Forderung wieder offen. Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, wird sie storniert, außer das Pfand war schon ausgezahlt."
        )
        // Nach einem Fehler bleibt das Blatt nur offen, wenn dieselbe Buchung noch zuruecknehmbar ist.
        var alt = akte(stand: "bezahlt", zuruecknehmbar: true)
        alt.ruecknehmbareZahlungId = "z1"
        XCTAssertTrue(MitgliederLogik.gleicheBuchung(alt, alt))
        var neuer = alt
        neuer.ruecknehmbareZahlungId = "z2"
        XCTAssertFalse(MitgliederLogik.gleicheBuchung(alt, neuer))
        XCTAssertFalse(MitgliederLogik.gleicheBuchung(alt, akte(stand: "offen", zuruecknehmbar: false)))
        XCTAssertFalse(MitgliederLogik.gleicheBuchung(alt, nil))
        XCTAssertFalse(MitgliederLogik.grundGueltig("   "))
        XCTAssertTrue(MitgliederLogik.grundGueltig("Versehentlich gebucht"))
        XCTAssertTrue(MitgliederLogik.grundGueltig(String(repeating: "x", count: 500)))
        XCTAssertFalse(MitgliederLogik.grundGueltig(String(repeating: "x", count: 501)))
        // 251 Flaggen sind fuer Swift 251 Zeichen, fuer die Datenbank 502.
        XCTAssertFalse(MitgliederLogik.grundGueltig(String(repeating: "🇩🇪", count: 251)))
        XCTAssertEqual(MitgliederLogik.zeichen(MitgliederLogik.gekuerzt(String(repeating: "🇩🇪", count: 251), auf: 500)), 500)
    }

    func testVerlauf() {
        XCTAssertEqual(
            MitgliederLogik.verlaufZeile(ForderungVerlaufEintrag(art: "zahlung", zeit: "2026-12-18T17:48:21+00:00", betragCent: -2500, datum: "2026-11-30", weg: "lastschrift")),
            .init(titel: "Zahlung zurückgenommen", text: "Lastschrift, 30.11.2026", ton: .rot)
        )
        XCTAssertEqual(
            MitgliederLogik.verlaufZeile(ForderungVerlaufEintrag(art: "zahlung", zeit: "", betragCent: 100, datum: "2026-12-01", weg: "erlass", notiz: "Härtefall")),
            .init(titel: "Erlassen", text: "01.12.2026 · Härtefall", ton: .grau)
        )
        XCTAssertEqual(
            MitgliederLogik.verlaufZeile(ForderungVerlaufEintrag(art: "lastschrift", zeit: "", einzugstag: "2027-01-04", stand: "geplant", gilt: true)),
            .init(titel: "Lastschrift · Angekündigt", text: "Abbuchung 04.01.2027", ton: .grau)
        )
    }

    func testStaffelEingabe() throws {
        let e = MitgliederLogik.eingabe([Verwaltung.StaffelZeile(monatVon: 7, monatBis: 9, anteilProzent: 50)])
        XCTAssertEqual(e.map(\.anteil), ["50"])
        var zeilen = e
        zeilen.append(try XCTUnwrap(MitgliederLogik.neueZeile(zeilen)))
        XCTAssertEqual(zeilen[1].monatVon, 1)
        XCTAssertEqual(zeilen[1].monatBis, 6)
        let rest = try XCTUnwrap(MitgliederLogik.neueZeile(zeilen))
        XCTAssertEqual(rest.monatVon, 10)
        XCTAssertEqual(rest.monatBis, 12)
        XCTAssertNil(MitgliederLogik.neueZeile(zeilen + [rest]))
        XCTAssertNil(Verwaltung.staffelFehler(MitgliederLogik.staffel(zeilen)))
        zeilen[1].anteil = "12,5"
        XCTAssertEqual(Verwaltung.staffelFehler(MitgliederLogik.staffel(zeilen)), "Der Anteil ist eine ganze Zahl zwischen 0 und 100.")
        zeilen[1].anteil = ""
        XCTAssertEqual(Verwaltung.staffelFehler(MitgliederLogik.staffel(zeilen)), "Der Anteil ist eine ganze Zahl zwischen 0 und 100.")
        zeilen[1].anteil = "25"
        zeilen[1].monatBis = 9
        XCTAssertEqual(Verwaltung.staffelFehler(MitgliederLogik.staffel(zeilen)), "Jeder Monat darf nur einmal vorkommen.")
        XCTAssertEqual(try XCTUnwrap(MitgliederLogik.neueZeile([])).monatVon, 7)
    }

    func testRechtstexte() {
        let z = RechtstextZeile(id: "r", code: "satzung", fassung: 2, gueltigAb: "2026-10-01")
        XCTAssertEqual(MitgliederLogik.fassungText(z), "Fassung 2 · gültig ab 01.10.2026")
        XCTAssertNil(MitgliederLogik.titelFehler("Satzung"))
        XCTAssertEqual(MitgliederLogik.titelFehler("  "), "Bitte gib einen Titel an.")
        XCTAssertEqual(MitgliederLogik.titelFehler(String(repeating: "x", count: 201)), "Der Titel darf höchstens 200 Zeichen lang sein.")
        // Gezaehlt wird wie in PostgreSQL: eine Flagge sind zwei Zeichen.
        XCTAssertNotNil(MitgliederLogik.titelFehler(String(repeating: "🇩🇪", count: 101)))
        // Die Rueckfrage nennt die Folge wie im Web.
        XCTAssertEqual(MitgliederLogik.neueFassungFrage(aktiveFassung: 2), "Sie ersetzt sofort Fassung 2.")
        XCTAssertEqual(MitgliederLogik.neueFassungFrage(aktiveFassung: nil), "Sie ist danach sofort öffentlich lesbar.")
        // Nach einem Fehler beim Speichern: nur eine neuere Fassung mit genau diesem Entwurf gilt als gespeichert.
        var eigene = RechtstextZeile(id: "r", code: "satzung", fassung: 3)
        eigene.titelWert = "Satzung"
        eigene.textMd = "## § 1\n"
        eigene.giltFuerWert = "alle"
        var alte = RechtstextZeile(id: "a", code: "satzung", fassung: 2)
        alte.titelWert = "Satzung"
        alte.textMd = "## § 1\n"
        alte.giltFuerWert = "alle"
        func gilt(_ aktiv: RechtstextZeile?, vorher: Int? = 2, id: String? = nil,
                  titel: String = "Satzung", text: String = "## § 1\n", giltFuer: String = "alle") -> Bool {
            MitgliederLogik.entwurfGilt(aktiv, vorher: vorher, id: id, titel: titel, text: text, giltFuer: giltFuer)
        }
        // Den Titel trimmt die Datenbank, den Text nicht.
        XCTAssertTrue(gilt(eigene, titel: " Satzung "))
        XCTAssertFalse(gilt(eigene, text: "## § 1"))
        // Eine fremde Fassung (anderer Text oder anderer Kreis) zaehlt nicht: Das Blatt bleibt mit dem Entwurf offen.
        XCTAssertFalse(gilt(eigene, text: "## § 2\n"))
        XCTAssertFalse(gilt(eigene, giltFuer: "mitglieder"))
        // Nur eine Fassung nach `vorher`: die alte gleiche zaehlt nicht.
        XCTAssertFalse(gilt(alte))
        XCTAssertFalse(gilt(eigene, vorher: 3))
        XCTAssertFalse(gilt(nil))
        // Gilt inzwischen eine andere Fassung, bleibt das Blatt offen (eigene und fremde
        // gleiche Fassung sind dann nicht sicher zu unterscheiden).
        var fremde = RechtstextZeile(id: "f", code: "satzung", fassung: 4)
        fremde.titelWert = "Satzung neu"
        fremde.textMd = "## § 9"
        XCTAssertFalse(gilt(fremde))
        // Vor einem erneuten Veroeffentlichen: schliessen nur, wenn im Blatt noch der gesendete Entwurf steht.
        XCTAssertTrue(MitgliederLogik.gleicherEntwurf(gesendet: ("Satzung", "## § 1\n", "alle"), jetzt: (" Satzung", "## § 1\n", "alle")))
        XCTAssertFalse(MitgliederLogik.gleicherEntwurf(gesendet: ("Satzung", "## § 1\n", "alle"), jetzt: ("Satzung", "## § 1 neu\n", "alle")))
        XCTAssertFalse(MitgliederLogik.gleicherEntwurf(gesendet: ("Satzung", "## § 1\n", "alle"), jetzt: ("Satzung", "## § 1\n", "mitglieder")))
        XCTAssertFalse(MitgliederLogik.gleicherEntwurf(gesendet: ("Satzung", "## § 1\n", "alle"), jetzt: ("Satzung 2", "## § 1\n", "alle")))
        // Zeichen fuer Zeichen wie PostgreSQL, nicht kanonisch gleich wie Swifts ==.
        XCTAssertEqual("\u{FA19}", "\u{795E}")
        XCTAssertFalse(MitgliederLogik.gleicherEntwurf(gesendet: ("Satzung", "\u{FA19}", "alle"), jetzt: ("Satzung", "\u{795E}", "alle")))
        var cjk = eigene
        cjk.textMd = "\u{FA19}"
        XCTAssertFalse(gilt(cjk, text: "\u{795E}"))
        XCTAssertTrue(gilt(cjk, text: "\u{FA19}"))
        // "Text bearbeiten": nur die eigene Zeile (gleiche id, hoehere Nummer) zaehlt, der Kreis nicht.
        XCTAssertTrue(gilt(eigene, id: "r"))
        XCTAssertTrue(gilt(eigene, id: "r", giltFuer: "mitglieder"))
        XCTAssertFalse(gilt(eigene, id: "anders"))
    }

    func testMarkdown() {
        let md = "# Satzung\n\n## § 1 Name\n\nDer Verein heißt **TC Muckensturm**.\nZweite Zeile.\n\n- eins\n- **zwei**\n\n\n### Klein"
        XCTAssertEqual(MitgliederLogik.bloecke(md), [
            .ueberschrift("Satzung", ebene: 1),
            .ueberschrift("§ 1 Name", ebene: 2),
            .absatz(["Der Verein heißt **TC Muckensturm**.", "Zweite Zeile."]),
            .liste(["eins", "**zwei**"]),
            .ueberschrift("Klein", ebene: 3),
        ])
        // Zeilenweise wie MarkdownText.tsx: ohne Leerzeilen gilt die Ueberschrift nur
        // fuer ihre Zeile, und die Aufzaehlung beginnt direkt unter dem Satz.
        XCTAssertEqual(MitgliederLogik.bloecke("# Beitragsordnung\n## Teil\nSatz eins.\n- a\n- b\nSatz zwei.", ohneTitel: true), [
            .ueberschrift("Teil", ebene: 2),
            .absatz(["Satz eins."]),
            .liste(["a", "b"]),
            .absatz(["Satz zwei."]),
        ])
        let teile = MitgliederLogik.inline("Der Verein heißt **TC Muckensturm**.")
        XCTAssertEqual(teile.map(\.text), ["Der Verein heißt ", "TC Muckensturm", "."])
        XCTAssertEqual(teile.map(\.fett), [false, true, false])
        XCTAssertEqual(MitgliederLogik.inline("ohne ** Ende").map(\.text), ["ohne ** Ende"])
        // Wie das Web-Muster \*\*[^*]+\*\*: Fett ohne Sternchen darin.
        XCTAssertEqual(MitgliederLogik.inline("a **** b **c**").map(\.text), ["a **", " b ", "c**"])
    }
}

/// Je Aktion: Name und Parameter der RPC, Fehler als Satz.
@MainActor
final class MitgliederdatenTests: XCTestCase {
    private let a = Attrappe()
    private var d: Mitgliederdaten { Mitgliederdaten(client: a.client()) }

    func testSchluesselAusgebenUndZuruecknehmen() async {
        var f = await d.schluesselAusgeben(mitgliedschaftId: "m1", ohneForderung: false)
        XCTAssertNil(f)
        XCTAssertEqual(a.letzte("schluessel_setzen")?["p_mitgliedschaft_id"] as? String, "m1")
        XCTAssertEqual(a.letzte("schluessel_setzen")?["p_schluessel"] as? Bool, true)
        XCTAssertNil(a.letzte("schluessel_setzen")?["p_ohne_forderung"])
        f = await d.schluesselAusgeben(mitgliedschaftId: "m1", ohneForderung: true)
        XCTAssertEqual(a.letzte("schluessel_setzen")?["p_ohne_forderung"] as? Bool, true)
        _ = await d.schluesselZuruecknehmen(mitgliedschaftId: "m1")
        XCTAssertEqual(a.letzte("schluessel_setzen")?["p_schluessel"] as? Bool, false)
        a.setze("schluessel_setzen", .fehler("23514", "Die Mitgliedschaft hat schon einen Schlüssel."))
        f = await d.schluesselAusgeben(mitgliedschaftId: "m1", ohneForderung: false)
        XCTAssertEqual(f, Meldung(text: "Die Mitgliedschaft hat schon einen Schlüssel."))
    }

    func testPfandErledigenUndMandatEntsperren() async {
        _ = await d.pfandErledigen(mitgliedschaftId: "m1", art: "zurueckzahlen")
        XCTAssertEqual(a.letzte("pfand_erledigen") as? [String: String], ["p_mitgliedschaft_id": "m1", "p_art": "zurueckzahlen"])
        _ = await d.pfandErledigen(mitgliedschaftId: "m1", art: nil)
        XCTAssertEqual(a.letzte("pfand_erledigen") as? [String: String], ["p_mitgliedschaft_id": "m1"])
        _ = await d.mandatEntsperren("md1")
        XCTAssertEqual(a.letzte("mandat_entsperren") as? [String: String], ["p_id": "md1"])
        a.setze("mandat_entsperren", .fehler("42501", "permission denied"))
        let f = await d.mandatEntsperren("md1")
        XCTAssertEqual(f, "Dafür fehlt dir die Berechtigung.")
    }

    func testZahlungZuruecknehmen() async {
        _ = await d.zahlungZuruecknehmen(forderung: "f1", zahlung: "z1", grund: "Versehentlich")
        XCTAssertEqual(
            a.letzte("zahlung_zuruecknehmen") as? [String: String],
            ["p_forderung": "f1", "p_zahlung": "z1", "p_grund": "Versehentlich"]
        )
        // Ohne Kennung (aeltere Antwort) faellt p_zahlung weg.
        _ = await d.zahlungZuruecknehmen(forderung: "f1", zahlung: nil, grund: "Versehentlich")
        XCTAssertEqual(a.letzte("zahlung_zuruecknehmen") as? [String: String], ["p_forderung": "f1", "p_grund": "Versehentlich"])
    }

    func testBeitragsgemeinschaft() async {
        a.setze("beitragsgemeinschaft_bilden", json: #""g1""#)
        var f = await d.gemeinschaftBilden(a: "m1", b: "m2", beitragsart: "art", korrektur: false)
        XCTAssertNil(f)
        let p = a.letzte("beitragsgemeinschaft_bilden")
        XCTAssertEqual(p?["p_mitgliedschaft_a"] as? String, "m1")
        XCTAssertEqual(p?["p_mitgliedschaft_b"] as? String, "m2")
        XCTAssertEqual(p?["p_beitragsart_id"] as? String, "art")
        XCTAssertNil(p?["p_angaben"], "p_angaben bleibt ohne Korrektur weg")
        f = await d.gemeinschaftBilden(a: "m1", b: "m2", beitragsart: "art", korrektur: true)
        XCTAssertEqual(a.letzte("beitragsgemeinschaft_bilden")?["p_angaben"] as? [String: Bool], ["korrektur": true])
        _ = await d.gemeinschaftAufloesen("g1")
        XCTAssertEqual(a.letzte("beitragsgemeinschaft_aufloesen") as? [String: String], ["p_id": "g1"])
    }

    func testStaffelSetzen() async {
        _ = await d.staffelSetzen(beitragsart: "art", staffel: [Verwaltung.StaffelZeile(monatVon: 7, monatBis: 12, anteilProzent: 50)])
        let p = a.letzte("beitragsstaffel_setzen")
        XCTAssertEqual(p?["p_beitragsart_id"] as? String, "art")
        XCTAssertEqual(p?["p_staffel"] as? [[String: Int]], [["monat_von": 7, "monat_bis": 12, "anteil_prozent": 50]])
        _ = await d.staffelSetzen(beitragsart: "art", staffel: [])
        XCTAssertEqual((a.letzte("beitragsstaffel_setzen")?["p_staffel"] as? [Any])?.count, 0)
    }

    func testRechtstexte() async {
        a.setze("rechtstext_anlegen", json: #""r2""#)
        var f = await d.rechtstextAnlegen(code: "satzung", titel: "Satzung", text: "## § 1", giltFuer: "mitglieder")
        XCTAssertNil(f)
        XCTAssertEqual(
            a.letzte("rechtstext_anlegen") as? [String: String],
            ["p_code": "satzung", "p_titel": "Satzung", "p_text_md": "## § 1", "p_gilt_fuer": "mitglieder"]
        )
        f = await d.rechtstextAendern(id: "r2", fassung: 3, titel: "Satzung 2027", text: "neu")
        XCTAssertEqual(a.letzte("rechtstext_aendern")?["p_titel"] as? String, "Satzung 2027")
        // p_fassung: die Nummer beim Oeffnen, damit keine inzwischen neuere ueberschrieben wird.
        XCTAssertEqual(a.letzte("rechtstext_aendern")?["p_fassung"] as? Int, 3)
        XCTAssertEqual(a.letzte("rechtstext_aendern")?["p_id"] as? String, "r2")
        XCTAssertEqual(a.letzte("rechtstext_aendern")?["p_text_md"] as? String, "neu")
    }

    func testPersonenSuche() async throws {
        a.setze("personen_uebersicht", json: #"[{"id":"p1","vorname":"Kai","nachname":"Elternteil","nummer":"7"}]"#)
        let l = try await d.personen(suche: "")
        XCTAssertEqual(l.first?.name, "Kai Elternteil")
        XCTAssertEqual(a.letzte("personen_uebersicht") as? [String: String], ["p_filter": "mitglieder"])
        _ = try await d.personen(suche: " Kai ")
        XCTAssertEqual(a.letzte("personen_uebersicht") as? [String: String], ["p_filter": "alle", "p_suche": "Kai"])
        _ = try await d.personen(suche: "Kai", nurMitglieder: true)
        XCTAssertEqual(a.letzte("personen_uebersicht") as? [String: String], ["p_filter": "mitglieder", "p_suche": "Kai"])
    }

    func testMitgliedLaedtAlles() async throws {
        a.setze("forderungen_uebersicht", json: "[]")
        a.setze("beitragszuordnungen", json: "[]")
        let s = try await d.mitglied("00000000-0000-4000-a000-000000000008")
        XCTAssertEqual(s.akte.name, "Kai Elternteil")
        XCTAssertEqual(s.finanzen.wert?.mandate.count, 1)
        XCTAssertEqual(a.letzte("beitragszuordnungen") as? [String: String], ["p_mitgliedschaft_id": "ce97b61f-86ae-4105-9291-bb91014ba72b"])
        let filter = a.letzte("forderungen_uebersicht")?["p_filter"] as? [String: Any]
        XCTAssertEqual(filter?["person_id"] as? String, "00000000-0000-4000-a000-000000000008")
        XCTAssertEqual(filter?["grenze"] as? Int, 200)
    }

    func testBeitragsartenNurAktiv() async throws {
        a.setze("beitragsarten_uebersicht", json: #"""
        [{"id":"b","name":"Paar","aktiv":true,"gemeinschaft":"paar","reihenfolge":2,"preis_cent":24000,"staffel":[]},
         {"id":"a","name":"Aktiv","aktiv":true,"gemeinschaft":"keine","reihenfolge":1,"preis_cent":15000,
          "staffel":[{"monat_von":7,"monat_bis":12,"anteil_prozent":50}]},
         {"id":"c","name":"Alt","aktiv":false,"gemeinschaft":"keine","reihenfolge":0,"preis_cent":1,"staffel":null}]
        """#)
        let arten = try await d.beitragsarten(jahr: 2026)
        XCTAssertEqual(arten.map(\.id), ["a", "b"])
        XCTAssertEqual(Verwaltung.staffelText(arten[0].staffel), "Eintritt Juli bis Dezember: 50 %")
        XCTAssertEqual(a.letzte("beitragsarten_uebersicht") as? [String: Int], ["p_jahr": 2026])
    }
}
