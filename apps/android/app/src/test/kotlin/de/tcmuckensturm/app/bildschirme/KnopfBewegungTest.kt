package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.InputModeManager
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.home.Beispiele
import de.tcmuckensturm.app.bildschirme.plaetze.SpieleAbschnitte
import de.tcmuckensturm.app.bildschirme.plaetze.SpieleModell
import de.tcmuckensturm.app.bildschirme.plaetze.SpieleQuelle
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.random.Random
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Der Knopf taucht ein, die Flaeche fuer Tipps bleibt stehen (docs/design/bewegung.md, Abschnitt 2 und 5). */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h800dp-xxhdpi")
class KnopfBewegungTest {
    @get:Rule val compose = createComposeRule()

    private val impulse = mutableListOf<HapticFeedbackType>()
    private var tipps = 0

    private fun zeige(inhalt: @Composable () -> Unit) {
        val fuehler = object : HapticFeedback {
            override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
        }
        compose.setContent {
            CompositionLocalProvider(LocalHapticFeedback provides fuehler) { TcmTheme(dunkel = false) { Column { inhalt() } } }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    /** Wo die Beschriftung gerade gezeichnet wird: Sie macht jede Bewegung des Knopfs mit. */
    private fun text(name: String = "Speichern"): Rect = compose.onNodeWithText(name, useUnmergedTree = true).fetchSemanticsNode()
        .layoutInfo.coordinates.let { it.findRootCoordinates().localBoundingBoxOf(it, clipBounds = false) }

    private fun knopf(marke: String = KNOPF) = compose.onNodeWithTag(marke)

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    /** Wie tief der Knopf in jedem der naechsten Bilder steht, in dp. */
    private fun tiefen(anzahl: Int, ruhe: Rect, name: String = "Speichern") = List(anzahl) {
        compose.mainClock.advanceTimeByFrame()
        (text(name).center.y - ruhe.center.y) / DICHTE
    }

    /** Ganz unten: `tief` dp tiefer und insgesamt 4 dp schmaler, egal wie breit der Knopf ist. */
    private fun assertEingetaucht(ruhe: Rect, tief: Float = 2f, name: String = "Speichern", marke: String = KNOPF) {
        val breite = knopf(marke).fetchSemanticsNode().size.width
        assertEquals(tief, (text(name).center.y - ruhe.center.y) / DICHTE, 0.05f)
        assertEquals("schmaler in dp", 4f, (1f - text(name).width / ruhe.width) * breite / DICHTE, 0.1f)
    }

    /** Sperren oder Freigeben, bis es im naechsten Bild steht. */
    private fun sperren(aendern: () -> Unit) {
        compose.runOnUiThread(aendern)
        compose.waitForIdle()
        warte(16)
    }

    private fun druecken(marke: String = KNOPF) = knopf(marke).performTouchInput { down(center) }

    /** Druecken, sperren, loslassen, freigeben - schneller, als Compose den Druck im Scrollbereich meldet. */
    private fun kurzeSperre(nach: Long, setzen: (Boolean) -> Unit) {
        druecken()
        warte(nach)
        sperren { setzen(true) }
        knopf().performTouchInput { up() }
        sperren { setzen(false) }
    }

    @Test
    fun drueckenTauchtEinUndLoslassenFedertZurueck() {
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } }
        val ruhe = text()
        val flaeche = knopf().fetchSemanticsNode().touchBoundsInRoot

        druecken()
        warte(EINTAUCHEN_MIT_ANLAUF)
        assertEingetaucht(ruhe)
        assertEquals("die Flaeche fuer Tipps bleibt", flaeche, knopf().fetchSemanticsNode().touchBoundsInRoot)
        warte(1_000)
        assertEingetaucht(ruhe)
        assertEquals("erst beim Loslassen", 0, tipps)

        knopf().performTouchInput { up() }
        val zurueck = tiefen(30, ruhe)
        assertEquals("rund 9 % ueber die Ruhelage hinaus", -0.18f, zurueck.min(), 0.03f)
        assertTrue("nach 420 ms in Ruhe: $zurueck", zurueck.drop(28).all { it == 0f })
        assertEquals(ruhe, text())
        assertEquals(1, tipps)
        assertEquals(listOf(HapticFeedbackType.ContextClick), impulse)
    }

    @Test
    fun schmaleUndKleineKnoepfe() {
        zeige {
            Hauptknopf("Ok", Modifier.width(90.dp).testTag("schmal")) {}
            Zweitknopf("Mitspielen", Modifier.testTag("klein"), klein = true) {}
        }
        for ((marke, name, tief) in listOf(Triple("schmal", "Ok", 2f), Triple("klein", "Mitspielen", 1f))) {
            val ruhe = text(name)
            druecken(marke)
            warte(EINTAUCHEN_MIT_ANLAUF)
            assertEingetaucht(ruhe, tief, name, marke)
            knopf(marke).performTouchInput { up() }
            warte(1_000)
        }
    }

    /** Im Scrollbereich meldet Compose einen kurzen Tipp erst beim Loslassen, wenn der Knopf schon laedt. */
    @Test
    fun kurzerTippTauchtGanzEin() {
        var laeuft by mutableStateOf(false)
        imScrollbereich { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++; laeuft = true } }
        val ruhe = text()
        knopf().performTouchInput { down(center); advanceEventTime(20); up() }
        val weg = tiefen(40, ruhe)
        assertEquals(2f, weg.max(), 0.05f)
        assertEquals(0f, weg.last())
        assertEquals(1, tipps)
        assertEquals(1, impulse.size)
    }

    @Test
    fun wischenUeberDenKnopfLoestNichtsAus() {
        imScrollbereich()
        val oben = knopf().fetchSemanticsNode().positionInRoot.y
        val abstand = text().center.y - oben
        val lagen = mutableListOf<Float>()
        knopf().performTouchInput { down(center) }
        repeat(12) {
            knopf().performTouchInput { moveBy(Offset(0f, -30f)) }
            warte(16)
            lagen += text().center.y - knopf().fetchSemanticsNode().positionInRoot.y
        }
        knopf().performTouchInput { up() }
        repeat(20) {
            warte(16)
            lagen += text().center.y - knopf().fetchSemanticsNode().positionInRoot.y
        }
        assertTrue("es wurde gescrollt", knopf().fetchSemanticsNode().positionInRoot.y < oben - 100)
        assertTrue("Knopf bleibt in Ruhe: $lagen", lagen.all { kotlin.math.abs(it - abstand) < 0.5f })
        assertEquals(0, tipps)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)
    }

    @Test
    fun auchVomGesperrtenKnopfAusLaesstSichScrollen() {
        imScrollbereich { Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = true) { tipps++ } }
        val oben = knopf().fetchSemanticsNode().positionInRoot.y
        knopf().performTouchInput { down(center) }
        repeat(12) {
            knopf().performTouchInput { moveBy(Offset(0f, -30f)) }
            warte(16)
        }
        knopf().performTouchInput { up() }
        warte(500)
        assertTrue(knopf().fetchSemanticsNode().positionInRoot.y < oben - 100)
        assertEquals(0, tipps)
    }

    /** Langsam gewischt ist der Finger nach 100 ms schon unterwegs, aber noch kein Wischen. Dann entscheidet das Loslassen. */
    @Test
    fun langsamesWischenLoestNichtsAusEinWackligerTippSchon() {
        imScrollbereich()
        // Rund 30 dp je Sekunde: nach 220 ms sind es 7 dp, gescrollt wird ab 8 dp.
        fun langsam(ruhe: Rect) {
            knopf().performTouchInput { down(center) }
            repeat(7) {
                knopf().performTouchInput { moveBy(Offset(0f, -3f)) }
                assertEquals(0f, tiefen(1, ruhe).single(), 0.01f)
            }
        }
        val oben = text()
        langsam(oben)
        repeat(12) { knopf().performTouchInput { moveBy(Offset(0f, -10f)) } }
        knopf().performTouchInput { up() }
        warte(1_000)
        val ruhe = text()
        assertTrue("es wurde gescrollt", ruhe.top < oben.top - 50)
        assertEquals(0, tipps)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)

        langsam(ruhe)
        knopf().performTouchInput { up() }
        val weg = tiefen(40, ruhe)
        assertEquals(2f, weg.max(), 0.05f)
        assertEquals(0f, weg.last())
        assertEquals(1, tipps)
        assertEquals(1, impulse.size)
    }

    @Test
    fun wegziehenBrichtAbUndFedertSofortZurueck() {
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } }
        val ruhe = text()
        druecken()
        warte(48)
        val unterwegs = (text().center.y - ruhe.center.y) / DICHTE
        assertTrue("noch auf dem Weg: $unterwegs", unterwegs > 0.2f && unterwegs < 1.95f)
        knopf().performTouchInput { moveTo(Offset(centerX, bottom + 300f)) }
        val weg = tiefen(40, ruhe)
        assertTrue("nicht erst noch ganz hinunter: $weg", weg.max() < 1.95f)
        knopf().performTouchInput { up() }
        warte(100)
        assertEquals(ruhe, text())
        assertEquals(0, tipps)
    }

    /** Eingetaucht ist das Bild am Rand 2 dp schmaler. Der Tipp dort zaehlt trotzdem. */
    @Test
    fun tippAmRandZaehlt() {
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } }
        for (ort in listOf<(androidx.compose.ui.test.TouchInjectionScope) -> Offset>({ it.centerLeft }, { it.centerRight - Offset(1f, 0f) }, { it.topCenter })) {
            knopf().performTouchInput { down(ort(this)) }
            warte(300)
            knopf().performTouchInput { up() }
            warte(1_000)
        }
        assertEquals(3, tipps)
    }

    @Test
    fun erneutesDrueckenImRueckfedernTauchtWiederEin() {
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } }
        val ruhe = text()
        druecken()
        warte(200)
        knopf().performTouchInput { up() }
        warte(64)
        druecken()
        warte(EINTAUCHEN_MIT_ANLAUF)
        assertEingetaucht(ruhe)
        knopf().performTouchInput { up() }
        warte(1_000)
        assertEquals(ruhe, text())
        assertEquals(2, tipps)
    }

    /** Kommt der naechste Druck, bevor die Feder den Knopf sichtbar bewegt hat, loest er sie trotzdem ab. */
    @Test
    fun sofortWiederGedruecktBleibtDerKnopfUnten() {
        var ruht by mutableStateOf(false)
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = ruht, beiGesperrt = {}) { tipps++ } }
        val ruhe = text()
        for (pause in listOf(0L, 16L, 32L)) {
            druecken()
            warte(300)
            knopf().performTouchInput { up() }
            warte(pause)
            druecken()
            warte(300)
            assertEquals("nach $pause ms", 2f, (text().center.y - ruhe.center.y) / DICHTE, 0.05f)
            // Ebenso, wenn der Knopf unter dem Finger nur ein Bild lang ruht.
            sperren { ruht = true }
            sperren { ruht = false }
            warte(300)
            assertEquals("nach kurzer Sperre", 2f, (text().center.y - ruhe.center.y) / DICHTE, 0.05f)
            knopf().performTouchInput { up() }
            warte(1_000)
            assertEquals(ruhe, text())
        }
    }

    @Test
    fun gesperrtBewegtSichNicht() {
        var hilfe = 0
        zeige {
            Hauptknopf("Speichern", Modifier.testTag("aus"), gesperrt = true) { tipps++ }
            Hauptknopf("Weiter", Modifier.testTag("hilfe"), gesperrt = true, beiGesperrt = { hilfe++ }) { tipps++ }
            GrossKnopf("Buchen", Modifier.testTag("gross"), gesperrt = true, beiGesperrt = { hilfe++ }) { tipps++ }
        }
        for ((marke, name) in listOf("aus" to "Speichern", "hilfe" to "Weiter", "gross" to "Buchen")) {
            val ruhe = text(name)
            druecken(marke)
            assertEquals(marke, setOf(0f), tiefen(10, ruhe, name).toSet())
            knopf(marke).performTouchInput { up() }
            assertEquals(marke, setOf(0f), tiefen(10, ruhe, name).toSet())
        }
        assertEquals("der Hinweis am gesperrten Knopf bleibt", 2, hilfe)
        assertEquals(0, tipps)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)
    }

    /** Wird der graue Knopf unter dem Finger frei, galt der Tipp noch dem Hinweis: Loslassen bucht nichts (TCM-174). */
    @Test
    fun freigabeUnterDemFingerLoestNichtsAus() {
        var gesperrt by mutableStateOf(true)
        var hilfe = 0
        zeige { GrossKnopf("Buchen", Modifier.testTag(KNOPF), gesperrt = gesperrt, beiGesperrt = { hilfe++ }) { tipps++ } }
        val ruhe = text("Buchen")
        druecken()
        warte(300)
        sperren { gesperrt = false }
        knopf().performTouchInput { up() }
        warte(1_000)
        assertEquals(0, tipps)
        assertEquals(0, hilfe)
        assertEquals(ruhe, text("Buchen"))
        knopf().performTouchInput { down(center); up() }
        warte(1_000)
        assertEquals("der naechste Tipp zaehlt", 1, tipps)
    }

    /** Ein Tipp auf den inzwischen gesperrten Knopf darf das Zurueckfedern nicht anhalten. */
    @Test
    fun hinweisImRueckfedernLaesstDenKnopfNichtUntenStehen() {
        var gesperrt by mutableStateOf(false)
        var hilfe = 0
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = gesperrt, beiGesperrt = { hilfe++ }) { gesperrt = true } }
        val ruhe = text()
        repeat(2) {
            knopf().performTouchInput { down(center); up() }
            warte(112)
        }
        warte(1_000)
        assertEquals(1, hilfe)
        assertEquals(ruhe, text())
    }

    @Test
    fun ladenLaesstDenKnopfZurueckUndHaeltIhnStill() {
        var laeuft by mutableStateOf(false)
        zeige { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++; laeuft = true } }
        val ruhe = text().center.y
        fun tiefe() = (text().center.y - ruhe) / DICHTE

        // Gesperrt wird mitten im Druck, etwa weil ein Nachladen beginnt.
        druecken()
        warte(200)
        assertEquals(2f, tiefe(), 0.05f)
        compose.runOnUiThread { laeuft = true }
        compose.waitForIdle()
        warte(1_000)
        assertEquals(0f, tiefe(), 0.01f)
        knopf().performTouchInput { up() }
        druecken()
        warte(200)
        assertEquals("laedt schon", 0f, tiefe(), 0.01f)
        knopf().performTouchInput { up() }
        assertEquals(0, tipps)

        // Nach dem Laden geht es wieder; ein Doppeltipp loest genau einmal aus.
        compose.runOnUiThread { laeuft = false }
        compose.waitForIdle()
        warte(200)
        repeat(2) {
            knopf().performTouchInput { down(center); up() }
            warte(100)
        }
        warte(1_000)
        assertEquals(0f, tiefe(), 0.01f)
        assertEquals(1, tipps)
    }

    /** Compose meldet den Druck im Scrollbereich verspaetet, und zwar auch noch, wenn der Knopf inzwischen gesperrt ist. */
    @Test
    fun sperreVorDemVerspaetetenDruckLaesstIhnNichtUntenStehen() {
        var laeuft by mutableStateOf(false)
        imScrollbereich { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ } }
        druecken()
        warte(32)
        compose.runOnUiThread { laeuft = true }
        compose.waitForIdle()
        warte(32)
        val ruhe = text()
        assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
        knopf().performTouchInput { up() }
        assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
        assertEquals(0, tipps)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)
    }

    /** Gesperrt unter dem Finger: Der Knopf federt sofort zurueck, auch wenn er fuer den Hinweis noch Tipps annimmt. */
    @Test
    fun sperreUnterDemFingerLaesstDenKnopfLos() {
        var gesperrt by mutableStateOf(false)
        var hilfe = 0
        zeige { GrossKnopf("Speichern", Modifier.testTag(KNOPF), gesperrt = gesperrt, beiGesperrt = { hilfe++ }) { tipps++ } }
        val ruhe = text()
        for (gehalten in listOf(48L, 300L)) {
            druecken()
            warte(gehalten)
            val vorher = (text().center.y - ruhe.center.y) / DICHTE
            assertTrue("eingetaucht: $vorher", vorher > 0.2f)
            sperren { gesperrt = true }
            val weg = tiefen(40, ruhe)
            assertTrue("geht nicht weiter hinunter: $weg", weg.max() <= vorher + 0.6f && weg.max() == weg.first())
            assertEquals(0f, weg.last())
            knopf().performTouchInput { up() }
            assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
            sperren { gesperrt = false }
        }
        assertEquals("der Hinweis kommt trotzdem", 2, hilfe)
        assertEquals(0, tipps)
        assertEquals(2, impulse.size)

        // Wieder frei, und der Finger liegt noch: Loslassen waere jetzt ein Tipp. Der Impuls dazu kam schon.
        druecken()
        warte(300)
        sperren { gesperrt = true }
        warte(1_000)
        sperren { gesperrt = false }
        warte(EINTAUCHEN_MIT_ANLAUF)
        assertEingetaucht(ruhe)
        knopf().performTouchInput { up() }
        warte(1_000)
        assertEquals(ruhe, text())
        assertEquals(1, tipps)
        assertEquals(3, impulse.size)
    }

    /** Liegt der Finger nach der kurzen Sperre noch, zaehlt sein Tipp. Eintauchen und Impuls kommen dann mit dem Loslassen. */
    @Test
    fun kurzeSperreUnterDemFingerZeigtDenTippBeimLoslassen() {
        var laeuft by mutableStateOf(false)
        imScrollbereich { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ } }
        val ruhe = text()
        druecken()
        warte(32)
        sperren { laeuft = true }
        sperren { laeuft = false }
        assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
        assertEquals(emptyList<HapticFeedbackType>(), impulse)
        knopf().performTouchInput { up() }
        val weg = tiefen(40, ruhe)
        assertEquals(2f, weg.max(), 0.05f)
        assertEquals(0f, weg.last())
        assertEquals(1, tipps)
        assertEquals(1, impulse.size)
    }

    /** Nach einer kurzen Sperre zaehlt nur der neue Druck. Was Compose vom alten noch meldet, bewegt nichts und stoert ihn nicht. */
    @Test
    fun naechsterDruckNachKurzerSperreTauchtGleichEin() {
        var art by mutableStateOf("laedt")
        var sperre by mutableStateOf(false)
        var hilfe = 0
        zeige {
            Column(Modifier.height(300.dp).then(if (art == "ohne Scrollen") Modifier else Modifier.verticalScroll(rememberScrollState()))) {
                if (art == "mit Hinweis") {
                    Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = sperre, beiGesperrt = { hilfe++ }) { tipps++ }
                } else {
                    GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = sperre) { tipps++ }
                }
                Spacer(Modifier.height(900.dp))
            }
        }
        // 80: Der alte Druck ist beim naechsten Aufsetzen schon gemeldet, bei 0 kommt er erst waehrenddessen.
        for (bereich in listOf("laedt", "ohne Scrollen", "mit Hinweis")) for (pause in listOf(0L, 80L)) {
            val fall = "$bereich, $pause ms"
            sperren { art = bereich }
            val ruhe = text()
            tipps = 0
            kurzeSperre(32) { sperre = it }
            warte(pause)
            impulse.clear()
            knopf().performTouchInput { down(center + Offset(82f, 19f)) }
            warte(300)
            assertEingetaucht(ruhe)
            knopf().performTouchInput { up() }
            warte(1_000)
            assertEquals(fall, ruhe, text())
            assertEquals(fall, 1, tipps)
            assertEquals(fall, 1, impulse.size)
        }
        assertEquals("der Hinweis kommt trotzdem", 2, hilfe)
    }

    /** Drei Finger kurz nacheinander, der erste durch die Sperre verfallen: je Tipp ein Impuls, beim Scrollen keiner. */
    @Test
    fun verspaeteterDruckGibtKeinenImpuls() {
        var laeuft by mutableStateOf(false)
        imScrollbereich { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ } }
        for (scrollt in listOf(false, true)) {
            tipps = 0
            impulse.clear()
            kurzeSperre(16) { laeuft = it }
            knopf().performTouchInput { down(center + Offset(64f, 0f)); advanceEventTime(10); up() }
            warte(16)
            druecken()
            warte(48)
            if (scrollt) knopf().performTouchInput { moveBy(Offset(0f, -50f)); moveBy(Offset(0f, -70f)) }
            warte(300)
            knopf().performTouchInput { up() }
            warte(1_000)
            assertEquals("scrollt: $scrollt", if (scrollt) 1 else 2, tipps)
            assertEquals("scrollt: $scrollt", tipps, impulse.size)
        }
    }

    /** Enter und Leertaste tauchen beim Druecken ein, auch nach einer kurzen Sperre. Ueberlappen sie, zaehlen beide. */
    @Test
    fun tastenTauchenEin() {
        var laeuft by mutableStateOf(false)
        lateinit var eingabe: InputModeManager
        imScrollbereich {
            eingabe = LocalInputModeManager.current
            GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ }
        }
        val ruhe = text()
        kurzeSperre(32) { laeuft = it }
        warte(1_000)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)

        val ohneFokus = helligkeitOben(KNOPF)
        compose.runOnIdle { eingabe.requestInputMode(InputMode.Keyboard) }
        knopf().performSemanticsAction(SemanticsActions.RequestFocus)
        warte(1_000)
        assertTrue("Fokus ist zu sehen", kotlin.math.abs(helligkeitOben(KNOPF) - ohneFokus) > 0.01f)
        for (taste in listOf(Key.Spacebar, Key.Enter)) {
            knopf().performKeyInput { keyDown(taste) }
            warte(EINTAUCHEN_MIT_ANLAUF)
            assertEingetaucht(ruhe)
            knopf().performKeyInput { keyUp(taste) }
            warte(1_000)
            assertEquals(ruhe, text())
        }
        knopf().performKeyInput { keyDown(Key.Enter) }
        warte(144)
        knopf().performKeyInput { keyDown(Key.Spacebar) }
        warte(144)
        knopf().performKeyInput { keyUp(Key.Enter) }
        warte(1_000)
        assertEingetaucht(ruhe)
        knopf().performKeyInput { keyUp(Key.Spacebar) }
        warte(1_000)
        assertEquals(ruhe, text())
        knopf().assertIsFocused()
        assertEquals(4, tipps)
        assertEquals(4, impulse.size)
    }

    /** Nimmt der gesperrte Knopf fuer den Hinweis noch Tipps an, behaelt er Fokus, Fokusanzeige und die gehaltene Taste. */
    @Test
    fun sperreMitHinweisLaesstDenFokusStehen() {
        var gesperrt by mutableStateOf(false)
        lateinit var eingabe: InputModeManager
        zeige {
            eingabe = LocalInputModeManager.current
            Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = gesperrt, beiGesperrt = {}) { tipps++ }
        }
        val ohneFokus = helligkeitOben(KNOPF)
        compose.runOnIdle { eingabe.requestInputMode(InputMode.Keyboard) }
        knopf().performSemanticsAction(SemanticsActions.RequestFocus)
        warte(1_000)
        val mitFokus = helligkeitOben(KNOPF)
        assertTrue("Fokus ist zu sehen: $ohneFokus, $mitFokus", kotlin.math.abs(mitFokus - ohneFokus) > 0.01f)
        knopf().performKeyInput { keyDown(Key.Enter) }
        sperren { gesperrt = true }
        sperren { gesperrt = false }
        knopf().performKeyInput { keyUp(Key.Enter) }
        warte(1_000)
        knopf().assertIsFocused()
        assertEquals(mitFokus, helligkeitOben(KNOPF), 0.001f)
        assertEquals(1, tipps)
        assertEquals(1, impulse.size)
    }

    /** Der letzte freie Platz ist belegt, das naechste Spiel rueckt nach: Sein Knopf wurde nicht gedrueckt und steht still. */
    @Test
    fun nachrueckendesSpielBleibtInRuhe() {
        val (a, b) = listOf("Einzel", "Doppel").mapIndexed { i, art -> Beispiele.offen[i].copy(artName = art, frei = 1, binDabei = false) }
        val antwort = CompletableDeferred<Unit>()
        val quelle = object : SpieleQuelle {
            override suspend fun offeneSpiele() = if (antwort.isCompleted) listOf(b) else listOf(a, b)
            override suspend fun meineBuchungen() = Beispiele.termine
            override suspend fun spieleMit(bookingId: String): PlatzErgebnis {
                antwort.await()
                tipps++
                return PlatzErgebnis(true, "Du spielst mit.")
            }
        }
        val spiele = SpieleModell(quelle, uhr = { Beispiele.jetzt }, bereich = CoroutineScope(Dispatchers.Unconfined), live = false)
        runBlocking { spiele.laden() }
        zeige { Column(Modifier.height(780.dp).verticalScroll(rememberScrollState())) { SpieleAbschnitte(spiele, offeneZuerst = true, zuBelegung = {}) {} } }
        fun eintrag(art: String) = compose.onNode(hasContentDescription("Mitspielen: $art", substring = true))
        fun breite() = compose.onAllNodesWithText("Mitspielen", useUnmergedTree = true).onFirst().fetchSemanticsNode()
            .layoutInfo.coordinates.let { it.findRootCoordinates().localBoundingBoxOf(it, clipBounds = false) }.width

        val ruhe = breite()
        eintrag("Einzel").performTouchInput { down(center); advanceEventTime(32); up() }
        warte(96)
        assertTrue("der getippte Knopf ist unterwegs", breite() < ruhe - 1f)
        sperren { antwort.complete(Unit) }
        eintrag("Einzel").assertDoesNotExist()
        eintrag("Doppel").assertExists()
        assertEquals(setOf(ruhe), List(12) { warte(16); breite() }.toSet())
        assertEquals(1, tipps)
    }

    /**
     * Egal in welcher Folge gedrueckt, gewischt, gesperrt und getippt wird: Danach
     * steht der Knopf in Ruhe, niemand hat doppelt gespuert, und der naechste
     * Druck taucht ganz normal ein.
     */
    @Test
    fun nachJederFolgeStehtDerKnopfInRuhe() {
        var laeuft by mutableStateOf(false)
        var hinweis by mutableStateOf(false)
        var frei by mutableStateOf(false)
        val rolle = ScrollState(0)
        lateinit var druck: Knopfdruck
        lateinit var eingabe: InputModeManager
        zeige {
            eingabe = LocalInputModeManager.current
            Column(Modifier.height(300.dp).then(if (frei) Modifier else Modifier.verticalScroll(rolle))) {
                druck = rememberKnopfdruck(gesperrt = laeuft && !hinweis, ruht = laeuft)
                Box(Modifier.size(200.dp, 100.dp).testTag(KNOPF).druckbar(druck) { tipps++ }.eintauchen(druck, Kapsel, TcmTheme.farben.blue))
                Spacer(Modifier.height(900.dp))
            }
        }
        val zufall = Random(387)
        repeat(400) { lauf ->
            sperren { frei = lauf % 4 == 0; hinweis = lauf % 3 == 0 }
            impulse.clear()
            val folge = mutableListOf<String>()
            val finger = mutableSetOf<Int>()
            var taste = false
            var gedrueckt = 0
            repeat(zufall.nextInt(3, 14)) {
                val schritt = listOf("ab", "ab", "auf", "auf", "weg", "ruck", "zweiter", "sperren", "sperren", "taste", "abbruch").random(zufall)
                folge += schritt
                when (schritt) {
                    "ab" -> if (finger.isEmpty()) { knopf().performTouchInput { down(0, Offset(50f + zufall.nextInt(3) * 40f, 60f)) }; finger += 0; gedrueckt++ }
                    "zweiter" -> if (finger == setOf(0)) { knopf().performTouchInput { down(1, Offset(200f, 100f)) }; finger += 1 }
                    "auf" -> finger.firstOrNull()?.let { f -> knopf().performTouchInput { up(f) }; finger -= f }
                    "weg" -> finger.firstOrNull()?.let { f -> knopf().performTouchInput { moveBy(f, Offset(0f, 900f)) } }
                    "ruck" -> finger.firstOrNull()?.let { f -> knopf().performTouchInput { moveBy(f, Offset(0f, 9f)) } }
                    "abbruch" -> if (finger.isNotEmpty()) { knopf().performTouchInput { cancel() }; finger.clear() }
                    "sperren" -> compose.runOnUiThread { laeuft = !laeuft }
                    "taste" -> if (taste) {
                        knopf().performKeyInput { keyUp(Key.Enter) }
                        taste = false
                    } else if (finger.isEmpty() && !laeuft) {
                        sperren { eingabe.requestInputMode(InputMode.Keyboard) }
                        knopf().performSemanticsAction(SemanticsActions.RequestFocus)
                        knopf().performKeyInput { keyDown(Key.Enter) }
                        taste = true
                        gedrueckt++
                    }
                }
                val pause = listOf(0L, 16L, 32L, 48L, 112L).random(zufall)
                folge += "$pause"
                warte(pause)
            }
            finger.toList().forEach { f -> knopf().performTouchInput { up(f) } }
            if (taste) knopf().performKeyInput { keyUp(Key.Enter) }
            val fall = "Lauf $lauf: $folge"
            warte(1_000)
            assertEquals(fall, 0f, druck.tiefe.value)
            assertTrue("$fall: ${impulse.size} Impulse, $gedrueckt Druecke", impulse.size <= gedrueckt)

            // Ein Schubs beim Loslassen kann den Knopf aus dem Bild gerollt haben.
            sperren { laeuft = false; rolle.dispatchRawDelta(-10_000f) }
            impulse.clear()
            tipps = 0
            druecken()
            warte(250)
            assertEquals(fall, 1f, druck.tiefe.value)
            knopf().performTouchInput { up() }
            warte(1_000)
            assertEquals(fall, 0f, druck.tiefe.value)
            assertEquals(fall, 1, tipps)
            assertEquals(fall, 1, impulse.size)
        }
    }

    @Test
    fun nachbarnBewegenSichNicht() {
        zeige {
            Row {
                Hauptknopf("Speichern", Modifier.weight(1f).testTag(KNOPF)) {}
                Zweitknopf("Zurück", Modifier.weight(1f)) {}
            }
        }
        val ruhe = text()
        val daneben = text("Zurück")
        druecken()
        warte(EINTAUCHEN_MIT_ANLAUF)
        assertEingetaucht(ruhe)
        assertEquals(daneben, text("Zurück"))
    }

    /** "Animationen entfernen": nichts bewegt sich, nur Schatten oder Toenung blenden ein. Tipp und Haptik bleiben. */
    @Test
    fun ohneAnimationenBlendetNurDieFlaeche() {
        Settings.Global.putFloat(
            ApplicationProvider.getApplicationContext<Context>().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f,
        )
        zeige {
            Hauptknopf("Speichern", Modifier.testTag("schatten")) { tipps++ }
            LeiserKnopf("Doch nicht", Modifier.testTag("toenung")) { tipps++ }
        }
        for ((marke, name) in listOf("schatten" to "Speichern", "toenung" to "Doch nicht")) {
            val ruhe = text(name)
            val hell = helligkeitOben(marke)
            druecken(marke)
            assertEquals(setOf(0f), tiefen(12, ruhe, name).toSet())
            assertTrue(marke, helligkeitOben(marke) < hell * 0.95f)
            knopf(marke).performTouchInput { up() }
            assertEquals(setOf(0f), tiefen(12, ruhe, name).toSet())
        }
        assertEquals(2, tipps)
        assertEquals(1, impulse.size)
    }

    /** TalkBack drueckt nicht, sondern ruft die Aktion direkt auf. */
    @Test
    fun talkBackLoestGenauEinmalAus() {
        zeige { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } }
        val ruhe = text()
        assertEquals(Role.Button, knopf().fetchSemanticsNode().config[SemanticsProperties.Role])
        knopf().performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(setOf(0f), tiefen(12, ruhe).toSet())
        assertEquals(1, tipps)
    }

    /** Haupt- und Zweitknoepfe geben einen Impuls, Text- und Symbolknoepfe nicht. */
    @Test
    fun haptikNurBeiHauptUndZweitknoepfen() {
        zeige {
            Hauptknopf("Speichern", Modifier.testTag("haupt")) {}
            Hauptknopf("Verdrängen", Modifier.testTag("rot"), rot = true) {}
            Zweitknopf("Mitspielen", Modifier.testTag("zweit")) {}
            GrossKnopf("Weiter", Modifier.testTag("gross")) {}
            LeiserKnopf("Doch nicht", Modifier.testTag("leise")) {}
            GrossKnopf("Später", Modifier.testTag("text"), stil = GrossStil.TEXT) {}
        }
        val anzahl = listOf("haupt", "rot", "zweit", "gross", "leise", "text").associateWith { marke ->
            impulse.clear()
            knopf(marke).performTouchInput { down(center); up() }
            warte(1_000)
            impulse.size
        }
        assertEquals(mapOf("haupt" to 1, "rot" to 1, "zweit" to 1, "gross" to 1, "leise" to 0, "text" to 0), anzahl)
    }

    /** Helligkeit knapp unter der Oberkante, neben dem Text. */
    private fun helligkeitOben(marke: String): Float = knopf(marke).captureToImage().toPixelMap().let { it[it.width / 4, (3 * DICHTE).toInt()].luminance() }

    private fun imScrollbereich(
        inhalt: @Composable () -> Unit = { Hauptknopf("Speichern", Modifier.testTag(KNOPF)) { tipps++ } },
    ) = zeige {
        Column(Modifier.height(300.dp).verticalScroll(rememberScrollState())) {
            Spacer(Modifier.height(200.dp))
            inhalt()
            Spacer(Modifier.height(900.dp))
        }
    }

    private companion object {
        const val KNOPF = "knopf"
        const val DICHTE = 3f

        /** 80 ms und die Bilder, bis der Druck angekommen ist. */
        const val EINTAUCHEN_MIT_ANLAUF = 128L
    }
}
