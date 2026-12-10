/**
 * Kuendigung und Konto loeschen (Teil 8; Apple-Regel 5.1.1(v))
 *
 * Portierung von packages/core/src/kontoloeschung.ts, wie
 * kern/Kontoloeschung.kt der Android-App. Zwei Wege im Konto; ein Elternteil
 * geht sie fuer sein Kind (Kopf x-tcm-person):
 *
 *   Kuendigung      kuendigen(p_grund) reicht sie ein, immer zum 31.12. Der
 *                   Vorstand bestaetigt; bis dahin nimmt die Person sie mit
 *                   kuendigung_zuruecknehmen() zurueck. Kein Text darf so
 *                   klingen, als sei die Kuendigung mit dem Einreichen erledigt.
 *   Konto loeschen  konto_loeschen_pruefen() nennt, was dagegen steht (fertige
 *                   Saetze), konto_loeschen(p_bestaetigung) verlangt den Nachnamen.
 */

import Foundation

enum Kuendigung {
    /// Grenze von kuendigen(p_grund).
    static let grundMax = 500

    static let titel = "Mitgliedschaft kündigen"
    static let erklaerung = [
        "Die Kündigung gilt zum Jahresende, also zum 31.12. dieses Jahres. Bis dahin bleibst du Mitglied.",
        "Der Vorstand bestätigt die Kündigung. Bis dahin kannst du sie hier zurücknehmen, danach nur noch über den Vorstand.",
    ]
    static let grundLabel = "Grund (freiwillig)"
    static let absenden = "Kündigung einreichen"
    static let bestaetigungFrage = "Möchtest du deine Mitgliedschaft wirklich zum Jahresende kündigen?"
    static let bestaetigen = "Ja, Kündigung einreichen"
    static let abbrechen = "Abbrechen"
    static let eingereicht = "Deine Kündigung ist eingereicht. Der Vorstand bestätigt sie noch; bis dahin kannst du sie zurücknehmen."
    static let zuruecknehmen = "Kündigung zurücknehmen"
    static let zuruecknehmenFrage = "Möchtest du deine Kündigung zurücknehmen? Deine Mitgliedschaft läuft dann weiter."
    static let zuruecknehmenBestaetigen = "Ja, zurücknehmen"
    static let zurueckgenommen = "Deine Kündigung ist zurückgenommen. Deine Mitgliedschaft läuft weiter."
    static let grundZuLang = "Der Grund darf höchstens 500 Zeichen lang sein."

    enum Eingabe: Equatable, Sendable {
        /// nil heisst: kein Grund.
        case ok(grund: String?)
        case fehler(String)
    }

    /// Vorpruefung fuer kuendigen(p_grund): leer heisst kein Grund, hoechstens 500 Zeichen.
    static func pruefen(_ grund: String?) -> Eingabe {
        let t = Profil.trim(grund ?? "")
        if t.utf16.count > grundMax { return .fehler(grundZuLang) }
        return .ok(grund: t.isEmpty ? nil : t)
    }

    enum StandArt: String, Sendable { case laeuft, eingereicht, bestaetigt, beendet }

    struct Stand: Equatable, Sendable {
        let stand: StandArt
        let text: String
        let zuruecknehmbar: Bool
        let kuendbar: Bool
    }

    /// "2026-12-31" -> "31.12.2026"
    private static func datum(_ iso: String) -> String {
        let teile = iso.prefix(10).split(separator: "-")
        return teile.count == 3 ? "\(teile[2]).\(teile[1]).\(teile[0])" : iso
    }

    /// Der Stand der Kuendigung fuer die Zeile im Konto, aus mein_profil().mitgliedschaft (kuendigungStand).
    static func stand(_ m: MeineMitgliedschaft?, heute: String = Zeit.berlinDay(Date())) -> Stand? {
        guard let m else { return nil }
        let ende = (m.ende ?? "").isEmpty ? nil : m.ende
        if let ende, ende.prefix(10) < heute.prefix(10) {
            return Stand(stand: .beendet, text: "Mitgliedschaft beendet am \(datum(ende))", zuruecknehmbar: false, kuendbar: false)
        }
        let gekuendigt = !(m.gekuendigtAm ?? "").isEmpty
        if gekuendigt, (m.kuendigungBestaetigtAm ?? "").isEmpty {
            return Stand(
                stand: .eingereicht,
                text: ende.map { "Kündigung zum \(datum($0)) eingereicht, der Vorstand bestätigt sie noch" }
                    ?? "Kündigung eingereicht, der Vorstand bestätigt sie noch",
                zuruecknehmbar: true, kuendbar: false
            )
        }
        if gekuendigt {
            return Stand(
                stand: .bestaetigt,
                text: ende.map { "Kündigung zum \(datum($0)) vom Vorstand bestätigt" } ?? "Kündigung vom Vorstand bestätigt",
                zuruecknehmbar: false, kuendbar: false
            )
        }
        if let ende {
            return Stand(stand: .bestaetigt, text: "Mitgliedschaft endet am \(datum(ende))", zuruecknehmbar: false, kuendbar: false)
        }
        return Stand(stand: .laeuft, text: "Nicht gekündigt", zuruecknehmbar: false, kuendbar: true)
    }
}

enum KontoLoeschen {
    static let titel = "Konto löschen"
    static let erklaerung = [
        "Damit löschst du dein Konto und deine Anmeldung für App und Web. Danach kannst du dich nicht mehr anmelden.",
        "Was der Verein aufbewahren muss, etwa Beiträge und Lastschriften, bleibt so lange erhalten wie vorgeschrieben.",
        "Solange deine Mitgliedschaft läuft, lässt sich das Konto nicht löschen. Kündige sie zuerst; löschen kannst du es, wenn sie zum Jahresende geendet hat.",
    ]
    static let bestaetigungLabel = "Zur Bestätigung deinen Nachnamen eingeben"
    static let absenden = "Konto löschen"
    static let bestaetigungFrage = "Möchtest du dein Konto wirklich löschen? Das lässt sich nicht rückgängig machen."
    static let bestaetigen = "Ja, Konto löschen"
    static let abbrechen = "Abbrechen"
    static let geloescht = "Dein Konto ist gelöscht."
    static let bestaetigungFalsch = "Zur Bestätigung bitte den Nachnamen eingeben."

    /// Vorpruefung wie die Datenbank: der Nachname, ohne Gross-/Kleinschreibung und Leerraum aussen. nil heisst ok.
    static func pruefen(_ eingabe: String?, nachname: String) -> String? {
        Profil.trim(eingabe ?? "").lowercased() == nachname.lowercased() ? nil : bestaetigungFalsch
    }
}
