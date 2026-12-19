/**
 * Wer bin ich?
 *
 * Portierung aus packages/core/src/ich.ts, wie kern/Ich.kt der Android-App.
 * public.ich() liefert Zugang und Grund, Rollen, volle Rechte, ob die Person
 * Mitglied ist und offene Schritte (Onboarding, Mandat). Ein Konto ist genau
 * eine Person: Jeder Aufruf handelt fuer die angemeldete Person (TCM-128).
 */

import Foundation

struct IchKurz: Equatable, Sendable {
    let id: String
    let vorname: String
    let nachname: String
}

/// Antwort von public.ich().
struct Ich: Equatable, Sendable {
    var zugang = false
    var grund: String?
    var theke = false
    var person: IchKurz?
    var rollen: [String] = []
    var volleRechte = false
    var mitglied = false
    var onboardingOffen = false
    var brauchtMandat = false
    var hatMandat = false

    /// Platzrechte: Platzwart oder volle Rechte (hatPlatzRechte in rollen.ts).
    var platzRechte: Bool { IchLogik.hatPlatzRechte(rollen) || volleRechte }
}

enum IchLogik {
    /// Liest die Antwort von ich(). Wirft nie; Fehlendes bekommt die Vorgabe.
    static func ichLesen(_ json: JSONWert?) -> Ich {
        let o = Leser.objekt(json)
        let p = Leser.objektOderNil(o["person"])
        return Ich(
            zugang: Leser.wahr(o["zugang"]),
            grund: Leser.textOderNil(o["grund"]),
            theke: Leser.wahr(o["theke"]),
            person: p.map { IchKurz(id: Leser.text($0["id"]), vorname: Leser.text($0["vorname"]), nachname: Leser.text($0["nachname"])) },
            rollen: Leser.textListe(o["rollen"]),
            volleRechte: Leser.wahr(o["volle_rechte"]),
            mitglied: Leser.wahr(o["mitglied"]),
            onboardingOffen: Leser.wahr(o["onboarding_offen"]),
            brauchtMandat: Leser.wahr(o["braucht_mandat"]),
            hatMandat: Leser.wahr(o["hat_mandat"])
        )
    }

    private static let vollRollen: Set<String> = ["vorstand", "app_admin"]
    private static let platzRollen: Set<String> = ["vorstand", "app_admin", "platzwart"]

    /// Vorstand, App Admin oder Platzwart (rollen.ts, hatPlatzRechte).
    static func hatPlatzRechte(_ rollen: [String]) -> Bool { rollen.contains { platzRollen.contains($0) } }

    /// Vorstand oder App Admin (rollen.ts, hatVolleRechte); fuer die eigene Person gilt volleRechte.
    static func hatVolleRechte(_ rollen: [String]) -> Bool { rollen.contains { vollRollen.contains($0) } }
}
