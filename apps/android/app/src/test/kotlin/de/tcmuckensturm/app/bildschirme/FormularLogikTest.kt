package de.tcmuckensturm.app.bildschirme

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate

/** Datum und Uhrzeit der Formularzeilen: deutsche Schreibweise hin und zurueck. */
class FormularLogikTest {
    @Test
    fun datumAusDeutsch() {
        assertEquals(LocalDate.of(2026, 11, 18), FormularLogik.datum("18.11.2026"))
        assertEquals(LocalDate.of(2026, 7, 3), FormularLogik.datum(" 3.7.2026 "))
    }

    @Test
    fun datumUngueltigOderLeer() {
        assertNull(FormularLogik.datum(""))
        assertNull(FormularLogik.datum("31.02.2026"))
        assertNull(FormularLogik.datum("2026-11-18"))
        assertNull(FormularLogik.datum("TT.MM.JJJJ"))
    }

    @Test
    fun datumTextZweistellig() {
        assertEquals("03.07.2026", FormularLogik.datumText(LocalDate.of(2026, 7, 3)))
    }

    @Test
    fun datumUeberMillisUnveraendert() {
        // Der DatePicker rechnet in Mitternacht UTC; der Tag darf dabei nicht verrutschen.
        val tag = LocalDate.of(1992, 9, 19)
        assertEquals(tag, FormularLogik.tag(FormularLogik.millis(tag)))
    }

    @Test
    fun zeitAusText() {
        assertEquals(18 to 30, FormularLogik.zeit("18:30"))
        assertEquals(8 to 0, FormularLogik.zeit("8:00"))
        assertEquals(24 to 0, FormularLogik.zeit("24:00"))
    }

    @Test
    fun zeitUngueltig() {
        assertNull(FormularLogik.zeit(""))
        assertNull(FormularLogik.zeit("18:60"))
        assertNull(FormularLogik.zeit("24:30"))
        assertNull(FormularLogik.zeit("HH:MM"))
    }

    @Test
    fun zeitTextZweistellig() {
        assertEquals("08:05", FormularLogik.zeitText(8, 5))
        assertEquals("18:30", FormularLogik.zeitText(18, 30))
    }

    @Test
    fun mitternachtAlsEndeBleibt() {
        // Die Uhr kennt kein 24:00: unveraendert uebernommen bleibt das Ende des Tags.
        assertEquals("24:00", FormularLogik.gewaehlteZeit("24:00", 0, 0))
        assertEquals("21:00", FormularLogik.gewaehlteZeit("24:00", 21, 0))
        assertEquals("00:00", FormularLogik.gewaehlteZeit("08:00", 0, 0))
    }
}
