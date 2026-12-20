/*
 * Das SEPA-Mandat im Konto: hinzufuegen, wechseln und was dabei zu sagen ist
 *
 * Portierung von packages/core/src/mandat.ts (TCM-123), wie
 * Kern/Mandatregeln.swift der iOS-App. Geprueft gegen mandatHinweis,
 * mandatAktion, laufendeEinzuegeText und zahlerWechselText in
 * packages/core/golden. Der Verein zieht per Lastschrift ein, ueberwiesen
 * wird nicht.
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

    /** Wie mandat_erteilen: erst ab 18. */
    const val AB_18 = "Ein Mandat erteilen Erwachsene. Für dich zahlt ein Elternteil."

    /** LASTSCHRIFT_NICHT_EINGERICHTET_TEXT (onboarding.ts). */
    const val NICHT_EINGERICHTET = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."

    private val wartetAufEinzug = setOf("offen", "ruecklaeufer", "zur_klaerung")

    /**
     * mandatHinweis: null, wenn alles in Ordnung ist, nichts auf einen Einzug
     * wartet oder es nicht bekannt ist (Ladefehler).
     *
     * @param ichId die angemeldete Person
     * @param andere die Abrechnung einer anderen Person, für die man zahlt (Zahler, TCM-129)
     * @param mandat mein_mandat der angemeldeten Person; null, wenn nicht geladen
     * @param zahler mein_beitrag.zahler der gezeigten Person; null, wenn unbekannt
     * @param staende die Staende der Forderungen
     */
    fun mandatHinweis(
        ichId: String,
        minderjaehrig: Boolean,
        andere: Boolean,
        mandat: MeinMandat?,
        zahler: BeitragsZahler?,
        staende: List<String>,
        getraenkeLaufendCents: Int,
    ): MandatHinweis? {
        if (getraenkeLaufendCents <= 0 && staende.none { it in wartetAufEinzug }) return null
        val ichZahle = zahler?.personId == ichId
        if (andere && !ichZahle) {
            if (zahler == null || zahler.hatMandat) return null
            val text = if (zahler.selbst) "Kein Mandat, $KEIN_EINZUG Bitte wende dich an den Vorstand." else fremdesFehlt(zahler)
            return MandatHinweis(text, knopf = false)
        }
        val stand = mandat?.mandat?.stand
        if (mandat == null || stand == "aktiv") return null
        if (!andere && zahler != null && !ichZahle && !mandat.brauchtMandat) {
            return if (zahler.hatMandat) null else MandatHinweis(fremdesFehlt(zahler), knopf = false)
        }
        if (minderjaehrig) return MandatHinweis("Kein Mandat, $KEIN_EINZUG Das Mandat erteilt ein Elternteil.", knopf = false)
        if (stand == "gesperrt") {
            return MandatHinweis("Dein Mandat ist gesperrt, $KEIN_EINZUG Bitte wende dich an den Vorstand.", knopf = false)
        }
        return MandatHinweis(KEIN_MANDAT, knopf = true)
    }

    private fun fremdesFehlt(z: BeitragsZahler) = "Kein Mandat von ${name(z)}, $KEIN_EINZUG"

    private fun name(z: BeitragsZahler) = "${z.vorname} ${z.nachname}".trim()

    /** mandatAktion; dieselben Regeln prueft mandat_erteilen. */
    fun mandatAktion(stand: String?, vorschau: MandatVorschau?): MandatAktion = when {
        vorschau != null && !vorschau.volljaehrig -> MandatAktion(null, AB_18)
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

    /** zahlerWechselText: vor dem eigenen Mandat, wenn bisher jemand anderes zahlt. */
    fun zahlerWechselText(zahler: BeitragsZahler?): String? {
        if (zahler == null || zahler.selbst) return null
        return "${name(zahler)} zahlt bisher für dich. Mit einem eigenen Mandat zahlst du ab sofort selbst, und ${zahler.vorname} bekommt eine Nachricht. " +
            "Schon angekündigte Einzüge laufen noch über das Konto von ${zahler.vorname}."
    }
}
