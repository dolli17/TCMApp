import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * "Buchen für" ohne Umschalter (Entscheidung 13.12.2026): Eva vertritt Kai
 * und Lina. Wer gebucht wird, waehlt das Blatt; jeder Aufruf nennt die Person
 * mit dem Kopf x-tcm-person, die eigene ohne Kopf. Wie die Fotos
 * plaetze-buchen-fuer-* in apps/android (PlaetzeBildschirmfotoTest).
 */
final class BuchenFuerTests: BildschirmTestfall {
    private let eva = "00000000-0000-4000-a000-000000000007"
    private let kai = "00000000-0000-4000-a000-000000000008"
    private let lina = "00000000-0000-4000-a000-000000000009"

    /// Eva mit Kai und Lina; mitglied: ob Eva selbst Mitglied ist (im Beispiel nicht).
    private func familie(_ a: Attrappe, evaMitglied: Bool = true) throws {
        var o = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(try Beispiel.beispiel("ich-eltern").utf8)) as? [String: Any]
        )
        if evaMitglied {
            o["mitglied"] = true
            var personen = o["personen"] as? [[String: Any]] ?? []
            if !personen.isEmpty { personen[0]["mitglied"] = true }
            o["personen"] = personen
        }
        a.setze("ich", json: String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self))
    }

    /// Der Tagesplan mit Aenderungen, auf den gefragten Tag geschoben (wie die Vorgabe der Attrappe).
    private func tagesplan(_ a: Attrappe, _ aendern: @escaping @Sendable ([[String: Any]]) -> [[String: Any]]) {
        a.setze("tagesplan") { anfrage in
            let text = Beispiel.veraendert("tagesplan", aendern)
            return .json(anfrage.text("p_tag").map { text.replacingOccurrences(of: Beispiel.tag(0), with: $0) } ?? text)
        }
    }

    /// Kai hat die Buchung …0002 gebucht (Eva spielt nicht mit).
    private func kaiBucht(_ a: Attrappe) {
        let kai = kai
        tagesplan(a) { zeilen in
            zeilen.map { z in
                guard (z["belegung_id"] as? String)?.hasSuffix("0002") == true else { return z }
                var c = z
                c["bucher_id"] = kai
                c["bucher_name"] = "Kai Elternteil"
                c["ist_eigene"] = false
                return c
            }
        }
    }

    private func kopf(_ anfrage: Attrappe.Anfrage?) -> String? {
        anfrage?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    private func modell(_ a: Attrappe) async -> PlaetzeModell {
        let m = PlaetzeModell(rpc: { Rpc(client: a.client()) })
        m.datum = Beispiel.tag(1)
        await m.laden()
        XCTAssertNil(m.ladeFehler)
        return m
    }

    // MARK: - Daten

    /// Eva ist selbst Mitglied: "Ich" vorbelegt, Plan und eigenes Kontingent ohne Kopf, die Kinder mit ihrem.
    func testLadenMitKindern() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        XCTAssertEqual(m.personen.map(\.id), [eva, kai, lina])
        XCTAssertEqual(m.planPersonId, eva)
        XCTAssertNil(m.kontingentVon)
        XCTAssertNil(kopf(a.aufrufe("tagesplan").last), "Der Plan der eigenen Person laeuft ohne Kopf")
        XCTAssertEqual(Set(a.aufrufe("mein_kontingent").map { kopf($0) ?? "ohne" }), ["ohne", kai, lina])
        XCTAssertEqual(Set(m.kontingente.keys), [eva, kai, lina])
    }

    /// Eva ist kein Mitglied: Kai ist vorbelegt, der Plan kommt aus seiner Sicht, das Kontingent ist seins.
    func testElternteilOhneMitgliedschaft() async throws {
        let a = Attrappe()
        try familie(a, evaMitglied: false)
        let m = await modell(a)
        XCTAssertEqual(m.personen.map(\.id), [kai, lina])
        XCTAssertEqual(m.planPersonId, kai)
        XCTAssertEqual(kopf(a.aufrufe("tagesplan").last), kai)
        XCTAssertEqual(m.kontingentVon, "Kai")
        // Auch Plaetze, Regeln, Arten und Verzeichnis pruefen die Mitgliedschaft: mit Kais Kopf, ich() ohne.
        for rpc in ["plaetze_aktiv", "buchungsregeln", "belegungsarten_aktiv", "verzeichnis"] {
            XCTAssertEqual(kopf(a.aufrufe(rpc).last), kai, rpc)
        }
        XCTAssertNil(kopf(a.aufrufe("ich").last))
        XCTAssertEqual(PlaetzeLogik.kontingentText(m.kontingent, von: m.kontingentVon)?.hasPrefix("Kontingent von Kai:"), true)
    }

    func testBuchenFuerKaiMitSeinemKopf() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        await m.buchen(courtId: m.plaetze[4].id, tag: m.datum, start: 10 * 60, typ: "einzel", mitglieder: [], gaeste: [], sucht: false, fuer: kai)
        XCTAssertEqual(kopf(a.aufrufe("buchung_anlegen").last), kai)
        await m.buchen(courtId: m.plaetze[4].id, tag: m.datum, start: 11 * 60, typ: "einzel", mitglieder: [], gaeste: [], sucht: false, fuer: eva)
        XCTAssertNil(kopf(a.aufrufe("buchung_anlegen").last), "Fuer sich selbst ohne Kopf")
        XCTAssertEqual(a.aufrufe("buchung_anlegen").count, 2)
    }

    /// Eine fremde Kennung faellt nie still auf die eigene Person zurueck: kein Aufruf, ein Satz.
    func testFremdePersonOhneAufruf() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        await m.buchen(courtId: m.plaetze[4].id, tag: m.datum, start: 10 * 60, typ: "einzel", mitglieder: [], gaeste: [], sucht: false,
                       fuer: "00000000-0000-4000-a000-0000000000ff")
        XCTAssertTrue(a.aufrufe("buchung_anlegen").isEmpty)
        XCTAssertEqual(m.fensterFehler, Platzdaten.nichtErlaubt)
    }

    /// Kais Spiel im Plan: als eigenes, mit seinem Namen; Stornieren und Suche laufen mit seinem Kopf.
    func testSpielVonKai() async throws {
        let a = Attrappe()
        try familie(a)
        kaiBucht(a)
        let m = await modell(a)
        let b = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0002") })
        XCTAssertEqual(b.istEigene, true)
        XCTAssertEqual(m.fuerJe[b.belegungId]?.vorname, "Kai")
        XCTAssertEqual(Verwalten(b, darfPlaetze: false, fuerName: "Kai").untertitel.hasSuffix("gebucht von Kai"), true)
        await m.stornieren(b.belegungId, grund: "")
        XCTAssertEqual(kopf(a.aufrufe("buchung_stornieren").last), kai)
        await m.ausschreiben(b.belegungId, gesucht: false)
        XCTAssertEqual(kopf(a.aufrufe("buchung_suche_setzen").last), kai)
        // Das eigene Spiel bleibt ohne Kopf.
        let eigenes = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0001") })
        XCTAssertNil(m.fuerVon(eigenes.belegungId))
    }

    func testMitspielenFuerKai() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        let b = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0002") })
        m.fenster = .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum)
        await m.beitreten(b.belegungId, fuer: kai)
        XCTAssertEqual(kopf(a.aufrufe("buchung_mitspielen").last), kai)
        XCTAssertEqual(m.meldung?.text, "Eingetragen. Viel Spaß!")
        await m.beitreten(b.belegungId, fuer: eva)
        XCTAssertNil(kopf(a.aufrufe("buchung_mitspielen").last))
        XCTAssertEqual(m.meldung?.text, "Du bist eingetragen. Viel Spaß!")
    }

    /// Ohne Kind bleibt alles wie vorher: keine Wahl, kein Kopf.
    func testOhneKindKeineWahl() async {
        let a = Attrappe()
        let m = await modell(a)
        XCTAssertEqual(m.personen.count, 1)
        XCTAssertTrue(a.anfragen.allSatisfy { kopf($0) == nil })
    }

    // MARK: - Bildschirme

    func testBlattBuchenFuerIch() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        let fenster = try XCTUnwrap(m.fenster)
        await pruefe("plaetze-buchen-fuer-ich", erwartet: ["Buchen für", "Ich", "Kai", "Lina", "Platz 5 buchen"]) {
            Buchungsblatt(modell: m, fenster: fenster)
        }
    }

    /// Kai gewaehlt: sein Kreis gelb, der Knopf nennt ihn.
    func testBlattBuchenFuerKai() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        m.buchenAuf(m.plaetze[4], minute: 10 * 60)
        let fenster = try XCTUnwrap(m.fenster)
        await pruefe("plaetze-buchen-fuer-kai", erwartet: ["Buchen für", "Kai"], danach: { b in
            XCTAssertTrue(b.tippe("Kai"))
            let fehlt = await b.warteAuf(["Platz 5 für Kai buchen"])
            XCTAssertEqual(fehlt, [])
        }) { Buchungsblatt(modell: m, fenster: fenster) }
    }

    func testBlattSpielVonKai() async throws {
        let a = Attrappe()
        try familie(a)
        kaiBucht(a)
        let m = await modell(a)
        let b = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0002") })
        await pruefe(
            "plaetze-spiel-von-kai", erwartet: ["Spiel von Kai", "gebucht von Kai", "hat gebucht", "Bearbeiten"], nicht: ["Dein Spiel", "Mitspielen für"]
        ) { Buchungsblatt(modell: m, fenster: .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum)) }
    }

    /// Im Plan traegt Kais Spiel seinen Vornamen statt "Du" (wie im Web).
    func testRasterSpielVonKai() async throws {
        let a = Attrappe()
        try familie(a)
        kaiBucht(a)
        await pruefe("plaetze-raster-kai", schemata: [.hell], erwartet: ["Platz 1", "Kai"], danach: { b in
            let alles = b.texte().joined(separator: "\n")
            XCTAssertTrue(alles.contains("Spiel von Kai"), alles)
        }) { PlaetzeBildschirm().environment(PlaetzeZustand()).environment(a.sitzung()) }
    }

    /// Ein offenes Spiel mit Kindern: "Mitspielen für" Ich, Kai oder Lina.
    func testBlattMitspielenFuer() async throws {
        let a = Attrappe()
        try familie(a)
        let m = await modell(a)
        let b = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0002") })
        await pruefe("plaetze-mitspielen-fuer", erwartet: ["Mitspielen für", "Ich", "Kai", "Lina", "Mitspielen"], danach: { b in
            XCTAssertTrue(b.tippe("Lina"))
            let fehlt = await b.warteAuf(["Lina spielt mit"])
            XCTAssertEqual(fehlt, [])
        }) { Buchungsblatt(modell: m, fenster: .verwalten(belegung: b, platzName: "Platz 2", tag: m.datum)) }
    }

    /**
     * Meine & offene Spiele: Kais Termin steht mit seinem Namen bei den eigenen,
     * die offenen Spiele haben je Person einen Knopf.
     */
    func testSpieleMitKindern() async throws {
        let a = Attrappe()
        try familie(a)
        let kai = kai
        // Kai hat einen eigenen Termin; die Attrappe antwortet je Kopf.
        a.setze("meine_buchungen") { anfrage in
            let kopf = anfrage.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
            guard kopf == kai else { return .json(Beispiel.text("meine_buchungen")!) }
            return .json(Beispiel.veraendert("meine_buchungen") { zeilen in
                zeilen.prefix(1).map { z in
                    var c = z
                    c["belegung_id"] = "kai-termin-0099"
                    c["bucher_name"] = "Kai Elternteil"
                    c["spieler"] = ["Kai Elternteil"]
                    return c
                }
            })
        }
        let zustand = PlaetzeZustand()
        zustand.sicht = .spiele
        let s = a.sitzung()
        await s.ladeIch()
        await pruefe("plaetze-spiele-kinder", erwartet: ["Platz 3 · Einzel, nur Kai", "Mitspielen: Doppel", "Kai spielt mit", "Lina spielt mit"]) {
            PlaetzeBildschirm().environment(zustand).environment(s)
        }
        XCTAssertEqual(Set(a.aufrufe("meine_buchungen").map { kopf($0) ?? "ohne" }), ["ohne", kai, lina])
        XCTAssertNil(kopf(a.aufrufe("offene_spiele").last), "Offene Spiele aus Sicht der eigenen Person")
    }
}
