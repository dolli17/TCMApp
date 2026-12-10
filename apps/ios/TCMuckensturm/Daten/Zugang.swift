/**
 * Kein Zugang (B22)
 *
 * Entspricht packages/core/src/zugang.ts (Texte wortgleich), wie
 * kern/Zugang.kt der Android-App. public.ich() sagt, ob das Konto Zugang hat;
 * ohne Zugang liefert es einen Grund, und die App zeigt statt leerer Seiten
 * einen Hinweis. Wer keine laufende Mitgliedschaft hat, behaelt den Zugang
 * und ist nur kein Mitglied (ich().mitglied = false). Gepruefte Faelle:
 * packages/core/golden/zugangsGrund.json.
 */

import Foundation

enum ZugangsGrund: String, CaseIterable, Sendable {
    case keinePerson = "keine_person"
    case geloescht, gesperrt, pausiert, unbekannt

    /// zugangsGrund: was die Datenbank sonst liefert, wird zu "unbekannt" - der Satz bleibt dann allgemein.
    init(wert: String?) {
        self = wert.flatMap(Self.init(rawValue:)) ?? .unbekannt
    }
}

enum KeinZugang {
    static let titel = "Kein Zugang mehr"

    /// Was man tun kann - fuer alle Gruende ausser "pausiert" derselbe Weg.
    static let kontakt =
        "Wenn das nicht stimmt oder du wieder einsteigen möchtest, melde dich beim Vorstand."

    /// Ein Satz, warum (keinZugangText).
    static func text(_ grund: ZugangsGrund) -> String {
        switch grund {
        case .keinePerson: "Zu diesem Konto gehört keine Person im Verein."
        case .geloescht: "Dieses Konto wurde gelöscht."
        case .gesperrt: "Der Verein hat deinen Zugang gesperrt."
        case .pausiert: "Dein Zugang ist im Moment pausiert. Bitte sprich mit deinen Eltern."
        case .unbekannt: "Mit diesem Konto ist im Moment keine Anmeldung möglich."
        }
    }

    /// Der Kontakt-Satz unter dem Grund; bei "pausiert" entscheiden die Eltern, dann keiner.
    static func kontakt(_ grund: ZugangsGrund) -> String? {
        grund == .pausiert ? nil : kontakt
    }
}
