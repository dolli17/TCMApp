/**
 * Datenbankfehler in verstaendliche Saetze uebersetzen
 *
 * Portierung aus packages/core/src/errors.ts (translateDbError, Regeln in
 * docs/native/app-api.md, Abschnitt "Fehler"). Was hier herauskommt, zeigt
 * die App unveraendert an.
 */

import Foundation

/// Was ein Fehler von PostgREST mitbringt (PostgresLikeError).
struct PostgresFehler: Equatable, Sendable, Decodable {
    var code: String?
    var message: String?
    var details: String?
    var hint: String?
}

enum DbFehler {
    /// Die Reihenfolge zaehlt: der erste Treffer gewinnt, wie bei Object.entries in errors.ts.
    static let constraintTexte: [(String, String)] = [
        // Personen und Mitgliedschaft
        ("personen_email_key", "Diese E-Mail-Adresse ist schon vergeben."),
        ("personen_nuliga_id_key", "Diese nuLiga-ID ist schon vergeben."),
        ("mitgliedschaften_ohne_ueberschneidung", "Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person."),
        ("vertretungen_eine_je_person", "Diese Person wird bereits von jemand anderem vertreten."),
        // Beitraege und Geld
        ("beitragszuordnungen_ohne_ueberschneidung",
         "Für diesen Zeitraum hat die Mitgliedschaft schon eine Beitragsart. Bitte lade die Seite neu."),
        ("forderungen_eine_je_zuordnung_und_zeitraum", "Für diesen Zeitraum gibt es bereits eine Forderung."),
        ("mandate_eines_je_person", "Für diese Person gibt es schon ein Mandat. Bitte lade die Seite neu."),
        ("lastschrift_posten_forderung_gilt", "Diese Forderung ist bereits in einem Einzug enthalten."),
        ("rueckgaben_eine_je_lastschrift", "Für diese Lastschrift ist schon eine Rückgabe erfasst."),
        // Plaetze
        ("belegungen_keine_ueberschneidung", "Dieser Platz ist zu der Zeit bereits belegt."),
        ("mitspieler_person_einmal", "Diese Person spielt bei der Buchung schon mit."),
        // Veranstaltungen
        ("anmeldungen_eine_je_person", "Dieses Mitglied ist schon angemeldet."),
    ]

    static let codeTexte: [String: String] = [
        "23P01": "Dieser Platz ist zu der Zeit bereits belegt.",
        "23505": "Dieser Eintrag existiert bereits.",
        "23503": "Ein verknüpfter Datensatz fehlt oder wird noch verwendet.",
        "23514": "Die Eingabe verletzt eine Regel.",
        "42501": "Dafür fehlt dir die Berechtigung.",
        "22023": "Die Eingabe ist ungültig.",
        "P0002": "Der gesuchte Datensatz wurde nicht gefunden.",
    ]

    /// Kein Netz oder der Server antwortet nicht - je nach Laufzeit anders formuliert.
    static let verbindung =
        "fetch failed|failed to fetch|networkerror|network request failed|load failed|econnrefused|econnreset|enotfound|etimedout|socket hang up"

    static let verbindungsfehlerText =
        "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut."

    /// Was uebrig bleibt, wenn keine Regel greift: kein englischer Rohtext.
    static let allgemeinerFehlerText = "Das hat nicht geklappt. Bitte versuche es erneut."

    static func isNetworkError(_ fehler: PostgresFehler?) -> Bool {
        guard let fehler else { return false }
        let text = "\(fehler.message ?? "") \(fehler.details ?? "")"
        return text.range(of: verbindung, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Satz der Datenbank, wenn der Platz zu der Zeit schon belegt ist.
    static let platzBelegtText = "Dieser Platz ist zu der Zeit bereits belegt."

    /// Satz der Datenbank, wenn der Kopf x-tcm-person eine Person nennt, fuer die nicht gehandelt werden darf.
    static let handelnAbgelehntText = "Für diese Person darfst du nicht handeln."

    /// War es ein Konflikt mit einer bestehenden Buchung? Dann laedt der Plan neu.
    static func isSlotConflict(_ fehler: PostgresFehler?) -> Bool {
        guard let fehler else { return false }
        return fehler.code == "23P01" || (fehler.message?.contains(platzBelegtText) ?? false)
    }

    /**
     * Hat die Datenbank das Handeln fuer die gewaehlte Person abgelehnt? Dann
     * setzt die App den Umschalter auf die eigene Person zurueck. Genau der
     * Satz: im Antrag steht derselbe mit einem Namen davor.
     */
    static func istHandelnAbgelehnt(_ fehler: PostgresFehler?) -> Bool {
        guard let fehler, fehler.code == "42501" else { return false }
        return fehler.message?.trimmingCharacters(in: .whitespacesAndNewlines) == handelnAbgelehntText
    }

    static func translateDbError(_ fehler: PostgresFehler?) -> String {
        guard let fehler else { return "Unbekannter Fehler." }
        if isNetworkError(fehler) { return verbindungsfehlerText }

        let heuhaufen = "\(fehler.message ?? "") \(fehler.details ?? "")"
        for (constraint, text) in constraintTexte where heuhaufen.contains(constraint) {
            return text
        }

        // Meldungen aus den RPCs sind fuer Menschen geschrieben und enden auf einen Punkt.
        let message = fehler.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let letztes = message.last, ".!?".contains(letztes), !message.contains("violates") {
            return message
        }

        if let code = fehler.code, let text = codeTexte[code] { return text }

        return message.isEmpty ? "Unbekannter Fehler." : allgemeinerFehlerText
    }
}
