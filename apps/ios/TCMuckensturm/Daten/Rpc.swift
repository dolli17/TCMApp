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
            try await sitzungAbwarten()
            return try await client.rpc(name, params: parameter).execute()
        } catch {
            throw Meldung.aus(error)
        }
    }

    /// Beim Start stehen die Seiten schon da, waehrend das Token noch erneuert wird. Gelingt das nicht, fragte
    /// supabase-swift ohne Anmeldung, und die Datenbank meldete eine fehlende Berechtigung. Dann geht nichts hinaus.
    private func sitzungAbwarten() async throws {
        do {
            _ = try await laengstens(Self.frist) { try await client.auth.session }
        } catch let fehler as AuthError {
            // Der Server ist gestoert oder ueberlastet: Das ist keine Absage.
            if case let .api(_, _, _, antwort) = fehler, antwort.statusCode >= 500 || antwort.statusCode == 429 { throw fehler }
            throw PostgrestError(code: "42501", message: "permission denied")
        }
    }

    /// Laenger wartet niemand vor einem Ladekreis.
    static let frist = Duration.seconds(15)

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

    /// Wie `json`, glaubt aber nur der Datenbank: Sie nennt alle `felder`, auch die leeren. Aus einer Seite von davor
    /// machte der Leser sonst "gibt es nicht".
    func json(_ name: String, felder: [String]) async throws -> JSONWert {
        let antwort = try await json(name)
        guard felder.allSatisfy({ antwort[$0] != nil }) else { throw Self.fremdeAntwort }
        return antwort
    }

    /// Status 200, aber nicht von der Datenbank.
    static let fremdeAntwort = Meldung(text: DbFehler.allgemeinerFehlerText, ohneAntwort: true)

    /// Ein Aufruf ohne Rueckgabe, der wirft.
    func ausfuehren(_ name: String, _ parameter: RpcParameter = [:]) async throws {
        _ = try await antwort(name, parameter)
    }

    /// Ein schreibender Aufruf: nil heisst ok, sonst steht da, warum nicht. Unterscheidet ein Nein von einer fehlenden
    /// Antwort und glaubt nur der Datenbank: Auch was davor steht, antwortet mit 200. `gibtKennung`: Sie schickt die
    /// Kennung des Neuen, sonst nichts oder `null`. `nur204`: nichts, und das mit Status 204.
    func versuche(_ name: String, _ parameter: RpcParameter = [:], gibtKennung: Bool = false, nur204: Bool = false) async -> Meldung? {
        do {
            let antwort = try await antwort(name, parameter)
            let daten = antwort.data
            let bestaetigt = nur204 ? daten.isEmpty && antwort.status == 204 : gibtKennung
                ? (try? JSONDecoder().decode(UUID.self, from: daten)) != nil
                : daten.isEmpty || daten == Data("null".utf8)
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
