package de.tcmuckensturm.app.bildschirme

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Test

/** Breiten der Reiter: gleich, solange jeder Text Luft hat, sonst nach den Texten. */
class ReiterBreitenTest {
    private fun werte(texte: List<Dp>, gesamt: Dp) = reiterBreiten(texte, gesamt).map { it.value.toInt() }

    @Test
    fun gleichBreitWennAllesPasst() {
        assertEquals(listOf(180, 180), werte(listOf(70.dp, 150.dp), 360.dp))
    }

    @Test
    fun nachTextBreitWennEsEngWird() {
        // "Getränke", "Veranstaltungen", "Arbeitsdienst": je 10 dp Luft links und rechts.
        assertEquals(listOf(90, 140, 120), werte(listOf(70.dp, 120.dp, 100.dp), 350.dp))
    }
}
