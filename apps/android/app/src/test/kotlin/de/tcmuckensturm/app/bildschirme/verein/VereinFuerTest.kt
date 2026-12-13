package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.kern.IchPerson
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** „Für“ im Verein (VereinFuer): wer in Frage kommt, wer vorgewaehlt ist, welcher Kopf mitgeht. */
class VereinFuerTest {
    private val kai = IchPerson("kai", "Kai", "Beispiel", minderjaehrig = true, mitglied = true, art = "vertretung")
    private val lina = IchPerson("lina", "Lina", "Beispiel", minderjaehrig = true, mitglied = false, art = "vertretung")
    private val pia = IchPerson("pia", "Pia", "Beispiel", mitglied = true, art = "zahler")

    @Test
    fun getraenkeNurMitMitgliedschaftVeranstaltungenJedeVertretung() {
        val ich = testIch(weitere = listOf(kai, lina, pia))
        assertEquals(listOf("ich", "kai"), VereinFuerLogik.kandidaten(ich, VereinReiter.GETRAENKE).map { it.id })
        assertEquals(listOf("ich", "kai", "lina"), VereinFuerLogik.kandidaten(ich, VereinReiter.VERANSTALTUNGEN).map { it.id })
        assertEquals(listOf("ich", "kai", "lina"), VereinFuerLogik.kandidaten(ich, VereinReiter.ARBEITSDIENST).map { it.id })
    }

    @Test
    fun vorgewaehltIstManSelbstSonstDasErsteKind() {
        val ich = testIch(weitere = listOf(kai, lina))
        val alle = VereinFuerLogik.kandidaten(ich, VereinReiter.VERANSTALTUNGEN)
        assertEquals("ich", VereinFuerLogik.aktiv(ich, alle, null)?.id)
        assertEquals("lina", VereinFuerLogik.aktiv(ich, alle, "lina")?.id)
        // Eine fremde Kennung wirkt nie.
        assertEquals("ich", VereinFuerLogik.aktiv(ich, alle, "fremd")?.id)

        // Ein Elternteil ohne Mitgliedschaft nimmt Getraenke fuer sein Kind.
        val eltern = testIch(mitglied = false, weitere = listOf(kai, lina))
        val getraenke = VereinFuerLogik.kandidaten(eltern, VereinReiter.GETRAENKE)
        assertEquals("kai", VereinFuerLogik.aktiv(eltern, getraenke, null)?.id)
        // Lina ist kein Mitglied: bei den Getraenken faellt die Wahl auf Kai.
        assertEquals("kai", VereinFuerLogik.aktiv(eltern, getraenke, "lina")?.id)
    }

    @Test
    fun dieWahlDesVereinsSetztDenKopfUndLaesstDenUmschalterInRuhe() = runTest {
        val ich = testIch(weitere = listOf(kai))
        val umschalter = Handeln().also { it.ichSetzen(ich) }
        val verein = Handeln().also { it.ichSetzen(ich) }

        assertEquals(emptyMap<String, String>(), verein.kopf("entnahme_buchen"))
        assertNull(VereinFuerLogik.andere(verein))

        verein.waehlen("kai")
        assertEquals(mapOf("x-tcm-person" to "kai"), verein.kopf("entnahme_buchen"))
        assertEquals("Kai", VereinFuerLogik.andere(verein))
        // Der Umschalter der Sitzung bleibt bei mir.
        assertEquals(emptyMap<String, String>(), umschalter.kopf("entnahme_buchen"))
    }
}
