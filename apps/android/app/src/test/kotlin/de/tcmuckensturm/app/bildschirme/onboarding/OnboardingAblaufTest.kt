package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.daten.Abschluss
import de.tcmuckensturm.app.daten.Einwilligung
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.app.start.ruhe
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Lk
import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.OnboardingSchrittKey.EINSTELLUNGEN
import de.tcmuckensturm.kern.OnboardingSchrittKey.EINWILLIGUNGEN
import de.tcmuckensturm.kern.OnboardingSchrittKey.MANDAT
import de.tcmuckensturm.kern.OnboardingSchrittKey.NOTFALLKONTAKT
import de.tcmuckensturm.kern.OnboardingSchrittKey.PASSWORT
import de.tcmuckensturm.kern.OnboardingSchrittKey.STAMMDATEN
import de.tcmuckensturm.kern.OnboardingSchrittKey.TENNIS
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Das Onboarding vom Tipp bis zum naechsten Schritt, mit gestellter Uhr: was am Knopf steht, zu spueren und zu hoeren ist. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class OnboardingAblaufTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    /** Haelt jedes Schreiben an, bis der Test antwortet. */
    private class Datenbank(var zustand: OnboardingZustand) : OnboardingAktionen {
        val gesendet = mutableListOf<String>()
        private val antworten = mutableListOf<CompletableDeferred<Ergebnis>>()
        var ladbar = true
        var ohnePerson = false

        /** Haelt das Laden an. */
        var wartet: CompletableDeferred<Unit>? = null
        var abschluss = Ergebnis.erfolg("")

        fun erledige(vararg k: OnboardingSchrittKey) { zustand = OnboardingBeispiel.erledigt(zustand, *k) }
        fun antworte(r: Ergebnis) = assertTrue("wartet niemand auf diese Antwort", antworten.last().complete(r))
        private suspend fun sende(was: String): Ergebnis {
            gesendet += was
            return CompletableDeferred<Ergebnis>().also { antworten += it }.await()
        }

        override suspend fun laden(): OnboardingZustand? {
            wartet?.await()
            return if (ohnePerson) null else if (ladbar) zustand else throw Meldung(OHNE_NETZ, ohneAntwort = true)
        }
        override suspend fun schliesseAb() = Abschluss(abschluss.also { gesendet += "abschluss" })
        override suspend fun speichereStammdaten(werte: Map<String, String>) = sende("stammdaten")
        override suspend fun akzeptiereDokumente(texte: List<Zustimmung>) = sende("dokumente")
        override suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String) = sende("notfall $name")
        override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = sende("mandat $kontoinhaber")
        override suspend fun speichereTennis(lk: String, nuligaId: String) = sende("tennis $lk")
        override suspend fun setzeMerkmal(code: String, option: String) = sende("$code=$option")
        override suspend fun entferneMerkmal(code: String) = sende("$code weg")
        override suspend fun passwortSpeichern(neu: String) = sende("passwort")
    }

    private val speicher = ViewModelStore()
    private lateinit var m: OnboardingModell
    private lateinit var q: Datenbank
    private var verlassen = 0
    private val gemeldet = mutableListOf<Pair<String, Boolean>>()
    private var breite by mutableStateOf(412.dp)
    private var hoehe by mutableStateOf(915.dp)
    private var schrift by mutableStateOf(1f)

    private val impulse = mutableListOf<HapticFeedbackType>()
    private val ja get() = impulse.count { it == HapticFeedbackType.Confirm }
    private val nein get() = impulse.count { it == HapticFeedbackType.Reject }
    private val fuehler = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
    }

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    private fun setzeInhalt() = compose.runOnUiThread {
        compose.activity.setContent {
            CompositionLocalProvider(LocalHapticFeedback provides fuehler, LocalDensity provides Density(LocalDensity.current.density, schrift)) {
                TcmTheme(dunkel = false) {
                    Box(Modifier.size(breite, hoehe)) {
                        val stand by m.stand.collectAsStateWithLifecycle()
                        OnboardingAnsicht(
                            stand, q, m::senden, m::zurueck, erneut = m::erstesLaden, webLink = { null }, abmelden = {}, pushSchalter = {},
                            nachsehen = m::nachsehen, neuLaden = m::neuLaden, zeigen = m::zeigen, gefeiert = m::gefeiert,
                            verlassen = { verlassen++ },
                        )
                    }
                }
            }
        }
    }

    private fun zeige(schritt: OnboardingSchrittKey, zustand: OnboardingZustand = OnboardingBeispiel.erwachsen) {
        q = Datenbank(zustand)
        compose.runOnUiThread {
            m = OnboardingModell(q, melden = { gemeldet += it.text to it.still }, verlassen = { verlassen++ }).also { speicher.put("modell", it) }
            m.starten()
            m.zurueck(schritt)
        }
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    /** Wie [zeige], aber mit schon freigeschaltetem Konto. */
    private fun zeigeFrei(schritt: OnboardingSchrittKey, zustand: OnboardingZustand = OnboardingBeispiel.erwachsen) {
        zeige(MANDAT, zustand)
        q.erledige(MANDAT)
        compose.runOnUiThread { m.senden(MANDAT, false) { null } }
        compose.runOnUiThread { m.gefeiert(schritt) }
        compose.waitForIdle()
        warte(500)
        impulse.clear()
        q.gesendet.clear()
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt()
        compose.waitForIdle()
        warte(64)
    }

    private fun knopf(name: String): SemanticsNodeInteraction = compose.onNode(hasText(name) and hasClickAction())
    private fun tippe(name: String) {
        knopf(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun feld(name: String) = compose.onNode(hasContentDescription(name))
    private fun fuelle(name: String, wert: String) {
        feld(name).performTextReplacement(wert)
        compose.waitForIdle()
        warte(64)
    }

    private val zustimmung get() = compose.onNode(hasContentDescription("Ich erteile dieses Mandat", substring = true))
    private fun fuelleMandat() {
        fuelle("Kontoinhaber", "Nora Neumitglied")
        fuelle("IBAN", "DE89370400440532013000")
        stimmeZu()
    }

    private fun stimmeZu() {
        zustimmung.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun antworte(r: Ergebnis = Ergebnis.erfolg("")) {
        compose.runOnUiThread { q.antworte(r) }
        compose.ruhe()
    }

    private fun erteilt() {
        q.erledige(MANDAT)
        antworte()
    }

    private fun zurueck() {
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
        warte(64)
    }

    private fun steht(text: String, mal: Int = 1) = compose.onAllNodes(hasText(text, substring = true)).assertCountEquals(mal)
    private val laedt = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Lädt")
    private fun vorgelesen(text: String, mal: Int) =
        compose.onAllNodes(hasContentDescription(text) and SemanticsMatcher.keyIsDefined(SemanticsProperties.LiveRegion)).assertCountEquals(mal)
    private fun SemanticsNodeInteraction.rand(): Rect = fetchSemanticsNode().boundsInRoot
    private val schritt get() = m.stand.value.schritt
    private val ohneAntwort = Ergebnis.fehler(OHNE_NETZ, ohneAntwort = true)

    // ---- Mandat und Freischaltung -----------------------------------------------------

    /** Haken und Seite sind zusammen einmal zu spueren und einmal zu hoeren, auch wenn man in jeder Phase dreht. */
    @Test
    fun mandatVomTippBisZurFreischaltung() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        warte(600)
        compose.onAllNodes(laedt).assertCountEquals(1)
        drehen()
        knopf(ERTEILEN).assertIsNotEnabled()
        erteilt()
        assertEquals(listOf("mandat Nora Neumitglied", "abschluss"), q.gesendet)
        warte(500)
        // Der Haken steht noch, dahinter wechselt noch nichts.
        knopf(ERTEILEN).assertIsNotEnabled()
        steht("Für dich liegt ein SEPA-Mandat vor", 0)
        assertEquals("mit dem Haken zu spüren", 1, ja)
        warte(150)
        steht(FREI)
        warte(64)
        vorgelesen(FREI, 1)
        drehen()
        warte(1_000)
        steht(FREI)
        vorgelesen(FREI, 0)
        assertEquals(1 to 0, ja to nein)
        assertEquals("beim Drehen nicht noch einmal gesendet", 2, q.gesendet.size)
        // Von hier an ohne Haken.
        tippe("Weiter")
        assertEquals(EINWILLIGUNGEN, schritt)
        tippe("Weiter")
        assertEquals(TENNIS, schritt)
        assertEquals(1, ja)
    }

    @Test
    fun drehenBeimHaken() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        erteilt()
        warte(400)
        drehen()
        // Der Haken laeuft nach dem Neuaufbau nicht noch einmal.
        steht(FREI)
        warte(64)
        vorgelesen(FREI, 1)
        warte(700)
        assertEquals(1, ja)
        assertEquals(2, q.gesendet.size)
    }

    /** Im Hintergrund sieht den Haken niemand: Beim Zurueckkommen steht die Seite da und ist einmal zu spueren. */
    @Test
    fun antwortImHintergrund() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        erteilt()
        assertEquals(0, ja)
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        compose.waitForIdle()
        warte(500)
        steht(FREI)
        assertEquals(1, ja)
    }

    /** Das Mandat gab es schon: ein Schritt ohne Haken, die Freischaltung ist auf ihrer Seite zu spueren. */
    @Test
    fun mitErledigtemMandatOhneHaken() {
        zeige(MANDAT, OnboardingBeispiel.erledigt(OnboardingBeispiel.erwachsen, MANDAT))
        steht("Für dich liegt ein SEPA-Mandat vor")
        q.abschluss = Ergebnis.fehler("Das ging nicht.")
        tippe("Weiter")
        warte(1_000)
        steht("Das ging nicht.")
        q.abschluss = Ergebnis.erfolg("")
        tippe("Weiter")
        steht(FREI)
        warte(500)
        assertEquals(listOf("abschluss", "abschluss"), q.gesendet)
        assertEquals(1, ja)
        drehen()
        warte(500)
        assertEquals(1, ja)
    }

    @Test
    fun abgelehntStehtUeberDemKnopf() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        antworte(Ergebnis.fehler("Der Verein zieht gerade nicht ein."))
        warte(1_000)
        val grund = "Der Verein zieht gerade nicht ein."
        steht(grund)
        assertTrue(compose.onNode(hasText(grund)).rand().bottom <= knopf(ERTEILEN).rand().top)
        assertEquals(0 to 1, ja to nein)
        feld("Kontoinhaber").assertTextContains("Nora Neumitglied")
        drehen()
        warte(500)
        steht(grund)
        assertEquals(1, nein)
        zustimmung.assertIsOn()
        fuelle("Kontoinhaber", "Kim Neumitglied")
        warte(500)
        steht(grund, 0)
        tippe(ERTEILEN)
        assertEquals(listOf("mandat Nora Neumitglied", "mandat Kim Neumitglied"), q.gesendet)
    }

    @Test
    fun ibanFehlerStehtAmFeld() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        antworte(Ergebnis.fehler("Die IBAN stimmt nicht.", "iban"))
        warte(1_000)
        steht("Die IBAN stimmt nicht.")
        fuelle("Kontoinhaber", "Kim")
        steht("Die IBAN stimmt nicht.")
        fuelle("IBAN", "DE")
        steht("Die IBAN stimmt nicht.", 0)
    }

    /** Ohne Antwort laedt nichts zum Wiederholen ein. Vor dem zweiten Senden muss der neue Stand da sein. */
    @Test
    fun mandatOhneAntwort() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        q.ladbar = false
        antworte(ohneAntwort)
        repeat(2) {
            warte(1_500)
            steht(OnboardingLogik.MANDAT_OFFEN)
            knopf(ERTEILEN).assertIsEnabled()
            assertEquals("ungeprüft geht nichts hinaus", 1, q.gesendet.size)
            // Auch das Nachsehen kommt nicht durch: Offen ist weiter, ob es das Mandat gibt.
            if (it == 0) tippe(ERTEILEN)
        }
        q.ladbar = true
        tippe(ERTEILEN)
        assertEquals("nachweislich keins da", 2, q.gesendet.size)
        erteilt()
        warte(700)
        steht(FREI)
        assertEquals(1, ja)
    }

    /** Die Antwort ging verloren, das Mandat steht: Die Seite darunter wechselt erst nach dem Haken. */
    @Test
    fun mandatOhneAntwortAberAngekommen() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        q.erledige(MANDAT)
        antworte(ohneAntwort)
        warte(300)
        feld("IBAN").assertExists()
        steht("Für dich liegt ein SEPA-Mandat vor", 0)
        assertEquals("nur ein Mandat, dann der Abschluss", listOf("mandat Nora Neumitglied", "abschluss"), q.gesendet)
        warte(700)
        steht(FREI)
        assertEquals(1, ja)
        assertEquals(0, nein)
    }

    /** Ohne Netz geht nichts hinaus, und was die App selbst sieht, sagt sie vorher. */
    @Test
    fun mandatOhneNetz() {
        zeige(MANDAT)
        q.ladbar = false
        fuelle("Kontoinhaber", "Nora Neumitglied")
        fuelle("IBAN", "DE00")
        tippe(ERTEILEN)
        warte(1_000)
        steht("Bitte bestätige das Mandat ausdrücklich.")
        stimmeZu()
        zustimmung.assertIsOn()
        tippe(ERTEILEN)
        warte(1_000)
        steht("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.")
        fuelle("IBAN", "DE89370400440532013000")
        tippe(ERTEILEN)
        warte(1_000)
        steht(OHNE_NETZ)
        assertEquals(emptyList<String>(), q.gesendet)
        q.ladbar = true
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(1, q.gesendet.size)
    }

    /** Das Mandat steht, nur die Freischaltung fehlt noch: Den Haken gibt es, wenn sie nachgeholt ist. */
    @Test
    fun nachgeholteFreischaltungMitHaken() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        q.abschluss = Ergebnis.fehler("Das ging nicht.")
        erteilt()
        warte(1_000)
        steht("Das ging nicht.")
        assertEquals(0 to 1, ja to nein)
        q.abschluss = Ergebnis.erfolg("")
        tippe("Weiter")
        warte(400)
        knopf("Weiter").assertIsNotEnabled()
        steht(FREI, 0)
        warte(250)
        steht(FREI)
        assertEquals(listOf("mandat Nora Neumitglied", "abschluss", "abschluss"), q.gesendet)
        assertEquals(1, ja)
    }

    /** Die Freischaltung kam an, nur die Antwort fehlte; das Mandat ist seitdem widerrufen. Dann bestaetigt es kein Haken mehr. */
    @Test
    fun nachgeholteFreischaltungOhneMandatOhneHaken() {
        zeige(MANDAT)
        val ohne = q.zustand
        fuelleMandat()
        tippe(ERTEILEN)
        q.abschluss = ohneAntwort
        erteilt()
        warte(1_000)
        q.zustand = ohne
        q.abschluss = Ergebnis.erfolg("")
        tippe(ERNEUT_VERSUCHEN)
        steht(FREI)
        assertEquals(1, q.gesendet.count { it.startsWith("mandat") })
    }

    /** Der Haken stand noch zum eigenen Mandat aus. Das ist widerrufen, und das neue kommt aus dem Web. */
    @Test
    fun derAlteHakenGiltKeinemAnderenMandat() {
        zeige(MANDAT)
        val ohne = q.zustand
        fuelleMandat()
        tippe(ERTEILEN)
        q.abschluss = ohneAntwort
        erteilt()
        warte(1_000)
        q.zustand = ohne
        q.abschluss = Ergebnis.fehler("Es fehlt noch: SEPA-Mandat.")
        tippe(ERNEUT_VERSUCHEN)
        warte(1_000)
        fuelleMandat()
        q.erledige(MANDAT)
        q.abschluss = Ergebnis.erfolg("")
        tippe(ERTEILEN)
        warte(1_000)
        steht(OnboardingLogik.MANDAT_INZWISCHEN)
        tippe("Weiter")
        steht(FREI)
    }

    /** Die Datenbank lehnte dieselben Angaben ab: Ein Mandat, das danach dasteht, ist ein anderes. */
    @Test
    fun abgelehnteAngabenBekommenKeinenHaken() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        antworte(ohneAntwort)
        warte(1_500)
        tippe(ERTEILEN)
        antworte(Ergebnis.fehler("Der Name ist zu lang."))
        warte(1_000)
        q.erledige(MANDAT)
        tippe(ERTEILEN)
        warte(1_000)
        steht(OnboardingLogik.MANDAT_INZWISCHEN)
        assertEquals(2, q.gesendet.size)
        assertEquals(0, ja)
    }

    /** Ohne Person sagt die Antwort nichts ueber das Mandat: Der alte Stand ersetzt sie nicht. */
    @Test
    fun ohnePersonGehtNichtsHinaus() {
        zeige(MANDAT)
        fuelleMandat()
        q.ohnePerson = true
        tippe(ERTEILEN)
        warte(1_000)
        assertEquals(emptyList<String>(), q.gesendet)
        q.ohnePerson = false
        tippe(ERNEUT_VERSUCHEN)
        q.ohnePerson = true
        antworte(ohneAntwort)
        warte(1_500)
        tippe(ERTEILEN)
        warte(1_500)
        steht(OnboardingLogik.MANDAT_OFFEN)
        assertEquals(1, q.gesendet.size)
    }

    /** Es gibt inzwischen eins, aber mit anderen Angaben als zuletzt eingegeben: Das wird nicht als Erfolg verkauft. */
    @Test
    fun inzwischenEinAnderesMandat() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        q.ladbar = false
        antworte(ohneAntwort)
        warte(1_500)
        fuelle("Kontoinhaber", "Kim Neumitglied")
        q.ladbar = true
        q.erledige(MANDAT)
        tippe(ERTEILEN)
        warte(1_500)
        steht(OnboardingLogik.MANDAT_INZWISCHEN)
        steht("Für dich liegt ein SEPA-Mandat vor")
        assertEquals(1, q.gesendet.size)
        assertEquals(0, ja)
        tippe("Weiter")
        steht(FREI)
    }

    @Test
    fun ohneLastschriftDesVereins() {
        val v = OnboardingBeispiel.erwachsen
        zeige(MANDAT, v.copy(onboarding = v.onboarding.copy(mandatVorschau = v.mandat!!.copy(moeglich = false))))
        steht(OnboardingLogik.LASTSCHRIFT_FEHLT)
        knopf("Weiter").assertIsNotEnabled()
        // Ohne Vorgang fuehrt Zurueck weiter in den Schritt davor.
        zurueck()
        assertEquals(NOTFALLKONTAKT, schritt)
    }

    /** Abgeschaltet, waehrend jemand das Formular ausfuellt: ein Satz, nicht Kasten und Grund. */
    @Test
    fun lastschriftInzwischenAbgeschaltet() {
        zeige(MANDAT)
        fuelleMandat()
        val ohne = q.zustand.mandat!!.copy(moeglich = false, mandatstext = null)
        q.zustand = q.zustand.copy(onboarding = q.zustand.onboarding.copy(mandatVorschau = ohne))
        tippe(ERTEILEN)
        warte(1_000)
        steht(OnboardingLogik.LASTSCHRIFT_FEHLT)
        assertEquals(emptyList<String>(), q.gesendet)
    }

    /** Ob das Mandat ankam, bleibt offen; warum der Knopf jetzt gesperrt ist, steht trotzdem da. */
    @Test
    fun ohneAntwortUndLastschriftAbgeschaltet() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        val v = q.zustand
        q.zustand = v.copy(onboarding = v.onboarding.copy(mandatVorschau = v.mandat!!.copy(moeglich = false)))
        antworte(ohneAntwort)
        warte(1_000)
        steht(OnboardingLogik.MANDAT_OFFEN)
        steht(OnboardingLogik.LASTSCHRIFT_FEHLT)
        knopf("Weiter").assertIsNotEnabled()
    }

    /** Der Verein hat das Mandat inzwischen widerrufen: Es gilt, was frisch gelesen ist, und das Formular ist wieder da. */
    @Test
    fun widerrufenesMandatGiltNichtMehr() {
        zeige(MANDAT, OnboardingBeispiel.erledigt(OnboardingBeispiel.erwachsen, MANDAT))
        steht("Für dich liegt ein SEPA-Mandat vor")
        q.zustand = OnboardingBeispiel.erwachsen
        q.abschluss = Ergebnis.fehler("Es fehlt noch: Mandat.")
        tippe("Weiter")
        warte(1_000)
        steht("Es fehlt noch: Mandat.")
        steht("Für dich liegt ein SEPA-Mandat vor", 0)
        knopf(ERTEILEN).assertExists()
    }

    // ---- Zurueck ------------------------------------------------------------------------

    @Test
    fun zurueckInJederPhaseDesMandats() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        zurueck()
        compose.onNode(hasContentDescription("Zurück")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals("die Antwort gehört zu diesem Schritt", MANDAT, schritt)
        erteilt()
        warte(100)
        zurueck()
        steht(FREI)
        warte(1_000)
        steht(FREI)
        assertEquals(1, ja)
        zurueck()
        assertEquals(EINWILLIGUNGEN, schritt)
        steht(FREI, 0)
        assertEquals(0, verlassen)
    }

    @Test
    fun zurueckNachEinemFehlerNimmtIhnMit() {
        zeige(MANDAT)
        fuelleMandat()
        tippe(ERTEILEN)
        antworte(Ergebnis.fehler("Der Verein zieht gerade nicht ein."))
        zurueck()
        assertEquals(NOTFALLKONTAKT, schritt)
        warte(1_000)
        steht("Der Verein zieht gerade nicht ein.", 0)
        assertEquals(1, nein)
        // Vorwaerts beginnt das Mandat von vorn.
        tippe("Überspringen")
        warte(1_000)
        assertEquals(MANDAT, schritt)
        steht("Der Verein zieht gerade nicht ein.", 0)
        assertEquals(1, nein)
    }

    // ---- Fertig ---------------------------------------------------------------------------

    @Test
    fun fertigZeigtDenHakenUndFuehrtInDieTabs() {
        zeigeFrei(EINSTELLUNGEN)
        tippe("keine")
        tippe("Fertig")
        antworte()
        warte(450)
        assertEquals(0, verlassen)
        assertEquals(1, ja)
        warte(200)
        assertEquals(1, verlassen)
        assertEquals(listOf(OnboardingLogik.EINGERICHTET to true), gemeldet)
        drehen()
        warte(1_000)
        assertEquals("einmal", 1, verlassen)
        assertEquals(1, ja)
        assertEquals(1, q.gesendet.size)
    }

    @Test
    fun zurueckBeimHakenVonFertig() {
        zeigeFrei(EINSTELLUNGEN)
        tippe("keine")
        tippe("Fertig")
        antworte()
        warte(200)
        zurueck()
        assertEquals(TENNIS, schritt)
        warte(1_000)
        assertEquals("der geplante Wechsel entfällt", 0, verlassen)
        // Oben im Schritt: Eine Meldung unten laege auf "Weiter" und spraeche vom ganzen Konto.
        steht("Gespeichert.")
        assertEquals(emptyList<Any>(), gemeldet)
        // Neben einem Fehler dieses Schritts laese es sich wie dessen Ergebnis.
        fuelle(Lk.FELD_LABEL, "18,5")
        tippe("Weiter")
        antworte(Ergebnis.fehler("Das ging nicht."))
        warte(1_000)
        steht("Das ging nicht.")
        steht("Gespeichert.", 0)
    }

    /** Seit dem Oeffnen im Web umgestellt: "Fertig" ohne eigene Wahl laesst es dabei. */
    @Test
    fun fertigUeberschreibtKeineNeuereWahl() {
        zeigeFrei(EINSTELLUNGEN)
        q.zustand = q.zustand.copy(onboarding = q.zustand.onboarding.copy(mailbenachrichtigung = "keine"))
        tippe("Fertig")
        warte(700)
        assertEquals(emptyList<String>(), q.gesendet)
        assertEquals(1, verlassen)
    }

    @Test
    fun fertigOhneAntwortLaedtZumWiederholenEin() {
        zeigeFrei(EINSTELLUNGEN)
        tippe("keine")
        tippe("Fertig")
        antworte(ohneAntwort)
        warte(1_000)
        steht(OHNE_NETZ)
        // Es kam doch an: Denselben Wert nimmt die Datenbank nicht noch einmal.
        q.zustand = q.zustand.copy(onboarding = q.zustand.onboarding.copy(mailbenachrichtigung = "keine"))
        tippe(ERNEUT_VERSUCHEN)
        warte(700)
        assertEquals(1, verlassen)
        assertEquals(1, q.gesendet.size)
    }

    // ---- Einwilligungen und E-Mail-Wahl -----------------------------------------------------

    private val foto = Einwilligung("foto", "Fotos", "Auf der Website.", gesetzt = true, darfIch = true)
    private val chat = Einwilligung("chat", "Messenger", "Für die Gruppe.", gesetzt = false, darfIch = true)

    /** Was jetzt in der Datenbank steht, etwa nach einer Aenderung im Web. */
    private fun jetzt(vararg m: Einwilligung) { q.zustand = q.zustand.copy(merkmale = m.toList()) }
    private fun jetzt(mail: String?, vararg angebot: String) { q.zustand = mitMail(q.zustand, mail, *angebot) }
    private fun mitMail(z: OnboardingZustand, mail: String?, vararg angebot: String) =
        z.copy(onboarding = z.onboarding.copy(mailbenachrichtigung = mail), mailOptionen = angebot.map { MerkmalZeile.Option(it) })

    private fun zeigeEinwilligungen(vararg m: Einwilligung = arrayOf(foto, chat)) =
        zeigeFrei(EINWILLIGUNGEN, OnboardingBeispiel.erwachsen.copy(merkmale = m.toList()))

    private fun schalter(name: String) = compose.onNode(hasText(name) and isToggleable())
    private fun schalte(name: String) {
        schalter(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    /**
     * "Fotos" wird aus- und "Messenger" eingeschaltet, dann aendert der Verein etwas. Es geht nichts hinaus, die Seite
     * zeigt den neuen Stand, und nur die Wahl dazu ist zurueckgesetzt; die andere geht mit dem naechsten Tipp hinaus.
     */
    private fun inzwischen(vararg neu: Einwilligung, bleibt: String, danach: String) {
        zeigeEinwilligungen()
        schalte("Fotos")
        schalte("Messenger")
        jetzt(*neu)
        tippe("Weiter")
        assertEquals(emptyList<String>(), q.gesendet)
        drehen()
        warte(1_000)
        steht(INZWISCHEN)
        assertEquals(EINWILLIGUNGEN, schritt)
        compose.onAllNodes(isToggleable()).assertCountEquals(neu.size)
        for (m in neu) {
            schalter(m.name).assertTextContains(m.beschreibung!!)
            if (m.gesetzt != (m.name == bleibt)) schalter(m.name).assertIsOn() else schalter(m.name).assertIsOff()
        }
        assertEquals("eine zurückgesetzte Wahl ist kein Tipp", listOf(HapticFeedbackType.Reject), impulse)
        tippe("Weiter")
        assertEquals(listOf(danach), q.gesendet)
        antworte()
        assertEquals(TENNIS, schritt)
    }

    /** Sonst verschwaende der Widerruf, und der Assistent ginge weiter, als waere er gespeichert. */
    @Test
    fun einwilligungInzwischenStillgelegt() = inzwischen(chat, bleibt = "Messenger", danach = "chat=ja")

    /** Ein Ja gilt nur fuer den Text, der dabei zu lesen war. */
    @Test
    fun einwilligungInzwischenAndererName() =
        inzwischen(foto, chat.copy(name = "Messenger und Werbung"), bleibt = "Fotos", danach = "foto weg")

    @Test
    fun einwilligungInzwischenAndereBeschreibung() =
        inzwischen(foto, chat.copy(beschreibung = "Auch für Werbung."), bleibt = "Fotos", danach = "foto weg")

    /** Bestaetigt Gespeichertes geht nicht noch einmal hinaus: Bis dahin ist es vielleicht im Web widerrufen. */
    @Test
    fun einTeilDerEinwilligungenIstGespeichert() {
        zeigeEinwilligungen(foto.copy(gesetzt = false), chat)
        schalte("Fotos")
        schalte("Messenger")
        tippe("Weiter")
        antworte()
        antworte(ohneAntwort)
        warte(1_000)
        drehen()
        schalter("Fotos").assertIsOn()
        schalter("Messenger").assertIsOn()
        tippe(ERNEUT_VERSUCHEN)
        assertEquals("offen ist nur, was ohne Antwort blieb", listOf("foto=ja", "chat=ja", "chat=ja"), q.gesendet)
        antworte()
        assertEquals(TENNIS, schritt)
    }

    /**
     * "Fotos" lehnt die Datenbank ab, dann steht das Ja doch da (im Web erteilt), und "Messenger" heisst neu: Die Seite haelt an.
     * Wird "Fotos" danach widerrufen, bleibt es beim Nein. Der einzige Aufruf ist der abgelehnte.
     */
    @Test
    fun imWebErteiltUndWiderrufen() {
        val neu = chat.copy(name = "Messenger und Werbung")
        zeigeEinwilligungen(foto.copy(gesetzt = false), chat)
        schalte("Fotos")
        schalte("Messenger")
        tippe("Weiter")
        antworte(Ergebnis.fehler("Das ging nicht."))
        warte(1_000)
        jetzt(foto, neu)
        tippe("Weiter")
        warte(1_000)
        steht(INZWISCHEN)
        schalter("Fotos").assertIsOn()
        jetzt(foto.copy(gesetzt = false), neu)
        tippe("Weiter")
        assertEquals(listOf("foto=ja"), q.gesendet)
        assertEquals(TENNIS, schritt)
    }

    /** Faellt die Zeile darueber weg, rueckt ein Schalter nur nach: Er legt sich nicht um, als haette ihn jemand bewegt. */
    @Test
    fun derSchalterDarunterBewegtSichNicht() {
        fun bild() = schalter("Messenger").captureToImage().toPixelMap().buffer
        val an = chat.copy(gesetzt = true)
        zeigeEinwilligungen(foto, an)
        schalte("Fotos")
        warte(1_000)
        jetzt(an)
        tippe("Weiter")
        compose.onAllNodes(isToggleable()).assertCountEquals(1)
        val nachgerueckt = bild()
        warte(1_000)
        assertArrayEquals(bild(), nachgerueckt)
    }

    /** Es ist alles gespeichert, nur der naechste Schritt laedt nicht. */
    @Test
    fun dieEinwilligungenGehenNurEinmalHinaus() {
        zeigeEinwilligungen()
        schalte("Messenger")
        tippe("Weiter")
        q.wartet = CompletableDeferred()
        antworte()
        warte(64)
        schalter("Messenger").assertIsOn()
        q.ladbar = false
        compose.runOnUiThread { q.wartet!!.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        steht(OHNE_NETZ)
        schalter("Messenger").assertIsOn()
        q.ladbar = true
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(listOf("chat=ja"), q.gesendet)
        assertEquals(TENNIS, schritt)
    }

    /** Hin und zurueck ist keine eigene Wahl: Was im Web widerrufen ist, bleibt es. Kam das Hin ohne Antwort an, zaehlt das Zurueck. */
    @Test
    fun eineEinwilligungHinUndZurueck() {
        zeigeEinwilligungen()
        schalte("Fotos")
        schalte("Fotos")
        schalte("Messenger")
        jetzt(foto.copy(gesetzt = false), chat)
        tippe("Weiter")
        assertEquals(listOf("chat=ja"), q.gesendet)
        antworte(ohneAntwort)
        warte(1_000)
        schalter("Fotos").assertIsOff()
        schalte("Messenger")
        warte(500)
        jetzt(foto.copy(gesetzt = false), chat.copy(gesetzt = true))
        tippe("Weiter")
        assertEquals(listOf("chat=ja", "chat weg"), q.gesendet)
    }

    @Test
    fun dieAngetippteMailWahlGibtEsNichtMehr() {
        zeigeFrei(EINSTELLUNGEN)
        tippe("keine")
        jetzt("alle", "alle", "wichtige")
        q.wartet = CompletableDeferred()
        tippe("Fertig")
        compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        compose.runOnUiThread { q.wartet!!.complete(Unit) }
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        compose.waitForIdle()
        warte(1_000)
        assertEquals(emptyList<String>(), q.gesendet)
        steht(INZWISCHEN)
        steht("keine", 0)
        compose.onNode(isSelected()).assertTextContains("alle")
        assertEquals(listOf(HapticFeedbackType.Reject), impulse)
        tippe("Fertig")
        warte(700)
        assertEquals(emptyList<String>(), q.gesendet)
        assertEquals(1, verlassen)
    }

    /** Fuer den Versand gilt eine gespeicherte Wahl weiter, auch wenn sie niemand mehr waehlen kann. */
    @Test
    fun eineStillgelegteMailWahlBleibt() = fertigOhneTipp("keine", "alle", "wichtige")

    /** Eine Vorgabe, die nicht dasteht, speichert niemand ungelesen. Sie gilt auch so. */
    @Test
    fun dieVorgabeStehtNichtDa() = fertigOhneTipp(null, "alle", "keine")

    private fun fertigOhneTipp(mail: String?, vararg angebot: String) {
        zeigeFrei(EINSTELLUNGEN, mitMail(OnboardingBeispiel.erwachsen, mail, *angebot))
        if (mail == null) jetzt(null, "alle", "wichtige", "keine")
        tippe("Fertig")
        assertEquals(emptyList<String>(), q.gesendet)
        compose.onAllNodes(isSelected()).assertCountEquals(0)
        warte(700)
        assertEquals(1, verlassen)
    }

    /** Gespeichert, nur der Rest scheitert. Danach gilt, was im Web neuer ist. */
    @Test
    fun dieMailWahlGehtNurEinmalHinaus() {
        zeigeFrei(EINSTELLUNGEN)
        tippe("keine")
        tippe("Fertig")
        q.ladbar = false
        antworte()
        warte(1_000)
        steht(OHNE_NETZ)
        compose.onNode(isSelected()).assertTextContains("keine")
        q.ladbar = true
        tippe(ERNEUT_VERSUCHEN)
        warte(700)
        assertEquals(1, q.gesendet.size)
        assertEquals(1, verlassen)
    }

    // ---- Passwort --------------------------------------------------------------------------

    /** Dasselbe Passwort lehnte der Server ein zweites Mal ab. Steht es schon, geht es ohne neues Senden weiter. */
    @Test
    fun passwortOhneAntwort() {
        val z = OnboardingBeispiel.erwachsen
        zeige(PASSWORT, z.copy(onboarding = z.onboarding.copy(schritte = z.schritte.map { if (it.key == PASSWORT) it.copy(erledigt = false) else it })))
        fuelle("Neues Passwort", "Testbeispiel-123")
        fuelle("Passwort wiederholen", "Testbeispiel-123")
        tippe("Weiter")
        antworte(ohneAntwort)
        warte(1_500)
        steht(OnboardingLogik.PASSWORT_OFFEN)
        q.ladbar = false
        tippe("Weiter")
        warte(1_500)
        steht(OnboardingLogik.PASSWORT_OFFEN)
        knopf("Weiter").assertIsEnabled()
        q.ladbar = true
        q.erledige(PASSWORT)
        tippe("Weiter")
        assertEquals(STAMMDATEN, schritt)
        assertEquals(listOf("passwort"), q.gesendet)
    }

    /** Zwei Versuche ohne Antwort, das erste Passwort kam spaet an, das zweite nicht: "Gesetzt" bestaetigt dann nicht, was zuletzt dastand. */
    @Test
    fun einAnderesPasswortNachFehlenderAntwort() {
        val z = OnboardingBeispiel.erwachsen
        zeige(PASSWORT, z.copy(onboarding = z.onboarding.copy(schritte = z.schritte.map { if (it.key == PASSWORT) it.copy(erledigt = false) else it })))
        fuelle("Neues Passwort", "Testbeispiel-123")
        fuelle("Passwort wiederholen", "Testbeispiel-123")
        tippe("Weiter")
        // Aus dem ersten Schritt fuehrt Zurueck sonst aus der App.
        zurueck()
        assertTrue("noch da", !compose.activity.isFinishing)
        antworte(ohneAntwort)
        warte(1_500)
        fuelle("Neues Passwort", "Testbeispiel-456")
        fuelle("Passwort wiederholen", "Testbeispiel-456")
        tippe("Weiter")
        antworte(ohneAntwort)
        warte(1_500)
        q.erledige(PASSWORT)
        tippe("Weiter")
        warte(1_000)
        assertEquals(PASSWORT, schritt)
        steht(OnboardingLogik.PASSWORT_INZWISCHEN)
        steht("Dein Passwort ist gesetzt.")
        assertEquals(listOf("passwort", "passwort"), q.gesendet)
        tippe("Weiter")
        assertEquals(STAMMDATEN, schritt)
    }

    // ---- Zwei Knoepfe -----------------------------------------------------------------------

    @Test
    fun ueberspringenZeigtNurSeinEigenes() {
        zeige(NOTFALLKONTAKT)
        q.wartet = CompletableDeferred()
        tippe("Überspringen")
        warte(600)
        compose.onNode(laedt).assertTextContains("Überspringen")
        knopf("Weiter").assertIsNotEnabled()
        drehen()
        compose.onNode(laedt).assertTextContains("Überspringen")
        q.ladbar = false
        compose.runOnUiThread { q.wartet!!.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        steht(OHNE_NETZ)
        knopf("Weiter").assertIsEnabled()
        val grund = compose.onNode(hasText(OHNE_NETZ)).rand()
        assertTrue("zwischen den Knöpfen", grund.top >= knopf("Weiter").rand().bottom && grund.bottom <= knopf("Überspringen").rand().top)
        q.ladbar = true
        q.wartet = null
        tippe("Überspringen")
        assertEquals(MANDAT, schritt)
        steht(OHNE_NETZ, 0)
        assertEquals(0 to 1, ja to nein)
        assertEquals(emptyList<String>(), q.gesendet)
    }

    /** Hinter "Erneut versuchen" uebersprange, wer inzwischen etwas eingetragen hat, und verloere es. */
    @Test
    fun ueberspringenBehaeltSeinenNamen() {
        zeige(NOTFALLKONTAKT)
        q.ladbar = false
        tippe("Überspringen")
        warte(1_000)
        steht(OHNE_NETZ)
        q.ladbar = true
        fuelle("Name", "Kim")
        knopf("Überspringen").assertIsEnabled()
        knopf(ERNEUT_VERSUCHEN).assertDoesNotExist()
        tippe("Weiter")
        assertEquals(listOf("notfall Kim"), q.gesendet)
    }

    /** Wer beim Laden auf den anderen Knopf drueckt und erst nach dem Fehler loslaesst, hat ihn nicht gemeint. */
    @Test
    fun derNachbarNimmtBeimLadenKeinenFinger() {
        zeige(NOTFALLKONTAKT)
        fuelle("Name", "Kim")
        tippe("Weiter")
        knopf("Überspringen").performTouchInput { down(center) }
        warte(200)
        antworte(Ergebnis.fehler("Das ging nicht."))
        warte(1_000)
        knopf("Überspringen").performTouchInput { up() }
        warte(500)
        assertEquals(NOTFALLKONTAKT, schritt)
        steht("Das ging nicht.")
        // Umgekehrt genauso.
        q.wartet = CompletableDeferred()
        tippe("Überspringen")
        knopf("Weiter").performTouchInput { down(center) }
        warte(200)
        q.ladbar = false
        compose.runOnUiThread { q.wartet!!.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        knopf("Weiter").performTouchInput { up() }
        warte(500)
        assertEquals(listOf("notfall Kim"), q.gesendet)
    }

    /** Was man beim Laden tippt, gilt nicht und ist auch danach nicht halb da. */
    @Test
    fun eingabenBeimLadenAendernNichts() {
        zeigeFrei(EINWILLIGUNGEN)
        val schalter = compose.onNode(isToggleable())
        schalter.performTouchInput { click() }
        warte(64)
        schalter.assertIsOn()
        tippe("Weiter")
        schalter.performTouchInput { click() }
        schalter.performSemanticsAction(SemanticsActions.OnClick)
        warte(64)
        schalter.assertIsOn()
        antworte(ohneAntwort)
        warte(1_000)
        schalter.assertIsOn()
        schalter.performTouchInput { click() }
        warte(64)
        schalter.assertIsOff()
        steht(OHNE_NETZ, 0)
        assertEquals(1, q.gesendet.size)
    }

    // ---- Platz ----------------------------------------------------------------------------

    /** Knopf und Grund liegen ganz im Bild, auch wo die Leiste mitscrollt. */
    @Test
    fun grosseSchriftAufKleinenBildern() {
        schrift = 2f
        for ((b, h) in listOf(320.dp to 568.dp, 568.dp to 320.dp, 412.dp to 915.dp)) {
            breite = b
            hoehe = h
            compose.mainClock.autoAdvance = true
            zeige(MANDAT)
            fuelleMandat()
            tippeImBild(ERTEILEN)
            q.ladbar = false
            antworte(ohneAntwort)
            warte(3_000)
            ganzImBild(hasText(OnboardingLogik.MANDAT_OFFEN), "$b x $h")
            ganzImBild(hasText(ERTEILEN) and hasClickAction(), "$b x $h")

            compose.mainClock.autoAdvance = true
            zeige(NOTFALLKONTAKT)
            fuelle("Name", "Kim")
            tippeImBild("Weiter")
            antworte(Ergebnis.fehler("Das ging nicht."))
            warte(3_000)
            ganzImBild(hasText("Das ging nicht."), "$b x $h")
            ganzImBild(hasText("Weiter") and hasClickAction(), "$b x $h")
            q.ladbar = false
            tippeImBild("Überspringen")
            warte(3_000)
            ganzImBild(hasText(OHNE_NETZ), "$b x $h")
        }
    }

    /** Mit Tastatur ist der Grund allein so hoch wie das Bild. Dann scrollt die Leiste mit, und der Knopf ist erreichbar. */
    @Test
    fun grosseSchriftMitTastatur() {
        schrift = 2f
        breite = 320.dp
        hoehe = 300.dp
        zeige(MANDAT)
        fuelleMandat()
        tippeImBild(ERTEILEN)
        q.ladbar = false
        antworte(ohneAntwort)
        warte(3_000)
        assertTrue(compose.onNode(hasText(OnboardingLogik.MANDAT_OFFEN)).rand().height > 0)
        compose.mainClock.autoAdvance = true
        knopf(ERTEILEN).performScrollTo()
        ganzImBild(hasText(ERTEILEN) and hasClickAction(), "320 x 300")
    }

    /** Die Leiste scrollt mit, und jemand liest oben: Der Grund kommt dorthin, statt die Seite zu holen. */
    @Test
    fun weggescrolltBleibtManWoManIst() {
        schrift = 2f
        breite = 320.dp
        hoehe = 300.dp
        zeige(MANDAT)
        fuelleMandat()
        tippeImBild(ERTEILEN)
        compose.mainClock.autoAdvance = true
        feld("Kontoinhaber").performScrollTo()
        compose.mainClock.autoAdvance = false
        val vorher = feld("Kontoinhaber").rand()
        antworte(Ergebnis.fehler("Das ging nicht."))
        warte(1_000)
        assertEquals(vorher, feld("Kontoinhaber").rand())
        ganzImBild(hasText("Das ging nicht.") and SemanticsMatcher.keyIsDefined(SemanticsProperties.LiveRegion), "weggescrollt")
        assertEquals(1, nein)
    }

    /** Wie [tippe], aber erst dorthin gescrollt, wo die Leiste mitscrollt: Sonst traefe man den Knopf nicht. */
    private fun tippeImBild(name: String) {
        val scrollt = hasText(name) and hasClickAction() and hasAnyAncestor(hasScrollAction())
        if (compose.onAllNodes(scrollt).fetchSemanticsNodes().isNotEmpty()) {
            compose.mainClock.autoAdvance = true
            compose.onNode(scrollt).performScrollTo()
            compose.mainClock.autoAdvance = false
        }
        tippe(name)
    }

    /** Zum Knopf musste man ans Ende scrollen. Der naechste Schritt beginnt trotzdem oben. */
    @Test
    fun derNaechsteSchrittBeginntOben() {
        schrift = 2f
        breite = 320.dp
        hoehe = 300.dp
        zeige(NOTFALLKONTAKT)
        val oben = compose.onNode(hasText(titel(NOTFALLKONTAKT))).rand().top
        tippeImBild("Überspringen")
        warte(500)
        assertEquals(MANDAT, schritt)
        assertEquals(oben, compose.onNode(hasText(titel(MANDAT))).rand().top)
    }

    private fun titel(k: OnboardingSchrittKey) = q.zustand.schritte.first { it.key == k }.titel

    private fun ganzImBild(was: SemanticsMatcher, wo: String) = compose.onNode(was).let {
        val rand = it.rand()
        assertTrue("$wo: ${was.description} liegt bei $rand", rand.height >= it.fetchSemanticsNode().size.height - 1)
    }

    private companion object {
        const val ERTEILEN = "Mandat erteilen"
        const val OHNE_NETZ = "Keine Verbindung zum Server."
        const val INZWISCHEN = "Die Auswahl hat sich inzwischen geändert. Bitte sieh sie dir noch einmal an."
        val FREI = OnboardingLogik.FREIGESCHALTET_TITEL
    }
}
