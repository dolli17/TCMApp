import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Getraenke eintragen und zuruecknehmen: Was gebucht, zurueckgenommen oder offen ist, entscheidet das Modell, und das
 * prueft sich ohne Ansicht. Eine Seite baut nur auf, was man sehen muss: In der CI dauert jede fast eine Minute.
 */
final class GetraenkeAblaufTests: PlaetzeTestfall {
    private nonisolated static let nein = Attrappe.Antwort.fehler("P0001", "Gerade nicht verfügbar.")
    private nonisolated static let zuSpaet = Attrappe.Antwort.fehler("P0001", "Zu spät.")
    private static let ohneNetz = DbFehler.verbindungsfehlerText
    private static let pruefe = "Prüfe zuerst deine Entnahmen im laufenden Monat."

    private lazy var theke = Theke(a)
    private lazy var s = a.sitzung()
    private var jetzt: Date { get { theke.jetzt } set { theke.jetzt = newValue } }

    // MARK: - Hilfen

    private func modell(_ korb: Getraenkekorb = [:], frist: Duration = .seconds(60)) async -> GetraenkeZustand {
        _ = theke
        // Auf einem langsamen Rechner sind die fuenf Sekunden der App zu knapp.
        let z = GetraenkeZustand(frist: frist, uhr: { [unowned self] in jetzt })
        await z.laden(s)
        z.korb = korb
        XCTAssertTrue(z.frisch)
        return z
    }

    /// Traegt ein, was im Korb liegt, und wartet auf alle Antworten.
    private func trageEin(_ z: GetraenkeZustand, line: UInt = #line) async {
        z.trageEin(z.auswahl, s)
        await fertig(z, line: line)
    }

    /// Danach ist auch neu geladen oder gescheitert, und jeder Grund steht da und ist gelesen.
    private func fertig(_ z: GetraenkeZustand, gelesen: Bool = true, line: UInt = #line) async {
        XCTAssertTrue(z.laeuft, "nichts unterwegs", line: line)
        // Ein aelteres Laden haelt mancher Test absichtlich fest.
        let aeltere = z.unterwegs
        let da = await warte(hoechstens: 20) { !z.laeuft && z.unterwegs <= aeltere }
        XCTAssertTrue(da, "keine Antwort", line: line)
        if gelesen { for ms in [220, 320, 400] { await uhr.vor(ms) } }
    }

    private func summe(_ z: GetraenkeZustand) -> Int? { z.summe }

    private func gesendet(_ rpc: String) -> [String] { a.aufrufe(rpc).compactMap { $0.text("p_getraenk") ?? $0.text("p_id") } }

    // MARK: - Eintragen

    func testEintragenUndRueckgaengig() async {
        let z = await modell([Theke.still: 2, Theke.schorle: 1])
        // Bestaetigtes zaehlt auch ohne neue Liste.
        a.setze("meine_entnahmen", Theke.gekappt)
        await trageEin(z)
        a.setze("meine_entnahmen") { [theke] _ in theke.liste }
        XCTAssertEqual(z.angebot?.text, "Eingetragen: 2× Wasser still, 1× Apfelschorle.")
        XCTAssertEqual(z.korb, [:])
        XCTAssertEqual(summe(z), 480)
        // Der Takt holt die Liste nach.
        z.takt(s)
        await erreicht("nachgeladen") { z.frisch }
        XCTAssertEqual(summe(z), 480)
        XCTAssertNil(z.eintragen.fehler)
        XCTAssertEqual(z.eintragen.phase, .ruhe)
        XCTAssertEqual(haptik, [.success])

        z.macheRueckgaengig(s)
        await fertig(z)
        XCTAssertNil(z.angebot)
        XCTAssertEqual(z.meldung?.text, "Zurückgenommen.")
        XCTAssertEqual(summe(z), 0)
        XCTAssertEqual(Set(theke.zurueckgenommen), Set(theke.gebucht))
        XCTAssertEqual(haptik, [.success, .success])

        // Nimmt nur der Vorstand etwas zurueck, steht die Bestaetigung ohne „Rückgängig“ da.
        a.setze("getraenkekarte", json: Beispiel.veraendert("getraenkekarte") { $0.map { $0.merging(["storno_minuten": 0]) { $1 } } })
        z.korb = [Theke.still: 1]
        await trageEin(z)
        XCTAssertNil(z.rueckgaengig)
        XCTAssertEqual(z.meldung?.text, "Eingetragen: 1× Wasser still.")
    }

    /// Abgelehntes bleibt im Korb, Gebuchtes nicht. Ist etwas gebucht, steht der Grund sofort da.
    func testNeinBleibtImKorb() async {
        for (teil, text) in [
            (false, "Nicht eingetragen: 1× Wasser still (Gerade nicht verfügbar), 1× Apfelschorle (Gerade nicht verfügbar)."),
            (true, "Nicht eingetragen: 1× Wasser still (Gerade nicht verfügbar). Eingetragen: 1× Apfelschorle."),
        ] {
            let z = await modell([Theke.still: 1, Theke.schorle: 1])
            a.setze("entnahme_buchen") { [theke] in
                teil && $0.text("p_getraenk") == Theke.schorle ? .json("\"\(theke.buche($0))\"") : Self.nein
            }
            z.trageEin(z.auswahl, s)
            await fertig(z, gelesen: false)
            XCTAssertEqual(z.eintragen.phase, teil ? .ruhe : .gescheitert, text)
            XCTAssertEqual(z.eintragen.fehler?.text, teil ? text : nil)
            await uhr.vor(220)
            XCTAssertEqual(z.eintragen.fehler?.text, text)
            XCTAssertEqual(z.korb, teil ? [Theke.still: 1] : [Theke.still: 1, Theke.schorle: 1])
            XCTAssertEqual(z.fehlgeschlagen, Set(z.korb.keys))
            XCTAssertNil(z.angebot)
            XCTAssertFalse(z.eintragen.knopfZu, text)
            // Wer den Korb aendert, braucht den Grund nicht mehr.
            z.aendern(Theke.still, 1)
            XCTAssertNil(z.eintragen.fehler)
        }
    }

    /// Vielleicht schon gebucht: Es verlaesst den Korb, danach geht nichts mehr hinaus, und der Hinweis bleibt, bis jemand
    /// eine Liste gesehen hat, die danach geladen wurde.
    func testOhneAntwortBuchtNichtsZweimal() async {
        for antwort in [Theke.gekappt, Self.html] {
            let z = await modell([Theke.still: 1, Theke.schorle: 1])
            a.setze("entnahme_buchen") { [theke] in theke.buche($0); return antwort }
            // Auch die Liste kommt nicht: Die alte Summe stimmt nicht mehr.
            a.setze("meine_entnahmen", Theke.gekappt)
            let bisher = gesendet("entnahme_buchen").count
            await trageEin(z)
            let offen = "Keine Antwort erhalten. 1× Wasser still ist vielleicht schon eingetragen. \(Self.pruefe)"
            XCTAssertEqual(z.eintragen.fehler, Fehlschlag(text: "\(offen) Nicht eingetragen: 1× Apfelschorle (Nicht gesendet).", ohneAntwort: true, sofort: true))
            XCTAssertEqual(z.korb, [Theke.schorle: 1])
            XCTAssertNil(z.entnahmen)
            XCTAssertNil(z.angebot)
            z.gesehen()
            XCTAssertNotNil(z.eintragen.fehler, "ohne neue Liste gesehen")

            // Etwas anderes geht trotzdem, der Hinweis bleibt dabei stehen.
            a.setze("entnahme_buchen") { [theke] in .json("\"\(theke.buche($0))\"") }
            z.aendern(Theke.schorle, 1)
            XCTAssertNotNil(z.eintragen.fehler)
            await trageEin(z)
            XCTAssertEqual(z.eintragen.fehler?.text, "\(offen) Eingetragen: 2× Apfelschorle.")
            XCTAssertEqual(Array(gesendet("entnahme_buchen").dropFirst(bisher)), [Theke.still, Theke.schorle])
            XCTAssertNil(z.entnahmen)

            a.setze("meine_entnahmen") { [theke] _ in theke.liste }
            await z.laden(s, vonHand: true)
            XCTAssertNotNil(z.eintragen.fehler, "auch wer neu laedt, hat noch nicht nachgesehen")
            z.gesehen()
            XCTAssertNil(z.eintragen.fehler)
        }
    }

    /// Eine Liste, die waehrend des Sendens kommt, kennt die Buchung vielleicht schon: Sie zaehlt nicht doppelt.
    func testListeWaehrendDesSendens() async {
        let z = await modell([Theke.still: 1])
        let antwort = warteschlange("entnahme_buchen", .json("\"\(theke.buche(Theke.still))\""))
        z.trageEin(z.auswahl, s)
        await erreicht("unterwegs") { self.a.aufrufe("entnahme_buchen").count == 1 }
        await z.laden(s)
        XCTAssertEqual(summe(z), 150)
        a.setze("meine_entnahmen", Theke.gekappt)
        antwort.leave()
        await fertig(z)
        XCTAssertNotNil(z.angebot)
        XCTAssertNil(z.entnahmen)
        a.setze("meine_entnahmen") { [theke] _ in theke.liste }
        z.takt(s)
        await erreicht("Summe") { self.summe(z) == 150 }
    }

    /// Der Stand ueberdauert die Ansicht. Frueher ging er mit ihr: Wer waehrend des Sendens den Reiter wechselte und danach
    /// noch einmal tippte, buchte doppelt.
    func testReiterwechselBuchtNichtDoppelt() async {
        _ = theke
        let v = VereinZustand()
        await v.getraenke.laden(s)
        v.getraenke.korb = [Theke.still: 1]
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("entnahme_buchen", .unterwegs(antwort) { [theke] in .json("\"\(theke.buche(Theke.still))\"") })
        v.getraenke.trageEin(v.getraenke.auswahl, s)
        await erreicht("unterwegs") { self.a.aufrufe("entnahme_buchen").count == 1 }
        v.wechsle(zu: .veranstaltungen)
        v.wechsle(zu: .getraenke)
        v.getraenke.trageEin(v.getraenke.auswahl, s)
        antwort.leave()
        await fertig(v.getraenke)
        XCTAssertEqual(a.aufrufe("entnahme_buchen").count, 1)
        XCTAssertEqual(v.getraenke.korb, [:])
        XCTAssertEqual(v.getraenke.angebot?.text, "Eingetragen: 1× Wasser still.")
    }

    // MARK: - Oberflaeche

    /// Verlassen waehrend des Sendens: Beim Wiederkommen steht der Grund da, und er geht, wenn man nachgesehen hat.
    func testWegWaehrendDesSendens() async {
        _ = theke
        let v = VereinZustand()
        buehne.zeige(VereinBildschirm().environment(v).environment(s).environment(\.scenePhase, .active))
        a.setze("entnahme_stornieren", Self.zuSpaet)
        let karte = { self.buehne.enthaelt("Wasser still: eins mehr") }
        await erreicht("Karte", karte)
        XCTAssertTrue(buehne.tippe("Wasser still: eins mehr"))
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("entnahme_buchen", .unterwegs(antwort) { [theke] in theke.buche(Theke.still); return Theke.gekappt })
        await erreicht("Eintragen") { self.buehne.tippe("noch nicht eingetragen. Eintragen", genau: false) }
        await erreicht("unterwegs") { self.a.aufrufe("entnahme_buchen").count == 1 }
        v.wechsle(zu: .veranstaltungen)
        await erreicht("Veranstaltungen") { !karte() }
        // Inzwischen lag die App im Hintergrund, eine Mitteilung brachte sie zurueck.
        v.getraenke.eintragen.appRuht(true)
        v.erinnerung = nil
        v.wechsle(zu: .getraenke)
        await erreicht("Karte danach", karte)
        buehne.tippe("noch nicht eingetragen. Eintragen", genau: false)
        antwort.leave()
        await sieht("Keine Antwort erhalten. 1× Wasser still ist vielleicht schon eingetragen. \(Self.pruefe)")
        XCTAssertEqual(theke.gebucht.count, 1)

        await erreicht("Entnahmen") { self.buehne.tippe("Entnahmen ansehen") }
        await erreicht("Zeile") { self.buehne.tippe("Wasser still zurücknehmen") }
        await uhr.ablauf(220)
        await sieht("Zu spät.")
        await erreicht("nachgesehen") { v.getraenke.eintragen.fehler == nil }
        XCTAssertTrue(buehne.tippe("Zurück"))
        await erreicht("Karte zuletzt", karte)
        XCTAssertFalse(buehne.enthaelt("Keine Antwort erhalten"), "\(buehne.texte())")
    }

    // MARK: - Preis

    func testNurZumPreisAmKnopf() async {
        let teurer = Beispiel.veraendert("getraenkekarte") { $0.map { $0.merging($0["id"] as? String == Theke.still ? ["preis_cent": 200] : [:]) { $1 } } }
        let ohne = Beispiel.gefiltert("getraenkekarte") { $0["id"] as? String != Theke.still }
        let geaendert = "Die Getränkekarte hat sich geändert: jetzt"
        for (karte, grund, erneut) in [
            (.json(teurer), "\(geaendert) \(Geld.formatCents(400)) statt \(Geld.formatCents(300)).", false),
            (.json(ohne), "\(geaendert) \(Geld.formatCents(0)) statt \(Geld.formatCents(300)).", false),
            (Theke.gekappt, Self.ohneNetz, true),
        ] as [(Attrappe.Antwort, String, Bool)] {
            a.setze("getraenkekarte", json: Beispiel.text("getraenkekarte")!)
            let z = await modell([Theke.still: 2])
            a.setze("getraenkekarte", karte)
            z.trageEin(z.auswahl, s)
            let da = await warte(hoechstens: 20) { !z.laeuft }
            XCTAssertTrue(da)
            if erneut { await uhr.vor(220) }
            XCTAssertEqual(z.eintragen.fehler?.text, "Nicht eingetragen: 2× Wasser still. \(grund)")
            XCTAssertEqual(z.eintragen.wiederholen, erneut)
            XCTAssertEqual(z.korb, [Theke.still: 2])
            // Der naechste Tipp gaelte einem anderen Betrag: erst lesen.
            XCTAssertTrue(z.eintragen.knopfZu, grund)
            await uhr.vor(320)
            await uhr.vor(400)
            XCTAssertFalse(z.eintragen.knopfZu, grund)
        }
        XCTAssertEqual(theke.gebucht, [])
    }

    /// Stand ein alter Betrag am Knopf, zaehlt der und nicht, was inzwischen geladen ist.
    func testGeladenerPreisIstNichtDerAmKnopf() async {
        let z = await modell([Theke.still: 1])
        let amKnopf = z.auswahl
        a.setze("getraenkekarte", json: Beispiel.veraendert("getraenkekarte") { $0.map { $0.merging(["preis_cent": 500]) { $1 } } })
        await z.laden(s)
        z.trageEin(amKnopf, s)
        await fertig(z)
        XCTAssertEqual(theke.gebucht, [])
        await trageEin(z)
        XCTAssertEqual(theke.gebucht.count, 1)
    }

    // MARK: - Monat und Reihenfolge

    /// Die Liste gehoert zu dem Monat, in dem sie geholt wurde, auch wenn sie erst danach ankommt.
    func testMonatswechsel() async throws {
        jetzt = try XCTUnwrap(Zeit.datum("2026-12-31T22:59:00Z"))
        theke.buche(Theke.still)
        let z = await modell()
        XCTAssertEqual(summe(z), 150)
        let dezember = warteschlange("meine_entnahmen", theke.liste)
        let karte = warteschlange("getraenkekarte", .json("[]"))
        async let spaet: Void = z.laden(s)
        await erreicht("Dezember unterwegs") { self.a.aufrufe("meine_entnahmen").count == 2 }
        jetzt += 120
        dezember.leave()
        await erreicht("Januar ohne die Summe vom Dezember") { z.entnahmen == nil }
        karte.leave()
        await spaet
        XCTAssertNil(z.entnahmen)
        a.setze("meine_entnahmen", json: "[]")
        z.takt(s)
        await erreicht("Januar") { self.summe(z) == 0 }
    }

    /// Der Takt faengt nicht von vorn an, solange noch geladen wird: Sonst kaeme der Fehler nie.
    func testDerTaktWartetAufDasLaden() async {
        let z = GetraenkeZustand()
        let antwort = warteschlange("meine_entnahmen", Theke.gekappt)
        z.ladeNeu(s)
        await erreicht("unterwegs") { self.a.aufrufe("meine_entnahmen").count == 1 }
        z.takt(s)
        z.takt(s)
        antwort.leave()
        await erreicht("Fehler") { z.fehler != nil }
        XCTAssertFalse(z.laedt)
        XCTAssertEqual(a.aufrufe("meine_entnahmen").count, 1)
    }

    func testAeltereAntwortUeberschreibtNichts() async {
        let z = await modell([Theke.still: 1])
        let karte = warteschlange("getraenkekarte", .json("[]"))
        let liste = warteschlange("meine_entnahmen", .json("[]"))
        async let spaet: Void = z.laden(s)
        await erreicht("unterwegs") { self.a.aufrufe("meine_entnahmen").count == 2 && self.a.aufrufe("getraenkekarte").count == 2 }
        a.setze("getraenkekarte", json: Beispiel.text("getraenkekarte")!)
        a.setze("meine_entnahmen") { [theke] _ in theke.liste }
        await trageEin(z)
        karte.leave()
        liste.leave()
        await spaet
        XCTAssertEqual(summe(z), 150)
        XCTAssertFalse(z.karte.isEmpty)
        XCTAssertNotNil(z.angebot)

        // Vor dem Zuruecknehmen geholt, danach angekommen.
        let davor = warteschlange("meine_entnahmen", theke.liste)
        let bisher = a.aufrufe("meine_entnahmen").count
        async let alt: Void = z.laden(s)
        await erreicht("unterwegs") { self.a.aufrufe("meine_entnahmen").count == bisher + 1 }
        a.setze("meine_entnahmen", Theke.gekappt)
        z.nimmZurueck(theke.gebucht[0], s)
        await fertig(z)
        davor.leave()
        await alt
        XCTAssertEqual(summe(z), 0)
    }

    // MARK: - Zuruecknehmen

    /// Kommt keine Antwort, entscheidet die Entnahme in der neu geladenen Liste.
    func testZuruecknehmen() async {
        let offen = "Keine Antwort erhalten. Die Entnahme ist vielleicht schon zurückgenommen. Lade neu und sieh zuerst nach."
        for (name, antwort, wirkt, liste, grund) in [
            ("ja", .leer, true, nil, nil),
            ("nein", Self.zuSpaet, false, nil, "Zu spät."),
            ("gewirkt", Theke.gekappt, true, nil, nil),
            ("HTML", Self.html, false, nil, "Keine Antwort erhalten."),
            ("nicht angekommen", Theke.gekappt, false, nil, "Keine Antwort erhalten."),
            ("keine Liste", Theke.gekappt, true, Theke.gekappt, offen),
            ("fehlt in der Liste", Theke.gekappt, true, .json("[]"), offen),
        ] as [(String, Attrappe.Antwort, Bool, Attrappe.Antwort?, String?)] {
            let id = theke.buche(Theke.still)
            a.setze("meine_entnahmen") { [theke] _ in theke.liste }
            let z = await modell()
            a.setze("entnahme_stornieren") { [theke, a] in
                if wirkt { theke.nimmZurueck($0) }
                if let liste { a.setze("meine_entnahmen", liste) }
                return antwort
            }
            z.nimmZurueck(id, s)
            await fertig(z)
            // Ohne ihre Zeile sagt es die Karte.
            let zeile = name == "fehlt in der Liste" ? nil : grund
            XCTAssertEqual(z.zeile.fehler?.text, zeile, name)
            XCTAssertEqual(z.meldung?.text, zeile == nil ? grund ?? "Zurückgenommen." : nil, name)
            XCTAssertEqual(z.markiert, grund == nil ? .eine(id) : nil, name)
            XCTAssertFalse(z.zeile.knopfZu, name)
            XCTAssertEqual(z.summe == nil, name == "keine Liste", name)
            if grund == nil { XCTAssertNotNil(z.entnahmen?.first { $0.id == id }?.storniertAm, name) }
            // Die naechste Liste beantwortet es.
            a.setze("meine_entnahmen") { [theke] _ in theke.liste }
            await z.laden(s, vonHand: true)
            XCTAssertNil(z.zeile.fehler, name)
            theke.nimmZurueck(id)
        }
        XCTAssertEqual(haptik, [.success, .error, .success, .error, .error, .error, .error])
    }

    /// Ist das Stornofenster vorbei, lehnt die Datenbank auch ab, was der Versuch davor schon zurueckgenommen hat.
    func testNeinNachEinemVersuchOhneAntwort() async {
        let id = theke.buche(Theke.still)
        let z = await modell()
        a.setze("entnahme_stornieren", Theke.gekappt)
        a.setze("meine_entnahmen", Theke.gekappt)
        z.nimmZurueck(id, s)
        await fertig(z)
        theke.nimmZurueck(id)
        a.setze("entnahme_stornieren", Self.zuSpaet)
        a.setze("meine_entnahmen") { [theke] _ in theke.liste }
        z.nimmZurueck(id, s)
        await fertig(z)
        XCTAssertNil(z.zeile.fehler)
        XCTAssertEqual(z.meldung?.text, "Zurückgenommen.")
    }

    /// Das Nachsehen wartet nicht ewig.
    func testNachsehenHatEineFrist() async {
        let id = theke.buche(Theke.still)
        let z = await modell(frist: .milliseconds(50))
        a.setze("entnahme_stornieren", Theke.gekappt)
        a.setze("meine_entnahmen", .haengt)
        z.nimmZurueck(id, s)
        let da = await warte(hoechstens: 20) { !z.laeuft }
        XCTAssertTrue(da)
        await uhr.vor(220)
        XCTAssertEqual(z.zeile.fehler?.ohneAntwort, true)
    }

    // MARK: - Rueckgaengig

    private func dreiEingetragen() async -> GetraenkeZustand {
        let z = await modell([Theke.still: 1, Theke.spritzig: 1, Theke.schorle: 1])
        await trageEin(z)
        return z
    }

    /// Die zweite von dreien geht nicht. `wirkt`: zurueckgenommen ist sie trotzdem.
    private func rueckgaengig(_ z: GetraenkeZustand, zweite: Attrappe.Antwort, wirkt: Bool = false, liste: Attrappe.Antwort? = nil) async {
        let id = z.angebot!.entnahmen[1].id
        a.setze("entnahme_stornieren") { [theke, a] in
            if $0.text("p_id") != id || wirkt { theke.nimmZurueck($0) }
            if $0.text("p_id") == id, let liste { a.setze("meine_entnahmen", liste) }
            return $0.text("p_id") == id ? zweite : .leer
        }
        z.macheRueckgaengig(s)
        await fertig(z)
        XCTAssertNil(z.angebot)
    }

    func testRueckgaengigSagtWasZurueckgenommenIst() async {
        var z = await dreiEingetragen()
        await rueckgaengig(z, zweite: Self.zuSpaet)
        XCTAssertEqual(z.zurueck.fehler?.text, "Nicht zurückgenommen: 1× Wasser spritzig (Zu spät), 1× Apfelschorle. Zurückgenommen: 1× Wasser still.")
        XCTAssertNil(z.meldung)
        XCTAssertEqual(summe(z), 330)

        // Ohne Antwort, aber zurueckgenommen: Es geht weiter.
        z = await dreiEingetragen()
        await rueckgaengig(z, zweite: Theke.gekappt, wirkt: true)
        XCTAssertNil(z.zurueck.fehler)
        XCTAssertEqual(z.meldung?.text, "Zurückgenommen.")

        z = await dreiEingetragen()
        await rueckgaengig(z, zweite: Theke.gekappt)
        XCTAssertEqual(z.zurueck.fehler?.text, "Nicht zurückgenommen: 1× Wasser spritzig (Keine Antwort erhalten), 1× Apfelschorle. Zurückgenommen: 1× Wasser still.")
    }

    /// Solange es laeuft, bleibt "Rückgängig" stehen, auch wenn eine Liste einen Teil davon schon zurueckgenommen zeigt.
    func testRueckgaengigStehtBisZumSchluss() async {
        let z = await dreiEingetragen()
        let antwort = warteschlange("entnahme_stornieren")
        z.macheRueckgaengig(s)
        await erreicht("unterwegs") { self.a.aufrufe("entnahme_stornieren").count == 1 }
        theke.nimmZurueck(z.angebot!.entnahmen[0].id)
        await z.laden(s)
        XCTAssertNotNil(z.angebot)
        antwort.leave()
        await fertig(z)
        XCTAssertNil(z.angebot)
    }

    /// Der Bericht stimmt auch noch, wenn sich spaeter zeigt, was gewirkt hat, und geht, wenn nichts mehr aussteht.
    func testBerichtBleibtRichtig() async throws {
        let z = await dreiEingetragen()
        let ids = try XCTUnwrap(z.angebot).entnahmen.map(\.id)
        await rueckgaengig(z, zweite: Theke.gekappt, wirkt: true, liste: Theke.gekappt)
        let rest = "Nicht zurückgenommen: 1× Apfelschorle. Zurückgenommen: 1× Wasser still"
        XCTAssertEqual(z.zurueck.fehler, Fehlschlag(
            text: "Keine Antwort erhalten. 1× Wasser spritzig ist vielleicht schon zurückgenommen. \(Self.pruefe) \(rest).", ohneAntwort: true, sofort: true
        ))
        // Neben dem offenen Grund gibt es kein zweites „Rückgängig“.
        z.korb = [Theke.still: 1]
        await trageEin(z)
        XCTAssertNil(z.angebot)
        XCTAssertEqual(z.meldung?.text, "Eingetragen: 1× Wasser still.")
        XCTAssertNotNil(z.zurueck.fehler)

        a.setze("meine_entnahmen") { [theke] _ in theke.liste }
        await z.laden(s)
        XCTAssertEqual(z.zurueck.fehler?.text, "\(rest), 1× Wasser spritzig.")
        theke.nimmZurueck(ids[2])
        await z.laden(s)
        XCTAssertNil(z.zurueck.fehler)
    }

    /// „Rückgängig“ gilt nicht fuer etwas, das schon einzeln zurueckgenommen ist, und nicht laenger, als die Datenbank es annimmt.
    func testRueckgaengigGiltNurFuerDenRest() async throws {
        let z = await dreiEingetragen()
        let ids = try XCTUnwrap(z.angebot).entnahmen.map(\.id)
        z.nimmZurueck(ids[0], s)
        await fertig(z)
        XCTAssertEqual(z.angebot?.text, "Eingetragen: 1× Wasser spritzig, 1× Apfelschorle.")
        // Auf einem anderen Geraet zurueckgenommen.
        theke.nimmZurueck(ids[1])
        await z.laden(s)
        XCTAssertEqual(z.angebot?.text, "Eingetragen: 1× Apfelschorle.")
        jetzt += 840
        z.takt(s)
        XCTAssertNotNil(z.angebot)
        jetzt += 120
        z.macheRueckgaengig(s)
        XCTAssertFalse(z.laeuft)
        XCTAssertNil(z.angebot)
        XCTAssertEqual(gesendet("entnahme_stornieren"), [ids[0]])
    }

    // MARK: - Konto

    /// Was nach dem Abmelden ankommt, aendert nichts mehr, und der naechste Aufruf traefe sonst das naechste Konto.
    func testNachDemAbmeldenNichtsMehr() async {
        for (name, rpc, tue) in [
            ("Eintragen", "entnahme_buchen", { $0.trageEin($0.auswahl, $1) }),
            ("Rückgängig", "entnahme_stornieren", { $0.macheRueckgaengig($1) }),
            ("Zurücknehmen", "entnahme_stornieren", { $0.nimmZurueck($0.entnahmen![0].id, $1) }),
        ] as [(String, String, (GetraenkeZustand, Sitzung) -> Void)] {
            theke = Theke(a)
            let z = await modell([Theke.still: 1, Theke.schorle: 1])
            if rpc == "entnahme_stornieren" { await trageEin(z) }
            let antwort = warteschlange(rpc, Theke.gekappt)
            let (korb, gespuert, bisher) = (z.korb, haptik, a.aufrufe(rpc).count)
            tue(z, s)
            await erreicht(name) { self.a.aufrufe(rpc).count == bisher + 1 }
            let anfragen = a.anfragen.count
            s.beendeVorgaenge()
            antwort.leave()
            await buehne.atme(0.3)
            XCTAssertEqual(a.anfragen.count, anfragen, name)
            XCTAssertEqual(z.korb, korb, name)
            XCTAssertNil(z.eintragen.fehler ?? z.zurueck.fehler ?? z.zeile.fehler, name)
            XCTAssertNil(z.meldung, name)
            XCTAssertEqual(haptik, gespuert, name)
        }

        // Geladen wird auch ausserhalb von `imKonto`, beim Ziehen.
        s.starten()
        await erreicht("angemeldet") { self.s.ziel == .tabs }
        theke = Theke(a)
        theke.buche(Theke.still)
        let z = await modell()
        let liste = warteschlange("meine_entnahmen", .json("[]"))
        let bisher = a.aufrufe("meine_entnahmen").count
        async let spaet: Void = z.laden(s)
        await erreicht("Liste") { self.a.aufrufe("meine_entnahmen").count == bisher + 1 }
        await s.abmelden(uebergang: false)
        await erreicht("abgemeldet") { self.s.ziel == .anmelden }
        liste.leave()
        await spaet
        XCTAssertEqual(summe(z), 150)
    }
}
