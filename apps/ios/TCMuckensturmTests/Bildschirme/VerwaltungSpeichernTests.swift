import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Die drei Blaetter der Verwaltung: Der Knopf unten sagt, was passiert ist, auch ohne Antwort (docs/design/bewegung.md,
 * Abschnitt 3 bis 5). Was man sieht, ueber die echte Seite mit gestellter Uhr; was das Modell entscheidet, direkt dort:
 * Auf der CI kostet jeder Aufbau der Seite Sekunden.
 */
final class VerwaltungSpeichernTests: PlaetzeTestfall {
    private struct Weg {
        let name: String, knopf: String, rpc: String, gut: String, erfolg: String, vielleicht: String
        /// Dieselbe Anfrage ohne Blatt.
        let anfrage: (Verwaltungsdaten) async -> PlatzErgebnis
        /// Bis zum Knopf; das Blatt ist offen.
        let vorbereiten: @MainActor (VerwaltungSpeichernTests) async -> Void
        var dialog: String?

        var offen: String { PlaetzeTestfall.offen(vielleicht) }
        var offenDahinter: String { offen.replacingOccurrences(of: "Schließe das Blatt, lade", with: "Lade") }
    }

    private static let sperren = Weg(
        name: "sperren", knopf: "Platz 3 sperren", rpc: "sperrung_anlegen", gut: #"[{"angelegt":1,"verdraengt":0}]"#,
        erfolg: "1 Platz gesperrt.", vielleicht: "Die Plätze sind vielleicht schon gesperrt.",
        anfrage: {
            await $0.sperre(platzIds: ["c3"], tag: morgenDeutsch, von: "10:00", bis: "12:00", artCode: "platzpflege", grund: "", verdraengen: false)
        }
    ) { t in
        await t.oeffne("Plätze sperren", .plaetze)
        XCTAssertTrue(t.buehne.tippe("Plätze 3"))
    }
    private static let anlegen = Weg(
        name: "anlegen", knopf: "Anlegen", rpc: "serie_anlegen",
        gut: #"[{"serie_id":"e114751e-2ebd-42a6-b5a4-544e410805c9","angelegt":1,"verdraengt":0}]"#,
        erfolg: "Serie angelegt: 1 Termin.", vielleicht: "Die Serie ist vielleicht schon angelegt.",
        anfrage: {
            await $0.legeSerieAn(SerienEingabe(
                courtId: "c3", bookingTypeCode: "training", weekday: 2, startTime: "18:30", endTime: "20:00", validFrom: morgenDeutsch,
                validTo: VerwaltungLogik.isoZuDeutsch(Beispiel.tag(30)), title: "Bambini"
            ), verdraengen: false)
        }
    ) { t in
        t.a.setze("serie_vorschau", VerwaltungSpeichernTests.termine(frei: 1))
        await t.oeffne("Serie anlegen", .serien)
        await t.schreibe("Bambini", "Titel")
        await t.sende("Vorschau", "serie_vorschau")
        await t.gelesen("Anlegen")
    }
    private static let aendern = Weg(
        name: "ändern", knopf: "Änderung speichern", rpc: "serie_aendern", gut: #"[{"angelegt":4,"abgesagt":4,"verdraengt":0}]"#,
        erfolg: "Serie geändert: 4 künftige Termine stehen in der neuen Lage.", vielleicht: "Die Änderung ist vielleicht schon gespeichert.",
        anfrage: { await $0.aendereSerie(id: "s1", startTime: "18:30", endTime: "20:00", titel: "Süd", validTo: "", verdraengen: false) }
    ) { t in
        await t.oeffne("Jugendtraining", .serien)
        await t.schreibe(" Süd", "Titel")
    }
    private static let beenden = Weg(
        name: "beenden", knopf: "Serie beenden", rpc: "serie_beenden", gut: "8", erfolg: "Serie beendet. 8 künftige Termine wurden abgesagt.",
        vielleicht: "Die Serie ist vielleicht schon beendet.",
        anfrage: { await $0.beendeSerie("s1") },
        vorbereiten: { t in
            await t.oeffne("Jugendtraining", .serien)
            await t.rolleZu("Serie beenden")
        },
        dialog: "Serie beenden"
    )
    private static let wege = [sperren, anlegen, aendern, beenden]
    private static let morgenDeutsch = VerwaltungLogik.isoZuDeutsch(morgen)

    // MARK: - Hilfen

    private nonisolated static func termine(frei: Int, imWeg: Int = 0) -> Attrappe.Antwort {
        let termine = (0..<(frei + imWeg)).map { i in
            let beginn = Zeit.berlinTime(day: Beispiel.tag(7 * (i + 1)), minutes: 1110)
            return #"{"beginn":"\#(Zeit.iso(beginn))","ende":"\#(Zeit.iso(beginn + 5400))","belegung_id":\#(i < frei ? "null" : "\"b\(i)\""),"#
                + #""belegt_von":null,"sorte":null}"#
        }
        return .json("[\(termine.joined(separator: ","))]")
    }

    private nonisolated static let ohneNetz = Attrappe.Antwort.netzfehler(.networkConnectionLost)

    private func oeffne(_ eintrag: String, _ start: VerwaltungAnsicht, line: UInt = #line) async {
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        let zugang = VerwaltungZugang()
        (zugang.sichtbar, zugang.admin) = (true, true)
        buehne.fenster.traitOverrides.preferredContentSizeCategory = .large
        buehne.zeige(VerwaltungBildschirm(start: start).environment(zugang).environment(a.sitzung()))
        await sieht(eintrag, line: line)
        await buehne.ruhe(0.3)
        await buehne.ohneBewegung {
            XCTAssertTrue(buehne.tippe(eintrag, genau: false), line: line)
            await erreicht("Blatt", line: line) { self.buehne.knoten().contains { $0.label == "Schließen" } }
        }
    }

    private func schreibe(_ text: String, _ feld: String, line: UInt = #line) async {
        let geschrieben = await buehne.tippeText(text, feld: feld)
        XCTAssertTrue(geschrieben, "\(buehne.texte())", line: line)
        await buehne.ruhe(0.2)
    }

    private func sende(_ weg: Weg, line: UInt = #line) async {
        if weg.dialog != nil { await rolleZu(weg.knopf, line: line) }
        await sende(weg.knopf, weg.rpc, dialog: weg.dialog, line: line)
    }

    /// Kreis und Haken, dann ist das Blatt zu, und `meldung` steht auf der Seite. Zu spueren und zu hoeren ist es einmal.
    private func haken(_ meldung: String, line: UInt = #line) async {
        await uhr.bis(340)
        let (gespuert, gesagt) = (haptik.count, angesagt.count)
        await uhr.vor(340)
        XCTAssertTrue(blattOffen, "Erst der Haken.", line: line)
        await uhr.vor(240)
        await blattZu(line: line)
        await sieht(meldung, line: line)
        XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.success], line: line)
        XCTAssertEqual(angesagt.dropFirst(gesagt).filter { $0 != "Wird geladen" }, [meldung], line: line)
    }

    private func verdraengen(_ weg: Weg) -> [Bool] { a.aufrufe(weg.rpc).map { $0.werte["p_verdraengen"] as? Bool ?? false } }

    // MARK: - Alle vier

    /// Jede Antwort, bei offenem Blatt und wenn es schon zu ist: Dann steht sie auf der Seite dahinter. Was sonst noch keine
    /// Antwort ist, steht in DatenschichtTests.
    func testJedeAntwortImModell() async {
        for weg in Self.wege {
            for (antwort, erfolg, imBlatt, dahinter) in [
                (Attrappe.Antwort.json(weg.gut), true, weg.erfolg, weg.erfolg), (Self.ohneNetz, false, weg.offen, weg.offenDahinter),
                (Self.html, false, weg.offen, weg.offenDahinter), (.fehler("P0001", "Nein."), false, "Nein.", "Nein."),
            ] {
                for zu in [false, true] {
                    let (m, v, wo) = (VerwaltungModell(a.sitzung()), Vorgang(), "\(weg.name), \(imBlatt), Blatt zu: \(zu)")
                    let (gespuert, gesagt, gesendet) = (haptik.count, angesagt.count, a.aufrufe(weg.rpc).count)
                    let geladen = a.aufrufe("plaetze_uebersicht").count
                    let gruppe = warteschlange(weg.rpc, antwort)
                    m.blatt = .sperren
                    m.sende(v, weg.vielleicht) { await weg.anfrage(m.daten) }
                    await erreicht(weg.rpc) { self.a.aufrufe(weg.rpc).count > gesendet }
                    if zu {
                        m.blatt = nil
                        v.vergiss()
                    }
                    gruppe.leave()
                    if !zu {
                        await uhr.ablauf(erfolg ? 340 : 220)
                        XCTAssertNotNil(m.blatt, wo)
                        if erfolg { await uhr.vor(240) }
                    }
                    await erreicht("neu geladen") { self.a.aufrufe("plaetze_uebersicht").count > geladen }
                    XCTAssertEqual(m.blatt == nil, erfolg || zu, wo)
                    XCTAssertEqual(v.fehler?.text, erfolg || zu ? nil : imBlatt, wo)
                    XCTAssertEqual(m.meldungen, erfolg || zu ? [PlatzErgebnis(ok: erfolg, meldung: dahinter)] : [], wo)
                    XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [erfolg ? .success : .error], wo)
                    XCTAssertEqual(angesagt.dropFirst(gesagt).filter { $0 != "Wird geladen" }, [zu ? dahinter : imBlatt], wo)
                    XCTAssertEqual(a.aufrufe(weg.rpc).count, gesendet + 1, wo)
                }
            }
        }
    }

    /// „Serie beenden“ steht im Inhalt und hat einen eigenen Vorgang. Das andere Schliessen zeigt der naechste Test.
    func testBlattZuWaehrendDesBeendens() async {
        let gruppe = warteschlange("serie_beenden", .json(Self.beenden.gut))
        await Self.beenden.vorbereiten(self)
        await sende(Self.beenden)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await blattZu()
        gruppe.leave()
        await sieht(Self.beenden.erfolg)
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt.last, Self.beenden.erfolg)
    }

    /// Kommt die Antwort hinter dem naechsten Blatt an, steht sie noch da, wenn es zugeht, auch neben dessen Erfolg.
    func testMeldungWartetHinterDemNaechstenBlatt() async {
        let gruppe = warteschlange("serie_aendern", Self.ohneNetz)
        await Self.aendern.vorbereiten(self)
        await sende(Self.aendern)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await erreicht("Blatt zu") { !self.blattOffen || self.buehne.tippeImDialog("Verwerfen") }
        await blattZu()
        XCTAssertTrue(buehne.tippe("Serie anlegen"))
        await erreicht("Blatt") { self.blattOffen }
        await buehne.ruhe(0.6)
        gruppe.leave()
        await sieht(Self.aendern.offenDahinter)
        a.setze("serie_vorschau", Self.termine(frei: 1))
        a.setze("serie_anlegen", json: Self.anlegen.gut)
        await schreibe("Bambini", "Titel")
        await sende("Vorschau", "serie_vorschau")
        await gelesen("Anlegen")
        await sende(Self.anlegen)
        await haken(Self.anlegen.erfolg)
        XCTAssertTrue(buehne.enthaelt(Self.aendern.offenDahinter))
        // Gesehen: Das naechste Blatt raeumt beide weg.
        XCTAssertTrue(buehne.tippe("Serie anlegen"))
        await erreicht("weggeräumt") { !self.buehne.enthaelt(Self.aendern.offenDahinter) && !self.buehne.enthaelt(Self.anlegen.erfolg) }
    }

    /// Der Grund steht ganz im Bild. Ist er mit dem Knopf in der groessten Schrift hoeher als das Blatt, beginnt er dort,
    /// und der Rest laesst sich heranrollen.
    func testGrundImBild() async {
        for weg in Self.wege {
            a.setze(weg.rpc, Self.ohneNetz)
            await weg.vorbereiten(self)
            for gross in [false, true] {
                if gross {
                    // Am Fenster: Ein Blatt uebernimmt die Schriftgroesse der Ansicht darunter nicht.
                    buehne.fenster.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
                    await buehne.ruhe(0.5)
                    if weg.name == "anlegen" { await sende("Vorschau", "serie_vorschau") }
                    await gelesen(weg.knopf)
                }
                let (gespuert, gesagt) = (haptik.count, angesagt.count)
                await sende(weg)
                await bisZumGrund()
                await sieht(weg.offen)
                XCTAssertTrue(blattOffen, weg.name)
                XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.error], weg.name)
                XCTAssertEqual(angesagt.dropFirst(gesagt).filter { $0 != "Wird geladen" }, [weg.offen], weg.name)
                if gross { await buehne.atme(0.5) }
                if gross, lage(weg.offen) == nil {
                    let beginn = buehne.knoten().last { $0.label == weg.offen }?.objekt.accessibilityFrame.minY
                    XCTAssertLessThan(beginn ?? .infinity, Buehne.groesse.height - 200, weg.rpc)
                    let blatt = rolle(buehne.fenster.rootViewController?.presentedViewController?.view)
                    blatt?.setContentOffset(CGPoint(x: 0, y: blatt!.contentSize.height - blatt!.bounds.height + blatt!.adjustedContentInset.bottom), animated: false)
                    await buehne.ruhe(0.3)
                    let ende = buehne.knoten().last { $0.label == weg.offen }?.objekt.accessibilityFrame.maxY
                    XCTAssertLessThanOrEqual(ende ?? .infinity, Buehne.groesse.height, weg.rpc)
                } else {
                    await steht(weg.offen, "verwaltung-\(weg.rpc)\(gross ? "-gross" : "")")
                }
            }
            buehne.raeumeAb()
        }
    }

    // MARK: - Verdraengen

    /// Weder Erfolg noch Fehler, und das Ja gilt fuer genau einen Versuch. Fuer die Serie steht das in `testFremdesEnde`.
    func testVerdraengen() async {
        let (weg, satz) = (Self.sperren, "Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.")
        a.setze(weg.rpc, .fehler("23P01", "3 \(satz)"))
        await weg.vorbereiten(self)
        await sende(weg)
        await erreicht("Rückfrage") { self.fragt }
        XCTAssertEqual(haptik, [])
        a.setze(weg.rpc, Self.ohneNetz)
        await imDialog("3 Buchungen verdrängen")
        await bisZumGrund()
        await sieht(weg.offen)
        await gelesen(weg.knopf)
        a.setze(weg.rpc, .fehler("23P01", "2 \(satz)"))
        await sende(weg)
        await erreicht("Rückfrage mit neuer Zahl") { self.fragt }
        XCTAssertFalse(buehne.enthaelt("Keine Antwort"), "Darauf kam jetzt eine.")
        a.setze(weg.rpc, .json(#"[{"angelegt":1,"verdraengt":2}]"#))
        await imDialog("2 Buchungen verdrängen")
        await haken("1 Plätze gesperrt, 2 Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.")
        XCTAssertEqual(verdraengen(weg), [false, true, false, true])
        XCTAssertEqual(haptik, [.error, .success])
    }

    // MARK: - Serie anlegen

    /// Die Vorschau aendert nichts: ohne Haken, ohne Antwort beliebig oft.
    func testVorschau() async {
        a.setze("serie_vorschau", Self.html)
        await oeffne("Serie anlegen", .serien)
        await sieht("Erst die Vorschau zeigt, was im Weg liegt.")
        await schreibe("Bambini", "Titel")
        await sende("Vorschau", "serie_vorschau")
        await bisZumGrund()
        await sieht("Erneut versuchen")
        XCTAssertEqual(haptik, [.error])
        a.setze("serie_vorschau", Self.termine(frei: 2))
        // Der zweite Tipp gilt noch der Vorschau.
        await sende("Erneut versuchen", "serie_vorschau")
        await sieht("2 Termine, nichts im Weg.")
        XCTAssertFalse(frei("Anlegen"))
        buehne.tippe("Anlegen")
        await buehne.atme(0.5)
        XCTAssertEqual(a.aufrufe("serie_anlegen").count, 0)
        XCTAssertFalse(buehne.enthaelt("Erst die Vorschau"))
        XCTAssertEqual(haptik, [.error])
        await gelesen("Anlegen")
    }

    /// Der offene Waehler schreibt auch noch, waehrend die Vorschau laedt. Dann gilt sie nicht mehr, egal was sie ergab.
    func testVorschauZuAlterEingabe() async {
        await oeffne("Serie anlegen", .serien)
        await schreibe("Bambini", "Titel")
        await rolleZu("Bis")
        XCTAssertTrue(buehne.tippe("Bis"))
        await erreicht("Wähler") { self.buehne.hatWaehler }
        for (tag, antwort) in [(14, Attrappe.Antwort.fehler("P0001", "Das geht nicht mehr.")), (15, Self.termine(frei: 2))] {
            let gruppe = warteschlange("serie_vorschau", antwort)
            await sende("Vorschau", "serie_vorschau")
            buehne.stelleWaehler(auf: Zeit.berlinTime(day: "2030-05-\(tag)", minutes: 720))
            await sieht("\(tag).05.2030")
            gruppe.leave()
            await erreicht("frei") { self.frei("Vorschau") }
            // Den roten Kreis gaebe es sonst jetzt, danach den Grund.
            await uhr.vor(220)
            await uhr.vor(320)
            XCTAssertTrue(frei("Vorschau"), "\(buehne.texte())")
            XCTAssertTrue(buehne.enthaelt("Erst die Vorschau"))
            XCTAssertFalse(buehne.enthaelt("Das geht nicht mehr."))
            XCTAssertEqual(haptik, [])
        }
    }

    /// Kam die Serie doch an, liegt sie in der neuen Vorschau im Weg. Eine zweite entsteht nicht durch noch einmal Tippen.
    func testNachDemAnlegenOhneAntwortNeueVorschau() async {
        a.setze("serie_anlegen", Self.ohneNetz)
        await Self.anlegen.vorbereiten(self)
        await sende(Self.anlegen)
        await bisZumGrund()
        await sieht(Self.anlegen.offen)
        await gelesen("Vorschau")
        a.setze("serie_vorschau", Self.termine(frei: 0, imWeg: 1))
        await sende("Vorschau", "serie_vorschau")
        await gelesen("Anlegen")
        XCTAssertFalse(buehne.enthaelt("Keine Antwort"))
        XCTAssertTrue(buehne.tippe("Anlegen"))
        await erreicht("Rückfrage") { self.fragt }
        XCTAssertEqual(a.aufrufe("serie_anlegen").count, 1)
        a.setze("serie_anlegen", json: Self.anlegen.gut)
        await imDialog("1 Buchung verdrängen")
        await haken(Self.anlegen.erfolg)
        XCTAssertEqual(verdraengen(Self.anlegen), [false, true])
    }

    // MARK: - Serie aendern und beenden

    private nonisolated static func serien(ende: String) -> Attrappe.Antwort {
        .json(Beispiel.veraendert("serien_uebersicht") { $0.map { $0.merging(["gueltig_bis": ende]) { $1 } } })
    }

    private func waehleEnde(_ iso: String, line: UInt = #line) async {
        XCTAssertTrue(buehne.tippe("Läuft bis", genau: false), line: line)
        await erreicht("Wähler", line: line) { self.buehne.hatWaehler }
        buehne.stelleWaehler(auf: Zeit.berlinTime(day: iso, minutes: 720))
        await buehne.ruhe(0.2)
        XCTAssertTrue(buehne.tippe("Fertig"), line: line)
        await erreicht("Wähler zu", line: line) { !self.buehne.hatWaehler }
        await buehne.ruhe(0.4)
    }

    private var enden: [String?] { a.aufrufe("serie_aendern").map { $0.werte["p_gueltig_bis"] as? String } }

    /// Ein neues Ende bleibt ohne Antwort, dann soll doch das alte gelten: Es geht ausdruecklich mit, auch "unveraendert".
    func testAltesEndeGehtNachOhneAntwortMit() async {
        let (alt, neu) = (Beispiel.tag(60), Beispiel.tag(30))
        a.setze("serien_uebersicht", Self.serien(ende: alt))
        a.setze("serie_aendern", Self.ohneNetz)
        await oeffne("Jugendtraining", .serien)
        await waehleEnde(neu)
        await sende(Self.aendern)
        await bisZumGrund()
        await sieht(Self.aendern.offen)
        await waehleEnde(alt)
        await gelesen("Änderung speichern")
        a.setze("serien_uebersicht", Self.serien(ende: neu))
        a.setze("serie_aendern", json: Self.aendern.gut)
        await sende(Self.aendern)
        await haken(Self.aendern.erfolg)
        XCTAssertEqual(enden, [neu, alt])
    }

    /// Hat jemand anderes das Ende geaendert, geht nichts hinaus.
    func testFremdesEnde() async {
        let (alt, neu, fremd) = (Beispiel.tag(60), Beispiel.tag(30), Beispiel.tag(90))
        let inzwischen = "Das Ende dieser Serie hat inzwischen jemand anderes geändert. Bitte öffne sie noch einmal."
        a.setze("serien_uebersicht", Self.serien(ende: alt))
        a.setze("serie_aendern", Self.ohneNetz)
        await oeffne("Jugendtraining", .serien)
        await waehleEnde(neu)
        await sende(Self.aendern)
        await bisZumGrund()
        await waehleEnde(alt)
        await gelesen("Änderung speichern")
        // Das Nachsehen klappt, das Neuladen danach dauert.
        let laedt = DispatchGroup()
        laedt.enter()
        a.setze("serien_uebersicht") { [a] _ in
            a.setze("serien_uebersicht") { _ in
                laedt.wait()
                return Self.serien(ende: fremd)
            }
            return Self.serien(ende: fremd)
        }
        XCTAssertTrue(buehne.tippe("Änderung speichern"))
        await bisZumGrund()
        await sieht(inzwischen)
        XCTAssertEqual(enden, [neu])
        // "Bitte öffne sie noch einmal": Das geht erst, wenn dort das neue steht.
        XCTAssertTrue(buehne.tippe("Schließen"))
        await blattZu()
        func offen() -> Bool { buehne.knoten().contains { $0.label.contains("Jugendtraining, ") && !$0.merkmale.contains(.notEnabled) } }
        XCTAssertFalse(offen(), "\(buehne.texte())")
        laedt.leave()
        await erreicht("neuer Stand") { offen() }
        XCTAssertTrue(buehne.tippe("Jugendtraining", genau: false))
        await sieht(VerwaltungLogik.isoZuDeutsch(fremd))
        buehne.raeumeAb()

        // Verlaengert, waehrend die Rueckfrage offen stand: Dort lagen andere Buchungen im Weg.
        a.setze("serien_uebersicht", Self.serien(ende: alt))
        a.setze("serie_aendern", .fehler("23P01", "2 Termine kollidieren mit bestehenden Buchungen. Bestätige das Verdrängen."))
        await Self.aendern.vorbereiten(self)
        await sende(Self.aendern)
        await erreicht("Rückfrage") { self.fragt }
        a.setze("serien_uebersicht", Self.serien(ende: fremd))
        await imDialog("2 Buchungen verdrängen")
        await bisZumGrund()
        await sieht(inzwischen)
        XCTAssertEqual(enden, [neu, nil])
        // Ohne fremde Aenderung geht das geprueft Ende ausdruecklich mit.
        a.setze("serien_uebersicht", Self.serien(ende: alt))
        await sende(Self.aendern)
        await erreicht("Rückfrage") { self.fragt }
        a.setze("serie_aendern", .json(#"[{"angelegt":4,"verdraengt":2}]"#))
        await imDialog("2 Buchungen verdrängen")
        await haken("Serie geändert: 4 Termine neu angelegt, 2 Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.")
        XCTAssertEqual(enden, [neu, nil, nil, alt])
        XCTAssertEqual(verdraengen(Self.aendern), [false, false, false, true], "Das erste Ja war verbraucht.")
    }

    /// Vielleicht ist die Serie beendet: Speichern legte ihre Termine wieder an.
    func testNachBeendenOhneAntwortKeinSpeichern() async {
        a.setze("serie_beenden", Self.ohneNetz)
        await oeffne("Jugendtraining", .serien)
        await schreibe(" Süd", "Titel")
        XCTAssertTrue(frei("Änderung speichern"))
        await sende(Self.beenden)
        await bisZumGrund()
        await sieht(Self.beenden.offen)
        await gelesen("Serie beenden")
        XCTAssertFalse(frei("Änderung speichern"))
        a.setze("serie_beenden", json: "0")
        await sende(Self.beenden)
        await haken("Serie beendet. Es standen keine Termine mehr aus.")
    }

    /// Bis der neue Stand da ist, oeffnet sich keine Serie: Das Formular schriebe den alten zurueck. Unveraendert geht das Ende
    /// nicht mit: Hat jemand die Serie inzwischen beendet, entstuenden ihre Termine neu.
    func testSerieWartetAufDenNeuenStand() async {
        a.setze("serie_aendern") { [a] _ in
            a.setze("serien_uebersicht", .haengt)
            return .json(#"[{"angelegt":4,"abgesagt":4,"verdraengt":0}]"#)
        }
        await Self.aendern.vorbereiten(self)
        await sende(Self.aendern)
        await haken(Self.aendern.erfolg)
        XCTAssertEqual(enden, [nil])
        let zeile = buehne.knoten().last { $0.label.contains("Jugendtraining") }
        XCTAssertEqual(zeile?.merkmale.contains(.notEnabled), true)
    }
}
