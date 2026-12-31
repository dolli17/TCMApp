import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Gelungen, und danach schliesst sich die Seite (docs/design/bewegung.md, Abschnitt 3): Passwort, Konto und Rueckmeldung.
final class HakenTests: BildschirmTestfall {
    private lazy var uhr = stelleUhr()
    private let zustand = KontoZustand()
    private var gezeigt: [Bool] = []

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        _ = uhr
    }

    /// Kreis und Haken ganz ablaufen lassen.
    private func bisZumWechsel() async {
        await uhr.ablauf(340)
        await uhr.ablauf(240)
        await buehne.ruhe(0.8)
    }

    /// Der rote Kreis, danach steht der Grund da und ist gelesen.
    private func bisZumGrund() async {
        await uhr.ablauf(220)
        await uhr.vor(320)
        await uhr.vor(400)
        await buehne.ruhe(0.6)
    }

    private func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    /// Tippt und wartet, bis die Anfrage draussen ist.
    private func sende(_ knopf: String, _ rpc: String, _ a: Attrappe) async {
        let da = await buehne.warte { self.frei(knopf) }
        XCTAssertTrue(da, "\(knopf): \(buehne.texte())")
        let bisher = a.aufrufe(rpc).count
        XCTAssertTrue(buehne.tippe(knopf))
        let gesendet = await buehne.warte { a.aufrufe(rpc).count > bisher }
        XCTAssertTrue(gesendet, rpc)
        await buehne.ruhe(0.3)
    }

    // MARK: Konto als Seite

    /// "Meine Daten" im echten Konto. Die Datenbank merkt sich das Telefon.
    private func meineDaten(_ a: Attrappe, tabs: TabWahl? = nil, notfall: Any = "0711 1") async {
        // Im Beispiel fehlt zum Notfallkontakt die Nummer; damit liesse sich nichts speichern.
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["notfall_telefon"] = notfall })
        a.setze("person_aendern") { [unowned a] anfrage in
            let neu = (anfrage.werte["p_aenderung"] as? [String: Any])?["telefon"] as? String
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { ($0["telefon"], $0["vorname"], $0["notfall_telefon"]) = (neu, "Nora", "0711 1") })
            return .leer
        }
        let konto = KontoBildschirm().environment(zustand).environment(a.sitzung())
        if let tabs { buehne.zeige(ZweiTabs(wahl: tabs, konto: konto)) } else { buehne.zeige(konto) }
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.daten)]
        await buehne.erwarte(["Speichern"])
        await buehne.ruhe(0.6)
        let da = await buehne.tippeText("0711 123", feld: "Telefon")
        XCTAssertTrue(da)
    }

    func testSpeichernSchliesstNachDemHaken() async {
        let a = Attrappe()
        await meineDaten(a)
        let geladen = a.aufrufe("mein_profil").count
        await sende("Speichern", "person_aendern", a)
        await uhr.bis(340)
        XCTAssertEqual(a.aufrufe("mein_profil").count, geladen + 1, "Laedt sofort neu.")
        XCTAssertEqual(zustand.pfad, [.blatt(.daten)])
        XCTAssertTrue(buehne.enthaelt("Noah Brandt"), "Das Formular behaelt seinen Inhalt: \(buehne.texte())")
        XCTAssertFalse(frei("Speichern"))
        haengeAn(buehne.bild(), name: "haken-daten-kreis")

        await uhr.ablauf(340)
        buehne.tippe("Speichern")
        await tippeVergeblich()
        haengeAn(buehne.bild(), name: "haken-daten")
        XCTAssertEqual(zustand.pfad, [.blatt(.daten)])

        await uhr.ablauf(240)
        await buehne.atme(0.8)
        XCTAssertEqual(zustand.pfad, [])
        XCTAssertTrue(buehne.enthaelt("Nora Brandt"))
        XCTAssertFalse(buehne.enthaelt("Gespeichert."), "Das hat schon der Haken gesagt.")
        XCTAssertEqual(a.aufrufe("person_aendern").count, 1)
        XCTAssertEqual(angesagt, ["Gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Eingaben sind gesperrt, aber die Tastatur bleibt offen: Sonst fuehre der Knopf nach unten.
    private func tippeVergeblich() async {
        XCTAssertNotNil(buehne.aktivesFeld)
        buehne.aktivesFeld?.insertText("9")
        await buehne.atme(0.4)
        let werte = buehne.knoten().map(\.wert)
        XCTAssertTrue(werte.contains("0711 123"), "\(werte)")
    }

    /// Was nach dem Absenden dazukaeme, waere nicht gespeichert und mit der Seite weg.
    func testEingabenSindAbDemAbsendenGesperrt() async {
        let a = Attrappe()
        await meineDaten(a)
        a.setze("person_aendern", .spaeter("", status: 204, nach: 2))
        await sende("Speichern", "person_aendern", a)
        await tippeVergeblich()
        await buehne.atme(2)
        XCTAssertEqual(haptik, [])
        await bisZumWechsel()
        XCTAssertEqual(zustand.pfad, [])
    }

    /// Ein anderer Tab liegt davor, die Seite bleibt. Kaeme ihr Knopf frei, ginge dasselbe zweimal hinaus.
    func testTabWechselVorDerAntwort() async {
        for klappt in [true, false] {
            let (a, tabs) = (Attrappe(), TabWahl())
            await meineDaten(a, tabs: tabs)
            a.setze("person_aendern", klappt ? .spaeter("", status: 204, nach: 5) : .spaeter(#"{"code":"P0001","message":"Das geht nicht."}"#, status: 400, nach: 5))
            XCTAssertTrue(buehne.tippe("Speichern"))
            await tabs.zu(1, buehne)
            await tabs.zu(0, buehne)
            await buehne.atme(1)
            XCTAssertTrue(buehne.enthaelt("Speichern"))
            XCTAssertFalse(frei("Speichern"), "Die Anfrage laeuft noch.")
            await tabs.zu(1, buehne)
            await buehne.warte(hoechstens: 10) { self.haptik.count == (klappt ? 1 : 2) }
            await uhr.vor(220)
            await tabs.zu(0, buehne)
            XCTAssertEqual(zustand.pfad, klappt ? [] : [.blatt(.daten)])
            XCTAssertTrue(buehne.enthaelt(klappt ? "Gespeichert." : "Das geht nicht."), "\(buehne.texte())")
            XCTAssertEqual(a.aufrufe("person_aendern").count, 1)
            zustand.pfad = []
        }
        XCTAssertEqual(angesagt, ["Gespeichert.", "Das geht nicht."])
        XCTAssertEqual(haptik, [.success, .error])
    }

    /// Die Absage kommt, waehrend der Tab noch ueberblendet: Auch dann bleibt die Seite offen, und der Grund steht beim Wiederkommen da.
    func testAbsageWaehrendDerTabWechselt() async throws {
        let (vorgang, tabs, nein) = (Vorgang(), TabWahl(), Fehlschlag(text: "Das geht nicht."))
        let lauf = try XCTUnwrap(vorgang.starte())
        buehne.zeige(ZweiTabs(wahl: tabs, konto: VorgangSeite(
            vorgang: vorgang, fuss: GrossKnopf(titel: "Speichern", vorgang: vorgang) {}
        ) { Text("Seite") }.beimSeitenwechsel { [unowned self] geht, _ in
            if geht, gezeigt.isEmpty { Task { self.gezeigt.append(vorgang.gescheitert(lauf, nein, dahinter: true)) } }
        }))
        await buehne.ruhe(0.5)
        await tabs.zu(1, buehne)
        await buehne.atme(1)
        XCTAssertEqual(gezeigt, [true])
        XCTAssertEqual(angesagt, [])
        await tabs.zu(0, buehne)
        await buehne.atme(1)
        XCTAssertTrue(buehne.enthaelt(nein.text), "\(buehne.texte())")
        XCTAssertEqual(angesagt, [nein.text])
        XCTAssertEqual(haptik, [.error])
    }

    /// Den Haken sieht im anderen Tab niemand: Die Seite schliesst sofort und sagt es selbst.
    func testTabWechselWaehrendDesHakens() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        await meineDaten(a, tabs: tabs)
        await sende("Speichern", "person_aendern", a)
        await uhr.bis(340)
        await tabs.zu(1, buehne)
        XCTAssertEqual(zustand.pfad, [])
        await tabs.zu(0, buehne)
        await buehne.atme(1)
        XCTAssertTrue(buehne.enthaelt("Gespeichert."), "\(buehne.texte())")
        XCTAssertEqual(angesagt, ["Gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Zurueck nach dem Erfolg: sofort und ohne Rueckfrage. Der geplante Wechsel schliesst danach auch dieselbe, neu geoeffnete Seite nicht.
    /// Im Kreis fehlt der Haken noch, also sagt es die Seite dahinter. Danach wiederholt sie ihn nicht.
    func testZurueckWaehrendDesHakens() async {
        for imKreis in [true, false] {
            let a = Attrappe()
            await meineDaten(a)
            await sende("Speichern", "person_aendern", a)
            await uhr.bis(340)
            if !imKreis { await uhr.vor(340) }
            XCTAssertTrue(buehne.tippe("Zurück"))
            await buehne.atme(0.8)
            XCTAssertFalse(buehne.enthaelt("Änderungen verwerfen?"))
            XCTAssertEqual(zustand.pfad, [])
            XCTAssertEqual(buehne.enthaelt("Gespeichert."), imKreis, "\(buehne.texte())")

            zustand.pfad = [.blatt(.daten)]
            await buehne.erwarte(["Speichern"])
            await buehne.ruhe(0.6)
            await uhr.vor(580)
            XCTAssertEqual(zustand.pfad, [.blatt(.daten)])
            XCTAssertTrue(frei("Speichern"))
            zustand.pfad = []
        }
        XCTAssertEqual(angesagt, ["Gespeichert.", "Gespeichert."])
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// Schon vor der Antwort gegangen und dieselbe Seite wieder geoeffnet: Sie bleibt offen, das Ergebnis steht in der Leiste.
    func testAntwortNachDemZurueck() async {
        for klappt in [true, false] {
            let a = Attrappe()
            await meineDaten(a)
            a.setze("person_aendern", klappt ? .spaeter("", status: 204, nach: 2) : .spaeter(#"{"code":"P0001","message":"Das geht nicht."}"#, status: 400, nach: 2))
            XCTAssertTrue(buehne.tippe("Speichern"))
            zustand.pfad = []
            await buehne.ruhe(0.7)
            zustand.pfad = [.blatt(.daten)]
            await buehne.erwarte(["Speichern"])
            let da = await buehne.warte { self.buehne.enthaelt(klappt ? "Gespeichert." : "Das geht nicht.") }
            XCTAssertTrue(da, "\(buehne.texte())")
            await uhr.vor(580)
            XCTAssertEqual(zustand.pfad, [.blatt(.daten)])
            XCTAssertTrue(frei("Speichern"))
            zustand.pfad = []
        }
        XCTAssertEqual(angesagt, ["Gespeichert.", "Das geht nicht."])
        XCTAssertEqual(haptik, [.success, .error])
    }

    /// Schlechtes Netz: Weder Speichern noch Nachladen kommen durch. Auch eine Absage danach laesst das Formular stehen.
    func testAbsageNachFehlenderAntwort() async {
        let a = Attrappe()
        await meineDaten(a)
        a.setze("person_aendern", .netzfehler(.timedOut))
        a.setze("mein_profil", .netzfehler(.timedOut))
        await sende("Speichern", "person_aendern", a)
        await bisZumGrund()
        a.setze("person_aendern", .fehler("P0001", "Das geht nicht."))
        await sende("Erneut versuchen", "person_aendern", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt("Das geht nicht."), "\(buehne.texte())")
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("0711 123"), "Die Eingabe ist noch da.")
    }

    /// Ob es ankam, ist offen: Was ohne Antwort hinausging, geht ab dann immer mit, auch zurueckgestellt und auch nach
    /// einer Absage. Sonst zeigte der Knopf den Haken, und in der Datenbank stuende noch das Verworfene.
    func testZurueckgestelltNachFehlenderAntwort() async {
        for mitName in [false, true] {
            let a = Attrappe()
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
                ($0["notfall_name"], $0["notfall_telefon"], $0["notfall_beziehung"]) = ("Jan", "0711 1", "Bruder")
            })
            zustand.pfad = []
            buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
            await buehne.erwarte(["Noah Brandt"])
            zustand.pfad = [.blatt(.notfall)]
            await buehne.erwarte(["Verhältnis"])
            await buehne.ruhe(0.6)
            a.setze("person_aendern", .netzfehler(.timedOut))
            await buehne.tippeText("x", feld: "Verhältnis")
            await sende("Speichern", "person_aendern", a)
            await bisZumGrund()
            buehne.aktivesFeld?.deleteBackward()
            await buehne.ruhe()
            if mitName {
                await buehne.tippeText("a", feld: "Name")
                await buehne.ruhe()
                a.setze("person_aendern", .fehler("P0001", "Das geht nicht."))
                await sende("Speichern", "person_aendern", a)
                await bisZumGrund()
            } else {
                XCTAssertTrue(buehne.tippe("Zurück"))
                await buehne.ruhe(0.6)
                XCTAssertTrue(buehne.tippeImDialog("Weiter bearbeiten"), "Die Korrektur ist noch nicht gespeichert.")
                await buehne.ruhe(0.6)
            }
            a.setze("person_aendern", .leer)
            await sende("Speichern", "person_aendern", a)
            await bisZumWechsel()
            XCTAssertEqual(zustand.pfad, [])
            let aenderung = a.letzte("person_aendern")?["p_aenderung"] as? [String: String]
            XCTAssertEqual(aenderung, mitName
                ? ["notfall_name": "Jana", "notfall_telefon": "0711 1", "notfall_beziehung": "Bruder"]
                : ["notfall_beziehung": "Bruder"])
        }
    }

    /// Im Tennisblatt gehen immer beide Felder hinaus. Auch hier ist das Zurueckgestellte erst mit dem naechsten Speichern erledigt.
    func testTennisZurueckgestelltNachFehlenderAntwort() async {
        let a = Attrappe()
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.tennis)]
        await buehne.erwarte([TennisLogik.nuligaLabel])
        await buehne.ruhe(0.6)
        a.setze("person_aendern", .netzfehler(.timedOut))
        await buehne.tippeText("7", feld: TennisLogik.nuligaLabel)
        await sende("Speichern", "person_aendern", a)
        await bisZumGrund()
        buehne.aktivesFeld?.deleteBackward()
        await buehne.ruhe()
        XCTAssertTrue(buehne.tippe("Zurück"))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog("Weiter bearbeiten"), "Die Korrektur ist noch nicht gespeichert.")
    }

    /// Gespeichert, zurueck und gleich wieder hinein: Bis der Stand danach geladen ist, gibt es nichts auszufuellen.
    /// Zum Notfallkontakt gehen Name und Telefon immer zusammen hinaus, aus dem alten Stand ginge der alte Name mit.
    func testFormularWartetAufDenNeuenStand() async {
        let a = Attrappe()
        await meineDaten(a)
        let (antwort, neu) = (DispatchGroup(), DispatchGroup())
        antwort.enter()
        neu.enter()
        a.setze("person_aendern", .sobald(antwort, "", status: 204))
        await sende("Speichern", "person_aendern", a)
        func knoepfe() -> [String] { buehne.knoten().filter { $0.merkmale.contains(.button) }.map(\.label) }
        for blatt in [KontoBlatt.daten, .notfall, .tennis, .mandat] {
            // Erst ganz zurueck: Auch das Blatt davor zeigt nur "Zurück".
            zustand.pfad = []
            let zurueck = await buehne.warte { !knoepfe().contains("Zurück") }
            XCTAssertTrue(zurueck, "\(blatt): \(knoepfe())")
            zustand.pfad = [.blatt(blatt)]
            let da = await buehne.warte { knoepfe() == ["Zurück"] }
            XCTAssertTrue(da, "\(blatt): \(knoepfe())")
            await buehne.atme(0.7)
            XCTAssertEqual(knoepfe(), ["Zurück"], "\(blatt)")
        }
        zustand.pfad = []
        await buehne.ruhe(0.7)
        zustand.pfad = [.blatt(.notfall)]
        a.setze("mein_profil", .sobald(neu, Beispiel.objekt("mein_profil") { ($0["notfall_name"], $0["notfall_telefon"]) = ("Bea", "0711 1") }))
        antwort.leave()
        await buehne.atme(0.7)
        XCTAssertFalse(frei("Speichern"), "Bestaetigt, aber noch nicht nachgeladen.")
        neu.leave()
        let da = await buehne.warte { self.frei("Speichern") }
        XCTAssertTrue(da, "\(buehne.texte())")
        a.setze("person_aendern", .leer)
        await buehne.tippeText("2", feld: "Telefon")
        await sende("Speichern", "person_aendern", a)
        await bisZumWechsel()
        let aenderung = a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]
        XCTAssertEqual(aenderung?["notfall_name"] as? String, "Bea")
    }

    /// Das Nachladen haengt, aber ein juengeres kommt durch: Dessen Stand genuegt, und auf das alte wartet niemand mehr.
    func testNachladenHaengt() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        await meineDaten(a, tabs: tabs)
        a.setze("person_aendern") { [unowned a] _ in
            a.setze("mein_profil", .haengt)
            return .leer
        }
        await sende("Speichern", "person_aendern", a)
        await bisZumWechsel()
        zustand.pfad = [.blatt(.notfall)]
        await buehne.atme(0.7)
        XCTAssertFalse(frei("Speichern"))
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { ($0["notfall_name"], $0["notfall_telefon"]) = ("Bea", "0711 1") })
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        XCTAssertTrue(frei("Speichern"), "\(buehne.texte())")
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Bea"))

        a.setze("merkmal_setzen", .netzfehler(.timedOut))
        a.setze("meine_merkmale", json: merkmale([:]))
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin", feld: "Beruf")
        await buehne.ruhe()
        a.setze("meine_merkmale", .haengt)
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        await buehne.atme(0.6)
        XCTAssertFalse(buehne.enthaelt(KontoLogik.freitextOhneAntwort))
        a.setze("meine_merkmale", json: merkmale([:]))
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.freitextOhneAntwort), "\(buehne.texte())")
        XCTAssertTrue(frei("Sichern"))
    }

    /// Gespeichert, aber das Nachladen scheitert: Dann steht der Ladefehler da und nicht der Stand von vorher.
    func testNachladenScheitertNachDemSpeichern() async {
        let a = Attrappe()
        await meineDaten(a)
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("person_aendern", .sobald(antwort, "", status: 204))
        await sende("Speichern", "person_aendern", a)
        zustand.pfad = []
        await buehne.ruhe(0.7)
        zustand.pfad = [.blatt(.notfall)]
        await buehne.ruhe(0.7)
        a.setze("mein_profil", .fehler("P0001", "Das geht nicht."))
        antwort.leave()
        let fehlt = await buehne.warteAuf(["Das geht nicht."])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(buehne.enthaelt("Speichern"), "\(buehne.texte())")
    }

    /// Anderswo geaendert: Laedt das Konto neu, ziehen Felder mit, die hier niemand angefasst hat.
    func testNeuerStandImOffenenFormular() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        await meineDaten(a, tabs: tabs)
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { ($0["notfall_telefon"], $0["mobil"]) = ("0711 1", "0170 99") })
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        XCTAssertTrue(Set(buehne.knoten().map(\.wert)).isSuperset(of: ["0711 123", "0170 99"]), "\(buehne.knoten().map(\.wert))")
        a.setze("person_aendern", .leer)
        await sende("Speichern", "person_aendern", a)
        await bisZumWechsel()
        XCTAssertEqual((a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]).map { Array($0.keys) }, ["telefon"])
    }

    /// Der Name steht ohne Nummer da und verschwindet wieder, waehrend der Kreis rot ist: Dann ist nichts mehr zu
    /// bemaengeln. Ist der Name zu lang, aendert eine Nummer daran nichts.
    func testPaarfehlerBehoben() async {
        let a = Attrappe()
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            for feld in ["notfall_name", "notfall_telefon", "notfall_beziehung"] { $0[feld] = NSNull() }
        })
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.notfall)]
        await buehne.erwarte(["Verhältnis"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("B", feld: "Name")
        await buehne.ruhe()
        XCTAssertTrue(buehne.tippe("Speichern"))
        await buehne.ruhe()
        buehne.aktivesFeld?.deleteBackward()
        await buehne.ruhe()
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertFalse(buehne.enthaelt(Profil.notfallPaarText), "\(buehne.texte())")
        XCTAssertEqual(haptik, [.error])

        // Erst fehlt die Nummer, dann ist der Name zu lang und wird im roten Kreis kuerzer.
        for text in ["B", String(repeating: "x", count: 100)] {
            await buehne.tippeText(text, feld: "Name")
            await buehne.ruhe()
            XCTAssertTrue(buehne.tippe("Speichern"))
            await buehne.ruhe()
            if text == "B" {
                await uhr.ablauf(220)
                let paar = await buehne.warteAuf([Profil.notfallPaarText])
                XCTAssertEqual(paar, [])
            }
        }
        buehne.aktivesFeld?.deleteBackward()
        await buehne.ruhe()
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertFalse(buehne.enthaelt("Höchstens 100 Zeichen."), "\(buehne.texte())")

        await buehne.tippeText("x", feld: "Name")
        await buehne.ruhe()
        XCTAssertTrue(buehne.tippe("Speichern"))
        await uhr.ablauf(220)
        let fehlt = await buehne.warteAuf(["Höchstens 100 Zeichen."])
        XCTAssertEqual(fehlt, [])
        await buehne.tippeText("0711 1", feld: "Telefon")
        await buehne.ruhe()
        XCTAssertTrue(buehne.enthaelt("Höchstens 100 Zeichen."), "\(buehne.texte())")
    }

    /// Scheitert ein Nachladen, waehrend etwas offen ist, bleibt es stehen: mit der Eingabe und mit derselben Aktion.
    func testLadefehlerLaesstOffenesStehen() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        await meineDaten(a, tabs: tabs)
        a.setze("mein_profil", .fehler("P0001", "Das geht nicht."))
        let bisher = a.aufrufe("mein_profil").count
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        XCTAssertGreaterThan(a.aufrufe("mein_profil").count, bisher)
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("0711 123"), "\(buehne.texte())")

        gekuendigt(a)
        zustand.pfad = []
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("mein_profil", .sobald(antwort, #"{"code":"P0001","message":"Das geht nicht."}"#, status: 400))
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(Kuendigung.zuruecknehmen), "\(buehne.texte())")
        await buehne.ruhe(1)
        antwort.leave()
        await buehne.atme(1)
        XCTAssertFalse(buehne.enthaelt(Kuendigung.absenden), "\(buehne.texte())")
        XCTAssertEqual(buehne.texte().last, Kuendigung.zuruecknehmen, "Der Knopf im Blatt")
    }

    /// Dem Notfallkontakt fehlt die Nummer. Hier gibt es das Feld nicht, also steht der Grund am Knopf.
    func testFehlerEinesFeldsVonAnderswo() async {
        let a = Attrappe()
        await meineDaten(a, notfall: NSNull())
        XCTAssertTrue(buehne.tippe("Speichern"))
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.enthaelt(Profil.notfallPaarText), "\(buehne.texte())")
        XCTAssertEqual(a.aufrufe("person_aendern").count, 0)
    }

    /// Ohne Antwort laedt nur das zum Wiederholen ein, was danach denselben Stand hat.
    func testOhneAntwort() async throws {
        let a = Attrappe()
        await meineDaten(a)
        a.setze("person_aendern", .json("<html>Bad gateway</html>"))
        await sende("Speichern", "person_aendern", a)
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.enthaelt("Erneut versuchen"), "HTML mit 200 ist keine Bestaetigung: \(buehne.texte())")
        XCTAssertEqual(zustand.pfad, [.blatt(.daten)])
        XCTAssertEqual(haptik, [.error])

        a.setze("mandat_erteilen", .spaeter("<html>Bad gateway</html>", status: 502, nach: 1.5))
        try await fuelleMandat(a)
        a.setze("mein_mandat", .spaeter(try Beispiel.beispiel("mein_mandat"), nach: 1))
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        // Mit VoiceOver, an jeder Flaeche davor vorbei.
        buehne.tippe(zustimmung)
        await buehne.atme()
        XCTAssertEqual(buehne.knoten().first { $0.label == zustimmung }?.merkmale.contains(.selected), true, "Ab dem Absenden gesperrt.")
        await buehne.atme(1.5)
        await uhr.vor(220)
        await buehne.atme(0.2)
        XCTAssertFalse(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "Wohin der Grund schickt, steht noch der alte Stand.")
        XCTAssertFalse(frei(Mandatregeln.hinzufuegen))
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
        XCTAssertTrue(frei(Mandatregeln.hinzufuegen))
        haengeAn(buehne.bild(), name: "haken-mandat-ohne-antwort")

        // Es ist doch angekommen: Ein zweites widerriefe es.
        XCTAssertTrue(buehne.tippe(Mandatregeln.hinzufuegen))
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatInzwischen), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt(Mandatregeln.wechseln))
        XCTAssertFalse(frei(Mandatregeln.wechseln), "Ein neuer Auftrag beginnt von vorn.")
        XCTAssertFalse(buehne.knoten().map(\.wert).contains("DE89370400440532013000"))
        haengeAn(buehne.bild(), name: "haken-mandat-inzwischen")
        XCTAssertTrue(buehne.tippe("Zurück"))
        await buehne.ruhe(0.8)
        XCTAssertEqual(zustand.pfad, [], "Nichts mehr zu verwerfen.")
        zustand.pfad = [.blatt(.bank)]
        let fehlt = await buehne.warteAuf(["TCM-2026-00006"])
        XCTAssertEqual(fehlt, [], "Doch angekommen: \(buehne.texte())")
    }

    private let zustimmung = "Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis."

    /// Das Formular des Mandats, fertig ausgefuellt. Bisher gibt es keins.
    private func fuelleMandat(_ a: Attrappe, tabs: TabWahl? = nil) async throws {
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        a.setze("mandat_vorschau", json: Beispiel.roh("mandat_vorschau")!)
        zustand.pfad = []
        let konto = KontoBildschirm().environment(zustand).environment(a.sitzung())
        if let tabs { buehne.zeige(ZweiTabs(wahl: tabs, konto: konto)) } else { buehne.zeige(konto) }
        await buehne.erwarte([Mandatregeln.hinzufuegen])
        await trageMandatEin()
    }

    private func trageMandatEin(_ iban: String = "DE89370400440532013000", _ inhaber: String = "Eva Beispiel") async {
        zustand.pfad = [.blatt(.mandat)]
        await buehne.erwarte(["IBAN"])
        await buehne.ruhe(0.6)
        for (text, feld) in [(iban, "IBAN"), (inhaber, "Kontoinhaber")] {
            let getippt = await buehne.tippeText(text, feld: feld)
            XCTAssertTrue(getippt, "Kein Cursor in \(feld)")
            let da = await buehne.warte { self.buehne.knoten().map(\.wert).contains(text) }
            XCTAssertTrue(da, "Getippt, aber nicht da: \(feld)")
        }
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(zustimmung))
    }

    /// Der erste Versuch bleibt ohne Antwort und kam nicht an.
    private func mandatOhneAntwort(_ a: Attrappe, tabs: TabWahl? = nil) async throws {
        try await fuelleMandat(a, tabs: tabs)
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
        a.setze("mandat_erteilen", json: #""c0000000-0000-4000-8000-000000000009""#)
    }

    /// Tippt noch einmal und wartet, bis nachgesehen ist.
    private func nochmalMandat() async {
        XCTAssertTrue(buehne.tippe(Mandatregeln.hinzufuegen))
        await bisZumGrund()
    }

    /// Der zweite Versuch sieht erst nach. Ohne neues Mandat geht er hinaus, ohne Auskunft nicht: Dann ist offen, ob es doch da ist.
    func testMandatNochEinmal() async throws {
        let (a, ohne) = (Attrappe(), try Beispiel.beispiel("mein_mandat-ohne"))
        try await mandatOhneAntwort(a)
        let falscheForm = #"{"mandat":false,"braucht_mandat":true,"laufende_lastschriften":[]}"#
        for keineAuskunft in [Attrappe.Antwort.netzfehler(.timedOut), .json("<html>Wartung</html>"), .json(falscheForm)] {
            a.setze("mein_mandat", keineAuskunft)
            await nochmalMandat()
            XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
            XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
            XCTAssertTrue(buehne.knoten().map(\.wert).contains("DE89370400440532013000"), "Die Eingabe bleibt.")
        }
        a.setze("mein_mandat", json: ohne)
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        await bisZumWechsel()
        XCTAssertEqual(zustand.pfad, [])
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 2)
    }

    /// Zugestimmt hat man einem Text. Steht beim Nachsehen ein anderer da, gilt das nicht mehr.
    func testMandatstextInzwischenNeu() async throws {
        let a = Attrappe()
        try await mandatOhneAntwort(a)
        a.setze("mandat_vorschau", json: Beispiel.objekt("mandat_vorschau") { $0["mandatstext"] = "Neuer Mandatstext" })
        await nochmalMandat()
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatstextNeu), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("Neuer Mandatstext"))
        XCTAssertFalse(frei(Mandatregeln.hinzufuegen))
        XCTAssertTrue(buehne.tippe(zustimmung))
        await buehne.ruhe()
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 2)
    }

    /// Waehrend des Nachsehens meldet ein Link ein anderes Konto an: Dessen Zugang bekommt das Mandat nicht. Tippt das andere
    /// Konto und wechselt zurueck, geht auch nichts hinaus.
    func testKontowechselBeimNachsehen() async throws {
        let (a, ohne) = (Attrappe(), try Beispiel.beispiel("mein_mandat-ohne"))
        try await mandatOhneAntwort(a)
        var andere = Beispiel.sitzung()
        andere.user.id = UUID()
        for danach in [andere, Beispiel.sitzung()] {
            let neu = DispatchGroup()
            neu.enter()
            a.setze("mein_mandat", .sobald(neu, ohne))
            XCTAssertTrue(buehne.tippe(Mandatregeln.hinzufuegen))
            await buehne.atme(0.4)
            a.speicher.lege(danach, unter: Attrappe.speicherSchluessel)
            neu.leave()
            await bisZumGrund()
            await buehne.atme(0.6)
            XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
            XCTAssertTrue(frei(Mandatregeln.hinzufuegen), "Gesendet ist nichts.")
        }
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 2, "Im eigenen Konto schon.")
    }

    /// Ob ein Mandat moeglich ist, liess sich nicht laden. Das heisst nicht, dass der Verein nichts eingerichtet hat.
    func testVorschauNichtGeladen() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat-ohne"))
        a.setze("mandat_vorschau", .json("<html>Wartung</html>"))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.bank)]
        let fehlt = await buehne.warteAuf([KontoLogik.mandatFehlt, DbFehler.allgemeinerFehlerText, "Noch einmal"])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(buehne.enthaelt(Mandatregeln.nichtEingerichtet))
    }

    /// Ein gesperrtes Mandat klaert der Vorstand. Daran aendert auch „Noch einmal“ nichts.
    func testGesperrtOhneVorschau() async throws {
        let a = Attrappe()
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat").replacingOccurrences(of: #""stand": "aktiv""#, with: #""stand": "gesperrt""#))
        a.setze("mandat_vorschau", .json("<html>Wartung</html>"))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.bank)]
        let fehlt = await buehne.warteAuf([Mandatregeln.gesperrt])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(buehne.enthaelt("Noch einmal"), "\(buehne.texte())")
    }

    /// Geschlossen, waehrend noch nachgesehen wird: Dann geht nichts mehr hinaus, auch nicht, solange die Seite noch gleitet.
    /// Es kam auch nichts an, also gibt es nichts zu melden.
    func testMandatVerlassenBeimNachsehen() async throws {
        for verworfen in [true, false] {
            let (a, neu) = (Attrappe(), DispatchGroup())
            try await mandatOhneAntwort(a)
            neu.enter()
            a.setze("mein_mandat", .sobald(neu, try Beispiel.beispiel("mein_mandat-ohne")))
            a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["vorname"] = "Nora" })
            let (geladen, bisher) = (a.aufrufe("mein_mandat").count, haptik)
            XCTAssertTrue(buehne.tippe(Mandatregeln.hinzufuegen))
            await buehne.atme(0.4)
            XCTAssertEqual(a.aufrufe("mein_mandat").count, geladen + 1)
            if verworfen {
                XCTAssertTrue(buehne.tippe("Zurück"))
                await buehne.ruhe(0.6)
                XCTAssertTrue(buehne.tippeImDialog("Verwerfen"))
            } else {
                // Wie ein Tipp auf den Tab, der schon vorn ist: Dabei fragt niemand nach.
                zustand.pfad = []
            }
            await buehne.atme(0.1)
            neu.leave()
            await buehne.atme(1.5)
            XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
            XCTAssertEqual(zustand.pfad, [])
            XCTAssertTrue(buehne.enthaelt("Nora Brandt"), "Nachgesehen ist.")
            XCTAssertFalse(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
            XCTAssertEqual(haptik, bisher)
        }
    }

    /// Der erste Auftrag kam erst nach dem Nachladen an, und das Formular ist inzwischen neu: Auch dann sieht es erst nach.
    func testMandatNeuGeoeffnetNachFehlenderAntwort() async throws {
        let a = Attrappe()
        try await mandatOhneAntwort(a)
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        XCTAssertTrue(buehne.tippe("Zurück"))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog("Verwerfen"))
        // Sonst landet der Text im alten Formular, das gerade hinausgleitet.
        let weg = await buehne.warte { !self.buehne.enthaelt("IBAN") }
        XCTAssertTrue(weg)
        await trageMandatEin()
        await nochmalMandat()
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatInzwischen), "\(buehne.texte())")
    }

    /// Das Nachladen zeigte das neue Mandat, und das neue Formular beruht darauf: Der Versuch davor ist geklaert. Wer jetzt
    /// bewusst wechselt, verliert seine Eingabe nicht.
    func testMandatWechselnNachGeklaertemVersuch() async throws {
        let (a, neu) = (Attrappe(), try Beispiel.beispiel("mein_mandat"))
        try await fuelleMandat(a)
        a.setze("mandat_erteilen") { [unowned a] _ in
            a.setze("mein_mandat", json: neu)
            return .fehler("503", "", status: 503)
        }
        await sende(Mandatregeln.hinzufuegen, "mandat_erteilen", a)
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Zurück"))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog("Verwerfen"))
        let weg = await buehne.warte { !self.buehne.enthaelt("IBAN") }
        XCTAssertTrue(weg)
        a.setze("mandat_erteilen", json: #""c0000000-0000-4000-8000-000000000009""#)
        await trageMandatEin("DE75512108001245126199", "Kim Muster")
        let bisher = a.rpcs.count
        await sende(Mandatregeln.wechseln, "mandat_erteilen", a)
        XCTAssertTrue(a.rpcs.dropFirst(bisher).prefix { $0 != "mandat_erteilen" }.contains("mein_mandat"), "Nachgesehen ist trotzdem.")
        await bisZumWechsel()
        XCTAssertEqual(zustand.pfad, [])
        XCTAssertEqual(a.aufrufe("mandat_erteilen").map { $0.text("p_iban") }, ["DE89370400440532013000", "DE75512108001245126199"])
        XCTAssertEqual(a.aufrufe("mandat_erteilen").map { $0.text("p_inhaber") }, ["Eva Beispiel", "Kim Muster"])
        XCTAssertEqual(haptik, [.error, .success])
    }

    /// Das neue Mandat taucht unter dem offenen Formular auf, etwa nach einem Tabwechsel: Zugestimmt war dem ersten. Die alten
    /// Angaben gehen nicht noch einmal hinaus, ohne dass jemand den Wechsel bestaetigt.
    func testMandatTauchtUnterDemFormularAuf() async throws {
        let (a, tabs) = (Attrappe(), TabWahl())
        try await mandatOhneAntwort(a, tabs: tabs)
        a.setze("mein_mandat", .netzfehler(.timedOut))
        await nochmalMandat()
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatOhneAntwort), "\(buehne.texte())")
        a.setze("mein_mandat", json: try Beispiel.beispiel("mein_mandat"))
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        let da = await buehne.warte { self.buehne.enthaelt(Mandatregeln.wechseln) }
        XCTAssertTrue(da, "\(buehne.texte())")
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("DE89370400440532013000"), "Die Eingabe bleibt.")
        XCTAssertFalse(frei(Mandatregeln.wechseln), "Dem Wechsel hat niemand zugestimmt.")
        XCTAssertEqual(buehne.knoten().first { $0.label == zustimmung }?.merkmale.contains(.selected), false)
        haengeAn(buehne.bild(), name: "haken-mandat-aufgetaucht")
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 1)
        XCTAssertTrue(buehne.tippe(zustimmung))
        await buehne.ruhe()
        await sende(Mandatregeln.wechseln, "mandat_erteilen", a)
        await bisZumWechsel()
        XCTAssertEqual(zustand.pfad, [])
        XCTAssertEqual(a.aufrufe("mandat_erteilen").count, 2)
    }

    // MARK: Kuendigen und loeschen

    /// Der Haken steht am Knopf, danach die Meldung im selben Blatt. Sie bleibt, bis man es schliesst.
    func testKuendigen() async {
        await kuendige(Attrappe())
        XCTAssertTrue(buehne.enthaelt(Kuendigung.absenden), "Der Knopf behaelt seinen Namen.")
        XCTAssertFalse(buehne.enthaelt(Kuendigung.eingereicht))
        await bisZumWechsel()
        XCTAssertTrue(buehne.enthaelt(Kuendigung.eingereicht))
        XCTAssertFalse(buehne.enthaelt(Kuendigung.absenden))
        XCTAssertEqual(angesagt, [Kuendigung.eingereicht])
        XCTAssertEqual(haptik, [.success])
        haengeAn(buehne.bild(), name: "haken-gekuendigt")
        XCTAssertTrue(buehne.tippe("Schließen"))
        await buehne.atme(0.8)
        XCTAssertEqual(angesagt, [Kuendigung.eingereicht], "Beim Schliessen kommt nichts mehr nach.")
    }

    /// Die Meldung sagt mehr als der Haken: Wer das Blatt mit ihm schliesst, liest sie dahinter.
    func testKuendigenUndGleichSchliessen() async {
        await kuendige(Attrappe())
        await uhr.ablauf(340)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await buehne.atme(0.8)
        XCTAssertFalse(buehne.enthaelt(Kuendigung.absenden))
        XCTAssertTrue(buehne.enthaelt(Kuendigung.eingereicht), "\(buehne.texte())")
        XCTAssertEqual(angesagt, [Kuendigung.eingereicht])
        XCTAssertEqual(haptik, [.success])
    }

    /// Weder Ruecknahme noch Nachladen kommen durch: „Mitgliedschaft kündigen“ hiesse dort, die Ruecknahme habe geklappt.
    func testZuruecknehmenOhneNetz() async {
        let a = Attrappe()
        gekuendigt(a)
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(Kuendigung.zuruecknehmen))
        await buehne.ruhe(1)
        a.setze("kuendigung_zuruecknehmen", .netzfehler(.networkConnectionLost))
        a.setze("mein_profil", .netzfehler(.networkConnectionLost))
        XCTAssertTrue(buehne.tippe(Kuendigung.zuruecknehmen))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog(Kuendigung.zuruecknehmenBestaetigen))
        await bisZumGrund()
        XCTAssertTrue(buehne.enthaelt(KontoLogik.zuruecknehmenOhneAntwort), "\(buehne.texte())")
        XCTAssertTrue(buehne.tippe("Schließen"))
        let zu = await buehne.warte { !self.buehne.enthaelt(KontoLogik.zuruecknehmenOhneAntwort) }
        XCTAssertTrue(zu)
        await buehne.atme(0.8)
        XCTAssertFalse(buehne.enthaelt(KontoLogik.zuruecknehmenOhneAntwort))
        XCTAssertFalse(buehne.enthaelt(Kuendigung.titel), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("Noch einmal"))
    }

    /// Auch das Blatt zum Kuendigen wartet. Laesst sich der neue Stand nicht laden, bietet es nichts an, bis er da ist.
    func testKuendigungNachLadefehler() async {
        let a = Attrappe()
        gekuendigt(a)
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.blatt(.daten)]
        await buehne.erwarte(["Speichern"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("0711 123", feld: "Telefon")
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("person_aendern", .sobald(antwort, "", status: 204))
        await sende("Speichern", "person_aendern", a)
        zustand.pfad = []
        await buehne.ruhe(0.7)
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(Kuendigung.zuruecknehmen), "\(buehne.texte())")
        await buehne.atme(1)
        func knoepfe() -> [String] { Array(buehne.knoten().filter { $0.merkmale.contains(.button) }.compactMap(\.label).suffix(1)) }
        XCTAssertEqual(knoepfe(), ["Schließen"], "\(buehne.texte())")
        a.setze("mein_profil", .fehler("P0001", "Das geht nicht."))
        antwort.leave()
        let gescheitert = await buehne.warte { knoepfe() == ["Noch einmal"] }
        XCTAssertTrue(gescheitert, "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt(Kuendigung.absenden), "\(buehne.texte())")
        gekuendigt(a)
        XCTAssertEqual(buehne.knoten().last { $0.label == "Noch einmal" }?.objekt.accessibilityActivate(), true)
        let da = await buehne.warte { knoepfe() == [Kuendigung.zuruecknehmen] }
        XCTAssertTrue(da, "\(buehne.texte())")
    }

    private func gekuendigt(_ a: Attrappe) {
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            $0["notfall_telefon"] = "0711 1"
            var m = $0["mitgliedschaft"] as? [String: Any] ?? [:]
            (m["ende"], m["gekuendigt_am"]) = ("2099-12-31", "2026-12-01T10:00:00+00:00")
            $0["mitgliedschaft"] = m
        })
    }

    private func kuendige(_ a: Attrappe) async {
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(Kuendigung.titel))
        await buehne.erwarte([Kuendigung.absenden])
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippe(Kuendigung.absenden))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog(Kuendigung.bestaetigen))
        let gesendet = await buehne.warte { a.aufrufe("kuendigen").count == 1 }
        XCTAssertTrue(gesendet)
        await buehne.ruhe(0.4)
    }

    /// Bei grosser Schrift ist man fuer den Knopf nach unten gerollt. Die Meldung danach steht trotzdem im Bild.
    func testMeldungNachDemHakenImBild() async {
        let a = Attrappe()
        let sitzung = a.sitzung()
        let inhalt = await KontoBildschirm.lade(Kontodaten(sitzung.rpc), Startdaten(sitzung.rpc))
        buehne.zeige(KontoBlattInhalt(
            art: .loeschen, inhalt: inhalt, erneut: Erneut(laeuft: false) {}, zu: {},
            gespeichert: { _, _ in }, gescheitert: { _ in }, geaendert: { Task { nil } }
        ).environment(sitzung), schrift: .accessibility5)
        await buehne.erwarte([Kuendigung.absenden])
        await buehne.rolle()
        XCTAssertTrue(buehne.tippe(Kuendigung.absenden))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.tippeImDialog(Kuendigung.bestaetigen))
        await buehne.warte { a.aufrufe("kuendigen").count == 1 }
        await buehne.ruhe(0.4)
        await bisZumWechsel()
        let oben = buehne.knoten().first { $0.label.contains(Kuendigung.eingereicht) }?.objekt.accessibilityFrame.minY ?? -1
        XCTAssertTrue((0..<Buehne.groesse.height).contains(oben), "\(oben)")
        haengeAn(buehne.bild(), name: "haken-gekuendigt-gross")
    }

    /// Das Blatt „Konto löschen“, ausgefuellt bis zur Rueckfrage. Die Hindernisse kommen erst mit `antwort`.
    private func loescheKonto(_ a: Attrappe, _ antwort: DispatchGroup) async {
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { ($0["mitglied"], $0["mitgliedschaft"]) = (false, NSNull()) })
        a.setze("konto_loeschen_pruefen", .sobald(antwort, #"["\#(hindernis)"]"#))
        let sitzung = a.sitzung()
        let inhalt = await KontoBildschirm.lade(Kontodaten(sitzung.rpc), Startdaten(sitzung.rpc))
        buehne.zeige(KontoBlattInhalt(
            art: .loeschen, inhalt: inhalt, erneut: Erneut(laeuft: false) {}, zu: {},
            gespeichert: { _, _ in }, gescheitert: { _ in }, geaendert: { Task { nil } }
        ).environment(sitzung))
        await buehne.erwarte([KontoLoeschen.absenden, "Nachname"])
        await buehne.tippeText("Brandt", feld: "Nachname")
        await buehne.ruhe()
        XCTAssertTrue(buehne.tippe(KontoLoeschen.absenden))
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.enthaelt(KontoLoeschen.bestaetigungFrage), "\(buehne.texte())")
    }

    private let hindernis = "Du hast noch offene Beiträge."

    /// Nach dem Absenden antwortet die Datenbank selbst, und ihr Grund braucht Knopf und Feld.
    func testHindernisseNachDemAbsenden() async {
        let (a, antwort) = (Attrappe(), DispatchGroup())
        antwort.enter()
        await loescheKonto(a, antwort)
        a.setze("konto_loeschen", .spaeter(#"{"code":"P0001","message":"Erst die offenen Beiträge zahlen."}"#, status: 400, nach: 1))
        XCTAssertTrue(buehne.tippeImDialog(KontoLoeschen.bestaetigen))
        let gesendet = await buehne.warte { a.aufrufe("konto_loeschen").count == 1 }
        XCTAssertTrue(gesendet)
        antwort.leave()
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.enthaelt("Erst die offenen Beiträge zahlen."), "\(buehne.texte())")
        XCTAssertTrue(frei(KontoLoeschen.absenden))
        XCTAssertFalse(buehne.enthaelt(hindernis))
    }

    /// Kommen sie davor, geht es hier nicht weiter. Dann fragt auch niemand mehr, ob geloescht werden soll.
    func testHindernisseWaehrendDerRueckfrage() async {
        let (a, antwort) = (Attrappe(), DispatchGroup())
        antwort.enter()
        await loescheKonto(a, antwort)
        antwort.leave()
        let da = await buehne.warteAuf([hindernis])
        XCTAssertEqual(da, [])
        let zu = await buehne.warte { !self.buehne.enthaelt(KontoLoeschen.bestaetigungFrage) }
        XCTAssertTrue(zu, "\(buehne.texte())")
        XCTAssertFalse(buehne.knoten().contains { $0.label == KontoLoeschen.absenden && $0.merkmale.contains(.button) })
        XCTAssertFalse(buehne.tippeImDialog(KontoLoeschen.bestaetigen))
        XCTAssertEqual(a.aufrufe("konto_loeschen").count, 0)
    }

    // MARK: Einwilligungen (TCM-167)

    private func merkmale(_ werte: [String: String]) -> String {
        Beispiel.veraendert("meine_merkmale") { zeilen in
            ["allergien", "beruf"].map { code in
                var z = zeilen[0]
                (z["code"], z["name"], z["beschreibung"], z["wertart"]) = (code, code.capitalized, "", "text")
                (z["textwert"], z["einwilligung"]) = (werte[code] ?? "", false)
                return z
            } + zeilen
        }
    }

    /// Nach "Sichern" steht nie wieder der alte Wert da, und ungesicherte Eingaben an anderer Stelle bleiben.
    func testSichernBehaeltEingaben() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale(["allergien": "Birke", "beruf": "Koch"]))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        func werte() -> [String] { buehne.knoten().map(\.wert) }
        await buehne.tippeText(" und Hasel", feld: "Allergien")
        await buehne.tippeText("in", feld: "Beruf")
        await buehne.ruhe()
        XCTAssertTrue(werte().contains("Birke und Hasel"), "\(werte())")

        // Das Nachladen dauert: Bis dahin darf der alte Wert nicht aufblitzen.
        a.setze("merkmal_setzen") { [unowned a, neu = merkmale(["allergien": "Birke und Hasel", "beruf": "Koch"])] _ in
            a.setze("meine_merkmale", .spaeter(neu, nach: 0.8))
            return .leer
        }
        let sichern = buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }
        XCTAssertEqual(sichern?.objekt.accessibilityActivate(), true)
        await buehne.warte { a.aufrufe("merkmal_setzen").count == 1 }
        XCTAssertEqual(a.letzte("merkmal_setzen")?["p_textwert"] as? String, "Birke und Hasel")
        var gesehen = Set<String>()
        await buehne.warte(hoechstens: 1.6) { gesehen.formUnion(werte()); return false }
        XCTAssertFalse(gesehen.contains("Birke"), "Der alte Wert war zu sehen.")
        XCTAssertFalse(gesehen.contains("Koch"), "Die andere Eingabe war weg.")
        XCTAssertTrue(werte().contains("Birke und Hasel"))
        XCTAssertTrue(werte().contains("Kochin"))
        XCTAssertEqual(buehne.knoten().filter { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }.count, 1, "Nur „Beruf“ ist noch offen.")
        XCTAssertEqual(angesagt, ["Gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Ein Fehler steht am Feld, zu dem er gehoert, und nimmt die Eingabe nicht mit.
    func testSichernScheitertAmFeld() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale([:]))
        a.setze("merkmal_setzen", .fehler("P0001", "Das ist zu lang."))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin", feld: "Beruf")
        await buehne.ruhe()
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        let fehlt = await buehne.warteAuf(["Das ist zu lang."])
        XCTAssertEqual(fehlt, [])
        await buehne.atme(0.4)
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Köchin"))
        XCTAssertEqual(angesagt, ["Das ist zu lang."])
        haengeAn(buehne.bild(), name: "haken-einwilligung-fehler")

        // Inzwischen korrigiert: Die Absage gilt einem Text, der nicht mehr dasteht.
        a.setze("merkmal_setzen", .spaeter(#"{"code":"P0001","message":"Viel zu lang."}"#, status: 400, nach: 0.8))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        await buehne.ruhe()
        await buehne.tippeText("nen", feld: "Beruf")
        let wiederFrei = await buehne.warte { buehne.knoten().contains { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) } }
        XCTAssertTrue(wiederFrei)
        XCTAssertFalse(buehne.enthaelt("zu lang."), "\(buehne.texte())")
        XCTAssertEqual(haptik, [.error])

        // Schon zurueckgegangen: Der Grund steht in der Leiste.
        a.setze("merkmal_setzen", .spaeter(#"{"code":"P0001","message":"Immer noch zu lang."}"#, status: 400, nach: 1.5))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        zustand.pfad = [.einstellungen]
        await buehne.erwarte(["Immer noch zu lang."])
        XCTAssertEqual(angesagt, ["Das ist zu lang.", "Immer noch zu lang."])
        XCTAssertEqual(haptik, [.error, .error])
    }

    /// Der Grund an einem Feld bleibt stehen, wenn ein anderes gelingt, auch wenn das Nachladen danach erst scheitert.
    func testSichernGelingtNebenEinemFehler() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale([:]))
        a.setze("merkmal_setzen", .fehler("P0001", "Das ist zu lang."))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        func sichere(_ text: String, _ feld: String) async {
            await buehne.tippeText(text, feld: feld)
            await buehne.ruhe()
            XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        }
        await sichere("Köchin", "Beruf")
        let fehlt = await buehne.warteAuf(["Das ist zu lang."])
        XCTAssertEqual(fehlt, [])
        a.setze("merkmal_setzen", .leer)
        a.setze("meine_merkmale", .fehler("P0001", "Das geht nicht."))
        await sichere("Birke", "Allergien")
        let scheitert = await buehne.warteAuf(["Noch einmal"])
        XCTAssertEqual(scheitert, [])
        a.setze("meine_merkmale", json: merkmale(["allergien": "Birke"]))
        XCTAssertTrue(buehne.tippe("Noch einmal"))
        // Danach laesst sich nur noch der Beruf sichern.
        let fertig = await buehne.warte { self.buehne.knoten().filter { $0.label == "Sichern" }.map { $0.merkmale.contains(.notEnabled) } == [true, false] }
        XCTAssertTrue(fertig)
        XCTAssertEqual(angesagt, ["Das ist zu lang.", "Gespeichert."])
        XCTAssertTrue(buehne.enthaelt("Das ist zu lang."), "\(buehne.texte())")
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Köchin"))
    }

    /// Gesichert, zurueck und gleich wieder hinein: Am alten Text weiterzuschreiben naehme den neuen zurueck, auch wenn
    /// nur die Antwort verloren ging.
    func testEinwilligungenWartenAufDenNeuenStand() async {
        let ohneNetz = Attrappe.Antwort.netzfehler(.timedOut)
        for (antwort, ansage) in [(.leer, "Gespeichert."), (ohneNetz, KontoLogik.einwilligungOhneAntwort)] {
            let a = Attrappe()
            zustand.pfad = []
            a.setze("meine_merkmale", json: merkmale(["allergien": "Birke"]))
            a.setze("merkmal_setzen", antwort)
            buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
            await buehne.erwarte(["Noah Brandt"])
            zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
            await buehne.erwarte(["Allergien", "Beruf"])
            await buehne.ruhe(0.6)
            await buehne.tippeText(" und Hasel", feld: "Allergien")
            await buehne.ruhe()
            let neu = DispatchGroup()
            neu.enter()
            a.setze("meine_merkmale", .sobald(neu, merkmale(["allergien": "Birke und Hasel"])))
            XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
            await buehne.ruhe(0.6)
            zustand.pfad = [.einstellungen]
            let zurueck = await buehne.warte { !self.buehne.enthaelt("Allergien") }
            XCTAssertTrue(zurueck, "\(buehne.texte())")
            zustand.pfad.append(.blatt(.einwilligungen))
            await buehne.atme(0.7)
            XCTAssertFalse(buehne.enthaelt("Allergien"), "\(buehne.texte())")
            neu.leave()
            let da = await buehne.warte { self.buehne.knoten().map(\.wert).contains("Birke und Hasel") }
            XCTAssertTrue(da, "\(buehne.texte())")
            XCTAssertEqual(angesagt.last, ansage)
        }
        XCTAssertEqual(angesagt.count, 2)
    }

    /// Ohne Antwort steht erst der neue Stand da, dann der Grund, der dorthin schickt. Die Eingabe bleibt.
    func testSichernOhneAntwort() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale([:]))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin ", feld: "Beruf")
        await buehne.ruhe()
        a.setze("merkmal_setzen", .netzfehler(.timedOut))
        a.setze("meine_merkmale", json: merkmale(["beruf": "Köchin"]))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        let fehlt = await buehne.warteAuf([KontoLogik.freitextOhneAntwort])
        XCTAssertEqual(fehlt, [])
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Köchin "))
        XCTAssertFalse(frei("Sichern"), "Schon gespeichert, die Datenbank laesst das Leerzeichen am Ende weg.")
        XCTAssertEqual(angesagt, [KontoLogik.freitextOhneAntwort])
        XCTAssertEqual(haptik, [.error])

        // Schon zurueck, und auch das Nachladen scheitert: Den Eintrag, zu dem der Grund schickt, gibt es weiter.
        await buehne.tippeText("nen", feld: "Beruf")
        await buehne.ruhe()
        a.setze("meine_merkmale", .netzfehler(.timedOut))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        zustand.pfad = [.einstellungen]
        let dahinter = await buehne.warteAuf([KontoLogik.einwilligungOhneAntwort])
        XCTAssertEqual(dahinter, [])
        XCTAssertTrue(buehne.knoten().contains { $0.label == "Einwilligungen" }, "\(buehne.texte())")
    }

    /// Die Datenbank laesst am Rand nur Leerzeichen weg. Ein geschuetztes oder ein Umbruch gehoert zum Text und ist dann auch gespeichert.
    func testSichernMitGeschuetztemLeerzeichen() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale([:]))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin\u{A0} ", feld: "Beruf")
        await buehne.ruhe()
        a.setze("merkmal_setzen", .netzfehler(.timedOut))
        a.setze("meine_merkmale", json: merkmale(["beruf": "Köchin\u{A0}"]))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        let fehlt = await buehne.warteAuf([KontoLogik.freitextOhneAntwort])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(frei("Sichern"))
    }

    /// Wieder wie gespeichert ist kein Entwurf: Was inzwischen anderswo geaendert wurde, kommt mit dem Nachladen.
    func testZurueckgestelltIstKeinEntwurf() async {
        let a = Attrappe()
        a.setze("meine_merkmale", json: merkmale(["beruf": "Koch"]))
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("merkmal_setzen", .sobald(antwort, "", status: 204))
        buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Birke", feld: "Allergien")
        await buehne.ruhe()
        a.setze("meine_merkmale", json: merkmale(["allergien": "Birke", "beruf": "Köchin"]))
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        await buehne.ruhe()
        await buehne.tippeText("s", feld: "Beruf")
        await buehne.ruhe()
        XCTAssertTrue(buehne.knoten().map(\.wert).contains("Kochs"))
        buehne.aktivesFeld?.deleteBackward()
        await buehne.ruhe()
        antwort.leave()
        let da = await buehne.warte { self.buehne.knoten().map(\.wert).contains("Köchin") }
        XCTAssertTrue(da, "\(buehne.texte())")
        XCTAssertFalse(frei("Sichern"))
    }

    /// Ein Ladefehler ersetzt die Karten. Danach ist das Sichern von vorher noch unterwegs, also bleibt alles gesperrt.
    func testSperreUeberstehtLadefehler() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        a.setze("meine_merkmale", json: merkmale([:]))
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("merkmal_setzen", .sobald(antwort, #"{"code":"P0001","message":"Das ist zu lang."}"#, status: 400))
        buehne.zeige(ZweiTabs(wahl: tabs, konto: KontoBildschirm().environment(zustand).environment(a.sitzung())))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin", feld: "Beruf")
        await buehne.ruhe()
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        a.setze("meine_merkmale", .fehler("P0001", "Das geht nicht."))
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        a.setze("meine_merkmale", json: merkmale([:]))
        XCTAssertTrue(buehne.tippe("Noch einmal"), "\(buehne.texte())")
        let wiederDa = await buehne.warteAuf(["Beruf"])
        XCTAssertEqual(wiederDa, [])
        XCTAssertFalse(frei("Sichern"))
        antwort.leave()
        let fehlt = await buehne.warteAuf(["Das ist zu lang."])
        XCTAssertEqual(fehlt, [])
        XCTAssertTrue(frei("Sichern"))
        XCTAssertEqual(a.aufrufe("merkmal_setzen").count, 1)
        XCTAssertEqual(angesagt, ["Das ist zu lang."])
    }

    /// Hinter einem anderen Tab ist die Seite noch offen: Der Grund steht nur am Feld, nicht noch einmal in der Leiste.
    func testSichernScheitertHinterDemAnderenTab() async {
        let (a, tabs) = (Attrappe(), TabWahl())
        a.setze("meine_merkmale", json: merkmale([:]))
        a.setze("merkmal_setzen", .spaeter(#"{"code":"P0001","message":"Das ist zu lang."}"#, status: 400, nach: 1))
        buehne.zeige(ZweiTabs(wahl: tabs, konto: KontoBildschirm().environment(zustand).environment(a.sitzung())))
        await buehne.erwarte(["Noah Brandt"])
        zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
        await buehne.erwarte(["Allergien", "Beruf"])
        await buehne.ruhe(0.6)
        await buehne.tippeText("Köchin", feld: "Beruf")
        await buehne.ruhe()
        XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
        await tabs.zu(1, buehne)
        await tabs.zu(0, buehne)
        await buehne.atme(1)
        XCTAssertEqual(buehne.knoten().filter { $0.label.contains("Das ist zu lang.") }.count, 1, "\(buehne.texte())")
        XCTAssertEqual(angesagt, ["Das ist zu lang."])
        XCTAssertEqual(haptik, [.error])
    }

    /// Vor der Antwort meldet sich jemand anderes an: Das Ergebnis gehoert dem Konto davor. Hier sagt und spuert man nichts davon.
    func testSichernNachKontowechsel() async {
        /// Auf der Seite sind die Knoepfe wieder frei. Neu geoeffnet, wartet das Formular, solange noch etwas unterwegs ist.
        func verarbeitet(_ zurueck: Bool) -> Bool {
            zurueck ? buehne.enthaelt("Beruf") : buehne.knoten().contains { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }
        }
        for (zurueck, status, text) in [(false, 204, ""), (false, 502, "<html>"), (true, 400, #"{"code":"P0001","message":"Das ist zu lang."}"#)] {
            let (a, antwort) = (Attrappe(), DispatchGroup())
            antwort.enter()
            a.setze("meine_merkmale", json: merkmale([:]))
            a.setze("merkmal_setzen", .sobald(antwort, text, status: status))
            buehne.zeige(KontoBildschirm().environment(zustand).environment(a.sitzung()))
            await buehne.erwarte(["Noah Brandt"])
            zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
            await buehne.erwarte(["Allergien", "Beruf"])
            await buehne.ruhe(0.6)
            await buehne.tippeText("Köchin", feld: "Beruf")
            await buehne.ruhe()
            XCTAssertEqual(buehne.knoten().first { $0.label == "Sichern" && !$0.merkmale.contains(.notEnabled) }?.objekt.accessibilityActivate(), true)
            let gesendet = await buehne.warte { a.aufrufe("merkmal_setzen").count == 1 }
            XCTAssertTrue(gesendet)
            if zurueck {
                zustand.pfad = [.einstellungen]
                await buehne.ruhe(1)
                zustand.pfad = [.einstellungen, .blatt(.einwilligungen)]
            }
            await buehne.atme(1)
            var andere = Beispiel.sitzung()
            andere.user.id = UUID()
            a.speicher.lege(andere, unter: Attrappe.speicherSchluessel)
            XCTAssertFalse(verarbeitet(zurueck), "\(status)")
            antwort.leave()
            let da = await buehne.warte { verarbeitet(zurueck) }
            XCTAssertTrue(da, "\(status): \(buehne.texte())")
            // Die Leiste staende auf der Seite davor.
            if zurueck { zustand.pfad = [.einstellungen] }
            await buehne.atme(1)
            XCTAssertEqual(angesagt, [], "\(status)")
            XCTAssertEqual(haptik, [], "\(status)")
            XCTAssertFalse(buehne.enthaelt("Das ist zu lang."))
            zustand.pfad = []
        }
    }

    // MARK: Rueckmeldung

    private func schreibeIdee(_ a: Attrappe) async {
        buehne.zeige(NavigationStack { IdeenBildschirm() }.environment(a.sitzung()))
        await buehne.erwarte([IdeenLogik.vorschlagen])
        XCTAssertTrue(buehne.tippe(IdeenLogik.vorschlagen))
        await buehne.erwarte(["Idee senden"])
        await buehne.ruhe(0.8)
        await buehne.tippeText("Flutlicht", feld: "Titel")
        await buehne.ruhe()
    }

    /// Der Grund schickt zu den Ideen: Er kommt erst, wenn dort der neue Stand steht.
    func testIdeeOhneAntwort() async {
        let a = Attrappe()
        await schreibeIdee(a)
        a.setze("rueckmeldung_anlegen", .spaeter("<html>Bad gateway</html>", status: 502, nach: 0))
        a.setze("ideen", .spaeter("[]", nach: 1))
        await sende("Idee senden", "rueckmeldung_anlegen", a)
        await uhr.vor(220)
        await buehne.atme(0.2)
        XCTAssertFalse(buehne.enthaelt(IdeenLogik.ohneAntwort(.idee)))
        XCTAssertFalse(frei("Idee senden"))
        await bisZumGrund()
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.enthaelt(IdeenLogik.ohneAntwort(.idee)), "\(buehne.texte())")
        XCTAssertTrue(frei("Idee senden"))
        XCTAssertEqual(haptik, [.error])
    }

    /// „Fehler melden“ aus dem Konto laedt vor dem Grund nichts nach. Wer davor noch einmal tippt, meldet nichts doppelt.
    func testFehlerMeldenOhneAntwortUndGleichNochEinmal() async {
        let a = Attrappe()
        buehne.zeige(RueckmeldungBlatt(art: .fehler) { _ in }.environment(a.sitzung()))
        await buehne.erwarte(["Fehler senden"])
        await buehne.tippeText("Knopf klemmt", feld: "Titel")
        await buehne.ruhe()
        a.setze("rueckmeldung_anlegen", .spaeter("<html>Bad gateway</html>", status: 502, nach: 0))
        await sende("Fehler senden", "rueckmeldung_anlegen", a)
        await uhr.bis(220)
        XCTAssertFalse(frei("Fehler senden"))
        XCTAssertFalse(buehne.knoten().contains { $0.label == "Titel" && $0.merkmale.contains(.notEnabled) }, "Eingaben sind frei.")
        buehne.tippe("Fehler senden")
        await uhr.ablauf(220)
        await buehne.ruhe(0.6)
        XCTAssertTrue(buehne.enthaelt(IdeenLogik.ohneAntwort(.fehler)), "\(buehne.texte())")
        buehne.tippe("Fehler senden")
        await buehne.atme(0.4)
        XCTAssertEqual(a.aufrufe("rueckmeldung_anlegen").count, 1)
        haengeAn(buehne.bild(), name: "haken-fehler-ungelesen")
        await uhr.ablauf(320)
        await uhr.ablauf(400)
        await sende("Fehler senden", "rueckmeldung_anlegen", a)
        XCTAssertEqual(a.aufrufe("rueckmeldung_anlegen").count, 2, "Gelesen, also bewusst.")
    }

    func testIdeeSenden() async {
        let a = Attrappe()
        await schreibeIdee(a)
        let geladen = a.aufrufe("ideen").count
        a.setze("rueckmeldung_anlegen", json: #""c0000000-0000-4000-8000-000000000009""#)
        await sende("Idee senden", "rueckmeldung_anlegen", a)
        await uhr.bis(340)
        XCTAssertEqual(a.aufrufe("ideen").count, geladen + 1, "Die Liste laedt schon unter dem Haken.")
        XCTAssertTrue(buehne.enthaelt("Idee senden"))
        haengeAn(buehne.bild(), name: "haken-idee")
        await bisZumWechsel()
        XCTAssertFalse(buehne.enthaelt("Idee senden"))
        XCTAssertTrue(buehne.enthaelt(IdeenLogik.danke(.idee)), "Der Dank sagt mehr als der Haken.")
        XCTAssertEqual(angesagt, [IdeenLogik.danke(.idee)])
        XCTAssertEqual(haptik, [.success])
    }

    // MARK: Passwort festlegen

    /// Erst der Haken, dann die App. Bis dahin ist der Knopf gesperrt.
    func testPasswortFestlegen() async throws {
        let a = Attrappe()
        let sitzung = await legePasswortFest(a, StartAnsicht())
        XCTAssertNotNil(sitzung.passwort)
        await uhr.ablauf(340)
        buehne.tippe("Passwort festlegen")
        await buehne.atme(0.4)
        haengeAn(buehne.bild(), name: "haken-passwort")
        XCTAssertNotNil(sitzung.passwort, "Der Wechsel kommt erst nach dem Haken.")
        await uhr.ablauf(240)
        let weg = await buehne.warte { sitzung.passwort == nil }
        XCTAssertTrue(weg)
        XCTAssertEqual(a.anfragen.filter { $0.pfad == "/auth/v1/user" && $0.methode == "PUT" }.count, 1)
        XCTAssertEqual(angesagt, ["Passwort gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Waehrend des Hakens kommt ein neuer Link: Der geplante Wechsel schliesst ihn nicht, und ueber seiner Rueckfrage liest
    /// niemand mehr das alte Ergebnis vor.
    func testNeuerLinkWaehrendDesHakens() async {
        let sitzung = await legePasswortFest(Attrappe(), StartAnsicht())
        await uhr.ablauf(340)
        XCTAssertTrue(sitzung.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=neuer&type=recovery")!))
        await uhr.vor(240)
        XCTAssertNotNil(sitzung.passwort)
        await buehne.atme(0.6)
        XCTAssertEqual(angesagt, [])
        XCTAssertEqual(haptik, [.success])
    }

    /// Wer waehrend des Hakens zurueckgeht, hat auch die Runde beendet. Das Ergebnis gehoert trotzdem noch dazu.
    func testPasswortZurueckWaehrendDesHakens() async {
        let sitzung = await legePasswortFest(Attrappe(), StartAnsicht())
        await uhr.ablauf(340)
        XCTAssertTrue(buehne.tippe("Zurück"))
        let weg = await buehne.warte { sitzung.passwort == nil }
        XCTAssertTrue(weg)
        await buehne.atme(0.6)
        XCTAssertEqual(angesagt, ["Passwort gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Gespeichert, waehrend man etwa in der Mail nachsieht: Der Haken folgt beim Wiederkommen, und es geht weiter.
    func testPasswortImHintergrund() async throws {
        let lage = Lage()
        let sitzung = await legePasswortFest(Attrappe(), MitLage(lage: lage) { StartAnsicht() }) { lage.szene = .background }
        await uhr.vor(60_000)
        XCTAssertNotNil(sitzung.passwort)
        XCTAssertEqual(haptik, [])
        for szene in [ScenePhase.inactive, .active] {
            lage.szene = szene
            await buehne.ruhe()
        }
        await bisZumWechsel()
        XCTAssertNil(sitzung.passwort)
        XCTAssertEqual(angesagt, ["Passwort gespeichert."])
        XCTAssertEqual(haptik, [.success])
    }

    private func legePasswortFest(_ a: Attrappe, _ ansicht: some View, nachDemTipp: () -> Void = {}) async -> Sitzung {
        let sitzung = a.sitzung(.keine)
        sitzung.starten()
        buehne.zeige(ansicht.environment(sitzung))
        XCTAssertTrue(sitzung.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=neu&type=recovery")!))
        await buehne.erwarte(["Passwort festlegen", "Passwort wiederholen"])
        await buehne.ruhe(0.5)
        buehne.tippeText("geheim123")
        await buehne.ruhe(0.3)
        XCTAssertTrue(buehne.tippe("Passwort festlegen"))
        nachDemTipp()
        await buehne.warte { a.anfragen.contains { $0.pfad == "/auth/v1/user" && $0.methode == "PUT" } }
        await buehne.ruhe(0.4)
        return sitzung
    }
}

@MainActor @Observable
private final class Lage {
    var szene = ScenePhase.active
}

private struct MitLage<Inhalt: View>: View {
    let lage: Lage
    @ViewBuilder let inhalt: Inhalt

    var body: some View { inhalt.environment(\.scenePhase, lage.szene) }
}

@MainActor @Observable
private final class TabWahl {
    var tab = 0

    /// Der Wechsel blendet; vorher ist die alte Seite noch da.
    func zu(_ neu: Int, _ buehne: Buehne) async {
        tab = neu
        await buehne.ruhe(1.5)
    }
}

private struct ZweiTabs<Konto: View>: View {
    @Bindable var wahl: TabWahl
    let konto: Konto

    var body: some View {
        TabView(selection: $wahl.tab) {
            konto.tabItem { Text("Konto") }.tag(0)
            Text("Plan").tabItem { Text("Plätze") }.tag(1)
        }
    }
}
