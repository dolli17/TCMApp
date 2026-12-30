package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.daten.LetzterStand
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Was die Startseite aus dem letzten Stand macht und was stehen bleibt, wenn das Nachladen scheitert. */
class HomeStandTest {
    private val ich = Ich(zugang = true, mitglied = true, person = IchKurz("m1", "Max", "Muster"))

    private fun stand(
        geladen: Instant = Beispiele.jetzt,
        termine: List<MeineBuchung> = Beispiele.termine,
        offen: List<de.tcmuckensturm.app.daten.OffenesSpiel> = Beispiele.offen,
    ) = LetzterStand.aus("a", ich, termine, offen, Beispiele.events, geladen)!!

    private fun um(zeit: String) = Instant.parse(zeit)

    @Test
    fun allesStehtDaNurJetztFreiWartet() {
        val h = HomeInhalt.aus(stand(), Beispiele.jetzt)
        assertEquals("Max", h.name?.vorname)
        assertEquals(Beispiele.termine, h.termine.wert)
        assertEquals(listOf("o1", "o2"), h.offen.wert?.map { it.belegungId })
        assertEquals(Beispiele.events, h.events.wert)
        assertSame(Abschnitt.Laedt, h.frei)
    }

    /** b1 endet um 16:00 UTC und zaehlt noch 90 Minuten als "gerade gespielt"; o1 beginnt um 16:00 UTC. */
    @Test
    fun vergangenesFaelltWeg() {
        fun ids(zeit: String) = HomeInhalt.aus(stand(), um(zeit)).let { h -> h.termine.wert?.map { it.belegungId } to h.offen.wert?.map { it.belegungId } }
        assertEquals(listOf("b1", "b2") to listOf("o1", "o2"), ids("2026-09-28T15:59:59Z"))
        assertEquals(listOf("b1", "b2") to listOf("o2"), ids("2026-09-28T16:00:00Z"))
        assertEquals(listOf("b2") to listOf("o2"), ids("2026-09-28T17:30:00Z"))
        val spaet = HomeInhalt.aus(stand(), um("2026-10-04T12:00:00Z"))
        assertEquals(listOf("e2"), spaet.events.wert?.map { it.id })
        assertSame("nicht: Noch nichts geplant", Abschnitt.Laedt, spaet.termine)
        assertSame("nicht: Gerade sucht niemand", Abschnitt.Laedt, spaet.offen)
    }

    /** "Noch nichts geplant" gilt bis Mitternacht in Berlin (22:00 UTC im Sommer), danach weiss es erst die frische Antwort. */
    @Test
    fun leerGiltNurAmSelbenBerlinerTag() {
        val leer = stand(termine = emptyList(), offen = emptyList())
        assertEquals(Abschnitt.Wert(emptyList<MeineBuchung>()), HomeInhalt.aus(leer, um("2026-09-28T21:59:00Z")).termine)
        val morgen = HomeInhalt.aus(leer, um("2026-09-28T22:00:00Z"))
        assertSame(Abschnitt.Laedt, morgen.termine)
        assertSame(Abschnitt.Laedt, morgen.offen)
    }

    private val ausfall = HomeInhalt.ohneVerbindung(mitglied = true).copy(geladen = Beispiele.jetzt.plusSeconds(600))

    @Test
    fun ohneAntwortBleibtDerStandNurJetztFreiNicht() {
        val h = ausfall.ueber(Beispiele.voll.copy(geladen = Beispiele.jetzt))
        assertEquals(Beispiele.termine, h.termine.wert)
        assertEquals(Beispiele.offen, h.offen.wert)
        assertNull(h.frei.wert)
        assertEquals("Max", h.name?.vorname)
        assertEquals(Beispiele.jetzt, h.veraltet?.seit)
        val ohneTermine = Beispiele.voll.copy(ich = ich, termine = ausfall.termine, geladen = Beispiele.jetzt).ueber(Beispiele.voll.copy(geladen = Beispiele.jetzt))
        assertEquals(Beispiele.termine, ohneTermine.termine.wert)
        assertFalse("Altes wird nicht als frisch gemerkt", ohneTermine.vollstaendig)
        assertEquals("bleibt beim ersten Zeitpunkt", Beispiele.jetzt, ausfall.ueber(h).veraltet?.seit)
        assertNull("wieder da", Beispiele.voll.ueber(h).veraltet)
    }

    /** Lehnt die Datenbank ab (gesperrt, kein Mitglied mehr), verschwindet der alte Stand. */
    @Test
    fun eineAbsageGilt() {
        val absage = Abschnitt.Fehler("Dafür fehlt dir die Berechtigung.")
        val h = Beispiele.voll.copy(termine = absage, offen = absage, events = absage).ueber(Beispiele.voll)
        assertEquals(absage, h.termine)
        assertEquals(absage, h.offen)
        assertNull(h.veraltet)
        val ausgetreten = Beispiele.ohneMitgliedschaft.ueber(Beispiele.voll)
        assertFalse(ausgetreten.mitglied)
        assertEquals(emptyList<MeineBuchung>(), ausgetreten.termine.wert)
    }

    /** Begonnene offene Spiele und beendete Termine bleiben auch ohne Netz nicht stehen. */
    @Test
    fun vergangenesBleibtNichtStehen() {
        val spaeter = ausfall.copy(geladen = um("2026-09-28T16:00:00Z")).ueber(Beispiele.voll)
        assertEquals(listOf("o2"), spaeter.offen.wert?.map { it.belegungId })
        assertTrue(ausfall.copy(geladen = um("2026-09-30T09:00:00Z")).ueber(Beispiele.voll).offen is Abschnitt.Fehler)
        assertEquals(listOf("b2"), ausfall.copy(geladen = um("2026-09-28T18:00:00Z")).ueber(Beispiele.voll).termine.wert?.map { it.belegungId })
        val nurB1 = Beispiele.voll.copy(termine = Abschnitt.Wert(Beispiele.termine.take(1)))
        assertTrue("nicht: Noch nichts geplant", ausfall.copy(geladen = um("2026-09-29T09:00:00Z")).ueber(nurB1).termine is Abschnitt.Fehler)
    }

    /** Der leere Stand von gestern sagt nichts ueber heute, auch wenn die App ueber Mitternacht offen blieb. */
    @Test
    fun leeresVonGesternBleibtNichtStehen() {
        val leer = Beispiele.voll.copy(termine = Abschnitt.Wert(emptyList()), geladen = Beispiele.jetzt)
        assertEquals(emptyList<MeineBuchung>(), ausfall.ueber(leer).termine.wert)
        assertTrue(ausfall.copy(geladen = um("2026-09-28T22:00:00Z")).ueber(leer).termine is Abschnitt.Fehler)
    }

    @Test
    fun derZeitpunktInBerlinerZeit() {
        val seit = um("2026-09-28T21:50:00Z")
        assertEquals("Du siehst den Stand von heute, 23:50 Uhr.", HomeLogik.standText(seit, um("2026-09-28T21:59:00Z")))
        assertEquals("Du siehst den Stand von gestern, 23:50 Uhr.", HomeLogik.standText(seit, um("2026-09-28T22:01:00Z")))
        assertEquals("Du siehst den Stand vom 28.09., 23:50 Uhr.", HomeLogik.standText(seit, um("2026-10-01T10:00:00Z")))
    }
}
