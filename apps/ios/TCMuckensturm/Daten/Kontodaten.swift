/**
 * Was der Konto-Tab von Supabase liest und schreibt
 *
 * Wie daten/Kontodaten.kt der Android-App, nur ueber RPCs
 * (docs/native/app-api.md, Abschnitt Konto): mein_profil und person_aendern
 * fuer Stammdaten, Notfallkontakt und Tennis; meine_merkmale,
 * merkmal_setzen/entfernen; mein_mandat, mandat_vorschau, mandat_erteilen,
 * meine_forderungen, mein_beitrag,
 * meine_lastschriften; kuendigen, kuendigung_zuruecknehmen,
 * konto_loeschen_pruefen und konto_loeschen. Die jsonb-Antworten liest der
 * Kern (Profil, Abrechnung), ohne zu werfen. Den Kopf x-tcm-person setzt
 * Rpc, fuer mein_beitrag und meine_forderungen den aus abrechnungKopf.
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`, schreibende
 * geben ein `Ergebnis` zurueck, dessen Meldung im Formular erscheint.
 */

import Foundation
import Supabase

// MARK: - Modelle

/// Eine Zeile aus meine_merkmale - je Merkmal und gesetztem Wert eine.
struct MerkmalZeile: Decodable, Equatable, Sendable {
    struct Option: Decodable, Equatable, Sendable {
        let wert: String
        var bezeichnung: String?
    }

    let code: String
    var name: String?
    var beschreibung: String?
    /// Enum wertart: liste, text, datum, ja_nein, zahl
    var wertart: String?
    var mehrfach: Bool?
    var optionen: [Option]?
    var optionWert: String?
    var optionBezeichnung: String?
    var textwert: String?
    var gesetztAm: String?
    var selbstAenderbar: Bool?
    var darfIch: Bool?
    var einwilligung: Bool?

    enum CodingKeys: String, CodingKey {
        case code, name, beschreibung, wertart, mehrfach, optionen, textwert, einwilligung
        case optionWert = "option_wert"
        case optionBezeichnung = "option_bezeichnung"
        case gesetztAm = "gesetzt_am"
        case selbstAenderbar = "selbst_aenderbar"
        case darfIch = "darf_ich"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        beschreibung = try? c.decodeIfPresent(String.self, forKey: .beschreibung)
        wertart = try? c.decodeIfPresent(String.self, forKey: .wertart)
        mehrfach = try? c.decodeIfPresent(Bool.self, forKey: .mehrfach)
        optionen = try? c.decodeIfPresent([Option].self, forKey: .optionen)
        optionWert = try? c.decodeIfPresent(String.self, forKey: .optionWert)
        optionBezeichnung = try? c.decodeIfPresent(String.self, forKey: .optionBezeichnung)
        textwert = try? c.decodeIfPresent(String.self, forKey: .textwert)
        gesetztAm = try? c.decodeIfPresent(String.self, forKey: .gesetztAm)
        selbstAenderbar = try? c.decodeIfPresent(Bool.self, forKey: .selbstAenderbar)
        darfIch = try? c.decodeIfPresent(Bool.self, forKey: .darfIch)
        einwilligung = try? c.decodeIfPresent(Bool.self, forKey: .einwilligung)
    }
}

/// Eine Zeile aus meine_getraenke_summe.
struct GetraenkeSumme: Decodable, Equatable, Sendable {
    var getraenkName: String?
    var menge: Int?
    var summeCent: Int?

    enum CodingKeys: String, CodingKey {
        case menge
        case getraenkName = "getraenk_name"
        case summeCent = "summe_cent"
    }
}

/// Ergebnis eines schreibenden Aufrufs.
struct Ergebnis: Equatable, Sendable {
    let ok: Bool
    let meldung: String
    /// Bei Pruefungsfehlern: welches Feld gemeint ist, damit das Formular es markiert.
    var feld: String?

    static func erfolg(_ meldung: String) -> Ergebnis { Ergebnis(ok: true, meldung: meldung) }
    static func fehler(_ meldung: String, feld: String? = nil) -> Ergebnis { Ergebnis(ok: false, meldung: meldung, feld: feld) }
}

// MARK: - Laden und Speichern

struct Kontodaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) { self.rpc = rpc }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    /// Schreibt und macht aus jedem Fehler die Meldung fuer das Formular.
    private func schreiben(_ erfolg: String, _ name: String, _ p: RpcParameter = [:]) async -> Ergebnis {
        if let fehler = await rpc.schreiben(name, p) { return .fehler(fehler) }
        return .erfolg(erfolg)
    }

    /// mein_profil(); mit Kopf die vertretene Person.
    func profil() async throws -> MeinProfil {
        Profil.meinProfilLesen(try await rpc.json("mein_profil"))
    }

    /// meine_forderungen() mit abrechnungKopf.
    func forderungen() async throws -> [ForderungZeile] {
        Abrechnung.meineForderungenLesen(try await rpc.json("meine_forderungen"))
    }

    /// mein_beitrag() mit abrechnungKopf.
    func beitrag() async throws -> MeinBeitrag {
        Abrechnung.meinBeitragLesen(try await rpc.json("mein_beitrag"))
    }

    /// Das eigene Mandat; ohne Kopf (Kinder zahlen ueber das Mandat des Elternteils).
    func mandat() async throws -> MeinMandat {
        Abrechnung.meinMandatLesen(try await rpc.json("mein_mandat"))
    }

    /// Was zum eigenen Mandat geht, mit dem Mandatstext; ohne Kopf.
    func mandatVorschau() async throws -> MandatVorschau {
        Onboarding.mandatVorschauLesen(try await rpc.json("mandat_vorschau"))
    }

    /**
     * Erteilt das SEPA-Mandat (mandat_erteilen), im Onboarding wie im Konto
     * (TCM-123); ein bisheriges widerruft die Datenbank dabei. Laeuft ohne
     * Kopf: es gilt immer fuer das angemeldete Konto, fuer Kinder zahlt der
     * Elternteil.
     */
    func erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Bool) async -> Ergebnis {
        if !bestaetigt { return .fehler("Bitte bestätige das Mandat ausdrücklich.") }
        if !Iban.istGueltig(iban) { return .fehler("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.") }
        return await schreiben("Das Mandat ist erteilt.", "mandat_erteilen", [
            "p_iban": .string(Iban.normalisiert(iban)),
            "p_inhaber": .string(kontoinhaber.trimmingCharacters(in: .whitespacesAndNewlines)),
            "p_zustimmung": .bool(true),
        ])
    }

    func lastschriften() async throws -> [MeineLastschrift] {
        Abrechnung.meineLastschriftenLesen(try await rpc.json("meine_lastschriften"))
    }

    /// Die Getraenke des laufenden Monats je Getraenk.
    func getraenkeSumme() async throws -> [GetraenkeSumme] {
        try await rpc.liste("meine_getraenke_summe")
    }

    func merkmale() async throws -> [MerkmalZeile] {
        try await rpc.liste("meine_merkmale")
    }

    /// Das Objekt fuer person_aendern: Feld -> Wert, nil leert.
    private func aenderung(_ werte: [String: String?]) -> RpcParameter {
        ["p_aenderung": .object(werte.mapValues { $0.map { AnyJSON.string($0) } ?? .null })]
    }

    /**
     * Stammdaten oder Notfallkontakt speichern (person_aendern). Erst pruefen
     * (Profil.speichern), dann nur die geaenderten Felder schicken; leer wird nil.
     */
    func speichereProfil(neu: [String: String?], alt: [String: String?]) async -> Ergebnis {
        switch Profil.speichern(eingabe: neu, bisher: alt) {
        case .nichtsGeaendert:
            return .fehler("Nichts geändert.")
        case let .fehler(f):
            return .fehler(f.meldung, feld: f.feld)
        case let .senden(werte):
            return await schreiben("Gespeichert.", "person_aendern", aenderung(werte))
        }
    }

    /// LK und nuLiga-ID (person_aendern); es gehen immer beide mit, nil loescht.
    func speichereTennis(lk: String, nuligaId: String) async -> Ergebnis {
        switch Profil.tennisEingabePruefen(lk: lk, nuligaId: nuligaId) {
        case let .fehler(m):
            return .fehler(m, feld: "lk")
        case let .ok(lk, nuligaId):
            return await schreiben("Gespeichert.", "person_aendern", aenderung(["lk": lk, "nuliga_id": nuligaId]))
        }
    }

    /// Optionale Parameter fehlen, statt null zu sein (Grundsaetze in app-api.md).
    func setzeMerkmal(code: String, option: String? = nil, text: String? = nil) async -> Ergebnis {
        var p: RpcParameter = ["p_code": .string(code)]
        p.wennDa("p_option", option)
        p.wennDa("p_textwert", text)
        return await schreiben("Gespeichert.", "merkmal_setzen", p)
    }

    func entferneMerkmal(code: String, option: String? = nil) async -> Ergebnis {
        var p: RpcParameter = ["p_code": .string(code)]
        p.wennDa("p_option", option)
        return await schreiben("Entfernt.", "merkmal_entfernen", p)
    }

    // MARK: Kinderzugang

    /**
     * Pausiert den Zugang eines vertretenen Kindes oder hebt die Pause auf
     * (Teil 21, S2). Ohne Kopf: die Person steht im Parameter, die Datenbank
     * prueft Vertretung und Alter und lehnt die eigene Person ab. Meldungen
     * wie zugangPausieren in apps/web/src/app/konto/aktionen.ts. Steht seit
     * Teil 23 (Z-e) in app-api.json, ohne Kopf.
     */
    func kinderzugangPausieren(_ kind: IchPerson, pausiert: Bool) async -> Ergebnis {
        await schreiben(
            KontoLogik.pausierenMeldung(vorname: kind.vorname, pausiert: pausiert), "kinderzugang_pausieren",
            ["p_person_id": .string(kind.id), "p_pausiert": .bool(pausiert)]
        )
    }

    // MARK: Kuendigung und Konto loeschen

    /// Kuendigung einreichen, immer zum 31.12.; der Vorstand bestaetigt sie. Seit Teil 21 (S13) im Vertrag.
    func kuendigen(_ grund: String?) async -> Ergebnis {
        switch Kuendigung.pruefen(grund) {
        case let .fehler(m):
            return .fehler(m, feld: "grund")
        case let .ok(grund):
            var p: RpcParameter = [:]
            p.wennDa("p_grund", grund)
            return await schreiben(Kuendigung.eingereicht, "kuendigen", p)
        }
    }

    /// Solange der Vorstand nicht bestaetigt hat. Seit Teil 21 (S13) im Vertrag.
    func kuendigungZuruecknehmen() async -> Ergebnis {
        await schreiben(Kuendigung.zurueckgenommen, "kuendigung_zuruecknehmen")
    }

    /// Was gegen das Loeschen spricht, als fertige Saetze; leer heisst: loeschen geht.
    func loeschHindernisse() async throws -> [String] {
        try await rpc.liste("konto_loeschen_pruefen")
    }

    /// Konto loeschen; die Bestaetigung ist der Nachname.
    func kontoLoeschen(bestaetigung: String, nachname: String) async -> Ergebnis {
        if let f = KontoLoeschen.pruefen(bestaetigung, nachname: nachname) { return .fehler(f, feld: "bestaetigung") }
        return await schreiben(
            KontoLoeschen.geloescht, "konto_loeschen",
            ["p_bestaetigung": .string(bestaetigung.trimmingCharacters(in: .whitespacesAndNewlines))]
        )
    }
}
