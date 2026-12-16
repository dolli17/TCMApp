package de.tcmuckensturm.app.bildschirme.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.nachrichten.NachrichtenInhalt
import de.tcmuckensturm.app.bildschirme.nachrichten.NachrichtenZustand
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeZiel
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Bildschirmfotos von Home, Glocke und Neuigkeiten ohne Geraet und ohne Netz
 * (Robolectric + Roborazzi, Beispieldaten aus `Beispiele`). Home ist so hoch
 * gezeichnet, dass die ganze Seite aufs Bild passt.
 *
 * `./gradlew test` zeichnet nur; die PNGs nach apps/android/docs schreibt
 * `./gradlew :app:recordRoborazziLokalDebug`.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class HomeBildschirmfotoTest {
    @get:Rule val compose = createComposeRule()

    private val ziele = HomeZiele(zuPlaetze = {}, zuGetraenken = {}, zuVeranstaltung = {}, zuNachrichten = {})

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Composable
    private fun Home(inhalt: HomeInhalt?, ungelesen: Int = 2, laedt: Boolean = false) = HomeAnsicht(
        zustand = HomeZustand(inhalt = inhalt, laedt = laedt),
        ziele = ziele,
        nachladen = {},
        jetzt = Beispiele.jetzt,
        glocke = { GlockeKnopf(ungelesen) {} },
    )

    @Test
    @Config(qualifiers = "w412dp-h1800dp-xxhdpi")
    fun homeHell() = foto("home-hell", dunkel = false) { Home(Beispiele.voll) }

    @Test
    @Config(qualifiers = "w412dp-h1800dp-xxhdpi")
    fun homeDunkel() = foto("home-dunkel", dunkel = true) { Home(Beispiele.voll) }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun homeLeer() = foto("home-leer", dunkel = false) { Home(Beispiele.leer, ungelesen = 0) }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun homeFehler() = foto("home-fehler", dunkel = true) { Home(Beispiele.fehler, ungelesen = 12) }

    /** Schrift 200 %: nichts abgeschnitten, Schnellaktionen untereinander (U5). */
    @Test
    @Config(qualifiers = "w412dp-h3600dp-xxhdpi", fontScale = 2f)
    fun homeSchrift200() = foto("home-schrift-200", dunkel = false) { Home(Beispiele.voll) }

    /** Teil 22, N-h: Termine der Kinder mit Namen, Geschwister im selben Termin einmal. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun homeKinderHell() = foto("home-kinder-hell", dunkel = false) { Home(Beispiele.eltern) }

    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun homeKinderDunkel() = foto("home-kinder-dunkel", dunkel = true) { Home(Beispiele.eltern) }

    /** Z-i (Teil 23): je Kind hoechstens eine Zeile; Kais weitere Termine zaehlen in "weitere". */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun homeKinderVieleHell() = foto("home-kinder-viele-hell", dunkel = false) { Home(Beispiele.elternViel) }

    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun homeKinderVieleDunkel() = foto("home-kinder-viele-dunkel", dunkel = true) { Home(Beispiele.elternViel) }

    /** TCM-97: ohne Mitgliedschaft keine roten Karten, sondern ein ruhiger Hinweis. */
    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun homeOhneMitgliedschaft() {
        foto("home-ohne-mitgliedschaft", dunkel = false) { Home(Beispiele.ohneMitgliedschaft, ungelesen = 0) }
        compose.onNodeWithText(NurMitglieder.HOME).assertExists()
        compose.onNodeWithText("Jetzt frei").assertDoesNotExist()
        compose.onNodeWithText("Offene Spiele").assertDoesNotExist()
        compose.onNodeWithText("Platz buchen").assertDoesNotExist()
        compose.onNodeWithText("Noch einmal").assertDoesNotExist()
    }

    /** TCM-97: ein Elternteil ohne Mitgliedschaft sieht die Termine seiner Kinder. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun homeElternteilOhneMitgliedschaft() {
        foto("home-elternteil-ohne-mitgliedschaft", dunkel = false) { Home(Beispiele.elternteilOhneMitgliedschaft, ungelesen = 0) }
        compose.onNodeWithText(NurMitglieder.HOME).assertExists()
        compose.onAllNodes(hasContentDescription("Termin von Kai", substring = true)).assertCountEquals(2)
        compose.onNodeWithText("Offene Spiele").assertDoesNotExist()
    }

    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun jeKindEineZeile() {
        compose.setContent { TcmTheme(dunkel = false) { Home(Beispiele.elternViel) } }
        // Karte: Kais k1; Zeilen: Kais k2 und Linas l1; k3, k4 und Max' eigene b1, b2 zaehlen in "weitere".
        compose.onAllNodes(hasContentDescription("Termin von Kai:", substring = true)).assertCountEquals(2)
        compose.onAllNodes(hasContentDescription("Termin von Lina:", substring = true)).assertCountEquals(1)
        compose.onNodeWithText(HomeLogik.weitereTermine(4), substring = true).assertExists()
    }

    /** Ein Tipp auf einen Termin eines Kindes oeffnet Meine Spiele bzw. die Veranstaltung, diese mit „Für“ auf dem Kind. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun tippWechseltAufKind() {
        val gewechselt = mutableListOf<String>()
        var spiele = 0
        var veranstaltung = 0
        compose.setContent {
            TcmTheme(dunkel = false) {
                HomeAnsicht(
                    zustand = HomeZustand(inhalt = Beispiele.eltern, laedt = false),
                    ziele = HomeZiele(
                        zuPlaetze = { if (it is PlaetzeZiel.Spiele) spiele++ },
                        zuGetraenken = {},
                        zuVeranstaltung = { veranstaltung++ },
                        zuNachrichten = {},
                        wechselZu = { gewechselt += it.id },
                    ),
                    nachladen = {},
                    jetzt = Beispiele.jetzt,
                    glocke = {},
                )
            }
        }
        compose.onNode(hasContentDescription("Termin von Kai:", substring = true)).performClick()
        compose.onNode(hasContentDescription("Termin von Kai, Lina:", substring = true)).performClick()
        compose.onNode(hasContentDescription("Veranstaltung von Kai (Warteliste), Lina", substring = true)).performClick()
        // Nur die Veranstaltung waehlt „Für“ im Verein; Spiele zeigen die Plaetze ohnehin.
        assertEquals(listOf("kai"), gewechselt)
        assertEquals(2, spiele)
        assertEquals(1, veranstaltung)
    }

    /** Ist ein Kind bei der Veranstaltung des Vereins dabei, stellt auch diese Karte den Umschalter um. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun vereinskarteMitKindWechselt() {
        val gewechselt = mutableListOf<String>()
        val geoeffnet = mutableListOf<String>()
        val e = Beispiele.eltern
        val inhalt = e.copy(vertreten = listOf(e.vertreten[1].copy(events = listOf(Beispiele.events[0].copy(meinStand = "angemeldet")))))
        compose.setContent {
            TcmTheme(dunkel = false) {
                HomeAnsicht(
                    zustand = HomeZustand(inhalt = inhalt, laedt = false),
                    ziele = HomeZiele(
                        zuPlaetze = {}, zuGetraenken = {}, zuVeranstaltung = { geoeffnet += it }, zuNachrichten = {},
                        wechselZu = { gewechselt += it.id },
                    ),
                    nachladen = {},
                    jetzt = Beispiele.jetzt,
                    glocke = {},
                )
            }
        }
        compose.onNode(hasContentDescription("Demnächst im Verein: ", substring = true)).performClick()
        assertEquals(listOf("lina"), gewechselt)
        assertEquals(listOf("e1"), geoeffnet)
    }

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun homeLaedt() = foto("home-laedt", dunkel = false) { Home(null, ungelesen = 0, laedt = true) }

    @Composable
    private fun Neuigkeiten(alleGesehen: Boolean = false) = NachrichtenInhalt(
        zustand = NachrichtenZustand(nachrichten = Beispiele.nachrichten, laedt = false, alleGesehen = alleGesehen),
        zurueck = {},
        nachladen = {},
        alleGelesen = {},
        zuVeranstaltung = {},
        jetzt = Beispiele.jetzt,
    )

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun neuigkeitenHell() = foto("neuigkeiten-hell", dunkel = false) { Neuigkeiten() }

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun neuigkeitenDunkel() = foto("neuigkeiten-dunkel", dunkel = true) { Neuigkeiten() }

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun neuigkeitenLeer() = foto("neuigkeiten-leer", dunkel = false) {
        NachrichtenInhalt(NachrichtenZustand(nachrichten = emptyList(), laedt = false), {}, {}, {}, {}, Beispiele.jetzt)
    }

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun neuigkeitenLaedt() = foto("neuigkeiten-laedt", dunkel = false) {
        NachrichtenInhalt(NachrichtenZustand(), {}, {}, {}, {}, Beispiele.jetzt)
    }

    @Test
    @Config(qualifiers = "w412dp-h915dp-xxhdpi")
    fun neuigkeitenFehler() = foto("neuigkeiten-fehler", dunkel = true) {
        NachrichtenInhalt(
            NachrichtenZustand(fehler = "Keine Verbindung zum Server.", laedt = false),
            {}, {}, {}, {}, Beispiele.jetzt,
        )
    }
}
