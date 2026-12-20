/*
 * Das SEPA-Mandat im Konto: hinzufuegen, wechseln und was dabei zu sagen ist
 *
 * Portierung von packages/core/src/mandat.ts (TCM-123), wie
 * Kern/Mandatregeln.swift der iOS-App. Geprueft gegen mandatHinweis,
 * mandatAktion und laufendeEinzuegeText in packages/core/golden. Der Verein
 * zieht per Lastschrift ein, ueberwiesen wird nicht. Jede Person zahlt
 * selbst, auch ein Kind (TCM-129).
 */

package de.tcmuckensturm.kern

/** Der Hinweis auf der Karte "Offen"; mit ihm ist die ganze Karte rot. */
data class MandatHinweis(
    val text: String,
    /** Der Knopf "Mandat hinzufügen": nur, wenn die angemeldete Person es selbst kann. */
    val knopf: Boolean,
)

/** Was unter "Bankverbindung & Mandat" geht: die Aufschrift des Knopfs oder der Satz, warum nicht. */
data class MandatAktion(val knopf: String?, val text: String?)

object Mandatregeln {
    private const val KEIN_EINZUG = "Lastschrifteinzug nicht möglich."

    const val HINZUFUEGEN = "Mandat hinzufügen"
    const val WECHSELN = "Mandat wechseln"
    const val KEIN_MANDAT = "Kein Mandat, $KEIN_EINZUG Bitte Mandat hinzufügen."

    /** Derselbe Fall, wenn das Formular nicht geht (mandat_vorschau): ohne Aufforderung, weil es keinen Knopf gibt. */
    const val KEIN_MANDAT_OHNE_FORMULAR = "Kein Mandat, $KEIN_EINZUG"

    /** Wie mandat_erteilen: ein gesperrtes Mandat ersetzt nur die Verwaltung. */
    const val GESPERRT = "Dein Mandat ist gesperrt. Bitte wende dich an den Vorstand."

    /**
     * MANDAT_INHABER_HINWEIS (mandat.ts): unter dem Feld Kontoinhaber. Das
     * Feld ist fuer jede Person Pflicht und leer, ohne Vorschlag
     * (Entscheidung Lucas, 19.12.2026).
     */
    const val INHABER_HINWEIS =
        "So, wie er bei der Bank steht. Das Konto kann auch jemand anderem gehören, zum Beispiel einem Elternteil."

    /** LASTSCHRIFT_NICHT_EINGERICHTET_TEXT (onboarding.ts). */
    const val NICHT_EINGERICHTET = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."

    private val wartetAufEinzug = setOf("offen", "ruecklaeufer", "zur_klaerung")

    /**
     * mandatHinweis: null, wenn alles in Ordnung ist, nichts auf einen Einzug
     * wartet oder es nicht bekannt ist (Ladefehler).
     *
     * @param mandat mein_mandat der angemeldeten Person; null, wenn nicht geladen
     * @param staende die Staende der Forderungen
     */
    fun mandatHinweis(mandat: MeinMandat?, staende: List<String>, getraenkeLaufendCents: Int): MandatHinweis? {
        if (getraenkeLaufendCents <= 0 && staende.none { it in wartetAufEinzug }) return null
        val stand = mandat?.mandat?.stand
        if (mandat == null || stand == "aktiv") return null
        if (stand == "gesperrt") {
            return MandatHinweis("Dein Mandat ist gesperrt, $KEIN_EINZUG Bitte wende dich an den Vorstand.", knopf = false)
        }
        return MandatHinweis(KEIN_MANDAT, knopf = true)
    }

    /** mandatAktion; dieselben Regeln prueft mandat_erteilen. */
    fun mandatAktion(stand: String?, vorschau: MandatVorschau?): MandatAktion = when {
        stand == "gesperrt" -> MandatAktion(null, GESPERRT)
        vorschau == null || !vorschau.moeglich || vorschau.mandatstext.isNullOrBlank() -> MandatAktion(null, NICHT_EINGERICHTET)
        else -> MandatAktion(if (stand == "aktiv") WECHSELN else HINZUFUEGEN, null)
    }

    /**
     * laufendeEinzuegeText: was noch ueber das bisherige Mandat laeuft. Mit
     * [vorWechsel] (im Formular) alles Laufende, danach nur, was nicht ueber
     * das heutige Mandat geht. null, wenn nichts laeuft.
     */
    fun laufendeEinzuegeText(m: MeinMandat, vorWechsel: Boolean): String? {
        val alte = m.laufendeLastschriften.filter { vorWechsel || it.mandatId != m.mandat?.id }
        if (alte.isEmpty()) return null
        return "Laufende Einzüge werden noch über dein bisheriges Mandat abgerechnet: ${alte.joinToString(", ") { einzugText(it) }}."
    }

    private fun einzugText(l: LaufendeLastschrift): String {
        val tag = l.einzugstag.split("-").reversed().joinToString(".")
        val iban = l.ibanEnde?.takeIf { it.isNotEmpty() }?.let { " (IBAN •••• $it)" } ?: ""
        return "${Geld.formatCents(l.betragCent)} am $tag$iban"
    }
}
