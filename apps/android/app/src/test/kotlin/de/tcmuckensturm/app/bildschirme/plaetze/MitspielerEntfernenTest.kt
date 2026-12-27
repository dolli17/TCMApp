package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Geht ein Mitspieler, ruecken die anderen nach. Jedes X bleibt dabei bei seiner Person (TCM-156). */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class MitspielerEntfernenTest {
    @get:Rule val compose = createComposeRule()

    private fun zeige(spieler: List<String> = emptyList(), gaeste: List<String> = emptyList()) {
        val m = modell()
        val b = PlatzAttrappe.EIGENE.copy(artSchluessel = "doppel", artName = "Doppel", spielerIds = spieler, gaeste = gaeste)
        compose.setContent { TcmTheme(dunkel = false) { BuchungsblattInhalt(m, Fenster.Bestehend(b, "Platz 1", PlatzAttrappe.TAG), Blatt()) } }
    }

    private fun modell() = PlaetzeModell(quelle = PlatzAttrappe(), uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }

    private fun kreuz(name: String) = compose.onNodeWithContentDescription("$name entfernen")

    private fun ort(name: String): Offset = kreuz(name).fetchSemanticsNode().boundsInRoot.center

    /** Ein Finger haelt das eine X, ein zweiter entfernt inzwischen den Mitspieler davor. */
    private fun haltenUndDavorEntfernen(gehalten: String, davor: String) {
        val (erster, zweiter) = ort(gehalten) to ort(davor)
        compose.onRoot().performTouchInput { down(1, erster) }
        compose.onRoot().performTouchInput { down(2, zweiter); advanceEventTime(30); up(2) }
        compose.waitForIdle()
        compose.onRoot().performTouchInput { up(1) }
        compose.waitForIdle()
    }

    @Test
    fun zweiFingerEntfernenGenauDieGetipptenMitglieder() {
        zeige(spieler = listOf("m1", "m2", "m3"))
        haltenUndDavorEntfernen(gehalten = "Max Mustermann", davor = "Eva Muster")
        kreuz("Eva Muster").assertDoesNotExist()
        kreuz("Max Mustermann").assertDoesNotExist()
        kreuz("Jonas Berg").assertExists()
    }

    /** Beim Buchen stehen die Mitspieler als Kreise nebeneinander. */
    @Test
    fun zweiFingerEntfernenGenauDieGetipptenKreise() {
        val m = modell()
        compose.setContent {
            TcmTheme(dunkel = false) { BuchungsblattInhalt(m, Fenster.Buchen("p2", "Platz 2", PlatzAttrappe.TAG, stunde = 17 * 60, start = 1020), Blatt()) }
        }
        compose.onNodeWithText("Doppel").performClick()
        for ((suche, treffer) in listOf("Eva" to "Muster, Eva", "Max" to "Mustermann, Max", "Jonas" to "Berg, Jonas")) {
            compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput(suche)
            compose.onNodeWithText(treffer).performClick()
        }
        haltenUndDavorEntfernen(gehalten = "Max Mustermann", davor = "Eva Muster")
        kreuz("Eva Muster").assertDoesNotExist()
        kreuz("Max Mustermann").assertDoesNotExist()
        kreuz("Jonas Berg").assertExists()
    }

    @Test
    fun zweiFingerEntfernenGenauDieGetipptenGaeste() {
        zeige(gaeste = listOf("Gast Rot", "Gast Blau", "Gast Grün"))
        haltenUndDavorEntfernen(gehalten = "Gast 2", davor = "Gast 1")
        compose.onNodeWithText("Gast Rot").assertDoesNotExist()
        compose.onNodeWithText("Gast Blau").assertDoesNotExist()
        compose.onNodeWithText("Gast Grün").assertExists()
    }

    /** Auch bei gleichem Namen uebernimmt die nachgerueckte Zeile nicht das Zurueckfedern der entfernten. */
    @Test
    fun nachgerueckterGastBleibtInRuhe() {
        zeige(gaeste = listOf("Gast", "Gast"))
        compose.waitForIdle()
        fun bild() = kreuz("Gast 1").captureToImage().asAndroidBitmap()
        val ruhe = bild()
        compose.mainClock.autoAdvance = false
        kreuz("Gast 1").performTouchInput { down(center) }
        compose.mainClock.advanceTimeBy(300)
        assertTrue("gedrueckt sieht das X anders aus", !bild().sameAs(ruhe))
        kreuz("Gast 1").performTouchInput { up() }
        compose.mainClock.advanceTimeBy(32)
        kreuz("Gast 2").assertDoesNotExist()
        repeat(12) {
            assertTrue("Bild $it", bild().sameAs(ruhe))
            compose.mainClock.advanceTimeByFrame()
        }
    }

    /** Beide Finger gehen im selben Bild hoch: Zwischen den zwei Tipps zeichnet die App nicht neu. */
    private fun zugleich(erster: Offset, zweiter: Offset) {
        compose.onRoot().performTouchInput { down(1, erster); down(2, zweiter); advanceEventTime(60); up(1); up(2) }
        compose.waitForIdle()
    }

    @Test
    fun imSelbenBildGehenBeide() {
        zeige(spieler = listOf("m1"), gaeste = listOf("Gast Rot", "Gast Blau"))
        zugleich(ort("Gast 1"), ort("Eva Muster"))
        kreuz("Eva Muster").assertDoesNotExist()
        compose.onNodeWithText("Gast Rot").assertDoesNotExist()
        compose.onNodeWithText("Gast Blau").assertExists()
        repeat(2) { compose.onNodeWithContentDescription("Gast hinzufügen", substring = true).performClick() }
        zugleich(ort("Gast 3"), ort("Gast 1"))
        kreuz("Gast 1").assertExists()
        kreuz("Gast 2").assertDoesNotExist()
        compose.onNodeWithText("Gast Blau").assertDoesNotExist()
    }

    /** Ein Platz ist frei: Zwei Treffer im selben Bild duerfen ihn nicht doppelt vergeben. */
    @Test
    fun imSelbenBildKommtNurEinerDazu() {
        zeige(spieler = listOf("m3"), gaeste = listOf("Gast"))
        compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput("Muster")
        fun treffer(name: String) = compose.onNodeWithText(name).fetchSemanticsNode().boundsInRoot.center
        zugleich(treffer("Muster, Eva"), treffer("Mustermann, Max"))
        kreuz("Eva Muster").assertExists()
        kreuz("Max Mustermann").assertDoesNotExist()
    }
}
