/**
 * Das SEPA-Mandat im Konto: hinzufuegen, wechseln und was dabei zu sagen ist
 *
 * Portierung von packages/core/src/mandat.ts (TCM-123), wie Mandatregeln.kt
 * der Android-App. Geprueft gegen mandatHinweis, mandatAktion,
 * laufendeEinzuegeText und zahlerWechselText in packages/core/golden. Der
 * Verein zieht per Lastschrift ein, ueberwiesen wird nicht.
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
    /// Wie mandat_erteilen: erst ab 18.
    static let ab18 = "Ein Mandat erteilen Erwachsene. Für dich zahlt ein Elternteil."
    /// LASTSCHRIFT_NICHT_EINGERICHTET_TEXT (onboarding.ts).
    static let nichtEingerichtet = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."

    private static let wartetAufEinzug: Set<String> = ["offen", "ruecklaeufer", "zur_klaerung"]

    /**
     * mandatHinweis: nil, wenn alles in Ordnung ist, nichts auf einen Einzug
     * wartet oder es nicht bekannt ist (Ladefehler).
     *
     * - Parameter ichId: die angemeldete Person
     * - Parameter andere: die Abrechnung einer anderen Person, für die man zahlt (Zahler, TCM-129)
     * - Parameter mandat: mein_mandat der angemeldeten Person; nil, wenn nicht geladen
     * - Parameter zahler: mein_beitrag.zahler der gezeigten Person; nil, wenn unbekannt
     * - Parameter staende: die Staende der Forderungen
     */
    static func mandatHinweis(
        ichId: String, minderjaehrig: Bool, andere: Bool, mandat: MeinMandat?, zahler: BeitragsZahler?,
        staende: [String], getraenkeLaufendCents: Int
    ) -> MandatHinweis? {
        guard getraenkeLaufendCents > 0 || staende.contains(where: wartetAufEinzug.contains) else { return nil }
        let ichZahle = zahler?.personId == ichId
        if andere && !ichZahle {
            guard let zahler, !zahler.hatMandat else { return nil }
            let text = zahler.selbst ? "Kein Mandat, \(keinEinzug) Bitte wende dich an den Vorstand." : fremdesFehlt(zahler)
            return MandatHinweis(text: text, knopf: false)
        }
        let stand = mandat?.mandat?.stand
        guard let mandat, stand != "aktiv" else { return nil }
        if !andere, let zahler, !ichZahle, !mandat.brauchtMandat {
            return zahler.hatMandat ? nil : MandatHinweis(text: fremdesFehlt(zahler), knopf: false)
        }
        if minderjaehrig {
            return MandatHinweis(text: "Kein Mandat, \(keinEinzug) Das Mandat erteilt ein Elternteil.", knopf: false)
        }
        if stand == "gesperrt" {
            return MandatHinweis(text: "Dein Mandat ist gesperrt, \(keinEinzug) Bitte wende dich an den Vorstand.", knopf: false)
        }
        return MandatHinweis(text: keinMandat, knopf: true)
    }

    private static func fremdesFehlt(_ z: BeitragsZahler) -> String { "Kein Mandat von \(name(z)), \(keinEinzug)" }

    private static func name(_ z: BeitragsZahler) -> String {
        "\(z.vorname) \(z.nachname)".trimmingCharacters(in: .whitespaces)
    }

    /// mandatAktion; dieselben Regeln prueft mandat_erteilen.
    static func mandatAktion(stand: String?, vorschau: MandatVorschau?) -> MandatAktion {
        if let vorschau, !vorschau.volljaehrig { return MandatAktion(text: ab18) }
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

    /// zahlerWechselText: vor dem eigenen Mandat, wenn bisher jemand anderes zahlt.
    static func zahlerWechselText(_ zahler: BeitragsZahler?) -> String? {
        guard let zahler, !zahler.selbst else { return nil }
        return "\(name(zahler)) zahlt bisher für dich. Mit einem eigenen Mandat zahlst du ab sofort selbst, und \(zahler.vorname) bekommt eine Nachricht. "
            + "Schon angekündigte Einzüge laufen noch über das Konto von \(zahler.vorname)."
    }
}
