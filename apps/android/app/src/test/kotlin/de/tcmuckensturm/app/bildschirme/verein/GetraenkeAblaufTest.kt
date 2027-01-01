package de.tcmuckensturm.app.bildschirme.verein

import android.os.Looper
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
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelStore
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.bildschirme.NOCH_EINMAL
import de.tcmuckensturm.app.bildschirme.plaetze.NACHSEHEN
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.GetraenkeQuelle
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.start.ruhe
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Hell
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Getraenke
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Eintragen, "Rückgängig" und Zuruecknehmen vom Tipp bis zum Ergebnis, mit gestellter Uhr. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class GetraenkeAblaufTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    /** Haelt jedes Schreiben an, bis der Test antwortet. `liste` ist, was in der Datenbank steht. */
    private class Datenbank(vararg entnahmen: EigenesGetraenk) : GetraenkeQuelle {
        var liste = entnahmen.toList()
        val gebucht = mutableListOf<String>()
        val storniert = mutableListOf<String>()
        val antworten = mutableListOf<CompletableDeferred<Schreibergebnis<String>>>()
        var ladbar = true
        var karteLadbar = true
        var karteEinmalNicht = false
        var karte = KARTE

        /** Haelt das Laden an; was danach kommt, ist der Stand von davor. */
        var wartet: CompletableDeferred<Unit>? = null
        var karteWartet: CompletableDeferred<Unit>? = null

        fun zurueck(id: String) {
            liste = liste.map { if (it.id == id) it.copy(storniertAm = "2026-10-20T10:01:00Z") else it }
        }

        override suspend fun getraenkekarte(): List<Getraenk> {
            val jetzt = karte
            karteWartet?.await()
            if (!karteLadbar || karteEinmalNicht) {
                karteEinmalNicht = false
                throw Meldung("Die Karte lädt nicht.", ohneAntwort = true)
            }
            return jetzt
        }
        override suspend fun eigeneGetraenke(): List<EigenesGetraenk> {
            val jetzt = liste
            wartet?.await()
            if (!ladbar) throw Meldung("Keine Verbindung zum Server.")
            return jetzt
        }
        var namen = 0
        override suspend fun meinName(): MeinName? = null.also { namen++ }
        override suspend fun bucheGetraenk(getraenkId: String, menge: Int): Schreibergebnis<String> {
            gebucht += "$menge $getraenkId"
            return warte()
        }
        override suspend fun storniereGetraenk(entnahmeId: String): Schreibergebnis<Unit> {
            storniert += entnahmeId
            return when (val r = warte()) {
                is Schreibergebnis.Ok -> Schreibergebnis.Ok(Unit)
                is Schreibergebnis.Fehler -> r
            }
        }
        private suspend fun warte() = CompletableDeferred<Schreibergebnis<String>>().also { antworten += it }.await()
    }

    private enum class Ort { KARTE, ZULETZT, ANDERSWO }

    private val zustand = VereinZustand(object : Reiterspeicher {
        override fun lesen(): String? = null
        override fun schreiben(wert: String) = Unit
    })
    private val speicher = ViewModelStore()
    private lateinit var m: GetraenkeModell
    private var uhr: () -> Instant = Instant::now
    private var ort by mutableStateOf(Ort.KARTE)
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
                        when (ort) {
                            Ort.KARTE -> GetraenkeSeite(
                                m.stand, zustand.korb, takt(m), kopf = {}, aktionen(m) { ort = Ort.ZULETZT }, m.vorgaenge,
                            )
                            Ort.ZULETZT -> ZuletztAnsicht(m) { ort = Ort.KARTE }
                            Ort.ANDERSWO -> Unit
                        }
                    }
                }
            }
        }
    }

    private fun zeige(q: Datenbank, korb: Map<String, Int> = emptyMap(), start: Ort = Ort.KARTE) {
        ort = start
        compose.runOnUiThread { m = GetraenkeModell(q, zustand) { uhr() }.also { speicher.put("modell", it) } }
        zustand.korb = korb
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt()
        compose.waitForIdle()
        warte(1_000)
    }

    private fun zu(neu: Ort) {
        ort = neu
        compose.waitForIdle()
        warte(64)
    }

    private fun knopf(name: String): SemanticsNodeInteraction =
        compose.onNode((hasText(name) or hasContentDescription(name, substring = true)) and hasClickAction())

    private fun tippe(name: String) {
        knopf(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    /** Fuer die Fristen im Modell; die Compose-Uhr steht dabei. */
    private fun vergehen(millis: Long) {
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(millis))
        compose.ruhe()
        warte(500)
    }

    private fun Datenbank.antworte(r: Schreibergebnis<String>) {
        compose.runOnUiThread { assertTrue("wartet niemand auf diese Antwort", antworten.last().complete(r)) }
        compose.ruhe()
        warte(64)
    }

    private fun Datenbank.gibFrei() = compose.runOnUiThread { wartet?.complete(Unit); wartet = null }.also {
        compose.waitForIdle()
        warte(64)
    }

    private fun ziehen() {
        compose.runOnUiThread { m.laden(Ladeart.NACHLADEN) }
        compose.waitForIdle()
        warte(64)
    }

    private fun zaehle(text: String) = compose.onAllNodes(hasText(text, substring = true))
    private fun steht(text: String, mal: Int = 1) = zaehle(text).assertCountEquals(mal)

    /** Auch Durchsichtiges gilt in Compose als angezeigt. */
    private fun zuLesen(text: String) = compose.onNode(hasText(text, substring = true)).captureToImage().toPixelMap().let { bild ->
        assertTrue("„$text“ ist nicht zu sehen", (0 until bild.width).any { x -> (0 until bild.height).any { bild[x, it] == Hell.redInk } })
    }

    private fun summe(cent: Int) =
        compose.onAllNodes(hasContentDescription("Summe diesen Monat: ${Geld.formatCents(cent)}", substring = true)).assertCountEquals(1)
    private fun deinMonat(mal: Int) = compose.onAllNodes(hasContentDescription("Summe diesen Monat", substring = true)).assertCountEquals(mal)
    private val laedt = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Lädt")
    private val vorgelesen = SemanticsMatcher.keyIsDefined(SemanticsProperties.LiveRegion) and hasAnyDescendant(hasText("Rückgängig"))
    private val grund get() = m.vorgaenge.alle.firstNotNullOfOrNull { it.grund }?.text

    private val ohneAntwort = Schreibergebnis.Fehler("Keine Verbindung zum Server.", ohneAntwort = true)
    private fun nein(text: String) = Schreibergebnis.Fehler(text)
    private fun Datenbank.bucheEin(id: String, name: String = "Wasser", menge: Int = 1) {
        liste = liste + entnahme(id, name, menge)
        antworte(Schreibergebnis.Ok(id))
    }

    // ---- Eintragen ------------------------------------------------------------------

    @Test
    fun allesEingetragen() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        tippe(EINTRAGEN)
        tippe(EINTRAGEN)
        assertEquals("ein zweiter Tipp sendet nichts", listOf("2 wasser"), q.gebucht)
        knopf("Bier: eins mehr").assertIsNotEnabled()
        q.bucheEin("w", menge = 2)
        assertEquals(listOf("2 wasser", "1 saft"), q.gebucht)
        q.bucheEin("s", "Saft")
        // Sofort, ohne Haken davor.
        steht("Eingetragen: 2× Wasser, 1× Saft.")
        knopf("Rückgängig").assertIsEnabled()
        assertEquals(emptyMap<String, Int>(), zustand.korb)
        assertEquals("einmal zu spüren", 1 to 0, ja to nein)
        compose.onAllNodes(vorgelesen).assertCountEquals(1)
        assertEquals("der Name laedt nicht mit jeder Aktion", 1, q.namen)
        drehen()
        steht("Eingetragen: 2× Wasser, 1× Saft.")
        assertEquals("nach dem Drehen nicht noch einmal", 1, ja)
        compose.onAllNodes(vorgelesen).assertCountEquals(0)
        assertEquals(2, q.gebucht.size)
        assertEquals("nach der schnellen Antwort läuft kein Balken mehr an", 0f, m.vorgaenge.eintragen.anteil, 0f)
    }

    /** Der Knopf laedt, behaelt aber seine Aufschrift. Drehen sendet nichts noch einmal. */
    @Test
    fun ladenAnDerLeiste() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        warte(600)
        compose.onAllNodes(laedt).assertCountEquals(1)
        compose.onAllNodes(hasText("Jetzt eintragen"), useUnmergedTree = true).assertCountEquals(1)
        drehen()
        knopf(EINTRAGEN).assertIsNotEnabled()
        q.bucheEin("w")
        assertEquals(listOf("1 wasser"), q.gebucht)
        // Danach nimmt dieselbe Leiste wieder etwas an.
        tippe("Saft: eins mehr")
        tippe(EINTRAGEN)
        assertEquals(listOf("1 wasser", "1 saft"), q.gebucht)
    }

    @Test
    fun abgelehntStehtUeberDerLeiste() {
        val q = Datenbank()
        zeige(q, mapOf("saft" to 1))
        tippe(EINTRAGEN)
        q.antworte(nein("Artikel nicht verfügbar."))
        warte(1_000)
        val text = "Nicht eingetragen: 1× Saft (Artikel nicht verfügbar)."
        steht(text)
        assertEquals(0 to 1, ja to nein)
        assertEquals(mapOf("saft" to 1), zustand.korb)
        knopf(EINTRAGEN).assertIsEnabled()
        val leiste = knopf(EINTRAGEN).rand()
        assertTrue("der Grund steht über der Leiste", zaehle(text)[0].rand().bottom <= leiste.top)
        drehen()
        steht(text)
        assertEquals(1, nein)
        tippe("Saft: eins weniger")
        warte(500)
        steht(text, 0)
        steht("Nicht eingetragen", 0)
        // Auch wer selbst neu laedt, hat es gelesen.
        tippe("Saft: eins mehr")
        tippe(EINTRAGEN)
        q.antworte(nein("Artikel nicht verfügbar."))
        warte(1_000)
        steht(text)
        ziehen()
        warte(500)
        steht(text, 0)
    }

    /** Was eingetragen ist, geht aus dem Korb; der zweite Versuch bucht es nicht noch einmal. */
    @Test
    fun teilfehlerKommtSofort() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        tippe(EINTRAGEN)
        q.bucheEin("w", menge = 2)
        q.antworte(nein("Artikel nicht verfügbar."))
        // Ohne den roten Kreis, der erst 220 ms braucht.
        steht("Nicht eingetragen: 1× Saft (Artikel nicht verfügbar). Eingetragen: 2× Wasser.")
        steht("Rückgängig", 0)
        warte(1_000)
        knopf("1 Getränk · 1 Sorte").assertIsEnabled()
        tippe(EINTRAGEN)
        q.bucheEin("s", "Saft")
        assertEquals(listOf("2 wasser", "1 saft", "1 saft"), q.gebucht)
        steht("Eingetragen: 1× Saft.")
        warte(1_000)
        steht("Nicht eingetragen", 0)
    }

    /** Noch einmal gebucht, kostete es vielleicht doppelt: Der Grund bleibt, bis jemand die Entnahmen gesehen hat. */
    @Test
    fun ohneAntwortFuehrtZuDenEntnahmen() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        tippe(EINTRAGEN)
        q.wartet = CompletableDeferred()
        q.antworte(ohneAntwort)
        val offen = "Keine Antwort erhalten. 2× Wasser ist vielleicht schon eingetragen."
        steht(offen)
        steht("Nicht eingetragen: 1× Saft (Nicht gesendet).")
        warte(1_000)
        assertEquals("nach der fehlenden Antwort geht nichts mehr hinaus", listOf("2 wasser"), q.gebucht)
        assertEquals(mapOf("saft" to 1), zustand.korb)
        steht(ERNEUT_VERSUCHEN, 0)
        steht(NOCH_EINMAL, 0)
        tippe("Wasser: eins mehr")
        tippe("Entnahmen ansehen")
        assertEquals(Ort.ZULETZT, ort)
        zu(Ort.KARTE)
        steht(offen)
        // Auf der Karte neu geladen: Die Entnahmen hat damit noch niemand gesehen.
        q.gibFrei()
        ziehen()
        warte(500)
        steht(offen)
        tippe("Entnahmen ansehen")
        zu(Ort.KARTE)
        warte(500)
        steht(offen, 0)
        steht("Entnahmen ansehen", 0)
        assertEquals(1, nein)
    }

    /** Auch wenn der Korb jetzt leer ist und ohne Netz "Dein Monat" fehlt. */
    @Test
    fun ohneAntwortMitLeeremKorb() {
        val q = Datenbank(entnahme("alt"))
        zeige(q, mapOf("wasser" to 1))
        q.ladbar = false
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        deinMonat(0)
        steht("1× Wasser ist vielleicht schon eingetragen")
        compose.onAllNodes(hasContentDescription(EINTRAGEN, substring = true)).assertCountEquals(0)
        tippe("Entnahmen ansehen")
        steht("Bisher", 0)
        q.ladbar = true
        q.liste = q.liste + entnahme("w")
        tippe(NOCH_EINMAL)
        steht("Bisher")
        steht(Geld.formatCents(300))
        assertNull(grund)
        assertEquals(1, q.gebucht.size)
    }

    /** Mit dem naechsten Eintragen ist nicht beantwortet, ob das erste ankam. */
    @Test
    fun naechstesEintragenVergisstDasOffeneNicht() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        tippe(EINTRAGEN)
        q.bucheEin("s", "Saft")
        warte(1_000)
        steht("Keine Antwort erhalten. 2× Wasser ist vielleicht schon eingetragen.")
        steht("Eingetragen: 1× Saft.")
        steht("Rückgängig", 0)
        tippe("Bier: eins mehr")
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        steht("2× Wasser, 1× Bier sind vielleicht schon eingetragen.")
        // Zum Nachsehen reichen die Entnahmen.
        q.karteLadbar = false
        tippe("Entnahmen ansehen")
        zu(Ort.KARTE)
        q.karteLadbar = true
        tippe("Saft: eins mehr")
        tippe(EINTRAGEN)
        q.bucheEin("s2", "Saft")
        warte(1_000)
        steht("Keine Antwort", 0)
        steht("Rückgängig")
    }

    /** Kam das Ergebnis, waehrend "Zuletzt" offen war, hat es dort niemand gelesen. */
    @Test
    fun ungelesenGehtKeinGrundVerloren() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.antworte(ohneAntwort)
        ziehen()
        zu(Ort.KARTE)
        warte(1_000)
        zuLesen("1× Wasser ist vielleicht schon eingetragen")
        assertEquals(1, nein)
        // Auch eine andere Aktion dort nimmt ihn nicht mit.
        q.liste = listOf(entnahme("s", "Saft"))
        tippe("Entnahmen ansehen")
        zu(Ort.KARTE)
        tippe("Bier: eins mehr")
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.antworte(nein("Das geht nicht."))
        tippe("Saft zurücknehmen")
        q.zurueck("s")
        q.antworte(Schreibergebnis.Ok(""))
        zu(Ort.KARTE)
        warte(1_000)
        zuLesen("Nicht eingetragen: 1× Bier (Das geht nicht).")
        assertEquals(2, nein)
    }

    /** Was schon unterwegs war, als die Antwort ausblieb, weiss davon nichts. */
    @Test
    fun aelteresNachsehenBeantwortetNichts() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        val alt = CompletableDeferred<Unit>().also { q.wartet = it }
        zu(Ort.ZULETZT)
        ziehen()
        zu(Ort.KARTE)
        q.wartet = CompletableDeferred()
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        zu(Ort.ZULETZT)
        compose.runOnUiThread { alt.complete(Unit) }
        warte(64)
        zu(Ort.KARTE)
        warte(1_000)
        steht("1× Wasser ist vielleicht schon eingetragen")
        assertEquals(1, nein)
    }

    /** Kommt die Liste erst, wenn man schon woanders ist, hat niemand nachgesehen. */
    @Test
    fun vorDemLadenWeggegangenBleibtDerHinweis() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.wartet = CompletableDeferred()
        q.antworte(ohneAntwort)
        warte(1_000)
        tippe("Entnahmen ansehen")
        zu(Ort.ANDERSWO)
        q.gibFrei()
        zu(Ort.KARTE)
        warte(1_000)
        steht("1× Wasser ist vielleicht schon eingetragen")
    }

    /** Neu geladen war schon, bevor man zu den Entnahmen ging. Mehr gibt es dort nicht zu sehen, auch wenn danach nichts mehr laedt. */
    @Test
    fun schonGeladeneEntnahmenBeantwortenDenHinweis() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        steht("1× Wasser ist vielleicht schon eingetragen")
        q.ladbar = false
        tippe("Entnahmen ansehen")
        zu(Ort.KARTE)
        warte(1_000)
        steht("vielleicht schon eingetragen", 0)
    }

    /** Die Entnahmen waren schon da, nur die Karte haengt noch: Auch das weiss nichts von dem, was danach geschah. */
    @Test
    fun haengendeKarteBeantwortetNichts() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        val karte = CompletableDeferred<Unit>().also { q.karteWartet = it }
        ziehen()
        q.karteWartet = null
        q.ladbar = false
        tippe("Wasser zurücknehmen")
        q.antworte(ohneAntwort)
        warte(1_000)
        steht(VereinLogik.ZURUECKNEHMEN_OFFEN)
        compose.runOnUiThread { karte.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        steht(VereinLogik.ZURUECKNEHMEN_OFFEN)
    }

    /** Den Betrag legt die Datenbank fest: Bis zum Laden zaehlt der Preis der Karte, scheitert es, gibt es keine Summe. */
    @Test
    fun gebuchtStimmtDieSummeSofort() {
        val q = Datenbank(entnahme("alt"))
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        // Ein Laden von davor bringt das Wasser schon mit. Es zaehlt trotzdem nur einmal.
        val vorher = CompletableDeferred<Unit>().also { q.wartet = it }
        q.liste += entnahme("w", menge = 2)
        ziehen()
        q.wartet = CompletableDeferred()
        tippe(EINTRAGEN)
        q.antworte(Schreibergebnis.Ok("w"))
        compose.runOnUiThread { vorher.complete(Unit) }
        q.bucheEin("s", "Saft")
        summe(500)
        q.ladbar = false
        q.gibFrei()
        warte(500)
        deinMonat(0)
        assertEquals("Keine Verbindung zum Server.", m.stand.fehler)
    }

    // ---- Nach einer Pause -------------------------------------------------------------

    private fun Datenbank.preis(id: String, cent: Int) {
        karte = karte.map { if (it.id == id) it.copy(preisCent = cent) else it }
    }

    private fun amKnopf(cent: Int) = compose.onNode(hasContentDescription(EINTRAGEN, substring = true) and hasContentDescription(Geld.formatCents(cent), substring = true)).assertExists()

    /** Gebucht wird zum Preis der Datenbank. Steht am Knopf noch der alte, geht erst einmal nichts hinaus. */
    @Test
    fun geaenderterPreisWirdNichtUngesehenGebucht() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        zu(Ort.ANDERSWO)
        q.preis("wasser", 250)
        val karte = CompletableDeferred<Unit>().also { q.karteWartet = it }
        stillLaden()
        zu(Ort.KARTE)
        amKnopf(150)
        tippe(EINTRAGEN)
        ziehen()
        compose.runOnUiThread { karte.complete(Unit) }
        compose.waitForIdle()
        warte(64)
        assertEquals("am Knopf standen 1,50 €", emptyList<String>(), q.gebucht)
        assertTrue("die Anzeige beim Ziehen geht wieder", !m.stand.aktualisiert)
        amKnopf(250)
        steht("Nicht eingetragen: 1× Wasser. Die Getränkekarte hat sich geändert: jetzt ${Geld.formatCents(250)} statt ${Geld.formatCents(150)}.")
        tippe(EINTRAGEN)
        assertEquals("der zweite Tipp eines Doppeltipps galt noch dem alten Preis", emptyList<String>(), q.gebucht)
        warte(1_000)
        assertEquals(mapOf("wasser" to 1), zustand.korb)
        tippe(EINTRAGEN)
        assertEquals(listOf("1 wasser"), q.gebucht)
        q.bucheEin("w")
        steht("Eingetragen: 1× Wasser.")
        steht("hat sich geändert", 0)
    }

    /** Die neue Karte ist schon geladen, am Knopf steht noch der alte Betrag: Es zaehlt, was zu lesen war. */
    @Test
    fun derBetragAmKnopfZaehlt() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        val zuLesen = Getraenke.basketSummary(zustand.karte, zustand.korb)
        q.preis("wasser", 250)
        stillLaden()
        compose.runOnUiThread { m.eintragen(zuLesen) }
        compose.waitForIdle()
        warte(64)
        assertEquals(emptyList<String>(), q.gebucht)
        steht("jetzt ${Geld.formatCents(250)} statt ${Geld.formatCents(150)}")
    }

    /** Schon das Nachladen nach dem Fehler bringt den neuen Preis, waehrend der rote Kreis den Betrag verdeckt. */
    @Test
    fun nachDemKartenfehlerZaehltErstWasZuLesenWar() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        q.preis("wasser", 250)
        q.karteEinmalNicht = true
        tippe(EINTRAGEN)
        tippe(EINTRAGEN)
        assertEquals("die 2,50 € hat noch niemand gesehen", emptyList<String>(), q.gebucht)
        warte(1_000)
        compose.onNode(hasContentDescription(Geld.formatCents(250), substring = true) and hasClickAction()).assertExists()
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(listOf("1 wasser"), q.gebucht)
    }

    /** Beide liegen im Korb, die Karte tauscht sie aus. Stueckzahl und Betrag bleiben gleich, das Getraenk nicht. */
    @Test
    fun eineAndereSorteWirdNichtUngesehenGebucht() {
        val q = Datenbank()
        q.preis("saft", 150)
        val beide = q.karte
        q.karte = beide.filter { it.id != "wasser" }
        zeige(q, mapOf("wasser" to 1, "saft" to 1))
        q.karte = beide.filter { it.id != "saft" }
        tippe(EINTRAGEN)
        warte(1_000)
        assertEquals("am Knopf stand der Saft", emptyList<String>(), q.gebucht)
        steht("Nicht eingetragen: 1× Saft. Die Getränkekarte hat sich geändert.")
    }

    /** Was vor dem Tipp unterwegs war, ersetzt die eben gepruefte Karte nicht mehr. */
    @Test
    fun eineAeltereKarteKommtZuSpaet() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        val alt = CompletableDeferred<Unit>().also { q.karteWartet = it }
        stillLaden()
        q.karteWartet = null
        q.preis("saft", 270)
        tippe(EINTRAGEN)
        assertEquals(listOf("1 wasser"), q.gebucht)
        compose.runOnUiThread { alt.complete(Unit) }
        compose.waitForIdle()
        for (karte in listOf(zustand.karte, m.stand.inhalt!!.karte)) assertEquals(270, karte.first { it.id == "saft" }.preisCent)
    }

    /** Ohne neue Karte weiss die App den Preis nicht. Der Korb bleibt, und derselbe Knopf versucht es noch einmal. */
    @Test
    fun ohneKarteWirdNichtsGebucht() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 2, "saft" to 1))
        q.karteLadbar = false
        tippe(EINTRAGEN)
        warte(1_000)
        assertEquals(emptyList<String>(), q.gebucht)
        steht("Nicht eingetragen: 2× Wasser, 1× Saft. Die Karte lädt nicht.")
        assertEquals(mapOf("wasser" to 2, "saft" to 1), zustand.korb)
        q.karteLadbar = true
        // Nichts ging hinaus, also darf der Knopf dazu einladen.
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(listOf("2 wasser"), q.gebucht)
        // Was dabei offen bleibt, steht auch beim naechsten Mal mit da.
        q.antworte(ohneAntwort)
        warte(1_000)
        q.karteLadbar = false
        tippe(EINTRAGEN)
        warte(1_000)
        steht("2× Wasser ist vielleicht schon eingetragen.")
        steht("Nicht eingetragen: 1× Saft. Die Karte lädt nicht.")
        assertEquals(listOf("2 wasser"), q.gebucht)
        q.karteLadbar = true
        tippe(EINTRAGEN)
        assertEquals(listOf("2 wasser", "1 saft"), q.gebucht)
    }

    @Test
    fun neuePreiseGeltenAuchOhneDieEntnahmen() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        q.preis("wasser", 250)
        q.ladbar = false
        stillLaden()
        amKnopf(250)
        steht("Keine Verbindung zum Server.")
    }

    /** 23:58 Uhr am 31. Dezember in Berlin. */
    private val silvester = Instant.parse("2026-12-31T22:58:00Z")

    @Test
    fun nachDemMonatswechselStehtNieDieAlteSummeDa() {
        uhr = { silvester }
        val q = Datenbank(entnahme("alt", "Saft", 2))
        zeige(q)
        summe(150)
        // In Berlin ist Januar, in UTC noch Dezember.
        uhr = { silvester.plusSeconds(24 * 60) }
        val laden = CompletableDeferred<Unit>().also { q.wartet = it }
        q.liste = emptyList()
        zu(Ort.ANDERSWO)
        ort = Ort.KARTE
        compose.waitForIdle()
        deinMonat(0)
        q.ladbar = false
        compose.runOnUiThread { laden.complete(Unit) }
        warte(500)
        deinMonat(0)
        steht("Keine Verbindung zum Server.")
        zu(Ort.ZULETZT)
        steht("Januar")
        steht("Bisher", 0)
        steht("Saft", 0)
        q.wartet = null
        q.ladbar = true
        tippe(NOCH_EINMAL)
        steht("Bisher")
        steht(Geld.formatCents(0))
    }

    /** Auch wer eine der beiden Seiten ueber Mitternacht offen laesst. */
    @Test
    fun umMitternachtLaedtDerNeueMonat() {
        for (seite in listOf(Ort.KARTE, Ort.ZULETZT)) {
            uhr = { silvester }
            val q = Datenbank(entnahme("alt", "Saft"))
            compose.mainClock.autoAdvance = true
            zeige(q, start = seite)
            if (seite == Ort.KARTE) summe(150) else steht("Dezember")
            uhr = { silvester.plusSeconds(150) }
            q.liste = emptyList()
            warte(31_000)
            if (seite == Ort.KARTE) summe(0) else steht("Januar")
            assertEquals(emptyList<EigenesGetraenk>(), m.stand.inhalt!!.buchungen)
        }
    }

    /** Der Takt steht noch auf Dezember, geladen wird schon der Januar: Eine zweite Anfrage verwuerfe die Karte der ersten. */
    @Test
    fun kurzNachMitternachtReichtEineAnfrage() {
        uhr = { silvester }
        val q = Datenbank(entnahme("alt", "Saft"))
        zeige(q)
        uhr = { silvester.plusSeconds(150) }
        q.liste = emptyList()
        val karte = CompletableDeferred<Unit>().also { q.karteWartet = it }
        val vorher = q.namen
        stillLaden()
        warte(31_000)
        assertEquals(vorher + 1, q.namen)
        compose.runOnUiThread { karte.complete(Unit) }
        warte(64)
        summe(0)
    }

    /** Nach einer Buchung ohne Antwort fehlt die Liste schon im Dezember. */
    @Test
    fun derNeueMonatLaedtAuchOhneAlteListe() {
        uhr = { silvester }
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.ladbar = false
        q.antworte(ohneAntwort)
        warte(1_000)
        deinMonat(0)
        q.ladbar = true
        uhr = { silvester.plusSeconds(150) }
        warte(31_000)
        summe(0)
        steht("Keine Verbindung zum Server.", 0)
    }

    /** Nach einer Aktion laedt es still nach. Scheitert das im neuen Monat, fehlt die Liste, und das steht dann auch da. */
    @Test
    fun imNeuenMonatFaelltAuchDasStilleNachladenAuf() {
        uhr = { silvester }
        val q = Datenbank(entnahme("alt", "Saft"))
        zeige(q, mapOf("wasser" to 1))
        uhr = { silvester.plusSeconds(150) }
        q.preis("wasser", 250)
        q.ladbar = false
        tippe(EINTRAGEN)
        warte(31_000)
        deinMonat(0)
        steht("Keine Verbindung zum Server.")
    }

    /** Die Liste nach dem Eintragen ist geladen, gehoert aber zum alten Monat. "Zuletzt" zeigt sie nicht, also hat niemand nachgesehen. */
    @Test
    fun dieAlteListeBeantwortetImNeuenMonatNichts() {
        uhr = { silvester }
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        uhr = { silvester.plusSeconds(24 * 60) }
        q.ladbar = false
        tippe("Entnahmen ansehen")
        steht("Bisher", 0)
        zu(Ort.KARTE)
        warte(500)
        steht("1× Wasser ist vielleicht schon eingetragen")
    }

    /** Die neue Liste kennt die Entnahme aus dem alten Monat nicht mehr, ihre Frist ist trotzdem vorbei. */
    @Test
    fun rueckgaengigKenntSeineFristAuchImNeuenMonat() {
        uhr = { silvester }
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ANDERSWO)
        q.liste = listOf(entnahme("w").copy(stornierbarBis = "2026-12-31T23:13:00Z"))
        q.antworte(Schreibergebnis.Ok("w"))
        uhr = { silvester.plusSeconds(24 * 60) }
        q.liste = emptyList()
        stillLaden()
        zu(Ort.KARTE)
        warte(500)
        steht("Rückgängig", 0)
    }

    /** Die acht Sekunden stehen still, solange das Handy schlaeft. Die Frist der Datenbank nicht. */
    @Test
    fun rueckgaengigGehtMitDerFristAuchWennEsSchonDastand() {
        uhr = { silvester }
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.liste = listOf(entnahme("w").copy(stornierbarBis = "2026-12-31T23:13:00Z"))
        q.antworte(Schreibergebnis.Ok("w"))
        warte(500)
        steht("Rückgängig")
        uhr = { silvester.plusSeconds(24 * 60) }
        q.liste = listOf(entnahme("w").copy(stornierbarBis = null))
        stillLaden()
        warte(500)
        steht("Rückgängig", 0)
    }

    /** Das Wasser ist einzeln zurueckgenommen. Fuer den Saft zaehlt nur noch seine eigene Frist. */
    @Test
    fun rueckgaengigFuerDenRestHatDessenFrist() {
        uhr = { silvester }
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1, "saft" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.antworte(Schreibergebnis.Ok("w"))
        q.liste = listOf(
            entnahme("w").copy(stornierbarBis = "2026-12-31T22:59:00Z"),
            entnahme("s", "Saft").copy(stornierbarBis = "2026-12-31T22:59:30Z"),
        )
        q.antworte(Schreibergebnis.Ok("s"))
        warte(500)
        tippe("Wasser zurücknehmen")
        q.ladbar = false
        q.antworte(Schreibergebnis.Ok(""))
        uhr = { silvester.plusSeconds(80) }
        zu(Ort.KARTE)
        warte(500)
        steht("Eingetragen: 1× Saft.")
        // Die Leiste steht noch, die Frist ist schon um.
        uhr = { silvester.plusSeconds(95) }
        tippe("Rückgängig")
        warte(500)
        assertEquals(listOf("w"), q.storniert)
        steht("Rückgängig", 0)
    }

    /** Erst ohne Antwort, dann bestaetigt: Danach ist nichts mehr nachzusehen, und die Zeile aus dem alten Monat ist vergessen. */
    @Test
    fun bestaetigteRuecknahmeLoestNichtsMehrAus() {
        uhr = { silvester }
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        q.ladbar = false
        for (antwort in listOf(ohneAntwort, Schreibergebnis.Ok(""))) {
            tippe("Wasser zurücknehmen")
            q.antworte(antwort)
            warte(1_000)
        }
        uhr = { silvester.plusSeconds(24 * 60) }
        q.ladbar = true
        q.liste = emptyList()
        stillLaden()
        zu(Ort.KARTE)
        assertEquals(emptySet<String>(), m.vorgaenge.zeilen.keys)
        val geladen = q.namen
        tippe("Summe diesen Monat")
        assertEquals("„Zuletzt“ lädt nicht noch einmal", geladen, q.namen)
    }

    // ---- Rueckgaengig ---------------------------------------------------------------

    private fun zeigeRueckgaengig(q: Datenbank) {
        zeige(q, mapOf("wasser" to 2, "saft" to 1, "bier" to 1))
        tippe(EINTRAGEN)
        q.bucheEin("w", menge = 2)
        q.bucheEin("s", "Saft")
        q.bucheEin("b", "Bier")
        impulse.clear()
        tippe("Rückgängig")
    }

    @Test
    fun rueckgaengigGelingt() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        for (id in listOf("w", "s", "b")) {
            assertEquals(id, q.storniert.last())
            q.zurueck(id)
            q.antworte(Schreibergebnis.Ok(""))
        }
        steht("Zurückgenommen.")
        summe(0)
        assertEquals(1 to 0, ja to nein)
        drehen()
        assertEquals(1, ja)
        assertEquals(3, q.storniert.size)
    }

    @Test
    fun rueckgaengigBleibtMittendrinStehen() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        q.zurueck("w")
        q.antworte(Schreibergebnis.Ok(""))
        q.antworte(nein("Das geht nicht."))
        steht("Nicht zurückgenommen: 1× Saft (Das geht nicht), 1× Bier. Zurückgenommen: 2× Wasser.")
        assertEquals("danach geht nichts mehr hinaus", listOf("w", "s"), q.storniert)
        steht("Eingetragen:", 0)
        warte(1_000)
        assertEquals(0 to 1, ja to nein)
        tippe("Entnahmen ansehen")
        assertEquals(Ort.ZULETZT, ort)
        assertNull(grund)
    }

    /** Etwa einzeln zurueckgenommen, ohne dass die Antwort ankam. */
    @Test
    fun wasInzwischenZurueckgenommenIstStehtNichtAlsOffenDa() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        q.zurueck("b")
        q.antworte(nein("Das geht nicht."))
        steht("Nicht zurückgenommen: 2× Wasser (Das geht nicht), 1× Saft. Zurückgenommen: 1× Bier.")
    }

    @Test
    fun einzelnOffenesBleibtAuchImBerichtOffen() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1, "bier" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.bucheEin("w")
        q.bucheEin("b", "Bier")
        q.ladbar = false
        tippe("Bier zurücknehmen")
        q.antworte(ohneAntwort)
        zu(Ort.KARTE)
        warte(500)
        tippe("Rückgängig")
        q.antworte(nein("Das geht nicht."))
        steht("1× Bier ist vielleicht schon zurückgenommen. Prüfe zuerst deine Entnahmen im laufenden Monat. Nicht zurückgenommen: 1× Wasser (Das geht nicht).")
    }

    @Test
    fun rueckgaengigOhneAntwort() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        // Die erste kam trotzdem an: Das sagt die neu geladene Entnahme, und es geht weiter.
        q.zurueck("w")
        q.antworte(ohneAntwort)
        assertEquals(listOf("w", "s"), q.storniert)
        q.ladbar = false
        q.antworte(ohneAntwort)
        steht(
            "Keine Antwort erhalten. 1× Saft ist vielleicht schon zurückgenommen. Prüfe zuerst deine Entnahmen im laufenden Monat. " +
                "Nicht zurückgenommen: 1× Bier. Zurückgenommen: 2× Wasser.",
        )
        assertEquals(listOf("w", "s"), q.storniert)
        // Das bleibt stehen, bis jemand nachsieht. Ohne neue Liste steht dort noch die von davor.
        warte(1_000)
        tippe("Entnahmen ansehen")
        steht("Bisher")
        zu(Ort.KARTE)
        warte(500)
        // So lange gibt es daneben kein zweites "Rückgängig".
        tippe("Wasser: eins mehr")
        tippe(EINTRAGEN)
        q.bucheEin("w2")
        warte(500)
        steht("1× Saft ist vielleicht schon zurückgenommen.")
        steht("Eingetragen: 1× Wasser.")
        steht("Rückgängig", 0)
    }

    private fun stillLaden() {
        compose.runOnUiThread { m.laden(Ladeart.STILL) }
        compose.waitForIdle()
        warte(500)
    }

    /** Was danach doch zurueckgenommen ist, einzeln oder laut einer spaeteren Liste, steht nicht weiter als Fehlschlag da. */
    @Test
    fun derBerichtFolgtDenSpaeterenRuecknahmen() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        zu(Ort.ZULETZT)
        q.antworte(ohneAntwort)
        assertEquals("Nicht zurückgenommen: 2× Wasser (Keine Antwort erhalten), 1× Saft, 1× Bier.", grund)
        tippe("Wasser zurücknehmen")
        q.zurueck("w")
        q.antworte(Schreibergebnis.Ok(""))
        zu(Ort.KARTE)
        warte(500)
        // Der Grund galt dem Wasser, nicht dem Saft.
        zuLesen("Nicht zurückgenommen: 1× Saft, 1× Bier. Zurückgenommen: 2× Wasser.")
        q.zurueck("s")
        stillLaden()
        steht("Nicht zurückgenommen: 1× Bier. Zurückgenommen: 2× Wasser, 1× Saft.")
        assertEquals("es ist kein neuer Fehler", 1, nein)
        q.zurueck("b")
        stillLaden()
        steht("Nicht zurückgenommen", 0)
        steht("Entnahmen ansehen", 0)
        summe(0)
    }

    /** Aus offen wird nein und umgekehrt, je nachdem, was ein Versuch oder die Liste danach sagt. */
    @Test
    fun derBerichtFolgtAuchDemWasOffenIst() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        zu(Ort.ZULETZT)
        q.antworte(nein("Das geht nicht."))
        q.ladbar = false
        tippe("Bier zurücknehmen")
        q.antworte(ohneAntwort)
        zu(Ort.KARTE)
        warte(500)
        steht("1× Bier ist vielleicht schon zurückgenommen.")
        steht("Nicht zurückgenommen: 2× Wasser (Das geht nicht), 1× Saft.")
        q.ladbar = true
        stillLaden()
        steht("vielleicht", 0)
        steht("Nicht zurückgenommen: 2× Wasser (Das geht nicht), 1× Saft, 1× Bier.")
        // Offen ist nichts mehr. Das gelesene Nein geht mit der naechsten Aktion, und es gibt wieder "Rückgängig".
        tippe("Bier: eins mehr")
        tippe(EINTRAGEN)
        q.bucheEin("b2", "Bier")
        warte(500)
        steht("Nicht zurückgenommen", 0)
        steht("Rückgängig")
    }

    /** Nach Mitternacht am Monatsletzten fehlt sie in der neuen Liste. Das heisst nicht, dass sie noch dasteht. */
    @Test
    fun imNeuenMonatBleibtOffenWasFehlt() {
        val q = Datenbank()
        zeigeRueckgaengig(q)
        q.liste = emptyList()
        q.antworte(ohneAntwort)
        steht("2× Wasser ist vielleicht schon zurückgenommen.")
    }

    /** Die acht Sekunden laufen erst, wenn man es sieht. */
    @Test
    fun rueckgaengigWartetBisManEsSieht() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.bucheEin("w")
        vergehen(20_000)
        zu(Ort.KARTE)
        warte(500)
        steht("Eingetragen: 1× Wasser.")
        assertEquals(1 to 0, ja to nein)
        vergehen(7_000)
        steht("Eingetragen: 1× Wasser.")
        drehen()
        vergehen(1_000)
        steht("Rückgängig", 0)
    }

    /** Kommt jemand erst nach dem Stornofenster zurueck, wiese die Datenbank es ab. */
    @Test
    fun nachDemStornofensterGibtEsKeinRueckgaengig() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ANDERSWO)
        q.bucheEin("w")
        for (bis in listOf(null, "2026-01-01T00:00:00Z")) {
            q.liste = q.liste.map { it.copy(stornierbarBis = bis) }
            stillLaden()
            zu(Ort.KARTE)
            warte(500)
            steht("Rückgängig", 0)
            zu(Ort.ANDERSWO)
        }
        // Eben erst gebucht und noch nicht geladen: Da fehlt die Frist noch.
        zu(Ort.KARTE)
        tippe("Saft: eins mehr")
        q.wartet = CompletableDeferred()
        tippe(EINTRAGEN)
        q.bucheEin("s", "Saft")
        warte(500)
        steht("Eingetragen: 1× Saft.")
        steht("Rückgängig")
    }

    /** Auf dem Weg zu "Zuletzt" ist die Karte noch da, aber nicht mehr vorn. */
    @Test
    fun imHintergrundLaeuftKeineFrist() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        compose.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
        q.bucheEin("w")
        vergehen(20_000)
        assertEquals(0, ja)
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        warte(500)
        steht("Rückgängig")
        assertEquals(1, ja)
        vergehen(8_000)
        steht("Rückgängig", 0)
    }

    @Test
    fun andereAktionenHaltenDasAngebotNichtFest() {
        val q = Datenbank(entnahme("c", "Cola"))
        zeige(q, mapOf("bier" to 1))
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.bucheEin("b", "Bier")
        // Auch waehrend eine Zeile laedt, laeuft die Frist.
        tippe("Cola zurücknehmen")
        zu(Ort.KARTE)
        vergehen(8_000)
        steht("Rückgängig", 0)
        q.antworte(nein("Das geht nicht."))
        // Einzeln zurueckgenommen, ist es nicht mehr eingetragen, auch wenn danach nichts laedt.
        tippe("Wasser: eins mehr")
        tippe("Saft: eins mehr")
        tippe(EINTRAGEN)
        zu(Ort.ZULETZT)
        q.bucheEin("w")
        q.bucheEin("s", "Saft")
        q.ladbar = false
        tippe("Wasser zurücknehmen")
        q.antworte(Schreibergebnis.Ok(""))
        zu(Ort.KARTE)
        warte(500)
        steht("Eingetragen: 1× Saft.")
        // Ebenso, wenn erst ein spaeteres Laden es bestaetigt.
        zu(Ort.ZULETZT)
        tippe("Saft zurücknehmen")
        q.antworte(ohneAntwort)
        q.zurueck("w")
        q.zurueck("s")
        q.ladbar = true
        ziehen()
        zu(Ort.KARTE)
        warte(500)
        steht("Rückgängig", 0)
    }

    // ---- Zuruecknehmen --------------------------------------------------------------

    private fun zeigeZuletzt(q: Datenbank) = zeige(q, start = Ort.ZULETZT)

    /** Nur die ausgeloeste Zeile zeigt etwas; die andere ist gesperrt. */
    @Test
    fun jedeZeileFuerSich() {
        val q = Datenbank(entnahme("w"), entnahme("s", "Saft"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        warte(600)
        compose.onAllNodes(laedt).assertCountEquals(1)
        compose.onNode(laedt and hasContentDescription("Wasser zurücknehmen")).assertExists()
        knopf("Saft zurücknehmen").assertIsNotEnabled()
        tippe("Saft zurücknehmen")
        q.antworte(nein("Das geht nicht."))
        warte(1_000)
        assertEquals(listOf("w"), q.storniert)
        steht("Das geht nicht.")
        val grund = zaehle("Das geht nicht.")[0].rand()
        assertTrue(grund.top >= knopf("Wasser zurücknehmen").rand().bottom && grund.bottom <= knopf("Saft zurücknehmen").rand().top)
        assertEquals(0 to 1, ja to nein)
        drehen()
        steht("Das geht nicht.")
        assertEquals(1, nein)
        // Die naechste Aktion raeumt den Grund ab.
        tippe("Saft zurücknehmen")
        warte(500)
        steht("Das geht nicht.", 0)
        q.zurueck("s")
        q.antworte(Schreibergebnis.Ok(""))
        steht("Zurückgenommen.")
        assertEquals(1 to 1, ja to nein)
    }

    /** Wer schon weitergescrollt ist, wird nicht zur Zeile zurueckgeholt. */
    @Test
    fun weitergescrolltSpringtDieListeNichtZurueck() {
        hoehe = 420.dp
        val q = Datenbank(entnahme("w"), *Array(8) { entnahme("s$it", "Saft") }, entnahme("b", "Bier"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        q.antworte(nein("Das geht nicht."))
        compose.onAllNodes(hasScrollAction())[0].performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 5_000f) }
        warte(100)
        val stelle = knopf("Bier zurücknehmen").rand()
        warte(2_000)
        assertEquals(stelle.top, knopf("Bier zurücknehmen").rand().top, 30f)
        steht("Das geht nicht.", 2)
        assertEquals(1, nein)
    }

    @Test
    fun zurueckgenommenStimmtDieSummeSofort() {
        val q = Datenbank(entnahme("w"), entnahme("s", "Saft"))
        zeigeZuletzt(q)
        steht(Geld.formatCents(300))
        tippe("Wasser zurücknehmen")
        q.ladbar = false
        q.antworte(Schreibergebnis.Ok(""))
        steht(Geld.formatCents(300), 0)
        assertEquals("s", m.stand.inhalt!!.buchungen!!.single { it.storniertAm == null }.id)
        assertNull("die Liste stimmt, also kein Ladefehler", m.stand.fehler)
    }

    /** Auch wenn das Nachsehen nicht antwortet, bleibt die Zeile nicht ewig gesperrt. */
    @Test
    fun zuruecknehmenOhneAntwort() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        q.wartet = CompletableDeferred()
        q.antworte(ohneAntwort)
        assertTrue(m.stand.laeuft)
        vergehen(NACHSEHEN)
        warte(1_000)
        steht(VereinLogik.ZURUECKNEHMEN_OFFEN)
        knopf("Wasser zurücknehmen").assertIsEnabled()
        q.wartet = null
        q.zurueck("w")
        ziehen()
        warte(500)
        steht(VereinLogik.ZURUECKNEHMEN_OFFEN, 0)
        steht(Geld.formatCents(0))
    }

    /** Ob es gewirkt hat, sagen die Entnahmen. Die Karte darf dabei fehlen. */
    @Test
    fun zumNachsehenReichenDieEntnahmen() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        q.zurueck("w")
        q.karteLadbar = false
        q.antworte(ohneAntwort)
        assertNull(grund)
        steht("Zurückgenommen.")
    }

    /** Das Nein sagt nichts darueber, ob der erste Versuch gewirkt hat. */
    @Test
    fun neinNachOffenemVersuchBleibtOffen() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        q.ladbar = false
        repeat(2) {
            tippe("Wasser zurücknehmen")
            q.antworte(if (it == 0) ohneAntwort else nein("Das Fenster ist vorbei."))
            warte(1_000)
            steht(VereinLogik.ZURUECKNEHMEN_OFFEN)
        }
        // Steht sie nach dem Nachsehen noch da, ist nichts mehr offen.
        q.ladbar = true
        for ((antwort, text) in listOf(nein("Das Fenster ist vorbei.") to "Das Fenster ist vorbei.", ohneAntwort to "Keine Antwort erhalten.")) {
            tippe("Wasser zurücknehmen")
            q.antworte(antwort)
            warte(1_000)
            assertEquals(text, grund)
        }
    }

    /** Wer waehrend des Nachsehens an der Liste zieht, ersetzt nicht die Abfrage, nach der es sich entscheidet. */
    @Test
    fun ziehenStoertDasNachsehenNicht() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        val erste = CompletableDeferred<Unit>().also { q.wartet = it }
        q.zurueck("w")
        q.antworte(ohneAntwort)
        q.wartet = CompletableDeferred()
        ziehen()
        compose.runOnUiThread { erste.complete(Unit) }
        compose.waitForIdle()
        warte(64)
        assertNull(grund)
        steht("Zurückgenommen.")
        assertTrue("die Anzeige beim Ziehen geht wieder", !m.stand.aktualisiert)
    }

    /** Ist die Zeile nicht mehr zu sehen, sagt es die Seite, die offen ist, und nur sie. */
    @Test
    fun ergebnisNachDemVerlassen() {
        val q = Datenbank(entnahme("w"))
        zeigeZuletzt(q)
        tippe("Wasser zurücknehmen")
        zu(Ort.ANDERSWO)
        q.antworte(nein("Das geht nicht."))
        zu(Ort.KARTE)
        warte(100)
        steht("Das geht nicht.")
        assertEquals(1, nein)
        zu(Ort.ZULETZT)
        warte(1_000)
        steht("Das geht nicht.", 0)
        assertEquals(1, nein)
        // Blieb es offen, sieht der Weg zu den Entnahmen nach.
        q.ladbar = false
        tippe("Wasser zurücknehmen")
        zu(Ort.KARTE)
        q.antworte(ohneAntwort)
        q.zurueck("w")
        q.ladbar = true
        tippe("Summe diesen Monat")
        steht(Geld.formatCents(0))
    }

    // ---- Neuaufbau und Platz ----------------------------------------------------------

    @Test
    fun mitDemKontoEndetAlles() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1, "saft" to 1))
        tippe(EINTRAGEN)
        compose.runOnUiThread { speicher.clear() }
        compose.runOnUiThread { q.antworten.last().complete(Schreibergebnis.Ok("w")) }
        warte(1_000)
        assertEquals("der Rest geht nicht an das nächste Konto", listOf("1 wasser"), q.gebucht)
        assertNull(m.stand.rueckgaengig)
    }

    /** Wer am Ende der Karte ist, sieht das Ende auch ueber dem Grund. Beim ersten "+" bleibt die Zeile unter dem Finger. */
    @Test
    fun amEndeBleibtDasEndeSichtbar() {
        hoehe = 420.dp
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1, "saft" to 1))
        val seite = compose.onAllNodes(hasScrollAction())[0]
        seite.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 5_000f) }
        warte(1_000)
        val vorher = knopf("Bier: eins mehr").rand()
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        val oben = zaehle("Keine Antwort erhalten.")[0].rand().top
        assertTrue("$vorher über $oben", knopf("Bier: eins mehr").rand().bottom <= oben)
        // Wer weiterscrollt, wird nicht zurueckgeholt.
        seite.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, -5_000f) }
        warte(1_000)
        val stelle = knopf("Wasser: eins mehr").rand()
        tippe("Saft: eins mehr")
        warte(1_000)
        assertEquals(stelle, knopf("Wasser: eins mehr").rand())
    }

    /** Leert sich der Korb, sinkt der Grund an seinen Platz, statt dorthin zu springen. */
    @Test
    fun nichtsSpringtWennDieLeisteGeht() {
        val q = Datenbank()
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(120)
        val weg = List(60) { warte(16); knopf("Entnahmen ansehen").rand().bottom }.zipWithNext { a, b -> b - a }
        val (gesamt, erlaubt) = with(compose.density) { 60.dp.toPx() to 16.dp.toPx() }
        assertTrue("$weg", weg.sum() >= gesamt && weg.all { it < erlaubt })
    }

    /** Auch mit grosser Schrift auf kleinem Bild ist alles zu erreichen, und die Karte bleibt sichtbar. */
    @Test
    fun grosseSchriftAufKleinemBild() {
        breite = 320.dp
        schrift = 2f
        for (h in listOf(560.dp, 240.dp)) {
            hoehe = h
            val q = Datenbank()
            compose.mainClock.autoAdvance = true
            zeige(q, mapOf("wasser" to 2, "saft" to 1))
            tippe(EINTRAGEN)
            q.antworte(ohneAntwort)
            warte(1_000)
            val seite = with(compose.density) { Rect(0f, 0f, breite.toPx(), h.toPx()) }
            val leiste = compose.onNode(hasScrollAction() and hasAnyDescendant(hasContentDescription(EINTRAGEN, substring = true)))
            assertTrue("die Karte bleibt sichtbar", leiste.rand().top >= seite.height / 3 - 1)
            for (name in listOf("Entnahmen ansehen", EINTRAGEN)) {
                val ganz = knopf(name).fetchSemanticsNode()
                leiste.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, ganz.positionInRoot.y + ganz.size.height - leiste.rand().bottom) }
                warte(1_000)
                val rand = knopf(name).rand()
                assertTrue("$name bei $h: $rand", rand.height >= ganz.size.height - 1 && rand.bottom <= seite.bottom)
            }
        }
        // Kommt die Korbleiste erst nach dem Grund dazu, ist sie gleich zu sehen.
        hoehe = 560.dp
        val q = Datenbank()
        compose.mainClock.autoAdvance = true
        zeige(q, mapOf("wasser" to 1))
        tippe(EINTRAGEN)
        q.antworte(ohneAntwort)
        warte(1_000)
        tippe("Bier: eins mehr")
        warte(500)
        fun ganzZuSehen(name: String) = knopf(name).let { assertTrue("$name: ${it.rand()}", it.rand().height >= it.fetchSemanticsNode().size.height - 1) }
        ganzZuSehen(EINTRAGEN)
        // Die acht Sekunden fuer "Rückgängig" helfen nur, wenn man es sieht.
        hoehe = 200.dp
        val alles = Datenbank()
        compose.mainClock.autoAdvance = true
        zeige(alles, mapOf("wasser" to 2, "saft" to 1, "bier" to 1))
        tippe(EINTRAGEN)
        alles.bucheEin("w", menge = 2)
        alles.bucheEin("s", "Saft")
        alles.bucheEin("b", "Bier")
        warte(500)
        ganzZuSehen("Rückgängig")
    }

    private fun SemanticsNodeInteraction.rand(): Rect = fetchSemanticsNode().boundsInRoot

    private companion object {
        const val EINTRAGEN = "Jetzt eintragen"
        val KARTE = listOf(
            Getraenk("wasser", "Wasser", "getraenk", "0,5 l", 150, 1),
            Getraenk("saft", "Saft", "getraenk", "0,3 l", 200, 2),
            Getraenk("bier", "Bier", "getraenk", "0,33 l", 250, 3),
        )

        fun entnahme(id: String, name: String = "Wasser", menge: Int = 1) = EigenesGetraenk(
            id, name, menge, 150, "2026-10-20T10:00:00Z", stornierbarBis = "2099-01-01T10:00:00Z", quelle = "app",
        )
    }
}
