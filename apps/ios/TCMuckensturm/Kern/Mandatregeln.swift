/**
 * Das SEPA-Mandat im Konto: hinzufuegen, wechseln und was dabei zu sagen ist
 *
 * Portierung von packages/core/src/mandat.ts (TCM-123), wie Mandatregeln.kt
 * der Android-App. Geprueft gegen mandatHinweis, mandatAktion und
 * laufendeEinzuegeText in packages/core/golden. Der Verein zieht per
 * Lastschrift ein, ueberwiesen wird nicht. Jede Person zahlt selbst, auch ein
 * Kind (TCM-129).
 */

import Foundation

/// Der Hinweis auf der Karte "Offen"; mit ihm ist die ganze Karte rot.
struct MandatHinweis: Equatable, Sendable {
    let text: String
    /// Der Knopf "Mandat hinzufügen": nur, wenn die angemeldete Person es selbst kann.
    let knopf: Bool
}

/// Was unter "Bankverbindung & Mandat" geht: die Aufschrift des Knopfs oder der Satz, warum nicht.
struct MandatAktion: Equatable, Sendable {
    var knopf: String?
    var text: String?
}

enum Mandatregeln {
    private static let keinEinzug = "Lastschrifteinzug nicht möglich."

    static let hinzufuegen = "Mandat hinzufügen"
    static let wechseln = "Mandat wechseln"
    static let keinMandat = "Kein Mandat, \(keinEinzug) Bitte Mandat hinzufügen."
    /// Derselbe Fall, wenn das Formular nicht geht (mandat_vorschau): ohne Aufforderung, weil es keinen Knopf gibt.
    static let keinMandatOhneFormular = "Kein Mandat, \(keinEinzug)"
    /// Wie mandat_erteilen: ein gesperrtes Mandat ersetzt nur die Verwaltung.
    static let gesperrt = "Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand."
    /**
     * MANDAT_INHABER_HINWEIS (mandat.ts): unter dem Feld Kontoinhaber. Das
     * Feld ist fuer jede Person Pflicht und leer, ohne Vorschlag
     * (Entscheidung Lucas, 19.12.2026).
     */
    static let inhaberHinweis =
        "So, wie er bei der Bank steht. Das Konto kann auch jemand anderem gehören, zum Beispiel einem Elternteil."
    /// LASTSCHRIFT_NICHT_EINGERICHTET_TEXT (onboarding.ts).
    static let nichtEingerichtet = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."

    private static let wartetAufEinzug: Set<String> = ["offen", "ruecklaeufer", "zur_klaerung"]

    /**
     * mandatHinweis: nil, wenn alles in Ordnung ist, nichts auf einen Einzug
     * wartet oder es nicht bekannt ist (Ladefehler).
     *
     * - Parameter mandat: mein_mandat der angemeldeten Person; nil, wenn nicht geladen
     * - Parameter staende: die Staende der Forderungen
     */
    static func mandatHinweis(mandat: MeinMandat?, staende: [String], getraenkeLaufendCents: Int) -> MandatHinweis? {
        guard getraenkeLaufendCents > 0 || staende.contains(where: wartetAufEinzug.contains) else { return nil }
        let stand = mandat?.mandat?.stand
        guard mandat != nil, stand != "aktiv" else { return nil }
        if stand == "gesperrt" {
            return MandatHinweis(text: "Dein Mandat ist gesperrt, \(keinEinzug) Bitte wende dich an den Vorstand.", knopf: false)
        }
        return MandatHinweis(text: keinMandat, knopf: true)
    }

    /// mandatAktion; dieselben Regeln prueft mandat_erteilen.
    static func mandatAktion(stand: String?, vorschau: MandatVorschau?) -> MandatAktion {
        if stand == "gesperrt" { return MandatAktion(text: gesperrt) }
        let text = vorschau?.mandatstext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard vorschau?.moeglich == true, !text.isEmpty else { return MandatAktion(text: nichtEingerichtet) }
        return MandatAktion(knopf: stand == "aktiv" ? wechseln : hinzufuegen)
    }

    /**
     * laufendeEinzuegeText: was noch ueber das bisherige Mandat laeuft. Mit
     * `vorWechsel` (im Formular) alles Laufende, danach nur, was nicht ueber
     * das heutige Mandat geht. nil, wenn nichts laeuft.
     */
    static func laufendeEinzuegeText(_ m: MeinMandat, vorWechsel: Bool) -> String? {
        let alte = m.laufendeLastschriften.filter { vorWechsel || $0.mandatId != m.mandat?.id }
        guard !alte.isEmpty else { return nil }
        return "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: \(alte.map(einzugText).joined(separator: ", "))."
    }

    private static func einzugText(_ l: LaufendeLastschrift) -> String {
        let tag = l.einzugstag.split(separator: "-").reversed().joined(separator: ".")
        let iban = l.ibanEnde.flatMap { $0.isEmpty ? nil : " (IBAN •••• \($0))" } ?? ""
        return "\(Geld.formatCents(l.betragCent)) am \(tag)\(iban)"
    }
}
