package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.SuchFuer
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/**
 * Was buchung_anlegen und buchung_suche_setzen bekommen: die
 * Filter nur, wenn sie etwas einschraenken - sonst dieselben Parameter wie
 * vor dem Filter, damit auch eine Datenbank ohne die neuen Parameter antwortet.
 */
class PlatzParameterTest {
    private val beginn = Zeit.berlinTime("2026-10-29", 17 * 60)

    @Test
    fun buchenOhneFilterWieBisher() {
        val p = buchungsParameter("p1", beginn, "einzel", listOf("m1"), emptyList(), true, Suchfilter.OFFEN)
        assertEquals(
            setOf("p_platz", "p_beginn", "p_art", "p_mitspieler", "p_gaeste", "p_sucht"),
            p.keys,
        )
    }

    @Test
    fun buchenMitFilter() {
        val p = buchungsParameter("p1", beginn, "doppel", emptyList(), emptyList(), true, Suchfilter(101, 160, SuchFuer.HERREN))
        assertEquals(JsonPrimitive(10.1), p["p_lk_von"])
        assertEquals(JsonPrimitive(16.0), p["p_lk_bis"])
        assertEquals(JsonPrimitive("maennlich"), p["p_fuer"])
        assertEquals("10.1", p["p_lk_von"].toString())
    }

    @Test
    fun ohneSucheKeinFilter() {
        val p = buchungsParameter("p1", beginn, "doppel", emptyList(), emptyList(), false, Suchfilter(100, 160, SuchFuer.DAMEN))
        assertFalse("p_lk_von" in p)
        assertFalse("p_fuer" in p)
    }

    @Test
    fun grenzenGehenAlsNullBzwGarNicht() {
        val p = buchungsParameter("p1", beginn, "doppel", emptyList(), emptyList(), true, Suchfilter(10, 160))
        assertFalse("p_lk_von" in p)
        assertEquals(JsonPrimitive(16.0), p["p_lk_bis"])
    }

    @Test
    fun ausschreiben() {
        assertEquals(setOf("p_id", "p_sucht"), ausschreibParameter("b1", true, Suchfilter.OFFEN).keys)
        assertEquals(setOf("p_id", "p_sucht"), ausschreibParameter("b1", false, Suchfilter(fuer = SuchFuer.DAMEN)).keys)
        val p = ausschreibParameter("b1", true, Suchfilter(von = 125, fuer = SuchFuer.DAMEN))
        assertEquals(JsonPrimitive(12.5), p["p_lk_von"])
        assertFalse("p_lk_bis" in p)
        assertEquals(JsonPrimitive("weiblich"), p["p_fuer"])
    }
}
