package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.TerminPerson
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
    fun aufAllenReiternNurPersonenMitMitgliedschaft() {
        val ich = testIch(weitere = listOf(kai, lina, pia))
        assertEquals(listOf("ich", "kai"), VereinFuerLogik.kandidaten(ich).map { it.id })
    }

    @Test
    fun vorgewaehltIstManSelbstSonstDasErsteKind() {
        val ich = testIch(weitere = listOf(kai, lina))
        val alle = VereinFuerLogik.kandidaten(ich)
        assertEquals("ich", VereinFuerLogik.aktiv(ich, alle, null)?.id)
        assertEquals("kai", VereinFuerLogik.aktiv(ich, alle, "kai")?.id)
        // Lina ist kein Mitglied: sie steht nicht zur Wahl.
        assertEquals("ich", VereinFuerLogik.aktiv(ich, alle, "lina")?.id)
        // Eine fremde Kennung wirkt nie.
        assertEquals("ich", VereinFuerLogik.aktiv(ich, alle, "fremd")?.id)

        // Ein Elternteil ohne Mitgliedschaft nimmt Getraenke fuer sein Kind.
        val eltern = testIch(mitglied = false, weitere = listOf(kai, lina))
        val getraenke = VereinFuerLogik.kandidaten(eltern)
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

    /** Der Korb gehoert der gewaehlten Person: beim Wechsel unter „Für“ wird er geleert (wie iOS und Web). */
    @Test
    fun derKorbWandertNichtZurAnderenPerson() = runTest {
        val z = VereinZustand(object : Reiterspeicher {
            override fun lesen(): String? = null

            override fun schreiben(wert: String) {}
        })
        z.handeln.ichSetzen(testIch(weitere = listOf(kai)))
        z.korb = mapOf("bier" to 1)

        // Dieselbe Person noch einmal antippen: der Korb bleibt.
        z.waehlen("ich")
        assertEquals(mapOf("bier" to 1), z.korb)

        z.waehlen("kai")
        assertEquals(emptyMap<String, Int>(), z.korb)
    }

    /**
     * Von Home: Tippt man auf die Veranstaltung eines Kindes, steht „Für“ auf dem Kind.
     * Auch auf diesem Weg bleibt der Korb der vorigen Person nicht stehen (Prüfung 4 zu #274).
     */
    @Test
    fun vonHomeWandertDerKorbNichtMit() = runTest {
        val z = VereinZustand(object : Reiterspeicher {
            override fun lesen(): String? = null

            override fun schreiben(wert: String) {}
        })
        z.handeln.ichSetzen(testIch(weitere = listOf(kai)))
        z.korb = mapOf("bier" to 2)

        // Ein eigener Termin aendert nichts.
        z.waehlenFuerTermin(TerminPerson("ich", "Ich", selbst = true))
        assertEquals(mapOf("bier" to 2), z.korb)

        z.waehlenFuerTermin(TerminPerson("kai", "Kai", selbst = false))
        assertEquals("kai", z.handeln.handelndePerson?.id)
        assertEquals(emptyMap<String, Int>(), z.korb)
    }
}
