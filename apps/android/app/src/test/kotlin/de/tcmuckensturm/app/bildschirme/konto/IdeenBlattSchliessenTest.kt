package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.bildschirme.rememberBlatt
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Schliessen des Blatts "Idee vorschlagen" und die Kapsel der Ideen-Seite
 * (TCM-103, Befunde aus der Durchsicht von PR #279).
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class IdeenBlattSchliessenTest {
    @get:Rule val compose = createComposeRule()

    private val rueckfrage = "Eingaben verwerfen?"

    /** Das echte Blatt (ModalBottomSheet); [zu] zaehlt, wie oft es geschlossen wurde. */
    private fun blatt(senden: Einreichen, zu: () -> Unit) {
        var offen by mutableStateOf(true)
        compose.setContent {
            TcmTheme(dunkel = false) {
                if (offen) {
                    EinreichenBlatt(RueckmeldungsArt.IDEE, senden, { _, _ -> }) {
                        zu()
                        offen = false
                    }
                }
            }
        }
        compose.waitForIdle()
    }

    @Test
    fun zurueckMitEingabenFragtErst() {
        var zu = 0
        blatt({ _, _, _ -> Schreibergebnis.Ok("neu") }) { zu++ }
        compose.onNodeWithContentDescription("Titel").performTextInput("Flutlicht")
        compose.waitForIdle()
        Espresso.pressBack()
        compose.waitForIdle()
        assertEquals(0, zu)
        compose.onNodeWithText(rueckfrage).assertIsDisplayed()
        // "Weiter bearbeiten" laesst den Text stehen, "Verwerfen" schliesst.
        compose.onNodeWithText("Weiter bearbeiten").performClick()
        compose.waitForIdle()
        assertEquals(0, zu)
        compose.onNodeWithText("Flutlicht").assertExists()
        Espresso.pressBack()
        compose.waitForIdle()
        compose.onNodeWithText("Verwerfen").performClick()
        compose.waitForIdle()
        assertEquals(1, zu)
    }

    @Test
    fun zurueckOhneEingabenSchliesst() {
        var zu = 0
        blatt({ _, _, _ -> Schreibergebnis.Ok("neu") }) { zu++ }
        Espresso.pressBack()
        compose.waitForIdle()
        assertEquals(1, zu)
    }

    @Test
    fun zurueckWaehrendDesSendensTutNichts() {
        var zu = 0
        val antwort = CompletableDeferred<Schreibergebnis<String>>()
        blatt({ _, _, _ -> antwort.await() }) { zu++ }
        compose.onNodeWithContentDescription("Titel").performTextInput("Flutlicht")
        compose.onNodeWithText("Idee senden").performClick()
        compose.waitForIdle()
        Espresso.pressBack()
        compose.waitForIdle()
        assertEquals(0, zu)
        compose.onNodeWithText(rueckfrage).assertDoesNotExist()
        // Die Antwort kommt an und schliesst das Blatt wie gewohnt.
        antwort.complete(Schreibergebnis.Ok("neu"))
        compose.waitForIdle()
        compose.waitUntil(5_000) { zu > 0 }
        assertEquals(1, zu)
    }

    @Test
    fun kreuzWaehrendDesSendensTutNichts() {
        var zu = 0
        val antwort = CompletableDeferred<Schreibergebnis<String>>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                EinreichenBlattInhalt(RueckmeldungsArt.IDEE, { _, _, _ -> antwort.await() }, rememberBlatt({ _, _ -> }) { zu++ })
            }
        }
        compose.onNodeWithContentDescription("Titel").performTextInput("Flutlicht")
        compose.onNodeWithText("Idee senden").performClick()
        compose.waitForIdle()
        compose.onNodeWithContentDescription("Schließen").assertIsNotEnabled().performClick()
        compose.waitForIdle()
        assertEquals(0, zu)
        compose.onNodeWithText(rueckfrage).assertDoesNotExist()
        antwort.complete(Schreibergebnis.Ok("neu"))
        compose.waitForIdle()
        compose.waitUntil(5_000) { zu > 0 }
        assertEquals(1, zu)
    }

    /** Mit zwei Fingern kommt das ✕ noch im selben Bild wie "Idee senden" - bevor es gesperrt gezeichnet ist. */
    @Test
    fun kreuzGleichNachDemSendenTutNichts() {
        var zu = 0
        val antwort = CompletableDeferred<Schreibergebnis<String>>()
        blatt({ _, _, _ -> antwort.await() }) { zu++ }
        compose.onNodeWithContentDescription("Titel").performTextInput("Flutlicht")
        compose.waitForIdle()
        fun mitte(knoten: SemanticsNodeInteraction) = knoten.fetchSemanticsNode().boundsInRoot.center
        val senden = mitte(compose.onNodeWithText("Idee senden"))
        val kreuz = mitte(compose.onNodeWithContentDescription("Schließen"))
        compose.onNode(isRoot() and hasAnyDescendant(hasText("Idee senden"))).performTouchInput {
            down(0, senden)
            down(1, kreuz)
            advanceEventTime(200)
            up(0)
            advanceEventTime(2)
            up(1)
        }
        compose.waitForIdle()
        compose.onNodeWithText(rueckfrage).assertDoesNotExist()
        assertEquals(0, zu)
        antwort.complete(Schreibergebnis.Ok("neu"))
        compose.waitForIdle()
        compose.waitUntil(5_000) { zu > 0 }
        assertEquals(1, zu)
    }

    /** Verlaesst die Seite die Komposition, solange die Kapsel steht, kommt sie bei der Rueckkehr nicht noch einmal. */
    @Test
    fun kapselKommtNachRueckkehrNichtNochEinmal() {
        var meldung by mutableStateOf<Hinweis?>(null)
        var sichtbar by mutableStateOf(true)
        var abgehakt = 0
        compose.setContent {
            TcmTheme {
                if (sichtbar) {
                    val snackbar = remember { SnackbarHostState() }
                    Box(Modifier.fillMaxSize()) {
                        HinweisZeigen(meldung, snackbar) { h ->
                            abgehakt++
                            if (meldung == h) meldung = null
                        }
                        SnackbarHost(snackbar) { RueckmeldungAusSnackbar(it) }
                    }
                }
            }
        }
        val dank = Hinweis(true, "Danke für deine Idee!")
        compose.runOnIdle { meldung = dank }
        compose.waitForIdle()
        compose.onNodeWithText(dank.text).assertIsDisplayed()
        // Weg (etwa Tipp auf die Glocke) und zurueck, waehrend die Kapsel noch steht.
        compose.runOnIdle { sichtbar = false }
        compose.waitForIdle()
        compose.runOnIdle { sichtbar = true }
        compose.waitForIdle()
        assertEquals(1, abgehakt)
        assertNull(meldung)
        compose.onNodeWithText(dank.text).assertDoesNotExist()
    }
}
