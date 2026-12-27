package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.InputModeManager
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Hell
import kotlin.math.abs
import kotlin.math.exp
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Laden und Fehler am Knopf (docs/design/bewegung.md, Abschnitte 3 bis 5), mit gestellter Uhr. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h800dp-xxhdpi")
class KnopfErgebnisTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val impulse = mutableListOf<HapticFeedbackType>()
    private val antworten = mutableListOf<CompletableDeferred<Knopffehler?>>()
    private val meldungen = SnackbarHostState()
    private var erfolge by mutableIntStateOf(0)
    private var schrift by mutableStateOf(1f)
    private lateinit var vorgang: Knopfvorgang
    private lateinit var bild: Knopfbild

    // ---- Aufbau --------------------------------------------------------------------

    /** Wie die Seiten der Anmeldung: Vorgang ueber [rememberKnopfvorgang], Knopf in der Gruppe. */
    @Composable
    private fun Gruppe(titel: String = "Anmelden", inLeiste: Boolean = false, breite: Dp? = null) {
        val eigener = rememberKnopfvorgang(beiErfolg = { erfolge++ })
        vorgang = eigener
        KnopfGruppe(eigener, if (breite != null) Modifier.width(breite) else Modifier, inLeiste, meldungen) {
            bild = it
            GrossKnopf(titel, Modifier.testTag(KNOPF), bild = it) { eigener.starten { neueAntwort().await() } }
        }
    }

    private fun neueAntwort() = CompletableDeferred<Knopffehler?>().also { antworten += it }

    private fun zeige(inhalt: @Composable () -> Unit) {
        setzeInhalt(inhalt)
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun setzeInhalt(inhalt: @Composable () -> Unit) = compose.runOnUiThread {
        val fuehler = object : HapticFeedback {
            override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
        }
        compose.activity.setContent {
            CompositionLocalProvider(LocalHapticFeedback provides fuehler, LocalDensity provides Density(LocalDensity.current.density, schrift)) {
                TcmTheme(dunkel = false) { inhalt() }
            }
        }
    }

    /** Baut die Seite neu auf wie beim Drehen oder bei einer anderen Schriftgroesse. */
    private fun drehen(inhalt: @Composable () -> Unit) {
        compose.activityRule.scenario.recreate()
        setzeInhalt(inhalt)
        compose.waitForIdle()
        warte(32)
    }

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    private fun knopf(): SemanticsNodeInteraction = compose.onNodeWithTag(KNOPF)

    /** Ohne Finger, damit nur die Bewegung des Vorgangs zu sehen ist. */
    private fun ausloesen() {
        knopf().performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(32)
    }

    /** Bis so viele Millisekunden seit dem Beginn des Versuchs vergangen sind. */
    private fun bisMillis(seitBeginn: Long) = warte(vorgang.beginn!! / 1_000_000 + seitBeginn - compose.mainClock.currentTime)

    private fun antworte(fehler: Knopffehler?) {
        compose.runOnUiThread { antworten.last().complete(fehler) }
        compose.waitForIdle()
        warte(16)
    }

    private fun scheitern(fehler: Knopffehler = FALSCH) {
        antworte(fehler)
        warte(1_000)
    }

    private fun name(): String = knopf().fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()
    private fun zustand(): String? = knopf().fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription)
    private fun ansage(an: SemanticsNodeInteraction) = an.fetchSemanticsNode().config.getOrNull(SemanticsProperties.LiveRegion)
    private fun fehlerImpulse() = impulse.count { it == HapticFeedbackType.Reject }
    private fun oben(marke: String) = compose.onNodeWithTag(marke, useUnmergedTree = true).fetchSemanticsNode().layoutInfo.coordinates
        .let { it.findRootCoordinates().localPositionOf(it, Offset.Zero).y / DICHTE }

    private fun hoehe(marke: String) = compose.onNodeWithTag(marke).fetchSemanticsNode().size.height / DICHTE

    /** Farbe auf halber Hoehe des Knopfs, `bei` 0 links bis 1 rechts. */
    private fun farbe(bei: Float): Color = knopf().captureToImage().toPixelMap().let { it[((it.width - 1) * bei).toInt(), it.height / 4] }

    private fun animationen(faktor: Float) =
        Settings.Global.putFloat(ApplicationProvider.getApplicationContext<Context>().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, faktor)

    // ---- Laden ---------------------------------------------------------------------

    /** Antwort und naechste Seite kommen vor dem Balken: Es blitzt nichts auf. */
    @Test
    fun schnelleAntwortKommtOhneBalkenAus() {
        var steht by mutableStateOf(true)
        zeige { if (steht) Gruppe() }
        ausloesen()
        knopf().assertIsNotEnabled()
        bisMillis(200)
        antworte(null)
        assertEquals(1, erfolge)
        bisMillis(280)
        knopf().assertIsNotEnabled()
        assertEquals("kein Balken", 0f, bild.balken.value, 0f)
        assertNull("Laden wird erst mit dem Balken angesagt", zustand())
        assertEquals("Anmelden", name())
        steht = false
        compose.waitForIdle()
        warte(1_000)
        assertEquals("auch danach nicht", 0f, bild.balken.value, 0f)
        assertEquals(0f, vorgang.anteil, 0f)
    }

    /** "Link anfordern" und "Passwort festlegen" wechseln mit dem Erfolg die Seite, auch wenn er genau zum Balken kommt. */
    @Test
    fun wechseltDieSeiteMitDemErfolgErscheintNichts() {
        zeige { if (erfolge == 0) Gruppe() }
        for (millis in 250L..320L step 8) {
            compose.runOnUiThread { erfolge = 0 }
            compose.waitForIdle()
            warte(32)
            ausloesen()
            bisMillis(millis)
            val vorher = vorgang.anteil > 0f
            compose.runOnUiThread { antworten.last().complete(null) }
            repeat(30) {
                compose.waitForIdle()
                val knopf = compose.onAllNodesWithTag(KNOPF).fetchSemanticsNodes()
                assertTrue("nach $millis ms, Bild $it", vorher || knopf.none { k -> SemanticsProperties.StateDescription in k.config })
                warte(16)
            }
            assertEquals(1, erfolge)
            assertEquals(0, compose.onAllNodesWithTag(KNOPF).fetchSemanticsNodes().size)
        }
    }

    /** Die Anmeldung ist durch, aber die naechste Seite laedt noch: Der gesperrte Knopf sagt, dass etwas geschieht. */
    @Test
    fun nachSchnellerAntwortErscheintDerBalkenWennDieSeiteNochLaedt() {
        zeige { Gruppe() }
        ausloesen()
        bisMillis(100)
        antworte(null)
        bisMillis(280)
        assertEquals(0f, bild.balken.value, 0f)
        assertNull(zustand())
        bisMillis(350)
        assertTrue("300 ms nach dem Tipp, nicht nach der Antwort", bild.balken.value > 0f)
        assertEquals("Lädt", zustand())
        assertEquals(LiveRegionMode.Polite, ansage(knopf()))
        for (seit in listOf(500L, 5_000L)) {
            bisMillis(300 + seit)
            assertEquals("er laeuft wie sonst", Knopfbild.balkenAnteil(seit / 1_000f), vorgang.anteil, 0.01f)
        }
        warte(60_000)
        assertTrue("und bleibt vor dem Ende stehen", vorgang.anteil < 0.93f)
        knopf().assertIsNotEnabled()
        assertEquals("weitergegeben ist er einmal", 1, erfolge)
        assertTrue("kein Kreis, kein Impuls", impulse.isEmpty() && bild.kreis.value == 0f)

        // Bleibt es doch bei dieser Seite, geht er wieder.
        compose.runOnUiThread { vorgang.freigeben() }
        compose.waitForIdle()
        warte(300)
        assertEquals(0f, bild.balken.value, 0f)
        knopf().assertIsEnabled()
    }

    @Test
    fun nachSchnellerAntwortGedreht() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        bisMillis(100)
        antworte(null)
        drehen(seite)
        assertNull("noch vor dem Balken", zustand())
        bisMillis(1_000)
        assertEquals("er zaehlt ab dem Tipp", Knopfbild.balkenAnteil(0.7f), vorgang.anteil, 0.02f)
        assertEquals("zum ersten Mal zu sehen, also angesagt", LiveRegionMode.Polite, ansage(knopf()))

        drehen(seite)
        assertEquals("der Balken steht gleich wieder da", 1f, bild.balken.value, 0f)
        assertEquals("Lädt", zustand())
        assertNull("aber nicht noch einmal angesagt", ansage(knopf()))
        bisMillis(2_300)
        assertEquals("und laeuft weiter statt voll", Knopfbild.balkenAnteil(2f), vorgang.anteil, 0.02f)
        knopf().assertIsNotEnabled()
        assertEquals(1, erfolge)
        assertEquals(1, antworten.size)
    }

    @Test
    fun abDreihundertMillisekundenFuelltDieFarbeDenKnopf() {
        zeige { Gruppe() }
        ausloesen()
        bisMillis(350)
        assertTrue("der Balken blendet ein", bild.balken.value > 0f)
        assertEquals("Lädt", zustand())
        // Beim Absenden ueber die Tastatur bleibt der Fokus im Feld; TalkBack sagt es trotzdem.
        assertEquals(LiveRegionMode.Polite, ansage(knopf()))
        for (seit in listOf(500L, 1_400L, 5_000L)) {
            bisMillis(300 + seit)
            assertEquals("nach $seit ms", 0.04f + 0.88f * (1 - exp(-seit / 1_400f)), vorgang.anteil, 0.01f)
            assertEquals("die Beschriftung bleibt", "Anmelden", name())
            assertEquals(1f, bild.schrift.value, 0f)
        }
        assertTrue("links die Farbe des Knopfs", nah(Hell.blue, farbe(0.1f)))
        assertTrue("rechts mit 30 % Schwarz", nah(Hell.blue.copy(red = Hell.blue.red * 0.7f, green = Hell.blue.green * 0.7f, blue = Hell.blue.blue * 0.7f), farbe(0.96f)))
        warte(60_000)
        assertTrue("ohne Antwort nie voll", vorgang.anteil < 0.93f)
    }

    @Test
    fun beiErfolgLaeuftDerBalkenVollUndDerKnopfBleibtGesperrt() {
        zeige { Gruppe() }
        ausloesen()
        bisMillis(1_000)
        antworte(null)
        assertEquals("die Seite macht sofort weiter", 1, erfolge)
        warte(200)
        assertEquals(1f, vorgang.anteil, 0f)
        knopf().assertIsNotEnabled()
        warte(2_000)
        assertEquals("fuer TalkBack laedt er, bis die Seite wechselt", "Lädt", zustand())
        assertEquals(1, antworten.size)
        assertEquals("kein Kreis, kein Impuls", 0f, bild.kreis.value, 0f)
        assertTrue(impulse.isEmpty())

        // Dieselbe Seite braucht ihn wieder.
        compose.runOnUiThread { vorgang.freigeben() }
        compose.waitForIdle()
        warte(300)
        knopf().assertIsEnabled()
        assertNull(zustand())
        assertEquals(0f, bild.balken.value, 0f)
    }

    @Test
    fun kommtDerErfolgMitDemBalkenErscheintErTrotzdemGanz() {
        zeige { Gruppe() }
        ausloesen()
        compose.mainClock.advanceTimeUntil(1_000) { vorgang.anteil > 0f }
        antworte(null)
        assertTrue("erst ein Hauch", bild.balken.value < 0.3f)
        warte(200)
        assertEquals(1f, bild.balken.value, 0f)
        assertEquals(1f, vorgang.anteil, 0f)
        assertEquals("Lädt", zustand())
    }

    @Test
    fun derKnopfBleibtWaehrendDesLadensUnten() {
        zeige { Gruppe() }
        val ruhe = schriftOben()
        knopf().performTouchInput { down(center) }
        warte(300)
        knopf().performTouchInput { up() }
        compose.waitForIdle()
        warte(600)
        assertEquals("1,5 dp tief", 1.5f, schriftOben() - ruhe, 0.3f)
        assertEquals("ein Impuls beim Druecken", listOf(HapticFeedbackType.ContextClick), impulse)
        scheitern()
        assertEquals("wieder oben", ruhe, schriftOben(), 0.05f)
    }

    /** Oberkante der gezeichneten Schrift, in dp. */
    private fun schriftOben(): Float = compose.onNodeWithTag(KNOPF, useUnmergedTree = true).fetchSemanticsNode().children.first()
        .layoutInfo.coordinates.let { it.findRootCoordinates().localBoundingBoxOf(it, clipBounds = false).top / DICHTE }

    // ---- Fehler --------------------------------------------------------------------

    @Test
    fun derFehlerKommtAlsKreisUndSetztDenGrundAnDenKnopf() {
        zeige { Gruppe() }
        val vorher = hoehe(KNOPF)
        ausloesen()
        bisMillis(1_000)
        antworte(FALSCH)
        val anteil = vorgang.anteil
        knopf().assertIsEnabled()
        assertEquals("sofort ein Impuls", 1, fehlerImpulse())
        warte(100)
        assertEquals("der Balken haelt an", anteil, vorgang.anteil, 0f)
        assertEquals("die Schrift ist weg, bevor es eng wird", 0f, bild.schrift.value, 0f)
        warte(120)
        assertEquals("nach 220 ms ein Kreis", 1f, bild.kreis.value, 0.02f)
        assertEquals(1f, bild.ausruf.value, 0.2f)
        assertTrue("in der Mitte rot", nah(Hell.red, farbe(0.47f)))
        assertFalse("daneben kein Knopf mehr", nah(Hell.red, farbe(0.2f)) || nah(Hell.blue, farbe(0.2f)))
        assertEquals("einen Namen hat er immer", "Anmelden", name())
        assertEquals("Trefferflaeche bleibt", vorher, hoehe(KNOPF), 0f)
        warte(370)
        assertEquals("nach weiteren 320 ms der ganze Knopf", 0f, bild.kreis.value, 0f)
        compose.onNodeWithText(FALSCH.text).assertIsDisplayed()
        warte(500)
        assertEquals(1f, bild.schrift.value, 0f)
        assertEquals("Der Server hat nein gesagt: Der Name bleibt", "Anmelden", name())
        assertEquals(1, fehlerImpulse())
    }

    /** Ohne Netz ist der Fehler manchmal schneller da als das erste Bild vom Laden: Auch dann stehen Kreis und Grund. */
    @Test
    fun scheitertErNochVorDemErstenBildStehtDerGrundTrotzdemDa() {
        for (fehler in listOf(FALSCH, Knopffehler("Bitte prüfe das Feld.", feld = "feld"))) {
            impulse.clear()
            zeige {
                Gruppe()
                // Nach dem Aufbau fuers Laden, aber bevor dessen Effekte beginnen
                if (vorgang.stand == Knopfstand.Laedt) SideEffect { antworten.last().complete(fehler) }
            }
            ausloesen()
            assertEquals(Knopfstand.Gescheitert(fehler), vorgang.stand)
            warte(210)
            assertEquals("ein Kreis", 1f, bild.kreis.value, 0.05f)
            warte(1_000)
            assertEquals("wieder der ganze Knopf", 0f, bild.kreis.value, 0f)
            assertEquals(1f, bild.schrift.value, 0f)
            assertEquals(1, fehlerImpulse())
            if (fehler.feld == null) compose.onNodeWithText(fehler.text).assertIsDisplayed()
            compose.mainClock.autoAdvance = true
        }
    }

    /** Helle Schrift am Rand des Kreises waere ein Wortteil. Der Rand selbst ist rot oder blau, nie weiss. */
    @Test
    fun schriftIstNieAngeschnitten() {
        zeige { Gruppe("Passwort festlegen", breite = 220.dp) }
        fun hellAmRand(): Boolean {
            val pixel = knopf().captureToImage().toPixelMap()
            val rand = ((pixel.width - bild.sichtbareBreite) / 2).toInt()
            val mitte = pixel.height * 2 / 5..pixel.height * 3 / 5
            return listOf(rand + 9, pixel.width - rand - 10).any { x -> mitte.any { y -> pixel[x, y].luminance() > 0.5f } }
        }
        ausloesen()
        antworte(OHNE_ANTWORT)
        repeat(40) {
            warte(16)
            assertFalse("Bild $it, Kreis ${bild.kreis.value}", hellAmRand())
        }
        assertEquals("Erneut versuchen", name())
        assertEquals(1f, bild.schrift.value, 0f)
    }

    @Test
    fun beimNaechstenVersuchBleibtDerPlatzUndEinWeitererFehlerErsetztDenGrund() {
        zeige { Column { Gruppe(); Text("Darunter", Modifier.testTag("darunter")) } }
        val ohne = oben("darunter")
        ausloesen()
        scheitern()
        val mit = oben("darunter")
        assertTrue("der Inhalt darunter rueckt", mit > ohne + 20f)

        ausloesen()
        warte(600)
        assertEquals("der Platz bleibt", mit, oben("darunter"), 0f)
        // Fuer TalkBack gilt der alte Grund nicht mehr; sonst bliebe derselbe Fehler beim zweiten Mal stumm.
        compose.onNodeWithText(FALSCH.text).assertDoesNotExist()
        scheitern(Knopffehler(FALSCH.text))
        assertEquals(LiveRegionMode.Polite, compose.onNodeWithText(FALSCH.text).fetchSemanticsNode().config[SemanticsProperties.LiveRegion])
        assertEquals("jeder Versuch zaehlt fuer sich", 2, fehlerImpulse())

        // Wer beim naechsten Versuch weitertippt, hat ihn gelesen; gesperrt bleibt der Knopf trotzdem.
        ausloesen()
        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(400)
        assertEquals("der alte Grund geht", ohne, oben("darunter"), 0f)
        knopf().assertIsNotEnabled()
        scheitern(Knopffehler(FALSCH.text))
        assertEquals("der neue kommt", mit, oben("darunter"), 0f)

        ausloesen()
        scheitern(Knopffehler("Kurz."))
        compose.onNodeWithText(FALSCH.text).assertDoesNotExist()
        compose.onNodeWithText("Kurz.").assertIsDisplayed()
        assertTrue("ein kuerzerer Grund braucht weniger Platz", oben("darunter") < mit)

        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(400)
        assertEquals("nach einer Aenderung ist er weg", ohne, oben("darunter"), 0f)
        compose.onNodeWithText("Kurz.").assertDoesNotExist()
    }

    /** Weitergetippt und sofort wieder abgeschickt, bevor die Schrift gewechselt hat: Der alte Grund geht trotzdem. */
    @Test
    fun schnelleKorrekturNimmtDenAltenGrundMit() {
        zeige { Column { Gruppe(); Text("Darunter", Modifier.testTag("darunter")) } }
        val ohne = oben("darunter")
        ausloesen()
        scheitern(OHNE_ANTWORT)
        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(32)
        ausloesen()
        bisMillis(600)
        assertEquals("Anmelden", name())
        assertEquals(ohne, oben("darunter"), 0f)
        scheitern(OHNE_ANTWORT)

        // Weitergetippt, waehrend der Balken gerade erscheint: Er wird trotzdem ganz sichtbar.
        ausloesen()
        bisMillis(350)
        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(400)
        assertEquals(1f, bild.balken.value, 0f)
        assertEquals("Anmelden", name())
        assertEquals(ohne, oben("darunter"), 0f)
    }

    // ---- Name ----------------------------------------------------------------------

    @Test
    fun nurOhneAntwortHeisstDerKnopfErneutVersuchen() {
        zeige { Gruppe() }
        ausloesen()
        scheitern(OHNE_ANTWORT)
        assertEquals("Erneut versuchen", name())
        ausloesen()
        warte(500)
        assertEquals("beim Laden bleibt die Beschriftung stehen", "Erneut versuchen", name())
        scheitern(FALSCH)
        assertEquals("Anmelden", name())
        ausloesen()
        scheitern(OHNE_ANTWORT)
        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(400)
        assertEquals("Anmelden", name())
        assertEquals(1f, bild.schrift.value, 0f)
    }

    @Test
    fun aufSchmalenKnoepfenStehtDerKuerzereSatz() {
        fun nameBei(breite: Dp, titel: String = "Anmelden"): String {
            compose.mainClock.autoAdvance = true
            zeige { Gruppe(titel, breite = breite) }
            ausloesen()
            scheitern(OHNE_ANTWORT)
            return name()
        }
        assertEquals("Erneut versuchen", nameBei(240.dp))
        assertEquals("Noch einmal", nameBei(150.dp))
        assertEquals("passt nichts davon, bleibt der eigene Name", "Los", nameBei(80.dp, "Los"))
    }

    // ---- Genau eine Aktion ---------------------------------------------------------

    @Test
    fun einTippZaehltInJederPhaseGenauEinmal() {
        zeige { Gruppe() }
        // Zwei Tipps im selben Bild, dann waehrend des Ladens vor und mit dem Balken.
        compose.runOnUiThread { repeat(2) { vorgang.starten { neueAntwort().await() } } }
        compose.waitForIdle()
        warte(32)
        knopf().performClick()
        bisMillis(900)
        knopf().performClick()
        assertEquals("solange er laeuft, startet nichts", 1, antworten.size)

        // Nach dem Ergebnis nimmt er in jeder Phase der Bewegung genau einen Tipp an.
        for ((i, nach) in listOf(0L, 60L, 150L, 230L, 330L, 500L, 900L).withIndex()) {
            antworte(FALSCH)
            warte(nach)
            knopf().performClick()
            compose.waitForIdle()
            warte(32)
            assertEquals("Tipp nach $nach ms", i + 2, antworten.size)
            knopf().assertIsNotEnabled()
            warte(300)
            assertEquals("ganzer Knopf", 0f, bild.kreis.value, 0f)
            assertEquals(1f, bild.schrift.value, 0f)
            assertEquals(0f, bild.rot.value, 0f)
            // Stand der Grund noch nicht da, verschiebt er beim naechsten Laden auch nichts mehr.
            assertEquals("Platz nach $nach ms", nach > 200, bild.amKnopf != null)
        }
    }

    /** Im roten Kreis neu versucht: Der neue Grund stand noch nicht da und kommt beim Laden nicht mehr, auch nicht nach dem Drehen. */
    @Test
    fun beimLadenBleibtNurWasSchonDastand() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        scheitern()
        ausloesen()
        antworte(OHNE_ANTWORT)
        warte(100)
        ausloesen()
        warte(400)
        assertEquals("der Platz des ersten Grunds", FALSCH, bild.amKnopf)
        assertEquals("Anmelden", name())
        drehen(seite)
        assertEquals(FALSCH, bild.amKnopf)
        assertEquals("Anmelden", name())
    }

    /** Noch waehrend des roten Kreises neu versucht und sofort gelungen: Vom Fehler bleibt kein Rest. */
    @Test
    fun schnellerErfolgRaeumtDasFehlerbildAuf() {
        zeige { Gruppe() }
        for (nach in listOf(60L, 200L, 300L)) {
            ausloesen()
            antworte(OHNE_ANTWORT)
            warte(nach)
            ausloesen()
            antworte(null)
            warte(400)
            assertEquals("nach $nach ms: ganzer Knopf", 0f, bild.kreis.value, 0f)
            assertEquals("kein Rot", 0f, bild.rot.value + bild.ausruf.value, 0f)
            assertEquals("Schrift ist da", 1f, bild.schrift.value, 0f)
            assertEquals("Anmelden", name())
            compose.runOnUiThread { vorgang.freigeben() }
            compose.waitForIdle()
            warte(400)
        }
    }

    /** Der Versuch beginnt ueber die Tastatur. Ein Finger direkt danach oder schon davor zaehlt auch nach dem Fehler nicht. */
    @Test
    fun fingerUmDenBeginnHerumLoestNichtsAus() {
        zeige { Gruppe() }
        val ueberDieTastatur = { compose.runOnUiThread { vorgang.starten { neueAntwort().await() } } }
        for ((i, fingerZuerst) in listOf(false, true).withIndex()) {
            if (fingerZuerst) knopf().performTouchInput { down(center) }
            // Ohne neues Bild dazwischen: Die Sperre gilt trotzdem schon.
            ueberDieTastatur()
            if (!fingerZuerst) knopf().performTouchInput { down(center) }
            warte(400)
            scheitern()
            knopf().performTouchInput { up() }
            compose.waitForIdle()
            warte(100)
            assertEquals("Finger zuerst: $fingerZuerst", i + 1, antworten.size)
        }
        knopf().performClick()
        compose.waitForIdle()
        assertEquals("der naechste Tipp zaehlt", 3, antworten.size)
    }

    /** Solange so ein Finger noch liegt, loest TalkBack trotzdem aus. */
    @Test
    fun fingerVonVorherHaeltTalkBackNichtAuf() {
        zeige { Gruppe() }
        ausloesen()
        warte(400)
        knopf().performTouchInput { down(center) }
        antworte(FALSCH)
        warte(700)
        ausloesen()
        assertEquals(2, antworten.size)
        scheitern()
        knopf().performTouchInput { up() }
        compose.waitForIdle()
        warte(100)
        assertEquals("und das Loslassen zaehlt weiter nicht", 2, antworten.size)
    }

    /** Der Fokus der Tastatur bleibt samt Anzeige am Knopf. Eine Taste von vor dem Ergebnis loest nichts aus. */
    @Test
    fun derFokusBleibtBeimLadenAmKnopf() {
        lateinit var eingabe: InputModeManager
        zeige {
            eingabe = LocalInputModeManager.current
            Gruppe()
        }
        compose.runOnIdle { eingabe.requestInputMode(InputMode.Keyboard) }
        knopf().performSemanticsAction(SemanticsActions.RequestFocus)
        warte(1_000)
        val mitFokus = farbe(0.1f)
        knopf().performKeyInput { pressKey(Key.Enter) }
        compose.waitForIdle()
        warte(32)
        assertEquals(1, antworten.size)
        knopf().assertIsNotEnabled().assertIsFocused()
        warte(400)
        knopf().performKeyInput { keyDown(Key.Enter) }
        antworte(FALSCH)
        warte(1_000)
        // Gehalten wiederholt sich die Taste, auch noch nach der Sperre.
        knopf().performKeyInput {
            advanceEventTime(1_500)
            keyUp(Key.Enter)
        }
        compose.waitForIdle()
        warte(1_000)
        assertEquals("die Taste lag schon vorher", 1, antworten.size)
        knopf().assertIsEnabled().assertIsFocused()
        assertTrue("die Anzeige auch", nah(mitFokus, farbe(0.1f)))
        assertEquals("ein Impuls vom Druecken, einer vom Fehler", listOf(HapticFeedbackType.ContextClick, HapticFeedbackType.Reject), impulse)
        knopf().performKeyInput { pressKey(Key.Enter) }
        compose.waitForIdle()
        warte(32)
        assertEquals(2, antworten.size)
        scheitern()

        // Die Taste liegt schon, dann startet ein Finger den Versuch.
        val inRuhe = schriftOben()
        knopf().performKeyInput { keyDown(Key.Enter) }
        compose.runOnUiThread { vorgang.starten { neueAntwort().await() } }
        warte(32)
        scheitern()
        knopf().performKeyInput { keyUp(Key.Enter) }
        compose.waitForIdle()
        assertEquals(3, antworten.size)
        assertEquals("und der Knopf steht wieder oben", inRuhe, schriftOben(), 0.01f)
        knopf().performKeyInput { pressKey(Key.Enter) }
        compose.waitForIdle()
        assertEquals("die naechste zaehlt", 4, antworten.size)
        scheitern()

        // Dasselbe, wenn der Versuch sofort scheitert und danach eine zweite Taste dazukommt: Jede zaehlt fuer sich.
        knopf().performKeyInput { keyDown(Key.Enter) }
        compose.runOnUiThread { vorgang.starten { FALSCH } }
        compose.waitForIdle()
        warte(1_000)
        assertEquals(inRuhe, schriftOben(), 0.01f)
        knopf().performKeyInput {
            keyDown(Key.Spacebar)
            keyUp(Key.Enter)
        }
        compose.waitForIdle()
        assertEquals("Enter lag schon vorher", 4, antworten.size)
        knopf().performKeyInput { keyUp(Key.Spacebar) }
        compose.waitForIdle()
        assertEquals("die Leertaste nicht", 5, antworten.size)
    }

    // ---- Seite wechselt, dreht, ruht --------------------------------------------------

    @Test
    fun nachDemVerlassenKommtNichtsMehr() {
        var da by mutableStateOf(true)
        zeige { if (da) Gruppe() }
        ausloesen()
        warte(500)
        val alter = vorgang
        compose.runOnUiThread { da = false }
        compose.waitForIdle()
        warte(32)
        compose.runOnUiThread { antworten.last().complete(null) }
        compose.waitForIdle()
        warte(500)
        assertEquals("die Seite ist weg, ihr Erfolg auch", 0, erfolge)
        assertTrue(antworten.last().isCompleted)
        compose.runOnUiThread { da = true }
        compose.waitForIdle()
        warte(32)
        assertFalse("ein neuer Aufbau faengt neu an", alter === vorgang)
        knopf().assertIsEnabled()
        assertTrue(impulse.isEmpty())
    }

    @Test
    fun drehenBeimLadenBehaeltVorgangUndBalken() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        bisMillis(1_000)
        val anteil = vorgang.anteil
        val vorher = vorgang
        drehen(seite)
        assertTrue(vorher === vorgang)
        assertEquals("der Balken steht gleich wieder da", 1f, bild.balken.value, 0f)
        assertTrue("und geht weiter statt von vorn", vorgang.anteil >= anteil)
        assertEquals("Lädt", zustand())
        assertNull("aber nicht noch einmal angesagt", ansage(knopf()))
        knopf().assertIsNotEnabled()
        antworte(FALSCH)
        warte(700)
        compose.onNodeWithText(FALSCH.text).assertIsDisplayed()
        assertEquals(1, fehlerImpulse())
        assertEquals(1, antworten.size)
    }

    @Test
    fun drehenNachDemErfolgGibtIhnNichtNochEinmalWeiter() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        antworte(null)
        assertEquals(1, erfolge)
        drehen(seite)
        assertEquals(1, erfolge)
        knopf().assertIsNotEnabled()
        // Ein weiterer Versuch zaehlt wieder.
        compose.runOnUiThread { vorgang.freigeben() }
        compose.waitForIdle()
        warte(32)
        ausloesen()
        antworte(null)
        assertEquals(2, erfolge)
    }

    /** Verworfen, waehrend der Knopf weg war: Der alte Grund klappt nicht noch sichtbar zu. */
    @Test
    fun verworfenerFehlerIstNachDerRueckkehrGleichWeg() {
        var da by mutableStateOf(true)
        zeige {
            Column {
                val eigener = rememberKnopfvorgang()
                vorgang = eigener
                if (da) KnopfGruppe(eigener) { GrossKnopf("Anmelden", Modifier.testTag(KNOPF), bild = it) { eigener.starten { neueAntwort().await() } } }
                Text("Darunter", Modifier.testTag("darunter"))
            }
        }
        val ohne = oben("darunter")
        ausloesen()
        scheitern()
        compose.runOnUiThread {
            vorgang.fehlerVerwerfen()
            da = false
        }
        compose.waitForIdle()
        warte(500)
        compose.runOnUiThread { da = true }
        compose.waitForIdle()
        repeat(5) {
            warte(16)
            assertEquals(ohne, oben("darunter"), 0f)
        }
        compose.onNodeWithText(FALSCH.text).assertDoesNotExist()
    }

    @Test
    fun drehenNachDemFehlerWiederholtNichts() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        // Mitten in der Bewegung, der Grund klappt gerade auf.
        antworte(OHNE_ANTWORT)
        warte(300)
        drehen(seite)
        compose.onNodeWithText(OHNE_ANTWORT.text).assertIsDisplayed()
        assertEquals("Erneut versuchen", name())
        assertEquals("keine zweite Bewegung", 0f, bild.kreis.value, 0f)
        assertEquals(1f, bild.schrift.value, 0f)
        assertEquals("kein zweiter Impuls", 1, fehlerImpulse())
        assertNull(
            "keine zweite Ansage",
            ansage(compose.onNodeWithText(OHNE_ANTWORT.text)),
        )
        ausloesen()
        assertEquals("der Knopf geht weiter", 2, antworten.size)
    }

    /** Vor dem Aufklappen neu aufgebaut, hat noch niemand den Grund gehoert: Die eine Ansage kommt danach. */
    @Test
    fun drehenVorDemGrundHoltDieAnsageNach() {
        val seite: @Composable () -> Unit = { Gruppe() }
        zeige(seite)
        ausloesen()
        antworte(FALSCH)
        warte(100)
        drehen(seite)
        warte(100)
        assertEquals(LiveRegionMode.Polite, ansage(compose.onNodeWithText(FALSCH.text)))
        assertEquals("sonst nichts noch einmal", 1, fehlerImpulse())
        assertEquals(0f, bild.kreis.value, 0f)
    }

    /** Den Fehler melden entweder der Knopf oder die Seite, auch wenn der Knopf nach dem Drehen anders liegt. */
    @Test
    fun drehenMeldetWederDoppeltNochGarNicht() {
        var davor by mutableStateOf(100.dp)
        val seite: @Composable () -> Unit = {
            Column(Modifier.height(400.dp).verticalScroll(rememberScrollState())) {
                Spacer(Modifier.height(davor))
                Gruppe()
            }
        }
        fun ansage() = ansage(compose.onNodeWithText(FALSCH.text))
        fun verschiebe(hoehe: Dp) {
            compose.runOnUiThread { davor = hoehe }
            compose.waitForIdle()
            warte(32)
        }
        zeige(seite)
        ausloesen()
        verschiebe(900.dp)
        antworte(FALSCH)
        warte(260)
        assertEquals("der Knopf ist verdeckt, die Seite meldet", FALSCH.text, meldungen.currentSnackbarData?.visuals?.message)
        compose.runOnUiThread { davor = 100.dp }
        drehen(seite)
        warte(500)
        assertNull("gemeldet ist gemeldet", ansage())

        // Umgekehrt: im roten Kreis gedreht, danach ist der Knopf verdeckt.
        ausloesen()
        antworte(Knopffehler(FALSCH.text))
        warte(100)
        assertNull(meldungen.currentSnackbarData)
        compose.runOnUiThread { davor = 900.dp }
        drehen(seite)
        warte(500)
        assertEquals(FALSCH.text, meldungen.currentSnackbarData?.visuals?.message)
        assertNull(ansage())
        assertEquals(2, fehlerImpulse())
    }

    // ---- Zugaenglichkeit -----------------------------------------------------------

    @Test
    fun ohneAnimationenBlendetNurDieSchrift() {
        animationen(0f)
        try {
            zeige { Gruppe() }
            ausloesen()
            bisMillis(1_700)
            assertEquals("der Balken waechst weiter", Knopfbild.balkenAnteil(1.4f), vorgang.anteil, 0.02f)
            antworte(OHNE_ANTWORT)
            var blendet = false
            repeat(40) {
                warte(16)
                assertEquals("kein Kreis", 0f, bild.kreis.value, 0f)
                assertEquals(0f, bild.rot.value, 0f)
                blendet = blendet || bild.schrift.value in 0.1f..0.9f
            }
            assertTrue(blendet)
            assertEquals("Erneut versuchen", name())
            compose.onNodeWithText(OHNE_ANTWORT.text).assertIsDisplayed()
            assertEquals(1, fehlerImpulse())
        } finally {
            animationen(1f)
        }
    }

    @Test
    fun ohneAnimationenLaedtErNachSchnellerAntwortWeiter() {
        animationen(0f)
        try {
            zeige { Gruppe() }
            ausloesen()
            bisMillis(100)
            antworte(null)
            bisMillis(280)
            assertEquals(0f, bild.balken.value, 0f)
            assertNull(zustand())
            bisMillis(350)
            assertTrue("er blendet ein", bild.balken.value in 0.1f..0.9f)
            assertEquals(LiveRegionMode.Polite, ansage(knopf()))
            bisMillis(1_700)
            assertEquals("und waechst", Knopfbild.balkenAnteil(1.4f), vorgang.anteil, 0.02f)
            assertEquals("Lädt", zustand())
            knopf().assertIsNotEnabled()
        } finally {
            animationen(1f)
        }
    }

    @Test
    fun grosseSchriftSchneidetNichtsAb() {
        schrift = 2f
        zeige { Gruppe("Passwort festlegen und danach anmelden", breite = 300.dp) }
        val vorher = hoehe(KNOPF)
        assertTrue("der Name braucht zwei Zeilen", vorher > 60f)
        ausloesen()
        scheitern(OHNE_ANTWORT)
        assertEquals("der Knopf bleibt so gross", vorher, hoehe(KNOPF), 0f)
        compose.onNodeWithText(OHNE_ANTWORT.text).assertIsDisplayed()
        assertEquals(1f, bild.schrift.value, 0f)
    }

    // ---- Platz ---------------------------------------------------------------------

    @Test
    fun imFormularRuecktNurWasDarunterSteht() {
        zeige {
            Column {
                Text("Darueber", Modifier.testTag("darueber"))
                Gruppe()
                Text("Darunter", Modifier.testTag("darunter"))
            }
        }
        val vorher = listOf("darueber", KNOPF, "darunter").map(::oben)
        ausloesen()
        antworte(FALSCH)
        warte(220)
        val mitte = mutableListOf<Float>()
        repeat(30) {
            warte(16)
            mitte += oben("darunter")
            assertEquals(vorher[0], oben("darueber"), 0f)
            assertEquals(vorher[1], oben(KNOPF), 0.1f)
        }
        assertEquals("gleitet, ohne zurueckzugehen", mitte.sorted(), mitte)
        assertTrue(mitte.distinct().size > 5)
    }

    private lateinit var scroll: ScrollState
    private val eingabe = TextFieldState()

    /** Seite mit fester Leiste, `inhalt` dp hoch, in einem Fenster von `fenster` dp Hoehe. */
    private fun mitLeiste(fenster: Dp, inhalt: Dp, breite: Dp = 412.dp) = zeige {
        Column(Modifier.size(breite, fenster)) {
            SeiteMitLeiste(leiste = { Gruppe("Link anfordern", inLeiste = true) }, scroll = rememberScrollState().also { scroll = it }) {
                Text("Anfang", Modifier.testTag("anfang"))
                BasicTextField(eingabe, Modifier.testTag("feld").fillMaxWidth().height(56.dp))
                Spacer(Modifier.height(inhalt - 100.dp))
                Text("Ende", Modifier.testTag("ende"))
            }
        }
    }

    /** Auch wenn es eng wird und man gerade schreibt: Knopf und Inhalt bleiben in jedem Bild, wo sie sind. */
    @Test
    fun dieLeisteWaechstNachObenUndDerKnopfBleibt() {
        mitLeiste(280.dp, 900.dp)
        compose.onNodeWithTag("feld").performSemanticsAction(SemanticsActions.RequestFocus)
        compose.runOnUiThread { scroll.dispatchRawDelta(20f) }
        compose.waitForIdle()
        warte(32)
        val knopf = oben(KNOPF)
        val anfang = oben("anfang")
        ausloesen()
        antworte(FALSCH)
        repeat(60) {
            warte(16)
            assertEquals("der Knopf steht ($it)", knopf, oben(KNOPF), 0.5f)
            assertEquals("der Inhalt auch", anfang, oben("anfang"), 0f)
        }
        compose.onNodeWithText(FALSCH.text).assertIsDisplayed()
    }

    @Test
    fun warManAmEndeBleibtDasEndeSichtbar() {
        mitLeiste(600.dp, 900.dp)
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(32)
        val abstand = oben(KNOPF) - oben("ende")
        ausloesen()
        antworte(FALSCH)
        repeat(60) {
            warte(16)
            assertEquals("in jedem Bild am Ende", scroll.maxValue, scroll.value)
        }
        assertTrue("der Grund liegt dazwischen", oben(KNOPF) - oben("ende") > abstand + 20f)
    }

    /** Steht der Knopf im Inhalt, waechst die Seite selbst. */
    @Test
    fun auchOhneLeisteBleibtDasEndeSichtbar() {
        zeige {
            Column(Modifier.height(400.dp)) {
                ScrollSeite(scroll = rememberScrollState().also { scroll = it }) {
                    Spacer(Modifier.height(500.dp))
                    Gruppe()
                    Text("Ende", Modifier.testTag("ende"))
                }
            }
        }
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(32)
        val ende = oben("ende")
        ausloesen()
        antworte(FALSCH)
        repeat(60) {
            warte(16)
            assertEquals("in jedem Bild am Ende", scroll.maxValue, scroll.value)
        }
        assertEquals(ende, oben("ende"), 0.4f)
        assertTrue("der Grund liegt dazwischen", oben("ende") - oben(KNOPF) > hoehe(KNOPF) + 20f)
    }

    /** Passte die Seite bisher ganz ins Fenster, war man nicht an ihrem Ende. */
    @Test
    fun eineSeiteOhneScrollwegBleibtOben() {
        mitLeiste(400.dp, 300.dp)
        ausloesen()
        scheitern()
        assertTrue("jetzt gibt es einen Scrollweg", scroll.maxValue > 0)
        assertEquals("sie bleibt trotzdem oben", 0, scroll.value)
    }

    @Test
    fun auchOhneLeisteBleibtDerKnopfSolangeDerGrundPasst() {
        zeige {
            Column(Modifier.height(400.dp)) {
                ScrollSeite(scroll = rememberScrollState().also { scroll = it }) {
                    Spacer(Modifier.height(200.dp))
                    Gruppe()
                    Spacer(Modifier.height(130.dp))
                }
            }
        }
        val knopf = oben(KNOPF)
        ausloesen()
        scheitern()
        assertTrue("jetzt gibt es einen Scrollweg", scroll.maxValue > 0)
        assertEquals("der Knopf bleibt, wo er war", knopf, oben(KNOPF), 0.5f)
    }

    /** Zu niedrig fuer Feld, Knopf und Grund: Die Leiste gehoert von Anfang an zur Seite, nicht erst mit dem Fehler. */
    @Test
    fun reichtDerPlatzNichtScrolltDieLeisteMit() {
        mitLeiste(240.dp, 500.dp)
        val anfangs = oben(KNOPF)
        compose.runOnUiThread { scroll.dispatchRawDelta(60f) }
        compose.waitForIdle()
        warte(32)
        assertEquals("sie scrollt mit", anfangs - 60f / DICHTE, oben(KNOPF), 0.4f)
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(32)
        val knopf = oben(KNOPF)
        ausloesen()
        antworte(FALSCH)
        repeat(60) {
            warte(16)
            assertEquals("der Knopf steht ($it)", knopf, oben(KNOPF), 0.5f)
        }
        compose.onNodeWithText(FALSCH.text).assertIsDisplayed()
    }

    /** Schmal und mit grosser Schrift braucht der laengste Grund mehr Zeilen als sonst. */
    @Test
    fun auchDerLaengsteGrundVerdecktDasFeldNicht() {
        schrift = 2f
        mitLeiste(440.dp, 500.dp, breite = 240.dp)
        ausloesen()
        scheitern(Knopffehler(PasswortTexte.PASSWORT_OFFEN))
        compose.runOnUiThread { scroll.dispatchRawDelta(-10_000f) }
        compose.waitForIdle()
        warte(32)
        assertEquals("das Feld ist ganz zu sehen", 56f, compose.onNodeWithTag("feld").fetchSemanticsNode().boundsInRoot.height / DICHTE, 0.5f)
    }

    /** Seite, die mitsamt Knopf scrollt; der Grund klappt ausserhalb des Fensters auf. */
    private fun formular(davor: Dp) = zeige {
        Column(Modifier.height(400.dp).verticalScroll(rememberScrollState().also { scroll = it })) {
            Spacer(Modifier.height(davor))
            Gruppe()
            Spacer(Modifier.height(600.dp))
        }
    }

    @Test
    fun istDerKnopfZuSehenFolgtDieSeiteDemGrund() {
        formular(davor = 340.dp)
        ausloesen()
        assertEquals("zum Laden reicht der Platz", 0, scroll.value)
        scheitern()
        warte(1_000)
        val grund = compose.onNodeWithText(FALSCH.text).fetchSemanticsNode().boundsInRoot
        assertTrue("der ganze Grund ist zu sehen", grund.bottom / DICHTE <= 400.5f)
        assertTrue("und nur so weit wie noetig", scroll.value / DICHTE < 60f)
        assertNull(meldungen.currentSnackbarData)
    }

    @Test
    fun werWeggescrolltHatWirdNichtZurueckgeholt() {
        formular(davor = 100.dp)
        ausloesen()
        warte(400)
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(32)
        val stand = scroll.value
        scheitern()
        assertTrue("nur der wachsende Inhalt", abs(scroll.value - stand) <= 1)
        assertEquals("die Seite meldet ihn", FALSCH.text, meldungen.currentSnackbarData?.visuals?.message)
        assertEquals(1, fehlerImpulse())
        compose.runOnUiThread { vorgang.fehlerVerwerfen() }
        compose.waitForIdle()
        warte(32)
        assertNull("bis man weitertippt", meldungen.currentSnackbarData)
    }

    private fun nah(a: Color, b: Color) = abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue) < 0.08f

    private companion object {
        const val KNOPF = "knopf"
        const val DICHTE = 3f
        val FALSCH = Knopffehler("E-Mail-Adresse oder Passwort stimmt nicht. Bitte prüfe beides und melde dich dann noch einmal an.")
        val OHNE_ANTWORT = Knopffehler("Keine Verbindung zum Server.", erneut = true)
    }
}
