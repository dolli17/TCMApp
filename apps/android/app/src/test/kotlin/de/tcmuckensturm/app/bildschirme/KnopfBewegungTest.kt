package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import androidx.compose.foundation.interaction.PressInteraction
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
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.random.Random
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

    /** Was nicht zaehlt, darf das Zurueckfedern nicht anhalten: ein Tipp auf den inzwischen gesperrten Knopf, eine zweite Taste. */
    @Test
    fun andereDrueckeLassenDenKnopfNichtUntenStehen() {
        var gesperrt by mutableStateOf(false)
        var hilfe = 0
        lateinit var druck: Knopfdruck
        zeige {
            Hauptknopf("Speichern", Modifier.testTag(KNOPF), gesperrt = gesperrt, beiGesperrt = { hilfe++ }) { gesperrt = true }
            druck = rememberKnopfdruck()
            Box(Modifier.eintauchen(druck, Kapsel, TcmTheme.farben.blue)) { Text("Taste") }
        }
        val ruhe = text()
        repeat(2) {
            knopf().performTouchInput { down(center); up() }
            warte(112)
        }
        warte(1_000)
        assertEquals(1, hilfe)
        assertEquals(ruhe, text())

        val taste = text("Taste")
        val (enter, leer) = List(2) { PressInteraction.Press(Offset.Zero) }
        for (i in listOf(enter, leer, PressInteraction.Release(leer), PressInteraction.Release(enter))) {
            druck.quelle.tryEmit(i)
            warte(112)
        }
        warte(1_000)
        assertEquals(taste, text("Taste"))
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

    /**
     * Losgelassen, waehrend der Knopf kurz gesperrt ist: Den verspaeteten Druck
     * meldet Compose trotzdem noch, ein Loslassen dazu nie. `zweiter`: Gleich
     * danach kommt an derselben Stelle der naechste Finger.
     */
    @Test
    fun kurzeSperreLaesstDenKnopfNichtUntenStehen() {
        var laeuft by mutableStateOf(false)
        imScrollbereich {
            GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ }
            Knopf("Mitspielen", Modifier.testTag("klein"), groesse = Knopfgroesse.KLEIN, gesperrt = laeuft) { tipps++ }
        }
        for ((marke, name) in listOf(KNOPF to "Speichern", "klein" to "Mitspielen")) for (dauer in listOf(16L, 48L)) for (zweiter in listOf("", "tippt", "haelt", "wischt")) {
            val fall = "$name, $dauer ms gesperrt, zweiter Finger $zweiter"
            val ruhe = text(name)
            tipps = 0
            impulse.clear()
            druecken(marke)
            warte(32)
            sperren { laeuft = true }
            knopf(marke).performTouchInput { up() }
            warte(dauer - 16)
            sperren { laeuft = false }
            if (zweiter != "") druecken(marke)
            if (zweiter == "tippt") knopf(marke).performTouchInput { up() }
            // Der Druck des ersten Fingers kaeme jetzt, der des zweiten erst nach 100 ms.
            val weg = tiefen(6, ruhe, name)
            if (zweiter == "tippt") assertTrue(fall, weg.max() > 0.9f) else assertEquals(fall, setOf(0f), weg.toSet())
            if (zweiter == "wischt") knopf(marke).performTouchInput { moveBy(Offset(0f, -90f)); moveBy(Offset(0f, 90f)) }
            warte(300)
            if (zweiter == "haelt") assertTrue(fall, (text(name).center.y - ruhe.center.y) / DICHTE > 0.9f)
            if (zweiter == "haelt" || zweiter == "wischt") knopf(marke).performTouchInput { up() }
            warte(1_000)
            assertEquals(fall, ruhe, text(name))
            assertEquals(fall, if (zweiter == "tippt" || zweiter == "haelt") 1 else 0, tipps)
            assertEquals(fall, tipps, impulse.size)
        }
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
    }

    /** Liegt der Finger nach der kurzen Sperre noch, zaehlt sein Tipp wie bisher. Bewegt wird aber nichts mehr. */
    @Test
    fun kurzeSperreUnterDemFingerBewegtNichts() {
        var laeuft by mutableStateOf(false)
        imScrollbereich { GrossKnopf("Speichern", Modifier.testTag(KNOPF), laeuft = laeuft) { tipps++ } }
        val ruhe = text()
        druecken()
        warte(32)
        sperren { laeuft = true }
        sperren { laeuft = false }
        assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
        knopf().performTouchInput { up() }
        assertEquals(setOf(0f), tiefen(20, ruhe).toSet())
        assertEquals(1, tipps)
        assertEquals(emptyList<HapticFeedbackType>(), impulse)
    }

    /** Egal in welcher Folge gedrueckt, gewischt, gesperrt und getippt wird: Ohne Finger steht der Knopf in Ruhe. */
    @Test
    fun ohneFingerStehtKeinKnopfUnten() {
        var laeuft by mutableStateOf(false)
        var frei by mutableStateOf(false)
        lateinit var druck: Knopfdruck
        zeige {
            Column(Modifier.height(300.dp).then(if (frei) Modifier else Modifier.verticalScroll(rememberScrollState()))) {
                druck = rememberKnopfdruck(ruht = laeuft)
                Box(Modifier.size(200.dp, 100.dp).testTag(KNOPF).druckbar(druck, gesperrt = laeuft) { tipps++ }.eintauchen(druck, Kapsel, TcmTheme.farben.blue))
                Spacer(Modifier.height(900.dp))
            }
        }
        val zufall = Random(387)
        repeat(400) { lauf ->
            frei = lauf % 4 == 0
            warte(32)
            val folge = mutableListOf<String>()
            val finger = mutableSetOf<Int>()
            var taste: PressInteraction.Press? = null
            repeat(zufall.nextInt(3, 14)) {
                val schritt = listOf("ab", "ab", "auf", "auf", "weg", "ruck", "zweiter", "sperren", "sperren", "taste", "abbruch").random(zufall)
                folge += schritt
                val flaeche = compose.onNodeWithTag(KNOPF)
                when (schritt) {
                    "ab" -> if (finger.isEmpty()) { flaeche.performTouchInput { down(0, Offset(50f + zufall.nextInt(3) * 40f, 60f)) }; finger += 0 }
                    "zweiter" -> if (finger == setOf(0)) { flaeche.performTouchInput { down(1, Offset(200f, 100f)) }; finger += 1 }
                    "auf" -> finger.firstOrNull()?.let { f -> flaeche.performTouchInput { up(f) }; finger -= f }
                    "weg" -> finger.firstOrNull()?.let { f -> flaeche.performTouchInput { moveBy(f, Offset(0f, 900f)) } }
                    "ruck" -> finger.firstOrNull()?.let { f -> flaeche.performTouchInput { moveBy(f, Offset(0f, 9f)) } }
                    "abbruch" -> if (finger.isNotEmpty()) { flaeche.performTouchInput { cancel() }; finger.clear() }
                    "sperren" -> compose.runOnUiThread { laeuft = !laeuft }
                    "taste" -> {
                        val alt = taste
                        taste = if (alt == null) PressInteraction.Press(Offset.Zero) else null
                        druck.quelle.tryEmit(taste ?: PressInteraction.Release(alt!!))
                    }
                }
                val pause = listOf(0L, 16L, 32L, 48L, 112L).random(zufall)
                folge += "$pause"
                warte(pause)
            }
            finger.toList().forEach { f -> compose.onNodeWithTag(KNOPF).performTouchInput { up(f) } }
            taste?.let { druck.quelle.tryEmit(PressInteraction.Release(it)) }
            if (zufall.nextBoolean()) laeuft = false
            warte(1_000)
            assertEquals("Lauf $lauf: $folge", 0f, druck.tiefe.value)
            laeuft = false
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
