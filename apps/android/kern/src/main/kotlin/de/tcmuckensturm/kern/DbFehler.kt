/*
 * Datenbankfehler in verstaendliche Saetze uebersetzen
 *
 * Portierung aus packages/core/src/errors.ts (translateDbError, Regeln in
 * docs/native/app-api.md, Abschnitt "Fehler"), wie Kern/DbFehler.swift der
 * iOS-App. Was hier herauskommt, zeigt die App unveraendert an.
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.Serializable

/** Was ein Fehler von PostgREST mitbringt (PostgresLikeError). */
@Serializable
data class PostgresFehler(
    val code: String? = null,
    val message: String? = null,
    val details: String? = null,
    val hint: String? = null,
)

object DbFehler {
    /** Die Reihenfolge zaehlt: der erste Treffer gewinnt, wie bei Object.entries in errors.ts. */
    val constraintTexte: List<Pair<String, String>> = listOf(
        // Personen und Mitgliedschaft
        "personen_email_key" to "Diese E-Mail-Adresse ist schon vergeben.",
        "personen_nuliga_id_key" to "Diese nuLiga-ID ist schon vergeben.",
        "mitgliedschaften_ohne_ueberschneidung" to "Die Mitgliedschaft überschneidet sich mit einer anderen derselben Person.",
        "vertretungen_eine_je_person" to "Diese Person wird bereits von jemand anderem vertreten.",
        // Beitraege und Geld
        "beitragszuordnungen_ohne_ueberschneidung" to
            "Für diesen Zeitraum hat die Mitgliedschaft schon eine Beitragsart. Bitte lade die Seite neu.",
        "forderungen_eine_je_zuordnung_und_zeitraum" to "Für diesen Zeitraum gibt es bereits eine Forderung.",
        "mandate_eines_je_person" to "Für diese Person gibt es schon ein Mandat. Bitte lade die Seite neu.",
        "lastschrift_posten_forderung_gilt" to "Diese Forderung ist bereits in einem Einzug enthalten.",
        "rueckgaben_eine_je_lastschrift" to "Für diese Lastschrift ist schon eine Rückgabe erfasst.",
        // Plaetze
        "belegungen_keine_ueberschneidung" to "Dieser Platz ist zu der Zeit bereits belegt.",
        "mitspieler_person_einmal" to "Diese Person spielt bei der Buchung schon mit.",
        // Veranstaltungen
        "anmeldungen_eine_je_person" to "Dieses Mitglied ist schon angemeldet.",
    )

    val codeTexte: Map<String, String> = mapOf(
        "23P01" to "Dieser Platz ist zu der Zeit bereits belegt.",
        "23505" to "Dieser Eintrag existiert bereits.",
        "23503" to "Ein verknüpfter Datensatz fehlt oder wird noch verwendet.",
        "23514" to "Die Eingabe verletzt eine Regel.",
        "42501" to "Dafür fehlt dir die Berechtigung.",
        "22023" to "Die Eingabe ist ungültig.",
        "P0002" to "Der gesuchte Datensatz wurde nicht gefunden.",
    )

    /** Kein Netz oder der Server antwortet nicht - je nach Laufzeit anders formuliert (VERBINDUNG in errors.ts). */
    val verbindungsTeile = listOf(
        "fetch failed", "failed to fetch", "networkerror", "network request failed", "load failed",
        "econnrefused", "econnreset", "enotfound", "etimedout", "socket hang up",
    )

    const val VERBINDUNGSFEHLER_TEXT =
        "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut."

    /** Was uebrig bleibt, wenn keine Regel greift: kein englischer Rohtext. */
    const val ALLGEMEINER_FEHLER_TEXT = "Das hat nicht geklappt. Bitte versuche es erneut."

    /** Klingt der Text nach fehlender Verbindung? Ohne Gross-/Kleinschreibung. */
    fun klingtNachVerbindung(text: String): Boolean {
        val klein = text.lowercase()
        return verbindungsTeile.any { klein.contains(it) }
    }

    fun isNetworkError(fehler: PostgresFehler?): Boolean {
        if (fehler == null) return false
        return klingtNachVerbindung("${fehler.message ?: ""} ${fehler.details ?: ""}")
    }

    /** Satz der Datenbank, wenn der Platz zu der Zeit schon belegt ist. */
    const val PLATZ_BELEGT_TEXT = "Dieser Platz ist zu der Zeit bereits belegt."

    /** Satz der Datenbank, wenn der Kopf x-tcm-person eine Person nennt, fuer die nicht gehandelt werden darf. */
    const val HANDELN_ABGELEHNT_TEXT = "Für diese Person darfst du nicht handeln."

    /** War es ein Konflikt mit einer bestehenden Buchung? Dann laedt der Plan neu. */
    fun isSlotConflict(fehler: PostgresFehler?): Boolean =
        fehler != null && (fehler.code == "23P01" || fehler.message?.contains(PLATZ_BELEGT_TEXT) == true)

    /**
     * Hat die Datenbank das Handeln fuer die gewaehlte Person abgelehnt? Dann
     * setzt die App den Umschalter auf die eigene Person zurueck. Genau der
     * Satz: im Antrag steht derselbe mit einem Namen davor.
     */
    fun istHandelnAbgelehnt(fehler: PostgresFehler?): Boolean =
        fehler != null && fehler.code == "42501" && fehler.message?.trim() == HANDELN_ABGELEHNT_TEXT

    fun translateDbError(fehler: PostgresFehler?): String {
        if (fehler == null) return "Unbekannter Fehler."
        if (isNetworkError(fehler)) return VERBINDUNGSFEHLER_TEXT

        val heuhaufen = "${fehler.message ?: ""} ${fehler.details ?: ""}"
        constraintTexte.firstOrNull { (constraint, _) -> heuhaufen.contains(constraint) }?.let { return it.second }

        // Meldungen aus den RPCs sind fuer Menschen geschrieben und enden auf einen Punkt.
        val message = fehler.message?.trim().orEmpty()
        if (message.isNotEmpty() && message.last() in ".!?" && !message.contains("violates")) return message

        fehler.code?.let { codeTexte[it] }?.let { return it }

        return if (message.isEmpty()) "Unbekannter Fehler." else ALLGEMEINER_FEHLER_TEXT
    }
}
