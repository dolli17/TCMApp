/**
 * Was Home, Glocke und Neuigkeiten von Supabase lesen
 *
 * Vertrag: docs/native/app-api.md und app-api.json. Die Felder heissen wie
 * in der Datenbank. Jede Rueckgabespalte ist optional, die nicht
 * offensichtlich Pflicht ist (Kennungen, Zeitpunkte). Alle Aufrufe gehen
 * ueber Rpc (Kopf x-tcm-person, translateDbError); lesende werfen den
 * uebersetzten Satz als `Meldung`.
 */

import Foundation
import Supabase

/// Ein Fehler, dessen Text die App unveraendert zeigt.
struct Meldung: Error, Equatable, LocalizedError {
    let text: String
    var errorDescription: String? { text }

    /// Aus einem beliebigen Fehler den Satz fuer die Anzeige machen.
    static func aus(_ fehler: any Error) -> Meldung {
        if let meldung = fehler as? Meldung { return meldung }
        return Meldung(text: DbFehler.translateDbError(form(fehler)))
    }

    /// Die Form, die translateDbError erwartet (wie der Fehler von supabase-js).
    static func form(_ fehler: any Error) -> PostgresFehler {
        if let p = fehler as? PostgrestError {
            return PostgresFehler(code: p.code, message: p.message, details: p.details, hint: p.hint)
        }
        if fehler is URLError {
            // Wie fetch in React Native: wird zu "Keine Verbindung zum Server."
            return PostgresFehler(message: "Network request failed")
        }
        // Decodierfehler u. a.: englischer Text ohne Regel - landet beim allgemeinen Satz.
        return PostgresFehler(message: "unbekannt")
    }
}

// MARK: - Modelle

/// Eine Zeile aus meine_buchungen.
struct MeineBuchung: Decodable, Equatable, Identifiable, Sendable, Zeitraum {
    let belegungId: String
    let beginn: String
    let ende: String
    var platzName: String?
    /// Enum belegungssorte: buchung oder sperrung
    var sorte: String?
    var artSchluessel: String?
    var artName: String?
    var titel: String?
    var bucherName: String?
    var binBucher: Bool?
    var spieler: [String?]?
    /// Termin eines Kindes (Handeln ohne Umschalter): seine Kennung; nil heisst man selbst. Nicht aus der Datenbank.
    var fuerId: String?
    /// Sein Vorname, statt "Du".
    var fuerName: String?

    var id: String { belegungId }

    enum CodingKeys: String, CodingKey {
        case beginn, ende, sorte, titel, spieler
        case belegungId = "belegung_id"
        case platzName = "platz_name"
        case artSchluessel = "art_schluessel"
        case artName = "art_name"
        case bucherName = "bucher_name"
        case binBucher = "bin_bucher"
    }
}

/// Eine Zeile aus offene_spiele.
struct OffenesSpiel: Decodable, Equatable, Identifiable, Sendable, Zeitraum {
    let belegungId: String
    let beginn: String
    let ende: String
    var platzName: String?
    var artSchluessel: String?
    var artName: String?
    var bucherId: String?
    var bucherName: String?
    var istEigene: Bool?
    var spieler: [String?]?
    var frei: Int?
    var binDabei: Bool?
    /// Filter der Suche ("Nur für …").
    var lkVon: Double?
    var lkBis: Double?
    /// Enum geschlecht: weiblich, maennlich; nil heisst alle
    var fuer: String?
    /// Nur ein Kind ist dabei oder hat gebucht, man selbst nicht: sein Vorname statt "Du". Nicht aus der Datenbank.
    var kindName: String?

    var id: String { belegungId }

    var suchfilter: Suchfilter { Suchfilter(von: lkVon, bis: lkBis, fuer: fuer) }

    enum CodingKeys: String, CodingKey {
        case beginn, ende, spieler, frei, fuer
        case belegungId = "belegung_id"
        case platzName = "platz_name"
        case artSchluessel = "art_schluessel"
        case artName = "art_name"
        case bucherId = "bucher_id"
        case bucherName = "bucher_name"
        case istEigene = "ist_eigene"
        case binDabei = "bin_dabei"
        case lkVon = "lk_von"
        case lkBis = "lk_bis"
    }
}

/// Eine Belegung aus tagesplan.
struct TagesBelegung: Decodable, Equatable, Sendable, BelegterSlot, Belegungsmerkmale {
    let belegungId: String
    let platzId: String
    let beginn: String
    let ende: String
    /// Enum belegungssorte: buchung oder sperrung
    var sorte: String?
    var serieId: String?
    var artSchluessel: String?
    var artName: String?
    var titel: String?
    var bucherId: String?
    var bucherName: String?
    var istEigene: Bool?
    var binDabei: Bool?
    var suchtMitspieler: Bool?
    var frei: Int?
    var spieler: [String?]?
    var spielerIds: [String?]?
    var gaeste: [String?]?
    /// Filter der Suche ("Nur für …").
    var sucheLkVon: Double?
    var sucheLkBis: Double?
    var sucheFuer: String?

    var suchfilter: Suchfilter { Suchfilter(von: sucheLkVon, bis: sucheLkBis, fuer: sucheFuer) }

    enum CodingKeys: String, CodingKey {
        case beginn, ende, sorte, titel, frei, spieler, gaeste
        case belegungId = "belegung_id"
        case platzId = "platz_id"
        case serieId = "serie_id"
        case artSchluessel = "art_schluessel"
        case artName = "art_name"
        case bucherId = "bucher_id"
        case bucherName = "bucher_name"
        case istEigene = "ist_eigene"
        case binDabei = "bin_dabei"
        case suchtMitspieler = "sucht_mitspieler"
        case spielerIds = "spieler_ids"
        case sucheLkVon = "suche_lk_von"
        case sucheLkBis = "suche_lk_bis"
        case sucheFuer = "suche_fuer"
    }
}

/// Die eine Zeile aus buchungsregeln.
struct Buchungsregeln: Decodable, Equatable, Sendable {
    var oeffnung: String?
    var schluss: String?
    var rasterMinuten: Int?
    var vorlaufTage: Int?
    var maxOffen: Int?
    var anzeigeMinuten: Int?
    var gastgebuehrCent: Int?

    enum CodingKeys: String, CodingKey {
        case oeffnung, schluss
        case rasterMinuten = "raster_minuten"
        case vorlaufTage = "vorlauf_tage"
        case maxOffen = "max_offen"
        case anzeigeMinuten = "anzeige_minuten"
        case gastgebuehrCent = "gastgebuehr_cent"
    }
}

/// Eine aktive Buchungs- oder Sperrart aus belegungsarten_aktiv.
struct Buchungsart: Decodable, Equatable, Sendable {
    let schluessel: String
    var name: String?
    var dauerMinuten: Int?
    var mitspielerPflicht: Bool?
    var minSpieler: Int?
    var maxSpieler: Int?
    var position: Int?

    enum CodingKeys: String, CodingKey {
        case schluessel, name, position
        case dauerMinuten = "dauer_minuten"
        case mitspielerPflicht = "mitspieler_pflicht"
        case minSpieler = "min_spieler"
        case maxSpieler = "max_spieler"
    }
}

/// Ein aktiver Platz aus plaetze_aktiv.
struct AktiverPlatz: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String?
    var kurzname: String?
    var position: Int?
    var zusatz: String?
}

/// Eine Zeile aus meine_benachrichtigungen.
struct Benachrichtigung: Decodable, Equatable, Identifiable, Sendable, Benachrichtigungsdaten {
    let id: String
    var art: String?
    var gruppe: String?
    var titel: String?
    var text: String?
    let angelegtAm: String
    var gelesenAm: String?
    var veranstaltungId: String?
    var belegungId: String?
    /// Fuer eine vertretene Person: wen die Nachricht betrifft.
    var betrifftId: String?
    var betrifftName: String?
    var betrifftVorname: String?

    enum CodingKeys: String, CodingKey {
        case id, art, gruppe, titel, text
        case angelegtAm = "angelegt_am"
        case gelesenAm = "gelesen_am"
        case veranstaltungId = "veranstaltung_id"
        case belegungId = "belegung_id"
        case betrifftId = "betrifft_id"
        case betrifftName = "betrifft_name"
        case betrifftVorname = "betrifft_vorname"
    }

    /// Der Titel mit dem Vornamen der betroffenen Person davor (benachrichtigungTitel).
    var anzeigeTitel: String {
        Benachrichtigungen.benachrichtigungTitel(titel ?? "", betrifftName: betrifftName, betrifftVorname: betrifftVorname)
    }
}

/// Eine Zeile aus meine_entnahmen.
struct EigenesGetraenk: Decodable, Equatable, Identifiable, Sendable, Getraenkekauf {
    let id: String
    var getraenkName: String?
    var menge: Int?
    var einzelpreisCent: Int?
    var summeCent: Int?
    var angelegtAm: String?
    var storniertAm: String?
    /// Bis wann die Person die Entnahme selbst zuruecknehmen kann (vom Server).
    var stornierbarBis: String?
    /// Enum entnahmequelle
    var quelle: String?
    var forderungId: String?

    enum CodingKeys: String, CodingKey {
        case id, menge, quelle
        case getraenkName = "getraenk_name"
        case einzelpreisCent = "einzelpreis_cent"
        case summeCent = "summe_cent"
        case angelegtAm = "angelegt_am"
        case storniertAm = "storniert_am"
        case stornierbarBis = "stornierbar_bis"
        case forderungId = "forderung_id"
    }
}

/// Eine Zeile aus mein_arbeitsdienst (je Jahr). Stunden sind numeric, also Zahl oder Text.
struct Arbeitsdienst: Decodable, Equatable, Sendable {
    var jahr: Int?
    var soll: Double?
    var ist: Double?
    var fehlend: Double?
    var betragCent: Int?
    var abgerechnet: Bool?
    var forderungId: String?

    enum CodingKeys: String, CodingKey {
        case jahr, soll, ist, fehlend, abgerechnet
        case betragCent = "betrag_cent"
        case forderungId = "forderung_id"
    }

    init(jahr: Int?, soll: Double?, ist: Double?, fehlend: Double?, betragCent: Int? = nil, abgerechnet: Bool? = nil, forderungId: String? = nil) {
        self.jahr = jahr
        self.soll = soll
        self.ist = ist
        self.fehlend = fehlend
        self.betragCent = betragCent
        self.abgerechnet = abgerechnet
        self.forderungId = forderungId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jahr = try? c.decodeIfPresent(Int.self, forKey: .jahr)
        soll = ((try? c.decodeIfPresent(Zahl.self, forKey: .soll)) ?? nil)?.wert
        ist = ((try? c.decodeIfPresent(Zahl.self, forKey: .ist)) ?? nil)?.wert
        fehlend = ((try? c.decodeIfPresent(Zahl.self, forKey: .fehlend)) ?? nil)?.wert
        betragCent = try? c.decodeIfPresent(Int.self, forKey: .betragCent)
        abgerechnet = try? c.decodeIfPresent(Bool.self, forKey: .abgerechnet)
        forderungId = try? c.decodeIfPresent(String.self, forKey: .forderungId)
    }

    /// Was arbeitsdienstText braucht. Ganze Stunden zeigt stundenText ohne Komma; Bruchteile wie Kern und Android.
    var stand: ArbeitsdienstStand {
        ArbeitsdienstStand(
            jahr: jahr ?? Zeit.jahr(Date()),
            soll: soll ?? 0, ist: ist ?? 0, fehlend: fehlend ?? 0,
            betragCent: betragCent ?? 0, abgerechnet: abgerechnet ?? false
        )
    }
}

/// Vor- und Nachname, etwa aus ich().
struct MeinName: Equatable, Sendable {
    let vorname: String
    let nachname: String
}

extension Ich {
    /// Ohne Person (Theke, kein Zugang) kein Name.
    var name: MeinName? { person.map { MeinName(vorname: $0.vorname, nachname: $0.nachname) } }
}

// MARK: - Laden

struct Startdaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) { self.rpc = rpc }

    /// Ohne Wahl: immer die angemeldete Person (Widgets, Tests).
    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    /// ich() laeuft immer ohne Kopf.
    func ich() async throws -> Ich {
        IchLogik.ichLesen(try await Rpc(client: rpc.client).json("ich"))
    }

    /// Name aus ich(), ohne Person nil.
    func meinName() async throws -> MeinName? {
        try await ich().name
    }

    func meineBuchungen() async throws -> [MeineBuchung] {
        try await rpc.liste("meine_buchungen")
    }

    func offeneSpiele() async throws -> [OffenesSpiel] {
        try await rpc.liste("offene_spiele")
    }

    /// Belegungen eines Berliner Tages ("2026-10-29").
    func tagesplan(_ tag: String) async throws -> [TagesBelegung] {
        try await rpc.liste("tagesplan", ["p_tag": .string(tag)])
    }

    /// Ohne Zeile nil.
    func buchungsregeln() async throws -> Buchungsregeln? {
        try await rpc.ersteZeile("buchungsregeln")
    }

    func buchungsarten() async throws -> [Buchungsart] {
        try await rpc.liste("belegungsarten_aktiv", ["p_sorte": .string("buchung")])
    }

    func plaetze() async throws -> [AktiverPlatz] {
        try await rpc.liste("plaetze_aktiv")
    }

    func eigeneGetraenke() async throws -> [EigenesGetraenk] {
        try await rpc.liste("meine_entnahmen")
    }

    /// Das laufende Jahr; ohne Zeile nil.
    func arbeitsdienst() async throws -> Arbeitsdienst? {
        try await rpc.ersteZeile("mein_arbeitsdienst")
    }

    func veranstaltungen() async throws -> [MitgliedEvent] {
        try await rpc.liste("veranstaltungen_fuer_mich")
    }

    /// Ungelesen zuerst, dann die neuesten. Ohne Kopf: die Nachrichten der angemeldeten Person.
    func benachrichtigungen(limit: Int = 30) async throws -> [Benachrichtigung] {
        try await rpc.liste("meine_benachrichtigungen", ["p_limit": .integer(limit)])
    }

    /// Ohne p_ids: alle. Gibt die Zahl der markierten zurueck.
    @discardableResult
    func markiereGelesen() async throws -> Int {
        try await rpc.wert("benachrichtigungen_gelesen")
    }

    /// Ein Fehler zaehlt als 0 - die Glocke bleibt dann einfach leer.
    func ungelesen() async -> Int {
        (try? await rpc.wert("meine_ungelesenen") as Int) ?? 0
    }
}
