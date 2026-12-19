/*
 * Kein Zugang (B22)
 *
 * Entspricht packages/core/src/zugang.ts (Texte wortgleich), wie
 * Daten/Zugang.swift der iOS-App. public.ich() sagt, ob das Konto Zugang hat;
 * ohne Zugang liefert es einen Grund, und die App zeigt statt leerer Seiten
 * einen Hinweis. Wer keine laufende Mitgliedschaft hat, behaelt den Zugang
 * und ist nur kein Mitglied (ich().mitglied = false).
 */

package de.tcmuckensturm.kern

enum class ZugangsGrund(val wert: String) {
    KEINE_PERSON("keine_person"),
    GELOESCHT("geloescht"),
    GESPERRT("gesperrt"),
    UNBEKANNT("unbekannt"),
    ;

    companion object {
        /** zugangsGrund: was die Datenbank sonst liefert, wird zu "unbekannt" - der Satz bleibt dann allgemein. */
        fun aus(wert: String?): ZugangsGrund = entries.firstOrNull { it.wert == wert } ?: UNBEKANNT
    }
}

object KeinZugang {
    const val TITEL = "Kein Zugang mehr"

    /** Was man tun kann - fuer alle Gruende derselbe Weg (KEIN_ZUGANG_KONTAKT). */
    const val KONTAKT = "Wenn das nicht stimmt oder du wieder einsteigen möchtest, melde dich beim Vorstand."

    /** Ein Satz, warum (keinZugangText). */
    fun text(grund: ZugangsGrund): String = when (grund) {
        ZugangsGrund.KEINE_PERSON -> "Zu diesem Konto gehört keine Person im Verein."
        ZugangsGrund.GELOESCHT -> "Dieses Konto wurde gelöscht."
        ZugangsGrund.GESPERRT -> "Der Verein hat deinen Zugang gesperrt."
        ZugangsGrund.UNBEKANNT -> "Mit diesem Konto ist im Moment keine Anmeldung möglich."
    }
}
