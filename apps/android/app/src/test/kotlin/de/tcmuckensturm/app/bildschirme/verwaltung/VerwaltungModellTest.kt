package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.daten.PlatzErgebnis
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** Laden, Segment und Blatt der Verwaltung gegen die Attrappe - ohne Netz. */
class VerwaltungModellTest {
    private fun TestScope.geladen(quelle: VerwaltungAttrappe = VerwaltungAttrappe()): VerwaltungModell {
        val m = VerwaltungModell(quelle, uhr = { VerwaltungAttrappe.JETZT }, bereich = backgroundScope)
        backgroundScope.launch {
            m.ladeIch()
            m.laden()
        }
        runCurrent()
        return m
    }

    /** Ein Fehler von ich() nimmt das bekannte ich nicht weg; Ziehen und Rueckkehr fragen neu. */
    @Test
    fun ichBleibtBeiFehlerUndWirdNeuGefragt() = runTest {
        val q = VerwaltungAttrappe(admin = true)
        val m = geladen(q)
        assertEquals(1, q.ichZaehler)
        q.ichFehler = Meldung("Keine Verbindung zum Server.")
        m.vonHand()
        runCurrent()
        assertEquals(2, q.ichZaehler)
        assertEquals(true, m.ich?.volleRechte)
        m.still()
        runCurrent()
        assertEquals(3, q.ichZaehler)
        assertEquals(true, m.ich?.volleRechte)
    }

    /** Lehnt der Server ab (42501), gilt das bekannte ich nicht mehr. */
    @Test
    fun ichNachAblehnungWeg() = runTest {
        val q = VerwaltungAttrappe(admin = true)
        val m = geladen(q)
        m.waehle(VerwaltungAnsicht.MITGLIEDER)
        q.ichFehler = Meldung("Dafür fehlt dir die Berechtigung.", "42501")
        m.vonHand()
        runCurrent()
        assertNull(m.ich)
        // Ohne volle Rechte springt die Ansicht von "Mitglieder" zurueck auf die Plaetze.
        assertEquals(VerwaltungAnsicht.PLAETZE, m.ansicht)
    }

    @Test
    fun laedtPlaetzeSerienUndZustand() = runTest {
        val m = geladen()
        assertFalse(m.laedt)
        assertNull(m.fehler)
        val s = m.stand!!
        assertEquals(5, s.plaetze.size)
        assertEquals(4, s.aktivePlaetze.size)
        assertEquals(3, s.serien.size)
        // Platz 2 gesperrt, Platz 3 Serie; die Buchung auf Platz 1 zaehlt nicht.
        assertEquals(setOf("p2", "p3", "p5"), s.zustand?.keys)
        assertEquals("gesperrt bis 14:00", s.zustand?.get("p2")?.text)
        assertEquals("Serie bis 13:00", s.zustand?.get("p3")?.text)
        assertEquals("Paula", m.ich?.person?.vorname)
    }

    @Test
    fun ladefehlerStehtObenUndErneutVersuchenLaedtNach() = runTest {
        val q = VerwaltungAttrappe(fehler = "Die Plätze konnten nicht geladen werden. (Keine Verbindung zum Server.)")
        val m = geladen(q)
        assertEquals("Die Plätze konnten nicht geladen werden. (Keine Verbindung zum Server.)", m.fehler)
        assertNull(m.stand)
        assertFalse(m.laedt)
        m.vonHand()
        runCurrent()
        assertEquals(2, q.ladeZaehler)
        assertFalse(m.aktualisiert)
    }

    @Test
    fun segmentWechselNimmtDieMeldungMit() = runTest {
        val m = geladen()
        m.melden("1 Platz gesperrt.")
        assertEquals("1 Platz gesperrt.", m.meldung?.meldung)
        // Gleiches Segment: Meldung bleibt.
        m.waehle(VerwaltungAnsicht.PLAETZE)
        assertNotNull(m.meldung)
        m.waehle(VerwaltungAnsicht.SERIEN)
        assertEquals(VerwaltungAnsicht.SERIEN, m.ansicht)
        assertNull(m.meldung)
    }

    /** Auch ohne Antwort: Dahinter zeigt sich, ob es doch geklappt hat. */
    @Test
    fun erfolgUndFehlendeAntwortLadenNeu() = runTest {
        val q = VerwaltungAttrappe()
        val m = geladen(q)
        val gut = m.ausgang(PlatzErgebnis(true, "Serie beendet. Es standen keine Termine mehr aus."), "Die Serie ist vielleicht schon beendet.")
        runCurrent()
        assertEquals("Serie beendet. Es standen keine Termine mehr aus.", (gut as Knopfstand.Geschafft).text)
        assertEquals(2, q.ladeZaehler)
        assertNull("gemeldet wird erst nach dem Haken", m.meldung)

        val offen = m.ausgang(PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true), "Die Serie ist vielleicht schon beendet.")
        runCurrent()
        assertEquals(
            "Keine Antwort erhalten. Die Serie ist vielleicht schon beendet. Schließe das Blatt, lade neu und sieh zuerst nach.",
            (offen as Knopfstand.Gescheitert).fehler.text,
        )
        assertFalse(offen.fehler.erneut)
        assertEquals(3, q.ladeZaehler)
    }

    /** Sonst stuende "gesperrt" noch da, waehrend offen ist, ob der naechste Versuch ankam. */
    @Test
    fun derNaechsteVersuchNimmtDieMeldungMit() = runTest {
        val m = geladen()
        m.melden("1 Platz gesperrt.")
        m.ausgang(PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true), "Die Plätze sind vielleicht schon gesperrt.")
        assertNull(m.meldung)
    }

    @Test
    fun kollisionenFragenUndAblehnungenStehenAmKnopf() = runTest {
        val m = geladen()
        var kollisionen = 0
        assertEquals(Knopfstand.Ruhe, m.ausgang(PlatzErgebnis(false, "3 Buchungen im Weg", kollisionen = 3), "") { kollisionen = it })
        assertEquals(3, kollisionen)
        val nein = m.ausgang(PlatzErgebnis(false, "Bitte wähle einen Platz."), "")
        assertEquals("Bitte wähle einen Platz.", (nein as Knopfstand.Gescheitert).fehler.text)
    }
}
