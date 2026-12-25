package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.anmeldung.AnmeldeFeld
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Der Feldname gleitet, der Kasten bleibt stehen (docs/design/bewegung.md, Abschnitt 1 und 5). */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h800dp-xxhdpi")
class FeldBewegungTest {
    @get:Rule val compose = createComposeRule()

    private var wert by mutableStateOf("")

    /** Das gepruefte Feld und darunter ein zweites, das den Fokus uebernehmen kann. */
    private fun zeige(feld: @Composable (Modifier) -> Unit = { RahmenFeld("Vorname", wert, { wert = it }, it) }) {
        compose.setContent {
            TcmTheme(dunkel = false) {
                Column {
                    feld(Modifier.testTag("kasten"))
                    AnmeldeFeld("Anderes", TextFieldState("x"), ContentType.Username)
                }
            }
        }
    }

    /** Wo der Name gezeichnet wird, auch wo ihn der Kasten abschneiden wuerde. */
    private fun name(): Rect = compose.onAllNodesWithTag(FELDNAME, useUnmergedTree = true)[0].fetchSemanticsNode()
        .layoutInfo.coordinates.let { it.findRootCoordinates().localBoundingBoxOf(it, clipBounds = false) }

    private fun kasten(): Rect = compose.onNodeWithTag("kasten").fetchSemanticsNode().boundsInRoot

    private fun haltAn() {
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    /** Die Lage des Namens in jedem der naechsten Bilder. */
    private fun bilder(anzahl: Int) = List(anzahl) {
        compose.mainClock.advanceTimeByFrame()
        name()
    }

    @Test
    fun nameGleitetHochUndLeerWiederZurueck() {
        zeige()
        haltAn()
        val ruhe = name()
        val hoehe = kasten()
        assertEquals("gross in der Mitte", hoehe.center.y, ruhe.center.y, 1f)

        compose.onNodeWithContentDescription("Vorname").performClick()
        warte(64)
        val unterwegs = name()
        assertEquals(hoehe, kasten())
        warte(300)
        val oben = name()
        assertEquals(hoehe, kasten())
        assertEquals("klein wie caption zu body", 12f / 17f, oben.height / ruhe.height, 0.03f)
        assertTrue("$oben < $unterwegs < $ruhe", unterwegs.height > oben.height && unterwegs.height < ruhe.height)
        assertTrue("$oben < $unterwegs < $ruhe", unterwegs.center.y > oben.center.y && unterwegs.center.y < ruhe.center.y)

        compose.onNodeWithContentDescription("Anderes").performClick()
        warte(400)
        assertEquals(ruhe, name())
        assertEquals(hoehe, kasten())
    }

    @Test
    fun tippenGehtAbDemErstenMoment() {
        zeige()
        haltAn()
        compose.onNodeWithContentDescription("Vorname").performClick()
        compose.onNodeWithContentDescription("Vorname").performTextInput("No")
        assertEquals("No", wert)
        warte(400)
        val oben = name()
        // Geloescht bleibt der Name oben, solange das Feld aktiv ist.
        compose.onNodeWithContentDescription("Vorname").performTextClearance()
        warte(400)
        assertEquals("", wert)
        assertEquals(oben, name())
    }

    /** Vorbelegt, Autofill, Passwortmanager: Der Wert kommt ohne Tippen, der Name steht sofort klein oben. */
    @Test
    fun wertOhneFokusStehtSofortOben() {
        val email = TextFieldState()
        zeige { AnmeldeFeld("E-Mail", email, ContentType.EmailAddress, it) }
        haltAn()
        val ruhe = name()
        compose.runOnUiThread { email.setTextAndPlaceCursorAtEnd("nora@tcm.local") }
        val lagen = bilder(20)
        val oben = lagen.last()
        assertEquals("nur gross und klein, nichts dazwischen", listOf(ruhe, oben), (listOf(ruhe) + lagen).distinct())
        assertEquals(12f / 17f, oben.height / ruhe.height, 0.03f)
        assertTrue(lagen.indexOf(oben) <= 2)
        // Danach angetippt bewegt sich nichts mehr.
        compose.onNodeWithContentDescription("E-Mail").performClick()
        assertEquals(listOf(oben), bilder(20).distinct())
    }

    @Test
    fun gesperrtStehtDerNameKleinOben() {
        zeige { RahmenFeld("Vorname", "", {}, it, gesperrt = true) }
        val leer = name()
        assertTrue(leer.center.y < kasten().center.y - leer.height / 4)
        compose.onNodeWithContentDescription("Vorname").assertIsNotEnabled()
    }

    /** "Animationen entfernen": kein Gleiten. Der Name blendet aus und oben wieder ein; Zwischenlagen gibt es nicht. */
    @Test
    fun ohneAnimationenKeineZwischenlage() {
        Settings.Global.putFloat(
            ApplicationProvider.getApplicationContext<Context>().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f,
        )
        zeige()
        haltAn()
        val ruhe = name()
        compose.onNodeWithContentDescription("Vorname").performClick()
        val lagen = bilder(20)
        assertEquals(listOf(ruhe, lagen.last()), lagen.distinct())
        assertEquals(12f / 17f, lagen.last().height / ruhe.height, 0.03f)
        // Der Wechsel liegt in der Mitte der 120 ms, nicht am Anfang: Es wird uebergeblendet.
        assertTrue("Wechsel im Bild ${lagen.indexOf(lagen.last())}", lagen.indexOf(lagen.last()) in 3..6)
    }

    /** Name genau einmal, dann Wert, Hinweis und Fehler. */
    @Test
    fun talkBackHoertDenNamenEinmal() {
        wert = "Mutter"
        zeige { RahmenFeld("Verhältnis", wert, {}, it, hinweis = "z. B. Mutter, Partner", fehler = "Bitte angeben.") }
        val feld = compose.onNodeWithContentDescription("Verhältnis")
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.Error, "Bitte angeben."))
            .fetchSemanticsNode().config
        assertEquals(listOf("Verhältnis"), feld.getOrNull(SemanticsProperties.ContentDescription))
        assertEquals(null, feld.getOrNull(SemanticsProperties.Text))
        assertEquals("Mutter", feld[SemanticsProperties.EditableText].text)
        compose.onNodeWithText("Verhältnis", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithText("z. B. Mutter, Partner").assertExists()
        compose.onNodeWithText("Bitte angeben.").assertExists()
    }

    @Test
    fun augeNimmtDenFokusNicht() {
        val passwort = TextFieldState()
        zeige { AnmeldeFeld("Passwort", passwort, ContentType.Password, it, passwort = true) }
        compose.onNodeWithContentDescription("Passwort").performClick()
        compose.onNodeWithContentDescription("Passwort").performTextInput("geheim")
        compose.onNodeWithContentDescription("Passwort anzeigen").performClick()
        compose.onNodeWithContentDescription("Passwort").assertIsFocused().performTextInput("123")
        assertEquals("geheim123", passwort.text.toString())
    }

    /** Grosse Schrift: Der Kasten waechst mit, ein langer Name bleibt in einem schmalen Feld ganz zu sehen. */
    @Test
    fun grosseSchriftBleibtImKasten() {
        zeige {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale = 2f)) {
                RahmenFeld("Straße und Hausnummer", wert, { wert = it }, it.width(200.dp))
            }
        }
        haltAn()
        val hoehe = kasten()
        fun drin(r: Rect) = r.left >= hoehe.left && r.top >= hoehe.top && r.right <= hoehe.right && r.bottom <= hoehe.bottom
        assertTrue("${name()} in $hoehe", drin(name()))
        compose.onNodeWithContentDescription("Straße und Hausnummer").performClick()
        compose.onNodeWithContentDescription("Straße und Hausnummer").performTextInput("Teststraße 1")
        warte(400)
        assertTrue("${name()} in $hoehe", drin(name()))
        assertEquals(hoehe, kasten())
    }
}
