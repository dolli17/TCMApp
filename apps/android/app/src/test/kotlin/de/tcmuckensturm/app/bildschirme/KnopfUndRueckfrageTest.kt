package de.tcmuckensturm.app.bildschirme

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Schrift
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Knoepfe, Rueckfrage und Rueckmeldung im iOS-Stil (docs/design/ios-stil.md,
 * Abschnitt 2 und 6, TCM-59): Systemschrift statt Space Grotesk, Knopf so
 * breit wie der Text, Rueckfrage als Aktionsblatt, Rueckmeldung als Kapsel
 * ohne Schliessen-Kreuz. Die Fotos schreibt `recordRoborazziLokalDebug`.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class KnopfUndRueckfrageTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun knoepfeStehenInDerSystemschrift() {
        for (stufe in listOf(Knopfstufe.HAUPT, Knopfstufe.ZWEIT, Knopfstufe.GEFAHR)) {
            val s = knopfSchrift(stufe, Knopfgroesse.NORMAL, eng = false)
            assertEquals(FontFamily.Default, s.fontFamily)
            assertEquals(17.sp, s.fontSize)
            assertEquals(Schrift.gewichtHalbfett, s.fontWeight)
        }
        assertEquals(15.sp, knopfSchrift(Knopfstufe.ZWEIT, Knopfgroesse.KLEIN, eng = false).fontSize)
        // Leise wie LeiserVerweis in iOS: 15/500.
        val leise = knopfSchrift(Knopfstufe.LEISE, Knopfgroesse.NORMAL, eng = false)
        assertEquals(FontFamily.Default, leise.fontFamily)
        assertEquals(15.sp, leise.fontSize)
        assertEquals(Schrift.gewichtMittel, leise.fontWeight)
    }

    @Test
    fun knopfIstOhneAngabeSoBreitWieDerText() {
        compose.setContent {
            TcmTheme(dunkel = false) {
                Box(Modifier.width(400.dp).testTag("rahmen")) {
                    Knopf("Ok", Modifier.testTag("knopf"), stufe = Knopfstufe.HAUPT) {}
                }
            }
        }
        val rahmen = compose.onNodeWithTag("rahmen").getBoundsInRoot()
        val knopf = compose.onNodeWithTag("knopf").getBoundsInRoot()
        assertTrue((knopf.right - knopf.left) < (rahmen.right - rahmen.left))
        assertTrue((knopf.bottom - knopf.top) >= 50.dp)
    }

    @Test
    fun rueckfrageBestaetigtOderBrichtAb() {
        var bestaetigt = 0
        var abgebrochen = 0
        compose.setContent {
            TcmTheme(dunkel = false) {
                RueckfrageInhalt(
                    titel = "Wirklich abmelden?",
                    aktion = "Abmelden",
                    bestaetigen = { bestaetigt++ },
                    abbrechen = { abgebrochen++ },
                )
            }
        }
        compose.onNodeWithText("Wirklich abmelden?").assertIsDisplayed()
        compose.onNodeWithText("Abmelden").assertHasClickAction().performClick()
        compose.onNodeWithText("Abbrechen").assertHasClickAction().performClick()
        assertEquals(1, bestaetigt)
        assertEquals(1, abgebrochen)
    }

    @Test
    fun rueckmeldungHatKeinKreuzUndSchliesstBeimAntippen() {
        var zu = 0
        compose.setContent {
            TcmTheme(dunkel = false) { Rueckmeldung("Gespeichert.", ok = true) { zu++ } }
        }
        compose.onNodeWithContentDescription("Schließen").assertDoesNotExist()
        compose.onNodeWithText("Gespeichert.").performClick()
        assertEquals(1, zu)
    }

    /** Der laengste Grund bei grosser Schrift ueber der Tastatur: Die Meldung bleibt im Fenster und laesst sich bis zum Ende scrollen. */
    @Test
    fun langeMeldungScrolltStattAbgeschnittenZuWerden() {
        val snackbar = SnackbarHostState()
        compose.setContent {
            LaunchedEffect(Unit) { snackbar.showSnackbar(RueckmeldungVisuals(PasswortTexte.PASSWORT_OFFEN, ok = false)) }
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, 2f)) {
                TcmTheme(dunkel = false) {
                    Box(Modifier.size(360.dp, 180.dp).testTag("fenster"), contentAlignment = Alignment.BottomCenter) {
                        SnackbarHost(snackbar) { RueckmeldungAusSnackbar(it) }
                    }
                }
            }
        }
        val fenster = compose.onNodeWithTag("fenster").getBoundsInRoot()
        val text = compose.onNodeWithText(PasswortTexte.PASSWORT_OFFEN, useUnmergedTree = true)
        val meldung = compose.onNodeWithText(PasswortTexte.PASSWORT_OFFEN).getUnclippedBoundsInRoot()
        assertTrue("bleibt im Fenster", meldung.top >= fenster.top && meldung.bottom <= fenster.bottom)
        text.performTouchInput { repeat(5) { swipeUp() } }
        val zeilen = mutableListOf<TextLayoutResult>().also { text.fetchSemanticsNode().config[SemanticsActions.GetTextLayoutResult].action!!(it) }.single()
        val ende = text.fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange]
        assertTrue("mehr Zeilen, als hineinpassen", zeilen.lineCount > 5 && ende.maxValue() > 0f)
        assertEquals("am Ende angekommen", ende.maxValue(), ende.value(), 0f)
    }

    @Composable
    private fun Muster() {
        Column(
            Modifier.fillMaxWidth().background(TcmTheme.farben.gruppenGrund).padding(vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Hauptknopf("Speichern") {}
                Zweitknopf("Getränk eintragen") {}
                LeiserKnopf("Doch nicht") {}
                LeiserKnopf("Austreten", rot = true) {}
                Hauptknopf("Gesperrt", gesperrt = true) {}
                Knopf("Mitspielen", groesse = Knopfgroesse.KLEIN) {}
                Hinweis("Bitte eine gültige E-Mail eingeben.")
                Hinweis("Dein Passwort ist gesetzt.", ok = true)
            }
            Rueckmeldung("Gespeichert.", ok = true)
            Rueckmeldung("Das hat nicht geklappt.", ok = false)
            RueckfrageInhalt(
                titel = "Serie beenden?",
                nachricht = "Vergangene Termine bleiben stehen, die künftigen werden abgesagt.",
                aktion = "3 Termine absagen",
                abbrechenText = "Doch nicht",
                bestaetigen = {},
                abbrechen = {},
            )
        }
    }

    private fun foto(name: String, dunkel: Boolean) {
        compose.setContent { TcmTheme(dunkel = dunkel) { Muster() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Test
    fun knoepfeHell() = foto("knoepfe-hell", dunkel = false)

    @Test
    fun knoepfeDunkel() = foto("knoepfe-dunkel", dunkel = true)
}
