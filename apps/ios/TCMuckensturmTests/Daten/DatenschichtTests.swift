import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Daten/ gegen aufgezeichnete Serverantworten (Antworten/, vom lokalen Stack):
 * jede Abfrage ruft die richtige RPC mit den richtigen Parametern und liest die
 * Antwort; Fehler der Datenbank, fehlendes Netz und eine abgelaufene Sitzung
 * werden zum Satz fuer die Anzeige. Ohne Netz (Hilfen/Attrappe.swift).
 */
final class DatenschichtTests: XCTestCase {
    private var a: Attrappe!
    private var client: SupabaseClient!

    override func setUp() {
        a = Attrappe()
        client = a.client()
    }

    private func meldung(_ aufruf: () async throws -> some Any) async -> String? {
        do {
            _ = try await aufruf()
            return nil
        } catch {
            XCTAssertTrue(error is Meldung, "Lesende Aufrufe werfen Meldung, nicht \(type(of: error))")
            return (error as? Meldung)?.text
        }
    }

    // MARK: - Jede Aufzeichnung laesst sich lesen

    func testAufzeichnungenDekodieren() throws {
        func lies<T: Decodable>(_ name: String, _: T.Type) throws {
            XCTAssertNoThrow(try JSONDecoder().decode(T.self, from: Beispiel.daten(name)), name)
        }
        try lies("meine_merkmale", [MerkmalZeile].self)
        try lies("meine_buchungen", [MeineBuchung].self)
        try lies("offene_spiele", [OffenesSpiel].self)
        try lies("tagesplan", [TagesBelegung].self)
        try lies("buchungsregeln", [Buchungsregeln].self)
        try lies("belegungsarten_aktiv", [Buchungsart].self)
        try lies("belegungsarten_aktiv-sperrung", [Buchungsart].self)
        try lies("plaetze_aktiv", [AktiverPlatz].self)
        try lies("mein_kontingent", [Kontingent].self)
        try lies("verzeichnis", [Mitglied].self)
        try lies("meine_entnahmen", [EigenesGetraenk].self)
        try lies("getraenkekarte", [Getraenk].self)
        try lies("mein_arbeitsdienst", [Arbeitsdienst].self)
        try lies("veranstaltungen_fuer_mich", [MitgliedEvent].self)
        try lies("meine_benachrichtigungen", [Benachrichtigung].self)
        try lies("meine_zustimmungen", [Zustimmung].self)
        try lies("plaetze_uebersicht", [VerwalteterPlatz].self)
        try lies("serien_uebersicht", [Serie].self)
        try lies("serie_vorschau", [SerienTermin].self)
        // ich, mein_profil, mein_onboarding und die Abrechnung lesen die Leser in Kern/ (LeserTests).
        XCTAssertEqual(IchLogik.ichLesen(Leser.parse(Beispiel.roh("ich"))).person?.vorname, "Noah")
        XCTAssertEqual(Profil.meinProfilLesen(Leser.parse(Beispiel.roh("mein_profil"))).vorname, "Noah")
    }

    // MARK: - Startdaten

    func testStartdatenLesen() async throws {
        let d = Startdaten(client: client)
        let name = try await d.ich().name
        XCTAssertEqual(name, MeinName(vorname: "Noah", nachname: "Brandt"))
        let meine = try await d.meineBuchungen()
        XCTAssertEqual(meine.map(\.platzName), ["Platz 3", "Platz 5"])
        XCTAssertEqual(meine[1].spieler?.count, 3)
        XCTAssertNil(meine[1].spieler?[2] ?? nil, "Ein freier Platz kommt als null")
        let offen = try await d.offeneSpiele()
        XCTAssertEqual(offen.first?.suchfilter, Suchfilter(von: 10, bis: 15, fuer: "alle"))
        XCTAssertEqual(offen.last?.suchfilter, .offen)

        let plan = try await d.tagesplan("2026-11-17")
        XCTAssertEqual(a.letzte("tagesplan")?["p_tag"] as? String, "2026-11-17")
        XCTAssertEqual(plan.count, 5)
        XCTAssertEqual(plan.filter { $0.istEigene == true }.count, 1)
        XCTAssertNotNil(plan.first?.serieId)

        let e = try await d.buchungsregeln()
        XCTAssertEqual(e?.oeffnung, "08:00:00")
        XCTAssertEqual(e?.gastgebuehrCent, 1000)
        let arten = try await d.buchungsarten()
        XCTAssertEqual(arten.map(\.schluessel), ["einzel", "doppel"])
        XCTAssertEqual(a.letzte("belegungsarten_aktiv")?["p_sorte"] as? String, "buchung")
        let plaetze = try await d.plaetze()
        XCTAssertEqual(plaetze.count, 8)
        let getraenke = try await d.eigeneGetraenke()
        XCTAssertEqual(getraenke.filter { $0.storniertAm != nil }.count, 1)
        let dienst = try await d.arbeitsdienst()
        XCTAssertEqual(dienst, Arbeitsdienst(jahr: 2026, soll: 8, ist: 6, fehlend: 2))
        let events = try await d.veranstaltungen()
        XCTAssertEqual(events.count, 6)
        XCTAssertEqual(events.first?.meineGebuehrCent, 1250)

        let nachrichten = try await d.benachrichtigungen()
        XCTAssertEqual(a.letzte("meine_benachrichtigungen")?["p_limit"] as? Int, 30)
        XCTAssertEqual(nachrichten.filter { $0.gelesenAm == nil }.count, 2)
        let ungelesen = await d.ungelesen()
        XCTAssertEqual(ungelesen, 2)
        a.setze("benachrichtigungen_gelesen", json: "2")
        let abgehakt = try await d.markiereGelesen()
        XCTAssertEqual(abgehakt, 2)
    }

    /// Leere Antworten: keine Zeile heisst nil bzw. leere Liste, kein Fehler.
    func testStartdatenOhneZeilen() async throws {
        for rpc in ["buchungsregeln", "mein_arbeitsdienst", "meine_buchungen"] { a.setze(rpc, json: "[]") }
        a.setze("ich", json: #"{"person":null,"theke":true,"zugang":true}"#)
        let d = Startdaten(client: client)
        let name = try await d.ich().name
        XCTAssertNil(name)
        let e = try await d.buchungsregeln()
        XCTAssertNil(e)
        let dienst = try await d.arbeitsdienst()
        XCTAssertNil(dienst)
        let meine = try await d.meineBuchungen()
        XCTAssertEqual(meine, [])
        // Der Zaehler der Glocke: jeder Fehler zaehlt als 0.
        a.setze("meine_ungelesenen", .netzfehler(.timedOut))
        let ungelesen = await d.ungelesen()
        XCTAssertEqual(ungelesen, 0)
    }

    // MARK: - Fehlerfaelle

    func testFehlerDerDatenbankWerdenZumSatz() async {
        let d = Startdaten(client: client)
        // Aufgezeichnet: buchung_stornieren mit unbekannter Kennung -> 500, P0002 und ein deutscher Satz.
        a.setze("meine_buchungen", .fehler("P0002", "Diese Buchung gibt es nicht.", status: 500))
        var text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, "Diese Buchung gibt es nicht.")
        // Ohne Satz entscheidet der Code.
        a.setze("meine_buchungen", .fehler("42501", "permission denied for function meine_buchungen", status: 403))
        text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, "Dafür fehlt dir die Berechtigung.")
        // Constraint-Namen im Text.
        a.setze("meine_buchungen", .fehler("23P01", #"conflicting key value violates exclusion constraint "belegungen_keine_ueberlappung""#, status: 409))
        text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, "Dieser Platz ist zu der Zeit bereits belegt.")
        // Unbekannte RPC (PGRST202, aufgezeichnet): kein englischer Rohtext.
        a.setze("meine_buchungen", .fehler("PGRST202", "Could not find the function public.meine_buchungen without parameters in the schema cache", status: 404))
        text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, DbFehler.allgemeinerFehlerText)
    }

    func testOhneNetz() async {
        let d = Startdaten(client: client)
        for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotConnectToHost, .networkConnectionLost] {
            a.setze("meine_buchungen", .netzfehler(code))
            let text = await meldung { try await d.meineBuchungen() }
            XCTAssertEqual(text, DbFehler.verbindungsfehlerText, "\(code)")
        }
        // Schreibend: dieselbe Meldung im Ergebnis statt als Fehler.
        a.netzAus()
        let r = await Platzdaten(client: client).spieleMit("b1")
        XCTAssertEqual(r, PlatzErgebnis(ok: false, meldung: DbFehler.verbindungsfehlerText, ohneAntwort: true))
    }

    /// Eine Antwort, die nicht zum Modell passt, wird zum allgemeinen Satz - kein Absturz.
    func testKaputteAntwort() async {
        let d = Startdaten(client: client)
        a.setze("meine_buchungen", json: #"[{"belegung_id":17}]"#)
        var text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, DbFehler.allgemeinerFehlerText)
        a.setze("meine_buchungen", json: "<html>Bad Gateway</html>")
        text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, DbFehler.allgemeinerFehlerText)
        a.setze("meine_buchungen", .json("<html>Bad Gateway</html>", status: 502))
        text = await meldung { try await d.meineBuchungen() }
        XCTAssertEqual(text, DbFehler.allgemeinerFehlerText)
    }

    /// Die Datenbank weist ein abgelaufenes Token ab (PGRST301 mit 401).
    func testAbgelaufenesTokenBeimLesen() async {
        a.setze("meine_buchungen", .abgelaufen)
        let text = await meldung { try await Startdaten(client: self.client).meineBuchungen() }
        XCTAssertEqual(text, DbFehler.allgemeinerFehlerText)
    }

    /// Abgelaufene Sitzung, Erneuern klappt: die Abfrage laeuft mit dem neuen Token.
    func testAbgelaufeneSitzungWirdErneuert() async throws {
        let client = a.client(.abgelaufen)
        let meine = try await Startdaten(client: client).meineBuchungen()
        XCTAssertEqual(meine.count, 2)
        let erneuern = try XCTUnwrap(a.anfragen.first { $0.pfad == "/auth/v1/token" })
        XCTAssertEqual(erneuern.abfrage, "grant_type=refresh_token")
        XCTAssertEqual(erneuern.text("refresh_token"), "attrappe-refresh")
        let abfrage = try XCTUnwrap(a.aufrufe("meine_buchungen").first)
        XCTAssertEqual(abfrage.kopf["Authorization"], "Bearer \(Beispiel.sitzung().accessToken)")
    }

    /// Abgelaufene Sitzung, das Erneuern wird abgewiesen (aufgezeichnet: 400 "Refresh token is not valid").
    func testAbgelaufeneSitzungOhneErneuerung() async {
        a.setze("/auth/v1/token", .authFehler("validation_failed", "Refresh token is not valid", status: 400))
        let client = a.client(.abgelaufen)
        // Die Datenbank weist den Aufruf dann als anonym ab (42501).
        a.setze("meine_buchungen") { anfrage in
            anfrage.kopf["Authorization"] == "Bearer \(Beispiel.sitzung(abgelaufen: true).accessToken)"
                ? .json("[]") : .fehler("42501", "permission denied for function meine_buchungen", status: 401)
        }
        let text = await meldung { try await Startdaten(client: client).meineBuchungen() }
        XCTAssertEqual(text, "Dafür fehlt dir die Berechtigung.")
        // supabase-swift schickt die Abfrage ohne Sitzung mit dem oeffentlichen Schluessel - nie mit dem alten Token.
        XCTAssertFalse(a.aufrufe("meine_buchungen").isEmpty)
    }

    // MARK: - Kontodaten

    func testKontodatenLesen() async throws {
        let d = Kontodaten(client: client)
        let profil = try await d.profil()
        XCTAssertEqual(profil.vorname, "Noah")
        XCTAssertNil(profil.titel)
        XCTAssertEqual(profil.mitgliedschaft?.nummer, "0360")
        // meine_forderungen und mein_mandat kommen aus packages/core/src/beispiele.
        let forderungen = try await d.forderungen()
        XCTAssertEqual(forderungen.map(\.betragCent), [6000])
        let mandat = try await d.mandat()
        XCTAssertEqual(mandat.mandat?.ibanEnde, "0007")
        XCTAssertEqual(mandat.mandat?.inhaber, "Eva Elternteil")
        let merkmale = try await d.merkmale()
        XCTAssertEqual(merkmale.count, 6)
        XCTAssertEqual(merkmale.first { $0.code == "mailbenachrichtigung" }?.optionWert, "wichtige")
        // Parameter gibt es keine mehr.
        XCTAssertEqual(a.letzte("meine_merkmale")?.count, 0)
    }

    func testProfilSpeichern() async throws {
        let d = Kontodaten(client: client)
        let alt: [String: String?] = ["vorname": "Noah", "nachname": "Brandt", "ort": "Stuttgart", "mobil": "0170 1234567"]
        // Nichts geaendert: keine Anfrage.
        var r = await d.speichereProfil(neu: alt, alt: alt)
        XCTAssertEqual(r, .fehler("Nichts geändert."))
        XCTAssertTrue(a.aufrufe("person_aendern").isEmpty)
        // Nur die geaenderten Felder gehen hinaus; leer loescht (null).
        var neu = alt
        neu["ort"] = "Fellbach"
        neu["mobil"] = ""
        r = await d.speichereProfil(neu: neu, alt: alt)
        XCTAssertEqual(r, .erfolg("Gespeichert."))
        let aenderung = a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]
        XCTAssertEqual(aenderung?["ort"] as? String, "Fellbach")
        XCTAssertTrue(aenderung?["mobil"] is NSNull)
        XCTAssertEqual(aenderung?.count, 2)
        // Ein Pruefungsfehler bleibt in der App.
        neu["vorname"] = " "
        r = await d.speichereProfil(neu: neu, alt: alt)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(r.feld, "vorname")
        XCTAssertEqual(a.aufrufe("person_aendern").count, 1)
        // Die Datenbank lehnt ab: ihr Satz steht im Ergebnis.
        a.setze("person_aendern", .fehler("P0001", "Die Postleitzahl hat fünf Ziffern."))
        neu["vorname"] = "Noah"
        r = await d.speichereProfil(neu: neu, alt: alt)
        XCTAssertEqual(r, .fehler("Die Postleitzahl hat fünf Ziffern."))
    }

    func testTennisMerkmaleKuendigung() async {
        let d = Kontodaten(client: client)
        // Tennis: LK und nuLiga-ID gehen immer beide hinaus, leer als null.
        var r = await d.speichereTennis(lk: " lk 14.5 ", nuligaId: "")
        XCTAssertEqual(r, .erfolg("Gespeichert."))
        let tennis = a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]
        XCTAssertEqual(tennis?["lk"] as? String, "LK14,5")
        XCTAssertTrue(tennis?["nuliga_id"] is NSNull)
        // Der Fehler nennt sein Feld, auch bei der nuLiga-ID.
        r = await d.speichereTennis(lk: "99", nuligaId: "")
        XCTAssertEqual(r.feld, TennisLogik.feldLk)
        r = await d.speichereTennis(lk: "", nuligaId: String(repeating: "1", count: 41))
        XCTAssertEqual(r, .fehler(Profil.nuligaIdFehler, feld: TennisLogik.feldNuliga))
        XCTAssertEqual(a.aufrufe("person_aendern").count, 1)

        // Optionale Parameter fehlen, statt null zu sein.
        r = await d.setzeMerkmal(code: "mailbenachrichtigung", option: "alle")
        XCTAssertEqual(r, .erfolg("Gespeichert."))
        XCTAssertEqual(a.letzte("merkmal_setzen") as? [String: String], ["p_code": "mailbenachrichtigung", "p_option": "alle"])
        r = await d.entferneMerkmal(code: "foto")
        XCTAssertEqual(r, .erfolg("Entfernt."))
        XCTAssertEqual(a.letzte("merkmal_entfernen") as? [String: String], ["p_code": "foto"])
        a.setze("merkmal_setzen", .fehler("42501", "permission denied"))
        r = await d.setzeMerkmal(code: "ehrung", option: "goldene_nadel")
        XCTAssertEqual(r, .fehler("Dafür fehlt dir die Berechtigung."))

        // Kuendigung: ohne Grund fehlt der Parameter.
        r = await d.kuendigen("  Umzug  ")
        XCTAssertEqual(r, .erfolg(Kuendigung.eingereicht))
        XCTAssertEqual(a.letzte("kuendigen") as? [String: String], ["p_grund": "Umzug"])
        r = await d.kuendigen("")
        XCTAssertEqual(a.letzte("kuendigen")?.count, 0)
        r = await d.kuendigungZuruecknehmen()
        XCTAssertEqual(r, .erfolg(Kuendigung.zurueckgenommen))
        a.setze("kuendigen", .netzfehler(.notConnectedToInternet))
        r = await d.kuendigen(nil)
        XCTAssertEqual(r, .fehler(Meldung(text: DbFehler.verbindungsfehlerText, ohneAntwort: true)))
    }

    /// Status 200 allein bestaetigt nichts, er kann auch von einem Gateway kommen. Wo die Datenbank eine Kennung
    /// zurueckgibt, zaehlt nur die, sonst nur eine leere Antwort oder `null`.
    func testNurDieDatenbankBestaetigt() async {
        let (k, i) = (Kontodaten(client: client), Ideendaten(client: client))
        func absage(_ r: Ergebnis) -> Meldung? { r.ok ? nil : Meldung(text: r.meldung, ohneAntwort: r.ohneAntwort) }
        let kennung: [(String, () async -> Meldung?)] = [
            ("mandat_erteilen", { absage(await k.erteileMandat(iban: "DE89370400440532013000", kontoinhaber: "Eva Beispiel", bestaetigt: true)) }),
            ("rueckmeldung_anlegen", { absage(await i.anlegen(art: .idee, titel: "Flutlicht", beschreibung: "")) }),
        ]
        let nichts: [(String, () async -> Meldung?)] = [
            ("kuendigen", { absage(await k.kuendigen(nil)) }),
        ]
        let (id, fremd) = (#""c0000000-0000-4000-8000-000000000009""#, Meldung(text: DbFehler.allgemeinerFehlerText, ohneAntwort: true))
        for (aufrufe, gut) in [(kennung, [id]), (nichts, ["", "null"])] {
            for text in ["", "null", id, "{}", "[]", "false", #""ok""#, #"{"code":"P0001","message":"Nein."}"#, " ", "<html>Wartung</html>"] {
                for (rpc, ruf) in aufrufe {
                    a.setze(rpc, .json(text))
                    let r = await ruf()
                    XCTAssertEqual(r, gut.contains(text) ? nil : fremd, "\(rpc): \(text)")
                }
            }
        }
    }

    /// Eine Seite von davor heisst nicht „kein Mandat“: Danach ginge ein zweites hinaus.
    func testMandatNurAusDerDatenbank() async {
        let d = Kontodaten(client: client)
        for text in ["<html>Wartung</html>", "", "null", "{}", #"{"mandat":{},"mandatstext":null}"#,
                     #"{"mandat":null,"moeglich":true}"#, #"{"mandat":{"id":""},"moeglich":false}"#] {
            for rpc in ["mein_mandat", "mandat_vorschau"] { a.setze(rpc, .json(text)) }
            let mandat = await meldung { try await d.mandat() }
            XCTAssertEqual(mandat, DbFehler.allgemeinerFehlerText, text)
            let vorschau = await meldung { try await d.mandatVorschau() }
            XCTAssertEqual(vorschau, DbFehler.allgemeinerFehlerText, text)
        }
        // Alles genannt, aber „kein Mandat“ ist nur ein echtes `null`.
        for (mandat, gut) in [("null", true), (#"{"id":"5529a1f6-6f98-41be-9b62-1dffbf9a28b9"}"#, true), ("false", false), ("{}", false),
                              ("[]", false), (#""""#, false), (#"{"id":null}"#, false), (#"{"id":""}"#, false), (#"{"id":"m1"}"#, false)] {
            a.setze("mein_mandat", json: #"{"mandat":\#(mandat),"braucht_mandat":true,"laufende_lastschriften":[]}"#)
            let gemeldet = await meldung { try await d.mandat() }
            XCTAssertEqual(gemeldet, gut ? nil : DbFehler.allgemeinerFehlerText, mandat)
        }
    }

    // MARK: - Vereinsdaten

    func testGetraenke() async throws {
        let d = Vereinsdaten(client: client)
        let karte = try await d.getraenkekarte()
        XCTAssertEqual(karte.count, 11)
        XCTAssertEqual(karte.first?.preisCent, 150)

        // Die RPC gibt die ID der neuen Entnahme zurueck; nur sie nimmt "Rückgängig" zurueck,
        // nicht was in derselben Zeit auf einem anderen Geraet dazukam.
        let kennung = "e2e00000-0000-4000-8000-000000000042"
        a.setze("entnahme_buchen", json: "\"\(kennung)\"")
        let gebucht = await d.bucheGetraenk(karte[0].id, menge: 2)
        XCTAssertEqual(gebucht, .success(kennung))
        XCTAssertEqual(a.letzte("entnahme_buchen")?["p_getraenk"] as? String, karte[0].id)
        XCTAssertEqual(a.letzte("entnahme_buchen")?["p_menge"] as? Int, 2)
        a.setze("entnahme_buchen", .fehler("P0002", "Artikel nicht verfügbar.", status: 500))
        let gescheitert = await d.bucheGetraenk(karte[0].id, menge: 1)
        XCTAssertEqual(gescheitert, .failure(Meldung(text: "Artikel nicht verfügbar.")))
        var r = await d.storniereGetraenk("g1")
        XCTAssertNil(r)
        XCTAssertEqual(a.letzte("entnahme_stornieren") as? [String: String], ["p_id": "g1", "p_grund": "Fehlbuchung"])
        a.setze("entnahme_stornieren", .fehler("P0001", "Das Zeitfenster zum Zurücknehmen ist vorbei."))
        r = await d.storniereGetraenk("g1")
        XCTAssertEqual(r, Meldung(text: "Das Zeitfenster zum Zurücknehmen ist vorbei."))
        // Nichts davon kommt sicher von der Datenbank: Es kann gebucht oder zurueckgenommen sein.
        for fremd in [
            .netzfehler(.networkConnectionLost), .json(#"{"message":"The upstream server is timing out"}"#, status: 504),
            .json("<html><body>Bitte anmelden</body></html>"), .json("\"ok\""), .json("null"),
        ] as [Attrappe.Antwort] {
            a.setze("entnahme_buchen", fremd)
            a.setze("entnahme_stornieren", fremd)
            guard case let .failure(m) = await d.bucheGetraenk(karte[0].id, menge: 1) else { XCTFail("gebucht: \(fremd)"); continue }
            XCTAssertTrue(m.ohneAntwort, "\(fremd)")
            r = await d.storniereGetraenk("g1")
            XCTAssertEqual(r?.ohneAntwort, true, "\(fremd)")
        }
    }

    func testVeranstaltungen() async throws {
        let d = Vereinsdaten(client: client)
        let id = "e0000000-0000-4000-8000-000000000003"
        a.setze("mein_wartelistenplatz", json: "2")
        let geladen = try await d.veranstaltung(id)
        let detail = try XCTUnwrap(geladen)
        XCTAssertEqual(detail.event.titel, "Weihnachtsfeier")
        XCTAssertEqual(detail.event.meinStand, "wartend")
        XCTAssertEqual(detail.wartePlatz, 2)
        XCTAssertEqual(a.letzte("mein_wartelistenplatz") as? [String: String], ["p_veranstaltung": id])
        // Die Liste kommt ganz; die App sucht die Veranstaltung darin (wie Android).
        XCTAssertFalse(a.aufrufe("veranstaltungen_fuer_mich").isEmpty)
        // Der Wartelistenplatz ist Beiwerk: faellt er aus, bleibt das Detail.
        a.setze("mein_wartelistenplatz", .fehler("P0001", "Kaputt."))
        let ohnePlatz = try await d.veranstaltung(id)
        XCTAssertNotNil(ohnePlatz)
        XCTAssertNil(ohnePlatz?.wartePlatz)
        let fehlt = try await d.veranstaltung("gibtsnicht")
        XCTAssertNil(fehlt)
        a.setze("veranstaltungen_fuer_mich", .netzfehler(.notConnectedToInternet))
        let text = await meldung { try await d.veranstaltung(id) }
        XCTAssertEqual(text, DbFehler.verbindungsfehlerText)

        // Ob angemeldet oder Warteliste, sagt die Datenbank, nicht die Zahlen von vorhin.
        for (art, rpc) in [(Anmeldung.Art.neu, "veranstaltung_anmelden"), (.aendern, "anmeldung_aendern")] {
            for stand in ["angemeldet", "wartend"] {
                a.setze(rpc, json: "\"\(stand)\"")
                let r = await d.sende(id, Anmeldung(art, begleitpersonen: 1, bemerkung: " Salat\n"))
                XCTAssertEqual(r, .success(stand))
                XCTAssertEqual(a.letzte(rpc)?["p_begleitpersonen"] as? Int, 1)
                XCTAssertEqual(a.letzte(rpc)?["p_bemerkung"] as? String, "Salat")
            }
            _ = await d.sende(id, Anmeldung(art, bemerkung: " "))
            XCTAssertNil(a.letzte(rpc)?["p_bemerkung"], "Ohne Bemerkung fehlt der Parameter")
            a.setze(rpc, .fehler("P0002", "Diese Veranstaltung gibt es nicht.", status: 500))
            let nein = await d.sende("dead", Anmeldung(art))
            XCTAssertEqual(nein, .failure(Meldung(text: "Diese Veranstaltung gibt es nicht.")))
            for antwort in [PlaetzeTestfall.html, .json("\"abgemeldet\""), .json("null"), .leer] {
                a.setze(rpc, antwort)
                let r = await d.sende(id, Anmeldung(art))
                XCTAssertEqual(r, .failure(Rpc.fremdeAntwort), "\(antwort)")
            }
        }
        let ab = await d.sende(id, Anmeldung(.ab))
        XCTAssertEqual(ab, .success("abgemeldet"))
        XCTAssertEqual(a.letzte("veranstaltung_abmelden") as? [String: String], ["p_veranstaltung": id])
        for antwort in [PlaetzeTestfall.html, .json(""), .json("null")] {
            a.setze("veranstaltung_abmelden", antwort)
            let r = await d.sende(id, Anmeldung(.ab))
            XCTAssertEqual(r, .failure(Rpc.fremdeAntwort), "\(antwort)")
        }
    }

    // MARK: - Platzdaten

    func testPlatzdatenLesen() async throws {
        let d = Platzdaten(client: client)
        let k = try await d.kontingent()
        XCTAssertEqual(k, Kontingent(belegt: 1, erlaubt: 3))
        a.setze("mein_kontingent", json: "[]")
        let leer = try await d.kontingent()
        XCTAssertEqual(leer, .leer)
        let sperrarten = try await d.sperrarten()
        XCTAssertEqual(sperrarten.map(\.schluessel), ["training", "verbandsspiel", "platzpflege"])
        XCTAssertEqual(a.letzte("belegungsarten_aktiv")?["p_sorte"] as? String, "sperrung")
        let verzeichnis = try await d.verzeichnis()
        XCTAssertEqual(verzeichnis.first?.name, "Christian Bauer")
        let ich = try await d.ich()
        XCTAssertFalse(ich.platzRechte)
        a.setze("ich", json: Beispiel.roh("ich-admin")!)
        let admin = try await d.ich()
        XCTAssertTrue(admin.platzRechte)
    }

    func testBuchen() async {
        let d = Platzdaten(client: client)
        // 18.11.2026 17:00 in Berlin = 16:00 UTC
        let beginn = Zeit.berlinTime(day: "2026-11-18", minutes: 17 * 60)
        a.setze("buchung_anlegen", json: "\"b0000000-0000-4000-8000-0000000000ff\"")
        var r = await d.bucheplatz(courtId: "c1", beginn: beginn, typ: "einzel", mitspieler: ["m2"], gaeste: [], sucheMitspieler: false,
                                   filter: Suchfilter(von: 10, bis: 15, fuer: "alle"))
        XCTAssertEqual(r, PlatzErgebnis(ok: true, meldung: "Platz gebucht."))
        var p = a.letzte("buchung_anlegen") ?? [:]
        XCTAssertEqual(p["p_platz"] as? String, "c1")
        XCTAssertEqual(Zeit.datum(p["p_beginn"] as? String ?? ""), beginn)
        XCTAssertEqual(p["p_art"] as? String, "einzel")
        XCTAssertEqual(p["p_mitspieler"] as? [String], ["m2"])
        XCTAssertEqual(p["p_sucht"] as? Bool, false)
        // Ohne Suche zaehlt der Filter nicht: die Parameter fehlen ganz.
        XCTAssertNil(p["p_lk_von"])
        XCTAssertNil(p["p_fuer"])

        r = await d.bucheplatz(courtId: "c1", beginn: beginn, typ: "doppel", mitspieler: [], gaeste: ["Gast"], sucheMitspieler: true,
                               filter: Suchfilter(von: 10, bis: 15, fuer: nil))
        p = a.letzte("buchung_anlegen") ?? [:]
        XCTAssertEqual(p["p_sucht"] as? Bool, true)
        XCTAssertEqual(p["p_lk_von"] as? Double, 10)
        XCTAssertEqual(p["p_lk_bis"] as? Double, 15)
        XCTAssertEqual(p["p_gaeste"] as? [String], ["Gast"])

        a.setze("buchung_anlegen", .fehler("23P01", #"conflicting key value violates exclusion constraint "belegungen_keine_ueberlappung""#, status: 409))
        r = await d.bucheplatz(courtId: "c1", beginn: beginn, typ: "einzel", mitspieler: [], gaeste: [], sucheMitspieler: true)
        XCTAssertFalse(r.ok)
        XCTAssertFalse(r.ohneAntwort)
    }

    /// Was davor steht, antwortet auch mit 200. Nur die Datenbank bestaetigt: beim Buchen mit der Kennung, sonst mit nichts.
    func testPlaetzeBestaetigtNurDieDatenbank() async {
        let d = Platzdaten(client: client)
        for (rpc, tun) in [
            ("buchung_anlegen", { await d.bucheplatz(courtId: "c1", beginn: Date(), typ: "einzel", mitspieler: [], gaeste: [], sucheMitspieler: false) }),
            ("buchung_stornieren", { await d.storniereBuchung("b1") }), ("serientermin_absagen", { await d.sageSerienterminAb("b1", grund: nil) }),
            ("sperrung_aufheben", { await d.hebeSperreAuf("b1") }), ("buchung_mitspielen", { await d.spieleMit("b1") }),
            ("buchung_austragen", { await d.verlasseBuchung("b1") }),
            ("buchung_mitspieler_setzen", { await d.aendereMitspieler(bookingId: "b1", mitglieder: [], gaeste: []) }),
            ("buchung_suche_setzen", { await d.sucheMitspieler("b1", gesucht: true) }),
        ] as [(String, () async -> PlatzErgebnis)] {
            let kennung = "\"b0000000-0000-4000-8000-0000000000ff\""
            for (antwort, gilt) in [("<html></html>", false), (kennung, rpc == "buchung_anlegen"), ("null", rpc != "buchung_anlegen"), ("", rpc != "buchung_anlegen")] {
                a.setze(rpc, json: antwort)
                let r = await tun()
                XCTAssertEqual(r.ok, gilt, "\(rpc): \(antwort)")
                XCTAssertEqual(r.ohneAntwort, !gilt, "\(rpc): \(antwort)")
            }
        }
    }

    func testBuchungAendernUndStornieren() async {
        let d = Platzdaten(client: client)
        var r = await d.aendereMitspieler(bookingId: "b1", mitglieder: ["m2"], gaeste: [" Gast ", "  "])
        XCTAssertTrue(r.ok)
        XCTAssertEqual(a.letzte("buchung_mitspieler_setzen")?["p_gaeste"] as? [String], ["Gast"])
        r = await d.storniereBuchung("b1")
        XCTAssertEqual(r.meldung, "Buchung storniert.")
        XCTAssertEqual(a.letzte("buchung_stornieren") as? [String: String], ["p_id": "b1"])
        r = await d.sageSerienterminAb("b1", grund: "  ")
        XCTAssertEqual(r.meldung, "Der Termin ist abgesagt.")
        XCTAssertEqual(a.letzte("serientermin_absagen") as? [String: String], ["p_id": "b1"], "Ohne Grund fehlt p_grund")
        r = await d.sageSerienterminAb("b1", grund: "Feiertag")
        XCTAssertEqual(a.letzte("serientermin_absagen") as? [String: String], ["p_id": "b1", "p_grund": "Feiertag"])
        r = await d.hebeSperreAuf("b9")
        XCTAssertEqual(r.meldung, "Die Sperrung ist aufgehoben.")
        r = await d.spieleMit("b2")
        XCTAssertEqual(r.meldung, "Du bist eingetragen. Viel Spaß!")
        XCTAssertEqual(a.letzte("buchung_mitspielen") as? [String: String], ["p_id": "b2"])
        r = await d.verlasseBuchung("b2")
        XCTAssertTrue(r.ok)
        XCTAssertEqual(a.aufrufe("buchung_austragen").count, 1)

        r = await d.sucheMitspieler("b1", gesucht: true, filter: Suchfilter(von: 5, bis: 12, fuer: "weiblich"))
        XCTAssertEqual(r.meldung, "Die Buchung steht jetzt bei den offenen Spielen.")
        XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_sucht"] as? Bool, true)
        XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_lk_von"] as? Double, 5)
        r = await d.sucheMitspieler("b1", gesucht: false, filter: Suchfilter(von: 5, bis: 12, fuer: "weiblich"))
        XCTAssertEqual(r.meldung, "Die Buchung ist nicht mehr ausgeschrieben.")
        XCTAssertNil(a.letzte("buchung_suche_setzen")?["p_lk_von"], "Beim Abschalten geht kein Filter mit")

        a.setze("buchung_stornieren", .fehler("P0002", "Diese Buchung gibt es nicht.", status: 500))
        r = await d.storniereBuchung("dead")
        XCTAssertEqual(r, PlatzErgebnis(ok: false, meldung: "Diese Buchung gibt es nicht."))
        a.setze("buchung_mitspielen", .abgelaufen)
        r = await d.spieleMit("b2")
        XCTAssertEqual(r, PlatzErgebnis(ok: false, meldung: DbFehler.allgemeinerFehlerText))
    }

    /// Sperren ist zweistufig: liegen Buchungen im Weg, kommt ihre Zahl zurueck.
    func testSperren() async {
        let d = Platzdaten(client: client)
        let von = Zeit.berlinTime(day: "2026-11-18", minutes: 600)
        let bis = Zeit.berlinTime(day: "2026-11-18", minutes: 720)
        a.setze("sperrung_anlegen", json: #"[{"angelegt":1,"verdraengt":0}]"#)
        var r = await d.sperre(platzId: "c1", von: von, bis: bis, typCode: "platzpflege", grund: " Linien ", verdraengen: false)
        XCTAssertEqual(r, PlatzErgebnis(ok: true, meldung: "Gesperrt."))
        XCTAssertEqual(a.letzte("sperrung_anlegen")?["p_plaetze"] as? [String], ["c1"])
        XCTAssertEqual(a.letzte("sperrung_anlegen")?["p_titel"] as? String, "Linien")
        XCTAssertEqual(a.letzte("sperrung_anlegen")?["p_art"] as? String, "platzpflege")
        XCTAssertNil(a.letzte("sperrung_anlegen")?["p_id"])

        a.setze("sperrung_anlegen", .fehler("P0001", "2 Buchungen liegen in diesem Zeitraum. Bestaetige das Verdraengen."))
        r = await d.sperre(platzId: "c1", von: von, bis: bis, typCode: "platzpflege", grund: "", verdraengen: false)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(r.kollisionen, 2)

        a.setze("sperrung_aendern", json: #"[{"angelegt":0,"verdraengt":1}]"#)
        r = await d.aendereSperre(bookingId: "b9", platzIds: ["c1", "c2"], von: von, bis: bis, typCode: "training", grund: "", verdraengen: true)
        XCTAssertEqual(r, PlatzErgebnis(ok: true, meldung: PlaetzeLogik.sperreGeaendert(verdraengt: 1)))
        XCTAssertEqual(a.letzte("sperrung_aendern")?["p_id"] as? String, "b9")
        XCTAssertEqual(a.letzte("sperrung_aendern")?["p_verdraengen"] as? Bool, true)
        a.setze("sperrung_aendern", .fehler("42501", "permission denied"))
        r = await d.aendereSperre(bookingId: "b9", platzIds: ["c1"], von: von, bis: bis, typCode: "training", grund: "", verdraengen: false)
        XCTAssertEqual(r, PlatzErgebnis(ok: false, meldung: "Dafür fehlt dir die Berechtigung.", kollisionen: nil))
    }

    /// Alles, was nicht genau eine Zeile mit beiden Zahlen ist: Die Antwort fehlt.
    private static let keineZeile: [Attrappe.Antwort] = [
        .json("<html></html>"), .json("[]"), .json("[{}]"), .json(#"[{"angelegt":1}]"#), .json("null"), .leer,
        .json(#"[{"angelegt":1,"verdraengt":0},{"angelegt":1,"verdraengt":0}]"#), .netzfehler(.networkConnectionLost), .json("", status: 502),
    ]

    func testSperrenUndSerienOhneAntwort() async {
        let (platz, verwaltung) = (Platzdaten(client: client), Verwaltungsdaten(client: client))
        let (von, bis) = (Zeit.berlinTime(day: Beispiel.tag(1), minutes: 600), Zeit.berlinTime(day: Beispiel.tag(1), minutes: 720))
        let (ab, ende) = (VerwaltungLogik.isoZuDeutsch(Beispiel.tag(1)), VerwaltungLogik.isoZuDeutsch(Beispiel.tag(30)))
        let serie = SerienEingabe(
            courtId: "c8", bookingTypeCode: "training", weekday: 2, startTime: "18:30", endTime: "20:00", validFrom: ab, validTo: ende, title: "Training"
        )
        let wege: [(String, () async -> PlatzErgebnis)] = [
            ("sperrung_anlegen", { await platz.sperre(platzId: "c1", von: von, bis: bis, typCode: "platzpflege", grund: "", verdraengen: false) }),
            ("sperrung_aendern", {
                await platz.aendereSperre(bookingId: "b9", platzIds: ["c1"], von: von, bis: bis, typCode: "platzpflege", grund: "", verdraengen: false)
            }),
            ("sperrung_anlegen", {
                await verwaltung.sperre(platzIds: ["c1"], tag: ab, von: "10:00", bis: "12:00", artCode: "platzpflege", grund: "", verdraengen: false)
            }),
            ("serie_anlegen", { await verwaltung.legeSerieAn(serie, verdraengen: false) }),
            ("serie_aendern", {
                await verwaltung.aendereSerie(id: "s1", startTime: "18:30", endTime: "20:00", titel: "Training", validTo: ende, verdraengen: false)
            }),
        ]
        for (i, (rpc, sende)) in wege.enumerated() {
            for (j, antwort) in Self.keineZeile.enumerated() {
                a.setze(rpc, antwort)
                let r = await sende()
                XCTAssertFalse(r.ok, "\(i) \(rpc), \(j)")
                XCTAssertTrue(r.ohneAntwort, "\(i) \(rpc), \(j): \(r.meldung)")
                XCTAssertNil(r.kollisionen, "\(i) \(rpc), \(j)")
            }
        }
        for (j, antwort) in [Attrappe.Antwort.json("<html></html>"), .json("[]"), .leer, .netzfehler(.timedOut)].enumerated() {
            a.setze("serie_beenden", antwort)
            let r = await verwaltung.beendeSerie("s1")
            XCTAssertTrue(r.ohneAntwort, "beenden, \(j): \(r.meldung)")
        }
    }

    // MARK: - Onboardingdaten

    func testOnboardingLesen() async throws {
        a.setze("mein_onboarding", json: Beispiel.roh("mein_onboarding-offen")!)
        let d = Onboardingdaten(Rpc(client: client))
        let geladen = try await d.laden()
        let z = try XCTUnwrap(geladen)
        XCTAssertEqual(z.naechsterPflichtschritt, .stammdaten)
        XCTAssertEqual(z.schritte.count, 8)
        XCTAssertEqual(z.dokumente.map(\.code), ["satzung", "datenschutz"])
        XCTAssertEqual(z.mandat?.moeglich, true)
        XCTAssertNotNil(z.mandat?.mandatstext)
        XCTAssertEqual(z.profil.vorname, "Noah")
        // Ohne Person (Thekengeraet): nil.
        a.setze("mein_onboarding", json: #"{"person_id": null, "schritte": []}"#)
        let ohne = try await d.laden()
        XCTAssertNil(ohne)
        // Eine Seite von davor sagt dazu nichts, und eine Person ohne Schritte schickt die Datenbank nie.
        for fremd in ["<html></html>", "null", "{}", "", #"{"person_id": "x", "schritte": null}"#, #"{"person_id": "x", "schritte": []}"#] {
            a.setze("mein_onboarding", json: fremd)
            let text = await meldung { try await d.laden() }
            XCTAssertEqual(text, DbFehler.allgemeinerFehlerText, fremd)
        }
        a.setze("mein_onboarding", .netzfehler(.timedOut))
        let text = await meldung { try await d.laden() }
        XCTAssertEqual(text, DbFehler.verbindungsfehlerText)
    }

    /// Von den drei gleichzeitigen Aufrufen kommt jeder Fehler ganz an: Ohne Antwort heisst der Knopf "Erneut versuchen".
    func testOnboardingLesenOhneAntwort() async throws {
        a.setze("mein_onboarding", json: Beispiel.roh("mein_onboarding-offen")!)
        let d = Onboardingdaten(client: client)
        for rpc in ["meine_zustimmungen", "mein_profil", "meine_merkmale"] {
            a.setze(rpc, .netzfehler(.timedOut))
            do {
                _ = try await d.laden()
                XCTFail(rpc)
            } catch {
                XCTAssertEqual(error as? Meldung, Meldung(text: DbFehler.verbindungsfehlerText, ohneAntwort: true), rpc)
            }
            a.setze(rpc, json: Beispiel.text(rpc)!)
        }
        // Scheitern mehrere, zaehlen die Merkmale zuerst.
        a.setze("mein_profil", .netzfehler(.timedOut))
        a.setze("meine_merkmale", .fehler("P0001", "Bitte melde dich an."))
        let text = await meldung { try await d.laden() }
        XCTAssertEqual(text, "Bitte melde dich an.")
    }

    func testOnboardingSpeichern() async {
        let d = Onboardingdaten(client: client)
        let werte = [
            "vorname": " Kian ", "nachname": "Neumitglied", "geburtsdatum": "2014-10-01", "geschlecht": "maennlich",
            "strasse": "Hauptstr. 1", "plz": "70372", "ort": "Stuttgart", "mobil": "0170 1234567", "telefon": "",
        ]
        var r = await d.speichereStammdaten(werte)
        XCTAssertEqual(r, .erfolg("Deine Daten sind gespeichert."))
        let p = a.letzte("onboarding_stammdaten_speichern")?["p_daten"] as? [String: Any] ?? [:]
        XCTAssertEqual(p["vorname"] as? String, "Kian")
        XCTAssertEqual(p["geburtsdatum"] as? String, "2014-10-01")
        XCTAssertTrue(p["telefon"] is NSNull, "Leer wird null")
        r = await d.speichereStammdaten(werte.merging(["geschlecht": "male"]) { $1 })
        XCTAssertFalse(r.ok)
        XCTAssertEqual(a.aufrufe("onboarding_stammdaten_speichern").count, 1)

        r = await d.akzeptiereDokumente([])
        XCTAssertEqual(r, .erfolg(""))
        XCTAssertTrue(a.aufrufe("rechtstexte_zustimmen").isEmpty)
        r = await d.akzeptiereDokumente([
            Zustimmung(code: "satzung", titel: "Satzung", fassung: 2),
            Zustimmung(code: "datenschutz", titel: "Datenschutz", fassung: 1),
        ])
        XCTAssertEqual(a.letzte("rechtstexte_zustimmen")?["p_codes"] as? [String], ["satzung", "datenschutz"])
        // Je Code die Fassung vom Bildschirm, damit keine inzwischen neuere gilt.
        XCTAssertEqual(a.letzte("rechtstexte_zustimmen")?["p_fassungen"] as? [Int], [2, 1])
        // Fehlt eine Fassung, geht p_fassungen nicht mit.
        r = await d.akzeptiereDokumente([Zustimmung(code: "satzung", titel: "Satzung")])
        XCTAssertNil(a.letzte("rechtstexte_zustimmen")?["p_fassungen"])

        r = await d.speichereNotfallkontakt(name: "", telefon: "0711 1", beziehung: "")
        XCTAssertFalse(r.ok)
        XCTAssertTrue(a.aufrufe("person_aendern").isEmpty)
        r = await d.speichereNotfallkontakt(name: "Erika", telefon: "0711 1", beziehung: "")
        let notfall = a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]
        XCTAssertEqual(notfall?["notfall_name"] as? String, "Erika")
        XCTAssertTrue(notfall?["notfall_beziehung"] is NSNull)

        r = await d.erteileMandat(iban: "DE89370400440532013000", kontoinhaber: "", bestaetigt: false)
        XCTAssertFalse(r.ok)
        r = await d.erteileMandat(iban: "DE00123", kontoinhaber: "", bestaetigt: true)
        XCTAssertEqual(r.feld, "iban")
        XCTAssertTrue(a.aufrufe("mandat_erteilen").isEmpty)
        // Nur die Kennung des neuen Mandats bestaetigt es.
        a.setze("mandat_erteilen", json: "<html></html>")
        r = await d.erteileMandat(iban: "DE89370400440532013000", kontoinhaber: "Erika", bestaetigt: true)
        XCTAssertTrue(!r.ok && r.ohneAntwort)
        a.setze("mandat_erteilen", json: #""c0000000-0000-4000-8000-000000000009""#)
        r = await d.erteileMandat(iban: "DE89 3704 0044 0532 0130 00", kontoinhaber: " Erika Neumitglied ", bestaetigt: true)
        XCTAssertEqual(r, .erfolg("Das Mandat ist erteilt."))
        XCTAssertEqual(a.letzte("mandat_erteilen")?["p_iban"] as? String, "DE89370400440532013000")
        XCTAssertEqual(a.letzte("mandat_erteilen")?["p_inhaber"] as? String, "Erika Neumitglied")
        XCTAssertEqual(a.letzte("mandat_erteilen")?["p_zustimmung"] as? Bool, true)
    }

    /// Diese RPCs geben nichts zurueck: leer oder `null`. Alles andere kam nicht von der Datenbank.
    func testOnboardingGlaubtNurDerDatenbank() async {
        let d = Onboardingdaten(client: client)
        let stammdaten = [
            "vorname": "Kian", "nachname": "Neumitglied", "geburtsdatum": "2014-10-01", "geschlecht": "maennlich",
            "strasse": "Hauptstr. 1", "plz": "70372", "ort": "Stuttgart", "telefon": "0711 1",
        ]
        let aufrufe: [(rpc: String, los: () async -> Ergebnis)] = [
            ("onboarding_stammdaten_speichern", { await d.speichereStammdaten(stammdaten) }),
            ("rechtstexte_zustimmen", { await d.akzeptiereDokumente([Zustimmung(code: "satzung", titel: "Satzung", fassung: 2)]) }),
            ("person_aendern", { await d.speichereNotfallkontakt(name: "Erika", telefon: "0711 1", beziehung: "") }),
            ("person_aendern", { await d.speichereTennis(lk: "", nuligaId: "") }),
            ("merkmal_setzen", { await d.setzeMerkmal(code: "foto", option: "ja") }),
            ("merkmal_entfernen", { await d.entferneMerkmal(code: "foto") }),
        ]
        for (rpc, los) in aufrufe {
            for (antwort, ok) in [(Attrappe.Antwort.leer, true), (.json("null"), true), (.json("<html></html>"), false), (.netzfehler(.timedOut), false)] {
                a.setze(rpc, antwort)
                let r = await los()
                XCTAssertEqual(r.ok, ok, "\(rpc) \(antwort)")
                XCTAssertEqual(r.ohneAntwort, !ok, "\(rpc) \(antwort)")
            }
            a.setze(rpc, .fehler("P0001", "Nein."))
            let r = await los()
            XCTAssertEqual(r, .fehler("Nein."), rpc)
        }
    }

    /// Fehlt beim Abschluss noch etwas, nennt die Meldung der Datenbank es.
    func testOnboardingAbschliessen() async {
        let d = Onboardingdaten(client: client)
        // Sie nennt den Zeitpunkt. Alles andere kam nicht von ihr.
        a.setze("onboarding_abschliessen", json: #""2026-12-28T10:00:00+00:00""#)
        var e = await d.schliesseAb()
        XCTAssertEqual(e, Abschluss(ergebnis: .erfolg("Dein Konto ist freigeschaltet.")))
        for fremd in ["<html></html>", "null", ""] {
            a.setze("onboarding_abschliessen", json: fremd)
            e = await d.schliesseAb()
            XCTAssertEqual(e, Abschluss(ergebnis: .fehler(Rpc.fremdeAntwort)), fremd)
        }
        a.setze("onboarding_abschliessen", .fehler("P0001", "Es fehlt noch etwas: Stammdaten."))
        e = await d.schliesseAb()
        XCTAssertEqual(e, Abschluss(ergebnis: .fehler("Es fehlt noch etwas: Stammdaten.")))
        a.setze("onboarding_abschliessen", .netzfehler(.notConnectedToInternet))
        e = await d.schliesseAb()
        XCTAssertEqual(e, Abschluss(ergebnis: .fehler(Meldung(text: DbFehler.verbindungsfehlerText, ohneAntwort: true))))
    }

    // MARK: - Verwaltungsdaten

    func testVerwaltungLaden() async throws {
        a.setze("ich", json: Beispiel.roh("ich-admin")!)
        let d = Verwaltungsdaten(client: client)
        let stand = try await d.laden()
        XCTAssertEqual(stand.plaetze.count, 9)
        XCTAssertEqual(stand.aktivePlaetze.count, 8)
        XCTAssertEqual(stand.serien.first?.kuenftige, 8)
        XCTAssertEqual(stand.oeffnung, "08:00")
        // Faellt nur der Tagesplan aus, steht die Seite trotzdem; der Zustand der Plaetze ist unbekannt, nicht "frei".
        a.setze("tagesplan", .fehler("P0001", "Kaputt."))
        let ohnePlan = try await d.laden()
        XCTAssertEqual(ohnePlan.plaetze.count, 9)
        XCTAssertNil(ohnePlan.zustand)
        // Ohne Plaetze keine Seite.
        a.setze("plaetze_uebersicht", .fehler("42501", "permission denied"))
        let text = await meldung { try await d.laden() }
        XCTAssertEqual(text, "Die Plätze konnten nicht geladen werden. (Dafür fehlt dir die Berechtigung.)")
    }

    func testVerwaltungSperrenUndSerien() async {
        let d = Verwaltungsdaten(client: client)
        let morgen = Beispiel.tag(1)
        let tag = "\(morgen.suffix(2)).\(morgen.dropFirst(5).prefix(2)).\(morgen.prefix(4))"
        a.setze("sperrung_anlegen", json: #"[{"angelegt":2,"verdraengt":1}]"#)
        var r = await d.sperre(platzIds: ["c1", "c2"], tag: tag, von: "10:00", bis: "12:00", artCode: "platzpflege", grund: " Regen ", verdraengen: true)
        XCTAssertEqual(r, PlatzErgebnis(ok: true, meldung: VerwaltungLogik.gesperrtMeldung(angelegt: 2, verdraengt: 1)))
        XCTAssertEqual(a.letzte("sperrung_anlegen")?["p_plaetze"] as? [String], ["c1", "c2"])
        XCTAssertEqual(a.letzte("sperrung_anlegen")?["p_titel"] as? String, "Regen")
        XCTAssertEqual(Zeit.datum(a.letzte("sperrung_anlegen")?["p_von"] as? String ?? ""), Zeit.berlinTime(day: morgen, minutes: 600))
        // Unsinnige Eingabe: bleibt in der App.
        r = await d.sperre(platzIds: ["c1"], tag: tag, von: "25:99", bis: "10:00", artCode: "platzpflege", grund: "", verdraengen: false)
        XCTAssertEqual(r, PlatzErgebnis(ok: false, meldung: VerwaltungLogik.keineZeit))
        XCTAssertEqual(a.aufrufe("sperrung_anlegen").count, 1)
        a.setze("sperrung_anlegen", .fehler("P0001", "3 Buchungen liegen in diesem Zeitraum. Bestaetige das Verdraengen."))
        r = await d.sperre(platzIds: ["c1"], tag: tag, von: "10:00", bis: "12:00", artCode: "platzpflege", grund: "", verdraengen: false)
        XCTAssertEqual(r.kollisionen, 3)

        let eingabe = SerienEingabe(
            courtId: "c8", bookingTypeCode: "training", weekday: 2, startTime: "18:30", endTime: "20:00", validFrom: tag,
            validTo: tag.replacingOccurrences(of: String(morgen.prefix(4)), with: String(Int(morgen.prefix(4))! + 1)), title: "Jugendtraining"
        )
        switch await d.vorschau(eingabe) {
        case let .success(termine):
            XCTAssertEqual(termine.count, 2)
            XCTAssertEqual(termine.last?.belegtVon, "Julia Stein")
            XCTAssertEqual(a.letzte("serie_vorschau")?["p_wochentag"] as? Int, 2)
            XCTAssertEqual(a.letzte("serie_vorschau")?["p_gueltig_ab"] as? String, morgen)
        case let .failure(m):
            XCTFail(m.text)
        }
        a.setze("serie_vorschau", .netzfehler(.timedOut))
        if case let .failure(m) = await d.vorschau(eingabe) {
            XCTAssertEqual(m.text, DbFehler.verbindungsfehlerText)
        } else {
            XCTFail("Die Vorschau haette scheitern muessen")
        }

        a.setze("serie_anlegen", json: #"[{"angelegt":8,"verdraengt":0}]"#)
        r = await d.legeSerieAn(eingabe, verdraengen: false)
        XCTAssertTrue(r.ok, r.meldung)
        XCTAssertEqual(a.letzte("serie_anlegen")?["p_titel"] as? String, "Jugendtraining")
        a.setze("serie_aendern", .fehler("23P01", "2 Termine kollidieren mit bestehenden Buchungen. Bestätige das Verdrängen."))
        r = await d.aendereSerie(id: "s1", startTime: "18:30", endTime: "20:00", titel: "Training", validTo: "", verdraengen: false)
        XCTAssertEqual(r.kollisionen, 2)
        XCTAssertNil(a.letzte("serie_aendern")?["p_gueltig_bis"], "Ohne Angabe bleibt das Ende, wie es ist.")
        a.setze("serie_beenden", json: "4")
        r = await d.beendeSerie("s1")
        XCTAssertTrue(r.ok, r.meldung)
        XCTAssertEqual(a.letzte("serie_beenden") as? [String: String], ["p_id": "s1"])
        a.setze("serie_beenden", .fehler("P0002", "Diese Serie gibt es nicht.", status: 500))
        r = await d.beendeSerie("dead")
        XCTAssertEqual(r.meldung, "Diese Serie gibt es nicht.")
    }
}
