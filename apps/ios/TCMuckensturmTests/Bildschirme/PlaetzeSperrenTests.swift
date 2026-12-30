import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Platz sperren und Sperrung bearbeiten im Tab Plaetze: Der ✓ oben sagt, was passiert ist, auch ohne Antwort, und fragt nach,
 * wenn Buchungen im Weg liegen (docs/design/bewegung.md, Abschnitt 3 bis 5). Bedient ueber die echte Oberflaeche.
 */
final class PlaetzeSperrenTests: PlaetzeTestfall {
    private struct Weg {
        let name: String, knopf: String, rpc: String, erfolg: String, offen: String
    }

    private static let sperren = Weg(
        name: "sperren", knopf: "Sperren", rpc: "sperrung_anlegen", erfolg: "Gesperrt.",
        offen: offen("Der Platz ist vielleicht schon gesperrt.")
    )
    private static let aendern = Weg(
        name: "ändern", knopf: "Änderungen speichern", rpc: "sperrung_aendern", erfolg: "Sperrung geändert.",
        offen: offen("Die Änderung ist vielleicht schon gespeichert.")
    )
    private static let wege = [sperren, aendern]
    private static let grundfeld = "Grund der Sperrung"

    // MARK: - Hilfen

    private nonisolated static func gesperrt(_ angelegt: Int = 1, verdraengt: Int = 0) -> Attrappe.Antwort {
        .json(#"[{"angelegt":\#(angelegt),"verdraengt":\#(verdraengt)}]"#)
    }

    private nonisolated static func imWeg(_ n: Int) -> Attrappe.Antwort {
        .fehler("23P01", "\(n) Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen.")
    }

    private nonisolated static let ohneNetz = Attrappe.Antwort.netzfehler(.networkConnectionLost)
    private nonisolated static let ohnePlan = Attrappe.Antwort.netzfehler(.timedOut)

    /// Die Sperrung, die der ✓ auf Platz 5 um 10 Uhr anlegt, so wie der Plan sie zeigt.
    private nonisolated static func sperrung(_ anders: [String: Any] = [:]) -> [String: Any] {
        buchung("aa", [
            "sorte": "sperrung", "art_schluessel": "platzpflege", "art_name": "Platzpflege", "titel": NSNull(), "bucher_id": NSNull(),
            "bucher_name": NSNull(), "ist_eigene": NSNull(), "gaeste": [String](),
        ].merging(anders) { $1 })
    }

    /// Die Unterseite mit dem ✓: Platz 5 morgen um 10 Uhr sperren oder „Linien erneuern“ auf Platz 3 bearbeiten.
    private func oeffne(_ weg: Weg, plan: Attrappe.Antwort = plan(), gross: Bool = false, line: UInt = #line) async {
        a.setze("tagesplan", plan)
        if weg.knopf == Self.sperren.knopf {
            a.setze("ich", json: Beispiel.text("ich-admin")!)
            zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen, platzId: Self.platz5, minute: 600)))
            zeige(gross: gross)
            await sieht("10:00 – 11:00", line: line)
            await buehne.atme(0.6)
            await rolleZu("Stattdessen sperren", line: line)
            XCTAssertTrue(buehne.tippe("Stattdessen sperren", genau: false), line: line)
        } else {
            await karte("Linien erneuern", platzrechte: true, knopf: "Sperrung aufheben", gross: gross, line: line)
            XCTAssertTrue(buehne.tippe("Bearbeiten"), line: line)
        }
        await erreicht(weg.knopf, line: line) { self.frei(weg.knopf) }
        await buehne.atme(0.6)
    }

    private func schreibe(_ text: String, line: UInt = #line) async {
        await rolleZu(Self.grundfeld, line: line)
        let geschrieben = await buehne.tippeText(text, feld: Self.grundfeld)
        XCTAssertTrue(geschrieben, "\(buehne.texte())", line: line)
        await buehne.atme(0.2)
    }

    private func verdraengen(_ weg: Weg) -> [Bool] { a.aufrufe(weg.rpc).map { $0.werte["p_verdraengen"] as? Bool ?? false } }

    // MARK: - Erfolg

    func testErfolgSchliesstSofort() async {
        for weg in Self.wege {
            a.setze(weg.rpc, Self.gesperrt())
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await blattZu()
            await sieht(weg.erfolg)
            XCTAssertEqual(verdraengen(weg), [false])
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success])
        XCTAssertEqual(angesagt, [], "Die Leiste liest sich selbst vor.")
    }

    /// Zwei Tipps im selben Augenblick, bevor das Blatt neu gezeichnet ist.
    func testDoppeltippSendetEinmal() async {
        for weg in Self.wege {
            a.setze(weg.rpc, .spaeter(#"[{"angelegt":1,"verdraengt":0}]"#, nach: 0.3))
            await oeffne(weg)
            buehne.tippe(weg.knopf)
            buehne.tippe(weg.knopf)
            await blattZu()
            XCTAssertEqual(a.aufrufe(weg.rpc).count, 1, weg.name)
            buehne.raeumeAb()
        }
    }

    // MARK: - Keine Antwort

    /// Was sonst noch keine Antwort ist, steht in DatenschichtTests.
    func testOhneAntwortBleibtOffen() async {
        let antworten = [("gekappt", Self.ohneNetz), ("HTML", Self.html)]
        for weg in Self.wege {
            for (fall, antwort) in antworten {
                let bisher = haptik.count
                a.setze(weg.rpc) { [a] _ in
                    a.setze("tagesplan", Self.ohnePlan)
                    return antwort
                }
                await oeffne(weg)
                await sende(weg.knopf, weg.rpc)
                await sieht(weg.offen)
                XCTAssertTrue(blattOffen, "\(weg.name), \(fall)")
                XCTAssertFalse(buehne.enthaelt(weg.erfolg), "\(weg.name), \(fall)")
                XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.error], "\(weg.name), \(fall)")
                await gelesen(weg.knopf)
                buehne.raeumeAb()
            }
            XCTAssertEqual(angesagt.filter { $0 == weg.offen }.count, antworten.count)
        }
    }

    /// Gesperrt ist der Platz, nur die Antwort kam nicht.
    func testSperrenSiehtImPlanNach() async {
        for (grund, antwort) in [("", Self.ohneNetz), ("Linien", Self.html)] {
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", Self.plan(Self.sperrung(grund.isEmpty ? [:] : ["titel": grund])))
                return antwort
            }
            await oeffne(Self.sperren)
            if !grund.isEmpty { await schreibe(" \(grund) ") }
            await sende("Sperren", "sperrung_anlegen")
            await blattZu()
            await sieht("Gesperrt.")
            XCTAssertFalse(buehne.enthaelt("nicht mehr frei"), "Dort steht jetzt die eigene Sperrung.")
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// Nur was in allem stimmt und vorher nicht dort stand, ist die eigene Sperrung.
    func testFremdeSperrungIstKeinErfolg() async {
        let beginn = Zeit.berlinTime(day: Self.morgen, minutes: 600)
        let faelle: [(String, [String: Any])] = [
            ("anderer Grund", ["titel": "Regen"]), ("kürzer", ["ende": Zeit.iso(beginn + 1800)]), ("länger", ["ende": Zeit.iso(beginn + 7200)]),
            ("anderer Platz", ["platz_id": "2bb410d8-ebdf-4fca-98b6-8f2c51f22250"]), ("andere Kategorie", ["art_schluessel": "training"]),
            ("Buchung", ["sorte": "buchung"]), ("Serientermin", ["serie_id": "e114751e-2ebd-42a6-b5a4-544e410805c0"]), ("andere Zeit", ["beginn": Zeit.iso(beginn + 1800)]),
        ]
        for (fall, anders) in faelle {
            let plan = Self.plan(Self.sperrung(anders))
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", plan)
                return Self.ohneNetz
            }
            await oeffne(Self.sperren)
            await sende("Sperren", "sperrung_anlegen")
            await sieht(Self.sperren.offen)
            XCTAssertTrue(blattOffen, fall)
            XCTAssertFalse(buehne.enthaelt("Gesperrt."), fall)
            buehne.raeumeAb()
        }
        // Dieselbe Sperrung stand schon vor diesem Versuch im Plan.
        a.setze("sperrung_anlegen") { [a] _ in
            a.setze("tagesplan", Self.plan(Self.sperrung()))
            return .fehler("P0001", "Das geht nicht.")
        }
        await oeffne(Self.sperren)
        await sende("Sperren", "sperrung_anlegen")
        await sieht("Das geht nicht.")
        await sieht("Platz 5, 10:00 bis 11:00 Uhr, gesperrt")
        a.setze("sperrung_anlegen", Self.ohneNetz)
        await sende("Sperren", "sperrung_anlegen")
        await sieht(Self.sperren.offen)
        XCTAssertTrue(blattOffen)
    }

    /// Nach einem Versuch ohne Antwort liegt vielleicht nur die eigene Sperrung im Weg. Der Plan entscheidet, ob gefragt wird.
    func testZweiterVersuchNachOhneAntwort() async {
        for (fall, plan) in [("steht dort", Self.plan(Self.sperrung())), ("steht nicht dort", Self.plan()), ("kein Plan", Self.ohnePlan)] {
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", Self.ohnePlan)
                return Self.ohneNetz
            }
            await oeffne(Self.sperren)
            await sende("Sperren", "sperrung_anlegen")
            await sieht(Self.sperren.offen)
            await gelesen("Sperren")
            a.setze("sperrung_anlegen", Self.imWeg(1))
            a.setze("tagesplan", plan)
            let ergebnisse = haptik.count
            await sende("Sperren", "sperrung_anlegen")
            switch fall {
            case "steht dort":
                await blattZu()
                await sieht("Gesperrt.")
                XCTAssertEqual(haptik.last, .success)
            case "steht nicht dort":
                await erreicht("Rückfrage") { self.fragt }
                XCTAssertEqual(haptik.count, ergebnisse)
            default:
                await erreicht("Ergebnis") { self.haptik.count > ergebnisse }
                await sieht(Self.sperren.offen)
                XCTAssertFalse(fragt, "Vielleicht ginge es um die eigene Sperrung.")
            }
            buehne.raeumeAb()
        }
        XCTAssertFalse(verdraengen(Self.sperren).contains(true))
    }

    /// Beim ersten Versuch kam vielleicht schon eine Sperrung auf Platz 4 dazu. Bei anderen Plaetzen oder zu einer anderen Zeit
    /// naehme die Datenbank sie nicht wieder weg und saehe sie auch nicht im Weg.
    func testAndereAenderungNachOhneAntwort() async throws {
        let (m, v) = (PlaetzeModell(a.sitzung(), zustand), Vorgang())
        a.setze("tagesplan", Self.plan())
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        m.datum = Self.morgen
        await m.laden()
        let sperre = try XCTUnwrap(m.belegung.first { $0.titel == "Linien erneuern" })
        let (drei, vier) = (m.plaetze[2].id, m.plaetze[3].id)
        func aendere(_ plaetze: [String], von: Int, _ id: String? = nil, dabei: () -> Void = {}) async {
            v.vergiss()
            m.sperreAendern(
                v, id ?? sperre.belegungId, platzIds: plaetze, tag: Self.morgen, von: von, bis: von + 60, typ: "platzpflege", grund: "",
                verdraengen: false
            ) { _ in true }
            dabei()
            await erreicht("fertig") { !v.gesperrt && !m.laeuft }
        }
        m.oeffne(sperre)
        a.setze("sperrung_aendern", Self.ohneNetz)
        await aendere([drei, vier], von: 600)
        for (plaetze, von) in [([drei], 600), ([drei, Self.platz5], 600), ([drei, vier], 780)] {
            await aendere(plaetze, von: von)
            XCTAssertEqual(
                v.fehler?.text,
                "Nicht gesendet: Deine vorige Änderung ist vielleicht schon gespeichert. Schließe das Blatt, lade neu und sieh zuerst nach."
            )
            XCTAssertEqual(a.aufrufe("sperrung_aendern").count, 1, "\(plaetze.count) Plätze, \(von)")
        }
        // Dieselbe noch einmal ist harmlos, und wer das Blatt neu oeffnet, hat nachgesehen.
        await aendere([vier, drei], von: 600)
        XCTAssertEqual(v.fehler?.text, Self.aendern.offen)
        XCTAssertEqual(a.aufrufe("sperrung_aendern").count, 2)
        m.oeffne(sperre)
        await aendere([drei], von: 780)
        XCTAssertEqual(a.aufrufe("sperrung_aendern").count, 3)
        // Blatt zu und ein anderes auf, bevor die Antwort ausbleibt: Die andere Sperrung geht das nichts an.
        let andere = try XCTUnwrap(m.belegung.first { $0.belegungId != sperre.belegungId && m.oeffnebar($0) })
        await aendere([drei, vier], von: 600) { m.oeffne(andere) }
        await aendere([drei], von: 780, andere.belegungId)
        XCTAssertEqual(a.aufrufe("sperrung_aendern").count, 5)
    }

    // MARK: - Nein

    /// Ein Nein bleibt ein Nein, auch wenn der Plan die Sperrung schon zeigt. Der Grund gilt der alten Eingabe.
    func testNein() async {
        for weg in Self.wege {
            a.setze(weg.rpc) { [a] _ in
                a.setze("tagesplan", Self.plan(Self.sperrung()))
                return .fehler("23514", "Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später.")
            }
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await sieht("schon gespielt")
            XCTAssertTrue(blattOffen)
            XCTAssertFalse(buehne.enthaelt("Keine Antwort"))
            await schreibe("Regen")
            XCTAssertFalse(buehne.enthaelt("schon gespielt"), "\(buehne.texte())")
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.error, .error])
        XCTAssertEqual(angesagt.filter { $0.contains("schon gespielt") }.count, 2)
    }

    // MARK: - Buchungen im Weg

    /// Weder Erfolg noch Fehler. Das Ja gilt fuer genau einen Versuch, danach fragt der ✓ mit der neuen Zahl.
    func testVerdraengen() async {
        for weg in Self.wege {
            let bisher = haptik.count
            a.setze(weg.rpc, Self.imWeg(2))
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await erreicht("Rückfrage") { self.fragt }
            XCTAssertEqual(haptik.count, bisher)
            XCTAssertTrue(angesagt.allSatisfy { !$0.contains("Zeitraum") }, "\(angesagt)")
            for (antwort, grund) in [(Attrappe.Antwort.fehler("P0001", "Das geht nicht mehr."), "Das geht nicht mehr."), (Self.ohneNetz, weg.offen)] {
                a.setze(weg.rpc) { [a] _ in
                    if case .netzfehler = antwort { a.setze("tagesplan", Self.ohnePlan) }
                    return antwort
                }
                await imDialog(verdraengen(weg).contains(true) ? "1 Buchung verdrängen" : "2 Buchungen verdrängen")
                await sieht(grund)
                XCTAssertEqual(verdraengen(weg).last, true)
                XCTAssertTrue(blattOffen)
                await gelesen(weg.knopf)
                a.setze("tagesplan", Self.plan())
                a.setze(weg.rpc, Self.imWeg(1))
                await sende(weg.knopf, weg.rpc)
                XCTAssertEqual(verdraengen(weg).last, false, "Das Ja war verbraucht.")
                await erreicht("Rückfrage mit neuer Zahl") { self.fragt }
            }
            a.setze(weg.rpc, Self.gesperrt(verdraengt: 1))
            await imDialog("1 Buchung verdrängen")
            await blattZu()
            await sieht(weg.knopf == "Sperren" ? "Gesperrt." : "Sperrung geändert, 1 Buchung verdrängt.")
            XCTAssertEqual(verdraengen(weg), [false, true, false, true, false, true])
            XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.error, .error, .success])
            buehne.raeumeAb()
        }
    }

    // MARK: - Zurueck und Schliessen

    /// Zurueck von der Unterseite, waehrend der ✓ sendet: Der Grund steht auf der Karte, ein Erfolg schliesst sie. Zum
    /// Verdraengen kann dort niemand mehr gefragt werden.
    func testZurueckWaehrendDesSendens() async {
        let nein = "Das geht nicht mehr.", imWeg = "Nicht gespeichert: 2 Buchungen liegen im Weg."
        for weg in Self.wege {
            for (antwort, imGehen, grund) in [
                (Attrappe.Antwort.fehler("P0001", nein), false, nein), (.fehler("P0001", nein), true, nein), (Self.imWeg(2), false, imWeg),
                (Self.gesperrt(), false, nil),
            ] as [(Attrappe.Antwort, Bool, String?)] {
                let bisher = haptik.count
                let gruppe = warteschlange(weg.rpc, antwort)
                let eingabe = weg.knopf == "Sperren" ? Self.grundfeld : "Platz 4"
                await oeffne(weg)
                XCTAssertTrue(frei(eingabe), "\(buehne.texte())")
                await sende(weg.knopf, weg.rpc)
                await erreicht("Kreisel") { !self.buehne.knoten().contains { $0.label == weg.knopf } }
                await erreicht("Eingaben ruhen") { !self.frei(eingabe) }
                let (vorn, kartenknopf) = weg.knopf == "Sperren" ? ("Stattdessen sperren", "Platz 5 buchen") : ("Linien erneuern", "Bearbeiten")
                if imGehen {
                    await zurueck(animiert: true) { gruppe.leave() }
                } else {
                    await zurueck()
                    await sieht(vorn)
                    XCTAssertFalse(frei(kartenknopf), "Solange etwas läuft, geht nichts Zweites hinaus.")
                    gruppe.leave()
                }
                if let grund {
                    await sieht(grund)
                    XCTAssertTrue(blattOffen)
                    XCTAssertFalse(fragt)
                    XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.error])
                    if weg.knopf != "Sperren" { await erreicht("Karte wieder frei") { self.frei(kartenknopf) } }
                } else {
                    await blattZu()
                    await sieht(weg.erfolg)
                    XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.success])
                }
                buehne.raeumeAb()
            }
        }
    }

    /// Das ganze Blatt ist zu, bevor die Antwort kommt: Die Leiste dahinter sagt es.
    func testBlattZuWaehrendDesSendens() async {
        for weg in Self.wege {
            let vielleicht = weg.offen.replacingOccurrences(of: "Schließe das Blatt, lade", with: "Lade")
            for (antwort, text) in [
                (Self.gesperrt(), weg.erfolg), (Self.ohneNetz, vielleicht), (Self.imWeg(1), "Nicht gespeichert: 1 Buchung liegt im Weg."),
            ] {
                let bisher = haptik.count
                let gruppe = DispatchGroup()
                gruppe.enter()
                a.setze(weg.rpc, .unterwegs(gruppe) { [a] in
                    if case .netzfehler = antwort { a.setze("tagesplan", Self.ohnePlan) }
                    return antwort
                })
                await oeffne(weg)
                await sende(weg.knopf, weg.rpc)
                await zurueck()
                await erreicht("✕") { self.buehne.tippe("Schließen") || self.buehne.tippe("Abbrechen") }
                await blattZu()
                gruppe.leave()
                await sieht(text)
                XCTAssertEqual(haptik.count, bisher + 1, "\(weg.name): \(text)")
                buehne.raeumeAb()
            }
        }
    }

    /// Wer gleich das naechste Blatt oeffnet, saehe die Meldung dahinter nicht. Ihre Frist laeuft erst, wenn es zu ist.
    func testMeldungWartetHinterDemNaechstenBlatt() async {
        let gruppe = warteschlange("sperrung_aendern", Self.ohneNetz)
        await oeffne(Self.aendern, plan: Self.plan(Self.sperrung(["titel": "Regen"])))
        await sende(Self.aendern.knopf, Self.aendern.rpc)
        await zurueck()
        XCTAssertTrue(buehne.tippe("Schließen"))
        await blattZu()
        XCTAssertTrue(buehne.tippe("Platz 5, 10:00 bis 11:00 Uhr, gesperrt", genau: false))
        await erreicht("Blatt") { self.blattOffen }
        gruppe.leave()
        let meldung = Self.aendern.offen.replacingOccurrences(of: "Schließe das Blatt, lade", with: "Lade")
        await sieht(meldung)
        // Laenger als die Frist von vier Sekunden.
        await buehne.atme(5)
        XCTAssertTrue(buehne.tippe("Schließen"))
        await blattZu()
        XCTAssertTrue(buehne.enthaelt(meldung))
        await erreicht("Frist") { !self.buehne.enthaelt(meldung) }
    }

    /// Die gewaehlte Stunde ist jetzt belegt. Warum nicht gesperrt wurde, sagt mehr als "nicht mehr frei".
    func testNeuerPlanErsetztDenGrundNicht() async {
        let gruppe = warteschlange("sperrung_anlegen", Self.imWeg(1))
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        a.setze("tagesplan", Self.plan())
        zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen)))
        zeige()
        await sieht("Platz 5, frei von 08:00")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Platz 5, frei von 08:00", genau: false))
        await erreicht("Auswahl") { self.buehne.tippe("Platz 5 um 08:00 Uhr buchen") }
        await erreicht("Blatt") { self.blattOffen }
        await buehne.atme(0.6)
        await rolleZu("Stattdessen sperren")
        XCTAssertTrue(buehne.tippe("Stattdessen sperren", genau: false))
        await sende("Sperren", "sperrung_anlegen")
        await zurueck()
        XCTAssertTrue(buehne.tippe("Abbrechen"))
        await blattZu()
        let beginn = Zeit.berlinTime(day: Self.morgen, minutes: 480)
        a.setze("tagesplan", Self.plan(Self.buchung("ff", ["beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600)])))
        gruppe.leave()
        await erreicht("Auswahl weg") { !self.buehne.enthaelt("Platz 5 um ") }
        XCTAssertTrue(buehne.enthaelt("Nicht gespeichert: 1 Buchung liegt im Weg."), "\(buehne.texte())")
    }

    /// Der Grund des letzten Versuchs steht nicht mehr da, wenn man die Unterseite verlaesst und neu oeffnet.
    func testGrundGehtMitDerUnterseite() async {
        for weg in Self.wege {
            a.setze(weg.rpc, .fehler("P0001", "Das geht nicht mehr."))
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await sieht("Das geht nicht mehr.")
            await zurueck()
            XCTAssertFalse(buehne.enthaelt("Das geht nicht mehr."), weg.name)
            XCTAssertTrue(buehne.tippe(weg.knopf == "Sperren" ? "Stattdessen sperren" : "Bearbeiten", genau: false))
            await erreicht(weg.knopf) { self.frei(weg.knopf) }
            XCTAssertFalse(buehne.enthaelt("Das geht nicht mehr."), weg.name)
            buehne.raeumeAb()
        }
    }

    // MARK: - Lesbar

    /// Der Grund steht fest unten und ganz im Bild, auch in der groessten Schrift.
    func testGrundImBild() async {
        for weg in Self.wege {
            for gross in [false, true] {
                a.setze(weg.rpc) { [a] _ in
                    a.setze("tagesplan", Self.ohnePlan)
                    return Self.ohneNetz
                }
                await oeffne(weg, gross: gross)
                await sende(weg.knopf, weg.rpc)
                await imBild(weg.offen, "\(weg.rpc)\(gross ? "-gross" : "")")
            }
        }
    }
}
