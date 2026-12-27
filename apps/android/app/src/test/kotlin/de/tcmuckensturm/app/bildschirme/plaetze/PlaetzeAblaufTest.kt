package de.tcmuckensturm.app.bildschirme.plaetze

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.bildschirme.home.Beispiele
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.PlatzQuelle
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Suchfilter
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Der ganze Tab nach dem Absenden, mit gestellter Uhr. Den Haken selbst prueft BlattTest. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1600dp-xxhdpi")
class PlaetzeAblaufTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    /** Haelt jedes Schreiben an, bis der Test antwortet. */
    private class Gehalten(val innen: PlatzAttrappe = PlatzAttrappe()) : PlatzQuelle by innen {
        val antworten = mutableListOf<CompletableDeferred<PlatzErgebnis>>()
        var gesucht: Boolean? = null

        private suspend fun warte() = CompletableDeferred<PlatzErgebnis>().also { antworten += it }.await()

        override suspend fun bucheplatz(
            platzId: String, beginn: Instant, typ: String, mitspieler: List<String>, gaeste: List<String>, sucheMitspieler: Boolean, filter: Suchfilter,
        ): PlatzErgebnis {
            gesucht = sucheMitspieler
            return warte()
        }
        override suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>) = warte()
        override suspend fun storniereBuchung(belegungId: String, grund: String?) = warte()
        override suspend fun spieleMit(belegungId: String) = warte()
        override suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean) = warte()
        override suspend fun setzeUm(belegungId: String, platzId: String, tag: String, minute: Int, grund: String?) = warte()
        override suspend fun sperre(platzId: String, von: Instant, bis: Instant, typCode: String, grund: String, verdraengen: Boolean) = warte()
        override suspend fun aendereSperre(
            belegungId: String, platzIds: List<String>, von: Instant, bis: Instant, typCode: String, grund: String, verdraengen: Boolean,
        ) = warte()
    }

    private class Spiele : SpieleQuelle {
        val antworten = mutableListOf<CompletableDeferred<PlatzErgebnis>>()
        var offen = listOf(Beispiele.offen[0].copy(frei = 2))
        var meine: List<MeineBuchung> = emptyList()
        /** Haelt das Laden an, bis der Test es freigibt. */
        var wartet: CompletableDeferred<Unit>? = null
        var meineKommenAn = true
        var geladen = 0

        fun dabei() {
            offen = offen.map { it.copy(binDabei = true, frei = 1) }
        }

        override suspend fun meineBuchungen() = if (meineKommenAn) meine else throw Meldung("Keine Verbindung zum Server.")
        override suspend fun offeneSpiele(): List<OffenesSpiel> {
            geladen++
            return offen.also { wartet?.await() }
        }
        override suspend fun spieleMit(bookingId: String) = CompletableDeferred<PlatzErgebnis>().also { antworten += it }.await()
    }

    private val ohneAntwort = PlatzErgebnis(false, "Keine Verbindung zum Server.", ohneAntwort = true, erfolg = "Hat doch geklappt.")
    private val impulse = mutableListOf<HapticFeedbackType>()
    private val fuehler = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
    }
    private var gezeigt: @Composable () -> Unit = {}

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    private fun setzeInhalt() = compose.runOnUiThread {
        compose.activity.setContent { CompositionLocalProvider(LocalHapticFeedback provides fuehler) { TcmTheme(dunkel = false) { gezeigt() } } }
    }

    private fun zeige(inhalt: @Composable () -> Unit) {
        gezeigt = inhalt
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun zeige(q: Gehalten, oeffne: PlaetzeModell.() -> Unit): PlaetzeModell {
        val m = PlaetzeModell(q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        m.oeffne()
        zeige { PlaetzeInhalt(m, zustand = PlaetzeZustand()) }
        return m
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt()
        compose.waitForIdle()
        warte(1_000)
    }

    private fun knopf(name: String): SemanticsNodeInteraction =
        compose.onNode((hasText(name) or hasContentDescription(name)) and hasClickAction())

    private fun tippe(knoten: SemanticsNodeInteraction) {
        knoten.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun tippe(name: String) = tippe(knopf(name))

    private fun MutableList<CompletableDeferred<PlatzErgebnis>>.antworte(r: PlatzErgebnis) {
        compose.runOnUiThread { last().complete(r) }
        compose.waitForIdle()
        warte(64)
    }

    private fun zaehle(text: String) = compose.onAllNodes(hasText(text, substring = true))
    private fun ansage(text: String) = compose.onAllNodes(hasContentDescription(text))

    // ---- Buchen ---------------------------------------------------------------------

    private val buchen = "Platz 2 buchen"
    private val gebucht = PlatzAttrappe.EIGENE.copy(
        belegungId = "neu", platzId = "p2", beginn = PlatzAttrappe.zeit(17 * 60), ende = PlatzAttrappe.zeit(18 * 60), spielerIds = listOf("m1"),
    )

    /** Das Blatt fuer Platz 2 um 17 Uhr mit einem Mitspieler. */
    private fun zeigeBuchen(q: Gehalten): PlaetzeModell {
        val m = zeige(q) {
            auswahl = Auswahl("p2", 17 * 60, 21 * 60)
            buchenAuf(platz("p2")!!, 17 * 60)
        }
        compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput("Eva")
        compose.waitForIdle()
        warte(64)
        tippe("Muster, Eva")
        return m
    }

    /** Die Bestaetigung nennt Platz und Zeit und kommt sofort, ohne Haken davor. */
    @Test
    fun gebuchtSchliesstGleichUndMeldetEinmal() {
        val q = Gehalten()
        val m = zeigeBuchen(q)
        tippe(buchen)
        knopf(buchen).assertIsNotEnabled()
        tippe(buchen)
        assertEquals("ein zweiter Tipp sendet nichts", 1, q.antworten.size)
        q.innen.belegung += gebucht
        q.antworten.antworte(PlatzErgebnis(true, "Platz gebucht."))
        zaehle("nicht mehr frei").assertCountEquals(0)
        warte(500)
        assertNull(m.fenster)
        zaehle("Platz 2 ist gebucht").assertCountEquals(1)
        assertNull(m.auswahl)
        assertTrue(m.belegung.any { it.belegungId == "neu" })
    }

    /** Weder Erfolg noch eine Einladung zum zweiten Tipp. Danach sagt das Nein der Datenbank, dass es doch geklappt hat. */
    @Test
    fun buchenOhneAntwort() {
        val q = Gehalten()
        val m = zeigeBuchen(q)
        tippe(buchen)
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        zaehle("Der Platz ist vielleicht schon gebucht. Schließe das Blatt, lade neu und sieh zuerst nach.").assertCountEquals(1)
        compose.onNodeWithText(ERNEUT_VERSUCHEN).assertDoesNotExist()
        assertNotNull(m.fenster)
        assertNull(m.meldung)

        tippe(buchen)
        q.innen.belegung += gebucht
        q.antworten.antworte(PlatzErgebnis(false, "Der Platz ist belegt."))
        warte(500)
        assertNull(m.fenster)
        zaehle("Platz 2 ist gebucht").assertCountEquals(1)
        zaehle("belegt.").assertCountEquals(0)
    }

    /** Die Antwort kommt nach dem Drehen: Eingaben stehen noch da, gesendet wird nichts noch einmal. */
    @Test
    fun gedrehtBeimBuchen() {
        val q = Gehalten()
        val m = zeigeBuchen(q)
        tippe(buchen)
        drehen()
        compose.onNodeWithContentDescription("Eva Muster entfernen").assertExists()
        knopf(buchen).assertIsNotEnabled()
        q.antworten.antworte(PlatzErgebnis(true, "Platz gebucht."))
        warte(500)
        assertEquals(1, q.antworten.size)
        assertNull(m.fenster)
        zaehle("Platz 2 ist gebucht").assertCountEquals(1)
        drehen()
        zaehle("Platz 2 ist gebucht").assertCountEquals(0)
    }

    /** Solange das Blatt noch zugeht, hat die Bestaetigung niemand gelesen: Dann kommt sie nach dem Drehen. */
    @Test
    fun gleichNachDemBuchenGedreht() {
        val q = Gehalten()
        val m = zeigeBuchen(q)
        tippe(buchen)
        q.antworten.antworte(PlatzErgebnis(true, "Platz gebucht."))
        drehen()
        assertNull(m.fenster)
        zaehle("Platz 2 ist gebucht").assertCountEquals(1)
        drehen()
        zaehle("Platz 2 ist gebucht").assertCountEquals(0)
    }

    /** Sind alle Plaetze besetzt, ist der Schalter weg. Die Datenbank lehnte die Suche ab, und man koennte nichts tun. */
    @Test
    fun vollBesetztSuchtNiemanden() {
        val q = Gehalten()
        zeige(q) { buchenAuf(platz("p2")!!, 17 * 60) }
        tippe(compose.onNode(isToggleable()))
        compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput("Eva")
        compose.waitForIdle()
        warte(64)
        tippe("Muster, Eva")
        tippe(buchen)
        assertEquals(false, q.gesucht)
    }

    // ---- Sperren --------------------------------------------------------------------

    private fun zeigeSperren(q: Gehalten, antwort: PlatzErgebnis) {
        zeige(q) { buchenAuf(platz("p2")!!, 17 * 60) }
        tippe(compose.onNode(hasText("Stattdessen sperren", substring = true) and hasClickAction()))
        tippe("Sperren")
        q.antworten.antworte(antwort)
    }

    /** Was noch niemand lesen konnte, schuetzt nur seinen eigenen Knopf vor dem schnellen zweiten Tipp. */
    @Test
    fun nachDochNichtGehtDerNaechsteKnopfSofort() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        zeigeSperren(q, ohneAntwort)
        tippe("Sperren")
        assertEquals("den Grund hat noch niemand gelesen", 1, q.antworten.size)
        tippe("Doch nicht")
        zaehle("Noch 1 Mitspieler wählen").assertCountEquals(1)
        compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput("Eva")
        compose.waitForIdle()
        warte(64)
        tippe("Muster, Eva")
        tippe(buchen)
        assertEquals(2, q.antworten.size)
    }

    /** Was der Knopf tut, bleibt gleich, also auch sein Name. */
    @Test
    fun scheitertDasVerdraengenBleibtDerNameDesKnopfs() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        zeigeSperren(q, PlatzErgebnis(false, "1 Buchung liegt in diesem Zeitraum.", kollisionen = 1))
        warte(1_500)
        tippe("1 Buchung verdrängen")
        q.antworten.antworte(PlatzErgebnis(false, "Das geht gerade nicht."))
        warte(1_500)
        zaehle("Das geht gerade nicht.").assertCountEquals(1)
        knopf("1 Buchung verdrängen").assertIsEnabled()
        knopf("Sperren").assertDoesNotExist()
    }

    /** Der Haken nennt keine Zahl. */
    @Test
    fun wieVieleVerdraengtSindStehtInDerLeiste() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        val m = zeige(q) { oeffne(PlatzAttrappe.SPERRE) }
        tippe("Sperrung bearbeiten")
        tippe("Änderungen speichern")
        q.antworten.antworte(PlatzErgebnis(true, "Sperrung geändert, 1 Buchung verdrängt.", zeigen = true))
        assertNotNull("erst der Haken", m.fenster)
        warte(1_500)
        assertNull(m.fenster)
        zaehle("1 Buchung verdrängt.").assertCountEquals(1)
    }

    // ---- Stornieren -----------------------------------------------------------------

    private fun zeigeStorno(q: Gehalten): PlaetzeModell {
        val m = zeige(q) { oeffne(PlatzAttrappe.EIGENE) }
        tippe("Buchung stornieren")
        tippe("Wirklich stornieren")
        return m
    }

    /** Der Haken hat es gezeigt: Dahinter wird es nur noch vorgelesen, und zwar einmal. */
    @Test
    fun storniertZeigtDenHakenUndWirdVorgelesen() {
        val q = Gehalten()
        val m = zeigeStorno(q)
        q.innen.belegung -= PlatzAttrappe.EIGENE
        q.antworten.antworte(PlatzErgebnis(true, "Buchung storniert."))
        assertTrue("dahinter ist schon neu geladen", m.belegung.none { it.belegungId == "eigen" })
        warte(400)
        assertNotNull("der Haken steht noch", m.fenster)
        warte(600)
        assertNull(m.fenster)
        warte(500)
        ansage("Buchung storniert.").assertCountEquals(1)
        zaehle("Buchung storniert.").assertCountEquals(0)
        warte(5_000)
        ansage("Buchung storniert.").assertCountEquals(0)
        assertNull(m.meldung)
    }

    /** Wer vorher geht, hat den Haken nicht ganz gesehen: Dann steht es in der Leiste. */
    @Test
    fun schliessenWaehrendDesHakensGehtSofort() {
        val q = Gehalten()
        val m = zeigeStorno(q)
        q.antworten.antworte(PlatzErgebnis(true, "Buchung storniert."))
        warte(100)
        tippe("Schließen")
        warte(350)
        assertNull(m.fenster)
        zaehle("Buchung storniert.").assertCountEquals(1)
        // Was danach aufgeht, trifft der geplante Wechsel nicht mehr.
        compose.runOnUiThread { m.oeffne(PlatzAttrappe.SUCHT) }
        warte(2_000)
        assertNotNull(m.fenster)
    }

    @Test
    fun stornierenOhneAntwortUndGedreht() {
        val q = Gehalten()
        val m = zeigeStorno(q)
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        zaehle("Die Buchung ist vielleicht schon storniert.").assertCountEquals(1)
        drehen()
        zaehle("Die Buchung ist vielleicht schon storniert.").assertCountEquals(1)
        knopf("Wirklich stornieren").assertIsEnabled()
        assertEquals(1, q.antworten.size)
        assertNull(m.meldung)
    }

    // ---- Mitspieler und Suche ---------------------------------------------------------

    /** Zweimal gespeichert gilt derselbe Stand. Auch die alten Mitspieler lassen sich danach wieder speichern. */
    @Test
    fun mitspielerSpeichernOhneAntwortDarfManWiederholen() {
        val q = Gehalten()
        val m = zeige(q) { oeffne(PlatzAttrappe.EIGENE) }
        tippe("Eva Muster entfernen")
        tippe("Mitspieler speichern")
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        zaehle("Keine Verbindung zum Server.").assertCountEquals(1)
        knopf(ERNEUT_VERSUCHEN).assertIsEnabled()
        compose.onNodeWithContentDescription("Mitspieler suchen").performTextInput("Eva")
        compose.waitForIdle()
        warte(64)
        tippe("Muster, Eva")
        warte(1_000)
        tippe("Mitspieler speichern")
        q.antworten.antworte(PlatzErgebnis(false, "Das geht gerade nicht."))
        warte(1_500)
        zaehle("Das geht gerade nicht.").assertCountEquals(1)
        tippe("Mitspieler speichern")
        q.antworten.antworte(PlatzErgebnis(true, "Mitspieler aktualisiert."))
        warte(1_500)
        assertEquals(3, q.antworten.size)
        assertNull(m.fenster)
    }

    /** Mitspieler und Suche speichert die App einzeln. Der Haken am einen soll nicht auch fuer das andere gelten. */
    @Test
    fun mitGeaendertenMitspielernWartetDieSuche() {
        zeige(Gehalten()) { oeffne(PlatzAttrappe.SUCHT.copy(istEigene = true)) }
        compose.onNode(isToggleable()).assertIsOn()
        tippe("Anna Schmidt entfernen")
        compose.onNode(isToggleable()).assertDoesNotExist()
        zaehle("Speichere zuerst die Mitspieler.").assertCountEquals(1)
    }

    /** Wer beim Warten weitergerollt hat, wird nicht zum Knopf zurueckgeholt: Dann meldet das Blatt den Grund. */
    @Test
    @Config(qualifiers = "w412dp-h500dp-xxhdpi")
    fun werWeitergerolltHatBleibtDort() {
        val q = Gehalten()
        zeige(q) { oeffne(PlatzAttrappe.SUCHT.copy(istEigene = true)) }
        tippe("Damen")
        tippe("Suche ändern")
        compose.onNode(hasScrollAction() and hasAnyDescendant(hasText("18:00 – 19:00")))
            .performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, -9_999f) }
        warte(1_000)
        // Das Fenster eines Blatts hat hier keine Groesse, `isDisplayed` taugt deshalb nicht.
        fun zuSehen(text: String) = zaehle(text).fetchSemanticsNodes().any { !it.boundsInRoot.isEmpty }
        assertFalse(zuSehen("Suche ändern"))
        q.antworten.antworte(PlatzErgebnis(false, "Das geht gerade nicht."))
        warte(1_500)
        assertFalse("nicht zurueckgeholt", zuSehen("Suche ändern"))
        assertTrue(zuSehen("Das geht gerade nicht."))
    }

    /** Der Schalter hat keinen Haken: Scheitert es, springt er mit dem Grund zurueck, sonst meldet es die Leiste. */
    @Test
    fun sucheBeenden() {
        val q = Gehalten()
        val m = zeige(q) { oeffne(PlatzAttrappe.SUCHT.copy(istEigene = true)) }
        tippe(compose.onNode(isToggleable()))
        compose.onNode(isToggleable()).assertIsOff()
        q.antworten.antworte(PlatzErgebnis(false, "Das geht gerade nicht."))
        warte(1_500)
        compose.onNode(isToggleable()).assertIsOn()
        zaehle("Das geht gerade nicht.").assertCountEquals(1)
        tippe(compose.onNode(isToggleable()))
        q.antworten.antworte(PlatzErgebnis(true, "Die Suche ist beendet."))
        warte(500)
        assertNull(m.fenster)
        zaehle("Die Suche ist beendet.").assertCountEquals(1)
    }

    /** Bis zum Wechsel bleibt das Ziel stehen, auch wenn im neuen Plan dort nichts mehr frei ist. */
    @Test
    fun umgesetztBleibtDasZielBisZumWechselStehen() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        zeige(q) { oeffne(PlatzAttrappe.EIGENE) }
        tippe("Umsetzen")
        val ziel = "Neu: Platz 2 · "
        zaehle(ziel).assertCountEquals(1)
        tippe("Hierhin umsetzen")
        q.innen.belegung = listOf(PlatzAttrappe.SPERRE.copy(platzId = "p2", beginn = PlatzAttrappe.zeit(8 * 60)))
        q.antworten.antworte(PlatzErgebnis(true, "Die Buchung ist umgesetzt."))
        warte(300)
        zaehle(ziel).assertCountEquals(1)
    }

    /** "Doch nicht" verwirft. Sonst ginge die alte Endzeit beim naechsten Mal ungefragt mit hinaus. */
    @Test
    fun dochNichtVerwirftDieEingaben() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        zeige(q) { oeffne(PlatzAttrappe.SPERRE) }
        tippe("Sperrung bearbeiten")
        tippe("Bis 30 Minuten früher")
        compose.onNodeWithContentDescription("Bis 20:30 Uhr").assertExists()
        tippe("Doch nicht")
        tippe("Sperrung bearbeiten")
        compose.onNodeWithContentDescription("Bis 21:00 Uhr").assertExists()
    }

    /** Dort ist vielleicht inzwischen belegt, was eben noch frei war. */
    @Test
    fun jederTippAufDenZieltagLaedtNeu() {
        val q = Gehalten(PlatzAttrappe(platzrechte = true))
        zeige(q) { oeffne(PlatzAttrappe.EIGENE) }
        tippe("Umsetzen")
        val vorher = q.innen.tagesplanAufrufe
        // Der erste steht in der Tagesleiste dahinter.
        val freitag = compose.onAllNodes(hasContentDescription("Freitag, 30. Oktober") and hasClickAction())[1]
        tippe(freitag)
        assertEquals(vorher + 1, q.innen.tagesplanAufrufe)
        tippe(freitag)
        assertEquals(vorher + 2, q.innen.tagesplanAufrufe)
    }

    /** Vielleicht steht das Spiel schon bei den offenen: Dann reicht es nicht, den Schalter nur umzulegen. */
    @Test
    fun ausschaltenNachUngeklaertemStartSendet() {
        val q = Gehalten()
        zeige(q) { oeffne(PlatzAttrappe.SUCHT.copy(istEigene = true, suchtMitspieler = false)) }
        tippe(compose.onNode(isToggleable()))
        tippe("Suche starten")
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        tippe(compose.onNode(isToggleable()))
        assertEquals(2, q.antworten.size)
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        tippe(compose.onNode(isToggleable()))
        assertEquals("auch das Ausschalten ist noch offen", 3, q.antworten.size)
    }

    // ---- Mitspielen in der Liste --------------------------------------------------------

    private val mitspielen get() = compose.onNode(hasContentDescription("Mitspielen: ", substring = true))
    private val haken get() = impulse.count { it == HapticFeedbackType.Confirm }

    private fun zeigeSpiele(q: Spiele, vorher: String? = null): SpieleModell {
        val m = PlaetzeModell(PlatzAttrappe(), uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        if (vorher != null) m.melden(vorher, gesehen = false)
        val s = SpieleModell(q, uhr = { Beispiele.jetzt }, live = false).also { runBlocking { it.laden() } }
        val zustand = PlaetzeZustand().apply { oeffne(PlaetzeZiel.Spiele(offeneZuerst = true)) }
        zeige { PlaetzeInhalt(m, s, zustand) }
        return s
    }

    /** Der neue Termin schiebt die Zeile vielleicht aus dem Bild, deshalb sagt es immer die Leiste. Ein Impuls. */
    @Test
    fun mitspielenZeigtDenMarkerUndMeldetEsUnten() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        mitspielen.assertIsNotEnabled()
        q.dabei()
        q.antworten.antworte(PlatzErgebnis(true, "Du bist eingetragen."))
        warte(500)
        zaehle("Du bist dabei").assertCountEquals(1)
        assertEquals(1, haken)
        zaehle("Du bist eingetragen.").assertCountEquals(1)
        drehen()
        assertEquals("nach dem Drehen nicht noch einmal", 1, haken)
    }

    /** Kein Blatt davor: Die Leiste ist sofort zu sehen und zu hoeren, also auch gleich danach nicht noch einmal. */
    @Test
    fun gleichNachDemMitspielenGedreht() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        q.dabei()
        q.antworten.antworte(PlatzErgebnis(true, "Du bist eingetragen."))
        zaehle("Du bist eingetragen.").assertCountEquals(1)
        drehen()
        zaehle("Du bist eingetragen.").assertCountEquals(0)
    }

    /** Steht in der Leiste noch die Buchung, wartet die Zusage dahinter. Dann hat sie noch niemand gesehen. */
    @Test
    fun wartendeMeldungUeberstehtDasDrehen() {
        val q = Spiele()
        zeigeSpiele(q, vorher = "Platz gebucht.")
        warte(64)
        zaehle("Platz gebucht.").assertCountEquals(1)
        tippe(mitspielen)
        q.dabei()
        q.antworten.antworte(PlatzErgebnis(true, "Du bist eingetragen."))
        zaehle("Du bist eingetragen.").assertCountEquals(0)
        drehen()
        zaehle("Du bist eingetragen.").assertCountEquals(1)
        zaehle("Platz gebucht.").assertCountEquals(0)
    }

    /** Sagt die Liste inzwischen, dass man dabei ist, gilt der Grund nicht mehr, auch wenn ihn noch niemand lesen konnte. */
    @Test
    fun dabeiNimmtDenGrundSofortWeg() {
        val q = Spiele()
        val s = zeigeSpiele(q)
        tippe(mitspielen)
        q.antworten.antworte(ohneAntwort)
        q.dabei()
        compose.runOnUiThread { s.still() }
        compose.waitForIdle()
        warte(1_500)
        zaehle("Du bist dabei").assertCountEquals(1)
        zaehle("Du bist vielleicht schon eingetragen.").assertCountEquals(0)
    }

    @Test
    fun abgelehntesMitspielenStehtAnDerZeile() {
        val q = Spiele()
        val s = zeigeSpiele(q)
        val vorher = q.geladen
        tippe(mitspielen)
        q.antworten.antworte(PlatzErgebnis(false, PlaetzeLogik.SUCHE_PASST_NICHT_TEXT))
        warte(1_500)
        zaehle(PlaetzeLogik.SUCHE_PASST_NICHT_TEXT).assertCountEquals(1)
        mitspielen.assertIsEnabled()
        assertEquals("die Zeile zeigt, was jetzt gilt", vorher + 1, q.geladen)
        assertNull(s.meldung)
        assertEquals(0, haken)
    }

    /** Ohne Antwort zaehlt die Liste: Steht man darin, hat es geklappt. */
    @Test
    fun mitspielenOhneAntwortSiehtInDerListeNach() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        q.antworten.antworte(ohneAntwort)
        warte(1_500)
        zaehle("Keine Antwort erhalten. Du bist vielleicht schon eingetragen.").assertCountEquals(1)
        tippe(mitspielen)
        q.dabei()
        q.meine = listOf(Beispiele.termine[1].copy(belegungId = "o1"))
        q.antworten.antworte(ohneAntwort)
        warte(1_000)
        zaehle("Keine Antwort erhalten.").assertCountEquals(0)
        assertEquals(1, haken)
        zaehle("Hat doch geklappt.").assertCountEquals(1)
    }

    /** Eine der beiden Listen genuegt als Beleg, und die andere bleibt stehen. */
    @Test
    fun mitspielenOhneAntwortEineListeGenuegt() {
        val q = Spiele()
        val s = zeigeSpiele(q)
        tippe(mitspielen)
        q.dabei()
        q.meineKommenAn = false
        q.antworten.antworte(ohneAntwort)
        warte(1_000)
        zaehle("Du bist dabei").assertCountEquals(1)
        zaehle("Hat doch geklappt.").assertCountEquals(1)
        assertNotNull(s.inhalt?.meine?.wert)
    }

    /** Die Datenbank hat ja gesagt. Das steht gleich da, auch wenn die Liste noch laedt. */
    @Test
    fun mitspielenMeldetVorDemNachladen() {
        val q = Spiele()
        zeigeSpiele(q)
        q.wartet = CompletableDeferred()
        tippe(mitspielen)
        q.antworten.antworte(PlatzErgebnis(true, "Du bist eingetragen."))
        warte(500)
        zaehle("Du bist eingetragen.").assertCountEquals(1)
    }

    /** Laedt auch die Liste nicht, bleibt sie stehen, und mit ihr der Grund. */
    @Test
    fun mitspielenOhneNetzBehaeltDieListe() {
        val q = Spiele()
        zeigeSpiele(q)
        q.wartet = CompletableDeferred()
        tippe(mitspielen)
        q.antworten.antworte(ohneAntwort)
        // Diese Uhr stellt der Looper, nicht Compose.
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(NACHSEHEN))
        warte(1_500)
        zaehle("Du bist vielleicht schon eingetragen.").assertCountEquals(1)
        mitspielen.assertIsEnabled()
    }

    /** Jemand war schneller, die Zeile ist weg: Dann sagt es die Leiste. */
    @Test
    fun verschwindetDasSpielSagtEsDieLeiste() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        q.offen = emptyList()
        q.antworten.antworte(PlatzErgebnis(false, "Das Spiel ist schon voll."))
        warte(500)
        zaehle("Das Spiel ist schon voll.").assertCountEquals(1)
        assertEquals(0, haken)
    }

    /** Wer inzwischen in der Belegung ist, sieht die Zeile nicht. */
    @Test
    fun inDerBelegungSagtDieLeisteDasNein() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        tippe("Belegung")
        q.antworten.antworte(PlatzErgebnis(false, "Das Spiel ist schon voll."))
        warte(500)
        zaehle("Das Spiel ist schon voll.").assertCountEquals(1)
    }

    /** Das Aktualisieren begann vor dem Nein und weiss nichts davon, auch wenn das Nachsehen ohne Antwort blieb. */
    @Test
    fun aelteresAktualisierenNimmtDenGrundNichtWeg() {
        val q = Spiele()
        val s = zeigeSpiele(q)
        tippe(mitspielen)
        val langsam = CompletableDeferred<Unit>()
        q.wartet = langsam
        compose.runOnUiThread { s.vonHand() }
        q.antworten.antworte(PlatzErgebnis(false, "Das geht gerade nicht."))
        // Diese Uhr stellt der Looper, nicht Compose.
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(NACHSEHEN))
        warte(1_500)
        zaehle("Das geht gerade nicht.").assertCountEquals(1)
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        warte(500)
        zaehle("Das geht gerade nicht.").assertCountEquals(1)
    }

    /** Meldet es die Leiste, weil man inzwischen woanders ist, vibriert nicht spaeter noch die Zeile. */
    @Test
    fun inDerBelegungBleibtKeinImpulsLiegen() {
        val q = Spiele()
        zeigeSpiele(q)
        tippe(mitspielen)
        tippe("Belegung")
        q.dabei()
        q.antworten.antworte(PlatzErgebnis(true, "Du bist eingetragen."))
        warte(500)
        zaehle("Du bist eingetragen.").assertCountEquals(1)
        tippe("Meine & offene Spiele")
        warte(500)
        assertEquals(0, haken)
    }

    /** Traegt man sich anderswo ein, wechselt die Zeile beim Nachladen still. */
    @Test
    fun nachladenVibriertNicht() {
        val q = Spiele()
        val s = zeigeSpiele(q)
        q.dabei()
        compose.runOnUiThread { s.still() }
        compose.waitForIdle()
        warte(500)
        zaehle("Du bist dabei").assertCountEquals(1)
        assertEquals(0, haken)
    }

    /**
     * Zwei Blaetter teilten sich sonst einen Vorgang: Das zweite naehme dem ersten seine Antwort. Auch zur selben
     * Buchung beginnt es von vorn.
     */
    @Test
    fun waehrendEinBlattOffenIstOeffnetSichKeinZweites() {
        val q = Gehalten()
        val m = PlaetzeModell(q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        val karte = PlaetzeModell(q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        karte.oeffne(PlatzAttrappe.EIGENE)
        zeige { PlaetzeInhalt(m, zustand = PlaetzeZustand(), karteVonAussen = karte) }
        tippe("Buchung stornieren")
        tippe("Wirklich stornieren")
        compose.runOnUiThread { m.oeffne(PlatzAttrappe.EIGENE) }
        compose.waitForIdle()
        warte(500)
        knopf("Buchung stornieren").assertDoesNotExist()
        q.antworten.antworte(PlatzErgebnis(true, "Buchung storniert."))
        warte(1_500)
        assertNull(karte.fenster)
        knopf("Buchung stornieren").assertExists()
    }
}
