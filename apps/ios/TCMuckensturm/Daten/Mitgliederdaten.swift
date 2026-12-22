/**
 * Was die Verwaltung der Mitglieder und des Vereins liest und schreibt (TCM-134)
 *
 * Vertrag: docs/native/app-api.md, Abschnitte "Verwaltung Mitglieder" und
 * "Verwaltung Verein". Jede RPC prueft die vollen Rechte selbst; der
 * Platzwart bekaeme 42501. Dazu forderungen_uebersicht mit
 * `{person_id, grenze}` fuer die Forderungen eines Mitglieds, wie die
 * Mitgliedsseite im Web.
 *
 * Lesen wirft den uebersetzten Satz als `Meldung`, Schreiben gibt nil
 * (geklappt) oder den Satz zurueck und wirft nie.
 */

import Foundation
import Supabase

// MARK: - Modelle

/// Eine Zeile aus pfand_hinweise(): was nach Rueckgabe oder Austritt noch zu tun ist.
struct PfandHinweis: Decodable, Equatable, Identifiable, Sendable {
    let mitgliedschaftId: String
    let personId: String
    var name: String?
    var nummer: String?
    /// zurueckzahlen oder zurueckfordern
    var art: String?
    var betragCent: Int?
    /// Der Schluessel ist noch draussen.
    var schluessel: Bool?
    /// JJJJ-MM-TT
    var seit: String?

    var id: String { mitgliedschaftId }

    enum CodingKeys: String, CodingKey {
        case name, nummer, art, seit, schluessel
        case mitgliedschaftId = "mitgliedschaft_id"
        case personId = "person_id"
        case betragCent = "betrag_cent"
    }
}

/// Eine Zeile aus personen_uebersicht().
struct VerwaltetePerson: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var vorname: String?
    var nachname: String?
    var nummer: String?
    var stand: String?
    var ende: String?

    var name: String { "\(vorname ?? "") \(nachname ?? "")".trimmingCharacters(in: .whitespaces) }
}

/// Eine Zeile aus beitragszuordnungen(p_mitgliedschaft_id).
struct Beitragszuordnung: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var beitragsartId: String?
    var beitragsartName: String?
    var gemeinschaft: String?
    var gueltigAb: String?
    var gueltigBis: String?
    var jahr: Int?
    var preisCent: Int?
    var anteilProzent: Double?
    var betragCent: Int?
    var hinweis: String?

    enum CodingKeys: String, CodingKey {
        case id, gemeinschaft, jahr, hinweis
        case beitragsartId = "beitragsart_id"
        case beitragsartName = "beitragsart_name"
        case gueltigAb = "gueltig_ab"
        case gueltigBis = "gueltig_bis"
        case preisCent = "preis_cent"
        case anteilProzent = "anteil_prozent"
        case betragCent = "betrag_cent"
    }
}

/// Eine Zeile aus beitragsarten_uebersicht(p_jahr), soweit die Apps sie brauchen.
struct Beitragsart: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String?
    var code: String?
    var aktiv: Bool?
    /// Enum gemeinschaftsart: keine oder paar
    var gemeinschaft: String?
    var preisCent: Int?
    var reihenfolge: Int?
    var staffelRoh: JSONWert?

    enum CodingKeys: String, CodingKey {
        case id, name, code, aktiv, gemeinschaft, reihenfolge
        case preisCent = "preis_cent"
        case staffelRoh = "staffel"
    }

    var staffel: [Verwaltung.StaffelZeile] { Verwaltung.staffelLesen(staffelRoh) }
}

/// Eine Zeile aus rechtstexte_uebersicht().
struct RechtstextZeile: Decodable, Equatable, Identifiable, Sendable, RechtstextFassungArt {
    let id: String
    let code: String
    let fassung: Int
    var titelWert: String?
    var giltFuerWert: String?
    var aktivWert: Bool?
    var aenderbar: Bool?
    var gueltigAb: String?
    var textMd: String?
    var zustimmungen: Int?

    enum CodingKeys: String, CodingKey {
        case id, code, fassung, aenderbar, zustimmungen
        case titelWert = "titel"
        case giltFuerWert = "gilt_fuer"
        case aktivWert = "aktiv"
        case gueltigAb = "gueltig_ab"
        case textMd = "text_md"
    }

    var titel: String { titelWert ?? "" }
    var giltFuer: String { giltFuerWert ?? "mitglieder" }
    var aktiv: Bool { aktivWert ?? false }
}

/// Alles, was die Seite eines Mitglieds auf einmal laedt.
struct MitgliedStand: Equatable, Sendable {
    var akte: PersonAkte
    var finanzen: Abschnitt<PersonFinanzen>
    var forderungen: Abschnitt<[ForderungZeile]>
    var zuordnungen: Abschnitt<[Beitragszuordnung]>

    /// Die juengste Mitgliedschaft (mitgliedschaften[0]).
    var mitgliedschaft: AkteMitgliedschaft? { akte.mitgliedschaften.first }
}

extension Abschnitt: Equatable where T: Equatable {
    static func == (a: Abschnitt<T>, b: Abschnitt<T>) -> Bool {
        switch (a, b) {
        case let (.wert(x), .wert(y)): x == y
        case let (.fehler(x), .fehler(y)): x == y
        default: false
        }
    }
}

extension Abschnitt where T: Sendable {
    /// Wie `von`, fuer Aufrufe aus einer Ansicht (MainActor): Die Arbeit ist @Sendable und laeuft ausserhalb.
    static func aus(_ laden: @escaping @Sendable () async throws -> T) async -> Abschnitt<T> {
        await von(laden)
    }
}

// MARK: - Laden und Schreiben

struct Mitgliederdaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) { self.rpc = rpc }
    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    // MARK: Lesen

    func pfandHinweise() async throws -> [PfandHinweis] {
        try await rpc.liste("pfand_hinweise")
    }

    /// Ohne Suchtext nur Mitglieder, mit Suchtext alle (Hinweise betreffen auch Ausgetretene).
    func personen(suche: String, nurMitglieder: Bool = false) async throws -> [VerwaltetePerson] {
        let s = suche.trimmingCharacters(in: .whitespacesAndNewlines)
        var p: RpcParameter = ["p_filter": .string(nurMitglieder || s.isEmpty ? "mitglieder" : "alle")]
        p.wennDa("p_suche", s.isEmpty ? nil : s)
        return try await rpc.liste("personen_uebersicht", p)
    }

    func akte(_ personId: String) async throws -> PersonAkte {
        Verwaltung.personAkteLesen(try await rpc.json("person_akte", ["p_person_id": .string(personId)]))
    }

    func finanzen(_ personId: String) async throws -> PersonFinanzen {
        Verwaltung.personFinanzenLesen(try await rpc.json("person_finanzen", ["p_person": .string(personId)]))
    }

    func forderungen(_ personId: String) async throws -> [ForderungZeile] {
        let filter: AnyJSON = .object(["person_id": .string(personId), "grenze": .integer(200)])
        return Verwaltung.forderungenUebersichtLesen(try await rpc.json("forderungen_uebersicht", ["p_filter": filter]))
    }

    func zuordnungen(_ mitgliedschaftId: String) async throws -> [Beitragszuordnung] {
        try await rpc.liste("beitragszuordnungen", ["p_mitgliedschaft_id": .string(mitgliedschaftId)])
    }

    /**
     * Akte zuerst (sie traegt die Seite und nennt die Mitgliedschaft), dann
     * Finanzen, Forderungen und Beitrag gleichzeitig; faellt einer davon aus,
     * steht dort der Fehler und der Rest bleibt.
     */
    func mitglied(_ personId: String) async throws -> MitgliedStand {
        let akte = try await akte(personId)
        let mId = akte.mitgliedschaften.first?.id
        let d = self
        // Ohne `async let`: mehrere davon brechen im optimierten Build ab (Daten/Gleichzeitig.swift, TCM-107).
        let (f, fo, z) = await gleichzeitig(
            { await Abschnitt.von { try await d.finanzen(personId) } },
            { await Abschnitt.von { try await d.forderungen(personId) } },
            { await Abschnitt.von { () async throws -> [Beitragszuordnung] in
                guard let mId else { return [] }
                return try await d.zuordnungen(mId)
            } }
        )
        return MitgliedStand(akte: akte, finanzen: f, forderungen: fo, zuordnungen: z)
    }

    func forderungAkte(_ id: String) async throws -> ForderungAkte {
        Verwaltung.forderungAkteLesen(try await rpc.json("forderung_akte", ["p_forderung": .string(id)]))
    }

    /// Die aktiven Arten, nach Reihenfolge.
    func beitragsarten(jahr: Int) async throws -> [Beitragsart] {
        let alle: [Beitragsart] = try await rpc.liste("beitragsarten_uebersicht", ["p_jahr": .integer(jahr)])
        return alle.filter { $0.aktiv == true }.sorted { ($0.reihenfolge ?? 0) < ($1.reihenfolge ?? 0) }
    }

    func rechtstexte() async throws -> [RechtstextZeile] {
        try await rpc.liste("rechtstexte_uebersicht")
    }

    // MARK: Schreiben

    func schluesselAusgeben(mitgliedschaftId: String, ohneForderung: Bool) async -> String? {
        var p: RpcParameter = ["p_mitgliedschaft_id": .string(mitgliedschaftId), "p_schluessel": .bool(true)]
        if ohneForderung { p["p_ohne_forderung"] = .bool(true) }
        return await rpc.schreiben("schluessel_setzen", p)
    }

    func schluesselZuruecknehmen(mitgliedschaftId: String) async -> String? {
        await rpc.schreiben("schluessel_setzen", ["p_mitgliedschaft_id": .string(mitgliedschaftId), "p_schluessel": .bool(false)])
    }

    /// `art` ist der gezeigte Hinweis (hinweisArt bzw. pfand_hinweise.art): Verlangt er
    /// inzwischen etwas anderes oder gibt es keinen mehr, lehnt die Datenbank ab (23514),
    /// und die Seite laedt neu.
    func pfandErledigen(mitgliedschaftId: String, art: String?) async -> String? {
        var p: RpcParameter = ["p_mitgliedschaft_id": .string(mitgliedschaftId)]
        if let art { p["p_art"] = .string(art) }
        return await rpc.schreiben("pfand_erledigen", p)
    }

    func mandatEntsperren(_ id: String) async -> String? {
        await rpc.schreiben("mandat_entsperren", ["p_id": .string(id)])
    }

    /// `zahlung` ist ruecknehmbare_zahlung_id aus forderung_akte: Gibt es inzwischen
    /// eine andere Buchung, lehnt die Datenbank ab (23514), und die Seite laedt neu.
    func zahlungZuruecknehmen(forderung: String, zahlung: String?, grund: String) async -> String? {
        var p: RpcParameter = ["p_forderung": .string(forderung), "p_grund": .string(grund)]
        if let zahlung { p["p_zahlung"] = .string(zahlung) }
        return await rpc.schreiben("zahlung_zuruecknehmen", p)
    }

    /// Ohne `korrektur` faellt p_angaben weg: Der Beitrag wechselt zum naechsten 01.01.
    func gemeinschaftBilden(a: String, b: String, beitragsart: String, korrektur: Bool) async -> String? {
        var p: RpcParameter = [
            "p_mitgliedschaft_a": .string(a), "p_mitgliedschaft_b": .string(b), "p_beitragsart_id": .string(beitragsart),
        ]
        if korrektur { p["p_angaben"] = .object(["korrektur": .bool(true)]) }
        do {
            let _: String = try await rpc.wert("beitragsgemeinschaft_bilden", p)
            return nil
        } catch {
            return Meldung.aus(error).text
        }
    }

    func gemeinschaftAufloesen(_ id: String) async -> String? {
        await rpc.schreiben("beitragsgemeinschaft_aufloesen", ["p_id": .string(id)])
    }

    func staffelSetzen(beitragsart: String, staffel: [Verwaltung.StaffelZeile]) async -> String? {
        let zeilen: [AnyJSON] = staffel.map {
            .object([
                "monat_von": .integer($0.monatVon), "monat_bis": .integer($0.monatBis),
                "anteil_prozent": .integer(Int($0.anteilProzent)),
            ])
        }
        return await rpc.schreiben("beitragsstaffel_setzen", ["p_beitragsart_id": .string(beitragsart), "p_staffel": .array(zeilen)])
    }

    func rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String) async -> String? {
        do {
            let _: String = try await rpc.wert("rechtstext_anlegen", [
                "p_code": .string(code), "p_titel": .string(titel), "p_text_md": .string(text), "p_gilt_fuer": .string(giltFuer),
            ])
            return nil
        } catch {
            return Meldung.aus(error).text
        }
    }

    /// `fassung` ist die Nummer beim Oeffnen des Blatts: Hat inzwischen jemand anderes
    /// den Text geaendert (neue Nummer), lehnt die Datenbank ab (23514).
    func rechtstextAendern(id: String, fassung: Int, titel: String, text: String) async -> String? {
        await rpc.schreiben("rechtstext_aendern", [
            "p_id": .string(id), "p_fassung": .integer(fassung), "p_titel": .string(titel), "p_text_md": .string(text),
        ])
    }
}
