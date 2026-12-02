package de.tcmuckensturm.app.bildschirme

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Die Formularzeilen tun, was sie zeigen: tippen, waehlen, schalten, uebernehmen. */
@RunWith(AndroidJUnit4::class)
class FormularVerhaltenTest {
    @get:Rule val compose = createComposeRule()

    private fun zustand(wert: String) = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, wert)

    @Test
    fun feldZeileNimmtEingabeUndMeldetFehler() {
        var text by mutableStateOf("")
        compose.setContent {
            TcmTheme { Gruppe { FeldZeile("PLZ", text, { text = it }, erste = true, fehler = "Die PLZ hat fünf Ziffern.") } }
        }
        compose.onNodeWithContentDescription("PLZ").performTextInput("70372")
        assertEquals("70372", text)
        compose.onNodeWithContentDescription("PLZ")
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.Error, "Die PLZ hat fünf Ziffern."))
        compose.onNodeWithText("Die PLZ hat fünf Ziffern.").assertExists()
    }

    @Test
    fun auswahlZeileOeffnetMenueUndWaehlt() {
        var tag by mutableStateOf(2)
        compose.setContent {
            TcmTheme { Gruppe { AuswahlZeile("Wochentag", listOf(2 to "Dienstag", 3 to "Mittwoch"), tag, { tag = it }, erste = true) } }
        }
        compose.onNodeWithContentDescription("Wochentag").assert(zustand("Dienstag")).performClick()
        compose.onNodeWithText("Mittwoch").performClick()
        assertEquals(3, tag)
        compose.onNodeWithContentDescription("Wochentag").assert(zustand("Mittwoch"))
    }

    @Test
    fun hakenZeileMehrfachSchaltetUm() {
        var gewaehlt by mutableStateOf(setOf("p1"))
        compose.setContent {
            TcmTheme {
                Gruppe {
                    for ((i, p) in listOf("p1", "p2").withIndex()) {
                        HakenZeile(p, p in gewaehlt, { gewaehlt = if (p in gewaehlt) gewaehlt - p else gewaehlt + p }, erste = i == 0, mehrfach = true)
                    }
                }
            }
        }
        compose.onNodeWithText("p1").assert(SemanticsMatcher.expectValue(SemanticsProperties.ToggleableState, ToggleableState.On))
        compose.onNodeWithText("p2").performClick()
        assertEquals(setOf("p1", "p2"), gewaehlt)
    }

    @Test
    fun hakenZeileEinfachIstAusgewaehlt() {
        compose.setContent { TcmTheme { Gruppe { HakenZeile("Alle", true, {}, erste = true) } } }
        compose.onNodeWithText("Alle").assertIsSelected()
    }

    @Test
    fun schalterZeileSchaltetMitDerGanzenZeile() {
        var an by mutableStateOf(false)
        compose.setContent { TcmTheme { Gruppe { SchalterZeile("Mitspieler gesucht", an, { an = it }, erste = true) } } }
        compose.onNodeWithText("Mitspieler gesucht").performClick()
        assertEquals(true, an)
    }

    @Test
    fun datumZeileUebernimmtDenTag() {
        var tag by mutableStateOf("18.11.2026")
        compose.setContent { TcmTheme { Gruppe { DatumZeile("Tag", tag, { tag = it }, erste = true) } } }
        compose.onNodeWithContentDescription("Tag").assert(zustand("18.11.2026")).performClick()
        compose.onNodeWithText("Übernehmen").performClick()
        // Der Kalender rechnet in UTC-Millis; der Tag darf dabei nicht verrutschen.
        assertEquals("18.11.2026", tag)
    }

    @Test
    fun zeitZeileUebernimmtDieUhrzeit() {
        var zeit by mutableStateOf("18:30")
        compose.setContent { TcmTheme { Gruppe { ZeitZeile("Von", zeit, { zeit = it }, erste = true) } } }
        compose.onNodeWithContentDescription("Von").assert(zustand("18:30 Uhr")).performClick()
        compose.onNodeWithText("Übernehmen").performClick()
        assertEquals("18:30", zeit)
    }
}
