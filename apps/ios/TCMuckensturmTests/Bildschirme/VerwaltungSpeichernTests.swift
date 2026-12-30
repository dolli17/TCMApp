import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Die drei Blaetter der Verwaltung: Der Knopf unten sagt, was passiert ist, auch ohne Antwort (docs/design/bewegung.md,
 * Abschnitt 3 bis 5). Bedient ueber die echte Seite, mit gestellter Uhr.
 */
final class VerwaltungSpeichernTests: PlaetzeTestfall {
    private struct Weg {
        let name: String, knopf: String, rpc: String, gut: String, erfolg: String, vielleicht: String
        /// Bis zum Knopf; das Blatt ist offen.
        let vorbereiten: @MainActor (VerwaltungSpeichernTests) async -> Void
        var dialog: String?

        var offen: String { PlaetzeTestfall.offen(vielleicht) }
        var offenDahinter: String { offen.replacingOccurrences(of: "Schließe das Blatt, lade", with: "Lade") }
    }

    private static let sperren = Weg(
        name: "sperren", knopf: "Platz 3 sperren", rpc: "sperrung_anlegen", gut: #"[{"angelegt":1,"verdraengt":0}]"#,
        erfolg: "1 Platz gesperrt.", vielleicht: "Die Plätze sind vielleicht schon gesperrt."
    ) { t in
        await t.oeffne("Plätze sperren", .plaetze)
        XCTAssertTrue(t.buehne.tippe("Plätze 3"))
    }
    private static let anlegen = Weg(
        name: "anlegen", knopf: "Anlegen", rpc: "serie_anlegen",
        gut: #"[{"serie_id":"e114751e-2ebd-42a6-b5a4-544e410805c9","angelegt":1,"verdraengt":0}]"#,
        erfolg: "Serie angelegt: 1 Termin.", vielleicht: "Die Serie ist vielleicht schon angelegt."
    ) { t in
        t.a.setze("serie_vorschau", VerwaltungSpeichernTests.termine(frei: 1))
        await t.oeffne("Serie anlegen", .serien)
        await t.schreibe("Bambini", "Titel")
        await t.sende("Vorschau", "serie_vorschau")
        await t.gelesen("Anlegen")
    }
    private static let aendern = Weg(
        name: "ändern", knopf: "Änderung speichern", rpc: "serie_aendern", gut: #"[{"angelegt":4,"abgesagt":4,"verdraengt":0}]"#,
        erfolg: "Serie geändert: 4 künftige Termine stehen in der neuen Lage.", vielleicht: "Die Änderung ist vielleicht schon gespeichert."
    ) { t in
        await t.oeffne("Jugendtraining", .serien)
        await t.schreibe(" Süd", "Titel")
    }
    private static let beenden = Weg(
        name: "beenden", knopf: "Serie beenden", rpc: "serie_beenden", gut: "8", erfolg: "Serie beendet. 8 künftige Termine wurden abgesagt.",
        vielleicht: "Die Serie ist vielleicht schon beendet.",
        vorbereiten: { t in
            await t.oeffne("Jugendtraining", .serien)
            await t.rolleZu("Serie beenden")
        },
        dialog: "Serie beenden"
    )
    private static let wege = [sperren, anlegen, aendern, beenden]

    // MARK: - Hilfen

    private var gross = false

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
        // Am Fenster: Ein Blatt uebernimmt die Schriftgroesse der Ansicht darunter nicht.
        buehne.fenster.traitOverrides.preferredContentSizeCategory = gross ? .accessibilityExtraExtraExtraLarge : .large
        buehne.zeige(VerwaltungBildschirm(start: start).environment(zugang).environment(a.sitzung()), schrift: gross ? .accessibility5 : nil)
        await sieht(eintrag, line: line)
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe(eintrag, genau: false), line: line)
        await erreicht("Blatt", line: line) { self.buehne.knoten().contains { $0.label == "Schließen" } }
        await buehne.atme(0.6)
    }

    private func schreibe(_ text: String, _ feld: String, line: UInt = #line) async {
        let geschrieben = await buehne.tippeText(text, feld: feld)
        XCTAssertTrue(geschrieben, "\(buehne.texte())", line: line)
        await buehne.atme(0.2)
    }

    private func sende(_ weg: Weg, line: UInt = #line) async {
        if weg.dialog != nil { await rolleZu(weg.knopf, line: line) }
        await sende(weg.knopf, weg.rpc, dialog: weg.dialog, line: line)
    }

    /// Kreis und Haken, dann ist das Blatt zu.
    private func haken(line: UInt = #line) async {
        await uhr.ablauf(340)
        XCTAssertTrue(blattOffen, "Erst der Haken.", line: line)
        await uhr.vor(240)
        await blattZu(line: line)
    }

    private func verdraengen(_ weg: Weg) -> [Bool] { a.aufrufe(weg.rpc).map { $0.werte["p_verdraengen"] as? Bool ?? false } }

    // MARK: - Alle vier

    func testErfolg() async {
        for weg in Self.wege {
            let (gespuert, gesagt) = (haptik.count, angesagt.count)
            a.setze(weg.rpc, json: weg.gut)
            await weg.vorbereiten(self)
            let geladen = a.aufrufe("plaetze_uebersicht").count
            await sende(weg)
            await haken()
            await sieht(weg.erfolg)
            XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.success], weg.name)
            XCTAssertEqual(angesagt.dropFirst(gesagt).filter { $0 != "Wird geladen" }, [weg.erfolg], weg.name)
            XCTAssertEqual(a.aufrufe(weg.rpc).count, 1, weg.name)
            await erreicht("neu geladen") { self.a.aufrufe("plaetze_uebersicht").count > geladen }
            buehne.raeumeAb()
        }
    }

    /// Was sonst noch keine Antwort ist, steht in DatenschichtTests.
    func testOhneAntwort() async {
        for weg in Self.wege {
            for (fall, antwort) in [("gekappt", Self.ohneNetz), ("HTML", Self.html)] {
                let bisher = haptik.count
                a.setze(weg.rpc, antwort)
                await weg.vorbereiten(self)
                await sende(weg)
                await bisZumGrund()
                await sieht(weg.offen)
                XCTAssertTrue(blattOffen, "\(weg.name), \(fall)")
                XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.error], "\(weg.name), \(fall)")
                XCTAssertEqual(angesagt.last { $0 != "Wird geladen" }, weg.offen, "\(weg.name), \(fall)")
                buehne.raeumeAb()
            }
        }
    }

    func testNein() async {
        for weg in Self.wege {
            a.setze(weg.rpc, .fehler("P0001", "Das geht nicht mehr."))
            await weg.vorbereiten(self)
            await sende(weg)
            await bisZumGrund()
            await sieht("Das geht nicht mehr.")
            XCTAssertTrue(blattOffen)
            XCTAssertFalse(buehne.enthaelt("Keine Antwort"))
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, Array(repeating: .error, count: 4))
    }

    /// Schon zu, bevor die Antwort kommt: Dann steht sie auf der Seite dahinter.
    func testBlattZuWaehrendDesSendens() async {
        for weg in Self.wege {
            for (antwort, text) in [(Attrappe.Antwort.json(weg.gut), weg.erfolg), (Self.ohneNetz, weg.offenDahinter), (.fehler("P0001", "Nein."), "Nein.")] {
                let bisher = haptik.count
                let gruppe = warteschlange(weg.rpc, antwort)
                await weg.vorbereiten(self)
                await sende(weg)
                XCTAssertTrue(buehne.tippe("Schließen"))
                await erreicht("Blatt zu") { !self.blattOffen || self.buehne.tippeImDialog("Verwerfen") }
                await blattZu()
                gruppe.leave()
                await sieht(text)
                XCTAssertEqual(haptik.count, bisher + 1, "\(weg.name): \(text)")
                XCTAssertEqual(angesagt.last, text, weg.name)
                buehne.raeumeAb()
            }
        }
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
        await buehne.atme(0.6)
        gruppe.leave()
        await sieht(Self.aendern.offenDahinter)
        a.setze("serie_vorschau", Self.termine(frei: 1))
        a.setze("serie_anlegen", json: Self.anlegen.gut)
        await schreibe("Bambini", "Titel")
        await sende("Vorschau", "serie_vorschau")
        await gelesen("Anlegen")
        await sende(Self.anlegen)
        await haken()
        await sieht(Self.anlegen.erfolg)
        XCTAssertTrue(buehne.enthaelt(Self.aendern.offenDahinter))
        // Gesehen: Das naechste Blatt raeumt beide weg.
        XCTAssertTrue(buehne.tippe("Serie anlegen"))
        await erreicht("weggeräumt") { !self.buehne.enthaelt(Self.aendern.offenDahinter) && !self.buehne.enthaelt(Self.anlegen.erfolg) }
    }

    /// Der Grund steht ganz im Bild. Ist er mit dem Knopf in der groessten Schrift hoeher als das Blatt, beginnt er dort,
    /// und der Rest laesst sich heranrollen.
    func testGrundImBild() async {
        for gross in [false, true] {
            self.gross = gross
            for weg in Self.wege {
                a.setze(weg.rpc, Self.ohneNetz)
                await weg.vorbereiten(self)
                await sende(weg)
                await bisZumGrund()
                await sieht(weg.offen)
                await buehne.atme(0.5)
                if gross, lage(weg.offen) == nil {
                    let beginn = buehne.knoten().last { $0.label == weg.offen }?.objekt.accessibilityFrame.minY
                    XCTAssertLessThan(beginn ?? .infinity, Buehne.groesse.height - 200, weg.rpc)
                    let blatt = rolle(buehne.fenster.rootViewController?.presentedViewController?.view)
                    blatt?.setContentOffset(CGPoint(x: 0, y: blatt!.contentSize.height - blatt!.bounds.height + blatt!.adjustedContentInset.bottom), animated: false)
                    await buehne.atme(0.3)
                    let ende = buehne.knoten().last { $0.label == weg.offen }?.objekt.accessibilityFrame.maxY
                    XCTAssertLessThanOrEqual(ende ?? .infinity, Buehne.groesse.height, weg.rpc)
                    buehne.raeumeAb()
                } else {
                    await imBild(weg.offen, "verwaltung-\(weg.rpc)\(gross ? "-gross" : "")")
                }
            }
        }
    }

    // MARK: - Verdraengen

    /// Weder Erfolg noch Fehler, und das Ja gilt fuer genau einen Versuch.
    func testVerdraengen() async {
        for (weg, satz, verdraengt) in [
            (Self.sperren, "Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.", "1 Plätze gesperrt, 2 Buchungen verdrängt."),
            (Self.aendern, "Termine kollidieren mit bestehenden Buchungen. Bestätige das Verdrängen.", "Serie geändert: 4 Termine neu angelegt, 2 Buchungen verdrängt."),
        ] {
            let bisher = haptik.count
            a.setze(weg.rpc, .fehler("23P01", "3 \(satz)"))
            await weg.vorbereiten(self)
            await sende(weg)
            await erreicht("Rückfrage") { self.fragt }
            XCTAssertEqual(haptik.count, bisher)
            a.setze(weg.rpc, Self.ohneNetz)
            await imDialog("3 Buchungen verdrängen")
            await bisZumGrund()
            await sieht(weg.offen)
            await gelesen(weg.knopf)
            a.setze(weg.rpc, .fehler("23P01", "2 \(satz)"))
            await sende(weg)
            await erreicht("Rückfrage mit neuer Zahl") { self.fragt }
            XCTAssertFalse(buehne.enthaelt("Keine Antwort"), "Darauf kam jetzt eine.")
            a.setze(weg.rpc, .json(#"[{"angelegt":\#(weg.name == "sperren" ? 1 : 4),"verdraengt":2}]"#))
            await imDialog("2 Buchungen verdrängen")
            await haken()
            await sieht(verdraengt)
            XCTAssertEqual(verdraengen(weg), [false, true, false, true], weg.name)
            XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.error, .success], weg.name)
            buehne.raeumeAb()
        }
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
        for antwort in [Attrappe.Antwort.fehler("P0001", "Das geht nicht mehr."), Self.termine(frei: 2)] {
            let gruppe = warteschlange("serie_vorschau", antwort)
            await oeffne("Serie anlegen", .serien)
            await schreibe("Bambini", "Titel")
            await rolleZu("Bis")
            XCTAssertTrue(buehne.tippe("Bis"))
            await erreicht("Wähler") { self.buehne.hatWaehler }
            await sende("Vorschau", "serie_vorschau")
            let bis = Zeit.berlinTime(day: "2030-05-14", minutes: 720)
            buehne.stelleWaehler(auf: bis)
            await sieht("14.05.2030")
            gruppe.leave()
            await erreicht("frei") { self.frei("Vorschau") }
            await bisZumGrund()
            XCTAssertTrue(frei("Vorschau"), "\(buehne.texte())")
            XCTAssertTrue(buehne.enthaelt("Erst die Vorschau"))
            XCTAssertFalse(buehne.enthaelt("Das geht nicht mehr."))
            XCTAssertEqual(haptik, [])
            buehne.raeumeAb()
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
        await haken()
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
        await buehne.atme(0.2)
        XCTAssertTrue(buehne.tippe("Fertig"), line: line)
        await erreicht("Wähler zu", line: line) { !self.buehne.hatWaehler }
        await buehne.atme(0.4)
    }

    private var enden: [String?] { a.aufrufe("serie_aendern").map { $0.werte["p_gueltig_bis"] as? String } }

    /// Unveraendert geht das Ende nicht mit: Hat jemand die Serie inzwischen beendet, entstuenden ihre Termine neu.
    func testEndeGehtNurGeaendertMit() async {
        let (alt, neu) = (Beispiel.tag(60), Beispiel.tag(30))
        a.setze("serien_uebersicht", Self.serien(ende: alt))
        a.setze("serie_aendern", json: Self.aendern.gut)
        await Self.aendern.vorbereiten(self)
        await sende(Self.aendern)
        await haken()
        XCTAssertEqual(enden, [nil])
        buehne.raeumeAb()

        // Ein neues Ende bleibt ohne Antwort, dann soll doch das alte gelten: Es geht ausdruecklich mit, auch "unveraendert".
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
        await haken()
        XCTAssertEqual(enden, [nil, neu, alt])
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
        await imDialog("2 Buchungen verdrängen")
        await erreicht("verdrängt") { self.enden.count == 4 }
        XCTAssertEqual(enden, [neu, nil, nil, alt])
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
        await haken()
        await sieht("Serie beendet. Es standen keine Termine mehr aus.")
    }

    /// Bis der neue Stand da ist, oeffnet sich keine Serie: Das Formular schriebe den alten zurueck.
    func testSerieWartetAufDenNeuenStand() async {
        a.setze("serie_aendern") { [a] _ in
            a.setze("serien_uebersicht", .haengt)
            return .json(#"[{"angelegt":4,"abgesagt":4,"verdraengt":0}]"#)
        }
        await Self.aendern.vorbereiten(self)
        await sende(Self.aendern)
        await haken()
        await sieht(Self.aendern.erfolg)
        let zeile = buehne.knoten().last { $0.label.contains("Jugendtraining") }
        XCTAssertEqual(zeile?.merkmale.contains(.notEnabled), true)
    }
}
