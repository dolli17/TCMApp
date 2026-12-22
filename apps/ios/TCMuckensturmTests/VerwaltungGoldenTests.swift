import XCTest
@testable import TCMuckensturm

/**
 * Golden Files des Bereichs verwaltung (TCM-134): schluesselStand, pfandHinweisText,
 * rechtstextGruppen, zustimmungenText, staffelText, staffelFehler -
 * dieselben Faelle wie verwaltung.test.ts. Eingabe und Sollwert werden als
 * JSONWert gelesen und verglichen.
 */
final class VerwaltungGoldenTests: XCTestCase {
    private struct Fall {
        let name: String
        let input: [String: JSONWert]
        let output: JSONWert
    }

    private func faelle(_ datei: String) throws -> [Fall] {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: datei, withExtension: "json", subdirectory: "golden"),
            "\(datei).json fehlt im Testbundle"
        )
        let liste = Leser.objektListe(Leser.parse(try Data(contentsOf: url))) { o in
            Fall(name: Leser.text(o["name"]), input: Leser.objekt(o["input"]), output: o["output"] ?? .null)
        }
        XCTAssertFalse(liste.isEmpty, datei)
        return liste
    }

    private func pruefe(_ datei: String, _ rechne: ([String: JSONWert]) -> JSONWert) throws {
        for f in try faelle(datei) {
            XCTAssertEqual(rechne(f.input), f.output, "\(datei): \(f.name)")
        }
    }

    private func text(_ t: String?) -> JSONWert { t.map { .text($0) } ?? .null }

    // MARK: - Schluessel

    func testSchluesselStand() throws {
        try pruefe("schluesselStand") { input in
            let o = Leser.objekt(input["mitgliedschaft"])
            let m = AkteMitgliedschaft(
                ende: Leser.textOderNil(o["ende"]),
                schluessel: Leser.wahr(o["schluessel"]),
                pfandVorApp: Leser.wahr(o["pfand_vor_app"]),
                pfandRueckgabeAm: Leser.textOderNil(o["pfand_rueckgabe_am"]),
                pfandErledigtAm: Leser.textOderNil(o["pfand_erledigt_am"]),
                pfandStand: Leser.textOderNil(o["pfand_stand"])
            )
            let s = Verwaltung.schluesselStand(m, heute: Leser.text(input["heute"]))
            return .objekt([
                "text": .text(s.text),
                "hinweis": text(s.hinweis),
                "hinweis_art": text(s.hinweisArt),
                "kein_neues_pfand": text(s.keinNeuesPfand),
                "folge": text(s.folge),
                "aktionen": .liste(s.aktionen.map { .text($0.rawValue) }),
            ])
        }
    }

    func testPfandHinweisText() throws {
        try pruefe("pfandHinweisText") { input in
            let h = Leser.objekt(input["hinweis"])
            return .text(Verwaltung.pfandHinweisText(art: Leser.text(h["art"]), schluessel: Leser.wahr(h["schluessel"])))
        }
    }

    // MARK: - Rechtstexte

    /// Eine Zeile, die ihr JSON behaelt: rechtstextGruppen gibt die Zeilen selbst zurueck.
    private struct Zeile: RechtstextFassungArt, Equatable {
        let roh: [String: JSONWert]
        var id: String { Leser.text(roh["id"]) }
        var code: String { Leser.text(roh["code"]) }
        var fassung: Int { Leser.ganz(roh["fassung"]) }
        var titel: String { Leser.text(roh["titel"]) }
        var giltFuer: String { Leser.text(roh["gilt_fuer"]) }
        var aktiv: Bool { Leser.wahr(roh["aktiv"]) }
    }

    func testRechtstextGruppen() throws {
        try pruefe("rechtstextGruppen") { input in
            let zeilen = Leser.objektListe(input["zeilen"]) { Zeile(roh: $0) }
            return .liste(Verwaltung.rechtstextGruppen(zeilen).map { g in
                .objekt([
                    "code": .text(g.code),
                    "name": .text(g.name),
                    "gilt_fuer": .text(g.giltFuer),
                    "aktiv": g.aktiv.map { .objekt($0.roh) } ?? .null,
                    "fruehere": .liste(g.fruehere.map { .objekt($0.roh) }),
                ])
            })
        }
    }

    func testZustimmungenText() throws {
        try pruefe("zustimmungenText") { .text(Verwaltung.zustimmungenText(Leser.ganz($0["anzahl"]))) }
    }

    // MARK: - Anteil im Eintrittsjahr

    /// Die Staffel genau wie getippt, ohne den Filter von staffelLesen.
    private func staffel(_ w: JSONWert?) -> [Verwaltung.StaffelZeile] {
        Leser.objektListe(w) { o in
            Verwaltung.StaffelZeile(
                monatVon: Leser.ganz(o["monat_von"]), monatBis: Leser.ganz(o["monat_bis"]), anteilProzent: Leser.zahl(o["anteil_prozent"])
            )
        }
    }

    func testStaffelText() throws {
        try pruefe("staffelText") { .text(Verwaltung.staffelText(staffel($0["staffel"]))) }
    }

    func testStaffelFehler() throws {
        try pruefe("staffelFehler") { text(Verwaltung.staffelFehler(staffel($0["staffel"]))) }
    }
}
