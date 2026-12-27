/**
 * Ein Aufruf einer RPC, an einer Stelle fuer alle Bereiche
 *
 * Wie daten/Rpc.kt der Android-App: uebersetzt jeden Fehler mit
 * translateDbError. Lesende Aufrufe werfen den Satz als `Meldung`,
 * schreibende geben ihn zurueck (docs/native/app-api.md, "Fehler").
 * Jeder Aufruf gilt der angemeldeten Person.
 *
 * Kein direkter Zugriff auf Tabellen: alles geht hier durch.
 */

import Foundation
import Supabase

/// Parameter einer RPC. Optionale Parameter fehlen, statt null zu sein (app-api.md).
typealias RpcParameter = [String: AnyJSON]

struct Rpc: Sendable {
    let client: SupabaseClient

    private func antwort(_ name: String, _ parameter: RpcParameter) async throws -> PostgrestResponse<Void> {
        do {
            return try await client.rpc(name, params: parameter).execute()
        } catch {
            throw Meldung.aus(error)
        }
    }

    private func dekodiert<T: Decodable>(_ daten: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: daten)
        } catch {
            throw Meldung.aus(error)
        }
    }

    /// Liste von Zeilen (setof, returns table).
    func liste<T: Decodable>(_ name: String, _ parameter: RpcParameter = [:]) async throws -> [T] {
        try dekodiert(try await antwort(name, parameter).data)
    }

    /// Die erste Zeile; ohne Zeile nil (buchungsregeln, mein_kontingent).
    func ersteZeile<T: Decodable>(_ name: String, _ parameter: RpcParameter = [:]) async throws -> T? {
        let zeilen: [T] = try await liste(name, parameter)
        return zeilen.first
    }

    /// Ein einzelner Wert (number, string, boolean, enum).
    func wert<T: Decodable>(_ name: String, _ parameter: RpcParameter = [:]) async throws -> T {
        try dekodiert(try await antwort(name, parameter).data)
    }

    /// jsonb fuer einen Leser des Kerns; die Leser werfen nie.
    func json(_ name: String, _ parameter: RpcParameter = [:]) async throws -> JSONWert {
        Leser.parse(try await antwort(name, parameter).data)
    }

    /// Wie `json`, glaubt aber nur der Datenbank: `stimmt` erkennt ihre Antwort. Aus einer Seite von davor machte der
    /// Leser sonst "gibt es nicht".
    func json(_ name: String, stimmt: (JSONWert) -> Bool) async throws -> JSONWert {
        let antwort = try await json(name)
        guard stimmt(antwort) else { throw Self.fremdeAntwort }
        return antwort
    }

    /// Status 200, aber nicht von der Datenbank.
    private static let fremdeAntwort = Meldung(text: DbFehler.allgemeinerFehlerText, ohneAntwort: true)

    /// Ein Aufruf ohne Rueckgabe, der wirft.
    func ausfuehren(_ name: String, _ parameter: RpcParameter = [:]) async throws {
        _ = try await antwort(name, parameter)
    }

    /// Ein schreibender Aufruf ohne Rueckgabe: nil heisst ok, sonst der Satz fuer die Anzeige.
    func schreiben(_ name: String, _ parameter: RpcParameter = [:]) async -> String? {
        do {
            try await ausfuehren(name, parameter)
            return nil
        } catch {
            return Meldung.aus(error).text
        }
    }

    /// Wie `schreiben`, unterscheidet aber ein Nein von einer fehlenden Antwort und glaubt nur der Datenbank: Auch was
    /// davor steht, antwortet mit 200. `gibtKennung`: Sie schickt die Kennung des Neuen, sonst nichts oder `null`.
    func versuche(_ name: String, _ parameter: RpcParameter = [:], gibtKennung: Bool = false) async -> Meldung? {
        do {
            let daten = try await antwort(name, parameter).data
            let bestaetigt = gibtKennung
                ? (try? JSONDecoder().decode(UUID.self, from: daten)) != nil
                : ["", "null"].contains(Profil.trim(String(decoding: daten, as: UTF8.self)))
            return bestaetigt ? nil : Self.fremdeAntwort
        } catch {
            return Meldung.aus(error)
        }
    }
}

extension RpcParameter {
    /// Setzt einen Wert nur, wenn es einen gibt (optionale Parameter fehlen statt null).
    mutating func wennDa(_ schluessel: String, _ wert: String?) {
        if let wert { self[schluessel] = .string(wert) }
    }

    mutating func wennDa(_ schluessel: String, _ wert: Double?) {
        if let wert { self[schluessel] = .double(wert) }
    }

    mutating func wennDa(_ schluessel: String, _ wert: Int?) {
        if let wert { self[schluessel] = .integer(wert) }
    }

    mutating func wennDa(_ schluessel: String, _ wert: Bool?) {
        if let wert { self[schluessel] = .bool(wert) }
    }

    mutating func wennDa(_ schluessel: String, _ wert: [String]?) {
        if let wert { self[schluessel] = .array(wert.map { .string($0) }) }
    }
}
