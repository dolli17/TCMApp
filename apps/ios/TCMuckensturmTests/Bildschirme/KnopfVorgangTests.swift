import SwiftUI
import XCTest
@testable import TCMuckensturm

private extension Haken {
    static let gezeigt = Haken(gesehen: true, schliesst: true)
    static let verpasst = Haken(gesehen: false, schliesst: true)
    /// Schon zu, aber der Haken stand noch da.
    static let imGehen = Haken(gesehen: true, schliesst: false)
    static let verlassen = Haken(gesehen: false, schliesst: false)
}

/// Knoepfe beim Laden und mit Ergebnis (docs/design/bewegung.md, Abschnitt 3 bis 5).
final class KnopfVorgangTests: BildschirmTestfall {
    private let uhr = Stelluhr()
    private lazy var vorgang = Vorgang(uhr: uhr.uhr)
    private var gewechselt: [Haken] = []
    private let nein = Fehlschlag(text: "Das geht nicht.")
    private let stille = Fehlschlag(text: "Keine Antwort.", wiederholbar: true, ohneAntwort: true)
    private let offen = Fehlschlag(text: "Vielleicht kam es an.", ohneAntwort: true)

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
    }

    private func starte() throws -> Int { try XCTUnwrap(vorgang.starte()) }
    private func gelungen(_ lauf: Int) { vorgang.gelungen(lauf) { self.gewechselt.append($0) } }
    /// Wie die Seite es meldet: erst blendet der Tab ueber, dann ist sie weg.
    private func andererTab(dazwischen: () -> Void = {}) {
        vorgang.seiteGeht(true, andererTab: true)
        dazwischen()
        vorgang.verdecke()
    }

    // MARK: Ablauf

    func testSchnelleAntwortOhneBalken() async throws {
        let lauf = try starte()
        await uhr.vor(299)
        XCTAssertFalse(vorgang.zeigtBalken)
        gelungen(lauf)
        await uhr.vor(339)
        XCTAssertEqual(vorgang.phase, .kreis)
        XCTAssertEqual(haptik, [])
        await uhr.vor(1)
        XCTAssertEqual(vorgang.phase, .haken)
        XCTAssertEqual(haptik, [.success], "Mit dem Haken, nicht mit dem Kreis.")
        await uhr.vor(239)
        XCTAssertEqual(gewechselt, [])
        XCTAssertNil(vorgang.starte(), "Bis zum Wechsel gesperrt.")
        await uhr.vor(1)
        XCTAssertEqual(gewechselt, [.gezeigt])
        await uhr.vor(5000)
        XCTAssertFalse(vorgang.zeigtBalken)
        XCTAssertEqual(vorgang.phase, .haken, "Bleibt stehen, bis die Seite weg ist.")
        XCTAssertNil(vorgang.starte())
        XCTAssertEqual(gewechselt, [.gezeigt])
        XCTAssertEqual(angesagt, [], "Das sagt die Seite dahinter.")
        XCTAssertEqual(haptik, [.success])
    }

    func testBalkenAb300Millisekunden() async throws {
        _ = try starte()
        await uhr.vor(300)
        XCTAssertTrue(vorgang.zeigtBalken)
        XCTAssertEqual(vorgang.anteil, 0.04, accuracy: 0.001)
        await uhr.vor(1400)
        XCTAssertEqual(vorgang.anteil, 0.04 + 0.88 * (1 - exp(-1)), accuracy: 0.001)
        await uhr.vor(60_000)
        XCTAssertEqual(vorgang.anteil, 0.92, accuracy: 0.001)
        XCTAssertTrue(vorgang.laeuft)
        XCTAssertEqual(angesagt, ["Wird geladen"])
        XCTAssertEqual(haptik, [])
    }

    func testErfolgFuelltDenBalken() async throws {
        let lauf = try starte()
        await uhr.vor(300)
        await uhr.vor(1400)
        let bisher = vorgang.anteil
        gelungen(lauf)
        XCTAssertFalse(vorgang.laeuft)
        await uhr.vor(90)
        XCTAssertEqual(vorgang.anteil, (bisher + 1) / 2, accuracy: 0.001)
        await uhr.vor(90)
        XCTAssertEqual(vorgang.anteil, 1)
        await uhr.vor(160)
        XCTAssertEqual(vorgang.phase, .haken)
        XCTAssertEqual(vorgang.anteil, 1)
        await uhr.vor(240)
        XCTAssertEqual(gewechselt, [.gezeigt], "Der Balken verlaengert nichts.")
        XCTAssertEqual(angesagt, ["Wird geladen"])
        XCTAssertEqual(haptik, [.success])
    }

    /// Schliessen, solange Kreis oder Haken stehen: Der geplante Wechsel entfaellt, gespuert wird es trotzdem genau einmal.
    func testVerlassenVorDemWechsel() async throws {
        for (wartet, ruhig, haken) in [([100], false, .verlassen), ([340, 100], false, .imGehen), ([120], true, .imGehen)] as [([Int], Bool, Haken)] {
            uhr.ruhig = ruhig
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let bisher = haptik.count
            gelungen(try starte())
            for ms in wartet { await uhr.vor(ms) }
            vorgang.verlassen()
            XCTAssertEqual(gewechselt, [haken])
            XCTAssertTrue(vorgang.bestaetigt, "Im Weggehen steht der Haken weiter da.")
            vorgang.vergiss()
            await uhr.vor(1000)
            XCTAssertEqual(gewechselt, [haken])
            XCTAssertEqual(haptik.count, bisher + 1)
        }
    }

    /// Die Antwort kommt, als schon niemand mehr da ist: kein Haken, aber der Aufrufer erfaehrt es sofort.
    func testErfolgNachDemVerlassen() async throws {
        let alt = try starte()
        vorgang.vergiss()
        let neu = try starte()
        gelungen(alt)
        XCTAssertEqual(gewechselt, [.verlassen])
        XCTAssertTrue(vorgang.gilt(neu), "Der neue Versuch laeuft weiter.")
        XCTAssertEqual(haptik, [.success])
        gelungen(neu)
        gelungen(neu)
        await uhr.vor(340)
        await uhr.vor(240)
        XCTAssertEqual(gewechselt, [.verlassen, .gezeigt], "Ein Versuch, ein Ergebnis.")
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// "Bewegung reduzieren": Der Haken ist sofort fertig, also auch gleich zu spueren. Die Zeit bleibt dieselbe.
    func testHakenOhneBewegung() async throws {
        uhr.ruhig = true
        gelungen(try starte())
        XCTAssertEqual(haptik, [.success])
        await uhr.vor(340)
        await uhr.vor(239)
        XCTAssertEqual(gewechselt, [])
        await uhr.vor(1)
        XCTAssertEqual(gewechselt, [.gezeigt])
        XCTAssertEqual(haptik, [.success])
    }

    /// Im Hintergrund sieht, spuert und hoert niemand etwas. Haken oder Grund folgen beim Wiederkommen, ganz wie sonst.
    /// Hatte der Haken davor schon begonnen, geht es dann gleich weiter.
    func testErgebnisImHintergrund() async throws {
        for weg in ["vor der Antwort", "im Kreis", "im Kreis ohne Bewegung", "im Haken"] {
            uhr.ruhig = weg == "im Kreis ohne Bewegung"
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let lauf = try starte()
            if weg == "vor der Antwort" { vorgang.appRuht(true) }
            gelungen(lauf)
            if weg == "im Haken" { await uhr.vor(340) }
            vorgang.appRuht(true)
            await uhr.vor(60_000)
            XCTAssertEqual(vorgang.bestaetigt, weg != "vor der Antwort", "Der Kreis zieht sich erst zusammen, wenn man es sieht.")
            XCTAssertEqual(gewechselt, [])
            XCTAssertNil(vorgang.starte())
            vorgang.appRuht(false)
            if weg == "vor der Antwort" {
                XCTAssertEqual(vorgang.phase, .kreis)
                await uhr.vor(340)
                await uhr.vor(240)
            }
            XCTAssertEqual(gewechselt, [weg == "im Kreis" ? .verpasst : .gezeigt], weg)
        }
        XCTAssertEqual(haptik, [.success, .success, .success, .success])

        vorgang = Vorgang(uhr: uhr.uhr)
        let lauf = try starte()
        vorgang.appRuht(true)
        XCTAssertTrue(vorgang.gescheitert(lauf, nein))
        await uhr.vor(60_000)
        XCTAssertNil(vorgang.fehler)
        XCTAssertEqual(angesagt, [])
        XCTAssertEqual(haptik.count, 4)
        for _ in 1...2 { vorgang.appRuht(false) }
        XCTAssertFalse(vorgang.zeigtBalken, "Die Antwort war schnell da.")
        await uhr.vor(220)
        XCTAssertEqual(vorgang.fehler, nein)
        XCTAssertEqual(angesagt, [nein.text])
        XCTAssertEqual(haptik, [.success, .success, .success, .success, .error])
    }

    /// Bei grosser Schrift rollt der Knopf mit. Wer inzwischen weiter oben liest, sieht den Haken nicht.
    func testHakenWeggerollt() async throws {
        gelungen(try starte())
        await uhr.vor(340)
        vorgang.hakenImBild = false
        await uhr.vor(240)
        XCTAssertEqual(gewechselt, [.verpasst])
    }

    /// Ein Rest vom Knopf am Rand zeigt noch keinen Haken: Der steht in der Mitte.
    func testNurDerKnopfrandImBild() async throws {
        let rollen = try await zeigeLangeSeite()
        let unten = rollen.bounds.height - rollen.adjustedContentInset.bottom
        for (sichtbar, wie) in [(40, .gezeigt), (14, .verpasst)] as [(CGFloat, Haken)] {
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let seite = try await zeigeLangeSeite()
            seite.contentOffset.y -= unten - (try lage("Speichern").minY) - sichtbar
            await buehne.atme()
            gelungen(try starte())
            await uhr.vor(340)
            await uhr.vor(240)
            XCTAssertEqual(gewechselt, [wie], "\(sichtbar)")
        }
    }

    /// Haelt der Finger die Seite fest, wechselt nichts unter ihm. Laesst er sie zurueckgleiten, folgt der Wechsel sofort.
    func testWechselWartetAufDenFinger() async throws {
        for (imHaken, bleibt) in [(false, true), (false, false), (true, true), (true, false)] {
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let bisher = haptik.count
            gelungen(try starte())
            if imHaken { await uhr.vor(340) }
            vorgang.seiteGeht(true)
            if !imHaken { await uhr.vor(340) }
            await uhr.vor(2000)
            XCTAssertEqual(gewechselt, [])
            if bleibt { vorgang.seiteGeht(false) } else { vorgang.vergiss() }
            // Der Finger kann die Seite schon fast hinausgezogen haben, wenn der Haken erst beginnt.
            XCTAssertEqual(gewechselt, [bleibt ? .gezeigt : imHaken ? .imGehen : .verlassen])
            XCTAssertEqual(haptik.count, bisher + 1)
        }
        // "Bewegung reduzieren": Der fertige Haken steht da, sobald die Seite zurueck ist, auch noch im Kreis.
        uhr.ruhig = true
        (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
        let ruhiger = try starte()
        vorgang.seiteGeht(true)
        gelungen(ruhiger)
        vorgang.seiteGeht(false)
        vorgang.verlassen()
        XCTAssertEqual(gewechselt, [.imGehen])
        uhr.ruhig = false
        // Losgelassen, bevor es so weit war.
        (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
        gelungen(try starte())
        vorgang.seiteGeht(true)
        vorgang.seiteGeht(false)
        XCTAssertEqual(gewechselt, [])
        await uhr.vor(340)
        await uhr.vor(240)
        XCTAssertEqual(gewechselt, [.gezeigt])
    }

    /// Ein ✓ im Kopf hat keinen Haken: Es geht sofort weiter, aber auch nicht unter dem Finger oder im Hintergrund.
    func testOhneHakenGehtEsSofortWeiter() async throws {
        for (ruhig, davor, danach, haken) in [
            (false, {}, {}, .verpasst),
            (true, {}, {}, .verpasst),
            (false, { self.vorgang.appRuht(true) }, { self.vorgang.appRuht(false) }, .verpasst),
            (true, { self.vorgang.seiteGeht(true) }, { self.vorgang.seiteGeht(false) }, .verpasst),
            (false, { self.vorgang.seiteGeht(true) }, { self.vorgang.vergiss() }, .verlassen),
        ] as [(Bool, () -> Void, () -> Void, Haken)] {
            uhr.ruhig = ruhig
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let (bisher, lauf) = (haptik.count, try starte())
            davor()
            vorgang.gelungen(lauf, ohneHaken: true) { self.gewechselt.append($0) }
            danach()
            XCTAssertEqual(gewechselt, [haken])
            for _ in 1...3 { await uhr.vor(1000) }
            XCTAssertEqual(gewechselt, [haken])
            XCTAssertEqual(haptik.count, bisher + 1)
        }
        (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
        let lauf = try starte()
        vorgang.seiteGeht(true)
        vorgang.gelungen(lauf, ohneHaken: true) { self.gewechselt.append($0) }
        for _ in 1...3 { await uhr.vor(1000) }
        XCTAssertEqual(gewechselt, [], "Unter dem Finger wechselt nichts.")
    }

    /// Eine Absage, waehrend die Seite hinausgleitet, ginge mit ihr verloren: Sie gehoert auf die Seite dahinter.
    func testAbsageWaehrendDieSeiteGeht() async throws {
        let lauf = try starte()
        vorgang.seiteGeht(true)
        XCTAssertFalse(vorgang.gescheitert(lauf, nein, dahinter: true))
        XCTAssertEqual(haptik, [], "Das macht die Seite dahinter.")
        vorgang.seiteGeht(false)
        XCTAssertEqual(vorgang.fehler, nein, "Bleibt sie doch, steht der Grund auch am Knopf.")
        XCTAssertFalse(vorgang.gesperrt)

        // Dahinter ist kein Platz fuer den Grund, etwa bei "Passwort vergessen": Er steht hier, falls die Seite bleibt.
        vorgang = Vorgang(uhr: uhr.uhr)
        let zweiter = try starte()
        vorgang.seiteGeht(true)
        XCTAssertTrue(vorgang.gescheitert(zweiter, nein))
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(angesagt, [nein.text])
    }

    /// Ein anderer Tab liegt davor: Der Versuch gehoert weiter zur Seite und bleibt gesperrt. Den Haken saehe niemand, also ohne ihn weiter.
    func testAndererTabDavor() async throws {
        for (imWechsel, ruhig) in [(false, false), (true, false), (true, true)] {
            uhr.ruhig = ruhig
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let lauf = try starte()
            andererTab {
                if imWechsel { gelungen(lauf) }
                XCTAssertEqual(gewechselt, [], "Die Leiste kaeme noch in der alten Seite und spraeche zweimal.")
            }
            XCTAssertNil(vorgang.starte())
            if !imWechsel {
                await uhr.vor(300)
                XCTAssertEqual(angesagt, [], "Im anderen Tab laedt nichts.")
                gelungen(lauf)
            }
            XCTAssertEqual(gewechselt, [.verpasst])
        }
        uhr.ruhig = false
        XCTAssertEqual(haptik, [.success, .success, .success])

        // Rechtzeitig zurueck: wie sonst. Und noch einmal weg, solange der Haken steht.
        for wieder in [false, true] {
            (vorgang, gewechselt) = (Vorgang(uhr: uhr.uhr), [])
            let lauf = try starte()
            andererTab()
            vorgang.seiteGeht(false)
            gelungen(lauf)
            await uhr.vor(340)
            XCTAssertEqual(gewechselt, [])
            if wieder { andererTab() }
            XCTAssertEqual(gewechselt, wieder ? [.gezeigt] : [], "Im anderen Tab wartet der Wechsel nicht.")
            await uhr.vor(240)
            XCTAssertEqual(gewechselt, [.gezeigt])
        }
        XCTAssertEqual(haptik, [.success, .success, .success, .success, .success])
    }

    /// Eine Absage gehoert auch hinter dem anderen Tab zur Seite. Der Grund bleibt dort stehen, vorgelesen wird er einmal.
    func testAbsageHinterDemAnderenTab() async throws {
        for imWechsel in [false, true] {
            let (lauf, bisher) = (try starte(), angesagt.count)
            andererTab { if imWechsel { XCTAssertTrue(vorgang.gescheitert(lauf, nein, dahinter: true)) } }
            if !imWechsel { XCTAssertTrue(vorgang.gescheitert(lauf, nein, dahinter: true)) }
            XCTAssertEqual(angesagt.count, bisher, "Im anderen Tab steht davon nichts.")
            for _ in 1...2 { vorgang.seiteGeht(false) }
            XCTAssertEqual(vorgang.fehler, nein)
            XCTAssertEqual(angesagt.count, bisher + 1)
            andererTab()
            vorgang.seiteGeht(false)
            XCTAssertEqual(vorgang.fehler, nein)
            XCTAssertEqual(angesagt.count, bisher + 1)
        }

        // Im roten Kreis gegangen: vorgelesen ist der Grund schon, gelesen noch nicht.
        XCTAssertTrue(vorgang.gescheitert(try starte(), nein))
        andererTab()
        await uhr.vor(220)
        vorgang.seiteGeht(false)
        XCTAssertEqual(vorgang.fehler, nein)
        XCTAssertEqual(angesagt, [nein.text, nein.text, nein.text])
        XCTAssertEqual(haptik, [.error, .error, .error])
    }

    /// Eigene Bestaetigungsseite: weiter ohne Kreis.
    func testSofortWeiter() async throws {
        let lauf = try starte()
        await uhr.vor(300)
        XCTAssertTrue(vorgang.sofortGelungen(lauf, meldung: "Unterwegs."))
        XCTAssertEqual(vorgang.phase, .ruhe)
        XCTAssertFalse(vorgang.sofortGelungen(lauf, meldung: "Unterwegs."))
        XCTAssertEqual(angesagt, ["Wird geladen", "Unterwegs."])
        XCTAssertEqual(haptik, [.success])
    }

    /// Die Seite dahinter wiederholt den Haken nicht, liest ihn aber vor. Hat ihn niemand gesehen, sagt sie es selbst.
    func testWasDieSeiteDahinterSagt() {
        XCTAssertNil(Haken.gezeigt.leiste("Gespeichert."))
        XCTAssertEqual(angesagt, ["Gespeichert."])
        XCTAssertEqual(Haken.verpasst.leiste("Gespeichert."), "Gespeichert.")
        XCTAssertEqual(angesagt, ["Gespeichert."], "Die Leiste liest sich selbst vor.")
    }

    /// Ein anderes Feld raeumt den Grund nicht weg, auch nicht, wenn es sich noch waehrend des Versuchs aendert.
    func testGrundGehoertZumFeld() async throws {
        let amFeld = Fehlschlag(text: "Zu kurz.", feld: "a")
        var lauf = try starte()
        vorgang.eingabeGeaendert("b")
        vorgang.gescheitert(lauf, amFeld)
        await uhr.vor(220)
        vorgang.eingabeGeaendert("b")
        XCTAssertEqual(vorgang.feldfehler("a"), "Zu kurz.")
        vorgang.eingabeGeaendert("a")
        XCTAssertNil(vorgang.fehler)

        lauf = try starte()
        vorgang.eingabeGeaendert("a")
        vorgang.gescheitert(lauf, amFeld)
        await uhr.vor(220)
        XCTAssertNil(vorgang.fehler)
        XCTAssertEqual(haptik, [.error])

        vorgang.gescheitert(try starte(), nein)
        await uhr.vor(220)
        vorgang.eingabeGeaendert("b")
        XCTAssertNil(vorgang.fehler, "Ohne Feld gilt der Grund der ganzen Eingabe.")
    }

    func testFehlerHaeltDenBalkenAnUndZeigtDanachDenGrund() async throws {
        let lauf = try starte()
        await uhr.vor(1000)
        await uhr.vor(700)
        let bisher = vorgang.anteil
        vorgang.gescheitert(lauf, nein)
        XCTAssertFalse(vorgang.laeuft, "Sofort wieder frei.")
        await uhr.vor(219)
        XCTAssertEqual(vorgang.phase, .gescheitert)
        XCTAssertEqual(vorgang.anteil, bisher)
        XCTAssertNil(vorgang.fehler)
        await uhr.vor(1)
        XCTAssertEqual(vorgang.phase, .ruhe)
        XCTAssertEqual(vorgang.fehler, nein)
        XCTAssertEqual(angesagt, ["Wird geladen", nein.text])
        XCTAssertEqual(haptik, [.error])
    }

    func testZweiterFehlerErsetztDenErsten() async throws {
        vorgang.gescheitert(try starte(), nein)
        await uhr.vor(220)
        let lauf = try starte()
        XCTAssertEqual(vorgang.fehler, nein, "Beim neuen Versuch bleibt der Platz stehen.")
        vorgang.gescheitert(lauf, stille)
        XCTAssertEqual(vorgang.fehler, nein)
        await uhr.vor(220)
        XCTAssertEqual(vorgang.fehler, stille)
        gelungen(try starte())
        XCTAssertNil(vorgang.fehler)
        XCTAssertEqual(angesagt, [nein.text, stille.text])
        XCTAssertEqual(haptik, [.error, .error])
    }

    func testTippInJederPhase() async throws {
        var lauf = try starte()
        XCTAssertNil(vorgang.starte(), "Gesperrt, noch bevor etwas zu sehen ist.")
        await uhr.vor(300)
        XCTAssertNil(vorgang.starte(), "Gesperrt, solange der Balken laeuft.")

        vorgang.gescheitert(lauf, nein)
        await uhr.vor(100)
        lauf = try starte()
        await uhr.vor(200)
        XCTAssertEqual(vorgang.phase, .gestartet, "Der rote Kreis ist mit dem neuen Versuch zu Ende.")
        XCTAssertEqual(vorgang.bild, 1, "Auch seine Bewegung.")
        XCTAssertNil(vorgang.fehler, "Und sein Grund kommt nicht nach.")

        await uhr.vor(100)
        XCTAssertEqual(vorgang.phase, .laden)
        gelungen(lauf)
        XCTAssertNil(vorgang.starte(), "Gesperrt im Kreis.")
        await uhr.vor(340)
        XCTAssertNil(vorgang.starte(), "Und im Haken.")
    }

    /// Taete ein zweiter Versuch vielleicht etwas doppelt, zaehlt ein Tipp erst, wenn der Grund aufgeklappt ist und dann
    /// 400 ms dastand. Wo Wiederholen sicher ist, bleibt es bei `testTippInJederPhase`.
    func testUnklarerAusgangWillGelesenSein() async throws {
        for offen in [offen, Fehlschlag(text: offen.text, feld: Fehlschlag.unten, ohneAntwort: true)] {
            vorgang = Vorgang(uhr: uhr.uhr)
            let (gehoert, gespuert) = (angesagt.count, haptik.count)
            vorgang.gescheitert(try starte(), offen)
            XCTAssertFalse(vorgang.gesperrt, "Eingaben und Schliessen sind sofort wieder frei.")
            await uhr.vor(219)
            XCTAssertNil(vorgang.starte(), "Im roten Kreis steht der Grund noch nicht da.")
            await uhr.vor(1)
            XCTAssertEqual(vorgang.fehler, offen)
            vorgang.eingabeGeaendert()
            XCTAssertEqual(vorgang.fehler, offen, "Das hat noch niemand gelesen.")
            await uhr.vor(320)
            XCTAssertNil(vorgang.starte(), "Erst jetzt ist er ganz aufgeklappt.")
            await uhr.vor(399)
            XCTAssertNil(vorgang.starte())
            await uhr.vor(1)
            XCTAssertNotNil(vorgang.starte())
            XCTAssertEqual(angesagt.dropFirst(gehoert), [offen.text])
            XCTAssertEqual(haptik.dropFirst(gespuert), [.error])
        }

        // Am Feld und bei einem Nein weiss man, dass nichts ankam.
        for klar in [nein, stille, Fehlschlag(text: "Ungültig.", feld: "iban", ohneAntwort: true)] {
            vorgang = Vorgang(uhr: uhr.uhr)
            vorgang.gescheitert(try starte(), klar)
            XCTAssertNotNil(vorgang.starte(), klar.text)
        }
    }

    /// Der Knopf heisst danach anders: Ein zweiter Tipp gilt noch dem davor. Kein Ergebnis, also weder Haptik noch Grund.
    func testUmbenannterKnopfWillGelesenSein() async throws {
        vorgang.gescheitert(try starte(), nein)
        await uhr.vor(220)
        await uhr.vor(1000)
        let (gesagt, gespuert) = (angesagt, haptik)
        let lauf = try starte()
        XCTAssertTrue(vorgang.umbenannt(lauf))
        XCTAssertEqual(vorgang.phase, .ruhe)
        XCTAssertNil(vorgang.fehler)
        XCTAssertFalse(vorgang.gesperrt, "Eingaben und Schliessen sind sofort wieder frei.")
        await uhr.vor(399)
        XCTAssertNil(vorgang.starte())
        await uhr.vor(1)
        XCTAssertEqual(angesagt, gesagt)
        XCTAssertEqual(haptik, gespuert)
        _ = try starte()
        XCTAssertFalse(vorgang.umbenannt(lauf), "Eine alte Antwort zaehlt nicht.")
        XCTAssertTrue(vorgang.laeuft)
    }

    /// Steht am Knopf schon ein Grund, wechselt nur der Text. Bei "Bewegung reduzieren" blendet er kuerzer ein, als er aufklappt.
    func testLesezeitBeginntWennDerGrundGanzDasteht() async throws {
        let amFeld = Fehlschlag(text: "Ungültig.", feld: "iban")
        for (davor, ruhig, bisErDasteht) in [(nil, false, 320), (amFeld, false, 320), (nein, false, 0), (nil, true, 120), (nein, true, 0)] {
            let fall = "\(davor?.text ?? "Nichts") davor, ruhig: \(ruhig)"
            uhr.ruhig = ruhig
            vorgang = Vorgang(uhr: uhr.uhr)
            if let davor {
                vorgang.gescheitert(try starte(), davor)
                await uhr.vor(220)
                await uhr.vor(1000)
            }
            vorgang.gescheitert(try starte(), offen)
            await uhr.vor(220)
            XCTAssertEqual(vorgang.fehler, offen, fall)
            if bisErDasteht > 0 { await uhr.vor(bisErDasteht) }
            await uhr.vor(399)
            XCTAssertNil(vorgang.starte(), fall)
            await uhr.vor(1)
            XCTAssertNotNil(vorgang.starte(), fall)
        }
    }

    /// Gelesen wird nur, wo jemand hinsieht: Hinter einem anderen Tab, unter dem Finger und im Hintergrund zaehlt die Zeit nicht.
    /// Stand der Grund davor noch nicht ganz da, klappt er danach vielleicht erst auf.
    func testLesezeitNurImVordergrund() async throws {
        let wege: [(String, weg: () -> Void, zurueck: () -> Void)] = [
            ("Tab", { self.andererTab() }, { self.vorgang.seiteGeht(false) }),
            ("Finger", { self.vorgang.seiteGeht(true) }, { self.vorgang.seiteGeht(false) }),
            ("App", { self.vorgang.appRuht(true) }, { self.vorgang.appRuht(false) }),
        ]
        for (name, weg, zurueck) in wege {
            // Im roten Kreis, beim Aufklappen, und als der Grund schon 300 ms dastand.
            for (bisher, bisErDasteht) in [([100], 320), ([220, 100], 320), ([220, 320, 300], 0)] {
                vorgang = Vorgang(uhr: uhr.uhr)
                vorgang.gescheitert(try starte(), offen)
                for ms in bisher { await uhr.vor(ms) }
                weg()
                for _ in 0..<3 { await uhr.vor(2000) }
                XCTAssertNil(vorgang.starte(), "\(name) \(bisher)")
                zurueck()
                if bisErDasteht > 0 { await uhr.vor(bisErDasteht) }
                await uhr.vor(399)
                XCTAssertNil(vorgang.starte(), "\(name) \(bisher)")
                await uhr.vor(1)
                XCTAssertNotNil(vorgang.starte(), "\(name) \(bisher)")
            }
        }
    }

    /// Kam die Antwort erst, als niemand hinsah, beginnt die Zeit mit dem Grund beim Wiederkommen.
    func testLesezeitNachDemWiederkommen() async throws {
        var lauf = try starte()
        andererTab()
        vorgang.gescheitert(lauf, offen)
        await uhr.vor(5000)
        XCTAssertNil(vorgang.starte())
        vorgang.seiteGeht(false)
        await uhr.vor(320)
        await uhr.vor(399)
        XCTAssertNil(vorgang.starte())
        await uhr.vor(1)

        // Hier steht der alte Grund noch da.
        lauf = try starte()
        vorgang.appRuht(true)
        vorgang.gescheitert(lauf, offen)
        await uhr.vor(5000)
        vorgang.appRuht(false)
        await uhr.vor(220)
        await uhr.vor(399)
        XCTAssertNil(vorgang.starte())
        await uhr.vor(1)
        XCTAssertNotNil(vorgang.starte())

        // Von vorn begonnen, etwa mit einem neuen Link: Da gibt es nichts mehr zu lesen.
        vorgang = Vorgang(uhr: uhr.uhr)
        vorgang.gescheitert(try starte(), offen)
        vorgang.vergiss()
        XCTAssertNotNil(vorgang.starte())
    }

    /// Ein frisches Bild zeigte bei einem Feldfehler sofort den Kreis. Es braucht nur, wer in die Bewegung tippt.
    func testAusDerRuheDasselbeBild() async throws {
        vorgang.gescheitert(try starte(), nein)
        await uhr.vor(539)
        vorgang.gescheitert(try starte(), nein)
        XCTAssertEqual(vorgang.bild, 1, "Noch auf dem Weg zurueck.")
        await uhr.vor(540)
        vorgang.gescheitert(try starte(), nein)
        XCTAssertEqual(vorgang.bild, 1)
    }

    func testAlteAntwortZaehltNicht() async throws {
        let alt = try starte()
        vorgang.vergiss()
        XCTAssertFalse(vorgang.laeuft)
        XCTAssertNotNil(vorgang.starte())
        XCTAssertFalse(vorgang.gescheitert(alt, nein), "Der Aufrufer sagt es dann auf der Seite dahinter.")
        await uhr.vor(300)
        XCTAssertEqual(vorgang.phase, .laden, "Der neue Versuch laeuft weiter.")
        XCTAssertEqual(angesagt, ["Wird geladen"])
        XCTAssertEqual(haptik, [])
    }

    /// Ein Nein gilt der alten Eingabe. Eine fehlende Antwort bleibt wichtig: Die Aktion kann angekommen sein.
    func testEingabeInzwischenGeaendert() async throws {
        var lauf = try starte()
        vorgang.eingabeGeaendert()
        vorgang.gescheitert(lauf, nein)
        await uhr.vor(220)
        XCTAssertNil(vorgang.fehler)
        XCTAssertEqual(vorgang.phase, .ruhe)
        XCTAssertEqual(angesagt, [])

        lauf = try starte()
        vorgang.eingabeGeaendert()
        vorgang.gescheitert(lauf, stille)
        await uhr.vor(220)
        XCTAssertEqual(vorgang.fehler, stille)
        vorgang.eingabeGeaendert()
        XCTAssertNil(vorgang.fehler, "Korrigiert.")

        vorgang.gescheitert(try starte(), nein)
        vorgang.eingabeGeaendert()
        await uhr.vor(220)
        XCTAssertNil(vorgang.fehler, "Noch im roten Kreis korrigiert.")
    }

    // MARK: Bild

    func testBalkenVonLinks() async throws {
        await zeigeKnopf()
        let ruhe = try streifen()
        _ = try starte()
        await uhr.vor(300)
        await uhr.vor(970)
        await buehne.atme(0.4)
        // Halb voll: links die normale Farbe, rechts mit 30 % Schwarz.
        XCTAssertEqual(vorgang.anteil, 0.48, accuracy: 0.01)
        let halb = try streifen()
        XCTAssertEqual(halb.links, ruhe.links, accuracy: 0.03)
        XCTAssertEqual(halb.rechts, ruhe.rechts * 0.7, accuracy: 0.03)
    }

    /// Mit "Bewegung reduzieren" wird der Knopf rot, behaelt aber seine Form.
    func testKreisNurMitBewegung() async throws {
        for ruhig in [false, true] {
            vorgang = Vorgang(uhr: uhr.uhr)
            await zeigeKnopf(ruhig: ruhig)
            vorgang.gescheitert(try starte(), nein)
            await buehne.atme(0.5)
            let rot = try streifen()
            XCTAssertEqual(rot.links, ruhig ? rot.mitte : 1, accuracy: 0.03, "Bewegung reduzieren: \(ruhig)")
            await uhr.vor(220)
            await buehne.atme(0.6)
            let danach = try streifen()
            XCTAssertLessThan(danach.links, 0.9, "Wieder ganz da.")
            XCTAssertNotEqual(danach.links, rot.links, accuracy: 0.1)
        }
    }

    /// Gelungen: gruener Kreis, dann der Haken. Ohne Bewegung ist beides sofort fertig, und der Knopf dahinter weg.
    func testGruenerKreisMitHaken() async throws {
        for ruhig in [false, true] {
            vorgang = Vorgang(uhr: uhr.uhr)
            uhr.ruhig = ruhig
            await zeigeKnopf(ruhig: ruhig)
            gelungen(try starte())
            await buehne.atme(0.6)
            let kreis = try hakenbild()
            XCTAssertGreaterThan(kreis.aussen, 0.97, "Links und rechts ist nur noch der Hintergrund.")
            XCTAssertTrue(kreis.gruen, "Nicht blau oder rot.")
            XCTAssertEqual(kreis.haken > 40, ruhig, "Der Haken kommt nach dem Kreis.")
            await uhr.vor(340)
            await buehne.atme(0.5)
            XCTAssertGreaterThan(try hakenbild().haken, 40)
            XCTAssertEqual(buehne.texte(), ["Speichern"], "Der Name bleibt, das Zeichen wird nicht vorgelesen.")
            haengeAn(buehne.bild(), name: "vorgang-haken-\(ruhig ? "ruhig" : "bewegt")")
            await uhr.vor(240)
        }
    }

    func testNameInJederPhase() async throws {
        await zeigeKnopf()
        func name() -> [String] { buehne.texte() }
        let lauf = try starte()
        await uhr.vor(300)
        await buehne.atme()
        XCTAssertEqual(name(), ["Speichern"])
        vorgang.gescheitert(lauf, stille)
        await buehne.atme()
        XCTAssertEqual(name(), ["Speichern"], "Das Ausrufezeichen wird nicht vorgelesen.")
        await uhr.vor(220)
        await buehne.atme()
        XCTAssertEqual(name(), ["Erneut versuchen"])
        gelungen(try starte())
        await buehne.atme()
        XCTAssertEqual(name(), ["Erneut versuchen"], "Der Name wechselt nicht unter dem Finger, auch nicht im Kreis.")
        await uhr.vor(340)
        await uhr.vor(240)
    }

    /// Wird die Ansicht neu gebaut, spielt nichts ein zweites Mal.
    func testNeuaufbauWiederholtNichts() async throws {
        vorgang.gescheitert(try starte(), nein)
        for _ in 1...2 {
            await zeigeKnopf()
            await uhr.vor(220)
        }
        XCTAssertEqual(angesagt, [nein.text])
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(vorgang.fehler, nein)
    }

    // MARK: Platz

    /// Feste Leiste: Knopf und Felder bleiben stehen, der Grund klappt darueber auf.
    func testLeisteWaechstNachOben() async throws {
        let a = Attrappe()
        a.setze("/auth/v1/recover", .netzfehler(.timedOut))
        buehne.zeige(PasswortVergessenBildschirm(email: "mitglied@tcm.local") {}.environment(a.sitzung(.keine)))
        await buehne.warteAuf(["Link anfordern"])
        await buehne.atme(0.3)
        let (knopf, feld) = (try lage("Link anfordern"), try lage("E-Mail"))
        XCTAssertTrue(buehne.tippe("Link anfordern"))
        let fehlt = await buehne.warteAuf([PasswortTexte.linkOhneAntwort])
        XCTAssertEqual(fehlt, [])
        await buehne.atme(0.5)
        XCTAssertEqual(try lage("Link anfordern"), knopf)
        XCTAssertEqual(try lage("E-Mail"), feld)
        XCTAssertLessThanOrEqual(try lage(PasswortTexte.linkOhneAntwort).maxY, knopf.minY)
        haengeAn(buehne.bild(), name: "vorgang-leiste")
    }

    /// Im Inhalt: Alles bis zum Knopf bleibt stehen, nur was folgt, rutscht um die Hoehe des Grundes.
    func testNurDerFolgendeInhaltVerschiebtSich() async throws {
        let a = Attrappe()
        a.setze("/auth/v1/token", .authFehler("invalid_credentials", "Invalid login credentials", status: 400))
        buehne.zeige(AnmeldenBildschirm().environment(a.sitzung(.keine)))
        await buehne.warteAuf(["Anmelden", "Antrag stellen"])
        await buehne.atme(0.3)
        let fest = ["E-Mail", "Passwort", "Passwort vergessen?", "Anmelden"]
        let vorher = try fest.map(lage), folgt = try lage("Antrag stellen")
        XCTAssertTrue(buehne.tippe("Anmelden"))
        await buehne.warteAuf([Anmeldefehler.anmeldedatenFalsch])
        await buehne.atme(0.5)
        XCTAssertEqual(try fest.map(lage), vorher)
        let grund = try lage(Anmeldefehler.anmeldedatenFalsch)
        XCTAssertGreaterThanOrEqual(grund.minY, vorher[3].maxY)
        XCTAssertGreaterThanOrEqual(try lage("Antrag stellen").minY - folgt.minY, grund.height)
        haengeAn(buehne.bild(), name: "vorgang-inhalt")
    }

    /// Groesste Schrift: Die Leiste rollt mit, und der Grund ist vom Anfang an zu lesen.
    func testGroessteSchrift() async throws {
        let a = Attrappe()
        a.setze("/auth/v1/user", .netzfehler(.timedOut))
        buehne.zeige(PasswortSetzenBildschirm(zustand: .bereit(konto: nil)).environment(a.sitzung()), schrift: .accessibility5)
        await buehne.warteAuf(["Passwort festlegen"])
        buehne.tippeText("geheim123")
        // Im Testfenster rollt nichts hinter der Tastatur hervor; ob sie da ist, haengt am Simulator.
        buehne.fenster.endEditing(true)
        await buehne.atme(0.5)
        XCTAssertTrue(buehne.tippe("Passwort festlegen"))
        let fehlt = await buehne.warteAuf([PasswortTexte.setzenOhneAntwort])
        XCTAssertEqual(fehlt, [])
        await buehne.atme(1)
        let grund = try lage(PasswortTexte.setzenOhneAntwort)
        XCTAssertGreaterThanOrEqual(grund.minY, buehne.fenster.safeAreaInsets.top)
        XCTAssertLessThan(grund.minY, Buehne.groesse.height * 0.7)
        haengeAn(buehne.bild(), name: "vorgang-groesste-schrift")
    }

    /// Ist wenig Platz, steht der Knopf von Anfang an im Inhalt. Ein Fehler aendert daran nichts, und der Grund ist ganz zu lesen.
    func testLeisteRolltMitBeiWenigPlatz() async throws {
        let lang = Fehlschlag(text: String(repeating: "Das hat leider nicht geklappt. ", count: 5) + "Ende.")
        for (hoehe, fest) in [(300, true), (220, false)] as [(CGFloat, Bool)] {
            vorgang = Vorgang(uhr: uhr.uhr)
            buehne.zeige(
                VorgangSeite(vorgang: vorgang, fuss: GrossKnopf(titel: "Speichern", vorgang: vorgang) {}) { Color.clear.frame(height: 180) }
                    .frame(height: hoehe)
            )
            await buehne.atme(0.3)
            let rollen = try rollflaeche(), sicht = rollen.convert(rollen.bounds, to: nil)
            let vorher = try lage("Speichern")
            XCTAssertEqual(vorher.maxY < sicht.maxY, fest)
            vorgang.gescheitert(try starte(), lang)
            await uhr.vor(220)
            await buehne.atme(0.8)
            let (knopf, grund) = (try lage("Speichern"), try lage(lang.text))
            XCTAssertEqual(grund.maxY <= knopf.minY, fest, "Fest steht der Grund ueber dem Knopf.")
            if fest { XCTAssertEqual(knopf, vorher) }
            XCTAssertLessThanOrEqual(max(grund.maxY, knopf.maxY), sicht.maxY)
            XCTAssertGreaterThanOrEqual(min(grund.minY, knopf.minY), sicht.minY)
            haengeAn(buehne.bild(), name: "vorgang-platz-\(Int(hoehe))")
        }
    }

    /// Am Ende bleibt das Ende zu sehen, und nichts springt, auch wenn der Grund verschwindet. Wer waehrend des roten Kreises wegrollt, wird nicht zurueckgeholt.
    func testNachfuehrenNurOhneEigenesRollen() async throws {
        for gerollt in [false, true] {
            vorgang = Vorgang(uhr: uhr.uhr)
            let rollen = try await zeigeLangeSeite()
            let ende = rollen.contentSize.height
            vorgang.gescheitert(try starte(), nein)
            await buehne.atme()
            if gerollt {
                rollen.contentOffset.y -= 300
                await buehne.atme()
            }
            let vorher = rollen.contentOffset.y
            await uhr.vor(220)
            await buehne.atme(0.6)
            let mehr = rollen.contentSize.height - ende
            XCTAssertGreaterThan(mehr, 20, "Der Grund ist aufgeklappt.")
            XCTAssertEqual(rollen.contentOffset.y, gerollt ? vorher : vorher + mehr, accuracy: 1, "Selbst gerollt: \(gerollt)")
            if gerollt { continue }
            vorgang.eingabeGeaendert()
            await buehne.atme(0.03)
            XCTAssertGreaterThan(rollen.contentOffset.y, vorher + mehr / 2, "Gleitet zurueck, statt zu springen.")
            await buehne.atme(0.8)
            XCTAssertEqual(rollen.contentOffset.y, vorher, accuracy: 1)
            XCTAssertEqual(rollen.contentSize.height, ende, accuracy: 1, "Die Luft unten ist wieder weg.")
        }
    }

    /// Die Seite passt ganz auf den Bildschirm. Zum Nachfuehren braucht sie schon beim roten Kreis Platz, sonst bleibt
    /// der Grund verdeckt (so gesehen auf iOS 26 mit offener Tastatur).
    func testGrundKommtGanzInsBild() async throws {
        let kurz = try await zeigeLangeSeite(dazwischen: 100)
        let unten = kurz.bounds.height - kurz.adjustedContentInset.bottom
        let rollen = try await zeigeLangeSeite(dazwischen: 100 + unten - 10 - (try lage("Speichern").maxY))
        let vorher = rollen.contentSize.height
        vorgang.gescheitert(try starte(), nein)
        await buehne.atme()
        XCTAssertGreaterThan(rollen.contentSize.height, vorher + 300)
        // Wer noch im roten Kreis tippt, faengt von vorn an.
        let lauf = try starte()
        await buehne.atme()
        XCTAssertEqual(rollen.contentSize.height, vorher, accuracy: 1)
        vorgang.gescheitert(lauf, nein)
        await uhr.vor(220)
        await buehne.atme(0.8)
        XCTAssertLessThanOrEqual(try lage(nein.text).maxY, unten)
        XCTAssertLessThan(rollen.contentSize.height, vorher + 60)
    }

    /// Nach einem Fehler auf eine andere Seite und zurueck: Der Grund ist weg, sonst steht alles wie zuvor.
    func testRueckkehrAufDieSeite() async throws {
        struct Huelle: View {
            let weg: Weg
            let vorgang: Vorgang
            var body: some View {
                @Bindable var weg = weg
                NavigationStack {
                    VorgangSeite(vorgang: vorgang, fuss: EmptyView?.none) {
                        Color.clear.frame(height: 1200)
                        MitGrund(vorgang: vorgang) { GrossKnopf(titel: "Speichern", vorgang: vorgang) {} }
                    }
                    .navigationDestination(isPresented: $weg.offen) { Text("Andere Seite") }
                }
            }
        }
        let weg = Weg()
        buehne.zeige(Huelle(weg: weg, vorgang: vorgang))
        await buehne.atme(0.3)
        await buehne.rolle()
        let rollen = try rollflaeche()
        let vorher = (rollen.contentOffset.y, rollen.contentSize.height)
        for imKreis in [true, false] {
            vorgang.gescheitert(try starte(), nein)
            if !imKreis { await uhr.vor(220) }
            await buehne.atme(0.6)
            weg.offen = true
            await buehne.atme(1)
            weg.offen = false
            await buehne.atme(1)
            XCTAssertFalse(buehne.enthaelt(nein.text))
            XCTAssertEqual(rollen.contentOffset.y, vorher.0, accuracy: 1, "Im roten Kreis: \(imKreis)")
            XCTAssertEqual(rollen.contentSize.height, vorher.1, accuracy: 1, "Im roten Kreis: \(imKreis)")
        }
    }

    /// Auch derselbe Feldfehler kommt nach jedem Versuch wieder ins Bild.
    func testFeldfehlerKommtJedesMalInsBild() async throws {
        let rollen = try await zeigeLangeSeite()
        for versuch in 1...2 {
            await buehne.rolle()
            XCTAssertGreaterThan(rollen.contentOffset.y, 300)
            vorgang.gescheitert(try starte(), Fehlschlag(text: "Zu kurz.", feld: "feld"))
            await uhr.vor(220)
            await buehne.atme(0.6)
            XCTAssertLessThan(rollen.contentOffset.y, 100, "Versuch \(versuch)")
        }
    }

    /// Wird es schmal, entfaellt erst das Symbol, dann der lange Name. Hoeher wird der Knopf dadurch nie.
    func testNameZumWiederholenPasstInDenKnopf() async throws {
        vorgang.gescheitert(try starte(), stille)
        await uhr.vor(220)
        for (breite, schrift, name) in [
            (240, .large, "Erneut versuchen"), (150, .large, "Noch einmal"), (110, .large, "Sichern"),
            (350, .accessibility5, "Noch einmal"), (250, .accessibility5, "Sichern"),
        ] as [(CGFloat, DynamicTypeSize, String)] {
            buehne.zeige(GrossKnopf(titel: "Sichern", vorgang: vorgang) {}.frame(width: breite), schrift: schrift)
            await buehne.atme(0.3)
            XCTAssertEqual(buehne.texte(), [name], "\(breite) breit, \(schrift)")
            let hoehe = try lage(name).height
            buehne.zeige(GrossKnopf(titel: "Sichern", vorgang: Vorgang()) {}.frame(width: breite), schrift: schrift)
            await buehne.atme(0.3)
            XCTAssertEqual(try lage("Sichern").height, hoehe, "\(breite) breit, \(schrift)")
        }
    }

    // MARK: Aktion

    /// Die Bestaetigung nennt die Adresse, an die der Link ging, auch wenn im Feld inzwischen eine andere steht.
    func testBestaetigungNenntDieAbgeschickteAdresse() async throws {
        let a = Attrappe()
        a.setze("/auth/v1/recover", .spaeter("{}", nach: 0.5))
        buehne.zeige(PasswortVergessenBildschirm(email: "mitglied@tcm.local") {}.environment(a.sitzung(.keine)))
        await buehne.warteAuf(["Link anfordern"])
        XCTAssertTrue(buehne.tippe("Link anfordern"))
        buehne.tippeText("x")
        let fehlt = await buehne.warteAuf([PasswortTexte.postfachTitel])
        XCTAssertEqual(fehlt, [])
        XCTAssertEqual(a.anfragen.last?.text("email"), "mitglied@tcm.local")
        XCTAssertTrue(buehne.enthaelt("Wenn es zu mitglied@tcm.local ein Konto gibt"), "\(buehne.texte())")
    }

    /// Doppeltipp, Nachtippen und Ausloesen mit VoiceOver ergeben zusammen eine Anfrage.
    func testEineAnfrageJeVersuch() async throws {
        let a = Attrappe()
        a.setze("/auth/v1/token", .spaeter(#"{"code":"invalid_credentials","message":"Invalid login credentials"}"#, status: 400, nach: 0.6))
        buehne.zeige(AnmeldenBildschirm().environment(a.sitzung(.keine)))
        await buehne.warteAuf(["Anmelden"])
        await buehne.atme(0.3)
        for runde in 1...2 {
            let knopf = try lage("Anmelden")
            for _ in 1...3 {
                let finger = try Finger(auf: CGPoint(x: knopf.midX, y: knopf.midY), in: buehne.fenster)
                await buehne.atme(0.03)
                try finger.hoch()
                await buehne.atme(0.03)
            }
            buehne.tippe("Anmelden")
            await buehne.warte { self.angesagt.count == 2 * runde }
            XCTAssertEqual(a.anfragen.count, runde)
            XCTAssertEqual(haptik.count, runde)
            await buehne.atme(0.7)
        }
        XCTAssertEqual(angesagt, ["Wird geladen", Anmeldefehler.anmeldedatenFalsch, "Wird geladen", Anmeldefehler.anmeldedatenFalsch])
    }

    /// Ohne Antwort darf nur die Anmeldung zum Wiederholen einladen.
    func testErneutVersuchenNurBeimAnmelden() async {
        let a = Attrappe()
        a.setzeFuerAlle { _ in .netzfehler(.timedOut) }
        buehne.zeige(AnmeldenBildschirm().environment(a.sitzung(.keine)))
        await buehne.warteAuf(["Anmelden"])
        XCTAssertTrue(buehne.tippe("Anmelden"))
        var fehlt = await buehne.warteAuf([Anmeldefehler.verbindung, "Erneut versuchen"])
        XCTAssertEqual(fehlt, [])
        a.setzeFuerAlle { _ in .json("<html>Too many requests</html>", status: 429) }
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        fehlt = await buehne.warteAuf([Anmeldefehler.zuVieleVersuche])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"), "Der Grund sagt: warten.")
        a.setzeFuerAlle { _ in .netzfehler(.timedOut) }

        buehne.zeige(PasswortSetzenBildschirm(zustand: .bereit(konto: nil)).environment(a.sitzung()))
        await buehne.warteAuf(["Passwort festlegen"])
        buehne.tippeText("geheim123")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Passwort festlegen"))
        fehlt = await buehne.warteAuf([PasswortTexte.setzenOhneAntwort, "Passwort festlegen"])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
    }

    /// Hat nicht Auth geantwortet, ist offen, ob eine Mail rausging. Sagt Auth nein, verraet die App es nicht: Das Nein gibt es nur zu bekannten Adressen.
    func testPostfachSeiteNurNachAuth() async {
        let a = Attrappe()
        for (antwort, erwartet) in [
            (.json("<html>Forbidden</html>", status: 403), PasswortTexte.linkOhneAntwort),
            (.json("<html>Too many requests</html>", status: 429), PasswortTexte.linkOhneAntwort),
            (.authFehler("over_email_send_rate_limit", "Email rate limit exceeded", status: 429), PasswortTexte.postfachTitel),
            (.authFehler("user_not_found", "User not found", status: 404), PasswortTexte.postfachTitel),
        ] as [(Attrappe.Antwort, String)] {
            a.setze("/auth/v1/recover", antwort)
            buehne.zeige(PasswortVergessenBildschirm(email: "mitglied@tcm.local") {}.environment(a.sitzung(.keine)))
            await buehne.warteAuf(["Link anfordern"])
            XCTAssertTrue(buehne.tippe("Link anfordern"))
            let fehlt = await buehne.warteAuf([erwartet])
            XCTAssertEqual(fehlt, [], "\(antwort)")
            XCTAssertEqual(buehne.enthaelt(PasswortTexte.postfachTitel), erwartet == PasswortTexte.postfachTitel, "\(antwort)")
        }
    }

    /// "Zu kurz" haengt nicht an der Wiederholung: Wer sie noch im roten Kreis aendert, sieht den Grund trotzdem.
    func testZuKurzBleibtBeiGeaenderterWiederholung() async throws {
        buehne.zeige(PasswortSetzenBildschirm(zustand: .bereit(konto: nil)).environment(Attrappe().sitzung()))
        await buehne.warteAuf(["Passwort festlegen"])
        buehne.tippeText("kurz")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Passwort festlegen"))
        XCTAssertFalse(buehne.enthaelt(PasswortTexte.zuKurz), "Noch im roten Kreis.")
        try XCTUnwrap(buehne.aktivesFeld).insertText("x")
        await buehne.atme(0.8)
        XCTAssertTrue(buehne.enthaelt(PasswortTexte.zuKurz), "\(buehne.texte())")
    }

    // MARK: Hilfen

    private func zeigeKnopf(ruhig: Bool = false) async {
        buehne.zeige(
            GrossKnopf(titel: "Speichern", vorgang: vorgang) {}
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
                .ignoresSafeArea()
                .environment(\._accessibilityReduceMotion, ruhig)
        )
        await buehne.atme(0.2)
    }

    /// Feld ganz oben, Knopf ganz unten, dazwischen sonst mehr als ein Bildschirm. Steht dann am Ende.
    private func zeigeLangeSeite(dazwischen: CGFloat = 1200) async throws -> UIScrollView {
        buehne.zeige(VorgangSeite(vorgang: vorgang, fuss: EmptyView?.none) {
            Text("Feld").id("feld")
            Color.clear.frame(height: dazwischen)
            MitGrund(vorgang: vorgang) { GrossKnopf(titel: "Speichern", vorgang: vorgang) {} }
        })
        await buehne.atme(0.3)
        if dazwischen > 1000 { await buehne.rolle() }
        return try rollflaeche()
    }

    private func rollflaeche() throws -> UIScrollView {
        func suche(_ v: UIView) -> UIScrollView? { v as? UIScrollView ?? v.subviews.lazy.compactMap(suche).first }
        return try XCTUnwrap(suche(buehne.fenster))
    }

    /// Rotanteil links und rechts im Knopf und ueber dem Text in der Mitte.
    private func streifen() throws -> (links: Double, mitte: Double, rechts: Double) {
        let bild = try Pixel(buehne.bild())
        let mitte = bild.hoehe / 2
        return (bild.rot(110, mitte), bild.rot(bild.breite / 2, mitte - 40), bild.rot(bild.breite - 110, mitte))
    }

    /// Aussen neben dem Kreis, ob sein Rand gruen ist und wie viele weisse Punkte darin liegen.
    private func hakenbild() throws -> (aussen: Double, gruen: Bool, haken: Int) {
        let bild = try Pixel(buehne.bild())
        let (x, y) = (bild.breite / 2, bild.hoehe / 2)
        let weiss = (-24...24).flatMap { dx in (-24...24).filter { bild.rot(x + dx, y + $0) > 0.9 } }.count
        let gruen = bild.gruen(x, y - 44) > max(bild.rot(x, y - 44), bild.blau(x, y - 44)) + 0.1
        return (min(bild.rot(110, y), bild.rot(bild.breite - 110, y)), gruen, weiss)
    }

    private func lage(_ name: String) throws -> CGRect {
        let knoten = try XCTUnwrap(buehne.knoten().last { $0.label == name }, "\(name) fehlt in \(buehne.texte())")
        return knoten.objekt.accessibilityFrame.integral
    }
}

@MainActor @Observable
private final class Weg {
    var offen = false
}
