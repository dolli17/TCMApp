import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Platz sperren und Sperrung bearbeiten im Tab Plaetze: Der ✓ oben sagt, was passiert ist, auch ohne Antwort, und fragt nach,
 * wenn Buchungen im Weg liegen (docs/design/bewegung.md, Abschnitt 3 bis 5). Was man sieht, ueber die echte Oberflaeche;
 * was das Modell entscheidet, direkt dort: Auf der CI kostet jeder Aufbau der Seite Sekunden.
 */
final class PlaetzeSperrenTests: PlaetzeTestfall {
    private struct Weg {
        let name: String, knopf: String, rpc: String, erfolg: String, offen: String
        var sperrt: Bool { rpc == "sperrung_anlegen" }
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
    private func oeffne(_ weg: Weg, plan: Attrappe.Antwort = plan(), line: UInt = #line) async {
        a.setze("tagesplan", plan)
        if weg.sperrt {
            a.setze("ich", json: Beispiel.text("ich-admin")!)
            zustand.oeffne(.plan(Platzwunsch(tag: Self.morgen, platzId: Self.platz5, minute: 600)))
            await buehne.ohneBewegung {
                zeige()
                await sieht("10:00 – 11:00", line: line)
            }
            await rolleZu("Stattdessen sperren", line: line)
        } else {
            await karte("Linien erneuern", platzrechte: true, knopf: "Sperrung aufheben", line: line)
        }
        await buehne.ohneBewegung {
            XCTAssertTrue(buehne.tippe(weg.sperrt ? "Stattdessen sperren" : "Bearbeiten", genau: !weg.sperrt), line: line)
            await erreicht(weg.knopf, line: line) { self.frei(weg.knopf) }
        }
    }

    private func schreibe(_ text: String, line: UInt = #line) async {
        await rolleZu(Self.grundfeld, line: line)
        let geschrieben = await buehne.tippeText(text, feld: Self.grundfeld)
        XCTAssertTrue(geschrieben, "\(buehne.texte())", line: line)
        await buehne.ruhe(0.2)
    }

    private func verdraengen(_ weg: Weg) -> [Bool] { a.aufrufe(weg.rpc).map { $0.werte["p_verdraengen"] as? Bool ?? false } }

    // MARK: - Direkt am Modell

    /// Wie `oeffne`, ohne Oberflaeche.
    private func modell(_ weg: Weg, plan: Attrappe.Antwort = plan()) async throws -> (PlaetzeModell, Vorgang) {
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        a.setze("tagesplan", plan)
        let m = PlaetzeModell(a.sitzung(), zustand)
        m.datum = Self.morgen
        await m.laden()
        if weg.sperrt {
            m.auswahl = Auswahl(courtId: Self.platz5, minute: 600, bis: 660)
            m.buchenAuf(try XCTUnwrap(m.platz(Self.platz5)), minute: 600)
        } else {
            m.oeffne(try XCTUnwrap(m.belegung.first { $0.titel == "Linien erneuern" }))
        }
        XCTAssertNotNil(m.fenster)
        return (m, Vorgang())
    }

    /// Ein ✓ bis zur Antwort und dem neuen Plan. Gibt zurueck, wonach er fragte. `dabei` laeuft, wenn die Anfrage draussen ist.
    private func haken(_ weg: Weg, _ m: PlaetzeModell, _ v: Vorgang, grund: String = "", dabei: () -> Void = {}) async -> [Int] {
        var gefragt: [Int] = []
        let frage: (Int) -> Bool = {
            gefragt.append($0)
            return true
        }
        let bisher = a.aufrufe(weg.rpc).count
        v.vergiss()
        if weg.sperrt {
            m.sperren(
                v, courtId: Self.platz5, tag: Self.morgen, von: 600, bis: 660, typ: "platzpflege", grund: grund, verdraengen: false, frage: frage
            )
        } else if case let .verwalten(b, _, _)? = m.fenster {
            m.sperreAendern(
                v, b.belegungId, platzIds: [b.platzId], tag: Self.morgen, von: 600, bis: 660, typ: "platzpflege", grund: grund,
                verdraengen: false, frage: frage
            )
        }
        await erreicht(weg.rpc) { self.a.aufrufe(weg.rpc).count > bisher }
        dabei()
        await erreicht("Antwort") { !v.laeuft && !m.laeuft }
        await m.laden(still: true)
        return gefragt
    }

    /// Jede Antwort, bei offenem Blatt und wenn es schon zu ist. Was sonst noch keine Antwort ist, steht in DatenschichtTests.
    func testJedeAntwort() async throws {
        let nein = "Im Zeitraum liegen Buchungen, die schon gespielt sind. Beginne die Sperrung später."
        for weg in Self.wege {
            let vielleicht = weg.offen.replacingOccurrences(of: "Schließe das Blatt, lade", with: "Lade")
            for (fall, antwort, plan, imBlatt, dahinter) in [
                ("Erfolg", Self.gesperrt(), Self.plan(Self.sperrung()), nil, weg.erfolg),
                ("gekappt", Self.ohneNetz, Self.ohnePlan, weg.offen, vielleicht),
                ("HTML", Self.html, Self.ohnePlan, weg.offen, vielleicht),
                // Auch wenn der Plan die Sperrung schon zeigt.
                ("Nein", .fehler("23514", nein), Self.plan(Self.sperrung()), nein, nein),
                ("im Weg", Self.imWeg(1), Self.plan(Self.sperrung()), nil, "Nicht gespeichert: 1 Buchung liegt im Weg."),
            ] as [(String, Attrappe.Antwort, Attrappe.Antwort, String?, String)] {
                for zu in [false, true] {
                    let (m, v) = try await modell(weg)
                    let (gespuert, gesagt, wo) = (haptik.count, angesagt.count, "\(weg.name), \(fall), Blatt zu: \(zu)")
                    let gruppe = DispatchGroup()
                    gruppe.enter()
                    a.setze(weg.rpc, .unterwegs(gruppe) { [a] in
                        a.setze("tagesplan", plan)
                        return antwort
                    })
                    let gefragt = await haken(weg, m, v) {
                        if zu {
                            m.schliesseFenster()
                            v.vergiss()
                        }
                        gruppe.leave()
                    }
                    let (erfolg, fragt) = (fall == "Erfolg", fall == "im Weg" && !zu)
                    XCTAssertEqual(gefragt, fragt ? [1] : [], wo)
                    XCTAssertEqual(Array(haptik.dropFirst(gespuert)), fragt ? [] : [erfolg ? .success : .error], wo)
                    XCTAssertEqual(m.fenster == nil, erfolg || zu, wo)
                    XCTAssertEqual(v.fehler?.text, zu ? nil : imBlatt, wo)
                    XCTAssertEqual(m.meldung?.text, erfolg || zu ? dahinter : nil, wo)
                    XCTAssertEqual(m.meldung.map(\.ok), erfolg || zu ? erfolg : nil, wo)
                    // Die Leiste liest sich selbst vor.
                    XCTAssertEqual(Array(angesagt.dropFirst(gesagt)), zu ? [] : imBlatt.map { [$0] } ?? [], wo)
                }
            }
        }
    }

    // MARK: - Nachsehen im Plan

    /// Gesperrt ist der Platz, nur die Antwort kam nicht.
    func testSperrenSiehtImPlanNach() async throws {
        for (grund, antwort) in [("", Self.ohneNetz), ("Linien", Self.html)] {
            let (m, v) = try await modell(Self.sperren)
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", Self.plan(Self.sperrung(grund.isEmpty ? [:] : ["titel": grund])))
                return antwort
            }
            _ = await haken(Self.sperren, m, v, grund: grund.isEmpty ? "" : " \(grund) ")
            XCTAssertNil(m.fenster)
            XCTAssertNil(m.auswahl)
            XCTAssertEqual(m.meldung?.text, "Gesperrt.", "Dort steht jetzt die eigene Sperrung, „nicht mehr frei“ wäre falsch.")
        }
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// Nur was in allem stimmt und vorher nicht dort stand, ist die eigene Sperrung.
    func testFremdeSperrungIstKeinErfolg() async throws {
        let beginn = Zeit.berlinTime(day: Self.morgen, minutes: 600)
        let faelle: [(String, [String: Any])] = [
            ("anderer Grund", ["titel": "Regen"]), ("kürzer", ["ende": Zeit.iso(beginn + 1800)]), ("länger", ["ende": Zeit.iso(beginn + 7200)]),
            ("anderer Platz", ["platz_id": "2bb410d8-ebdf-4fca-98b6-8f2c51f22250"]), ("andere Kategorie", ["art_schluessel": "training"]),
            ("Buchung", ["sorte": "buchung"]), ("Serientermin", ["serie_id": "e114751e-2ebd-42a6-b5a4-544e410805c0"]), ("andere Zeit", ["beginn": Zeit.iso(beginn + 1800)]),
        ]
        func offen(_ m: PlaetzeModell, _ v: Vorgang, _ fall: String) {
            XCTAssertEqual(v.fehler?.text, Self.sperren.offen, fall)
            XCTAssertNotNil(m.fenster, fall)
            XCTAssertNil(m.meldung, fall)
            XCTAssertEqual(haptik.last, .error, fall)
        }
        for (fall, anders) in faelle {
            let (plan, (m, v)) = (Self.plan(Self.sperrung(anders)), try await modell(Self.sperren))
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", plan)
                return Self.ohneNetz
            }
            _ = await haken(Self.sperren, m, v)
            offen(m, v, fall)
        }
        // Dieselbe Sperrung stand schon vor diesem Versuch im Plan.
        let (m, v) = try await modell(Self.sperren)
        a.setze("sperrung_anlegen") { [a] _ in
            a.setze("tagesplan", Self.plan(Self.sperrung()))
            return .fehler("P0001", "Das geht nicht.")
        }
        _ = await haken(Self.sperren, m, v)
        XCTAssertEqual(v.fehler?.text, "Das geht nicht.")
        a.setze("sperrung_anlegen", Self.ohneNetz)
        _ = await haken(Self.sperren, m, v)
        offen(m, v, "stand schon dort")
    }

    /// Nach einem Versuch ohne Antwort liegt vielleicht nur die eigene Sperrung im Weg. Der Plan entscheidet, ob gefragt wird.
    func testZweiterVersuchNachOhneAntwort() async throws {
        for (fall, plan) in [("steht dort", Self.plan(Self.sperrung())), ("steht nicht dort", Self.plan()), ("kein Plan", Self.ohnePlan)] {
            let (m, v) = try await modell(Self.sperren)
            a.setze("sperrung_anlegen") { [a] _ in
                a.setze("tagesplan", Self.ohnePlan)
                return Self.ohneNetz
            }
            _ = await haken(Self.sperren, m, v)
            XCTAssertEqual(v.fehler?.text, Self.sperren.offen, fall)
            a.setze("sperrung_anlegen", Self.imWeg(1))
            a.setze("tagesplan", plan)
            let bisher = haptik.count
            let gefragt = await haken(Self.sperren, m, v)
            let neu = Array(haptik.dropFirst(bisher))
            switch fall {
            case "steht dort":
                XCTAssertNil(m.fenster)
                XCTAssertEqual(m.meldung?.text, "Gesperrt.")
                XCTAssertEqual(neu, [.success])
            case "steht nicht dort":
                XCTAssertEqual(gefragt, [1])
                XCTAssertEqual(neu, [])
            default:
                XCTAssertEqual(gefragt, [], "Vielleicht ginge es um die eigene Sperrung.")
                XCTAssertEqual(v.fehler?.text, Self.sperren.offen)
                XCTAssertEqual(neu, [.error])
            }
        }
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

    // MARK: - Ueber die Oberflaeche

    /// Zwei Tipps im selben Augenblick, bevor das Blatt neu gezeichnet ist, senden einmal. Danach schliesst es sofort.
    func testDoppeltippUndErfolg() async {
        for weg in Self.wege {
            a.setze(weg.rpc, .spaeter(#"[{"angelegt":1,"verdraengt":0}]"#, nach: 0.3))
            await oeffne(weg)
            buehne.tippe(weg.knopf)
            buehne.tippe(weg.knopf)
            await erreicht(weg.rpc) { self.a.aufrufe(weg.rpc).count > 0 }
            await blattZu()
            await sieht(weg.erfolg)
            XCTAssertEqual(verdraengen(weg), [false], weg.name)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success])
        XCTAssertEqual(angesagt, [], "Die Leiste liest sich selbst vor.")
    }

    /// Der Grund steht fest unten und ganz im Bild, auch in der groessten Schrift. Ein Nein gilt nur der alten Eingabe.
    func testGrundImBild() async {
        for weg in Self.wege {
            let (gespuert, gesagt) = (haptik.count, angesagt.count)
            a.setze(weg.rpc, .fehler("P0001", "Das geht nicht mehr."))
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await sieht("Das geht nicht mehr.")
            if weg.sperrt { await schreibe("Regen") } else { XCTAssertTrue(buehne.tippe("Platz 4")) }
            await erreicht("Grund weg") { !self.buehne.enthaelt("Das geht nicht mehr.") }
            a.setze(weg.rpc) { [a] _ in
                a.setze("tagesplan", Self.ohnePlan)
                return Self.ohneNetz
            }
            await sende(weg.knopf, weg.rpc)
            if weg.sperrt { XCTAssertEqual(a.aufrufe(weg.rpc).last?.text("p_titel"), "Regen") }
            await steht(weg.offen, weg.rpc)
            XCTAssertTrue(blattOffen)
            XCTAssertEqual(Array(haptik.dropFirst(gespuert)), [.error, .error], weg.name)
            XCTAssertEqual(Array(angesagt.dropFirst(gesagt)), ["Das geht nicht mehr.", weg.offen])
            let hoehe = lage(weg.offen)?.height ?? .infinity
            buehne.fenster.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
            await erreicht("große Schrift") { (self.lage(weg.offen)?.height ?? 0) > hoehe * 1.3 }
            await steht(weg.offen, "\(weg.rpc)-gross")
            await gelesen(weg.knopf)
            buehne.raeumeAb()
        }
    }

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
            // Das Ja merkt sich der Haken, den beide Seiten teilen: Dafuer genuegt eine.
            let gescheitert = [(Attrappe.Antwort.fehler("P0001", "Das geht nicht mehr."), "Das geht nicht mehr."), (Self.ohneNetz, weg.offen)]
            for (antwort, grund) in weg.sperrt ? gescheitert : [] {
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
            await imDialog(weg.sperrt ? "1 Buchung verdrängen" : "2 Buchungen verdrängen")
            await blattZu()
            await sieht(weg.sperrt ? "Gesperrt." : "Sperrung geändert, 1 Buchung verdrängt.")
            XCTAssertEqual(verdraengen(weg), weg.sperrt ? [false, true, false, true, false, true] : [false, true])
            XCTAssertEqual(Array(haptik.dropFirst(bisher)), weg.sperrt ? [.error, .error, .success] : [.success])
            buehne.raeumeAb()
        }
    }

    // MARK: - Zurueck und Schliessen

    /// Zurueck von der Unterseite, waehrend der ✓ sendet: Der Grund steht auf der Karte, ein Erfolg schliesst sie. Zum
    /// Verdraengen kann dort niemand mehr gefragt werden. Was schon auf der Unterseite stand, geht mit ihr.
    func testZurueckWaehrendDesSendens() async {
        for weg in Self.wege {
            let (eingabe, vorn, kartenknopf) = weg.sperrt ? (Self.grundfeld, "Stattdessen sperren", "Platz 5 buchen")
                : ("Platz 4", "Linien erneuern", "Bearbeiten")
            func wiederVor() async {
                await erreicht("wieder vor") { self.buehne.tippe(weg.sperrt ? vorn : kartenknopf, genau: false) }
                await erreicht(weg.knopf) { self.frei(weg.knopf) }
                await buehne.ruhe(0.6)
            }
            a.setze(weg.rpc, .fehler("P0001", "Das geht nicht."))
            await oeffne(weg)
            await sende(weg.knopf, weg.rpc)
            await sieht("Das geht nicht.")
            await zurueck()
            XCTAssertFalse(buehne.enthaelt("Das geht nicht."), weg.name)
            await wiederVor()
            XCTAssertFalse(buehne.enthaelt("Das geht nicht."), weg.name)
            for (antwort, imGehen, grund) in [
                (Attrappe.Antwort.fehler("P0001", "Das ging nicht mehr."), false, "Das ging nicht mehr."),
                (.fehler("P0001", "Dafür war es zu spät."), true, "Dafür war es zu spät."),
                (Self.imWeg(2), false, "Nicht gespeichert: 2 Buchungen liegen im Weg."), (Self.gesperrt(), false, nil),
            ] as [(Attrappe.Antwort, Bool, String?)] {
                let bisher = haptik.count
                let gruppe = warteschlange(weg.rpc, antwort)
                XCTAssertTrue(frei(eingabe), "\(buehne.texte())")
                await sende(weg.knopf, weg.rpc)
                await erreicht("Kreisel") { !self.buehne.knoten().contains { $0.label == weg.knopf } }
                await erreicht("Eingaben ruhen") { !self.frei(eingabe) }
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
                    if !weg.sperrt { await erreicht("Karte wieder frei") { self.frei(kartenknopf) } }
                    await wiederVor()
                } else {
                    await blattZu()
                    await sieht(weg.erfolg)
                    XCTAssertEqual(Array(haptik.dropFirst(bisher)), [.success])
                }
            }
            buehne.raeumeAb()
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
        await buehne.atme(4.3)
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
        await buehne.ruhe(0.3)
        XCTAssertTrue(buehne.tippe("Platz 5, frei von 08:00", genau: false))
        await erreicht("Auswahl") { self.buehne.tippe("Platz 5 um 08:00 Uhr buchen") }
        await erreicht("Blatt") { self.blattOffen }
        await buehne.ruhe(0.6)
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
}
