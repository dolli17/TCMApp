import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Anmelden, aendern und abmelden bei Veranstaltungen und Arbeitsdiensten: Der Knopf zeigt, was los ist, und ohne Antwort
 * behauptet die App nichts (docs/design/bewegung.md, Abschnitt 3 bis 5). Was daraus folgt, prueft das Modell ohne
 * Ansicht. Eine Seite baut nur auf, was man sehen muss: In der CI dauert jede fast eine Minute.
 */
final class VeranstaltungAblaufTests: PlaetzeTestfall {
    /// 12,50 € pro Person, 10 Plaetze, mit Begleitpersonen.
    private nonisolated static let sommerfest = "e0000000-0000-4000-8000-000000000001"
    /// Ohne Gebuehr, ohne Obergrenze, ohne Begleitpersonen.
    private nonisolated static let dienst = "e0000000-0000-4000-8000-000000000002"
    private nonisolated static let liste = "veranstaltungen_fuer_mich"
    private nonisolated static let gekappt = Attrappe.Antwort.netzfehler(.networkConnectionLost)
    private nonisolated static let (angemeldet, wartend) = (Attrappe.Antwort.json("\"angemeldet\""), Attrappe.Antwort.json("\"wartend\""))
    private nonisolated static let schonAngemeldet = Attrappe.Antwort.fehler("23505", "Du bist schon angemeldet.", status: 409)
    private static let anmeldenOffen = "Keine Antwort erhalten. Du bist vielleicht schon angemeldet. Ein zweiter Versuch meldet dich nicht doppelt an."
    private static let aendernOffen = "Keine Antwort erhalten. Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht."
    private static let abmeldenOffen = "Keine Antwort erhalten. Du bist vielleicht schon abgemeldet. Lade neu und sieh zuerst nach."

    private var id = sommerfest
    private lazy var s = a.sitzung()

    // MARK: - Hilfen

    private nonisolated static func dabei(_ stand: String = "angemeldet", mit: Int = 0, _ bemerkung: String? = nil) -> [String: Any] {
        ["mein_stand": stand, "meine_begleitpersonen": mit, "meine_bemerkung": bemerkung ?? NSNull()]
    }

    /// Was die Datenbank zu dieser Veranstaltung schickt: nie angemeldet, dazu `anders`.
    private func steht(_ anders: [String: Any] = [:]) -> String {
        let eigenes = ["mein_stand", "meine_begleitpersonen", "meine_bemerkung", "meine_gebuehr_cent", "meine_forderung_stand"]
        return Beispiel.veraendert(Self.liste) { zeilen in
            zeilen.map { zeile in
                guard zeile["id"] as? String == id else { return zeile }
                return zeile.merging(eigenes.map { ($0, NSNull() as Any) }) { $1 }.merging(anders) { $1 }
            }
        }
    }

    /// Von da an steht `danach` in der Datenbank, egal was als Antwort ankommt.
    private func wirkt(_ rpc: String, _ danach: [String: Any], antwort: Attrappe.Antwort) {
        let json = steht(danach)
        a.setze(rpc) { [a] _ in
            a.setze(Self.liste, json: json)
            return antwort
        }
    }

    private static func rpc(_ art: Anmeldung.Art) -> String {
        switch art {
        case .neu: "veranstaltung_anmelden"
        case .aendern: "anmeldung_aendern"
        case .ab: "veranstaltung_abmelden"
        }
    }

    /// Geladen, und zum Anmelden oder Aendern ist das Blatt offen.
    private func geladen(_ id: String = sommerfest, _ anders: [String: Any] = [:], blatt: Bool = true) async -> VeranstaltungZustand {
        self.id = id
        a.setze(Self.liste, json: steht(anders))
        // Auf einem langsamen Rechner sind die fuenf Sekunden der App zu knapp.
        let z = VeranstaltungZustand(id: id, frist: .seconds(60))
        await z.laden(s)
        z.karte = blatt
        return z
    }

    /// Schickt es ab und wartet auf die Antwort. Danach laufen Kreis und Haken ab, oder der Grund steht da und ist gelesen.
    private func sende(_ z: VeranstaltungZustand, _ v: Vorgang, _ was: Anmeldung, line: UInt = #line) async {
        z.sende(v, was, s)
        XCTAssertTrue(v.laeuft, line: line)
        await fertig(z, v, line: line)
    }

    private func fertig(_ z: VeranstaltungZustand, _ v: Vorgang, line: UInt = #line) async {
        let da = await warte(hoechstens: 20) { !v.laeuft }
        XCTAssertTrue(da, "keine Antwort", line: line)
        for ms in [340, 240, 320, 400] { await uhr.vor(ms) }
        // Nach einem Erfolg laedt die Seite neu.
        let neu = await warte(hoechstens: 20) { !z.gesperrt && (z.gezeigt?.event.personen != nil || z.fehler != nil) }
        XCTAssertTrue(neu, "nicht neu geladen", line: line)
    }

    private func stand(_ z: VeranstaltungZustand) -> String? { z.gezeigt?.event.meinStand }

    // MARK: - Was die Datenbank sagt

    func testErfolgZeigtDerHaken() async {
        for (art, mit, vorher, danach, antwort, satz) in [
            (.neu, 1, [:], Self.dabei(mit: 1), Self.angemeldet, "Du bist angemeldet."),
            (.neu, 0, ["personen": 10], Self.dabei("wartend"), Self.wartend, "Du stehst auf der Warteliste."),
            (.aendern, 1, Self.dabei(), Self.dabei(mit: 1), Self.angemeldet, "Deine Anmeldung ist geändert."),
            (.aendern, 0, Self.dabei("wartend", mit: 1), Self.dabei("wartend"), Self.wartend, "Geändert – du stehst weiter auf der Warteliste."),
            (.ab, 0, Self.dabei(), Self.dabei("abgemeldet"), .leer, "Du bist abgemeldet."),
        ] as [(Anmeldung.Art, Int, [String: Any], [String: Any], Attrappe.Antwort, String)] {
            let z = await geladen(Self.sommerfest, vorher, blatt: art != .ab)
            wirkt(Self.rpc(art), danach, antwort: antwort)
            let (gesagt, gespuert) = (angesagt.count, haptik.count)
            await sende(z, art == .ab ? z.abmelden : Vorgang(), Anmeldung(art, begleitpersonen: mit))
            XCTAssertFalse(z.karte, satz)
            // Der Haken hat es schon gezeigt: einmal vorgelesen, einmal zu spueren, auf der Seite steht es nicht noch einmal.
            XCTAssertNil(z.meldung, satz)
            XCTAssertEqual(Array(angesagt.dropFirst(gesagt)), [satz])
            XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.success], satz)
            XCTAssertEqual(stand(z), danach["mein_stand"] as? String, satz)
            // Wer sich danach wieder anmeldet, kann auch noch einmal abmelden.
            XCTAssertFalse(z.abmelden.knopfZu, satz)
        }
    }

    /// Die Uhr steht: Der Satz kommt sofort und ohne Haken.
    func testAndersAlsAngekuendigt() async {
        for (art, mit, vorher, stand, satz) in [
            (.neu, 0, [:], "wartend", "Für dich war kein Platz mehr frei. Du stehst auf der Warteliste."),
            (.neu, 1, [:], "wartend", "Für euch alle war kein Platz mehr frei. Du stehst auf der Warteliste."),
            (.neu, 0, ["personen": 10], "angemeldet", "Es war doch noch Platz: Du bist angemeldet."),
            (.aendern, 0, Self.dabei("wartend", mit: 1), "angemeldet", "Geändert – du bist jetzt angemeldet."),
        ] as [(Anmeldung.Art, Int, [String: Any], String, String)] {
            let z = await geladen(Self.sommerfest, vorher)
            wirkt(Self.rpc(art), Self.dabei(stand, mit: mit), antwort: .json("\"\(stand)\""))
            let gesagt = angesagt.count
            z.sende(Vorgang(), Anmeldung(art, begleitpersonen: mit), s)
            let da = await warte(hoechstens: 20) { !z.karte }
            XCTAssertTrue(da, satz)
            XCTAssertEqual(z.meldung, .erfolg(satz))
            XCTAssertEqual(Array(angesagt.dropFirst(gesagt)), [satz])
        }
        XCTAssertEqual(haptik, [.warning, .warning, .success, .success])
    }

    /// Ohne verlorene Antwort davor bleibt ein Nein ein Nein, auch wenn dasselbe inzwischen dasteht. Hat die Veranstaltung
    /// gerade begonnen, bleibt „Abmelden“ mit seinem Grund trotzdem, bis neu geladen ist.
    func testNeinBleibtEinNein() async {
        for (art, vorher, danach) in [
            (.neu, [:], Self.dabei()), (.aendern, Self.dabei(mit: 1), Self.dabei()), (.ab, Self.dabei(), Self.dabei("abgemeldet")),
        ] as [(Anmeldung.Art, [String: Any], [String: Any])] {
            let z = await geladen(Self.sommerfest, vorher)
            let v = art == .ab ? z.abmelden : Vorgang()
            wirkt(Self.rpc(art), danach, antwort: .fehler("22023", "Das geht nicht mehr."))
            z.sende(v, Anmeldung(art), s, jetzt: .distantPast)
            await fertig(z, v)
            XCTAssertEqual(z.jetzt == .distantPast, art == .ab)
            XCTAssertEqual(v.fehler?.text, "Das geht nicht mehr.")
            XCTAssertFalse(v.wiederholen)
            XCTAssertTrue(z.karte)
            XCTAssertEqual(stand(z), vorher["mein_stand"] as? String)
        }
        XCTAssertEqual(haptik, [.error, .error, .error])
    }

    // MARK: - Keine Antwort

    /// Was alles keine Antwort ist, prueft DatenschichtTests.
    private static let ohneAntwort: [(Anmeldung.Art, Attrappe.Antwort)] = [(.neu, gekappt), (.aendern, html), (.ab, gekappt)]

    func testOhneAntwortSiehtNach() async {
        for (art, antwort) in Self.ohneAntwort {
            let fall = "\(art)"
            let z = await geladen(Self.dienst, art == .neu ? [:] : Self.dabei("angemeldet", mit: 0, "ab 10"), blatt: art != .ab)
            wirkt(Self.rpc(art), art == .ab ? Self.dabei("abgemeldet") : Self.dabei(), antwort: antwort)
            let geladen = a.aufrufe(Self.liste).count
            await sende(z, art == .ab ? z.abmelden : Vorgang(), Anmeldung(art))
            XCTAssertFalse(z.karte, fall)
            XCTAssertNil(z.meldung, fall)
            XCTAssertEqual(stand(z), art == .ab ? "abgemeldet" : "angemeldet", fall)
            XCTAssertEqual(a.aufrufe(Self.liste).count, geladen + 1, fall)
        }
        XCTAssertEqual(Set(haptik), [.success])
    }

    /// Steht dort nichts davon, ist nichts bestaetigt. Abmelden laedt nicht zum Wiederholen ein.
    func testOhneAntwortBleibtOffen() async {
        for (art, antwort) in Self.ohneAntwort {
            let fall = "\(art)"
            let z = await geladen(Self.dienst, art == .neu ? [:] : Self.dabei("angemeldet", mit: 0, "ab 10"))
            let v = art == .ab ? z.abmelden : Vorgang()
            a.setze(Self.rpc(art), antwort)
            await sende(z, v, Anmeldung(art))
            XCTAssertEqual(v.fehler?.text, [.neu: Self.anmeldenOffen, .aendern: Self.aendernOffen, .ab: Self.abmeldenOffen][art], fall)
            XCTAssertEqual(v.wiederholen, art != .ab, fall)
            XCTAssertTrue(z.karte, fall)
            XCTAssertFalse(v.knopfZu, fall)
            XCTAssertEqual(stand(z), art == .neu ? nil : "angemeldet", fall)
        }
        XCTAssertEqual(Set(haptik), [.error])
    }

    /// Erst steht nichts da. Der zweite Tipp trifft auf das eigene vom ersten.
    func testZweiterVersuchFindetDenErsten() async {
        for (art, danach, nein) in [
            (.neu, Self.dabei(), Self.schonAngemeldet), (.ab, Self.dabei("abgemeldet"), .fehler("P0002", "Du bist nicht angemeldet.", status: 500)),
        ] as [(Anmeldung.Art, [String: Any], Attrappe.Antwort)] {
            let z = await geladen(Self.sommerfest, art == .neu ? [:] : Self.dabei(), blatt: art == .neu)
            let v = art == .ab ? z.abmelden : Vorgang()
            a.setze(Self.rpc(art), Self.gekappt)
            await sende(z, v, Anmeldung(art))
            XCTAssertNotNil(v.fehler)
            wirkt(Self.rpc(art), danach, antwort: nein)
            await sende(z, v, Anmeldung(art))
            XCTAssertNil(v.fehler)
            XCTAssertFalse(z.karte)
            XCTAssertEqual(stand(z), danach["mein_stand"] as? String)
        }
        XCTAssertEqual(haptik, [.error, .success, .error, .success])
    }

    /// Wer danach zum alten Stand zurueckgeht, kann ihn speichern: Vielleicht gilt inzwischen der verlorene Versuch.
    /// Dass der alte Stand dasteht, beweist dabei nichts.
    func testAlterStandBeweistNichts() async {
        let z = await geladen(Self.sommerfest, Self.dabei())
        let v = Vorgang()
        XCTAssertFalse(z.ungewiss)
        a.setze("anmeldung_aendern", Self.gekappt)
        await sende(z, v, Anmeldung(.aendern, begleitpersonen: 1))
        XCTAssertTrue(z.ungewiss)
        await sende(z, v, Anmeldung(.aendern))
        XCTAssertEqual(v.fehler?.text, Self.aendernOffen)
        XCTAssertTrue(z.karte)
        XCTAssertEqual(haptik, [.error, .error])
    }

    /// Beim Nachsehen ist man abgemeldet, etwa im Web, oder alles ist abgesagt: Derselbe Knopf meldete sonst neu an, vielleicht
    /// mit Gebuehr. Das gilt ohne Antwort und nach einem Nein.
    func testAendernMeldetNieNeuAn() async {
        let nein = Attrappe.Antwort.fehler("P0002", "Du bist nicht angemeldet.", status: 500)
        for (danach, vorher, antwort, satz) in [
            (Self.dabei("abgemeldet", mit: 1), nil, Self.gekappt, "Nicht gespeichert: Du bist inzwischen abgemeldet."),
            (Self.dabei("abgemeldet", mit: 1), Self.gekappt, nein, "Nicht gespeichert: Du bist inzwischen abgemeldet."),
            (Self.dabei(mit: 1).merging(["stand": "abgesagt"]) { $1 }, nil, Self.gekappt, "Nicht gespeichert: Die Veranstaltung ist abgesagt."),
        ] as [([String: Any], Attrappe.Antwort?, Attrappe.Antwort, String)] {
            let z = await geladen(Self.sommerfest, Self.dabei(mit: 1))
            let (v, was) = (Vorgang(), Anmeldung(.aendern, begleitpersonen: 1, bemerkung: "ohne Nüsse"))
            if let vorher {
                a.setze("anmeldung_aendern", vorher)
                await sende(z, v, was)
                XCTAssertTrue(v.wiederholen)
            }
            wirkt("anmeldung_aendern", danach, antwort: antwort)
            let gespuert = haptik.count
            await sende(z, v, was)
            XCTAssertNil(v.fehler, satz)
            XCTAssertFalse(z.karte, satz)
            XCTAssertEqual(z.meldung, .fehler(satz))
            XCTAssertEqual(angesagt.last, satz)
            XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.error], satz)
            // Auch nicht, waehrend das Blatt noch zugeht.
            z.sende(v, Anmeldung(.neu, begleitpersonen: 1), s)
            XCTAssertFalse(v.laeuft, satz)
        }
        XCTAssertEqual(a.aufrufe("veranstaltung_anmelden").count, 0)
    }

    /// Mit anderer Auswahl noch einmal: Die erste gilt schon, von da an geht es um eine Aenderung.
    func testAndereAuswahlAendertDieErste() async throws {
        let z = await geladen()
        let v = Vorgang()
        a.setze("veranstaltung_anmelden", Self.gekappt)
        await sende(z, v, Anmeldung(.neu))
        wirkt("veranstaltung_anmelden", Self.dabei(), antwort: Self.schonAngemeldet)
        await sende(z, v, Anmeldung(.neu, begleitpersonen: 1))
        XCTAssertEqual(v.fehler?.text, "Du bist schon angemeldet.")
        XCTAssertTrue(z.karte)
        XCTAssertEqual(Anmeldung(aus: try XCTUnwrap(z.gezeigt).event), Anmeldung(.aendern))
    }

    /// Blatt zu, neu geladen, und jetzt steht es da: Das sagt die Seite einmal.
    func testSpaeterAngekommen() async {
        let z = await geladen()
        a.setze("veranstaltung_anmelden", Self.gekappt)
        await sende(z, Vorgang(), Anmeldung(.neu))
        a.setze(Self.liste, json: steht(Self.dabei()))
        z.karte = false
        z.karteZu(s)
        let da = await warte(hoechstens: 20) { z.meldung == .erfolg("Du bist angemeldet.") }
        XCTAssertTrue(da)
        XCTAssertFalse(z.ungewiss)
        XCTAssertEqual(angesagt, [Self.anmeldenOffen, "Du bist angemeldet."])
    }

    /// Beim Abmelden zeigt sich das schon, waehrend der Knopf noch rot ist: Ueber „Anmelden“ steht dann kein Grund mehr.
    func testAbmeldenGleichDanachAngekommen() async {
        let z = await geladen(Self.sommerfest, Self.dabei(), blatt: false)
        a.setze("veranstaltung_abmelden", Self.gekappt)
        z.sende(z.abmelden, Anmeldung(.ab), s)
        let rot = await warte(hoechstens: 20) { z.abmelden.phase == .gescheitert }
        XCTAssertTrue(rot)
        a.setze(Self.liste, json: steht(Self.dabei("abgemeldet")))
        await z.laden(s, nachladen: true)
        await fertig(z, z.abmelden)
        XCTAssertNil(z.abmelden.fehler)
        XCTAssertEqual(z.meldung, .erfolg("Du bist abgemeldet."))
    }

    /// Wer beim Nachsehen selbst neu laedt, ueberholt es. Dann entscheidet, was die Seite schon weiss.
    func testNeuGeladenWaehrendDesNachsehens() async {
        let z = await geladen(Self.sommerfest, Self.dabei(), blatt: false)
        let (gruppe, alt) = (DispatchGroup(), steht(Self.dabei()))
        gruppe.enter()
        a.setze("veranstaltung_abmelden") { [a] _ in
            a.setze(Self.liste, .sobald(gruppe, alt))
            return Self.gekappt
        }
        let bisher = a.aufrufe(Self.liste).count
        z.sende(z.abmelden, Anmeldung(.ab), s)
        let siehtNach = await warte(hoechstens: 20) { self.a.aufrufe(Self.liste).count > bisher }
        XCTAssertTrue(siehtNach)
        a.setze(Self.liste, json: steht(Self.dabei("abgemeldet")))
        await z.laden(s, nachladen: true)
        gruppe.leave()
        await fertig(z, z.abmelden)
        XCTAssertNil(z.abmelden.fehler)
        XCTAssertEqual(stand(z), "abgemeldet")
        XCTAssertEqual(haptik, [.success])
    }

    /// Haengt das Nachsehen, wartet der Knopf nicht ewig.
    func testNachsehenHatEineFrist() async {
        a.setze(Self.liste, json: steht(Self.dabei()))
        let z = VeranstaltungZustand(id: id, frist: .milliseconds(50))
        await z.laden(s)
        a.setze("veranstaltung_abmelden", Self.gekappt)
        let gruppe = warteschlange(Self.liste)
        await sende(z, z.abmelden, Anmeldung(.ab))
        XCTAssertEqual(z.abmelden.fehler?.text, Self.abmeldenOffen)
        gruppe.leave()
    }

    // MARK: - Drumherum

    /// Zweimal getippt geht es einmal hinaus. Wer das Blatt solange schliesst, liest das Ergebnis auf der Seite, und bis
    /// dahin ist die Leiste zu.
    func testSchliessenWaehrendGesendetWird() async {
        for (antwort, ergebnis) in [
            (Self.angemeldet, .erfolg("Du bist angemeldet.")), (.fehler("22023", "Zu spät."), .fehler("Zu spät.")),
        ] as [(Attrappe.Antwort, Ergebnis)] {
            let z = await geladen()
            let (v, bisher) = (Vorgang(), a.aufrufe("veranstaltung_anmelden").count)
            let gruppe = warteschlange("veranstaltung_anmelden", antwort)
            z.sende(v, Anmeldung(.neu), s)
            z.sende(v, Anmeldung(.neu), s)
            z.karte = false
            v.vergiss()
            z.sende(z.abmelden, Anmeldung(.ab), s)
            XCTAssertTrue(z.gesperrt)
            if ergebnis.ok { a.setze(Self.liste, json: steht(Self.dabei())) }
            gruppe.leave()
            let da = await warte(hoechstens: 20) { z.meldung == ergebnis && !z.gesperrt }
            XCTAssertTrue(da, ergebnis.meldung)
            XCTAssertEqual(a.aufrufe("veranstaltung_anmelden").count, bisher + 1)
        }
        XCTAssertEqual(a.aufrufe("veranstaltung_abmelden").count, 0)
        XCTAssertEqual(haptik, [.success, .error])
        XCTAssertEqual(angesagt, ["Du bist angemeldet.", "Zu spät."])
    }

    /// Der eigene Platz ist frei geworden: Von „Ausgebucht“ und der Warteliste weiss die Seite nichts mehr.
    func testOhneNeuladenKeineAltenZahlen() async throws {
        let z = await geladen(Self.sommerfest, Self.dabei().merging(["personen": 10, "meine_gebuehr_cent": 1250]) { $1 }, blatt: false)
        a.setze("veranstaltung_abmelden") { [a] _ in
            a.setze(Self.liste, .netzfehler(.notConnectedToInternet))
            return .leer
        }
        await sende(z, z.abmelden, Anmeldung(.ab))
        XCTAssertEqual(z.fehler, DbFehler.verbindungsfehlerText)
        let e = try XCTUnwrap(z.gezeigt?.event)
        XCTAssertEqual(e.meinStand, "abgemeldet")
        XCTAssertNil(e.personen)
        XCTAssertNil(e.meineGebuehrCent)
        XCTAssertFalse(Veranstaltungen.eventNurWarteliste(e, begleitpersonen: 0))
        a.setze("veranstaltung_anmelden", Self.angemeldet)
        z.karte = true
        await sende(z, Vorgang(), Anmeldung(.neu, begleitpersonen: 1))
        XCTAssertEqual(z.gezeigt?.event.meineGebuehrCent, 2500)
        XCTAssertNil(z.gezeigt?.event.personen)
    }

    /// Zurueck in der App nachgerueckt: Die Karte zeigt es schon, vorgelesen wird es einmal.
    func testNachgerueckt() async {
        let z = await geladen(Self.sommerfest, Self.dabei("wartend"), blatt: false)
        a.setze(Self.liste, json: steht(Self.dabei()))
        z.wiederDa(s)
        let da = await warte(hoechstens: 20) { self.stand(z) == "angemeldet" }
        XCTAssertTrue(da)
        XCTAssertNil(z.meldung)
        XCTAssertEqual(angesagt, ["Du bist angemeldet."])
        XCTAssertEqual(haptik, [])
    }

    /// Waehrend des Hakens steht schon die Zusage da: Gesagt wird, was jetzt gilt, auch wenn ihn niemand mehr sieht.
    func testNachgeruecktWaehrendDesHakens() async {
        for gesehen in [true, false] {
            let z = await geladen(Self.sommerfest, Self.dabei("wartend", mit: 1))
            let v = Vorgang()
            wirkt("anmeldung_aendern", Self.dabei(), antwort: Self.wartend)
            z.sende(v, Anmeldung(.aendern), s)
            let da = await warte(hoechstens: 20) { z.nachgerueckt }
            XCTAssertTrue(da)
            XCTAssertTrue(z.gesperrt)
            if !gesehen { v.vergiss() }
            await fertig(z, v)
            XCTAssertEqual(angesagt.last, "Geändert – du bist jetzt angemeldet.")
            XCTAssertEqual(z.meldung, gesehen ? nil : .erfolg("Geändert – du bist jetzt angemeldet."))
        }
    }

    /// Von selbst neu geladen raeumt nichts weg, was vielleicht noch niemand gelesen hat: weder den Grund am Knopf noch den
    /// aus einem Blatt, das schon zu war.
    func testGrundBleibtBisManSelbstNeuLaedt() async {
        let z = await geladen(Self.sommerfest, Self.dabei("wartend"), blatt: false)
        a.setze("veranstaltung_abmelden", .fehler("22023", "Das geht nicht mehr."))
        await sende(z, z.abmelden, Anmeldung(.ab))
        a.setze("anmeldung_aendern", .fehler("22023", "Zu spät."))
        let v = Vorgang()
        z.karte = true
        z.sende(v, Anmeldung(.aendern, begleitpersonen: 1), s)
        z.karte = false
        v.vergiss()
        let da = await warte(hoechstens: 20) { z.meldung == .fehler("Zu spät.") }
        XCTAssertTrue(da)
        a.setze(Self.liste, json: steht(Self.dabei("wartend").merging(["warteliste": 7]) { $1 }))
        z.wiederDa(s)
        let neu = await warte(hoechstens: 20) { z.gezeigt?.event.warteliste == 7 }
        XCTAssertTrue(neu)
        XCTAssertEqual(z.abmelden.fehler?.text, "Das geht nicht mehr.")
        XCTAssertEqual(z.meldung, .fehler("Zu spät."))
        await z.laden(s, nachladen: true)
        XCTAssertNil(z.abmelden.fehler)
        XCTAssertNil(z.meldung)
    }

    /// Die Antwort kommt erst nach dem Abmelden vom Konto oder auf einer anderen Seite: Neu geladen wuerde sonst mit dem
    /// naechsten Zugang, und „Du bist abgemeldet.“ klaenge nach der falschen Veranstaltung.
    func testAndersWoSagtNiemandEtwas() async {
        for (art, konto) in [(Anmeldung.Art.neu, true), (.ab, true), (.neu, false), (.ab, false)] {
            let fall = "\(art) \(konto)"
            s = a.sitzung()
            s.starten()
            let drin = await warte(hoechstens: 20) { self.s.ziel == .tabs }
            XCTAssertTrue(drin, fall)
            var z: VeranstaltungZustand? = await geladen(Self.sommerfest, art == .neu ? [:] : Self.dabei(), blatt: art == .neu)
            weak var offen = z
            let bisher = a.aufrufe(Self.rpc(art)).count
            let gruppe = warteschlange(Self.rpc(art), art == .ab ? .leer : Self.angemeldet)
            z?.sende(art == .ab ? z!.abmelden : Vorgang(), Anmeldung(art), s)
            let hinaus = await warte(hoechstens: 20) { self.a.aufrufe(Self.rpc(art)).count > bisher }
            XCTAssertTrue(hinaus, fall)
            // Mit der Seite verwirft die `VorgangSeite` den Vorgang.
            if konto { await s.abmelden(uebergang: false) } else { z?.abmelden.vergiss() }
            z = nil
            let geladen = a.aufrufe(Self.liste).count
            gruppe.leave()
            // Bis die Antwort verarbeitet ist, haelt sie den Zustand fest.
            let zuEnde = await warte(hoechstens: 20) { offen == nil }
            XCTAssertTrue(zuEnde, fall)
            XCTAssertEqual(a.aufrufe(Self.liste).count, geladen, fall)
        }
        XCTAssertEqual(angesagt, [])
        XCTAssertEqual(haptik, [])
    }

    // MARK: - Auf der Seite

    private static let zuZweit = "Verbindlich anmelden · 25,00 €"

    private func seite() async {
        a.setze(Self.liste, json: steht())
        buehne.fenster.traitOverrides.preferredContentSizeCategory = .large
        buehne.zeige(NavigationStack { VeranstaltungBildschirm(id: id) }.environment(s))
        await erreicht("Leiste") { self.frei("Anmelden") }
    }

    private func blatt(line: UInt = #line) async {
        XCTAssertTrue(buehne.tippe("Anmelden"), line: line)
        await erreicht("Blatt offen", line: line) {
            self.buehne.fenster.rootViewController?.presentedViewController?.isBeingPresented == false && self.buehne.enthaelt("Wer kommt")
        }
    }

    /// Die Antwort ist da, und dahinter ist neu geladen. Zu sehen ist davon noch nichts.
    private func neuGeladen(nach bisher: Int, line: UInt = #line) async {
        await erreicht("neu geladen", line: line) { self.a.aufrufe(Self.liste).count > bisher }
        await buehne.atme()
    }

    /// Bis zum Ende des Hakens bleibt alles, wie es beim Absenden war, auch wenn dahinter schon neu geladen ist.
    func testAnUndAbmelden() async {
        await seite()
        await blatt()
        XCTAssertTrue(buehne.tippe("Eine Begleitperson mehr"))
        wirkt("veranstaltung_anmelden", Self.dabei(mit: 1), antwort: Self.angemeldet)
        var bisher = a.aufrufe(Self.liste).count
        await sende(Self.zuZweit, "veranstaltung_anmelden")
        await uhr.ablauf(340)
        await neuGeladen(nach: bisher)
        XCTAssertTrue(buehne.enthaelt(Self.zuZweit), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Anmeldung ändern"), "\(buehne.texte())")
        await uhr.ablauf(240)
        await blattZu()
        await erreicht("Anmeldung ändern") { self.frei("Anmeldung ändern") }
        XCTAssertTrue(buehne.enthaelt("Du + 1 Begleitperson"), "\(buehne.texte())")

        // Begleitpersonen und Bemerkung bleiben nach dem Abmelden in der Datenbank stehen, fuer die naechste gelten sie nicht.
        wirkt("veranstaltung_abmelden", Self.dabei("abgemeldet", mit: 3, "ohne Nüsse"), antwort: .leer)
        let e = try! JSONDecoder().decode([MitgliedEvent].self, from: Data(steht(Self.dabei()).utf8)).first { $0.id == id }!
        bisher = a.aufrufe(Self.liste).count
        await sende("Abmelden", "veranstaltung_abmelden", dialog: Veranstaltungen.eventAbmeldenKnopf(e, now: Date()))
        await uhr.ablauf(340)
        await neuGeladen(nach: bisher)
        XCTAssertFalse(buehne.texte().contains("Anmelden"), "\(buehne.texte())")
        await uhr.ablauf(240)
        await erreicht("Anmelden") { self.frei("Anmelden") }
        await blatt()
        XCTAssertTrue(frei("Verbindlich anmelden · 12,50 €"), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("ohne Nüsse"), "\(buehne.texte())")
        XCTAssertEqual(a.letzte("veranstaltung_anmelden")?["p_begleitpersonen"] as? Int, 1)
        XCTAssertNil(a.letzte("veranstaltung_anmelden")?["p_bemerkung"])
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// Der Grund steht am Knopf. Zeigt sich im wieder offenen Blatt, dass die Anmeldung ankam, aendert es von da an sie:
    /// Eigene Eingaben bleiben, auch die null von davor, und was man nicht angefasst hat, zeigt, was jetzt gilt. ✕ geht auch
    /// waehrend des Sendens.
    func testOhneAntwortImBlatt() async {
        await seite()
        await blatt()
        XCTAssertTrue(buehne.tippe("Eine Begleitperson mehr"))
        let getippt = await buehne.tippeText("ohne Nüsse", feld: "Bemerkung (freiwillig)")
        XCTAssertTrue(getippt)
        a.setze("veranstaltung_anmelden", Self.gekappt)
        await sende(Self.zuZweit, "veranstaltung_anmelden")
        await bisZumGrund()
        await sieht(Self.anmeldenOffen)
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }

        let gruppe = warteschlange(Self.liste, .json(steht(Self.dabei(mit: 1, "ohne Nüsse"))))
        let bisher = a.aufrufe(Self.liste).count
        XCTAssertTrue(buehne.tippe("Schließen"))
        await erreicht("Rückfrage") { self.buehne.tippeImDialog("Verwerfen") }
        await blattZu()
        await neuGeladen(nach: bisher)
        await blatt()
        XCTAssertFalse(buehne.enthaelt("ohne Nüsse"), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Eine Begleitperson mehr"))
        await erreicht(Self.zuZweit) { self.frei(Self.zuZweit) }
        XCTAssertTrue(buehne.tippe("Eine Begleitperson weniger"))
        gruppe.leave()
        await erreicht("Änderung speichern") { self.frei("Änderung speichern") }

        let antwort = warteschlange("anmeldung_aendern", .fehler("22023", "Zu spät."))
        await sende("Änderung speichern", "anmeldung_aendern")
        XCTAssertEqual(a.letzte("anmeldung_aendern")?["p_begleitpersonen"] as? Int, 0)
        XCTAssertEqual(a.letzte("anmeldung_aendern")?["p_bemerkung"] as? String, "ohne Nüsse")
        XCTAssertTrue(buehne.tippe("Schließen"))
        await blattZu()
        XCTAssertFalse(frei("Abmelden"), "\(buehne.texte())")
        antwort.leave()
        await sieht("Zu spät.")
        await erreicht("Abmelden") { self.frei("Abmelden") }
    }

    /// Im selben Tab zur naechsten Veranstaltung, etwa aus einer Mitteilung: Von der ersten bleibt nichts stehen.
    func testAndereVeranstaltung() async {
        a.setze(Self.liste, json: steht())
        let verein = VereinZustand()
        verein.oeffne(.veranstaltung(Self.sommerfest))
        buehne.zeige(VereinBildschirm().environment(verein).environment(s))
        await erreicht("Leiste") { self.frei("Anmelden") }
        verein.oeffne(.veranstaltung("e0000000-0000-4000-8000-000000000003"))
        await sieht("Weihnachtsfeier")
        XCTAssertFalse(buehne.enthaelt("Sommerfest"), "\(buehne.texte())")
    }
}
