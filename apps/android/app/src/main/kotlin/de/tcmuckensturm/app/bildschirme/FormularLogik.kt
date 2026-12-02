package de.tcmuckensturm.app.bildschirme

import java.time.DateTimeException
import java.time.LocalDate
import java.time.ZoneOffset

/**
 * Umrechnungen fuer die Formularzeilen (Datum und Uhrzeit, docs/design/ios-stil.md
 * Abschnitt 2). Die Formulare halten Datum und Uhrzeit als Text in deutscher
 * Schreibweise ("18.11.2026", "18:30"), so wie die RPC-Aufrufe sie erwarten.
 */
object FormularLogik {
    private val datumForm = Regex("""(\d{1,2})\.(\d{1,2})\.(\d{4})""")
    private val zeitForm = Regex("""(\d{1,2}):(\d{2})""")

    /** "18.11.2026" als Tag, sonst null. */
    fun datum(text: String): LocalDate? {
        val m = datumForm.matchEntire(text.trim()) ?: return null
        val (tag, monat, jahr) = m.destructured
        return try {
            LocalDate.of(jahr.toInt(), monat.toInt(), tag.toInt())
        } catch (e: DateTimeException) {
            null
        }
    }

    /** Ein Tag in deutscher Schreibweise, zweistellig: "03.07.2026". */
    fun datumText(tag: LocalDate): String = "%02d.%02d.%04d".format(tag.dayOfMonth, tag.monthValue, tag.year)

    /** Mitternacht UTC des Tags, wie der DatePicker von Material ihn erwartet. */
    fun millis(tag: LocalDate): Long = tag.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()

    /** Der Tag aus der Wahl des DatePickers (Mitternacht UTC). */
    fun tag(millis: Long): LocalDate = java.time.Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()

    /** "18:30" als Stunde und Minute, sonst null. "24:00" gilt als Ende des Tags. */
    fun zeit(text: String): Pair<Int, Int>? {
        val m = zeitForm.matchEntire(text.trim()) ?: return null
        val stunde = m.groupValues[1].toInt()
        val minute = m.groupValues[2].toInt()
        if (minute > 59) return null
        if (stunde > 24 || (stunde == 24 && minute != 0)) return null
        return stunde to minute
    }

    /** Stunde und Minute als "08:05". */
    fun zeitText(stunde: Int, minute: Int): String = "%02d:%02d".format(stunde, minute)

    /**
     * Was die Uhr nach "Übernehmen" ergibt. Die Uhr kennt kein 24:00; stand "24:00"
     * (Ende des Tags) und blieb die Wahl auf 00:00, bleibt es bei "24:00".
     */
    fun gewaehlteZeit(vorher: String, stunde: Int, minute: Int): String =
        if (zeit(vorher) == (24 to 0) && stunde == 0 && minute == 0) "24:00" else zeitText(stunde, minute)
}
