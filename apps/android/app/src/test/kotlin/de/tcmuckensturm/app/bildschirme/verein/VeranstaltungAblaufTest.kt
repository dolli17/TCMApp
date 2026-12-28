package de.tcmuckensturm.app.bildschirme.verein

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.daten.Anmeldung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.daten.VeranstaltungDetail
import de.tcmuckensturm.app.daten.VeranstaltungQuelle
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Anmelden, aendern und abmelden vom Tipp bis zum Ergebnis, mit gestellter Uhr. Den Haken selbst prueft BlattTest. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1600dp-xxhdpi")
class VeranstaltungAblaufTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    /** Haelt jedes Schreiben an, bis der Test antwortet. `e` ist, was in der Datenbank steht. */
    private class Datenbank(var e: MitgliedEvent?) : VeranstaltungQuelle {
        val antworten = mutableListOf<CompletableDeferred<Schreibergebnis<String>>>()
        val gesendet = mutableListOf<Anmeldung>()
        var ladbar = true
        var geladen = 0

        /** Haelt das Laden an; was danach kommt, ist der Stand von davor. */
        var wartet: CompletableDeferred<Unit>? = null

        fun dabei(stand: String, begleitpersonen: Int = 0, bemerkung: String? = null) {
            e = e?.copy(meinStand = stand, meineBegleitpersonen = begleitpersonen, meineBemerkung = bemerkung)
        }

        override suspend fun veranstaltung(id: String): VeranstaltungDetail? {
            geladen++
            val jetzt = e
            wartet?.await()
            if (!ladbar) throw Meldung("Keine Verbindung zum Server.")
            return jetzt?.let { VeranstaltungDetail(it, wartePlatz = null) }
        }

        override suspend fun sende(id: String, a: Anmeldung): Schreibergebnis<String> {
            gesendet += a
            return warte()
        }

        override suspend fun meldeAb(id: String): Schreibergebnis<Unit> = when (val r = warte()) {
            is Schreibergebnis.Ok -> Schreibergebnis.Ok(Unit)
            is Schreibergebnis.Fehler -> r
        }

        private suspend fun warte() = CompletableDeferred<Schreibergebnis<String>>().also { antworten += it }.await()
    }

    private var jetzt = Zeit.datum("2026-10-20T10:00:00Z")!!
    private val fest = MitgliedEvent(
        id = "e1", art = "fest", stand = "veroeffentlicht", titel = "Saisonabschlussfest", beginn = "2026-11-06T18:00:00Z",
        mitAnmeldung = true, anmeldeschluss = "2026-10-30T22:59:00Z", plaetze = 80, begleitpersonenErlaubt = true, personen = 62, warteliste = 0,
    )
    private val voll = fest.copy(personen = 80, warteliste = 2)
    private val angemeldet = fest.copy(meinStand = "angemeldet", meineBegleitpersonen = 1, meineBemerkung = "vegetarisch")
    private val wartend = voll.copy(meinStand = "wartend", meineBegleitpersonen = 2)

    private val ohneAntwort = Schreibergebnis.Fehler("Keine Verbindung zum Server.", ohneAntwort = true)
    private fun nein(text: String) = Schreibergebnis.Fehler(text)
    private fun ja(stand: String) = Schreibergebnis.Ok(stand)

    private val impulse = mutableListOf<HapticFeedbackType>()
    private val haken get() = impulse.count { it == HapticFeedbackType.Confirm }
    private val fuehler = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) { impulse += hapticFeedbackType }
    }
    private val speicher = ViewModelStore()
    private var gezeigt: @Composable () -> Unit = {}

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)

    private fun setzeInhalt() = compose.runOnUiThread {
        compose.activity.setContent { CompositionLocalProvider(LocalHapticFeedback provides fuehler) { TcmTheme(dunkel = false) { gezeigt() } } }
    }

    private fun modell(q: Datenbank): VeranstaltungModell =
        compose.runOnUiThread<VeranstaltungModell> { VeranstaltungModell(q, "e1").also { speicher.put("modell", it) } }

    private fun zeige(q: Datenbank): VeranstaltungModell {
        val m = modell(q)
        gezeigt = { VeranstaltungSeite(m, { jetzt }, zurueck = {}, mitglied = true, nurMitglieder = {}) }
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        return m
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt()
        compose.waitForIdle()
        warte(1_000)
    }

    private fun knopf(name: String): SemanticsNodeInteraction = compose.onNode((hasText(name) or hasContentDescription(name)) and hasClickAction())
    private fun zaehle(text: String) = compose.onAllNodes(hasText(text, substring = true))
    private fun ansage(text: String) = compose.onAllNodes(hasContentDescription(text))

    private fun tippe(name: String) {
        knopf(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun Datenbank.antworte(r: Schreibergebnis<String>) {
        compose.runOnUiThread { assertTrue("wartet niemand auf diese Antwort", antworten.last().complete(r)) }
        compose.waitForIdle()
        warte(64)
    }

    private fun VeranstaltungModell.neuLaden() {
        compose.runOnUiThread { laden(nachladen = true) }
        compose.waitForIdle()
        warte(64)
    }

    /** Heissen zwei Knoepfe gleich, liegt der im Blatt oben. */
    private fun tippeImBlatt(name: String) {
        compose.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isDialog())).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    /** Das Blatt ist offen, solange es sein ✕ hat. */
    private fun blattOffen(offen: Boolean) = ansage("Schließen").assertCountEquals(if (offen) 1 else 0)

    private fun oeffne(name: String) {
        tippe(name)
        // Das Fenster des Blatts steht erst nach dem ersten Bild und gleitet dann auf.
        repeat(2) {
            warte(500)
            compose.waitForIdle()
        }
        blattOffen(true)
    }

    private fun bemerke(text: String) {
        compose.onNode(hasSetTextAction()).performTextReplacement(text)
        compose.waitForIdle()
        warte(64)
    }

    // ---- Anmelden -------------------------------------------------------------------

    /** Mit Preis heisst der Knopf im Blatt anders als der auf der Seite. */
    private val mitPreis = fest.copy(gebuehrCent = 1800)
    private val absenden = Veranstaltungen.eventAnmeldenKnopf(mitPreis, 0)
    private val absendenZuZweit = Veranstaltungen.eventAnmeldenKnopf(mitPreis, 1)

    private fun zeigeAnmelden(q: Datenbank): VeranstaltungModell = zeige(q).also { oeffne("Anmelden") }

    @Test
    fun angemeldetMitHakenUndEinerAnsage() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        tippe(absenden)
        knopf(absenden).assertIsNotEnabled()
        tippe(absenden)
        assertEquals("ein zweiter Tipp sendet nichts", 1, q.gesendet.size)
        // Es war der letzte Platz: Der Knopfname bleibt trotzdem bis zum Wechsel.
        q.dabei("angemeldet")
        q.e = q.e?.copy(personen = 80)
        q.antworte(ja("angemeldet"))
        assertEquals("dahinter ist schon neu geladen", 80, m.stand.detail?.event?.personen)
        warte(400)
        blattOffen(true)
        knopf(absenden).assertExists()
        warte(600)
        blattOffen(false)
        zaehle("Du bist angemeldet.").assertCountEquals(0)
        warte(500)
        ansage("Du bist angemeldet.").assertCountEquals(1)
        zaehle("Du bist angemeldet").assertCountEquals(1)
        drehen()
        warte(5_000)
        ansage("Du bist angemeldet.").assertCountEquals(0)
        assertEquals(1, q.gesendet.size)
    }

    /** Bestaetigt ist bestaetigt: Ohne Netz danach stuende sonst wieder "Anmelden" da. */
    @Test
    fun angemeldetAuchWennDieSeiteDanachNichtLaedt() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        tippe(absenden)
        q.ladbar = false
        val langsam = CompletableDeferred<Unit>().also { q.wartet = it }
        q.antworte(ja("angemeldet"))
        warte(1_500)
        zaehle("Plätze frei").assertCountEquals(1)
        q.wartet = null
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        warte(64)
        zaehle("Du bist angemeldet").assertCountEquals(1)
        knopf("Abmelden").assertExists()
        zaehle("Plätze frei").assertCountEquals(0)
        q.ladbar = true
        m.neuLaden()
        zaehle("Plätze frei").assertCountEquals(1)
    }

    /** Was vor der Zusage gefragt war, bringt die Seite nicht auf den alten Stand zurueck. */
    @Test
    fun spaeteAntwortUeberschreibtDieZusageNicht() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        val alt = CompletableDeferred<Unit>().also { q.wartet = it }
        m.neuLaden()
        tippe(absenden)
        q.ladbar = false
        q.wartet = null
        q.antworte(ja("angemeldet"))
        q.ladbar = true
        compose.runOnUiThread { alt.complete(Unit) }
        warte(1_500)
        assertEquals("angemeldet", m.stand.detail?.event?.meinStand)
    }

    /** Es kam anders als angekuendigt: sofort, ohne Haken, und die Seite sagt es. */
    @Test
    fun wartelisteStattZusage() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        tippe(absenden)
        q.dabei("wartend")
        q.antworte(ja("wartend"))
        warte(400)
        blattOffen(false)
        val satz = "Für dich war kein Platz mehr frei. Du stehst auf der Warteliste."
        zaehle(satz).assertCountEquals(1)
        assertEquals(satz, m.stand.meldung)
        warte(500)
        ansage(satz).assertCountEquals(1)
    }

    /** Ein Blatt hat sein eigenes Fenster und damit seinen eigenen Fuehler. */
    private fun impulseNach(vorher: MitgliedEvent, stand: String): Int {
        val q = Datenbank(vorher)
        val m = modell(q)
        var offen = true
        gezeigt = {
            val e = m.stand.detail?.event
            if (offen && e != null) BlattFenster(m::melden, { offen = false }) { blatt ->
                CompositionLocalProvider(LocalHapticFeedback provides fuehler) { AnmeldeBlattInhalt(e, AnmeldeArt.NEU, m::schicke, blatt) }
            }
        }
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        tippe(Veranstaltungen.eventAnmeldenKnopf(vorher, 0))
        q.dabei(stand)
        q.antworte(ja(stand))
        val sofort = haken
        drehen()
        assertEquals("nach dem Drehen nicht noch einmal", sofort, haken)
        return sofort
    }

    @Test
    fun zusageStattWartelisteIstEinmalZuSpueren() = assertEquals(1, impulseNach(voll, "angemeldet"))

    @Test
    fun wartelisteStattZusageIstNichtZuSpueren() = assertEquals(0, impulseNach(fest, "wartend"))

    /** "Auf die Warteliste" ist angekuendigt: Das ist ein Erfolg wie jeder andere. */
    @Test
    fun angekuendigteWartelisteMitHaken() {
        val q = Datenbank(voll)
        val m = zeige(q)
        oeffne("Auf die Warteliste")
        tippeImBlatt("Auf die Warteliste")
        q.dabei("wartend")
        q.antworte(ja("wartend"))
        warte(400)
        blattOffen(true)
        warte(600)
        blattOffen(false)
        assertNull(m.stand.meldung)
    }

    @Test
    fun neinStehtAmKnopfUndNichtsGeht() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        tippe("Eine Begleitperson mehr")
        tippe(absendenZuZweit)
        val geladen = q.geladen
        // Von einem anderen Geraet: Das Nein bleibt ein Nein.
        q.dabei("angemeldet", 1)
        q.antworte(nein("Du bist schon angemeldet."))
        warte(1_500)
        blattOffen(true)
        zaehle("Du bist schon angemeldet.").assertCountEquals(1)
        knopf(absendenZuZweit).assertIsEnabled()
        assertEquals(geladen, q.geladen)
        assertNull(m.stand.meldung)
        tippe("Eine Begleitperson weniger")
        warte(500)
        zaehle("Du bist schon angemeldet.").assertCountEquals(0)
    }

    @Test
    fun ohneAntwortAberAngekommen() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        bemerke("vegetarisch ")
        tippe(absenden)
        q.dabei("angemeldet", bemerkung = "vegetarisch")
        q.e = q.e?.copy(meineGebuehrCent = 1800)
        q.antworte(ohneAntwort)
        assertEquals("Nachsehen reicht, nichts davon verschwindet noch einmal", 1800, m.stand.detail?.event?.meineGebuehrCent)
        assertEquals(2, q.geladen)
        warte(400)
        blattOffen(true)
        zaehle("Keine Antwort").assertCountEquals(0)
        warte(700)
        blattOffen(false)
        assertNull(m.stand.meldung)
        assertEquals("angemeldet", m.stand.detail?.event?.meinStand)
    }

    /** Erst im zweiten Anlauf sagt das Nein, dass der erste ankam. */
    @Test
    fun ohneAntwortUndDannSchonAngemeldet() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        zaehle(VereinLogik.ANMELDEN_OFFEN).assertCountEquals(1)
        blattOffen(true)
        q.dabei("angemeldet")
        tippe(ERNEUT_VERSUCHEN)
        q.antworte(nein("Du bist schon angemeldet."))
        warte(1_500)
        blattOffen(false)
        zaehle("schon angemeldet").assertCountEquals(0)
        assertEquals(listOf(Anmeldung(true, 0, ""), Anmeldung(true, 0, "")), q.gesendet)
    }

    /** Angekommen ist der erste Versuch, nicht das, was jetzt im Blatt steht: Von da an aendert es ihn. */
    @Test
    fun ohneAntwortUndDannMitAnderenAngaben() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet")
        tippe("Eine Begleitperson mehr")
        warte(500)
        tippe(absendenZuZweit)
        q.antworte(nein("Du bist schon angemeldet."))
        warte(1_500)
        blattOffen(true)
        zaehle("Du bist schon angemeldet.").assertCountEquals(1)
        tippe(speichern)
        q.antworte(ohneAntwort)
        warte(1_500)
        blattOffen(true)
        zaehle(VereinLogik.AENDERN_OFFEN).assertCountEquals(1)
        assertEquals(Anmeldung(neu = false, 1, ""), q.gesendet.last())
    }

    /** Wer mit offener Antwort schliesst, sieht danach, was jetzt gilt. */
    @Test
    fun ohneAntwortUndGeschlossen() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet")
        tippe("Schließen")
        warte(1_500)
        blattOffen(false)
        zaehle("Du bist angemeldet.").assertCountEquals(1)
        ansage("Du bist angemeldet.").assertCountEquals(1)
    }

    /** Der erste kam an, der zweite blieb offen: Von da an geht es um eine Aenderung. */
    @Test
    fun zweimalOhneAntwortUndDerErsteKamAn() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet")
        tippe("Eine Begleitperson mehr")
        warte(500)
        tippe(absendenZuZweit)
        q.antworte(ohneAntwort)
        warte(1_500)
        zaehle(VereinLogik.AENDERN_OFFEN).assertCountEquals(1)
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(Anmeldung(neu = false, 1, ""), q.gesendet.last())
    }

    @Test
    fun ohneAntwortUndSpaeterAufDerWarteliste() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("wartend")
        tippe("Schließen")
        warte(1_500)
        zaehle("Für dich war kein Platz mehr frei. Du stehst auf der Warteliste.").assertCountEquals(1)
    }

    /** Das Nachladen nach dem Schliessen dauert, und das Blatt ist schon wieder offen. `dann` passiert vor dessen Ende. */
    private fun langsamNachgeladen(bemerkung: String? = null, dann: () -> Unit): Datenbank {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        bemerkung?.let(::bemerke)
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet", bemerkung = bemerkung)
        val langsam = CompletableDeferred<Unit>().also { q.wartet = it }
        tippe("Schließen")
        warte(1_000)
        if (bemerkung != null) tippe("Verwerfen")
        warte(1_000)
        oeffne("Anmelden")
        dann()
        q.wartet = null
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        return q
    }

    @Test
    fun schonAngemeldetSchliesstDasNeueBlatt() {
        langsamNachgeladen {}
        warte(1_500)
        blattOffen(false)
        zaehle("Du bist angemeldet.").assertCountEquals(1)
    }

    @Test
    fun schonAngemeldetVerwirftKeineEingaben() {
        val q = langsamNachgeladen { bemerke("vegan") }
        warte(1_500)
        blattOffen(true)
        compose.onNode(hasSetTextAction() and hasText("vegan")).assertExists()
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 0, "vegan"), q.gesendet.last())
        q.dabei("angemeldet", bemerkung = "vegan")
        q.antworte(ja("angemeldet"))
        warte(1_500)
        blattOffen(false)
    }

    /** Mitten im Tippen gleicht der Text dem ersten Versuch: Das Blatt nimmt den Rest nicht weg. */
    @Test
    fun schonAngemeldetMittenImTippen() {
        val q = langsamNachgeladen(bemerkung = "vegan") { bemerke("vegan") }
        warte(1_500)
        compose.onNode(hasSetTextAction()).performTextInput(" und glutenfrei")
        compose.waitForIdle()
        warte(64)
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 0, "vegan und glutenfrei"), q.gesendet.last())
    }

    /** Angefasst, aber gewaehlt ist, was schon gilt: Das Blatt bleibt, und sein Knopf ist nicht gesperrt. */
    @Test
    fun hinUndZurueckGewaehltBleibtTippbar() {
        val q = langsamNachgeladen(bemerkung = "vegetarisch") {
            tippe("Eine Begleitperson mehr")
            tippe("Eine Begleitperson weniger")
        }
        warte(1_500)
        drehen()
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 0, "vegetarisch"), q.gesendet.last())
    }

    /** Nach dem Abmelden liefert die Datenbank die alten Angaben weiter: Auch wer genau sie waehlt, hat gewaehlt. */
    @Test
    fun wieDieAlteAnmeldungGewaehltIstGewaehlt() {
        val q = Datenbank(mitPreis.copy(meinStand = "abgemeldet", meineBegleitpersonen = 1, meineBemerkung = "vegan"))
        zeigeAnmelden(q)
        repeat(2) { tippe("Eine Begleitperson mehr") }
        tippe(Veranstaltungen.eventAnmeldenKnopf(mitPreis, 2))
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet", 2, "vegetarisch")
        val langsam = CompletableDeferred<Unit>().also { q.wartet = it }
        tippe("Schließen")
        warte(1_000)
        tippe("Verwerfen")
        warte(1_000)
        oeffne("Anmelden")
        tippe("Eine Begleitperson mehr")
        bemerke("vegan")
        drehen()
        q.wartet = null
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        warte(500)
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 1, "vegan"), q.gesendet.last())
    }

    @Test
    fun schonAngemeldetBeimZweitenSenden() {
        val q = langsamNachgeladen { tippe(absenden) }
        q.antworte(nein("Du bist schon angemeldet."))
        warte(1_500)
        blattOffen(false)
        zaehle("Du bist angemeldet").assertCountEquals(1)
    }

    /** Erst das Nein zeigt, dass der erste Versuch ankam: Was man hier nicht angefasst hat, bleibt wie dort. */
    @Test
    fun schonAngemeldetMitAnderenAngabenBeimZweitenSenden() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        bemerke("vegetarisch")
        tippe(absenden)
        q.antworte(ohneAntwort)
        warte(1_500)
        tippe("Schließen")
        warte(1_000)
        tippe("Verwerfen")
        warte(1_000)
        oeffne("Anmelden")
        tippe("Eine Begleitperson mehr")
        tippe(absendenZuZweit)
        q.dabei("angemeldet", bemerkung = "vegetarisch")
        q.antworte(nein("Du bist schon angemeldet."))
        warte(1_500)
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 1, "vegetarisch"), q.gesendet.last())
    }

    @Test
    fun gedrehtBeimSendenUndBeimHaken() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        bemerke("vegetarisch")
        tippe(absenden)
        drehen()
        compose.onNode(hasSetTextAction() and hasText("vegetarisch")).assertExists()
        knopf(absenden).assertIsNotEnabled()
        q.dabei("angemeldet", bemerkung = "vegetarisch")
        q.antworte(ja("angemeldet"))
        warte(100)
        drehen()
        blattOffen(false)
        assertEquals("den Haken hat niemand ganz gesehen", "Du bist angemeldet.", m.stand.meldung)
        zaehle("Du bist angemeldet.").assertCountEquals(1)
        assertEquals(1, q.gesendet.size)
        assertNull("schon vorgelesen", m.stand.ansage)
    }

    @Test
    fun schliessenWaehrendDesHakensGehtSofort() {
        val q = Datenbank(mitPreis)
        val m = zeigeAnmelden(q)
        bemerke("vegetarisch")
        tippe(absenden)
        q.dabei("angemeldet", bemerkung = "vegetarisch")
        q.antworte(ja("angemeldet"))
        warte(100)
        tippe("Schließen")
        warte(350)
        blattOffen(false)
        zaehle("verwerfen").assertCountEquals(0)
        assertEquals("Du bist angemeldet.", m.stand.meldung)
    }

    /** Die App war beendet, waehrend gesendet wurde, und die Anmeldung kam an. */
    @Test
    fun nachDemProzessendeSchonAngemeldet() {
        val q = Datenbank(mitPreis)
        var m = modell(q)
        val neustart = StateRestorationTester(compose)
        var halter by mutableStateOf(Halter())
        neustart.setContent {
            CompositionLocalProvider(LocalViewModelStoreOwner provides halter) {
                TcmTheme(dunkel = false) { VeranstaltungSeite(m, { jetzt }, zurueck = {}, mitglied = true, nurMitglieder = {}) }
            }
        }
        compose.waitForIdle()
        oeffneMitUhr("Anmelden")
        compose.mainClock.autoAdvance = false
        tippe(absenden)
        q.dabei("angemeldet")
        m = modell(q)
        halter = Halter()
        neustart.emulateSavedInstanceStateRestore()
        warte(1_500)
        blattOffen(false)
        assertEquals("nie noch einmal", 1, q.gesendet.size)
    }

    /** Dasselbe mit Eingaben: Was man geaendert hat, bleibt, der Rest zeigt, was inzwischen gilt. */
    @Test
    fun nachDemProzessendeBleibenDieEingaben() {
        val q = Datenbank(mitPreis)
        var m = modell(q)
        val neustart = StateRestorationTester(compose)
        var halter by mutableStateOf(Halter())
        neustart.setContent {
            CompositionLocalProvider(LocalViewModelStoreOwner provides halter) {
                TcmTheme(dunkel = false) { VeranstaltungSeite(m, { jetzt }, zurueck = {}, mitglied = true, nurMitglieder = {}) }
            }
        }
        compose.waitForIdle()
        oeffneMitUhr("Anmelden")
        compose.mainClock.autoAdvance = false
        tippe("Eine Begleitperson mehr")
        q.dabei("angemeldet", 2, "vegetarisch")
        m = modell(q)
        halter = Halter()
        neustart.emulateSavedInstanceStateRestore()
        warte(1_500)
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 1, "vegetarisch"), q.gesendet.last())
    }

    private class Halter : ViewModelStoreOwner {
        override val viewModelStore = ViewModelStore()
    }

    private fun oeffneMitUhr(name: String) {
        knopf(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        blattOffen(true)
    }

    /** Waehrend der Haken steht, wird abgesagt: Das ist neuer als die Zusage. */
    @Test
    fun abgesagtWaehrendDesHakens() {
        val q = Datenbank(mitPreis)
        zeigeAnmelden(q)
        tippe(absenden)
        q.dabei("angemeldet")
        q.e = q.e?.copy(stand = "abgesagt")
        q.antworte(ja("angemeldet"))
        warte(480)
        blattOffen(true)
        ansage("Diese Veranstaltung ist abgesagt.").assertCountEquals(0)
        warte(1_500)
        blattOffen(false)
        ansage("Diese Veranstaltung ist abgesagt.").assertCountEquals(1)
        ansage("Du bist angemeldet.").assertCountEquals(0)
    }

    // ---- Aendern --------------------------------------------------------------------

    private val aendern = "Anmeldung ändern"
    private val speichern = "Änderung speichern"

    @Test
    fun geaendertMitHaken() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        oeffne(aendern)
        // Raender legt die Datenbank nicht ab, also ist auch das keine Aenderung.
        bemerke("vegetarisch ")
        knopf(speichern).assertIsNotEnabled()
        bemerke("vegan")
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 1, "vegan"), q.gesendet.single())
        q.dabei("angemeldet", 1, "vegan")
        q.antworte(ja("angemeldet"))
        warte(400)
        blattOffen(true)
        warte(600)
        blattOffen(false)
        zaehle("Deine Anmeldung ist geändert.").assertCountEquals(0)
        warte(500)
        ansage("Deine Anmeldung ist geändert.").assertCountEquals(1)
        assertNull(m.stand.meldung)
    }

    /** Mit weniger Begleitpersonen passt die Gruppe: nachgerueckt, das sagt der Haken nicht. */
    @Test
    fun geaendertUndNachgerueckt() {
        val q = Datenbank(wartend)
        zeige(q)
        oeffne(aendern)
        tippe("Eine Begleitperson weniger")
        tippe(speichern)
        q.dabei("angemeldet", 1)
        q.antworte(ja("angemeldet"))
        warte(400)
        blattOffen(false)
        zaehle("Geändert – du bist jetzt angemeldet.").assertCountEquals(1)
        warte(500)
        ansage("Geändert – du bist jetzt angemeldet.").assertCountEquals(1)
        ansage("Du bist angemeldet.").assertCountEquals(0)
    }

    /** Dabei ist man schon vorher: Der alte Stand ist noch kein Erfolg. */
    @Test
    fun aendernOhneAntwortUndNichtAngekommen() {
        val q = Datenbank(angemeldet)
        zeige(q)
        oeffne(aendern)
        bemerke("vegan")
        tippe(speichern)
        q.antworte(ohneAntwort)
        warte(1_500)
        blattOffen(true)
        zaehle(VereinLogik.AENDERN_OFFEN).assertCountEquals(1)
        // Vielleicht kommt "vegan" noch an: Auch der alte Stand laesst sich dann wieder speichern.
        bemerke("vegetarisch")
        warte(500)
        knopf(speichern).assertIsEnabled()
        tippe(speichern)
        // Der stand schon vorher da und beweist nichts, auch nicht nach einem Nein. Neu geladen wird trotzdem.
        val geladen = q.geladen
        q.antworte(ohneAntwort)
        assertEquals(geladen + 1, q.geladen)
        warte(1_500)
        zaehle(VereinLogik.AENDERN_OFFEN).assertCountEquals(1)
        tippe(ERNEUT_VERSUCHEN)
        q.antworte(nein("Der Anmeldeschluss ist vorbei."))
        warte(1_500)
        zaehle("Der Anmeldeschluss ist vorbei.").assertCountEquals(1)
        tippe(speichern)
        q.antworte(ja("angemeldet"))
        warte(1_500)
        blattOffen(false)
        assertEquals(listOf("vegan", "vegetarisch", "vegetarisch", "vegetarisch"), q.gesendet.map { it.bemerkung })
    }

    /** "vegan" kam an und steht schon da: Danach beweist es fuer einen neuen Versuch nichts mehr. */
    @Test
    fun aendernDreimalOhneAntwort() {
        val q = Datenbank(angemeldet)
        zeige(q)
        oeffne(aendern)
        fun ohneAntwort(bemerkung: String) {
            bemerke(bemerkung)
            warte(500)
            tippe(speichern)
            q.antworte(ohneAntwort)
            warte(1_500)
        }
        ohneAntwort("vegan")
        q.dabei("angemeldet", 1, "vegan")
        ohneAntwort("glutenfrei")
        ohneAntwort("vegan")
        blattOffen(true)
        zaehle(VereinLogik.AENDERN_OFFEN).assertCountEquals(1)
    }

    /** Mit weniger Begleitpersonen passt die Gruppe, aber das zeigt sich erst nach dem Schliessen. */
    @Test
    fun aendernOhneAntwortUndSpaeterAngekommen() {
        val q = Datenbank(wartend)
        zeige(q)
        oeffne(aendern)
        tippe("Eine Begleitperson weniger")
        tippe(speichern)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet", 1)
        tippe("Schließen")
        warte(1_000)
        tippe("Verwerfen")
        warte(1_000)
        zaehle("Geändert – du bist jetzt angemeldet.").assertCountEquals(1)
        ansage("Geändert – du bist jetzt angemeldet.").assertCountEquals(1)
    }

    /** Das Blatt ging wieder auf, bevor "vegan" ankam: Unberuehrt schreibt es nicht den alten Stand zurueck. */
    @Test
    fun aendernblattZeigtWasInzwischenGilt() {
        val q = Datenbank(angemeldet)
        zeige(q)
        oeffne(aendern)
        bemerke("vegan")
        tippe(speichern)
        q.antworte(ohneAntwort)
        warte(1_500)
        q.dabei("angemeldet", 1, "vegan")
        val langsam = CompletableDeferred<Unit>().also { q.wartet = it }
        tippe("Schließen")
        warte(1_000)
        tippe("Verwerfen")
        warte(1_000)
        oeffne(aendern)
        tippe("Eine Begleitperson mehr")
        q.wartet = null
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        warte(500)
        tippe(speichern)
        assertEquals(Anmeldung(neu = false, 2, "vegan"), q.gesendet.last())
    }

    @Test
    fun aendernOhneAntwortAberAngekommen() {
        val q = Datenbank(angemeldet)
        zeige(q)
        oeffne(aendern)
        bemerke("vegan")
        tippe(speichern)
        q.dabei("angemeldet", 1, "vegan")
        q.antworte(ohneAntwort)
        warte(1_100)
        blattOffen(false)
        zaehle("Bemerkung: vegan").assertCountEquals(1)
    }

    // ---- Abmelden -------------------------------------------------------------------

    private fun abmelden(ja: String = "Abmelden") {
        tippe("Abmelden")
        warte(1_000)
        tippeImBlatt(ja)
        warte(1_000)
        zaehle("Wirklich abmelden?").assertCountEquals(0)
    }

    /** Bis zum Wechsel bleibt die Seite, wie sie war; dann weicht der Knopf "Anmelden". */
    @Test
    fun abgemeldetMitHaken() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        knopf("Abmelden").assertIsNotEnabled()
        knopf(aendern).assertIsNotEnabled()
        m.neuLaden()
        assertEquals("Neu laden wartet auf die Antwort", 1, q.geladen)
        q.dabei("abgemeldet", 1, "vegetarisch")
        q.antworte(ja(""))
        warte(400)
        knopf("Abmelden").assertExists()
        zaehle("Du bist angemeldet").assertCountEquals(1)
        assertEquals(1, haken)
        warte(700)
        knopf("Anmelden").assertIsEnabled()
        zaehle("Du bist angemeldet").assertCountEquals(0)
        zaehle("Du bist abgemeldet.").assertCountEquals(0)
        warte(200)
        ansage("Du bist abgemeldet.").assertCountEquals(1)
        assertNull(m.stand.meldung)
    }

    /** Sie beginnt, waehrend gesendet wird: Der Knopf bleibt bis zum Haken. */
    @Test
    fun beimAbmeldenBeginntDieVeranstaltung() {
        val q = Datenbank(angemeldet)
        zeige(q)
        abmelden()
        jetzt = Zeit.datum("2026-11-06T18:00:00Z")!!
        q.dabei("abgemeldet")
        q.antworte(ja(""))
        warte(400)
        knopf("Abmelden").assertExists()
        warte(700)
        compose.onAllNodes(hasText("Abmelden")).assertCountEquals(0)
    }

    @Test
    fun abmeldenNeinStehtAmKnopf() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        q.antworte(nein("Die Stunden sind schon bestätigt."))
        warte(1_500)
        zaehle("Die Stunden sind schon bestätigt.").assertCountEquals(1)
        knopf("Abmelden").assertIsEnabled()
        knopf(aendern).assertIsEnabled()
        m.neuLaden()
        warte(1_000)
        zaehle("Die Stunden sind schon bestätigt.").assertCountEquals(0)
    }

    /** Wer wartet, bekommt beim Zurueckkommen den neuen Stand. Ein Nein hat er da noch nicht gelesen. */
    @Test
    fun abmeldenNeinUeberstehtDasZurueckkommen() {
        val q = Datenbank(wartend)
        zeige(q)
        abmelden()
        q.antworte(nein("Die Veranstaltung hat schon begonnen."))
        warte(1_500)
        val geladen = q.geladen
        drehen()
        zaehle("Die Veranstaltung hat schon begonnen.").assertCountEquals(1)
        assertEquals("neu geladen wird trotzdem", geladen + 1, q.geladen)
        q.dabei("abgemeldet")
        drehen()
        zaehle("Die Veranstaltung hat schon begonnen.").assertCountEquals(0)
    }

    @Test
    fun abmeldenOhneAntwortAberAngekommen() {
        val q = Datenbank(angemeldet)
        zeige(q)
        abmelden()
        q.dabei("abgemeldet")
        q.antworte(ohneAntwort)
        warte(400)
        knopf("Abmelden").assertExists()
        warte(700)
        knopf("Anmelden").assertExists()
        zaehle("Keine Antwort").assertCountEquals(0)
    }

    /** Der Name bleibt, und erst das Nein im zweiten Anlauf zeigt, dass der erste ankam. */
    @Test
    fun abmeldenOhneAntwortUndNochEinmal() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        q.antworte(ohneAntwort)
        warte(1_500)
        zaehle(VereinLogik.ABMELDEN_OFFEN).assertCountEquals(1)
        zaehle(ERNEUT_VERSUCHEN).assertCountEquals(0)
        zaehle("Du bist angemeldet").assertCountEquals(1)
        // Das Neuladen von davor wird erst fertig, waehrend schon wieder gesendet wird.
        q.dabei("abgemeldet")
        val langsam = CompletableDeferred<Unit>().also { q.wartet = it }
        m.neuLaden()
        abmelden()
        q.wartet = null
        compose.runOnUiThread { langsam.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        zaehle("Du bist abgemeldet.").assertCountEquals(0)
        ansage("Du bist abgemeldet.").assertCountEquals(0)
        q.antworte(nein("Du bist nicht angemeldet."))
        warte(400)
        assertEquals(1, haken)
        warte(700)
        knopf("Anmelden").assertExists()
        zaehle("nicht angemeldet").assertCountEquals(0)
    }

    /** Bestaetigt die Datenbank danach eine Aenderung, ist das Abmelden erledigt: Ein spaeteres war jemand anderes. */
    @Test
    fun abmeldenOhneAntwortUndDannGeaendert() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        q.antworte(ohneAntwort)
        warte(1_500)
        oeffne(aendern)
        bemerke("vegan")
        tippe(speichern)
        q.dabei("angemeldet", 1, "vegan")
        q.antworte(ja("angemeldet"))
        warte(2_000)
        blattOffen(false)
        zaehle("Keine Antwort").assertCountEquals(0)
        q.dabei("abgemeldet")
        m.neuLaden()
        warte(1_000)
        ansage("Du bist abgemeldet.").assertCountEquals(1)
        assertNull(m.stand.meldung)
    }

    /** Neu geladen, bevor der Grund zu lesen war: Nach der naechsten Anmeldung steht er trotzdem nicht mehr da. */
    @Test
    fun abmeldenOhneAntwortUndWiederAngemeldet() {
        val q = Datenbank(angemeldet.copy(gebuehrCent = 1800))
        val m = zeige(q)
        abmelden("Abmelden (bis 30.10. kostenlos)")
        q.antworte(ohneAntwort)
        q.dabei("abgemeldet")
        m.neuLaden()
        warte(1_000)
        zaehle("Du bist abgemeldet.").assertCountEquals(1)
        oeffne("Anmelden")
        tippe(absenden)
        q.dabei("angemeldet")
        q.antworte(ja("angemeldet"))
        warte(4_000)
        knopf("Abmelden").assertIsEnabled()
        zaehle("Keine Antwort").assertCountEquals(0)
    }

    /** Der volle Termin hat nach dem Abmelden wieder Platz, aber die Seite laedt nicht: Sie rechnet nicht mit alten Zahlen. */
    @Test
    fun abgemeldetVomVollenTerminOhneNachladen() {
        val q = Datenbank(angemeldet.copy(personen = 80, gebuehrCent = 1800))
        zeige(q)
        abmelden("Abmelden (bis 30.10. kostenlos)")
        q.ladbar = false
        q.antworte(ja(""))
        warte(1_500)
        zaehle("Warteliste").assertCountEquals(0)
        zaehle("nachrückst").assertCountEquals(0)
        oeffne("Anmelden")
        zaehle("Warteliste").assertCountEquals(0)
        zaehle("nachrückst").assertCountEquals(0)
        tippe(absenden)
        q.antworte(ja("wartend"))
        warte(1_000)
        zaehle("Für dich war kein Platz mehr frei. Du stehst auf der Warteliste.").assertCountEquals(1)
    }

    private fun zeigeImFenster(q: Datenbank, breite: Int, hoehe: Int, schrift: Float) {
        val m = modell(q)
        gezeigt = {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale = schrift)) {
                Box(Modifier.size(breite.dp, hoehe.dp)) {
                    VeranstaltungSeite(m, { jetzt }, zurueck = {}, mitglied = true, nurMitglieder = {})
                }
            }
        }
        compose.mainClock.autoAdvance = true
        setzeInhalt()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    /** Am Ende der Seite ist der Knopf zu sehen. */
    private fun amEndeZuSehen(name: String, fenster: String) {
        compose.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 10_000f) }
        compose.waitForIdle()
        warte(1_000)
        val hoch = knopf(name).fetchSemanticsNode().boundsInRoot.height / compose.density.density
        assertTrue("$name, $fenster: $hoch dp", hoch >= 48f)
    }

    /** Wenig Platz und grosse Schrift: Der Grund drueckt den Knopf nicht weg. */
    @Test
    fun abmeldenBleibtBeiGrosserSchriftErreichbar() {
        for ((breite, hoehe) in listOf(404 to 232, 320 to 340)) {
            val q = Datenbank(angemeldet)
            zeigeImFenster(q, breite, hoehe, schrift = 2f)
            abmelden()
            q.antworte(ohneAntwort)
            warte(1_500)
            zaehle(VereinLogik.ABMELDEN_OFFEN).assertCountEquals(1)
            amEndeZuSehen("Abmelden", "$breite x $hoehe")
        }
    }

    /** Neben dem Knopf ist dann kein Platz: Preis und Frist stehen darueber. */
    @Test
    fun anmeldenBleibtBeiGrosserSchriftErreichbar() {
        for (schrift in listOf(1.5f, 2f)) for ((breite, hoehe) in listOf(320 to 232, 320 to 340, 404 to 232)) {
            for ((e, name) in listOf(voll to "Auf die Warteliste", mitPreis to "Anmelden")) {
                zeigeImFenster(Datenbank(e), breite, hoehe, schrift)
                amEndeZuSehen(name, "$breite x $hoehe, $schrift")
            }
        }
    }

    /** Auf dem Telefon bleiben Preis und Frist bei normaler Schrift neben dem Knopf, auch neben dem laengsten. */
    @Test
    fun fristStehtNebenDemKnopf() {
        zeigeImFenster(Datenbank(voll.copy(art = "arbeitseinsatz", stunden = 2.0)), 360, 780, schrift = 1f)
        val frist = compose.onNode(hasText("Anmeldeschluss 30.10.", substring = true)).fetchSemanticsNode().boundsInRoot
        val knopf = knopf("Auf die Warteliste").fetchSemanticsNode().boundsInRoot
        assertTrue("$frist $knopf", frist.right <= knopf.left && frist.center.y > knopf.top)
    }

    /** Auch das Nachsehen scheitert: ein Grund, nicht noch eine Karte oben. */
    @Test
    fun abmeldenGanzOhneNetz() {
        val q = Datenbank(angemeldet)
        zeige(q)
        abmelden()
        q.ladbar = false
        q.antworte(ohneAntwort)
        warte(1_500)
        zaehle(VereinLogik.ABMELDEN_OFFEN).assertCountEquals(1)
        zaehle("Keine Verbindung").assertCountEquals(0)
    }

    @Test
    fun beimAbmeldenGedreht() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        drehen()
        knopf("Abmelden").assertIsNotEnabled()
        q.dabei("abgemeldet")
        q.antworte(ja(""))
        warte(100)
        drehen()
        knopf("Anmelden").assertExists()
        assertEquals("Du bist abgemeldet.", m.stand.meldung)
        assertEquals(1, haken)
        assertEquals(1, q.antworten.size)
        // Wieder angemeldet beginnt der Knopf von vorn.
        q.dabei("angemeldet")
        m.neuLaden()
        warte(1_000)
        knopf("Abmelden").assertIsEnabled()
        assertNull("gilt nicht mehr", m.stand.meldung)
    }

    /** Nach dem Kontowechsel ist das Modell abgebaut: Die Antwort von davor aendert nichts mehr. */
    @Test
    fun nachDemKontowechselKommtNichtsMehr() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        abmelden()
        val geladen = q.geladen
        compose.runOnUiThread { speicher.clear() }
        q.antworte(ja(""))
        warte(1_500)
        assertEquals("angemeldet", m.stand.detail?.event?.meinStand)
        assertNull(m.stand.ansage)
        assertEquals(geladen, q.geladen)
        assertEquals(0, haken)
    }

    // ---- Ohne eigenes Zutun -----------------------------------------------------------

    @Test
    fun nachgeruecktUndAusgetragen() {
        val q = Datenbank(wartend)
        val m = zeige(q)
        q.dabei("angemeldet", 2)
        m.neuLaden()
        warte(1_000)
        ansage("Du bist angemeldet.").assertCountEquals(1)
        assertNull(m.stand.meldung)
        q.dabei("abgemeldet")
        m.neuLaden()
        warte(1_000)
        ansage("Du bist abgemeldet.").assertCountEquals(1)
        assertNull("kein gruener Haken fuer etwas, das man nicht selbst getan hat", m.stand.meldung)
    }

    /** Mit der Absage faellt die Leiste weg. Die Karte blendet trotzdem um. */
    @Test
    fun abgesagtBlendetUm() {
        val q = Datenbank(angemeldet)
        val m = zeige(q)
        q.e = angemeldet.copy(stand = "abgesagt")
        m.neuLaden()
        zaehle("Diese Veranstaltung ist abgesagt.").assertCountEquals(1)
        zaehle("Du bist angemeldet").assertCountEquals(1)
        warte(1_000)
        zaehle("Du bist angemeldet").assertCountEquals(0)
    }

    /** Die Seite steht lange offen: Nach dem Neuladen gilt auch die neue Uhrzeit. */
    @Test
    fun anmeldeschlussVergehtBeiOffenerSeite() {
        val m = zeige(Datenbank(angemeldet.copy(gebuehrCent = 1800)))
        jetzt = Zeit.datum("2026-10-31T10:00:00Z")!!
        m.neuLaden()
        warte(1_000)
        tippe("Abmelden")
        warte(1_000)
        zaehle("Der Anmeldeschluss ist vorbei").assertCountEquals(1)
    }
}
