/**
 * Ideen & Fehler (TCM-99): was das Konto dafuer liest und schreibt
 *
 * Vertrag: docs/native/app-api.md, Abschnitt "Ideen & Fehler", und
 * app-api.json. Drei RPCs: ideen, idee_stimme_setzen, rueckmeldung_anlegen.
 * Sie handeln immer fuer die angemeldete Person, der Kopf x-tcm-person wirkt
 * nicht; deshalb laufen sie hier stets ohne Wahl (Rpc ohne HandelnStand).
 *
 * Keine eigenen Regeln: Laengen, Grenze je Tag und Plattform prueft die
 * Datenbank, ihre Saetze kommen ueber translateDbError unveraendert an.
 */

import Foundation
import Supabase

// MARK: - Modelle

/// Eine Zeile aus ideen. Ausser der Kennung ist alles optional (app-api.md, "Nullbarkeit").
struct Idee: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    var titel: String?
    /// Fehlt, wenn es keine Beschreibung gibt.
    var beschreibung: String?
    var angelegtAm: String?
    var stimmen: Int?
    var meineStimme: Bool?
    /// Die eigene Idee: gelbe Marke "Deine Idee".
    var istEigene: Bool?

    enum CodingKeys: String, CodingKey {
        case id, titel, beschreibung, stimmen
        case angelegtAm = "angelegt_am"
        case meineStimme = "meine_stimme"
        case istEigene = "ist_eigene"
    }
}

/// Sortierung der Liste (p_sortierung).
enum IdeenSortierung: String, CaseIterable, Hashable, Sendable {
    case beliebt, neu

    var text: String {
        switch self {
        case .beliebt: "Beliebt"
        case .neu: "Neu"
        }
    }
}

/// Idee oder Fehler (p_art, Enum rueckmeldungsart).
enum RueckmeldungsArt: String, CaseIterable, Hashable, Identifiable, Sendable {
    case idee, fehler

    var id: String { rawValue }

    var text: String {
        switch self {
        case .idee: "Idee"
        case .fehler: "Fehler"
        }
    }
}

/// Antwort auf eine Stimme: die neue Zahl der Herzen oder der Satz der Datenbank.
enum StimmErgebnis: Equatable, Sendable {
    case zahl(Int)
    case fehler(String)
}

// MARK: - Laden und Schreiben

struct Ideendaten: Sendable {
    let rpc: Rpc

    /// Immer ohne Wahl: auch aus einem Rpc mit Wahl wird einer ohne Kopf.
    init(_ rpc: Rpc) { self.rpc = Rpc(client: rpc.client) }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    /// Plattform fuer p_plattform.
    static let plattform = "ios"

    /// Die Version der App (CFBundleShortVersionString) fuer p_version; ohne Angabe fehlt der Parameter.
    static var appVersion: String? {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return (v?.isEmpty ?? true) ? nil : v
    }

    func ideen(_ sortierung: IdeenSortierung) async throws -> [Idee] {
        try await rpc.liste("ideen", ["p_sortierung": .string(sortierung.rawValue)])
    }

    /// Setzt (dafuer) oder nimmt die eigene Stimme zurueck; liefert die neue Zahl.
    func stimmeSetzen(_ id: String, dafuer: Bool) async -> StimmErgebnis {
        do {
            let zahl: Int = try await rpc.wert("idee_stimme_setzen", ["p_id": .string(id), "p_dafuer": .bool(dafuer)])
            return .zahl(zahl)
        } catch {
            return .fehler(Meldung.aus(error).text)
        }
    }

    /// Parameter fuer rueckmeldung_anlegen: eine leere Beschreibung und eine fehlende Version fallen weg.
    static func anlegenParameter(art: RueckmeldungsArt, titel: String, beschreibung: String, version: String?) -> RpcParameter {
        var p: RpcParameter = [
            "p_art": .string(art.rawValue),
            "p_titel": .string(titel.trimmingCharacters(in: .whitespacesAndNewlines)),
            "p_plattform": .string(plattform),
        ]
        let b = beschreibung.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.isEmpty { p["p_beschreibung"] = .string(b) }
        p.wennDa("p_version", version)
        return p
    }

    /// Idee vorschlagen oder Fehler melden; bei Erfolg der Dank fuer die Bestaetigung.
    func anlegen(art: RueckmeldungsArt, titel: String, beschreibung: String, version: String? = Ideendaten.appVersion) async -> Ergebnis {
        do {
            // Die Kennung der neuen Zeile braucht die App nicht.
            try await rpc.ausfuehren("rueckmeldung_anlegen", Self.anlegenParameter(art: art, titel: titel, beschreibung: beschreibung, version: version))
            return .erfolg(IdeenLogik.danke(art))
        } catch {
            return .fehler(Meldung.aus(error).text)
        }
    }
}
