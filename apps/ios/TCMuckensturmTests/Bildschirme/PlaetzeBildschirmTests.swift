import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Plaetze: Belegung, Spiele und das Buchungsblatt in seinen Formen (PlaetzeBildschirmfotoTest in apps/android).
final class PlaetzeBildschirmTests: BildschirmTestfall {
    private func plaetze(_ a: Attrappe, _ sicht: PlaetzeSicht = .belegung, offeneZuerst: Bool = false) -> some View {
        let zustand = PlaetzeZustand()
        zustand.sicht = sicht
        zustand.offeneZuerst = offeneZuerst
        return PlaetzeBildschirm().environment(zustand).environment(a.sitzung())
    }

    // MARK: - Belegung

    func testBelegung() async {
        let a = Attrappe()
        await pruefe("plaetze-raster", erwartet: ["Plätze", "Belegung", "Meine & offene Spiele", "Platz 1", "Platz 8", "Jugendtraining", "Linien erneuern", "Kontingent: 1 von 3"]) {
            plaetze(a)
        }
        XCTAssertEqual(
            Set(a.rpcs),
            // Die Glocke steht wie auf allen Tabs auch hier: meine_ungelesenen.
            ["plaetze_aktiv", "tagesplan", "mein_kontingent", "buchungsregeln", "belegungsarten_aktiv", "verzeichnis", "ich",
             "meine_ungelesenen"]
        )
        XCTAssertNil(a.letzte("verzeichnis")?["p_suche"], "Das ganze Verzeichnis, gesucht wird in der App")
        XCTAssertEqual(Set(a.aufrufe("belegungsarten_aktiv").compactMap { $0.text("p_sorte") }), ["buchung", "sperrung"])
    }

    func testBelegungLeer() async {
        let a = Attrappe()
        a.setze("tagesplan", json: "[]")
        await pruefe("plaetze-raster-leer", schemata: [.hell], erwartet: ["Plätze", "Platz 1"], nicht: ["Jugendtraining"]) { plaetze(a) }
    }

    func testBelegungFehler() async {
        let a = Attrappe()
        a.setze("tagesplan", .fehler("P0001", "Der Plan ist gerade nicht lesbar."))
        await pruefe("plaetze-raster-fehler", schemata: [.dunkel], erwartet: ["Plätze", "Der Plan ist gerade nicht lesbar.", "Noch einmal"]) {
            plaetze(a)
        }
    }

    func testBelegungLaedt() async {
        let a = Attrappe()
        a.allesHaengt()
        await pruefe("plaetze-raster-laedt", schemata: [.hell], erwartet: ["Plätze"], nicht: ["Platz 1", "Noch einmal"]) { plaetze(a) }
    }

    func testBelegungGrosseSchrift() async {
        let a = Attrappe()
        await pruefe("plaetze-schrift-gross", schemata: [.hell], schrift: .accessibility2, erwartet: ["Plätze", "Platz 1"]) { plaetze(a) }
    }

    // MARK: - Spiele

    func testSpiele() async {
        let a = Attrappe()
        await pruefe("plaetze-spiele", erwartet: ["Plätze", "Platz 3", "Platz 5", "Julia Stein", "Mitspielen"]) { plaetze(a, .spiele) }
        // Plaetze und Regeln fuer die Unterzeile, dieselbe wie auf der Belegung.
        XCTAssertEqual(Set(a.rpcs), ["meine_buchungen", "offene_spiele", "meine_ungelesenen", "plaetze_aktiv", "buchungsregeln"])
    }

    /// Zwei Gaeste heissen beide "Gast". Auf der Karte stehen so viele Kreise wie bei zwei verschiedenen Namen mit G.
    func testSpieleMitZweiGaesten() async throws {
        let a = Attrappe()
        let sitzung = a.sitzung()
        sitzung.starten()
        let da = await buehne.warte { sitzung.ich != nil }
        XCTAssertTrue(da)
        for (rpc, andere, spieler) in [("meine_buchungen", "offene_spiele", ["Noah Brandt"]), ("offene_spiele", "meine_buchungen", [])] {
            a.setze(andere, json: "[]")
            var bilder: [Data?] = []
            for zweiter in ["Gustav", "Gast"] {
                a.setze(rpc, json: Beispiel.veraendert(rpc) { zeilen in
                    zeilen.filter { $0["bucher_name"] as? String == "Julia Stein" }
                        .map { $0.merging(["spieler": spieler + ["Gast", zweiter], "frei": 1]) { $1 } }
                })
                let zustand = PlaetzeZustand()
                zustand.sicht = .spiele
                buehne.zeige(PlaetzeBildschirm().environment(zustand).environment(sitzung))
                let fehlt = await buehne.warteAuf(["Julia Stein"])
                XCTAssertEqual(fehlt, [], rpc)
                await buehne.atme(0.6)
                let bild = buehne.bild()
                haengeAn(bild, name: "plaetze-spiele-zwei-gaeste-\(rpc)-\(zweiter)")
                bilder.append(bild.pngData())
            }
            XCTAssertTrue(bilder[0] == bilder[1], "\(rpc): Es fehlt ein Kreis.")
        }
    }

    func testSpieleOffeneZuerst() async {
        let a = Attrappe()
        await pruefe("plaetze-spiele-offen", schemata: [.hell], erwartet: ["Julia Stein"]) { plaetze(a, .spiele, offeneZuerst: true) }
    }

    func testSpieleLeer() async {
        let a = Attrappe()
        a.setze("meine_buchungen", json: "[]")
        a.setze("offene_spiele", json: "[]")
        await pruefe("plaetze-spiele-leer", schemata: [.hell], erwartet: ["Plätze"], nicht: ["Julia Stein"]) { plaetze(a, .spiele) }
    }

    func testSpieleFehler() async {
        let a = Attrappe()
        a.netzAus()
        await pruefe("plaetze-spiele-fehler", schemata: [.dunkel], erwartet: ["Plätze", DbFehler.verbindungsfehlerText]) { plaetze(a, .spiele) }
    }

    // MARK: - Buchungsblatt

    /// Ein geladenes Modell fuer morgen - dann liegt kein Termin in der Vergangenheit.
    private func modell(_ a: Attrappe, platzrechte: Bool = false) async -> PlaetzeModell {
        if platzrechte { a.setze("ich", json: Beispiel.text("ich-admin")!) }
        let m = PlaetzeModell(a.sitzung())
        m.datum = Beispiel.tag(1)
        await m.laden()
        XCTAssertNil(m.ladeFehler)
        XCTAssertEqual(m.plaetze.count, 8)
        XCTAssertEqual(m.darfPlaetze, platzrechte)
        return m
    }

    private func belegung(_ m: PlaetzeModell, _ endung: String) throws -> TagesBelegung {
        try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix(endung) }, "Belegung …\(endung) fehlt")
    }

    private func blatt(
        _ name: String, _ m: PlaetzeModell, _ fenster: Fenster, erwartet: [String], nicht: [String] = [],
        schemata: [Schema] = Schema.allCases
    ) async {
        await pruefe(name, schemata: schemata, erwartet: erwartet, nicht: nicht) { Buchungsblatt(modell: m, fenster: fenster) }
    }

    func testWunschBleibtBeiLadefehlerBisZumErneutenVersuch() async throws {
        let a = Attrappe()
        let m = await modell(a)
        let zustand = PlaetzeZustand()
        let id = m.plaetze[4].id
        zustand.oeffne(.plan(Platzwunsch(tag: m.datum, platzId: id, minute: 630)))
        a.setze("tagesplan", .fehler("P0001", "Plan nicht lesbar."))
        await m.laden()
        zustand.wunschEinloesen(m)
        XCTAssertNil(m.fenster)
        a.setze("tagesplan", json: "[]")
        await m.vonHand()
        zustand.wunschEinloesen(m)
        guard case let .buchen(platz, _, _, _, start) = m.fenster else { return XCTFail("Buchungsblatt fehlt") }
        XCTAssertEqual(platz, id)
        XCTAssertEqual(start, 630)
        XCTAssertNil(zustand.wunsch)
    }

    func testSperreAusVerwaltungOeffnetGenauDieSperre() async throws {
        let m = await modell(Attrappe(), platzrechte: true)
        let sperre = try belegung(m, "0003")
        m.nurFrei = true
        m.wunschOeffnen(Platzwunsch(tag: m.datum, sperreId: sperre.belegungId))
        guard case let .verwalten(b, _, tag) = m.fenster else { return XCTFail("Sperre fehlt") }
        XCTAssertEqual(b.belegungId, sperre.belegungId)
        XCTAssertEqual(tag, m.datum)
        XCTAssertFalse(m.nurFrei)
        m.schliesseFenster()
        m.wunschOeffnen(Platzwunsch(tag: m.datum, sperreId: "aufgehoben"))
        XCTAssertNil(m.fenster)
        XCTAssertNotNil(m.meldung)
    }

    func testWunschVonStart() async throws {
        let m = await modell(Attrappe())
        let belegt = try belegung(m, "0001")
        m.wunschOeffnen(Platzwunsch(tag: m.datum, platzId: belegt.platzId, minute: Zeit.minutesOf(belegt.beginn)))
        XCTAssertNil(m.fenster)
        XCTAssertTrue(m.nurFrei)
        let id = m.plaetze[4].id
        let halb = 10 * 60 + 30
        let zeile = try XCTUnwrap(m.freieZeiten(Date()).first { $0.minute == halb })
        XCTAssertTrue(zeile.plaetze.contains { $0.courtId == id })
        m.wunschOeffnen(Platzwunsch(tag: m.datum, platzId: id, minute: halb))
        guard case let .buchen(platz, _, tag, _, start) = m.fenster else { return XCTFail("Buchungsblatt fehlt") }
        XCTAssertEqual(platz, id)
        XCTAssertEqual(tag, m.datum)
        XCTAssertEqual(start, halb)
    }

    func testBlattBuchen() async throws {
        let m = await modell(Attrappe())
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        let fenster = try XCTUnwrap(m.fenster)
        await blatt("plaetze-buchen", m, fenster, erwartet: ["Platz 5", "Einzel", "Doppel", "Platz 5 buchen"])
    }

    func testBlattBuchenMitPlatzrechten() async throws {
        let m = await modell(Attrappe(), platzrechte: true)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        let fenster = try XCTUnwrap(m.fenster)
        // "Stattdessen sperren" steht unter dem grossen Kopf weiter unten.
        await pruefe("plaetze-buchen-platzrechte", schemata: [.hell], erwartet: ["Platz 5"], danach: { b in
            await b.rolle()
            let fehlt = await b.warteAuf(["Stattdessen sperren"])
            XCTAssertEqual(fehlt, [])
        }) { Buchungsblatt(modell: m, fenster: fenster) }
    }

    /// Kontingent aufgebraucht: statt des Blatts erscheint der Hinweis.
    func testBuchenOhneKontingent() async {
        let a = Attrappe()
        a.setze("mein_kontingent", json: #"[{"belegt":3,"erlaubt":3}]"#)
        let m = await modell(a)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        XCTAssertNil(m.fenster)
        XCTAssertEqual(m.meldung?.text, PlaetzeLogik.kontingentAusText)
    }

    func testBlattEigeneBuchung() async throws {
        let m = await modell(Attrappe())
        let b = try belegung(m, "0001")
        await blatt("plaetze-eigene-buchung", m, .verwalten(belegung: b, platzName: "Platz 1", tag: m.datum), erwartet: ["Platz 1", "Dein Spiel", "Erika Sommer", "Bearbeiten", "Buchung stornieren"],
            // Der Bucher steht als "Du" oben, nicht noch einmal unter den Mitspielern.
            nicht: ["Noah Brandt"])
    }

    /// Zwei Finger auf zwei ✕: Der zweite Tipp kommt, bevor das Blatt neu gezeichnet ist (TCM-161).
    func testZweiGaesteImSelbenMomentEntfernen() async throws {
        let a = Attrappe()
        a.setze("tagesplan") { anfrage in
            let text = Beispiel.veraendert("tagesplan") { zeilen in
                zeilen.map { z in
                    guard (z["belegung_id"] as? String)?.hasSuffix("0001") == true else { return z }
                    return z.merging(["spieler_ids": [String](), "gaeste": ["Gast A", "Gast B", "Gast C"]]) { _, neu in neu }
                }
            }
            return .json(anfrage.text("p_tag").map { text.replacingOccurrences(of: Beispiel.tag(0), with: $0) } ?? text)
        }
        let m = await modell(a)
        let b = try belegung(m, "0001")
        buehne.zeige(Buchungsblatt(modell: m, fenster: .verwalten(belegung: b, platzName: "Platz 1", tag: m.datum)))
        var fehlt = await buehne.warteAuf(["Bearbeiten"])
        XCTAssertEqual(fehlt, [])
        XCTAssertTrue(buehne.tippe("Bearbeiten"))
        fehlt = await buehne.warteAuf(["Gast A entfernen", "Gast B entfernen", "Gast C entfernen"])
        XCTAssertEqual(fehlt, [])

        let knoten = buehne.knoten()
        for name in ["Gast A entfernen", "Gast B entfernen"] {
            let kreuz = try XCTUnwrap(knoten.first { $0.label == name })
            XCTAssertTrue(kreuz.objekt.accessibilityActivate())
        }
        await buehne.atme()
        XCTAssertTrue(buehne.tippe("Fertig"))
        let gespeichert = await buehne.warte { a.letzte("buchung_mitspieler_setzen") != nil }
        XCTAssertTrue(gespeichert)
        XCTAssertEqual(a.letzte("buchung_mitspieler_setzen")?["p_gaeste"] as? [String], ["Gast C"])
    }

    /// Fremdes Spiel, das Mitspieler sucht.
    func testBlattMitspielen() async throws {
        let m = await modell(Attrappe())
        let b = try belegung(m, "0002")
        XCTAssertTrue(m.oeffnebar(b))
        await blatt("plaetze-mitspielen", m, .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum), erwartet: ["Platz 2", "Julia Stein", "Mitspielen"], schemata: [.hell])
    }

    /// Buchung …0002 ohne Namen, wie tagesplan sie bei ausgeschalteter Einstellung liefert (TCM-120).
    private func ohneNamen() -> Attrappe {
        let a = Attrappe()
        a.setze("tagesplan") { anfrage in
            let text = Beispiel.veraendert("tagesplan") { zeilen in
                zeilen.map { z in
                    guard (z["belegung_id"] as? String)?.hasSuffix("0002") == true else { return z }
                    return z.merging([
                        "bucher_id": NSNull(), "bucher_name": NSNull(), "spieler": [String](), "spieler_ids": [String](),
                        "gaeste": [String](), "sucht_mitspieler": false, "suche_lk_von": NSNull(), "suche_lk_bis": NSNull(),
                        "suche_fuer": NSNull(),
                    ]) { _, neu in neu }
                }
            }
            return .json(anfrage.text("p_tag").map { text.replacingOccurrences(of: Beispiel.tag(0), with: $0) } ?? text)
        }
        return a
    }

    /// Im Raster liest VoiceOver "gebucht" statt eines Namens; ein Tipp oeffnet das Blatt.
    func testBelegungOhneNamen() async {
        let a = ohneNamen()
        await pruefe("plaetze-raster-ohne-namen", erwartet: ["Platz 2", "Uhr, gebucht, Doppel"], nicht: ["Julia Stein", "belegt von belegt"],
                     danach: { await $0.rolle() }) { plaetze(a) }
        await pruefe(
            "plaetze-raster-ohne-namen-blatt", schemata: [.hell], erwartet: ["Uhr, gebucht, Doppel"], nicht: ["Julia Stein", "unbekannt"],
            danach: { b in
                XCTAssertTrue(b.tippe("Uhr, gebucht, Doppel", genau: false))
                let fehlt = await b.warteAuf(["Gebucht · Doppel"])
                XCTAssertEqual(fehlt, [])
                await b.atme(0.8)
            }
        ) { plaetze(a) }
    }

    /// Das Blatt ohne Namen: Zeit, Platz und Art, keine Spieler und nichts zum Verwalten.
    func testBlattOhneNamen() async throws {
        let m = await modell(ohneNamen())
        let b = try belegung(m, "0002")
        await blatt(
            "plaetze-ohne-namen", m, .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum),
            erwartet: ["Platz 2", "Gebucht · Doppel", "Teilen"],
            nicht: ["Julia Stein", "unbekannt", "gebucht von", "Spieler", "dabei", "frei", "Mitspielen", "Bearbeiten", "stornieren"]
        )
    }

    /// Als Mitspieler in einer fremden Buchung.
    func testBlattAlsMitspieler() async throws {
        let m = await modell(Attrappe())
        let b = try belegung(m, "0004")
        await blatt("plaetze-als-mitspieler", m, .verwalten(belegung: b, platzName: "Platz 4", tag: m.datum), erwartet: ["Platz 4", "Uwe Engel"], schemata: [.dunkel])
    }

    /// Wer mitspielt, traegt sich im Blatt wieder aus. Das storniert alles, deshalb erst nach der Rueckfrage.
    func testBlattAustragen() async throws {
        let a = Attrappe()
        let m = await modell(a)
        let b = try belegung(m, "0004")
        m.fenster = .verwalten(belegung: b, platzName: "Platz 4", tag: m.datum)
        let fenster = try XCTUnwrap(m.fenster)
        await pruefe("plaetze-austragen", schemata: [.hell], erwartet: ["Platz 4", "Du bist dabei"], nicht: ["Buchung stornieren"], danach: { buehne in
            await buehne.rolle()
            let fehlt = await buehne.warteAuf(["Mich austragen"])
            XCTAssertEqual(fehlt, [])
            XCTAssertTrue(buehne.tippe("Mich austragen"))
            await buehne.atme(0.8)
            XCTAssertTrue(a.aufrufe("buchung_austragen").isEmpty, "Erst die Rueckfrage")
            XCTAssertTrue(buehne.tippeImDialog("Austragen und stornieren"))
            await buehne.warte { m.fenster == nil }
        }) { Buchungsblatt(modell: m, fenster: fenster) }
        XCTAssertEqual(a.letzte("buchung_austragen") as? [String: String], ["p_id": b.belegungId])
        XCTAssertNil(m.fenster, "Danach schliesst das Blatt")
        XCTAssertNil(m.meldung, "Das hat schon der Haken gesagt")
    }

    func testBlattSperrung() async throws {
        let m = await modell(Attrappe(), platzrechte: true)
        let b = try belegung(m, "0003")
        await blatt("plaetze-sperrung", m, .verwalten(belegung: b, platzName: "Platz 3", tag: m.datum), erwartet: ["Platz 3", "Linien erneuern", "Platzpflege"])
    }

    /// Ein Serientermin (Training) mit Platzrechten.
    func testBlattSerientermin() async throws {
        let m = await modell(Attrappe(), platzrechte: true)
        let b = try XCTUnwrap(m.belegung.first { $0.serieId != nil })
        await blatt("plaetze-serientermin", m, .verwalten(belegung: b, platzName: "Platz 8", tag: m.datum), erwartet: ["Platz 8", "Jugendtraining"], schemata: [.hell])
    }

    /// Fremde Buchung mit Platzrechten: wie fuer alle anderen, mitspielen, solange gesucht wird, nach Spielbeginn nichts mehr.
    func testBlattFremdeBuchungMitPlatzrechten() async throws {
        let a = Attrappe()
        let beginn = Date() - 600
        for (name, angebot, laeuft) in [
            ("plaetze-fremde-buchung", "Mitspielen", false),
            ("plaetze-fremde-buchung-laeuft", "Die Spielzeit läuft bereits, ändern geht nicht mehr.", true),
        ] {
            if laeuft {
                a.setze("tagesplan", json: Beispiel.veraendert("tagesplan") { zeilen in
                    zeilen.map { $0.merging(["beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600)]) { $1 } }
                })
            }
            let m = await modell(a, platzrechte: true)
            let b = try belegung(m, "0002")
            await blatt(
                name, m, .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum), erwartet: ["Platz 2", "Julia Stein", angebot],
                nicht: ["Umsetzen", "Bearbeiten", "Buchung stornieren", "Platzrechten"], schemata: [.hell]
            )
        }
    }

    /// Zwei Gaeste heissen beide "Gast". Jeder bekommt seinen Kreis und zaehlt mit.
    func testBlattFremdesDoppelMitZweiGaesten() async throws {
        let a = Attrappe()
        for (name, spieler, frei, dabei) in [
            ("plaetze-zwei-gaeste", ["Jan Bauer", "Gast", "Gast"], 0, "4 von 4 dabei"),
            ("plaetze-zwei-gaeste-gesucht", ["Gast", "Gast"], 1, "3 von 4 dabei"),
        ] {
            a.setze("tagesplan", json: Beispiel.veraendert("tagesplan") { zeilen in
                zeilen.map { $0.merging(["spieler": spieler, "frei": frei, "sucht_mitspieler": frei > 0]) { $1 } }
            })
            let m = await modell(a)
            let b = try belegung(m, "0002")
            await pruefe(name, schemata: [.hell], erwartet: ["Platz 2", dabei], danach: { buehne in
                XCTAssertEqual(buehne.texte().count { $0 == "Gast" }, 2, name)
            }) {
                Buchungsblatt(modell: m, fenster: .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum))
            }
        }
    }

    /// Schlaegt eine Aktion fehl, steht der Satz der Datenbank im Blatt.
    func testBlattZeigtFehlerDerAktion() async throws {
        let a = Attrappe()
        let m = await modell(a)
        let b = try belegung(m, "0001")
        a.setze("buchung_stornieren", .fehler("P0002", "Diese Buchung gibt es nicht.", status: 500))
        m.fenster = .verwalten(belegung: b, platzName: "Platz 1", tag: m.datum)
        let offen = try XCTUnwrap(m.fenster)
        await pruefe("plaetze-aktion-fehler", erwartet: ["Buchung stornieren"], danach: { b in
            await b.atme(0.6)
            XCTAssertTrue(b.tippe("Buchung stornieren"))
            await b.warte { b.tippeImDialog("Buchung stornieren") }
            let fehlt = await b.warteAuf(["Diese Buchung gibt es nicht."])
            XCTAssertEqual(fehlt, [])
            await b.atme(0.6)
            XCTAssertNotNil(m.fenster, "Das Blatt bleibt offen")
        }) { Buchungsblatt(modell: m, fenster: offen) }
    }

    // MARK: - Blatt waehrend der Buchung geschlossen

    /// Der Tipp gilt schon, waehrend die frisch gebuchte Stunde noch nachlaedt.
    func testMitspielerDirektNachBuchung() async throws {
        let a = Attrappe()
        let m = await modell(a)
        let b = try belegung(m, "0001")
        let platz = try XCTUnwrap(m.platz(b.platzId))
        let minute = Zeit.minutesOf(b.beginn)
        let plan = try XCTUnwrap(Beispiel.text("tagesplan")).replacingOccurrences(of: Beispiel.tag(0), with: m.datum)
        m.belegung = []
        m.buchenAuf(platz, minute: minute)
        a.setze("tagesplan", .spaeter(plan, nach: 0.5))
        a.setze("buchung_anlegen", json: "\"\(b.belegungId)\"")
        m.buchen(Vorgang(), courtId: platz.id, tag: m.datum, start: minute, dauer: 60, typ: "einzel", mitglieder: [], gaeste: [],
                 suche: .offen, bestaetigung: Gebucht(titel: "Platz 1 ist gebucht", zeile: "Morgen", art: nil, frei: true))
        let sichtbar = await warte { m.gebucht != nil }
        XCTAssertTrue(sichtbar)
        m.gebuchtOeffnen()
        XCTAssertNotNil(m.gebucht)
        await warte { m.gebucht == nil }
        XCTAssertNil(m.gebucht)
        guard case let .verwalten(karte, _, _) = m.fenster else { return XCTFail("Die Buchung wurde nicht geöffnet") }
        XCTAssertEqual(karte.belegungId, b.belegungId)
    }

    /// Eine spaete Antwort darf die naechste Buchung nicht ueberdecken.
    func testBuchungsbestaetigungNachWegwischenNichtImNaechstenBlatt() async throws {
        let a = Attrappe()
        a.setze("buchung_anlegen", .spaeter("\"b0000000-0000-4000-8000-0000000000ff\"", nach: 0.5))
        let m = await modell(a)
        let platz = m.plaetze[4]
        m.buchenAuf(platz, minute: 10 * 60)
        let bestaetigung = Gebucht(titel: "Platz 5 ist gebucht", zeile: "Morgen · 10:00 – 11:00", art: nil, frei: false)
        let vorgang = Vorgang()
        m.buchen(vorgang, courtId: platz.id, tag: m.datum, start: 10 * 60, dauer: 60, typ: "einzel", mitglieder: [], gaeste: [],
                 suche: nil, bestaetigung: bestaetigung)
        let unterwegs = await warte { a.letzte("buchung_anlegen") != nil }
        XCTAssertTrue(unterwegs)
        m.schliesseFenster()
        vorgang.vergiss()
        m.buchenAuf(m.plaetze[2], minute: 11 * 60)
        await warte { m.meldung != nil }
        XCTAssertNil(m.gebucht, "Das naechste Buchungsblatt zeigt die alte Bestaetigung")
        XCTAssertEqual(m.meldung?.ok, true, "Die Buchung ist trotzdem angelegt und wird gemeldet")
    }

    /// Ist nach dem Haken schon ein anderes Blatt offen, bleibt es offen.
    func testHakenSchliesstNichtDasNaechsteBlatt() async throws {
        let a = Attrappe()
        let m = await modell(a)
        let b = try belegung(m, "0001")
        m.fenster = .verwalten(belegung: b, platzName: "Platz 1", tag: m.datum)
        let (vorgang, geladen) = (Vorgang(), a.aufrufe("tagesplan").count)
        m.stornieren(vorgang, b.belegungId)
        let haken = await warte { vorgang.bestaetigt }
        XCTAssertTrue(haken, "Der Knopf zeigt den Haken nicht")
        m.schliesseFenster()
        vorgang.verlassen()
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        let neu = try XCTUnwrap(m.fenster)
        await warte { a.aufrufe("tagesplan").count > geladen && !m.laedt }
        await buehne.atme(1)
        XCTAssertEqual(m.fenster, neu, "Das neue Blatt wurde geschlossen")
    }
}
