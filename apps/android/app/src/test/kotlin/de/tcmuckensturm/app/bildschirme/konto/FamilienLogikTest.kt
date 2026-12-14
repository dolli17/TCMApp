package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.kern.IchPerson
import org.junit.Assert.assertEquals
import org.junit.Test

/** Konto „Familie“: wer dort steht, ohne einen selbst; wer nur zahlt, als „Nur Abrechnung“. */
class FamilienLogikTest {
    private val kai = IchPerson("kai", "Kai", "Beispiel", minderjaehrig = true, mitglied = true, art = "vertretung")
    private val pia = IchPerson("pia", "Pia", "Beispiel", mitglied = true, art = "zahler")

    @Test
    fun ohneWeiterePersonenBleibtFamilieLeer() {
        assertEquals(emptyList<FamilienEintrag>(), FamilienLogik.eintraege(testIch()))
        assertEquals(emptyList<FamilienEintrag>(), FamilienLogik.eintraege(null))
    }

    @Test
    fun vertreteneUndBezahltePersonenOhneMichSelbst() {
        val eintraege = FamilienLogik.eintraege(testIch(weitere = listOf(kai, pia)))
        assertEquals(
            listOf(
                FamilienEintrag("kai", "Kai Beispiel", nurAbrechnung = false),
                FamilienEintrag("pia", "Pia Beispiel", nurAbrechnung = true),
            ),
            eintraege,
        )
    }

    /** Oben auf der Seite: „Abrechnung von Pia“ fuer eine Person, fuer die man nur zahlt (wie iOS und Web). */
    @Test
    fun seitenTitelNenntDieBezahltePerson() {
        val (k, p) = FamilienLogik.eintraege(testIch(weitere = listOf(kai, pia)))
        assertEquals("Abrechnung von Pia", FamilienLogik.abrechnungTitel(p))
        assertEquals("Abrechnung", FamilienLogik.abrechnungTitel(k))
        assertEquals("Abrechnung", FamilienLogik.abrechnungTitel(null))
    }
}
