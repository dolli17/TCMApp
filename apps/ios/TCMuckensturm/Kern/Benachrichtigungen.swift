/**
 * Benachrichtigungen und Push
 *
 * Portierung aus packages/core/src/benachrichtigungen.ts (notificationSymbol,
 * notificationZiel, benachrichtigungTitel) und pushvorlage.ts (pushMeldung),
 * wie kern/Benachrichtigungen.kt der Android-App. Welche Art zu welcher
 * Gruppe gehoert, liefert die Datenbank je Eintrag (art, gruppe); keine Art
 * wird an einem Praefix erkannt. Gepruefte Faelle: packages/core/golden/
 * notificationSymbol.json, notificationZiel.json, benachrichtigungTitel.json,
 * pushMeldung.json (VersandGoldenTests).
 */

import Foundation

enum NotificationSymbol: String, Sendable {
    case platz, storno, geld, person, glocke
}

/// Wohin eine Nachricht fuehrt. Nativ zaehlt die Kennung, die Pfade bleiben fuer Links.
struct NotificationZiel: Equatable, Sendable {
    let veranstaltungId: String
    var web: String { "/verein/veranstaltungen/\(veranstaltungId)" }
    var app: String { "/verein/veranstaltung/\(veranstaltungId)" }
}

/// Ein Eintrag, wie pushes_abholen ihn liefert (PushPosten).
struct PushPosten: Equatable, Sendable, Decodable {
    let art: String
    let gruppe: String
    let titel: String
    let text: String
    var betrifftName: String?
    var betrifftVorname: String?
    var veranstaltungId: String?
    var belegungId: String?

    enum CodingKeys: String, CodingKey {
        case art, gruppe, titel, text
        case betrifftName = "betrifft_name"
        case betrifftVorname = "betrifft_vorname"
        case veranstaltungId = "veranstaltung_id"
        case belegungId = "belegung_id"
    }
}

struct PushMeldung: Equatable, Sendable, Decodable {
    let titel: String
    let text: String
    let ziel: String
}

enum Benachrichtigungen {
    /// Symbol je Gruppe des Katalogs (BENACHRICHTIGUNGS_GRUPPEN).
    private static let gruppenSymbol: [String: NotificationSymbol] = [
        "buchung": .platz,
        "veranstaltung": .glocke,
        "geld": .geld,
        "mitgliedschaft": .person,
        "verwaltung": .glocke,
    ]

    /// Die Arten, die etwas absagen. Sie bekommen storno statt des Symbols ihrer Gruppe.
    static let stornoArten = ["buchung_storniert", "buchung_verdraengt", "buchung_ausgetragen", "veranstaltung_abgesagt"]

    /// storno fuer die Absagen, sonst das der Gruppe, fuer eine unbekannte Gruppe glocke.
    static func notificationSymbol(art: String, gruppe: String?) -> NotificationSymbol {
        if stornoArten.contains(art) { return .storno }
        return gruppe.flatMap { gruppenSymbol[$0] } ?? .glocke
    }

    /// Zur Veranstaltung, wenn die Nachricht eine nennt, sonst nirgends.
    static func notificationZiel(veranstaltungId: String?) -> NotificationZiel? {
        guard let veranstaltungId, !veranstaltungId.isEmpty else { return nil }
        return NotificationZiel(veranstaltungId: veranstaltungId)
    }

    /**
     * Der Titel mit dem Namen der betroffenen Person davor, wenn die Nachricht
     * eine andere Person betrifft (etwa an die Verwaltung oder an den Zahler):
     * der Vorname, sonst der volle Name ("Kai: Gastgebühr prüfen").
     */
    static func benachrichtigungTitel(_ titel: String, betrifftName: String?, betrifftVorname: String?) -> String {
        guard let name = Platzplan.nichtLeer(betrifftVorname) ?? Platzplan.nichtLeer(betrifftName) else { return titel }
        return "\(name): \(titel)"
    }

    private static let sammeltitel: [String: @Sendable (Int) -> String] = [
        "buchung": { "\($0) Änderungen an deinen Buchungen" },
        "veranstaltung": { "\($0) Neuigkeiten zu Veranstaltungen" },
        "geld": { "\($0) Neuigkeiten zu deinem Konto" },
        "mitgliedschaft": { "\($0) Neuigkeiten zu deiner Mitgliedschaft" },
        "verwaltung": { "\($0) Aufgaben in der Verwaltung" },
    ]

    /// Der eine Wert, wenn alle gleich und nicht leer sind, sonst nil.
    private static func gemeinsam(_ werte: [String?]) -> String? {
        let menge = Set(werte.map { $0 ?? "" })
        guard !werte.isEmpty, menge.count == 1, let w = menge.first, !w.isEmpty else { return nil }
        return w
    }

    static func pushZiel(_ items: [PushPosten]) -> String {
        gemeinsam(items.map(\.veranstaltungId)).map { "/verein/veranstaltung/\($0)" } ?? "/nachrichten"
    }

    private static func pushTitel(_ p: PushPosten) -> String {
        benachrichtigungTitel(p.titel, betrifftName: p.betrifftName, betrifftVorname: p.betrifftVorname)
    }

    /// Titel, Text und Ziel einer Push-Nachricht; mehrere Eintraege werden zu einer Sammelnachricht.
    static func pushMeldung(_ items: [PushPosten]) -> PushMeldung {
        let ziel = pushZiel(items)
        if items.count == 1 {
            return PushMeldung(titel: pushTitel(items[0]), text: items[0].text, ziel: ziel)
        }
        let sammel = gemeinsam(items.map(\.gruppe)).flatMap { sammeltitel[$0] }
        return PushMeldung(
            titel: sammel?(items.count) ?? "\(items.count) Neuigkeiten vom TC Muckensturm",
            text: items.map(pushTitel).joined(separator: " · "),
            ziel: ziel
        )
    }
}
