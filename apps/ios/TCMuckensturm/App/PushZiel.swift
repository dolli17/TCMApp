/**
 * Wohin ein Tippen auf eine Push-Nachricht fuehrt
 *
 * Die Edge Function notification-pushes legt neben `aps` die Texte aus
 * pushDaten (packages/core/src/pushvorlage.ts) ab: immer `ziel` (Pfad),
 * dazu `art`, `gruppe`, `veranstaltung_id` und `belegung_id`, wenn alle
 * Posten denselben Wert haben. Nativ wird daraus ein Tab oder Bildschirm,
 * wie push/PushZiel.kt der Android-App.
 *
 * Als reine Funktion, damit sie ohne Geraet testbar ist. Nur Pfade der App
 * selbst zaehlen (sichererWeiterPfad), keine fremden Adressen.
 */

import Foundation

enum PushZiel: Equatable, Sendable {
    /// Neuigkeiten (/nachrichten)
    case nachrichten
    /// Eine Veranstaltung (/verein/veranstaltung/<id>): ihr Detail im Tab Verein
    case veranstaltung(id: String)
    /// Plaetze: /plaetze die Belegung, /plaetze/spiele, /meine, /offen die Spiele (auch /plan/… aus dem Web)
    case plaetze(PlaetzeZiel)
    /// Ein anderer Pfad der App, der zu einem Tab gehoert
    case tab(HauptTab)

    /**
     * - Parameter daten: `userInfo` der Nachricht ohne `aps`, nur die Texte.
     * - Returns: nil, wenn die Nachricht kein Ziel nennt - dann oeffnet sich
     *   die App einfach.
     */
    static func aus(_ daten: [String: String]) -> PushZiel? {
        if let pfad = daten["ziel"], let ziel = ausPfad(pfad) { return ziel }
        if let id = daten["veranstaltung_id"], istKennung(id) { return .veranstaltung(id: id) }
        guard !(daten["art"] ?? "").isEmpty || !(daten["gruppe"] ?? "").isEmpty else { return nil }
        // Ohne Pfad: wie pushZiel - eine Veranstaltung ohne Kennung und alles andere stehen in den Nachrichten.
        return .nachrichten
    }

    /// Der Pfad aus `ziel`, wie expo-router ihn oeffnen wuerde.
    static func ausPfad(_ pfad: String) -> PushZiel? {
        guard istSichererPfad(pfad) else { return nil }
        let ohneAnker = pfad.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let teileMitAbfrage = ohneAnker.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let teile = teileMitAbfrage[0].split(separator: "/").map(String.init)
        let abfrage = teileMitAbfrage.count > 1 ? teileMitAbfrage[1].split(separator: "&").map(String.init) : []
        switch teile.first {
        case nil, "home":
            return .tab(.home)
        case "nachrichten":
            return .nachrichten
        case "plaetze", "plan":
            // Die alten Adressen /plaetze/meine und /plaetze/offen fuehren wie in der Expo-App auf die Spiele.
            switch teile.count > 1 ? teile[1] : nil {
            case nil: return .plaetze(.belegung)
            case "spiele", "meine": return .plaetze(.spiele(offeneZuerst: abfrage.contains("zeige=offen")))
            case "offen": return .plaetze(.spiele(offeneZuerst: true))
            default: return .tab(.plaetze)
            }
        case "konto":
            return .tab(.konto)
        case "verein":
            if teile.count == 3, teile[1] == "veranstaltung", istKennung(teile[2]) {
                return .veranstaltung(id: teile[2])
            }
            return .tab(.verein)
        default:
            return nil
        }
    }

    /**
     * Wie sichererWeiterPfad in packages/core/src/weiterleitung.ts: ein
     * fuehrender Schraegstrich, kein zweiter, kein Backslash, keine Steuerzeichen.
     */
    static func istSichererPfad(_ wert: String) -> Bool {
        guard wert.hasPrefix("/"), !wert.hasPrefix("//"), !wert.contains("\\") else { return false }
        return !wert.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f }
    }

    /// sichererWeiterPfad selbst (Golden File): der Pfad, wenn er sicher ist, sonst der Rueckfall.
    static func sichererWeiterPfad(_ wert: String?, fallback: String = "/") -> String {
        guard let wert, istSichererPfad(wert) else { return fallback }
        return wert
    }

    /// Kennungen sind UUIDs; mehr als Buchstaben, Ziffern und Bindestrich laesst die App nicht durch.
    static func istKennung(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-"
        }
    }

    /// Aus `userInfo` die Texte neben `aps` (simctl push und APNs liefern sie auf oberster Ebene).
    static func texte(_ userInfo: [AnyHashable: Any]) -> [String: String] {
        var ergebnis: [String: String] = [:]
        for (schluessel, wert) in userInfo {
            guard let s = schluessel as? String, s != "aps", let w = wert as? String else { continue }
            ergebnis[s] = w
        }
        return ergebnis
    }
}
