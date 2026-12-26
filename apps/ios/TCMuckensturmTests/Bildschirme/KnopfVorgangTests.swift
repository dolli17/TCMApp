import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Knoepfe beim Laden und mit Ergebnis (docs/design/bewegung.md, Abschnitt 3 bis 5).
final class KnopfVorgangTests: BildschirmTestfall {
    private let uhr = Stelluhr()
    private lazy var vorgang = Vorgang(uhr: uhr.uhr)
    private var haptik: [UINotificationFeedbackGenerator.FeedbackType] = []
    private let nein = Fehlschlag(text: "Das geht nicht.")
    private let stille = Fehlschlag(text: "Keine Antwort.", wiederholbar: true, ohneAntwort: true)

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        let vorher = ErgebnisHaptik.senden
        ErgebnisHaptik.senden = { [weak self] in self?.haptik.append($0) }
        addTeardownBlock { @MainActor in ErgebnisHaptik.senden = vorher }
    }

    private func starte() throws -> Int { try XCTUnwrap(vorgang.starte()) }

    // MARK: Ablauf

    func testSchnelleAntwortOhneBalken() async throws {
        let lauf = try starte()
        await uhr.vor(299)
        XCTAssertFalse(vorgang.zeigtBalken)
        XCTAssertTrue(vorgang.gelungen(lauf, meldung: "Gespeichert."))
        XCTAssertEqual(vorgang.phase, .ruhe)
        await uhr.vor(1000)
        XCTAssertFalse(vorgang.zeigtBalken)
        XCTAssertEqual(angesagt, ["Gespeichert."])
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
        XCTAssertTrue(vorgang.gelungen(lauf, meldung: "Gespeichert."))
        XCTAssertFalse(vorgang.laeuft, "Sofort wieder frei.")
        await uhr.vor(90)
        XCTAssertEqual(vorgang.anteil, (bisher + 1) / 2, accuracy: 0.001)
        await uhr.vor(90)
        XCTAssertEqual(vorgang.phase, .ruhe)
        XCTAssertFalse(vorgang.zeigtBalken)
        XCTAssertEqual(angesagt, ["Wird geladen", "Gespeichert."])
        XCTAssertEqual(haptik, [.success])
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
        XCTAssertTrue(vorgang.gelungen(try starte(), meldung: "Gespeichert."))
        XCTAssertNil(vorgang.fehler)
        XCTAssertEqual(angesagt, [nein.text, stille.text, "Gespeichert."])
        XCTAssertEqual(haptik, [.error, .error, .success])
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
        XCTAssertTrue(vorgang.gelungen(lauf, meldung: "Gespeichert."))
        await uhr.vor(100)
        lauf = try starte()
        await uhr.vor(100)
        XCTAssertEqual(vorgang.phase, .gestartet)
        XCTAssertFalse(vorgang.zeigtBalken)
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
        XCTAssertFalse(vorgang.gelungen(alt, meldung: "Gespeichert."), "Der Aufrufer schliesst dann auch nichts.")
        let neu = try starte()
        vorgang.gescheitert(alt, nein)
        await uhr.vor(300)
        XCTAssertEqual(vorgang.phase, .laden, "Der neue Versuch laeuft weiter.")
        XCTAssertTrue(vorgang.gelungen(neu, meldung: "Gespeichert."))
        XCTAssertFalse(vorgang.gelungen(neu, meldung: "Gespeichert."), "Ein Versuch, ein Ergebnis.")
        XCTAssertEqual(angesagt, ["Wird geladen", "Gespeichert."])
        XCTAssertEqual(haptik, [.success])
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
        _ = try starte()
        await buehne.atme()
        XCTAssertEqual(name(), ["Erneut versuchen"], "Der Name wechselt nicht unter dem Finger.")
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

    private func lage(_ name: String) throws -> CGRect {
        let knoten = try XCTUnwrap(buehne.knoten().last { $0.label == name }, "\(name) fehlt in \(buehne.texte())")
        return knoten.objekt.accessibilityFrame.integral
    }
}

@MainActor @Observable
private final class Weg {
    var offen = false
}
