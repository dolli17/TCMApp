package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.lifecycle.ViewModelStore
import de.tcmuckensturm.app.bildschirme.Abschluss as Haken
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.daten.Abschluss
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.kern.OnboardingSchrittKey
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Der Ablauf des Assistenten (weiter in OnboardingBildschirm.swift) mit Ersatzdaten, ohne Netz. */
@OptIn(ExperimentalCoroutinesApi::class)
class OnboardingModellTest {
    private val start = OnboardingBeispiel.kind
    private val mitMandat = OnboardingBeispiel.erledigt(start, OnboardingSchrittKey.MANDAT)

    /** Gibt der Reihe nach `zustaende` zurueck (den letzten immer wieder) und merkt sich die Abschluesse. */
    private class Ersatz(var zustaende: List<OnboardingZustand?>, var abschluss: Abschluss = Abschluss(Ergebnis.erfolg("ok"))) :
        OnboardingAktionen {
        var geladen = 0
        var abgeschlossen = 0
        var ladefehler: Meldung? = null

        override suspend fun laden(): OnboardingZustand? {
            ladefehler?.let { throw it }
            return zustaende[minOf(geladen++, zustaende.size - 1)]
        }
        override suspend fun schliesseAb(): Abschluss {
            abgeschlossen++
            return abschluss
        }
        override suspend fun speichereStammdaten(werte: Map<String, String>) = Ergebnis.erfolg("")
        override suspend fun akzeptiereDokumente(texte: List<Zustimmung>) = Ergebnis.erfolg("")
        override suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String) = Ergebnis.erfolg("")
        override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = Ergebnis.erfolg("")
        override suspend fun speichereTennis(lk: String, nuligaId: String) = Ergebnis.erfolg("")
        override suspend fun setzeMerkmal(code: String, option: String) = Ergebnis.erfolg("")
        override suspend fun entferneMerkmal(code: String) = Ergebnis.erfolg("")
        override suspend fun passwortSpeichern(neu: String) = Ergebnis.erfolg("")
    }

    private var verlassen = 0
    private val gemeldet = mutableListOf<Pair<String, Boolean>>()

    @Before
    fun vorher() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun nachher() {
        Dispatchers.resetMain()
    }

    private fun modell(e: Ersatz) =
        OnboardingModell(e, melden = { gemeldet += it.text to it.still }, verlassen = { verlassen++ }).also { it.starten() }

    private val OnboardingModell.weiter get() = stand.value.knoepfe.weiter

    private fun OnboardingModell.weiter(von: OnboardingSchrittKey, haken: Boolean = false, fehler: Knopffehler? = null) =
        senden(von, haken) { fehler }

    @Test
    fun ladenZeigtDenAssistenten() {
        val m = modell(Ersatz(listOf(start)))
        assertEquals(OnboardingLaden.Da(start), m.stand.value.laden)
        assertEquals(0, verlassen)
    }

    @Test
    fun ohneMitgliedOderSchonFertigInDieTabs() {
        modell(Ersatz(listOf(null)))
        assertEquals(1, verlassen)
        modell(Ersatz(listOf(start.copy(onboarding = start.onboarding.copy(abgeschlossenAm = "2026-10-01T10:00:00Z")))))
        assertEquals(2, verlassen)
    }

    @Test
    fun ladefehlerMitErneutVersuchen() {
        val e = Ersatz(listOf(start)).apply { ladefehler = Meldung("Keine Verbindung zum Server.", ohneAntwort = true) }
        val m = modell(e)
        assertEquals(OnboardingLaden.Fehler("Keine Verbindung zum Server."), m.stand.value.laden)
        e.ladefehler = null
        m.erstesLaden()
        assertEquals(OnboardingLaden.Da(start), m.stand.value.laden)
    }

    /** Eine neue Fassung kam herein: neu lesen und im Schritt bleiben (rechtstexte_zustimmen lehnte ab). */
    @Test
    fun neuLadenBleibtImSchritt() = runTest {
        val neueFassung = start.copy(dokumente = listOf(Zustimmung("satzung", "Satzung", 2)))
        val e = Ersatz(listOf(start, neueFassung))
        val m = modell(e)
        m.zurueck(OnboardingSchrittKey.RECHTLICHES)
        m.neuLaden()
        assertEquals(OnboardingLaden.Da(neueFassung), m.stand.value.laden)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, m.stand.value.schritt)
        assertEquals(0, e.abgeschlossen)
    }

    @Test
    fun weiterZumNaechstenSchritt() = runTest {
        val gespeichert = OnboardingBeispiel.erledigt(start, OnboardingSchrittKey.STAMMDATEN)
        val e = Ersatz(listOf(start, gespeichert))
        val m = modell(e)
        m.weiter(OnboardingSchrittKey.STAMMDATEN)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, m.stand.value.schritt)
        assertEquals(OnboardingLaden.Da(gespeichert), m.stand.value.laden)
        assertEquals(0, e.abgeschlossen)
    }

    @Test
    fun mitDemMandatFreigeschaltet() = runTest {
        val e = Ersatz(listOf(start))
        val m = modell(e)
        m.weiter(OnboardingSchrittKey.MANDAT)
        assertEquals(1, e.abgeschlossen)
        assertTrue(m.stand.value.freigeschaltet)
        // Wie in iOS: erst die Seite "freigeschaltet", kein Hinweis über dem Schritt.
        assertNotNull(m.stand.value.feiern)
        assertEquals(null, m.stand.value.hinweis)
        assertEquals(OnboardingSchrittKey.EINWILLIGUNGEN, m.stand.value.schritt)
        m.gefeiert()
        assertNull(m.stand.value.feiern)
        m.gefeiert(OnboardingSchrittKey.TENNIS)
        assertEquals(OnboardingSchrittKey.TENNIS, m.stand.value.schritt)

        // Danach nicht noch einmal freischalten; der letzte Schritt fuehrt in die Tabs.
        m.weiter(OnboardingSchrittKey.TENNIS)
        assertEquals(OnboardingSchrittKey.EINSTELLUNGEN, m.stand.value.schritt)
        m.weiter(OnboardingSchrittKey.EINSTELLUNGEN)
        assertEquals(1, e.abgeschlossen)
        assertEquals(1, verlassen)
    }

    /** Lehnt der Abschluss ab, springt der Assistent zum ersten offenen Pflichtschritt der Datenbank. */
    @Test
    fun fehltNochEtwasSpringtDerAssistentDorthin() = runTest {
        val e = Ersatz(
            listOf(start),
            Abschluss(Ergebnis.fehler("Es fehlt noch: Deine Daten.")),
        )
        val m = modell(e)
        m.weiter(OnboardingSchrittKey.MANDAT, haken = true)
        assertEquals(OnboardingSchrittKey.STAMMDATEN, m.stand.value.schritt)
        assertEquals(Ergebnis.fehler("Es fehlt noch: Deine Daten."), m.stand.value.hinweis)
        assertFalse(m.stand.value.freigeschaltet)
    }

    /** Ist alles Pflichtige erledigt und scheitert der Abschluss trotzdem, bleibt die Meldung am Knopf. */
    @Test
    fun abschlussFehlerOhneSchrittBleibtAmKnopf() = runTest {
        val fertig = OnboardingBeispiel.erledigt(
            start,
            OnboardingSchrittKey.STAMMDATEN, OnboardingSchrittKey.RECHTLICHES, OnboardingSchrittKey.NOTFALLKONTAKT, OnboardingSchrittKey.MANDAT,
        )
        val e = Ersatz(listOf(fertig), Abschluss(Ergebnis.fehler("Das geht gerade nicht.")))
        val m = modell(e)
        m.weiter(OnboardingSchrittKey.MANDAT)
        assertEquals("Das geht gerade nicht.", m.weiter.grund?.text)
        assertFalse(m.weiter.grund!!.erneut)
        assertEquals(OnboardingSchrittKey.MANDAT, m.stand.value.schritt)
        assertNull(m.stand.value.hinweis)
    }

    /** Fehlt nur die Antwort, sagt die Liste nichts darueber, was fehlt: Der Assistent bleibt, wo er ist. */
    @Test
    fun abschlussOhneAntwortSpringtNicht() {
        val m = modell(Ersatz(listOf(start), Abschluss(Ergebnis.fehler("Keine Verbindung zum Server.", ohneAntwort = true))))
        m.weiter(OnboardingSchrittKey.MANDAT, haken = true)
        assertEquals(OnboardingSchrittKey.MANDAT, m.stand.value.schritt)
        assertTrue(m.weiter.grund!!.erneut)
        assertFalse("der neue Stand ist da und sagt es selbst", m.stand.value.knoepfe.gesichert)
        assertTrue("ein Teil hat geklappt: ohne roten Kreis", m.weiter.grund!!.sofort)
    }

    /** Der Haken steht; erst danach geht es weiter, je Versuch einmal. */
    @Test
    fun mitHakenGehtEsErstDanachWeiter() {
        val m = modell(Ersatz(listOf(mitMandat)))
        m.weiter(OnboardingSchrittKey.MANDAT, haken = true)
        val vorgang = m.weiter
        assertTrue(vorgang.bestaetigt)
        assertNull(m.stand.value.feiern)
        vorgang.abschliessen(Haken.GESEHEN)
        assertSame(vorgang, m.stand.value.feiern)
        assertEquals("die Seite sagt es selbst", emptyList<Pair<String, Boolean>>(), gemeldet)
    }

    /** In den 580 ms zurueck: In die Pflichtschritte fuehrt nach der Freischaltung kein Weg, also sofort weiter. */
    @Test
    fun zurueckBeimHakenDesMandatsZeigtDieFreischaltung() {
        val m = modell(Ersatz(listOf(mitMandat)))
        m.weiter(OnboardingSchrittKey.MANDAT, haken = true)
        m.zurueck(OnboardingSchrittKey.NOTFALLKONTAKT)
        assertNotNull(m.stand.value.feiern)
        assertEquals(OnboardingSchrittKey.EINWILLIGUNGEN, m.stand.value.schritt)
    }

    @Test
    fun zurueckBeimHakenVonFertigBleibtImOnboarding() {
        val gespeichert = start.copy(onboarding = start.onboarding.copy(mailbenachrichtigung = "keine"))
        val m = modell(Ersatz(listOf(start, start, gespeichert)))
        m.weiter(OnboardingSchrittKey.MANDAT)
        m.weiter(OnboardingSchrittKey.EINSTELLUNGEN, haken = true)
        val vorgang = m.weiter
        m.zurueck(OnboardingSchrittKey.TENNIS)
        // Die Seite geht weg: Der geplante Wechsel kommt nicht mehr.
        vorgang.zuSehen = false
        assertEquals(0, verlassen)
        assertEquals(OnboardingSchrittKey.TENNIS, m.stand.value.schritt)
        assertFalse(m.weiter.gesperrt)
        assertEquals(OnboardingLaden.Da(gespeichert), m.stand.value.laden)
        assertEquals(Ergebnis.erfolg("Gespeichert."), m.stand.value.hinweis)
        assertEquals(emptyList<Pair<String, Boolean>>(), gemeldet)
    }

    /** Solange gesendet wird, gehoert die Antwort zu diesem Schritt. */
    @Test
    fun beimSendenBleibtDerSchritt() {
        val m = modell(Ersatz(listOf(start)))
        val antwort = CompletableDeferred<Knopffehler?>()
        m.senden(OnboardingSchrittKey.RECHTLICHES, false) { antwort.await() }
        m.zurueck(OnboardingSchrittKey.STAMMDATEN)
        // Auch der andere Knopf wartet.
        m.senden(OnboardingSchrittKey.RECHTLICHES, false, null)
        assertFalse(m.stand.value.knoepfe.ueberspringen.gesperrt)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, m.stand.value.schritt)
        antwort.complete(null)
        assertEquals(OnboardingSchrittKey.NOTFALLKONTAKT, m.stand.value.schritt)
    }

    /** "Überspringen" zeigt seinen Fehler selbst, und der naechste Schritt erbt nichts davon. */
    @Test
    fun jederKnopfUndJederSchrittHatSeinenEigenenStand() {
        val e = Ersatz(listOf(start))
        val m = modell(e)
        e.ladefehler = Meldung("Keine Verbindung zum Server.", ohneAntwort = true)
        m.senden(OnboardingSchrittKey.NOTFALLKONTAKT, false, null)
        assertNull(m.weiter.grund)
        assertFalse("behält seinen Namen", m.stand.value.knoepfe.ueberspringen.grund!!.erneut)
        assertFalse(m.stand.value.knoepfe.gesichert)
        // Wer es anders versucht, hat den Grund gelesen.
        m.weiter(OnboardingSchrittKey.NOTFALLKONTAKT)
        assertNull(m.stand.value.knoepfe.ueberspringen.grund)
        assertNotNull(m.weiter.grund)
        assertTrue("gespeichert ist schon", m.stand.value.knoepfe.gesichert)
        e.ladefehler = null
        m.weiter(OnboardingSchrittKey.NOTFALLKONTAKT)
        assertEquals(OnboardingSchrittKey.MANDAT, m.stand.value.schritt)
        assertNull(m.weiter.grund)
        assertFalse(m.weiter.gesperrt)
    }

    /** Ohne freiwillige Schritte geht es gleich in die Tabs. Dort steht, was kein Haken gezeigt hat. */
    @Test
    fun ohneFreiwilligeSchritteInDieTabs() {
        val nurPflicht = mitMandat.copy(
            onboarding = mitMandat.onboarding.copy(schritte = mitMandat.schritte.filter { it.key !in OnboardingZustand.NACH_ABSCHLUSS }),
        )
        modell(Ersatz(listOf(nurPflicht))).weiter(OnboardingSchrittKey.MANDAT)
        assertEquals(1, verlassen)
        val m = modell(Ersatz(listOf(nurPflicht)))
        m.weiter(OnboardingSchrittKey.MANDAT, haken = true)
        m.weiter.abschliessen(Haken.GESEHEN)
        assertEquals(2, verlassen)
        assertEquals(listOf(OnboardingLogik.FREIGESCHALTET_TITEL to false, OnboardingLogik.FREIGESCHALTET_TITEL to true), gemeldet)
        // Bis die Tabs da sind, fuehrt nichts mehr weg.
        m.zurueck(OnboardingSchrittKey.NOTFALLKONTAKT)
        assertEquals(OnboardingSchrittKey.MANDAT, m.stand.value.schritt)
    }

    /** Endet das Modell mit seinem Konto, waehrend der Haken steht, bringt das niemand anderen in die Tabs. */
    @Test
    fun nachDemEndeDesKontosFuehrtDerHakenNirgendsHin() {
        val speicher = ViewModelStore()
        val m = modell(Ersatz(listOf(start))).also { speicher.put("m", it) }
        m.weiter(OnboardingSchrittKey.MANDAT)
        m.weiter(OnboardingSchrittKey.EINSTELLUNGEN, haken = true)
        speicher.clear()
        m.weiter.zuSehen = false
        assertEquals(0, verlassen)
        assertEquals(emptyList<Pair<String, Boolean>>(), gemeldet)
    }

    /** "Abmelden" gilt sofort, auch wenn es dauert: Der Haken fuehrt nirgends mehr hin, und kein Tipp sendet noch etwas. */
    @Test
    fun nachAbmeldenGeschiehtNichtsMehr() {
        val m = modell(Ersatz(listOf(start)))
        m.weiter(OnboardingSchrittKey.MANDAT)
        m.weiter(OnboardingSchrittKey.EINSTELLUNGEN, haken = true)
        var abgemeldet = 0
        m.abmelden { abgemeldet++ }
        m.weiter.abschliessen(Haken.GESEHEN)
        m.zurueck(OnboardingSchrittKey.TENNIS)
        var gesendet = 0
        m.senden(OnboardingSchrittKey.TENNIS, false) { gesendet++; null }
        assertEquals(1 to 0, abgemeldet to gesendet)
        assertEquals(0, verlassen)
        assertEquals(emptyList<Pair<String, Boolean>>(), gemeldet)
    }

    @Test
    fun zurueckLoeschtDenHinweis() = runTest {
        val m = modell(Ersatz(listOf(start)))
        m.weiter(OnboardingSchrittKey.MANDAT)
        m.zurueck(OnboardingSchrittKey.EINWILLIGUNGEN)
        assertEquals(null, m.stand.value.hinweis)
        assertEquals(OnboardingSchrittKey.EINWILLIGUNGEN, m.stand.value.schritt)
    }

    /**
     * Fehlt der Schritt `mandat` in der Liste der Datenbank, laeuft sie ohne
     * ihn sauber durch: nach dem Notfallkontakt wird abgeschlossen, dann die
     * freiwilligen Schritte.
     */
    @Test
    fun ohneMandatSchrittLaeuftDieListeSauber() = runTest {
        val ohne = OnboardingBeispiel.ohneMandatSchritt
        assertFalse(ohne.schritte.any { it.key == OnboardingSchrittKey.MANDAT })
        assertEquals(null, ohne.mandat)
        val e = Ersatz(listOf(ohne))
        val m = modell(e)
        m.weiter(OnboardingSchrittKey.STAMMDATEN)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, m.stand.value.schritt)
        m.weiter(OnboardingSchrittKey.RECHTLICHES)
        assertEquals(OnboardingSchrittKey.NOTFALLKONTAKT, m.stand.value.schritt)
        assertEquals(0, e.abgeschlossen)
        m.weiter(OnboardingSchrittKey.NOTFALLKONTAKT)
        assertEquals(1, e.abgeschlossen)
        assertTrue(m.stand.value.freigeschaltet)
        assertEquals(OnboardingSchrittKey.EINWILLIGUNGEN, m.stand.value.schritt)
        m.weiter(OnboardingSchrittKey.EINWILLIGUNGEN)
        m.weiter(OnboardingSchrittKey.TENNIS)
        m.weiter(OnboardingSchrittKey.EINSTELLUNGEN)
        assertEquals(1, e.abgeschlossen)
        assertEquals(1, verlassen)
    }
}
