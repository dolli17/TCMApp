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

    // MARK: Aktion

    /// Doppeltipp, Nachtippen und die Taste der Tastatur loesen zusammen eine Anfrage aus.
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
