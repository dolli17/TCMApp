package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.Testsitzung
import de.tcmuckensturm.app.start.bis
import de.tcmuckensturm.app.start.zeigt
import de.tcmuckensturm.app.theme.TcmTheme
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Der ganze Bildschirm am nachgebauten Server: Die Aktion kommt an, ihre Antwort geht verloren. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1600dp-xxhdpi")
class VeranstaltungOhneAntwortTest {
    @get:Rule val compose = createComposeRule()

    private val test = Testsitzung()
    @Volatile private var meinStand: String? = null
    private val geschrieben = CopyOnWriteArrayList<String>()

    @Before
    fun server() {
        test.server.rpc("veranstaltungen_fuer_mich") {
            Antwort(
                200,
                """[{"id":"e1","art":"termin","stand":"veroeffentlicht","titel":"Mitgliederabend","beginn":"2099-06-01T17:00:00Z",""" +
                    """"mit_anmeldung":true,"mein_stand":${meinStand?.let { "\"$it\"" }}}]""",
            )
        }
        test.server.rpc("mein_wartelistenplatz", "null")
        test.server.rpc("veranstaltung_anmelden") {
            geschrieben += "anmelden"
            meinStand = "angemeldet"
            throw IOException("Verbindung abgerissen")
        }
        test.server.rpc("veranstaltung_abmelden") {
            geschrieben += "abmelden"
            meinStand = "abgemeldet"
            throw IOException("Verbindung abgerissen")
        }
    }

    @After fun ende() = test.schliessen()

    private fun oeffne() = compose.setContent {
        CompositionLocalProvider(LocalSitzung provides test.sitzung) { TcmTheme(dunkel = false) { VeranstaltungBildschirm("e1") {} } }
    }

    private fun tippe(name: String) {
        compose.bis("Knopf „$name“") { compose.onAllNodes(hasText(name) and hasClickAction()).fetchSemanticsNodes().size == 1 }
        compose.onNode(hasText(name) and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
        val imBlatt = hasText(name) and hasClickAction() and hasAnyAncestor(isDialog())
        compose.bis("Blatt mit „$name“") { compose.onAllNodes(imBlatt).fetchSemanticsNodes().size == 1 }
        compose.onNode(imBlatt).performSemanticsAction(SemanticsActions.OnClick)
    }

    @Test
    fun anmelden() {
        oeffne()
        tippe("Anmelden")
        compose.bis("Blatt zu") { compose.onAllNodes(isDialog()).fetchSemanticsNodes().isEmpty() }
        assertTrue(compose.zeigt("Du bist angemeldet"))
        assertFalse(compose.zeigt("Keine Antwort", teil = true))
        assertEquals(listOf("anmelden"), geschrieben)
    }

    @Test
    fun abmelden() {
        meinStand = "angemeldet"
        oeffne()
        tippe("Abmelden")
        compose.bis("abgemeldet") { compose.zeigt("Anmelden") }
        assertFalse(compose.zeigt("Keine Antwort", teil = true))
        assertEquals(listOf("abmelden"), geschrieben)
    }
}
