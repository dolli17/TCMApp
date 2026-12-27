package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.daten.Idee
import de.tcmuckensturm.app.daten.IdeenQuelle
import de.tcmuckensturm.app.daten.IdeenSortierung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Das Modell der Ideen (TCM-103): Stimme geben und zuruecknehmen sofort,
 * Ruecknahme bei Ablehnung, Einreichen als Idee und als Fehler. Die Quelle
 * ist eine Attrappe ohne Netz.
 */
class IdeenModellTest {
    private class Quelle : IdeenQuelle {
        var liste = listOf(
            Idee("a", "Warteliste", "Bescheid bekommen", "2026-12-11T18:30:00Z", 24, meineStimme = false, istEigene = false),
            Idee("b", "Flutlicht", null, "2026-12-13T09:00:00Z", 3, meineStimme = true, istEigene = true),
        )
        val sortierungen = mutableListOf<IdeenSortierung>()
        val stimmen = mutableListOf<Pair<String, Boolean>>()
        val eingereicht = mutableListOf<Triple<RueckmeldungsArt, String, String?>>()

        /** Haelt die Antwort auf eine Stimme an, bis der Test sie freigibt. */
        var antwort = CompletableDeferred<Schreibergebnis<Int>>()
        var einreichenAntwort: Schreibergebnis<String> = Schreibergebnis.Ok("neu")
        var ladefehler: String? = null
        var ladenWartet: CompletableDeferred<Unit>? = null

        override suspend fun ideen(sortierung: IdeenSortierung): List<Idee> {
            sortierungen += sortierung
            ladenWartet?.await()
            ladefehler?.let { throw Meldung(it) }
            return liste
        }

        override suspend fun stimmeSetzen(id: String, dafuer: Boolean): Schreibergebnis<Int> {
            stimmen += id to dafuer
            return antwort.await()
        }

        override suspend fun einreichen(art: RueckmeldungsArt, titel: String, beschreibung: String?): Schreibergebnis<String> {
            eingereicht += Triple(art, titel, beschreibung)
            return einreichenAntwort
        }
    }

    private fun TestScope.modell(q: Quelle): IdeenModell {
        val m = IdeenModell(q, bereich = TestScope(testScheduler))
        m.erscheinen()
        advanceUntilIdle()
        return m
    }

    private fun IdeenModell.idee(id: String) = zustand.value.ideen!!.first { it.id == id }

    @Test
    fun laedtBeliebtUndSortiertNeu() = runTest {
        val q = Quelle()
        val m = modell(q)
        assertEquals(2, m.zustand.value.ideen?.size)
        m.sortieren(IdeenSortierung.NEU)
        advanceUntilIdle()
        assertEquals(listOf(IdeenSortierung.BELIEBT, IdeenSortierung.NEU), q.sortierungen)
        assertEquals(IdeenSortierung.NEU, m.zustand.value.sortierung)
    }

    @Test
    fun stimmeGebenSofortUndDannDieZahlDerDatenbank() = runTest {
        val q = Quelle()
        val m = modell(q)
        m.stimme("a")
        // Vor der Antwort: schon umgeschaltet, eins mehr.
        assertEquals(true, m.idee("a").meineStimme)
        assertEquals(25, m.idee("a").stimmen)
        assertTrue("a" in m.zustand.value.unterwegs)
        advanceUntilIdle()
        // Ein zweiter Tipp, solange die Stimme unterwegs ist, zaehlt nicht.
        m.stimme("a")
        assertEquals(1, q.stimmen.size)
        q.antwort.complete(Schreibergebnis.Ok(26))
        advanceUntilIdle()
        assertEquals(listOf("a" to true), q.stimmen)
        assertEquals(26, m.idee("a").stimmen)
        assertFalse("a" in m.zustand.value.unterwegs)
        assertNull(m.zustand.value.meldung)
    }

    @Test
    fun stimmeZuruecknehmen() = runTest {
        val q = Quelle()
        val m = modell(q)
        m.stimme("b")
        assertEquals(false, m.idee("b").meineStimme)
        assertEquals(2, m.idee("b").stimmen)
        advanceUntilIdle()
        q.antwort.complete(Schreibergebnis.Ok(2))
        advanceUntilIdle()
        assertEquals(listOf("b" to false), q.stimmen)
        assertEquals(false, m.idee("b").meineStimme)
    }

    @Test
    fun abgelehntGehtZurueckUndMeldetDenSatz() = runTest {
        val q = Quelle()
        val m = modell(q)
        val vorher = m.idee("a")
        m.stimme("a")
        advanceUntilIdle()
        q.antwort.complete(Schreibergebnis.Fehler("Diese Idee gibt es nicht."))
        advanceUntilIdle()
        assertEquals(vorher, m.idee("a"))
        val h = m.zustand.value.meldung!!
        assertFalse(h.ok)
        assertEquals("Diese Idee gibt es nicht.", h.text)
        m.gemeldet(h)
        assertNull(m.zustand.value.meldung)
    }

    @Test
    fun ideeEinreichenLaedtNeuUndDanktErstNachDemHaken() = runTest {
        val q = Quelle()
        val m = modell(q)
        val r = m.einreichen(RueckmeldungsArt.IDEE, "Flutlicht", null)
        advanceUntilIdle()
        assertEquals(Schreibergebnis.Ok("neu"), r)
        assertEquals(listOf(Triple(RueckmeldungsArt.IDEE, "Flutlicht", null as String?)), q.eingereicht)
        assertNull(m.zustand.value.meldung)
        assertEquals(2, q.sortierungen.size)
    }

    @Test
    fun fehlerEinreichenLaedtNichtNeu() = runTest {
        val q = Quelle()
        val m = modell(q)
        m.einreichen(RueckmeldungsArt.FEHLER, "Absturz", "Beim Buchen")
        advanceUntilIdle()
        assertEquals(RueckmeldungsArt.FEHLER, q.eingereicht.single().first)
        assertEquals(1, q.sortierungen.size)
    }

    /** Vielleicht ist sie doch angekommen: Dann steht sie schon in der Liste, wenn der Grund dorthin schickt. */
    @Test
    fun ohneAntwortLaedtErstDieListeNeu() = runTest {
        val q = Quelle()
        q.einreichenAntwort = Schreibergebnis.Fehler("Keine Verbindung zum Server.", ohneAntwort = true)
        val m = modell(q)
        q.liste = q.liste.take(1)
        m.einreichen(RueckmeldungsArt.IDEE, "Flutlicht", null)
        assertEquals(1, m.zustand.value.ideen?.size)
    }

    /**
     * Erscheint die Seite waehrenddessen neu, bricht das den Lauf ab. Der Grund wartet dann auf den naechsten. Wie in
     * der App (Main.immediate) laeuft es hier ohne Einreihen weiter: Der Abbruch weckt den Wartenden sofort.
     */
    @Test
    fun ohneAntwortWartetDerGrundAufDieJuengsteListe() = runTest(UnconfinedTestDispatcher()) {
        val q = Quelle()
        q.einreichenAntwort = Schreibergebnis.Fehler("Keine Verbindung zum Server.", ohneAntwort = true)
        val m = IdeenModell(q, bereich = backgroundScope)
        m.erscheinen()
        val wartet = CompletableDeferred<Unit>().also { q.ladenWartet = it }
        val ergebnis = async { m.einreichen(RueckmeldungsArt.IDEE, "Flutlicht", null) }
        m.erscheinen()
        assertFalse(ergebnis.isCompleted)
        wartet.complete(Unit)
        assertTrue(ergebnis.isCompleted)
    }

    @Test
    fun einreichenAbgelehntOhneDank() = runTest {
        val q = Quelle()
        q.einreichenAntwort = Schreibergebnis.Fehler("Der Titel braucht mindestens 3 Zeichen.")
        val m = modell(q)
        val r = m.einreichen(RueckmeldungsArt.IDEE, "ab", null)
        assertEquals(Schreibergebnis.Fehler("Der Titel braucht mindestens 3 Zeichen."), r)
        assertNull(m.zustand.value.meldung)
    }

    @Test
    fun ladefehlerOhneListe() = runTest {
        val q = Quelle()
        q.ladefehler = "Keine Verbindung zum Server."
        val m = modell(q)
        assertNull(m.zustand.value.ideen)
        assertEquals("Keine Verbindung zum Server.", m.zustand.value.fehler)
        q.ladefehler = null
        m.vonHand()
        advanceUntilIdle()
        assertNull(m.zustand.value.fehler)
        assertEquals(2, m.zustand.value.ideen?.size)
    }

    @Test
    fun texte() {
        assertEquals("Idee vorschlagen", IdeenLogik.blattTitel(RueckmeldungsArt.IDEE))
        assertEquals("Fehler melden", IdeenLogik.blattTitel(RueckmeldungsArt.FEHLER))
        assertEquals("Idee senden", IdeenLogik.knopf(RueckmeldungsArt.IDEE))
        assertEquals("Fehler senden", IdeenLogik.knopf(RueckmeldungsArt.FEHLER))
        assertFalse(IdeenLogik.kannSenden("   "))
        assertTrue(IdeenLogik.kannSenden("a"))
        assertEquals("Deine Stimme gegeben, 1 Herz", IdeenLogik.herzBeschreibung(true, 1))
        assertEquals("Keine Stimme von dir, 24 Herzen", IdeenLogik.herzBeschreibung(false, 24))
        assertEquals("11.12.2026", KontoLogik.tagDatum("2026-12-11T18:30:00+00:00"))
    }
}
