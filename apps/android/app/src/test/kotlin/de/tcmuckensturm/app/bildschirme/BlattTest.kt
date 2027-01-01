package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.layout
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ApplicationProvider
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.start.ruhe
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Hell
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Der gruene Haken und was danach kommt (docs/design/bewegung.md, Abschnitt 3), mit gestellter Uhr. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h800dp-xxhdpi")
class BlattTest {
    /** Wie die Animationsdauer in den Entwickleroptionen. */
    private var tempo = 1f

    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>(
        effectContext = object : MotionDurationScale {
            override val scaleFactor get() = tempo
        },
    )

    private val impulse = mutableListOf<HapticFeedbackType>()
    private val antworten = mutableListOf<CompletableDeferred<Knopfstand>>()
    private val gemeldet = mutableListOf<Pair<String, Boolean>>()
    private val scroll = ScrollState(0)
    private var offen by mutableStateOf(true)
    private var geladen by mutableIntStateOf(1)
    private val fuehler = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
    }
    private var gezeigt: @Composable () -> Unit = {}
    private var zu = 0
    private var danach = 0
    private lateinit var blatt: Blatt
    private lateinit var bild: Knopfbild

    // ---- Aufbau --------------------------------------------------------------------

    private val melden: (String, Boolean) -> Unit = { text, gesehen -> gemeldet += text to gesehen }

    private fun schliessen() {
        zu++
        offen = false
    }

    /** Eine Formularseite: Feld, Knopf und darueber, was gerade geladen ist. */
    @Composable
    private fun Seite(rot: Boolean = false) {
        if (offen) Inhalt(rememberBlatt(melden, ::schliessen), rot) else Text("Dahinter")
    }

    /** Dasselbe in einem echten Blatt von unten. */
    @Composable
    private fun Fenster() {
        Text("Dahinter")
        if (offen) {
            BlattFenster(melden, ::schliessen) { b ->
                // Das Fenster bringt sonst seine eigene mit.
                CompositionLocalProvider(LocalHapticFeedback provides fuehler) { Inhalt(b) }
            }
        }
    }

    @Composable
    private fun Inhalt(b: Blatt, rot: Boolean = false) {
        blatt = b
        var text by rememberSaveable { mutableStateOf("") }
        BlattSchutz(b, ungesichert = text.isNotEmpty())
        Column(Modifier.eingabenStehen(b.vorgang).verticalScroll(scroll)) {
            Text("Stand ${b.fest(geladen, auchOhneAntwort = true)}")
            b.ergebnis?.let { Text(it) }
            RahmenFeld("Name", text, b.vorgang.eingabe { text = it }, Modifier.testTag("feld"), fehler = b.vorgang.feldfehler("name"))
            KnopfGruppe(b.vorgang, rot = rot) {
                bild = it
                GrossKnopf("Speichern", Modifier.testTag(KNOPF), bild = it) { b.vorgang.senden { neueAntwort().await() } }
            }
            Spacer(Modifier.testTag(DARUNTER).height(900.dp))
        }
    }

    private fun neueAntwort() = CompletableDeferred<Knopfstand>().also { antworten += it }

    private fun zeige(inhalt: @Composable () -> Unit) {
        gezeigt = inhalt
        setzeInhalt(inhalt)
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun setzeInhalt(inhalt: @Composable () -> Unit) = compose.runOnUiThread {
        compose.activity.setContent {
            CompositionLocalProvider(LocalHapticFeedback provides fuehler) { TcmTheme(dunkel = false) { inhalt() } }
        }
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt(gezeigt)
        compose.waitForIdle()
        warte(32)
    }

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    private fun ausloesen() {
        compose.onNodeWithTag(KNOPF).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(32)
    }

    private fun antworte(stand: Knopfstand = geschafft()) {
        compose.runOnUiThread { antworten.last().complete(stand) }
        compose.ruhe()
    }

    private fun tippe(text: String) {
        compose.onNodeWithContentDescription("Name").performTextInput(text)
        compose.waitForIdle()
        warte(32)
    }

    private fun wische() {
        compose.onNodeWithText("Stand 1").performTouchInput { swipeDown(startY = centerY, endY = 2_000f, durationMillis = 100) }
        compose.waitForIdle()
    }

    private fun haken() = impulse.count { it == HapticFeedbackType.Confirm }
    private fun farbeMitte(): Color = compose.onNodeWithTag(KNOPF).captureToImage().toPixelMap().let { it[it.width / 2, it.height / 6] }
    private fun nah(a: Color, b: Color) = abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue) < 0.08f
    private fun animationen(faktor: Float) =
        Settings.Global.putFloat(ApplicationProvider.getApplicationContext<Context>().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, faktor)

    // ---- Kreis und Haken -------------------------------------------------------------

    @Test
    fun nachSchnellerAntwortKreisHakenUndErstDannDerWechsel() {
        zeige { Seite() }
        ausloesen()
        antworte()
        warte(200)
        assertTrue("der Kreis zieht sich zusammen", bild.kreis.value in 0.1f..0.95f)
        assertEquals("die Schrift ist vorher weg", 0f, bild.schrift.value, 0f)
        assertEquals("ohne sichtbaren Balken kommt auch jetzt keiner", 0f, bild.balken.value, 0f)
        assertEquals("noch kein Impuls", 0, haken())
        warte(200)
        assertEquals(1f, bild.kreis.value, 0f)
        assertTrue("der Kreis ist gruen", nah(Hell.greenSatt, farbeMitte()))
        assertTrue("der Haken zeichnet sich", bild.haken.value in 0.01f..0.9f)
        assertEquals("der Impuls kommt mit ihm", 1, haken())
        warte(150)
        assertEquals("bei 550 ms steht das Blatt noch", 0, zu)
        assertTrue(gemeldet.isEmpty())
        compose.onNodeWithTag(KNOPF).assertIsNotEnabled()
        assertEquals("sein Name bleibt", "Speichern", compose.onNodeWithTag(KNOPF).fetchSemanticsNode().config[SemanticsProperties.Text].joinToString())
        warte(80)
        assertEquals("nach 580 ms geht es weiter", 1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
        warte(2_000)
        assertEquals("nur einmal", 1, zu)
        assertEquals(1, haken())
        assertEquals(1, gemeldet.size)
        assertEquals(1, danach)
    }

    /** Die Entwickleroptionen dehnen jede Animation. Der Wechsel kommt trotzdem nach 580 ms, also ist der Haken bis dahin fertig. */
    @Test
    fun gedehnteAnimationenSchneidenDenHakenNichtAb() {
        tempo = 3f
        zeige { Seite() }
        ausloesen()
        antworte()
        warte(560)
        assertEquals(0, zu)
        assertEquals(1f, bild.kreis.value, 0f)
        assertTrue("fast fertig, wie sonst auch", bild.haken.value > 0.9f)
        warte(60)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
    }

    @Test
    fun einSichtbarerBalkenLaeuftErstVoll() {
        zeige { Seite() }
        ausloesen()
        warte(1_000)
        val anteil = blatt.vorgang.anteil
        assertTrue(anteil in 0.2f..0.9f)
        antworte()
        assertNull("fuer TalkBack laedt nichts mehr", compose.onNodeWithTag(KNOPF).fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription))
        warte(100)
        assertTrue("er laeuft weiter", blatt.vorgang.anteil > anteil)
        warte(110)
        assertEquals("nach 180 ms voll", 1f, blatt.vorgang.anteil, 0f)
        warte(330)
        assertEquals("die Wartezeit zaehlt ab dem Erfolg", 0, zu)
        warte(80)
        assertEquals(1, zu)
    }

    @Test
    fun roteKnoepfeFedernNicht() {
        zeige { Seite(rot = true) }
        ausloesen()
        antworte()
        repeat(35) {
            warte(16)
            if (zu == 0) assertEquals("Bild $it", 1f, bild.mass.value, 0f)
        }
        assertEquals(1, haken())
    }

    @Test
    fun ohneAnimationenBlendetDerFertigeKreisEin() {
        animationen(0f)
        zeige { Seite() }
        ausloesen()
        antworte()
        warte(60)
        assertTrue(bild.fertig.value in 0.1f..0.9f)
        assertEquals("nichts zieht sich zusammen", 0f, bild.kreis.value, 0f)
        warte(90)
        assertEquals(1f, bild.fertig.value, 0f)
        assertTrue(nah(Hell.greenSatt, farbeMitte()))
        assertEquals(1, haken())
        warte(380)
        assertEquals("gelesen werden muss er trotzdem", 0, zu)
        warte(100)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
    }

    @Test
    fun nachDemErfolgIstAllesGesperrt() {
        zeige { Seite() }
        tippe("Anna")
        ausloesen()
        tippe("x")
        ausloesen()
        antworte()
        warte(100)
        ausloesen()
        tippe("y")
        assertEquals("ein zweiter Tipp sendet nichts", 1, antworten.size)
        compose.onNodeWithText("Anna").assertExists()
    }

    /** Dahinter ist laengst neu geladen; der Inhalt springt trotzdem nicht unter dem Haken weg. */
    @Test
    fun neuGeladenesErscheintErstNachDemWechsel() {
        zeige { Seite() }
        ausloesen()
        geladen = 2
        antworte()
        warte(300)
        compose.onNodeWithText("Stand 1").assertExists()
        warte(400)
        offen = true
        compose.waitForIdle()
        warte(32)
        compose.onNodeWithText("Stand 2").assertExists()
    }

    /**
     * Wer beim Warten weitertippt, meint noch den ersten Versuch. Tut ein zweiter vielleicht etwas doppelt, zaehlt ein
     * Tipp deshalb erst, wenn der Grund dasteht; wo Wiederholen sicher ist, sofort.
     */
    @Test
    fun ungeduldigerTippNachFehlenderAntwortSendetNichts() {
        zeige { Seite() }
        ausloesen()
        antworte(Knopfstand.Gescheitert(Knopffehler("Kein Netz.", erneut = true, ohneAntwort = true)))
        ausloesen()
        assertEquals(2, antworten.size)
        antworte(Knopfstand.Gescheitert(Knopffehler("Sieh zuerst nach.", ohneAntwort = true)))
        ausloesen()
        assertEquals("der Grund steht noch nicht da", 2, antworten.size)
        warte(1_500)
        compose.onNodeWithTag(KNOPF).assertIsEnabled()
        ausloesen()
        assertEquals(3, antworten.size)
    }

    /** Der Tastendruck galt noch dem Warten. Erst wer den Grund lesen konnte, nimmt ihn mit einer Eingabe weg. */
    @Test
    fun eineEingabeNimmtKeinenUngelesenenGrundWeg() {
        zeige { Seite() }
        ausloesen()
        antworte(Knopfstand.Gescheitert(Knopffehler("Sieh zuerst nach.", ohneAntwort = true)))
        tippe("E")
        warte(1_500)
        compose.onNodeWithContentDescription("Name").assertTextContains("E")
        compose.onNodeWithText("Sieh zuerst nach.").assertExists()
        tippe("r")
        warte(500)
        compose.onNodeWithText("Sieh zuerst nach.").assertDoesNotExist()
    }

    /** Nach einem Fehler zaehlt der neue Stand wieder; fehlt die Antwort, bleibt der alte fuer den naechsten Versuch. */
    @Test
    fun nachEinemFehlerZaehltDerNeueStandWiederOhneAntwortNicht() {
        zeige { Seite() }
        ausloesen()
        geladen = 2
        antworte(Knopfstand.Gescheitert(Knopffehler("Nein.")))
        warte(1_000)
        compose.onNodeWithText("Stand 2").assertExists()
        ausloesen()
        geladen = 3
        antworte(Knopfstand.Gescheitert(Knopffehler("Keine Antwort.", ohneAntwort = true)))
        warte(1_000)
        compose.onNodeWithText("Stand 2").assertExists()
    }

    @Test
    fun ausDemBildGescrolltWartetNiemand() {
        zeige { Seite() }
        ausloesen()
        warte(400)
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(32)
        antworte()
        warte(64)
        assertEquals(1, zu)
        assertEquals("die Seite dahinter zeigt es", listOf("Gespeichert." to false), gemeldet)
    }

    /** Der Haken steht schon, da scrollt jemand weiter: Ganz gesehen hat ihn niemand. */
    @Test
    fun waehrendDesHakensAusDemBildGescrolltGiltAlsVerpasst() {
        zeige { Seite() }
        ausloesen()
        antworte()
        warte(200)
        compose.runOnUiThread { scroll.dispatchRawDelta(10_000f) }
        compose.waitForIdle()
        warte(500)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to false), gemeldet)
        assertEquals(1, haken())
    }

    /** Kuendigung: Das Blatt bleibt und zeigt das Ergebnis selbst. */
    @Test
    fun bleibtDasBlattStehtDasErgebnisDarin() {
        zeige { Seite() }
        ausloesen()
        antworte(Knopfstand.Geschafft("Eingereicht.", bleibt = true) { danach++ })
        warte(500)
        compose.onNodeWithText("Eingereicht.").assertDoesNotExist()
        warte(120)
        compose.onNodeWithText("Eingereicht.").assertIsDisplayed()
        warte(2_000)
        assertEquals(0, zu)
        assertEquals(1, danach)
        assertTrue("es steht ja da", gemeldet.isEmpty())
        compose.runOnUiThread { blatt.zurueck() }
        compose.waitForIdle()
        assertEquals(1, zu)
    }

    // ---- Vorher gegangen ---------------------------------------------------------------

    @Test
    fun zurueckWaehrendDesHakensSchliesstSofortOhneFrage() {
        zeige { Seite() }
        tippe("Anna")
        ausloesen()
        compose.runOnUiThread { blatt.zurueck() }
        compose.waitForIdle()
        warte(32)
        assertEquals("solange gesendet wird, nicht", 0, zu)
        compose.onNodeWithText("Änderungen verwerfen?").assertDoesNotExist()
        antworte()
        warte(100)
        compose.runOnUiThread { blatt.zurueck() }
        compose.waitForIdle()
        warte(32)
        assertEquals(1, zu)
        compose.onNodeWithText("Änderungen verwerfen?").assertDoesNotExist()
        assertEquals("den Haken hat niemand gesehen", listOf("Gespeichert." to false), gemeldet)
        assertEquals("zu spueren ist es trotzdem, einmal", 1, haken())
        assertEquals(1, danach)

        // Dasselbe Blatt, neu geoeffnet, gehoert nicht mehr dazu.
        offen = true
        compose.waitForIdle()
        warte(2_000)
        assertEquals(1, zu)
        assertEquals(1, gemeldet.size)
        compose.onNodeWithTag(KNOPF).assertIsEnabled()
        ausloesen()
        assertEquals(2, antworten.size)
    }

    /** Die Geste geht denselben Weg wie der Pfeil: Liefe sie an ihm vorbei, fehlte der Impuls. */
    @Test
    fun aufDerSeiteGehtDieGesteErstMitDemHaken() {
        zeige { Seite() }
        ausloesen()
        geste()
        assertEquals("beim Laden tut sie nichts", 0, zu)
        antworte()
        warte(100)
        geste()
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to false), gemeldet)
        assertEquals(1, haken())
    }

    private fun geste() {
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
        warte(32)
    }

    @Test
    fun imFensterGehtZurueckErstMitDemHaken() {
        zeige { Fenster() }
        compose.mainClock.autoAdvance = true
        tippe("Anna")
        compose.mainClock.autoAdvance = false
        ausloesen()
        Espresso.pressBack()
        warte(500)
        assertEquals("beim Laden tut es nichts", 0, zu)
        antworte()
        warte(100)
        Espresso.pressBack()
        compose.waitForIdle()
        // Zuschieben dauert laenger als der Rest des Hakens.
        warte(1_000)
        assertEquals(1, zu)
        compose.onNodeWithText("Änderungen verwerfen?").assertDoesNotExist()
        assertEquals(listOf("Gespeichert." to false), gemeldet)
        offen = true
        compose.waitForIdle()
        warte(2_000)
        assertEquals("das neue bleibt offen", 1, zu)
    }

    /** Es zaehlt das Loslassen, nicht wann das Blatt unten ankommt: Den Haken hat niemand ganz gesehen. */
    @Test
    fun imFensterWirdWaehrendDesHakensWeggewischt() {
        zeige { Fenster() }
        ausloesen()
        antworte()
        warte(100)
        wische()
        warte(1_000)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to false), gemeldet)
        assertEquals(1, haken())
    }

    @Test
    fun beimLadenLaesstSichDasFensterNichtWegwischen() {
        zeige { Fenster() }
        ausloesen()
        wische()
        warte(1_000)
        assertEquals(0, zu)
        compose.onNodeWithTag(KNOPF).assertIsDisplayed()
        antworte()
        warte(1_200)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
    }

    /** Ein Tipp trifft den Knopf noch, waehrend das Blatt schon nach unten gleitet: Es bliebe sonst unsichtbar liegen. */
    @Test
    fun beimZugleitenSendetEinTippNichtsMehr() {
        zeige { Fenster() }
        wische()
        warte(48)
        compose.runOnUiThread { blatt.vorgang.senden { neueAntwort().await() } }
        warte(1_000)
        assertEquals(0, antworten.size)
        assertEquals(1, zu)
    }

    /**
     * Waehrend das Fenster aufgeht, kommt der neue Stand, und der Inhalt wird hoeher oder niedriger. Lag das zwischen
     * dem letzten Bild und dem Ende der Bewegung, hielt Material das Fenster fuer geschlossen: Es blieb zu tief stehen
     * oder verschwand beim naechsten Wechsel und lag unsichtbar ueber der Seite.
     */
    @Test
    fun wechseltDerInhaltBeimAufgehenBleibtDasFensterStehen() {
        var hoehe by mutableStateOf(100.dp)
        var dann = 100.dp
        var nach = 0
        offen = false
        zeige {
            Text("Dahinter")
            if (offen) {
                BlattFenster(melden, ::schliessen) {
                    val wurzel = LocalView.current as RootForTest
                    LaunchedEffect(Unit) {
                        // Zwischen zwei Bildern angemeldet, kommt es im naechsten nach der Bewegung dran.
                        delay(nach * 16L + 8)
                        withFrameNanos {
                            hoehe = dann
                            Snapshot.sendApplyNotifications()
                            wurzel.measureAndLayoutForTest()
                        }
                    }
                    Spacer(
                        Modifier.testTag(KNOPF).layout { inhalt, grenzen ->
                            val p = inhalt.measure(Constraints.fixed(grenzen.maxWidth, hoehe.roundToPx()))
                            layout(p.width, p.height) { p.place(0, 0) }
                        },
                    )
                }
            }
        }
        fun setze(aendern: () -> Unit) {
            compose.runOnUiThread(aendern)
            repeat(60) {
                compose.waitForIdle()
                warte(16)
            }
        }
        val unten = compose.activity.resources.displayMetrics.heightPixels
        fun stehtUnten() = compose.onNodeWithTag(KNOPF).fetchSemanticsNode().run { positionInRoot.y.roundToInt() + size.height == unten }
        val falsch = listOf(200.dp, 50.dp).flatMap { ziel ->
            (24..40).filter {
                dann = ziel
                nach = it
                setze {
                    hoehe = 100.dp
                    offen = true
                }
                val steht = stehtUnten()
                setze { hoehe = 400.dp }
                val bleibt = stehtUnten()
                setze { offen = false }
                !steht || !bleibt
            }.map { "$ziel nach $it Bildern" }
        }
        assertEquals(emptyList<String>(), falsch)
        assertEquals(0, zu)
    }

    /** Mit dem Kreuz geschlossen, zaehlt schon der Tipp im selben Bild nicht mehr. */
    @Test
    fun nachDemKreuzSendetEinTippNichtsMehr() {
        zeige { Fenster() }
        compose.runOnUiThread {
            blatt.zurueck()
            blatt.vorgang.senden { neueAntwort().await() }
        }
        compose.waitForIdle()
        warte(1_000)
        assertEquals(0, antworten.size)
        assertEquals(1, zu)
    }

    // ---- Gedreht, im Hintergrund ----------------------------------------------------------

    @Test
    fun beimLadenGedreht() {
        zeige { Seite() }
        ausloesen()
        warte(500)
        drehen()
        compose.onNodeWithTag(KNOPF).assertIsNotEnabled()
        antworte()
        warte(400)
        assertEquals("den Haken gibt es ganz", 0, zu)
        warte(220)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
        assertEquals(1, haken())
        assertEquals("nie erneut senden", 1, antworten.size)
    }

    @Test
    fun imKreisGedreht() = gedrehtNach(100)

    @Test
    fun imHakenGedreht() = gedrehtNach(450)

    private fun gedrehtNach(millis: Long) {
        zeige { Seite() }
        ausloesen()
        antworte()
        warte(millis)
        assertEquals(0, zu)
        drehen()
        assertEquals("sofort weiter", 1, zu)
        assertEquals(listOf("Gespeichert." to false), gemeldet)
        assertEquals(1, haken())
        warte(2_000)
        assertEquals(1, gemeldet.size)
        assertEquals(1, zu)
        assertEquals("nie erneut senden", 1, antworten.size)
    }

    /** Beim Zuschieben gedreht: Das Blatt geht nicht noch einmal auf. */
    @Test
    fun beimZuschiebenGedreht() {
        zeige { Fenster() }
        ausloesen()
        antworte()
        warte(640)
        assertEquals("es schiebt sich noch zu", 0, zu)
        drehen()
        assertEquals(1, zu)
        compose.onNodeWithTag(KNOPF).assertDoesNotExist()
        assertEquals(1, gemeldet.size)
        assertEquals(1, haken())
    }

    @Test
    fun antwortImHintergrund() {
        zeige { Seite() }
        ausloesen()
        compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        antworte()
        warte(1_000)
        assertEquals("im Hintergrund wechselt nichts", 0, zu)
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        compose.waitForIdle()
        warte(64)
        assertEquals("beim Wiederkommen gleich", 1, zu)
        assertEquals(1, haken())
        assertEquals(listOf("Gespeichert." to false), gemeldet)
    }

    // ---- Fehler ------------------------------------------------------------------------

    /** Die Zeit zum Lesen laeuft nur, solange die App vorn ist. */
    @Test
    fun imHintergrundLaeuftDieLesezeitNicht() {
        zeige { Seite() }
        ausloesen()
        compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        antworte(Knopfstand.Gescheitert(Knopffehler("Sieh zuerst nach.", ohneAntwort = true)))
        warte(3_000)
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        compose.waitForIdle()
        warte(300)
        ausloesen()
        assertEquals("noch nicht gelesen", 1, antworten.size)
        warte(200)
        ausloesen()
        assertEquals(2, antworten.size)
    }

    @Test
    fun einFeldfehlerStehtAmFeldUndGehtBeimTippen() {
        zeige { Seite() }
        ausloesen()
        antworte(Knopfstand.Gescheitert(Knopffehler("Der Name fehlt.", feld = "name")))
        warte(1_000)
        compose.onNodeWithText("Der Name fehlt.").assertIsDisplayed()
        assertNull("nicht auch noch am Knopf", bild.amKnopf)
        tippe("A")
        warte(500)
        compose.onNodeWithText("Der Name fehlt.").assertDoesNotExist()
    }

    /** Lokal geprueft, kommt derselbe Grund ohne ein Bild dazwischen: Jeder Versuch zaehlt trotzdem fuer sich. */
    @Test
    fun derselbeFeldfehlerWirdJeVersuchVorgelesen() {
        zeige { Seite() }
        repeat(2) {
            compose.runOnUiThread { blatt.vorgang.senden { Knopfstand.Gescheitert(Knopffehler("Der Name fehlt.", feld = "name")) } }
            compose.waitForIdle()
            warte(100)
            compose.onNodeWithContentDescription("Der Name fehlt.").assertExists()
            // Sonst faende TalkBack ihn beim Wischen ein zweites Mal, neben dem am Feld.
            warte(3_200)
            compose.onNodeWithContentDescription("Der Name fehlt.").assertDoesNotExist()
        }
    }

    /** Das Feld merkt sich sonst die abgewiesene Eingabe und verschluckt danach denselben Buchstaben. */
    @Test
    fun nachDemFehlerKommtDerselbeBuchstabeAn() {
        zeige { Seite() }
        ausloesen()
        tippe("x")
        compose.onNodeWithText("x").assertDoesNotExist()
        antworte(Knopfstand.Gescheitert(Knopffehler("Nein.")))
        warte(1_000)
        tippe("x")
        compose.onNodeWithText("x").assertExists()
    }

    /** Erst nein, dann ja: Der Grund geht, sein Platz bleibt bis zum Wechsel, und der Knopf steht still. */
    @Test
    fun derGrundVomVersuchDavorVerschiebtNichts() {
        zeige { Seite() }
        ausloesen()
        antworte(Knopfstand.Gescheitert(Knopffehler("Das ging nicht.")))
        warte(1_000)
        compose.onNodeWithText("Das ging nicht.").assertIsDisplayed()
        // Der Grund steht unter dem Knopf: Ob sein Platz bleibt, zeigt erst, was darunter kommt.
        fun stehen() = listOf(KNOPF, DARUNTER).map { compose.onNodeWithTag(it).fetchSemanticsNode().positionInRoot }
        val vorher = stehen()
        ausloesen()
        antworte()
        repeat(30) {
            warte(16)
            assertEquals("Bild $it", vorher, stehen())
        }
        compose.onNodeWithText("Das ging nicht.").assertDoesNotExist()
        warte(200)
        assertEquals(1, zu)
        assertEquals(listOf(HapticFeedbackType.Reject, HapticFeedbackType.Confirm), impulse)
    }

    private fun geschafft() = Knopfstand.Geschafft("Gespeichert.") { danach++ }

    private companion object {
        const val KNOPF = "knopf"
        const val DARUNTER = "darunter"
    }
}
