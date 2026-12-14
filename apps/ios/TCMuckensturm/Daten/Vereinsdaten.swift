/**
 * Was der Tab Verein von Supabase liest und schreibt
 *
 * Vertrag: docs/native/app-api.md, Abschnitt "Verein", und app-api.json.
 * Nur RPCs, alle ueber Rpc (Kopf x-tcm-person). Das Fenster zum
 * Zuruecknehmen einer Entnahme kommt je Zeile aus meine_entnahmen
 * (stornierbar_bis), die eigene Forderung zur Veranstaltung aus
 * veranstaltungen_fuer_mich (meine_forderung_*).
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`, schreibende
 * geben ein `Ergebnis` zurueck, dessen Meldung als Toast oder Hinweis erscheint.
 */

import Foundation
import Supabase

// MARK: - Modelle

/// Eine Zeile aus getraenkekarte.
struct Getraenk: Decodable, Equatable, Identifiable, Sendable, Korbartikel {
    let id: String
    var name: String?
    /// Enum getraenkekategorie: getraenk, speise, sonstiges
    var kategorie: String?
    var beschreibung: String?
    var preisCent: Int?
    var position: Int?
    /// So lange laesst sich eine Entnahme selbst zuruecknehmen (seit Teil 21, S9); fuer den Hinweis.
    var stornoMinuten: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, kategorie, beschreibung, position
        case preisCent = "preis_cent"
        case stornoMinuten = "storno_minuten"
    }
}

extension Getraenk {
    /// Ein unlesbares storno_minuten (etwa Text) laesst die Karte stehen; der Hinweis kommt dann ohne Zahl.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: try c.decodeIfPresent(String.self, forKey: .name),
            kategorie: try c.decodeIfPresent(String.self, forKey: .kategorie),
            beschreibung: try c.decodeIfPresent(String.self, forKey: .beschreibung),
            preisCent: try c.decodeIfPresent(Int.self, forKey: .preisCent),
            position: try c.decodeIfPresent(Int.self, forKey: .position),
            stornoMinuten: (try? c.decodeIfPresent(Int.self, forKey: .stornoMinuten)) ?? nil
        )
    }
}

/// Eine Zeile aus meine_arbeitsstunden: geleistete Stunden (ganze Stunden).
struct ArbeitsdienstEintrag: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var stunden: Double?
    var tag: String?
    var beschreibung: String?
    var veranstaltungId: String?

    enum CodingKeys: String, CodingKey {
        case id, stunden, tag, beschreibung
        case veranstaltungId = "veranstaltung_id"
    }

    init(id: String, stunden: Double?, tag: String?, beschreibung: String?, veranstaltungId: String? = nil) {
        self.id = id
        self.stunden = stunden
        self.tag = tag
        self.beschreibung = beschreibung
        self.veranstaltungId = veranstaltungId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        stunden = ((try? c.decodeIfPresent(Zahl.self, forKey: .stunden)) ?? nil)?.wert
        tag = try? c.decodeIfPresent(String.self, forKey: .tag)
        beschreibung = try? c.decodeIfPresent(String.self, forKey: .beschreibung)
        veranstaltungId = try? c.decodeIfPresent(String.self, forKey: .veranstaltungId)
    }

    /// Ganze Stunden ohne Komma, Bruchteile wie im Kern (stundenText).
    var stundenText: String { Veranstaltungen.stundenText(stunden ?? 0) }
}

/// Eine Veranstaltung im Detail mit dem eigenen Platz auf der Warteliste.
struct VeranstaltungDetail: Equatable, Sendable {
    let event: MitgliedEvent
    /// Eigener Platz auf der Warteliste, sonst nil
    let wartePlatz: Int?
}

// MARK: - Laden und Schreiben

struct Vereinsdaten: Sendable {
    let rpc: Rpc

    init(_ rpc: Rpc) { self.rpc = rpc }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    var start: Startdaten { Startdaten(rpc) }

    private func schreiben(_ aufruf: () async throws -> String) async -> Ergebnis {
        do {
            return .erfolg(try await aufruf())
        } catch {
            return .fehler(Meldung.aus(error).text)
        }
    }

    // MARK: Getraenke

    func getraenkekarte() async throws -> [Getraenk] {
        try await rpc.liste("getraenkekarte")
    }

    /// meine_entnahmen, je Zeile mit stornierbar_bis.
    func eigeneGetraenke() async throws -> [EigenesGetraenk] {
        try await start.eigeneGetraenke()
    }

    /// Ein Artikel mit Menge (1 bis 50) - je Artikel ein Aufruf, es gibt keinen Sammelauftrag.
    /// Mit der ID der neuen Entnahme, damit "Rückgängig" genau diese zuruecknimmt.
    func bucheGetraenk(_ itemId: String, menge: Int) async -> (ergebnis: Ergebnis, id: String?) {
        do {
            let id: String = try await rpc.wert("entnahme_buchen", ["p_getraenk": .string(itemId), "p_menge": .integer(menge)])
            return (.erfolg("Gebucht."), id)
        } catch {
            return (.fehler(Meldung.aus(error).text), nil)
        }
    }

    func storniereGetraenk(_ entnahmeId: String) async -> Ergebnis {
        await schreiben {
            try await rpc.ausfuehren("entnahme_stornieren", ["p_id": .string(entnahmeId), "p_grund": .string("Fehlbuchung")])
            return "Zurückgenommen."
        }
    }

    // MARK: Arbeitsdienst

    /// Die eigenen Eintraege eines Jahres, die neuesten zuerst.
    func arbeitsdienstEintraege(jahr: Int) async throws -> [ArbeitsdienstEintrag] {
        try await rpc.liste("meine_arbeitsstunden", ["p_jahr": .integer(jahr)])
    }

    func arbeitsdienst() async throws -> Arbeitsdienst? {
        try await start.arbeitsdienst()
    }

    // MARK: Veranstaltungen

    func veranstaltungen() async throws -> [MitgliedEvent] {
        try await start.veranstaltungen()
    }

    /// Ohne Treffer nil. Der Platz auf der Warteliste ist Beiwerk: schlaegt er fehl, gibt es keinen.
    func veranstaltung(_ id: String) async throws -> VeranstaltungDetail? {
        async let platz: Int?? = try? rpc.wert("mein_wartelistenplatz", ["p_veranstaltung": .string(id)]) as Int?
        guard let event = try await start.veranstaltungen().first(where: { $0.id == id }) else { return nil }
        return VeranstaltungDetail(event: event, wartePlatz: (await platz) ?? nil)
    }

    /// Ohne Bemerkung faellt p_bemerkung weg.
    private func anmeldung(_ id: String, _ begleitpersonen: Int, _ bemerkung: String) -> RpcParameter {
        var p: RpcParameter = ["p_veranstaltung": .string(id), "p_begleitpersonen": .integer(begleitpersonen)]
        let b = bemerkung.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.isEmpty { p["p_bemerkung"] = .string(b) }
        return p
    }

    /// Mit dem Stand, den die Datenbank vergeben hat: `warteliste` ist wahr bei "wartend".
    func meldeAn(_ id: String, begleitpersonen: Int, bemerkung: String) async -> (ergebnis: Ergebnis, warteliste: Bool) {
        do {
            let stand: String = try await rpc.wert("veranstaltung_anmelden", anmeldung(id, begleitpersonen, bemerkung))
            let warteliste = stand == "wartend"
            // Fuer ein Kind ohne "du" (wie Android und Web).
            let satz = kind
                ? (warteliste ? "Ausgebucht – auf der Warteliste." : "Angemeldet.")
                : (warteliste ? "Ausgebucht – du stehst auf der Warteliste." : "Du bist angemeldet.")
            return (.erfolg(satz), warteliste)
        } catch {
            return (.fehler(Meldung.aus(error).text), false)
        }
    }

    func aendereAnmeldung(_ id: String, begleitpersonen: Int, bemerkung: String) async -> Ergebnis {
        await schreiben {
            let stand: String = try await rpc.wert("anmeldung_aendern", anmeldung(id, begleitpersonen, bemerkung))
            if kind { return stand == "wartend" ? "Geändert – weiter auf der Warteliste." : "Die Anmeldung ist geändert." }
            return stand == "wartend" ? "Geändert – du stehst weiter auf der Warteliste." : "Deine Anmeldung ist geändert."
        }
    }

    func meldeAb(_ id: String) async -> Ergebnis {
        await schreiben {
            try await rpc.ausfuehren("veranstaltung_abmelden", ["p_veranstaltung": .string(id)])
            return kind ? "Abgemeldet." : "Du bist abgemeldet."
        }
    }

    /// Gehandelt wird fuer ein Kind („Für“ im Verein).
    private var kind: Bool { rpc.wahl?.fuerAndere ?? false }
}
