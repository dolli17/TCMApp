/*
 * Arbeitsdienst im Konto (Teil 7)
 *
 * Portierung aus packages/core/src/arbeitsdienst.ts, wie Kern/Arbeitsdienst.swift
 * der iOS-App. Die Datenbank rechnet Soll, Ist und Betrag:
 * mein_arbeitsdienst(p_jahr) liefert eine Zeile je Jahr. Der Kern beschriftet
 * nur. Gepruefte Faelle: packages/core/golden/arbeitsdienstText.json.
 */

package de.tcmuckensturm.kern

/** Was arbeitsdienstText aus einer Zeile von mein_arbeitsdienst braucht. */
data class ArbeitsdienstStand(
    val jahr: Int,
    val soll: Double,
    val ist: Double,
    val fehlend: Double,
    val betragCent: Int,
    val abgerechnet: Boolean,
)

enum class ArbeitsdienstFall(val wert: String) {
    KEIN_SOLL("kein_soll"),
    ERFUELLT("erfuellt"),
    FEHLT("fehlt"),
    ABGERECHNET("abgerechnet"),
}

data class ArbeitsdienstText(val fall: ArbeitsdienstFall, val kurz: String, val satz: String)

object Arbeitsdienst {
    /** "1 Stunde", "2 Stunden", "1,5 Stunden". */
    fun stundenAnzahl(h: Double): String = if (h == 1.0) "1 Stunde" else "${Veranstaltungen.stundenText(h)} Stunden"

    /** Kurzzeile und Satz fuer den Arbeitsdienst eines Jahres. */
    fun arbeitsdienstText(z: ArbeitsdienstStand): ArbeitsdienstText {
        val stand = "${Veranstaltungen.stundenText(z.ist)} von ${stundenAnzahl(z.soll)}"
        if (z.abgerechnet) {
            if (z.fehlend > 0 && z.betragCent == 0) {
                return ArbeitsdienstText(
                    ArbeitsdienstFall.ABGERECHNET, "$stand · abgerechnet",
                    "Der Arbeitsdienst für ${z.jahr} ist abgerechnet. Es wurde kein Ersatzbetrag berechnet.",
                )
            }
            return ArbeitsdienstText(
                ArbeitsdienstFall.ABGERECHNET,
                "$stand · abgerechnet",
                if (z.betragCent > 0) {
                    "Der Arbeitsdienst für ${z.jahr} ist abgerechnet: ${stundenAnzahl(z.fehlend)} " +
                        "${if (z.fehlend == 1.0) "fehlte" else "fehlten"}, dafür wurden ${Geld.formatCents(z.betragCent)} berechnet."
                } else {
                    "Der Arbeitsdienst für ${z.jahr} ist abgerechnet, es fehlte keine Stunde."
                },
            )
        }
        if (z.soll <= 0) {
            return ArbeitsdienstText(
                ArbeitsdienstFall.KEIN_SOLL,
                "Kein Arbeitsdienst",
                if (z.ist > 0) {
                    "Für ${z.jahr} ist für dich kein Arbeitsdienst vorgesehen. " +
                        "Eingetragen sind trotzdem ${stundenAnzahl(z.ist)}, danke!"
                } else {
                    "Für ${z.jahr} ist für dich kein Arbeitsdienst vorgesehen."
                },
            )
        }
        if (z.fehlend <= 0) {
            return ArbeitsdienstText(
                ArbeitsdienstFall.ERFUELLT,
                "$stand · erfüllt",
                "Du hast deinen Arbeitsdienst für ${z.jahr} erfüllt.",
            )
        }
        if (z.betragCent == 0) {
            val satz = if (z.fehlend == 1.0) "Für ${z.jahr} fehlt noch 1 Stunde." else "Für ${z.jahr} fehlen noch ${stundenAnzahl(z.fehlend)}."
            return ArbeitsdienstText(ArbeitsdienstFall.FEHLT, stand, satz)
        }
        val betrag = Geld.formatCents(z.betragCent)
        return ArbeitsdienstText(
            ArbeitsdienstFall.FEHLT,
            stand,
            if (z.fehlend == 1.0) {
                "Für ${z.jahr} fehlt noch 1 Stunde. Bleibt sie offen, berechnet der Verein dafür $betrag."
            } else {
                "Für ${z.jahr} fehlen noch ${stundenAnzahl(z.fehlend)}. Bleiben sie offen, berechnet der Verein dafür $betrag."
            },
        )
    }
}
