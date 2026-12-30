/**
 * Was der Tab Verein von Supabase liest und schreibt
 *
 * Vertrag: docs/native/app-api.md, Abschnitt "Verein", und app-api.json.
 * Nur RPCs, alle ueber Rpc. Das Fenster zum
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

    /// Nach einer eigenen Aenderung, bis neu geladen ist: ohne alles, was damit nicht mehr stimmt.
    func nach(_ a: Anmeldung, stand: String) -> VeranstaltungDetail {
        var e = event
        e.meinStand = stand
        (e.meineBegleitpersonen, e.meineBemerkung) = (a.begleitpersonen, a.bemerkung)
        e.meineGebuehrCent = stand == "angemeldet" ? Veranstaltungen.eventGebuehrCents(e.gebuehrCent, begleitpersonen: a.begleitpersonen) : nil
        (e.plaetze, e.personen, e.warteliste) = (nil, nil, nil)
        return VeranstaltungDetail(event: e, wartePlatz: nil)
    }
}

/// Was hinausgeht: anmelden, aendern oder abmelden. Die Bemerkung ohne Raender, wie die Datenbank sie ablegt.
struct Anmeldung: Hashable, Sendable {
    enum Art { case neu, aendern, ab }
    let art: Art
    let begleitpersonen: Int
    let bemerkung: String

    init(_ art: Art, begleitpersonen: Int = 0, bemerkung: String = "") {
        (self.art, self.begleitpersonen) = (art, begleitpersonen)
        self.bemerkung = bemerkung.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Womit das Blatt beginnt: die eigene Anmeldung, sonst leer. Nach dem Abmelden stehen die alten Angaben noch da.
    init(aus e: MitgliedEvent) {
        self = VereinLogik.dabei(e)
            ? Anmeldung(.aendern, begleitpersonen: e.meineBegleitpersonen ?? 0, bemerkung: e.meineBemerkung ?? "") : Anmeldung(.neu)
    }

    /// Ob genau das in der Datenbank steht, gleich ob angemeldet oder auf der Warteliste.
    func steht(_ e: MitgliedEvent) -> Bool {
        if art == .ab { return e.meinStand == "abgemeldet" }
        let da = Anmeldung(aus: e)
        return da.art == .aendern && da.begleitpersonen == begleitpersonen && da.bemerkung == bemerkung
    }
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
    /// Nur eine bestätigte Entnahme hat eine ID. nil lässt offen, ob die Buchung ankam.
    func bucheGetraenk(_ itemId: String, menge: Int) async -> (ergebnis: Ergebnis, id: String?)? {
        do {
            let id: String = try await rpc.wert("entnahme_buchen", ["p_getraenk": .string(itemId), "p_menge": .integer(menge)])
            return (.erfolg("Gebucht."), id)
        } catch {
            let meldung = Meldung.aus(error)
            return meldung.ohneAntwort ? nil : (.fehler(meldung.text), nil)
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

    /// Meldet an, aendert oder meldet ab und gibt den Stand danach zurueck. Glaubt nur der Datenbank: Sie nennt ihn, beim
    /// Abmelden schickt sie nichts.
    func sende(_ id: String, _ a: Anmeldung) async -> Result<String, Meldung> {
        var p: RpcParameter = ["p_veranstaltung": .string(id)]
        if a.art == .ab { return await rpc.versuche("veranstaltung_abmelden", p, nur204: true).map { .failure($0) } ?? .success("abgemeldet") }
        p["p_begleitpersonen"] = .integer(a.begleitpersonen)
        p.wennDa("p_bemerkung", Platzplan.nichtLeer(a.bemerkung))
        do {
            let stand: String = try await rpc.wert(a.art == .neu ? "veranstaltung_anmelden" : "anmeldung_aendern", p)
            return ["angemeldet", "wartend"].contains(stand) ? .success(stand) : .failure(Rpc.fremdeAntwort)
        } catch {
            return .failure(Meldung.aus(error))
        }
    }
}
