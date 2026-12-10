/**
 * Ein Aufruf einer RPC, an einer Stelle fuer alle Bereiche
 *
 * Wie daten/Rpc.kt der Android-App: setzt den Kopf x-tcm-person nach der
 * Wahl im Umschalter (Handeln.swift), uebersetzt jeden Fehler mit
 * translateDbError und faengt den abgelehnten Kopf ab (istHandelnAbgelehnt):
 * dann geht die Wahl auf die eigene Person zurueck. Lesende Aufrufe werfen
 * den Satz als `Meldung`, schreibende geben ihn zurueck
 * (docs/native/app-api.md, "Fehler").
 *
 * Kein direkter Zugriff auf Tabellen: alles geht hier durch.
 */

import Foundation
import Supabase

/// Parameter einer RPC. Optionale Parameter fehlen, statt null zu sein (app-api.md).
typealias RpcParameter = [String: AnyJSON]

struct Rpc: Sendable {
    let client: SupabaseClient
    /// Die Wahl zur Zeit des Aufrufs; nil heisst: nie ein Kopf (Widgets, Push, Tests).
    let wahl: HandelnStand?

    init(client: SupabaseClient, wahl: HandelnStand? = nil) {
        self.client = client
        self.wahl = wahl
    }

    /// Der Kopf fuer einen Aufruf: abrechnungKopf, handelnKopf oder keiner.
    func kopf(_ name: String) -> [String: String] {
        wahl?.kopf(name) ?? [:]
    }

    private func antwort(_ name: String, _ parameter: RpcParameter) async throws -> PostgrestResponse<Void> {
        do {
            var abfrage = try client.rpc(name, params: parameter)
            for (k, v) in kopf(name) { abfrage = abfrage.setHeader(name: k, value: v) }
            return try await abfrage.execute()
        } catch {
            throw await uebersetzt(error)
        }
    }

    /// Jeder Fehler wird zum Satz; ein abgelehnter Kopf setzt die Wahl zurueck.
    private func uebersetzt(_ error: any Error) async -> Meldung {
        if let m = error as? Meldung { return m }
        let form = Meldung.form(error)
        let satz = DbFehler.translateDbError(form)
        if DbFehler.istHandelnAbgelehnt(form) { await wahl?.abgelehnt(satz) }
        return Meldung(text: satz)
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
