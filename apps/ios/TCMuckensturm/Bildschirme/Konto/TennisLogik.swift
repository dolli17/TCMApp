/**
 * Konto, Bereich "Tennis", als reine Funktionen
 *
 * LK und nuLiga-ID pflegt die Person nach dem Onboarding hier weiter.
 * Gelesen wird beides aus mein_profil(), geschrieben ueber person_aendern
 * (Daten/Kontodaten.swift). Geprueft und normalisiert wird im Kern
 * (Profil.tennisEingabePruefen, LkEingabe). Geprueft in TennisLogikTests.
 *
 * Mannschaften gibt es im neuen Datenmodell nicht mehr.
 */

import Foundation

enum TennisLogik {
    static let titel = "Tennis"
    static let lkWarum = Profil.lkWichtigText
    static let lkBeispiel = "z. B. 18,5"
    static let nuligaLabel = "nuLiga-ID"
    static let keineAngaben = "Noch keine Angaben"
    static let gespeichert = "Gespeichert."

    /// Feldnamen fuer Ergebnis.feld, damit das Blatt den Fehler am Feld zeigt.
    static let feldLk = "lk"
    static let feldNuliga = "nuliga_id"

    /**
     * Kurz der Stand fuer die Zeile im Konto, etwa "LK14,5 · nuLiga 12345678".
     * Eine LK, die der Vorstand anders geschrieben hat, erscheint
     * normalisiert, wenn sie lesbar ist, sonst wie gespeichert.
     */
    static func uebersicht(_ p: MeinProfil?) -> String {
        guard let p else { return keineAngaben }
        let lk = Profil.trim(p.lk ?? "")
        return Profil.tennisKurzfassung(lk: lk.isEmpty ? nil : (LkEingabe.normalisiert(lk) ?? lk), nuligaId: p.nuligaId)
    }

    typealias Angaben = (lk: String, nuliga: String)

    /// Der Entwurf beim Oeffnen des Blatts: der gespeicherte Stand, leer ohne Angaben.
    static func entwurf(_ p: MeinProfil?) -> Angaben {
        (p?.lk ?? "", p?.nuligaId ?? "")
    }
}
