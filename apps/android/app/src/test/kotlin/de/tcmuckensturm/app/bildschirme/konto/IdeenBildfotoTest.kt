package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.daten.Idee
import de.tcmuckensturm.app.daten.IdeenSortierung
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Beispieldaten fuer die Ideen - erfunden, ohne Netz. */
object IdeenBeispiel {
    val ideen = listOf(
        Idee(
            "a", "Warteliste für ausgebuchte Plätze",
            "Wenn abends alles belegt ist, möchte ich Bescheid bekommen, sobald jemand storniert.",
            "2026-12-11T18:30:00+00:00", 24, meineStimme = false, istEigene = false,
        ),
        Idee(
            "b", "Getränke per QR-Code am Kühlschrank",
            "Code scannen, statt das Getränk in der App zu suchen.",
            "2026-12-07T10:00:00+00:00", 18, meineStimme = true, istEigene = false,
        ),
        Idee("c", "Flutlicht-Plätze kennzeichnen", null, "2026-12-13T09:00:00+00:00", 3, meineStimme = true, istEigene = true),
    )
}

/**
 * Bildschirmfotos der Ideen (TCM-103) ohne Geraet, hell und dunkel, dazu
 * das Verhalten von Herz, Blatt und der Gruppe "App" im Konto. Das Blatt
 * zeichnet der Test ohne das Bottom Sheet drumherum.
 * `./gradlew :app:recordRoborazziLokalDebug` schreibt die PNGs nach apps/android/docs.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class IdeenBildfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    @Composable
    private fun Liste(
        zustand: IdeenZustand = IdeenZustand(ideen = IdeenBeispiel.ideen),
        stimme: (String) -> Unit = {},
        vorschlagen: () -> Unit = {},
        sortieren: (IdeenSortierung) -> Unit = {},
    ) = IdeenAnsicht(
        zustand = zustand,
        zurueck = {},
        sortieren = sortieren,
        stimme = stimme,
        vorschlagen = vorschlagen,
        erneut = {},
        glocke = { GlockeKnopf(2) {} },
    )

    private val nichtsSenden: Einreichen = { _, _, _ -> Schreibergebnis.Ok("x") }

    @Test
    fun ideenHell() = foto("ideen-hell", dunkel = false) { Liste() }

    @Test
    fun ideenDunkel() = foto("ideen-dunkel", dunkel = true) { Liste() }

    @Test
    fun ideenLeer() = foto("ideen-leer-hell", dunkel = false) { Liste(IdeenZustand(ideen = emptyList())) }

    @Test
    fun ideenFehler() = foto("ideen-fehler-hell", dunkel = false) {
        Liste(IdeenZustand(fehler = "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut."))
    }

    @Test
    fun blattIdeeHell() = foto("ideen-blatt-hell", dunkel = false) { EinreichenBlattInhalt(RueckmeldungsArt.IDEE, nichtsSenden, {}, {}) }

    @Test
    fun blattFehlerDunkel() = foto("ideen-blatt-fehler-dunkel", dunkel = true) {
        EinreichenBlattInhalt(RueckmeldungsArt.FEHLER, nichtsSenden, {}, {})
    }

    /** Die Herz-Kapsel ist umschaltbar, nennt Zustand und Zahl und meldet den Tipp mit der Kennung. */
    @Test
    fun herzKapsel() {
        val getippt = mutableListOf<String>()
        compose.setContent { TcmTheme(dunkel = false) { Liste(stimme = { getippt += it }) } }
        compose.onNodeWithContentDescription("Keine Stimme von dir, 24 Herzen").assertIsOff().performClick()
        compose.onNodeWithContentDescription("Deine Stimme gegeben, 18 Herzen").assertIsOn().performClick()
        assertEquals(listOf("a", "b"), getippt)
        // Die eigene Idee traegt die Marke statt des Datums, die anderen das Datum.
        compose.onNodeWithText("Deine Idee").assertExists()
        compose.onNodeWithText("11.12.2026").assertExists()
        compose.onNodeWithText("13.12.2026").assertDoesNotExist()
    }

    @Test
    fun leerFuehrtZumVorschlagen() {
        var vorschlagen = 0
        compose.setContent { TcmTheme(dunkel = false) { Liste(IdeenZustand(ideen = emptyList()), vorschlagen = { vorschlagen++ }) } }
        compose.onNodeWithText(IdeenLogik.LEER).assertExists()
        compose.onAllNodes(hasText(IdeenLogik.VORSCHLAGEN))[0].performClick()
        compose.onAllNodes(hasText(IdeenLogik.VORSCHLAGEN))[1].performClick()
        assertEquals(2, vorschlagen)
    }

    /** Wie iOS und Web: sichtbar "Beschreibung (freiwillig)", der Vorleser sagt "Beschreibung" (wie "Bemerkung" im Anmeldeblatt). */
    @Test
    fun beschreibungIstFreiwillig() {
        compose.setContent { TcmTheme(dunkel = false) { EinreichenBlattInhalt(RueckmeldungsArt.IDEE, nichtsSenden, {}, {}) } }
        compose.onNodeWithText("Beschreibung (freiwillig)", useUnmergedTree = true).assertExists()
        compose.onNodeWithContentDescription("Beschreibung").assertExists()
    }

    /** Titel und Knopf folgen dem Segment; ohne Titel ist der Knopf gesperrt; ein Fehler der Datenbank bleibt im Blatt. */
    @Test
    fun blattBedienen() {
        val gesendet = mutableListOf<Triple<RueckmeldungsArt, String, String?>>()
        val fertig = mutableListOf<RueckmeldungsArt>()
        var zu = 0
        var antwort: Schreibergebnis<String> = Schreibergebnis.Fehler("Der Titel braucht mindestens 3 Zeichen.")
        compose.setContent {
            TcmTheme(dunkel = false) {
                EinreichenBlattInhalt(
                    RueckmeldungsArt.IDEE,
                    { art, titel, beschreibung ->
                        gesendet += Triple(art, titel, beschreibung)
                        antwort
                    },
                    { fertig += it },
                    { zu++ },
                )
            }
        }
        compose.onNodeWithText("Idee senden").assertIsNotEnabled()
        compose.onNodeWithContentDescription("Titel").performTextInput("ab")
        compose.onNodeWithText("Idee senden").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Der Titel braucht mindestens 3 Zeichen.").assertExists()
        assertEquals(0, zu)
        // Auf "Fehler": Titel und Knopf wechseln, der Text bleibt.
        compose.onNodeWithText("Fehler").performClick()
        compose.onNodeWithText("Fehler melden").assertExists()
        antwort = Schreibergebnis.Ok("neu")
        compose.onNodeWithContentDescription("Beschreibung").performTextInput("Beim Buchen")
        compose.onNodeWithText("Fehler senden").performClick()
        compose.waitForIdle()
        assertEquals(
            listOf(
                Triple(RueckmeldungsArt.IDEE, "ab", null),
                Triple(RueckmeldungsArt.FEHLER, "ab", "Beim Buchen"),
            ),
            gesendet,
        )
        assertEquals(listOf(RueckmeldungsArt.FEHLER), fertig)
        assertEquals(1, zu)
    }

    @Composable
    private fun Konto(eigenes: Boolean, wege: KontoWege = KontoWege(), fehlerMelden: () -> Unit = {}) = KontoAnsicht(
        zustand = KontoZustand(inhalt = KontoBeispiel.inhalt, laedt = false),
        erscheinungsbild = Erscheinungsbild.SYSTEM,
        datenschutz = "https://dev.tennisclub-muckensturm.de/datenschutz",
        impressum = "https://dev.tennisclub-muckensturm.de/impressum",
        oeffnen = {},
        erneut = {},
        erscheinungsbildWaehlen = {},
        link = {},
        abmelden = {},
        jetzt = KontoBeispiel.jetzt,
        wege = wege,
        eigenes = eigenes,
        fehlerMelden = fehlerMelden,
    )

    /** Gruppe "App" im eigenen Konto zwischen "Persönlich" und Datenschutz; "Ideen" fuehrt zur Liste, "Fehler melden" zum Blatt. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun kontoGruppeApp() {
        var ideen = 0
        var fehler = 0
        compose.setContent { TcmTheme(dunkel = false) { Konto(eigenes = true, KontoWege(zuIdeen = { ideen++ }), { fehler++ }) } }
        fun oben(text: String) = compose.onNode(hasText(text)).fetchSemanticsNode().boundsInRoot.top
        val reihe = listOf("PERSÖNLICH", "APP", "Datenschutz").map(::oben)
        assertEquals(reihe.sorted(), reihe)
        compose.onNodeWithText("Ideen").performScrollTo().performClick()
        compose.onNodeWithText("Fehler melden").performScrollTo().performClick()
        assertEquals(1, ideen)
        assertEquals(1, fehler)
    }

    /** Im Konto einer Familienperson gibt es die Gruppe nicht: Ideen und Fehler gelten fuer die angemeldete Person. */
    @Test
    @Config(qualifiers = "w412dp-h2000dp-xxhdpi")
    fun kontoFamilieOhneApp() {
        compose.setContent { TcmTheme(dunkel = false) { Konto(eigenes = false) } }
        compose.onNode(hasText("APP")).assertDoesNotExist()
        compose.onNodeWithText("Fehler melden").assertDoesNotExist()
        compose.onNodeWithText("Ideen").assertDoesNotExist()
    }
}
