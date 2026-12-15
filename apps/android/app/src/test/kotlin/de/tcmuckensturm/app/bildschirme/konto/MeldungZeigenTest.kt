package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Die Meldung des Kontos als Kapsel (TCM-103). Im Emulator erschien der Dank
 * nach "Fehler melden" nie: das Abhaken der Meldung brach die Snackbar ab.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class MeldungZeigenTest {
    @get:Rule val compose = createComposeRule()

    private val dank = "Danke, dein Fehler ist beim Vorstand angekommen."

    @Test
    fun dankBleibtStehenObwohlDieMeldungAbgehaktIst() {
        var meldung by mutableStateOf<String?>(null)
        var abgehakt = 0
        val snackbar = SnackbarHostState()
        compose.setContent {
            TcmTheme {
                Box(Modifier.fillMaxSize()) {
                    MeldungZeigen(meldung, aktiv = true, snackbar = snackbar) {
                        abgehakt++
                        meldung = null
                    }
                    SnackbarHost(snackbar) { RueckmeldungAusSnackbar(it) }
                }
            }
        }
        compose.runOnIdle { meldung = dank }
        compose.waitForIdle()
        assertEquals(1, abgehakt)
        assertNull(meldung)
        compose.onNodeWithText(dank).assertIsDisplayed()
    }

    @Test
    fun unterEinemFormularWartetDieMeldung() {
        var meldung by mutableStateOf<String?>("Gespeichert.")
        var aktiv by mutableStateOf(false)
        val snackbar = SnackbarHostState()
        compose.setContent {
            TcmTheme {
                Box(Modifier.fillMaxSize()) {
                    MeldungZeigen(meldung, aktiv = aktiv, snackbar = snackbar) { meldung = null }
                    SnackbarHost(snackbar) { RueckmeldungAusSnackbar(it) }
                }
            }
        }
        compose.waitForIdle()
        assertEquals("Gespeichert.", meldung)
        assertNull(snackbar.currentSnackbarData)
        compose.runOnIdle { aktiv = true }
        compose.waitForIdle()
        compose.onNodeWithText("Gespeichert.").assertIsDisplayed()
    }
}
