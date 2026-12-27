/*
 * Ideen & Fehler (TCM-103): Texte und das Umschalten der Stimme, ohne Compose
 *
 * Keine Geschaeftsregel: Ob eine Stimme zaehlt und wie viele es sind, sagt
 * die Datenbank (idee_stimme_setzen). Hier steht nur, was die Liste zeigt,
 * bis die Antwort da ist (optimistisch), und wie sie zurueckgeht, wenn die
 * Datenbank ablehnt. Woerter nach docs/begriffe.md, "Ideen & Fehler".
 */

package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.daten.Idee
import de.tcmuckensturm.app.daten.RueckmeldungsArt

object IdeenLogik {
    const val TITEL = "Ideen"
    const val UNTERZEILE = "Was soll die App noch können?"
    const val LEER = "Noch keine Ideen."
    const val VORSCHLAGEN = "Idee vorschlagen"
    const val FEHLER_MELDEN = "Fehler melden"
    const val DEINE_IDEE = "Deine Idee"
    const val HINWEIS = "Ideen sehen alle Mitglieder, ohne deinen Namen. Fehler sieht nur der Vorstand."

    /** Titel des Blatts: "Idee vorschlagen" oder "Fehler melden". */
    fun blattTitel(art: RueckmeldungsArt): String = if (art == RueckmeldungsArt.IDEE) VORSCHLAGEN else FEHLER_MELDEN

    /** Der Hauptknopf des Blatts. */
    fun knopf(art: RueckmeldungsArt): String = if (art == RueckmeldungsArt.IDEE) "Idee senden" else "Fehler senden"

    fun hinweisTitel(art: RueckmeldungsArt): String = if (art == RueckmeldungsArt.IDEE) "Kurz, worum es geht" else "Kurz, was nicht geht"

    fun hinweisBeschreibung(art: RueckmeldungsArt): String =
        if (art == RueckmeldungsArt.IDEE) "Was wünschst du dir, und wobei würde es dir helfen?" else "Was hast du gemacht, und was ist passiert?"

    /** Die Bestaetigung nach dem Senden. */
    fun danke(art: RueckmeldungsArt): String =
        if (art == RueckmeldungsArt.IDEE) "Danke, deine Idee steht jetzt in der Liste." else "Danke, dein Fehler ist beim Vorstand angekommen."

    /** Ohne Antwort ist offen, ob es angekommen ist; ein zweites Mal stuende es doppelt da. */
    fun offen(art: RueckmeldungsArt): String = if (art == RueckmeldungsArt.IDEE) {
        "Keine Antwort erhalten. Sieh zuerst unter „$TITEL“ nach, ob deine Idee schon dasteht."
    } else {
        "Keine Antwort erhalten. Dein Fehler ist vielleicht schon angekommen. Frag beim Vorstand nach, bevor du ihn noch einmal sendest."
    }

    /** Die App prueft nur, dass etwas drinsteht; alles andere sagt die Datenbank. */
    fun kannSenden(titel: String): Boolean = titel.isNotBlank()

    /** Fuer TalkBack an der Herz-Kapsel: Zustand und Zahl. */
    fun herzBeschreibung(an: Boolean, stimmen: Int): String =
        (if (an) "Deine Stimme gegeben" else "Keine Stimme von dir") + ", " + herzen(stimmen)

    fun herzen(n: Int): String = if (n == 1) "1 Herz" else "$n Herzen"

    /** Die Liste nach dem Tipp aufs Herz, bevor die Datenbank antwortet: Zustand um, Zahl eins mehr oder weniger. */
    fun umschalten(liste: List<Idee>, id: String): List<Idee> = liste.map { i ->
        if (i.id != id) {
            i
        } else {
            val an = i.meineStimme == true
            val zahl = i.stimmen ?: 0
            i.copy(meineStimme = !an, stimmen = if (an) maxOf(zahl - 1, 0) else zahl + 1)
        }
    }

    /** Die Datenbank hat geantwortet: ihre Zahl gilt. */
    fun bestaetigt(liste: List<Idee>, id: String, dafuer: Boolean, stimmen: Int): List<Idee> =
        liste.map { if (it.id == id) it.copy(meineStimme = dafuer, stimmen = stimmen) else it }

    /**
     * Die Datenbank hat abgelehnt: Stimme und Zahl zurueck auf den Stand vor
     * dem Tipp. Nur diese beiden; was ein Neuladen inzwischen gebracht hat, bleibt.
     */
    fun zurueck(liste: List<Idee>, vorher: Idee): List<Idee> =
        liste.map { if (it.id == vorher.id) it.copy(meineStimme = vorher.meineStimme, stimmen = vorher.stimmen) else it }
}
