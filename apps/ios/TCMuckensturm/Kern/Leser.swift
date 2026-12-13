/**
 * Lesehilfen fuer Antworten in jsonb
 *
 * Wie packages/core/src/geld-leser.ts und kern/Leser.kt der Android-App: Ein
 * Leser wirft nie. Fehlt ein Feld oder hat es den falschen Typ, gilt die
 * Vorgabe: "" fuer Pflichttext, nil fuer Felder, die leer sein koennen, 0,
 * false, leere Liste. Unbekannte Werte eines Enums bleiben als Text stehen.
 * Die Leser selbst liegen beim Thema (Ich.swift, Abrechnung.swift,
 * Onboarding.swift, Profil.swift).
 */

import Foundation

/// Ein beliebiger JSON-Wert, Sendable und ohne Any.
enum JSONWert: Sendable, Equatable, Decodable {
    case null
    case wahr(Bool)
    case zahl(Double)
    case text(String)
    case liste([JSONWert])
    case objekt([String: JSONWert])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .wahr(b) }
        else if let d = try? c.decode(Double.self) { self = .zahl(d) }
        else if let t = try? c.decode(String.self) { self = .text(t) }
        else if let l = try? c.decode([JSONWert].self) { self = .liste(l) }
        else if let o = try? c.decode([String: JSONWert].self) { self = .objekt(o) }
        else { self = .null }
    }

    /// Ein Feld eines Objekts; bei allem anderen nil.
    subscript(_ schluessel: String) -> JSONWert? {
        if case let .objekt(o) = self { return o[schluessel] }
        return nil
    }

    /// Fuer Tests und Kopien: zurueck in JSON-Daten.
    var alsObjekt: Any {
        switch self {
        case .null: NSNull()
        case let .wahr(b): b
        case let .zahl(d): d
        case let .text(t): t
        case let .liste(l): l.map(\.alsObjekt)
        case let .objekt(o): o.mapValues(\.alsObjekt)
        }
    }
}

enum Leser {
    /// Text in JSON gelesen; was keins ist, ergibt .null.
    static func parse(_ daten: Data?) -> JSONWert {
        guard let daten, !daten.isEmpty else { return .null }
        return (try? JSONDecoder().decode(JSONWert.self, from: daten)) ?? .null
    }

    static func parse(_ text: String?) -> JSONWert {
        parse(text.map { Data($0.utf8) })
    }

    static func objekt(_ w: JSONWert?) -> [String: JSONWert] {
        if case let .objekt(o) = w { return o }
        return [:]
    }

    static func objektOderNil(_ w: JSONWert?) -> [String: JSONWert]? {
        if case let .objekt(o) = w { return o }
        return nil
    }

    static func text(_ w: JSONWert?) -> String { textOderNil(w) ?? "" }

    static func textOderNil(_ w: JSONWert?) -> String? {
        if case let .text(t) = w { return t }
        return nil
    }

    static func zahlOderNil(_ w: JSONWert?) -> Double? {
        if case let .zahl(d) = w, d.isFinite { return d }
        return nil
    }

    static func zahl(_ w: JSONWert?) -> Double { zahlOderNil(w) ?? 0 }

    /// Eine ganze Zahl (Cent, Anzahl); Kommazahlen werden abgeschnitten.
    static func ganz(_ w: JSONWert?) -> Int { ganzOderNil(w) ?? 0 }

    static func ganzOderNil(_ w: JSONWert?) -> Int? {
        guard let d = zahlOderNil(w), abs(d) < 9e15 else { return nil }
        return Int(d)
    }

    static func wahr(_ w: JSONWert?) -> Bool { wahrOderNil(w) == true }

    static func wahrOderNil(_ w: JSONWert?) -> Bool? {
        if case let .wahr(b) = w { return b }
        return nil
    }

    static func textListe(_ w: JSONWert?) -> [String] {
        guard case let .liste(l) = w else { return [] }
        return l.compactMap { textOderNil($0) }
    }

    static func objektListe<T>(_ w: JSONWert?, _ lesen: ([String: JSONWert]) -> T) -> [T] {
        guard case let .liste(l) = w else { return [] }
        return l.compactMap { objektOderNil($0) }.map(lesen)
    }
}
