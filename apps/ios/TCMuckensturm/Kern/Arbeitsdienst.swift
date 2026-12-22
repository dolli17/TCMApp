/**
 * Arbeitsdienst im Konto
 *
 * Portierung aus packages/core/src/arbeitsdienst.ts, wie kern/Arbeitsdienst.kt
 * der Android-App. Die Datenbank rechnet Soll, Ist und Betrag:
 * mein_arbeitsdienst(p_jahr) liefert eine Zeile je Jahr. Der Kern beschriftet
 * nur. Gepruefte Faelle: packages/core/golden/arbeitsdienstText.json.
 */

import Foundation

/// Was arbeitsdienstText aus einer Zeile von mein_arbeitsdienst braucht.
struct ArbeitsdienstStand: Equatable, Sendable {
    let jahr: Int
    let soll: Double
    let ist: Double
    let fehlend: Double
    let betragCent: Int
    let abgerechnet: Bool
}

enum ArbeitsdienstFall: String, Sendable, Decodable {
    case keinSoll = "kein_soll"
    case erfuellt, fehlt, abgerechnet
}

struct ArbeitsdienstText: Equatable, Sendable {
    let fall: ArbeitsdienstFall
    let kurz: String
    let satz: String
}

enum Arbeitsstunden {
    /// "1 Stunde", "2 Stunden", "1,5 Stunden".
    static func stundenAnzahl(_ h: Double) -> String {
        h == 1 ? "1 Stunde" : "\(Veranstaltungen.stundenText(h)) Stunden"
    }

    /// Kurzzeile und Satz fuer den Arbeitsdienst eines Jahres.
    static func arbeitsdienstText(_ z: ArbeitsdienstStand) -> ArbeitsdienstText {
        let stand = "\(Veranstaltungen.stundenText(z.ist)) von \(stundenAnzahl(z.soll))"
        if z.abgerechnet {
            if z.fehlend > 0 && z.betragCent == 0 {
                return ArbeitsdienstText(fall: .abgerechnet, kurz: "\(stand) · abgerechnet",
                    satz: "Der Arbeitsdienst für \(z.jahr) ist abgerechnet. Es wurde kein Ersatzbetrag berechnet.")
            }
            return ArbeitsdienstText(
                fall: .abgerechnet,
                kurz: "\(stand) · abgerechnet",
                satz: z.betragCent > 0
                    ? "Der Arbeitsdienst für \(z.jahr) ist abgerechnet: \(stundenAnzahl(z.fehlend)) "
                        + "\(z.fehlend == 1 ? "fehlte" : "fehlten"), dafür wurden \(Geld.formatCents(z.betragCent)) berechnet."
                    : "Der Arbeitsdienst für \(z.jahr) ist abgerechnet, es fehlte keine Stunde."
            )
        }
        if z.soll <= 0 {
            return ArbeitsdienstText(
                fall: .keinSoll,
                kurz: "Kein Arbeitsdienst",
                satz: z.ist > 0
                    ? "Für \(z.jahr) ist für dich kein Arbeitsdienst vorgesehen. Eingetragen sind trotzdem \(stundenAnzahl(z.ist)), danke!"
                    : "Für \(z.jahr) ist für dich kein Arbeitsdienst vorgesehen."
            )
        }
        if z.fehlend <= 0 {
            return ArbeitsdienstText(fall: .erfuellt, kurz: "\(stand) · erfüllt", satz: "Du hast deinen Arbeitsdienst für \(z.jahr) erfüllt.")
        }
        if z.betragCent == 0 {
            let satz = z.fehlend == 1 ? "Für \(z.jahr) fehlt noch 1 Stunde." : "Für \(z.jahr) fehlen noch \(stundenAnzahl(z.fehlend))."
            return ArbeitsdienstText(fall: .fehlt, kurz: stand, satz: satz)
        }
        let betrag = Geld.formatCents(z.betragCent)
        return ArbeitsdienstText(
            fall: .fehlt,
            kurz: stand,
            satz: z.fehlend == 1
                ? "Für \(z.jahr) fehlt noch 1 Stunde. Bleibt sie offen, berechnet der Verein dafür \(betrag)."
                : "Für \(z.jahr) fehlen noch \(stundenAnzahl(z.fehlend)). Bleiben sie offen, berechnet der Verein dafür \(betrag)."
        )
    }
}
