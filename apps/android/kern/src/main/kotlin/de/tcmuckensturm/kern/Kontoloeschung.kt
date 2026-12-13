/*
 * Kuendigung und Konto loeschen (Teil 8; Apple-Regel 5.1.1(v))
 *
 * Portierung von packages/core/src/kontoloeschung.ts, wie
 * Kern/Kontoloeschung.swift der iOS-App. Zwei Wege im Konto; ein Elternteil
 * geht sie fuer sein Kind (Kopf x-tcm-person):
 *
 *   Kuendigung      kuendigen(p_grund) reicht sie ein, immer zum 31.12. Der
 *                   Vorstand bestaetigt; bis dahin nimmt die Person sie mit
 *                   kuendigung_zuruecknehmen() zurueck. Kein Text darf so
 *                   klingen, als sei die Kuendigung mit dem Einreichen erledigt.
 *   Konto loeschen  konto_loeschen_pruefen() nennt, was dagegen steht (fertige
 *                   Saetze), konto_loeschen(p_bestaetigung) verlangt den Nachnamen.
 */

package de.tcmuckensturm.kern

object Kuendigung {
    /** Grenze von kuendigen(p_grund). */
    const val GRUND_MAX = 500

    const val TITEL = "Mitgliedschaft kündigen"
    val erklaerung = listOf(
        "Die Kündigung gilt zum Jahresende, also zum 31.12. dieses Jahres. Bis dahin bleibst du Mitglied.",
        "Der Vorstand bestätigt die Kündigung. Bis dahin kannst du sie hier zurücknehmen, danach nur noch über den Vorstand.",
    )
    const val GRUND_LABEL = "Grund (freiwillig)"
    const val ABSENDEN = "Kündigung einreichen"
    const val BESTAETIGUNG_FRAGE = "Möchtest du deine Mitgliedschaft wirklich zum Jahresende kündigen?"
    const val BESTAETIGEN = "Ja, Kündigung einreichen"
    const val ABBRECHEN = "Abbrechen"
    const val EINGEREICHT =
        "Deine Kündigung ist eingereicht. Der Vorstand bestätigt sie noch; bis dahin kannst du sie zurücknehmen."
    const val ZURUECKNEHMEN = "Kündigung zurücknehmen"
    const val ZURUECKNEHMEN_FRAGE = "Möchtest du deine Kündigung zurücknehmen? Deine Mitgliedschaft läuft dann weiter."
    const val ZURUECKNEHMEN_BESTAETIGEN = "Ja, zurücknehmen"
    const val ZURUECKGENOMMEN = "Deine Kündigung ist zurückgenommen. Deine Mitgliedschaft läuft weiter."
    const val GRUND_ZU_LANG = "Der Grund darf höchstens 500 Zeichen lang sein."

    sealed interface Eingabe {
        /** null heisst: kein Grund. */
        data class Ok(val grund: String?) : Eingabe

        data class Fehler(val meldung: String) : Eingabe
    }

    /** Vorpruefung fuer kuendigen(p_grund): leer heisst kein Grund, hoechstens 500 Zeichen. */
    fun pruefen(grund: String?): Eingabe {
        val t = (grund ?: "").trim()
        if (t.length > GRUND_MAX) return Eingabe.Fehler(GRUND_ZU_LANG)
        return Eingabe.Ok(t.ifEmpty { null })
    }

    enum class StandArt { LAEUFT, EINGEREICHT, BESTAETIGT, BEENDET }

    data class Stand(val stand: StandArt, val text: String, val zuruecknehmbar: Boolean, val kuendbar: Boolean)

    /** "2026-12-31" -> "31.12.2026" */
    private fun datum(iso: String): String {
        val teile = iso.take(10).split("-")
        return if (teile.size == 3) "${teile[2]}.${teile[1]}.${teile[0]}" else iso
    }

    /** Der Stand der Kuendigung fuer die Zeile im Konto, aus mein_profil().mitgliedschaft. */
    fun stand(m: MeineMitgliedschaft?, heute: String): Stand? {
        if (m == null) return null
        val ende = m.ende?.takeIf { it.isNotEmpty() }
        if (ende != null && ende.take(10) < heute.take(10)) {
            return Stand(StandArt.BEENDET, "Mitgliedschaft beendet am ${datum(ende)}", false, false)
        }
        val gekuendigt = !m.gekuendigtAm.isNullOrEmpty()
        if (gekuendigt && m.kuendigungBestaetigtAm.isNullOrEmpty()) {
            return Stand(
                StandArt.EINGEREICHT,
                if (ende != null) {
                    "Kündigung zum ${datum(ende)} eingereicht, der Vorstand bestätigt sie noch"
                } else {
                    "Kündigung eingereicht, der Vorstand bestätigt sie noch"
                },
                zuruecknehmbar = true,
                kuendbar = false,
            )
        }
        if (gekuendigt) {
            return Stand(
                StandArt.BESTAETIGT,
                if (ende != null) "Kündigung zum ${datum(ende)} vom Vorstand bestätigt" else "Kündigung vom Vorstand bestätigt",
                false, false,
            )
        }
        if (ende != null) return Stand(StandArt.BESTAETIGT, "Mitgliedschaft endet am ${datum(ende)}", false, false)
        return Stand(StandArt.LAEUFT, "Nicht gekündigt", false, true)
    }
}

object KontoLoeschen {
    const val TITEL = "Konto löschen"
    val erklaerung = listOf(
        "Damit löschst du dein Konto und deine Anmeldung für App und Web. Danach kannst du dich nicht mehr anmelden.",
        "Was der Verein aufbewahren muss, etwa Beiträge und Lastschriften, bleibt so lange erhalten wie vorgeschrieben.",
        "Solange deine Mitgliedschaft läuft, lässt sich das Konto nicht löschen. Kündige sie zuerst; löschen kannst du es, wenn sie zum Jahresende geendet hat.",
    )
    const val BESTAETIGUNG_LABEL = "Zur Bestätigung deinen Nachnamen eingeben"
    const val ABSENDEN = "Konto löschen"
    const val BESTAETIGUNG_FRAGE = "Möchtest du dein Konto wirklich löschen? Das lässt sich nicht rückgängig machen."
    const val BESTAETIGEN = "Ja, Konto löschen"
    const val ABBRECHEN = "Abbrechen"
    const val GELOESCHT = "Dein Konto ist gelöscht."
    const val BESTAETIGUNG_FALSCH = "Zur Bestätigung bitte den Nachnamen eingeben."

    /** Vorpruefung wie die Datenbank: der Nachname, ohne Gross-/Kleinschreibung und Leerraum aussen. Null heisst ok. */
    fun pruefen(eingabe: String?, nachname: String): String? =
        if ((eingabe ?: "").trim().lowercase() == nachname.lowercase()) null else BESTAETIGUNG_FALSCH
}
