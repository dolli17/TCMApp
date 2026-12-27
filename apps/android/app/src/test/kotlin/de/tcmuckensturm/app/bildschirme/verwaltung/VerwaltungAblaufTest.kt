package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.app.bildschirme.rememberBlatt
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.MitgliederQuelle
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.daten.SerienTermin
import de.tcmuckensturm.app.daten.VerwaltungsQuelle
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Was die Blaetter der Verwaltung nach dem Absenden tun, mit gestellter Uhr. Den Haken selbst prueft BlattTest. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1600dp-xxhdpi")
class VerwaltungAblaufTest {
    /** Wie die Animationsdauer in den Entwickleroptionen. */
    private var tempo = 1f

    @get:Rule val compose = createComposeRule(
        effectContext = object : MotionDurationScale {
            override val scaleFactor get() = tempo
        },
    )

    /** Haelt jedes Schreiben an, bis der Test antwortet. */
    private class Gehalten(val innen: VerwaltungAttrappe) : VerwaltungsQuelle by innen {
        val antworten = mutableListOf<CompletableDeferred<PlatzErgebnis?>>()
        var vorschau: Result<List<SerienTermin>>? = null
        var vorschauWartet: CompletableDeferred<Unit>? = null

        /** null: antworten wie die Attrappe. */
        private suspend fun oder(sonst: suspend () -> PlatzErgebnis): PlatzErgebnis {
            val r = sonst()
            return CompletableDeferred<PlatzErgebnis?>().also { antworten += it }.await() ?: r
        }

        override suspend fun sperre(platzIds: List<String>, tag: String, von: String, bis: String, artCode: String, grund: String, verdraengen: Boolean) =
            oder { innen.sperre(platzIds, tag, von, bis, artCode, grund, verdraengen) }
        override suspend fun vorschau(f: SerienEingabe): Result<List<SerienTermin>> {
            val r = innen.vorschau(f)
            vorschauWartet?.await()
            return vorschau ?: r
        }
        override suspend fun legeSerieAn(f: SerienEingabe, verdraengen: Boolean) = oder { innen.legeSerieAn(f, verdraengen) }
        override suspend fun aendereSerie(id: String, startTime: String, endTime: String, titel: String, validTo: String, verdraengen: Boolean) =
            oder { innen.aendereSerie(id, startTime, endTime, titel, validTo, verdraengen) }
        override suspend fun beendeSerie(id: String) = oder { innen.beendeSerie(id) }
    }

    private var offen by mutableStateOf(true)
    private var zu = 0

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)
    private fun farbe(knopf: String) = knopf(knopf).captureToImage().toPixelMap().let { it[it.width / 2, it.height / 6] }
    private fun knopf(name: String): SemanticsNodeInteraction = compose.onNode(hasText(name) and hasClickAction())

    private fun zeige(melden: (String, Boolean) -> Unit, inhalt: @Composable (Blatt) -> Unit) {
        compose.setContent {
            TcmTheme(dunkel = false) {
                if (offen) {
                    inhalt(
                        rememberBlatt(melden) {
                            zu++
                            offen = false
                        },
                    )
                } else {
                    Text("Dahinter")
                }
            }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun zeige(q: Gehalten, blatt: VerwaltungBlatt): VerwaltungModell {
        val m = VerwaltungModell(q, uhr = { VerwaltungAttrappe.JETZT })
        runBlocking {
            m.ladeIch()
            m.laden()
        }
        zeige({ text, _ -> m.melden(text) }) { VerwaltungBlattInhalt(m, blatt, it) }
        return m
    }

    private fun tippe(knoten: SemanticsNodeInteraction) {
        knoten.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun tippe(name: String) = tippe(knopf(name))

    private fun schreibe(feld: String, text: String) {
        compose.onNode(hasContentDescription(feld)).performTextReplacement(text)
        compose.waitForIdle()
        warte(64)
    }

    private fun Gehalten.antworte(r: PlatzErgebnis? = null) {
        compose.runOnUiThread { antworten.last().complete(r) }
        compose.waitForIdle()
        warte(64)
    }

    // ---- Sperren ---------------------------------------------------------------------

    private fun verdraengen(n: Int) = compose.onAllNodes(hasText(PlaetzeLogik.verdraengenText(n)) and hasClickAction()).onLast().assertExists()

    /** Im Weg liegt etwas: Das ist kein Fehler und kein Erfolg, sondern sofort eine Frage. */
    @Test
    fun sperrenMitBuchungenImWegFragtSofort() {
        val q = Gehalten(VerwaltungAttrappe(sperrKollisionen = 3))
        val m = zeige(q, VerwaltungBlatt.Sperren)
        tippe(compose.onNode(hasContentDescription("Alle Plätze wählen")))
        tippe("Platz 1, 2, 3 und 4 sperren")
        q.antworte()
        compose.onNodeWithText("Doch nicht").assertExists()
        knopf("Platz 1, 2, 3 und 4 sperren").assertIsEnabled()
        tippe(verdraengen(3))
        // Die Frage ist zu, bevor gesendet ist.
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        assertEquals(2, q.antworten.size)
        assertTrue(q.innen.aufrufe.last().endsWith("verdraengen=true"))
        q.antworte()
        warte(400)
        assertEquals(0, zu)
        assertNull("erst mit dem Wechsel", m.meldung)
        warte(200)
        assertEquals(1, zu)
        assertEquals("wer verdraengt ist, sagt der Haken nicht", VerwaltungLogik.gesperrtMeldung(4, 3), m.meldung?.meldung)
    }

    /** Die Zahl gilt der geprueften Eingabe. Aendert sich noch etwas, bevor die Rueckfrage dasteht, wird neu geprueft. */
    @Test
    fun eineSpaeteEingabeNimmtDieRueckfrageWeg() {
        val q = Gehalten(VerwaltungAttrappe(sperrKollisionen = 3))
        zeige(q, VerwaltungBlatt.Sperren)
        tippe(compose.onNode(hasContentDescription("Alle Plätze wählen")))
        tippe(compose.onNode(hasContentDescription("Platz 1")))
        tippe("Platz 2, 3 und 4 sperren")
        val platz1 = compose.onNode(hasContentDescription("Platz 1"))
        compose.runOnUiThread { q.antworten.last().complete(null) }
        platz1.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(200)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        tippe("Platz 1, 2, 3 und 4 sperren")
        q.antworte()
        // Auch die Frage, die noch dasteht, gilt nicht mehr.
        val ja = verdraengen(3)
        platz1.performSemanticsAction(SemanticsActions.OnClick)
        tippe(ja)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        assertEquals(2, q.antworten.size)
    }

    // ---- Serie anlegen --------------------------------------------------------------------

    /** Nach einem Fehler gilt die Vorschau nicht mehr: Vielleicht liegt die eigene Serie schon da. */
    @Test
    fun serieAnlegenOhneAntwortBeginntWiederMitDerVorschau() {
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(1_000)
        val name = VerwaltungLogik.anlegenText(2, 0)
        tippe(name)
        assertEquals(1, q.antworten.size)
        q.antworte(PlatzErgebnis(false, KEIN_NETZ, ohneAntwort = true))
        warte(1_500)
        compose.onNodeWithText("Die Serie ist vielleicht schon angelegt.", substring = true).assertExists()
        compose.onNodeWithText(ERNEUT_VERSUCHEN).assertDoesNotExist()
        compose.onNodeWithText(name).assertDoesNotExist()
        knopf("Vorschau").assertIsEnabled()
        tippe("Vorschau")
        warte(1_000)
        assertEquals("nur geprueft", 1, q.antworten.size)
        knopf(name).assertIsEnabled()
    }

    /** Die Vorschau aendert nichts und darf beliebig oft kommen. */
    @Test
    fun vorschauOhneAntwortDarfManWiederholen() {
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.failure(Meldung(KEIN_NETZ, ohneAntwort = true))
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(1_500)
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        tippe(ERNEUT_VERSUCHEN)
        warte(1_000)
        knopf(VerwaltungLogik.anlegenText(2, 0)).assertIsEnabled()
        assertEquals(0, zu)
    }

    /** Aus "Vorschau" wird "2 Termine anlegen": Ein Doppeltipp galt noch der Vorschau. */
    @Test
    fun doppeltippAufVorschauLegtNichtsAn() {
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(200)
        val anlegen = knopf(VerwaltungLogik.anlegenText(2, 0))
        anlegen.performTouchInput { click() }
        tippe(anlegen)
        warte(1_000)
        assertEquals("nichts angelegt", 0, q.antworten.size)
        anlegen.assertIsEnabled()
        tippe(anlegen)
        assertEquals(1, q.antworten.size)
    }

    /** Die Vorschau ist da, der Knopf heisst aber noch kurz "Erneut versuchen": Ein Druck darauf legt nichts an. */
    @Test
    fun druckAufErneutVersuchenLegtNichtsAn() {
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.failure(Meldung(KEIN_NETZ, ohneAntwort = true))
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(1_500)
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        val erneut = knopf(ERNEUT_VERSUCHEN)
        erneut.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(32)
        compose.onNodeWithText("Vorschau").assertExists()
        erneut.performTouchInput { down(center) }
        compose.waitForIdle()
        warte(1_000)
        val anlegen = knopf(VerwaltungLogik.anlegenText(2, 0))
        anlegen.performTouchInput { up() }
        compose.waitForIdle()
        warte(100)
        assertEquals("nichts angelegt", 0, q.antworten.size)
        tippe(anlegen)
        assertEquals(1, q.antworten.size)
    }

    /** Mit gedehnten Animationen blendet der alte Name laenger aus. Solange er dasteht, legt auch ein neuer Tipp nichts an. */
    @Test
    fun solangeDerAlteNameDastehtLegtEinTippNichtsAn() {
        tempo = 10f
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.failure(Meldung(KEIN_NETZ, ohneAntwort = true))
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(10_000)
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        val knopf = knopf(ERNEUT_VERSUCHEN)
        knopf.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(600)
        knopf(ERNEUT_VERSUCHEN).performTouchInput { click() }
        compose.waitForIdle()
        warte(100)
        assertEquals("nichts angelegt", 0, q.antworten.size)
        warte(3_000)
        tippe(knopf(VerwaltungLogik.anlegenText(2, 0)))
        assertEquals(1, q.antworten.size)
    }

    /** TCM-157: Wer schon drueckt, solange die Vorschau laedt, hat sie noch nicht gesehen. */
    @Test
    fun druckWaehrendDerVorschauLegtNichtsAn() {
        val q = Gehalten(VerwaltungAttrappe())
        val wartet = CompletableDeferred<Unit>()
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        q.vorschauWartet = wartet
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        knopf("Vorschau").performTouchInput { down(center) }
        compose.waitForIdle()
        compose.runOnUiThread { wartet.complete(Unit) }
        compose.waitForIdle()
        warte(1_000)
        val anlegen = knopf(VerwaltungLogik.anlegenText(2, 0)).assertIsEnabled()
        anlegen.performTouchInput { up() }
        compose.waitForIdle()
        warte(100)
        assertEquals("nichts angelegt", 0, q.antworten.size)
        anlegen.performTouchInput { click() }
        compose.waitForIdle()
        warte(100)
        assertEquals("der naechste Tipp zaehlt", 1, q.antworten.size)
    }

    // ---- Serie aendern und beenden -----------------------------------------------------------

    /** Zwei Knoepfe, ein Vorgang: Der rote zeigt sein Ergebnis selbst, der andere wartet. */
    @Test
    fun serieBeendenZeigtDasErgebnisAmRotenKnopf() {
        val q = Gehalten(VerwaltungAttrappe())
        val m = zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        schreibe("Titel", "Training Herren 50")
        val blau = farbe("Änderung speichern")
        tippe("Änderung speichern")
        knopf("Serie beenden").assertIsNotEnabled()
        // Bis der Grund zu lesen ist, sendet keiner der beiden. Sonst ginge die Rueckfrage des anderen ins Leere.
        q.antworte(PlatzErgebnis(false, KEIN_NETZ, ohneAntwort = true))
        knopf("Serie beenden").assertIsNotEnabled()
        warte(1_500)
        val gespeichert = "Die Änderung ist vielleicht schon gespeichert."
        compose.onNodeWithText(gespeichert, substring = true).assertExists()
        knopf("Serie beenden").assertIsEnabled()
        knopf("Änderung speichern").assertIsEnabled()

        tippe("Serie beenden")
        tippe("7 Termine absagen")
        // Sein Grund gilt nicht fuer den anderen Knopf.
        compose.onNodeWithText(gespeichert, substring = true).assertDoesNotExist()
        warte(300)
        assertEquals(2, q.antworten.size)
        assertEquals("er wartet, ist aber nicht abgeschaltet", blau, farbe("Änderung speichern"))
        knopf("Serie beenden").assertIsNotEnabled()
        knopf("Änderung speichern").assertIsNotEnabled()
        tippe(knopf("Änderung speichern"))
        assertEquals(2, q.antworten.size)
        q.antworte()
        warte(600)
        assertEquals(1, zu)
        assertEquals(VerwaltungLogik.serieBeendetMeldung(7), m.meldung?.meldung)
    }

    /** Ist die Serie laengst beendet und die Liste veraltet, legte das alte Ende die abgesagten Termine wieder an. */
    @Test
    fun dasEndeGehtNurMitWennEsJemandGeaendertHat() {
        val a = VerwaltungAttrappe()
        val q = Gehalten(a)
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        schreibe("Titel", "Training Herren 50")
        tippe("Änderung speichern")
        assertEquals("aendern s1 18:30-20:00 bis ", a.aufrufe.last())
        q.antworte(PlatzErgebnis(false, "Dazu fehlt dir die Berechtigung."))
        warte(1_500)
        neuesEnde()
        tippe("Änderung speichern")
        assertEquals("aendern s1 18:30-20:00 bis 10.12.2026", a.aufrufe.last())
    }

    /** Ein Ende, das schon vor dem Beenden gewaehlt war, legte die abgesagten Termine wieder an. */
    @Test
    fun istDieSerieVielleichtBeendetSpeichertDasBlattNichtsMehr() {
        val q = Gehalten(VerwaltungAttrappe())
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        neuesEnde()
        tippe("Serie beenden")
        tippe("7 Termine absagen")
        q.antworte(PlatzErgebnis(false, KEIN_NETZ, ohneAntwort = true))
        warte(1_500)
        val beendet = "Die Serie ist vielleicht schon beendet."
        compose.onNodeWithText(beendet, substring = true).assertExists()
        // Zum Beenden gehoert keine Eingabe, also nimmt auch keine den Grund weg.
        schreibe("Titel", "Training Herren 60")
        warte(500)
        compose.onNodeWithText(beendet, substring = true).assertExists()
        knopf("Änderung speichern").assertIsNotEnabled()
        tippe("Änderung speichern")
        assertEquals(1, q.antworten.size)

        // Eine Absage danach sagt nichts darueber, ob der erste Versuch ankam.
        tippe("Serie beenden")
        tippe("7 Termine absagen")
        q.antworte(PlatzErgebnis(false, "Dazu fehlt dir die Berechtigung."))
        warte(1_500)
        tippe("Änderung speichern")
        assertEquals(2, q.antworten.size)
    }

    /** Beide Rueckfragen offen, weil der rote Knopf noch vor dem naechsten Bild einen Tipp bekam. */
    @Test
    fun mitDemBeendenGiltDieFrageNachDemVerdraengenNichtMehr() {
        val q = Gehalten(VerwaltungAttrappe())
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        neuesEnde()
        val rot = knopf("Serie beenden")
        knopf("Änderung speichern").performSemanticsAction(SemanticsActions.OnClick)
        tippe(rot)
        val absagen = knopf("7 Termine absagen").assertExists()
        q.antworte(PlatzErgebnis(false, "2 Buchungen liegen im gewählten Zeitraum.", kollisionen = 2))
        verdraengen(2)
        tippe(absagen)
        assertEquals("beendeSerie laeuft", 2, q.antworten.size)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
    }

    private fun neuesEnde(tag: Int = 10) {
        tippe(compose.onNode(hasContentDescription("Läuft bis, ", substring = true)))
        tippe(compose.onNode(hasText("December $tag", substring = true) and hasClickAction()))
        tippe("Übernehmen")
    }

    /** Ein neues Ende geht hinaus, und die Antwort fehlt. */
    private fun endeOhneAntwort(a: VerwaltungAttrappe): Gehalten {
        val q = Gehalten(a)
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        neuesEnde()
        tippe("Änderung speichern")
        q.antworte(PlatzErgebnis(false, KEIN_NETZ, ohneAntwort = true))
        warte(1_500)
        assertEquals("aendern s1 18:30-20:00 bis 10.12.2026", a.aufrufe.last())
        return q
    }

    /** Vielleicht gilt das neue Ende schon. Ohne Angabe bliebe es dabei, und der Haken stuende trotzdem da. */
    @Test
    fun nachFehlenderAntwortGehtDasAlteEndeAusdruecklichMit() {
        val a = VerwaltungAttrappe()
        val q = endeOhneAntwort(a)
        a.ersteSerie { copy(gueltigBis = "2026-12-10") }
        neuesEnde(15)
        schreibe("Titel", "Training Herren 50")
        tippe("Änderung speichern")
        assertEquals("aendern s1 18:30-20:00 bis 15.12.2026", a.aufrufe.last())
        q.antworte()
        warte(600)
        assertEquals(1, zu)
    }

    /** Alles steht wieder wie beim Oeffnen, aber vielleicht nicht in der Datenbank: Auch das laesst sich speichern. */
    @Test
    fun nachFehlenderAntwortLaesstSichAuchDasAlteSpeichern() {
        val a = VerwaltungAttrappe()
        val q = endeOhneAntwort(a)
        neuesEnde(15)
        tippe("Änderung speichern")
        assertEquals("aendern s1 18:30-20:00 bis 15.12.2026", a.aufrufe.last())
        assertEquals(2, q.antworten.size)
    }

    /** Dabei lebt eine Serie nicht wieder auf, die inzwischen jemand anderes beendet hat. */
    @Test
    fun hatJemandAnderesDieSerieBeendetKommtDasAlteEndeNichtZurueck() {
        val a = VerwaltungAttrappe()
        val q = endeOhneAntwort(a)
        neuesEnde(15)
        // Ohne den Stand von jetzt laesst sich das nicht sagen.
        a.fehler = KEIN_NETZ
        tippe("Änderung speichern")
        warte(1_500)
        compose.onNodeWithText("Die Änderung ist vielleicht schon gespeichert.", substring = true).assertExists()
        a.fehler = null
        a.ersteSerie { copy(gueltigBis = "2026-10-28", kuenftige = 0) }
        tippe("Änderung speichern")
        warte(1_500)
        compose.onNodeWithText(VerwaltungLogik.SERIE_ANDERES_ENDE).assertExists()
        assertEquals(1, q.antworten.size)
        assertEquals(0, zu)
    }

    /** Nur der Titel ist neu, und die Rueckfrage nach dem Verdraengen steht offen. */
    private fun titelMitRueckfrage(a: VerwaltungAttrappe): Gehalten {
        val q = Gehalten(a)
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        schreibe("Titel", "Training Herren 50")
        titelNochmal(q)
        return q
    }

    private fun titelNochmal(q: Gehalten) {
        tippe("Änderung speichern")
        assertEquals("aendern s1 18:30-20:00 bis ", q.innen.aufrufe.last())
        q.antworte(PlatzErgebnis(false, "2 Buchungen liegen im gewählten Zeitraum.", kollisionen = 2))
    }

    /** Verlaengert jemand die Serie gleich danach, gaelte ohne Angabe das spaetere Ende, und auch dort wuerde verdraengt. */
    @Test
    fun verdraengtWirdHoechstensBisZumBestaetigtenEnde() {
        val a = VerwaltungAttrappe()
        val q = titelMitRueckfrage(a)
        tippe(verdraengen(2))
        assertEquals("aendern s1 18:30-20:00 bis 15.12.2026", a.aufrufe.last())
        q.antworte()
        warte(600)
        assertEquals(1, zu)
    }

    /** Die Rueckfrage zaehlte nur die Buchungen bis zum alten Ende. */
    @Test
    fun hatJemandDieSerieVerlaengertGiltDieBestaetigungNicht() {
        val a = VerwaltungAttrappe()
        val q = titelMitRueckfrage(a)
        a.ersteSerie { copy(gueltigBis = "2027-06-15", kuenftige = 33) }
        tippe(verdraengen(2))
        warte(1_500)
        compose.onNodeWithText(VerwaltungLogik.SERIE_ANDERES_ENDE).assertExists()
        assertEquals(1, q.antworten.size)
        assertEquals(0, zu)
        // Der naechste Versuch fragt neu. Ohne den Stand von jetzt geht wieder nichts hinaus.
        titelNochmal(q)
        a.fehler = KEIN_NETZ
        tippe(verdraengen(2))
        warte(1_500)
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        assertEquals(2, q.antworten.size)
    }

    /** Oeffnet, was `m.blatt` nennt, wie die Seite. */
    private fun zeigeSerien(q: Gehalten): VerwaltungModell {
        val m = VerwaltungModell(q, uhr = { VerwaltungAttrappe.JETZT })
        runBlocking { m.laden() }
        compose.setContent {
            TcmTheme(dunkel = false) {
                m.blatt?.let { b -> key(b) { VerwaltungBlattInhalt(m, b, rememberBlatt({ text, _ -> m.melden(text) }) { m.blatt = null }) } }
            }
        }
        compose.mainClock.autoAdvance = false
        return m
    }

    private fun VerwaltungModell.oeffneErsteSerie() {
        compose.runOnUiThread { blatt = VerwaltungBlatt.SerieAendern(stand!!.serien.first()) }
        compose.waitForIdle()
        warte(64)
    }

    /** Die Liste laedt nach dem Haken noch: Auf ihrem alten Stand schriebe das naechste Speichern den alten Titel zurueck. */
    @Test
    fun gleichWiederGeoeffnetWartetDieSerieAufDenNeuenStand() {
        val a = VerwaltungAttrappe()
        val q = Gehalten(a)
        val m = zeigeSerien(q)
        m.oeffneErsteSerie()
        schreibe("Titel", "Training Herren 50")
        val halten = CompletableDeferred<Unit>().also { a.ladenHalten = it }
        a.ersteSerie { copy(titel = "Training Herren 50") }
        tippe("Änderung speichern")
        q.antworte()
        warte(700)
        assertEquals(null, m.blatt)

        m.oeffneErsteSerie()
        compose.onNode(hasContentDescription("Titel")).assertDoesNotExist()
        knopf("Änderung speichern").assertIsNotEnabled()

        // Ohne neuen Stand beginnt das Formular auch dann nicht, wenn das Laden scheitert.
        a.fehler = KEIN_NETZ
        halten.complete(Unit)
        compose.waitForIdle()
        warte(64)
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        compose.onNode(hasContentDescription("Titel")).assertDoesNotExist()
        a.fehler = null
        tippe("Noch einmal")
        compose.onNode(hasContentDescription("Titel")).assertTextContains("Training Herren 50")
        // Steht es einmal da, bleibt es auch, wenn dahinter neu geladen wird.
        schreibe("Titel", "Training Herren 60")
        runBlocking { m.laden() }
        warte(64)
        compose.onNode(hasContentDescription("Titel")).assertTextContains("Training Herren 60")
    }

    @Test
    fun gleichWiederGeoeffnetWartetDieStaffelAufDenNeuenStand() {
        val q = MitgliederAttrappe()
        val m = BeitragsartenModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { StaffelBlatt(m, m.stand!!.first(), it) }
        schreibe("Anteil in Prozent, Zeile 1", "40")
        val halten = CompletableDeferred<Unit>().also { q.ladenHalten = it }
        q.arten = q.arten.map { a -> if (a.id != m.stand!!.first().id) a else a.copy(staffel = MitgliederAttrappe.staffel(40)) }
        tippe("Speichern")
        warte(700)
        assertEquals(1, zu)

        offen = true
        compose.waitForIdle()
        warte(64)
        compose.onNode(hasContentDescription("Anteil in Prozent, Zeile 1")).assertDoesNotExist()
        halten.complete(Unit)
        compose.waitForIdle()
        warte(64)
        compose.onNode(hasContentDescription("Anteil in Prozent, Zeile 1")).assertTextContains("40")
    }

    /** Wie beim Sperren: Die Zahl gilt der geprueften Eingabe. */
    @Test
    fun eineSpaeteEingabeNimmtAuchBeiDerSerieDieRueckfrageWeg() {
        val q = Gehalten(VerwaltungAttrappe())
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        schreibe("Titel", "Training Herren 50")
        tippe("Änderung speichern")
        val titel = compose.onNode(hasContentDescription("Titel"))
        val belegt = PlatzErgebnis(false, "2 Buchungen liegen im gewählten Zeitraum.", kollisionen = 2)
        compose.runOnUiThread { q.antworten.last().complete(belegt) }
        titel.performTextReplacement("Training Herren 60")
        compose.waitForIdle()
        warte(200)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        tippe("Änderung speichern")
        q.antworte(belegt)
        val ja = verdraengen(2)
        titel.performTextReplacement("Training Herren 70")
        tippe(ja)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        assertEquals(2, q.antworten.size)
    }

    /** Auch nicht ueber TalkBack oder die Tastatur, an der Sperre fuer Finger vorbei. */
    @Test
    fun beimSendenOeffnetSichKeinKalender() {
        val q = Gehalten(VerwaltungAttrappe())
        zeige(q, VerwaltungBlatt.SerieAendern(VerwaltungAttrappe.SERIEN.first()))
        schreibe("Titel", "Training Herren 50")
        tippe("Änderung speichern")
        val felder = listOf("Läuft bis", "Von").map { compose.onNode(hasContentDescription("$it, ", substring = true)) }
        for (feld in felder) {
            tippe(feld)
            compose.onNodeWithText("Übernehmen").assertDoesNotExist()
        }
        q.antworte(PlatzErgebnis(false, "Dazu fehlt dir die Berechtigung."))
        warte(1_500)
        tippe(felder.first())
        compose.onNodeWithText("Übernehmen").assertExists()
    }

    @Test
    fun beimSendenOeffnetSichKeinMonat() {
        val q = MitgliederAttrappe(schreibfehler = "Dazu fehlt dir die Berechtigung.")
        val m = BeitragsartenModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { StaffelBlatt(m, m.stand!!.first(), it) }
        schreibe("Anteil in Prozent, Zeile 1", "40")
        val halten = CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        tippe("Speichern")
        val monat = compose.onNode(hasContentDescription("bis Monat"))
        tippe(monat)
        compose.onNodeWithText("März").assertDoesNotExist()
        halten.complete(Unit)
        compose.waitForIdle()
        warte(1_500)
        tippe(monat)
        compose.onNodeWithText("März").assertExists()
    }

    // ---- Zahlung zuruecknehmen --------------------------------------------------------------

    private fun zeigeForderung(quelle: MitgliederQuelle): ForderungModell {
        val m = ForderungModell(quelle, "f-1")
        runBlocking { m.laden() }
        compose.setContent {
            var gemeint by remember { mutableStateOf<Ruecknahme?>(null) }
            TcmTheme(dunkel = false) {
                Column {
                    ForderungAnsicht(m, VerwaltungWege()) { gemeint = it }
                    gemeint?.let { ZuruecknehmenBlatt(m, it, rememberBlatt(m::melden) { zu++ }) }
                }
            }
        }
        compose.mainClock.autoAdvance = false
        return m
    }

    /** Zwischen dem Tipp und dem ersten Bild des Blatts kommt eine andere Buchung an: Gemeint war die, die dastand. */
    @Test
    fun zurueckGehtDieZahlungDieBeimTippDastand() {
        val q = MitgliederAttrappe()
        val m = zeigeForderung(q)
        knopf("Zahlung zurücknehmen").performSemanticsAction(SemanticsActions.OnClick)
        q.zahlungsNachtrag = "-neu"
        compose.runOnUiThread { runBlocking { m.laden() } }
        assertEquals("z-f-1-neu", m.stand?.ruecknehmbareZahlungId)
        compose.waitForIdle()
        warte(64)
        schreibe("Grund", "Doppelt")
        tippe(compose.onAllNodes(hasText("Zahlung zurücknehmen") and hasClickAction()).onLast())
        assertEquals(listOf("zuruecknehmen f-1 z-f-1 Doppelt"), q.aufrufe)
    }

    /** Ohne Kennung naehme die Datenbank irgendeine Zahlung zurueck. */
    @Test
    fun ohneKennungLaesstSichNichtsZuruecknehmen() {
        val q = MitgliederAttrappe()
        zeigeForderung(object : MitgliederQuelle by q {
            override suspend fun forderung(id: String) = q.forderung(id).copy(ruecknehmbareZahlungId = null)
        })
        knopf("Zahlung zurücknehmen").assertDoesNotExist()
    }

    // ---- Neue Fassung -----------------------------------------------------------------------

    private fun fassung(q: MitgliederAttrappe): RechtstexteModell {
        val m = RechtstexteModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { b -> FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, b) }
        schreibe("Titel", "Satzung 2027")
        veroeffentliche()
        return m
    }

    private fun veroeffentliche() {
        tippe("Veröffentlichen")
        bestaetige()
    }

    /** In der Rueckfrage, die denselben Namen hat wie der Knopf. */
    private fun bestaetige() {
        tippe(compose.onAllNodes(hasText("Veröffentlichen") and hasClickAction()).onLast())
        warte(1_500)
    }

    private fun ankommen(q: MitgliederAttrappe) {
        val vorher = q.fassungen.first { it.code == "satzung" }
        q.fassungen = q.fassungen + vorher.copy(id = "r-neu", titel = "Satzung 2027", fassung = vorher.fassung + 1)
    }

    /** Eine zweite Fassung mit demselben Text darf nicht entstehen: Der naechste Versuch sieht zuerst nach. */
    @Test
    fun neueFassungOhneAntwortSiehtZuerstNach() {
        val q = MitgliederAttrappe(schreibfehler = KEIN_NETZ)
        q.ohneAntwort = true
        val m = fassung(q)
        assertEquals(1, q.aufrufe.size)
        compose.onNodeWithText(MitgliederLogik.FASSUNG_OFFEN).assertExists()
        assertEquals(0, zu)

        // Sie war doch angekommen.
        ankommen(q)
        veroeffentliche()
        assertEquals("nichts noch einmal gesendet", 1, q.aufrufe.size)
        assertEquals(1, zu)
        compose.waitForIdle()
        assertTrue(m.stand!!.first { it.code == "satzung" }.aktiv?.titel == "Satzung 2027")
    }

    /** Android beendet die App, waehrend die Antwort aussteht. Die Eingaben kommen wieder, also auch das Wissen um den Versuch. */
    @Test
    fun neueFassungSiehtAuchNachDemProzessendeZuerstNach() {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(object : MitgliederQuelle by q {
            override suspend fun rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String): Schreibergebnis<Unit> {
                q.rechtstextAnlegen(code, titel, text, giltFuer)
                awaitCancellation()
            }
        })
        runBlocking { m.laden() }
        val gruppe = m.stand!!.first { it.code == "satzung" }
        val neustart = StateRestorationTester(compose)
        var halter by mutableStateOf(Halter())
        neustart.setContent {
            CompositionLocalProvider(LocalViewModelStoreOwner provides halter) {
                TcmTheme(dunkel = false) { FassungBlatt(m, gruppe, FassungArt.NEU, rememberBlatt(m::melden) { zu++ }) }
            }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        schreibe("Titel", "Satzung 2027")
        veroeffentliche()
        assertEquals(1, q.aufrufe.size)

        ankommen(q)
        compose.mainClock.autoAdvance = true
        halter = Halter()
        neustart.emulateSavedInstanceStateRestore()
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        compose.onNode(hasContentDescription("Titel")).assertTextContains("Satzung 2027")
        veroeffentliche()
        assertEquals(1, q.aufrufe.size)
        assertEquals(1, zu)
    }

    private class Halter : ViewModelStoreOwner {
        override val viewModelStore = ViewModelStore()
    }

    /** Sie steht nicht da: Dann geht sie nach der Rueckfrage noch einmal hinaus. */
    @Test
    fun neueFassungNichtAngekommenGehtNochEinmalHinaus() {
        val q = MitgliederAttrappe(schreibfehler = KEIN_NETZ)
        q.ohneAntwort = true
        fassung(q)
        tippe("Veröffentlichen")
        compose.onNodeWithText("Neue Fassung veröffentlichen?").assertExists()
        assertEquals(1, q.aufrufe.size)
        bestaetige()
        assertEquals(2, q.aufrufe.size)
        assertEquals(0, zu)
    }

    /** Der erste Versuch kommt erst an, waehrend die Rueckfrage zum zweiten offen ist: Nachgesehen wird danach. */
    @Test
    fun neueFassungKommtWaehrendDerRueckfrageAn() {
        val q = MitgliederAttrappe(schreibfehler = KEIN_NETZ)
        q.ohneAntwort = true
        fassung(q)
        tippe("Veröffentlichen")
        compose.onNodeWithText("Neue Fassung veröffentlichen?").assertExists()
        ankommen(q)
        bestaetige()
        assertEquals("keine zweite Fassung", 1, q.aufrufe.size)
        assertEquals(1, zu)
    }

    /** Weder Antwort noch neuer Stand, das Blatt geht zu und wieder auf: Auch dann sieht der naechste Versuch zuerst nach. */
    @Test
    fun neueFassungSiehtAuchImNeuenBlattZuerstNach() {
        val q = MitgliederAttrappe(schreibfehler = KEIN_NETZ)
        q.ohneAntwort = true
        val m = RechtstexteModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { b -> FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, b) }
        schreibe("Titel", "Satzung 2027")
        val halten = CompletableDeferred<Unit>().also { q.schreibenHalten = it }
        veroeffentliche()
        q.ladefehler = KEIN_NETZ
        halten.complete(Unit)
        compose.waitForIdle()
        warte(1_500)
        compose.onNodeWithText(MitgliederLogik.FASSUNG_OFFEN).assertExists()
        assertEquals(1, q.aufrufe.size)
        tippe(compose.onNode(hasContentDescription("Schließen")))
        tippe("Verwerfen")
        warte(500)
        assertEquals(1, zu)

        offen = true
        compose.waitForIdle()
        warte(64)
        schreibe("Titel", "Satzung 2027")
        veroeffentliche()
        // Der Stand ist unbekannt: Es wird nichts gesendet.
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        assertEquals(1, q.aufrufe.size)

        q.ladefehler = null
        ankommen(q)
        veroeffentliche()
        assertEquals("keine zweite Fassung", 1, q.aufrufe.size)
        assertEquals(2, zu)
    }

    /** Zwischen Rueckfrage und Senden gilt eine andere Fassung: Erst die naechste Rueckfrage nennt sie, dann geht es. */
    @Test
    fun neueFassungNenntWasSieErsetzt() {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { b -> FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, b) }
        val vorher = q.fassungen.filter { it.code == "satzung" }.maxOf { it.fassung }
        schreibe("Titel", "Satzung 2027")
        tippe("Veröffentlichen")
        compose.onNodeWithText("Sie ersetzt sofort Fassung $vorher.").assertExists()
        ankommen(q)
        q.fassungen = q.fassungen.map { if (it.id == "r-neu") it.copy(titel = "Von jemand anderem") else it }
        // Auch wenn dahinter neu geladen wird, gilt die Frage weiter dem, was sie nennt.
        runBlocking { m.laden() }
        warte(64)
        compose.onNodeWithText("Sie ersetzt sofort Fassung $vorher.").assertExists()
        bestaetige()
        compose.onNodeWithText(MitgliederLogik.fassungNeuer(vorher + 1)).assertExists()
        assertEquals(0, q.aufrufe.size)
        tippe("Veröffentlichen")
        compose.onNodeWithText("Sie ersetzt sofort Fassung ${vorher + 1}.").assertExists()
        bestaetige()
        assertEquals(1, q.aufrufe.size)
        assertEquals(1, zu)
    }

    /** Der Tipp auf den Knopf kommt vor dem naechsten Bild: Abgeschickt wird trotzdem, was im Feld steht. */
    @Test
    fun derLetzteBuchstabeKommtMitBeimBearbeiten() {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q)
        runBlocking { m.laden() }
        zeige(m::melden) { b -> FassungBlatt(m, m.stand!!.first { it.code == "datenschutz" }, FassungArt.BEARBEITEN, b) }
        schreibe("Titel", "Datenschut")
        compose.onNode(hasContentDescription("Titel")).performTextReplacement("Datenschutz neu")
        tippe("Speichern")
        assertEquals("aendern r-datenschutz-1 1 Datenschutz neu", q.aufrufe.single())
    }

    /** Dasselbe bei der Serie: Eine Eingabe nach der Vorschau macht sie sofort ungueltig, nicht erst mit dem naechsten Bild. */
    @Test
    fun eineSpaeteEingabeLegtOhneVorschauNichtsAn() {
        val q = Gehalten(VerwaltungAttrappe())
        q.vorschau = Result.success(VerwaltungAttrappe.TERMINE.filter { it.belegungId == null })
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        tippe("Vorschau")
        warte(1_000)
        val anlegen = knopf(VerwaltungLogik.anlegenText(2, 0)).assertIsEnabled()
        compose.onNode(hasContentDescription("Titel")).performTextReplacement("Training")
        tippe(anlegen)
        warte(1_000)
        assertEquals(0, q.antworten.size)
        knopf(VerwaltungLogik.anlegenText(2, 0)).assertIsEnabled()
    }

    /** Die Rueckfrage zur Serie gilt ihrer Vorschau: Eine spaete Eingabe nimmt beide weg, auch fuer die naechste Vorschau. */
    @Test
    fun eineSpaeteEingabeNimmtDieRueckfrageZurSerieWeg() {
        val q = Gehalten(VerwaltungAttrappe())
        zeige(q, VerwaltungBlatt.SerieAnlegen)
        schreibe("Titel", "Jugendtraining")
        val titel = compose.onNode(hasContentDescription("Titel"))
        val im = VerwaltungAttrappe.TERMINE.count { it.belegungId != null }
        val anlegen = VerwaltungLogik.anlegenText(VerwaltungAttrappe.TERMINE.size, im)
        tippe("Vorschau")
        warte(1_000)
        knopf(anlegen).performSemanticsAction(SemanticsActions.OnClick)
        titel.performTextReplacement("Training")
        compose.waitForIdle()
        warte(64)
        tippe("Vorschau")
        warte(1_000)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        tippe(anlegen)
        val ja = verdraengen(im)
        titel.performTextReplacement("Training Jugend")
        tippe(ja)
        compose.onNodeWithText("Doch nicht").assertDoesNotExist()
        assertEquals(0, q.antworten.size)
    }

    private companion object {
        const val KEIN_NETZ = "Keine Verbindung zum Server."
    }
}
