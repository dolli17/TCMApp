package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.Beispiele
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.kern.Zeit
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Texte und Auswahl von "Meine & offene Spiele" (SpieleLogik) - wie SpieleLogikTests.swift. */
class SpieleLogikTest {
    private val jetzt = Beispiele.jetzt
    private val termine = Beispiele.termine
    private val offen = Beispiele.offen
    private val ich = MeinName("Max", "Muster")

    @Test
    fun reihenfolge() {
        assertEquals(listOf(SpieleAbschnitt.MEINE, SpieleAbschnitt.OFFEN), SpieleLogik.abschnitte(offeneZuerst = false))
        assertEquals(listOf(SpieleAbschnitt.OFFEN, SpieleAbschnitt.MEINE), SpieleLogik.abschnitte(offeneZuerst = true))
    }

    @Test
    fun deineTermine() {
        assertEquals(listOf("b1", "b2"), SpieleLogik.termine(termine, jetzt).map { it.belegungId })
        assertEquals("1 Buchung", SpieleLogik.terminZaehler(1))
        assertEquals("2 Buchungen", SpieleLogik.terminZaehler(2))
        assertEquals("Platz 3 · Einzel", SpieleLogik.terminTitel(termine[0]))
        assertEquals("mit Erika Muster", SpieleLogik.terminZeile(termine[0], ich))
        assertEquals("nur du", SpieleLogik.terminZeile(termine[0].copy(spieler = emptyList()), ich))
        assertEquals("du bist eingetragen · gebucht von Jonas Weber", SpieleLogik.terminZeile(termine[1], ich))
        // TalkBack nennt dieselben Leute, die als Kreise auf der Karte stehen.
        val zuDritt = termine[1].copy(spieler = listOf("Max Muster", "Erika Muster"))
        assertEquals("du bist eingetragen · gebucht von Jonas Weber, mit Erika Muster", SpieleLogik.terminZeile(zuDritt, ich))
        assertEquals("Dein Spiel", SpieleLogik.terminMarker(termine[0]))
        assertEquals("Du bist dabei", SpieleLogik.terminMarker(termine[1]))
        assertEquals("Heute, 17:00 – 18:00, Platz 3 · Einzel, mit Erika Muster", SpieleLogik.terminLabel(termine[0], ich, jetzt))
    }

    @Test
    fun laeuftAbBeginn() {
        assertFalse(SpieleLogik.laeuft(termine[0], jetzt))
        val spaeter = Zeit.datum("2026-09-28T15:30:00Z")!!
        assertTrue(SpieleLogik.laeuft(termine[0], spaeter))
        assertTrue(SpieleLogik.terminLabel(termine[0], ich, spaeter).endsWith(", läuft"))
    }

    @Test
    fun offeneSpiele() {
        val o = offen[0]
        assertEquals("Doppel · 1 von 3 dabei", SpieleLogik.besetzung(o))
        assertEquals("Platz 2 · Doppel · 1 von 3 dabei", SpieleLogik.ortUndBesetzung(o))
        assertEquals("Erika Muster sucht 2 Mitspieler", SpieleLogik.offenesSpielText(o).kopf)
        assertEquals("Du suchst 2 Mitspieler", SpieleLogik.offenesSpielText(o.copy(istEigene = true)).kopf)
        assertTrue(SpieleLogik.darfMitspielen(o, jetzt))
        // Das eigene offene Spiel traegt "Dein Spiel" (ist_eigene), auch wenn bin_dabei fehlt.
        assertEquals("Dein Spiel", SpieleLogik.offenMarker(o.copy(istEigene = true, binDabei = false)))
        assertEquals("Du bist dabei", SpieleLogik.offenMarker(o.copy(binDabei = true)))
        assertNull(SpieleLogik.offenMarker(o))
        // Nicht beim eigenen, schon besetzten oder begonnenen Spiel
        assertFalse(SpieleLogik.darfMitspielen(o.copy(istEigene = true), jetzt))
        assertFalse(SpieleLogik.darfMitspielen(o.copy(frei = 0), jetzt))
        assertFalse(SpieleLogik.darfMitspielen(offen[1], jetzt))
        assertFalse(SpieleLogik.darfMitspielen(o, Zeit.datum("2026-09-28T16:00:00Z")!!))
        assertEquals("Mitspielen: Doppel Heute 18:00", SpieleLogik.mitspielenLabel(o, jetzt))
    }

    /** Laden beide Antworten nebeneinander, gilt, was meine_buchungen schon weiss. */
    @Test
    fun abgleichMitMeinenBuchungen() {
        val o = offen[0]
        val (eigen, dabei, fremd) = SpieleLogik.abgleich(listOf(o.copy(belegungId = "b1"), o.copy(belegungId = "b2"), o), termine)
        assertEquals("Dein Spiel", SpieleLogik.offenMarker(eigen))
        assertEquals("Du suchst 2 Mitspieler", SpieleLogik.offenesSpielText(eigen).kopf)
        assertFalse(SpieleLogik.darfMitspielen(eigen, jetzt))
        assertEquals("Du bist dabei", SpieleLogik.offenMarker(dabei))
        assertFalse(SpieleLogik.darfMitspielen(dabei, jetzt))
        assertEquals(o, fremd)
    }

    @Test
    fun sichtDesTabs() {
        val z = PlaetzeZustand()
        assertEquals(PlaetzeSicht.BELEGUNG, z.sicht)
        z.oeffne(PlaetzeZiel.Spiele(offeneZuerst = true))
        assertEquals(PlaetzeSicht.SPIELE, z.sicht)
        assertTrue(z.offeneZuerst)
        // Per Umschalter wieder in der gewohnten Reihenfolge
        z.wechsle(PlaetzeSicht.BELEGUNG)
        z.wechsle(PlaetzeSicht.SPIELE)
        assertFalse(z.offeneZuerst)
        z.oeffne(PlaetzeZiel.Belegung)
        assertEquals(PlaetzeSicht.BELEGUNG, z.sicht)
    }

    @Test
    fun modellLaedtAbschnitteFuerSich() = runTest {
        val q = SpieleAttrappe(offenFehler = "Keine Verbindung zum Server.")
        val s = SpieleModell(q, uhr = { jetzt }, bereich = this)
        s.laden()
        assertEquals(Abschnitt.Wert(termine), s.inhalt?.meine)
        assertEquals(Abschnitt.Fehler("Keine Verbindung zum Server."), s.inhalt?.offen)
        assertFalse(s.laedt)
    }

    @Test
    fun mitspielenMeldetUndLaedtNeu() = runTest {
        val q = SpieleAttrappe()
        val s = SpieleModell(q, uhr = { jetzt }, bereich = TestScope(testScheduler))
        s.mitspielen(offen[0])
        advanceUntilIdle()
        assertEquals(listOf("o1"), q.beigetreten)
        assertEquals(true, s.meldung?.ok)
        assertEquals("Du spielst mit.", s.meldung?.text)
        assertEquals(1, q.ladungen)
        assertFalse(s.laeuft)

        q.beitretenFehler = "Dieses Spiel sucht Herren mit LK 10–16."
        s.meldung = null
        s.mitspielen(offen[0])
        advanceUntilIdle()
        assertEquals(false, s.meldung?.ok)
        // Abgelehnt: nicht neu geladen
        assertEquals(1, q.ladungen)
        assertNull(s.inhalt?.offen?.fehler)
    }

    @Test
    fun besetzungKurz() {
        assertEquals("2 von 4 dabei", SpieleLogik.besetzungKurz(dabei = 2, frei = 2))
        assertEquals("1 von 1 dabei", SpieleLogik.besetzungKurz(dabei = 1, frei = -1))
    }

    @Test
    fun aufzaehlung() {
        assertEquals("", SpieleLogik.aufzaehlung(emptyList()))
        assertEquals("Erika", SpieleLogik.aufzaehlung(listOf("Erika")))
        assertEquals("Erika und Jonas", SpieleLogik.aufzaehlung(listOf("Erika", "Jonas")))
        assertEquals("Erika, Jonas und Max", SpieleLogik.aufzaehlung(listOf("Erika", "Jonas", "Max")))
    }
}

/** Beispieldaten fuer die Spiele-Sicht; zaehlt, was gelesen und geschrieben wurde. */
class SpieleAttrappe(
    var offenFehler: String? = null,
    var beitretenFehler: String? = null,
) : SpieleQuelle {
    val beigetreten = mutableListOf<String>()
    var ladungen = 0

    var termine = Beispiele.termine

    override suspend fun meineBuchungen() = termine.also { ladungen++ }

    override suspend fun offeneSpiele() = offenFehler?.let { throw Meldung(it) } ?: Beispiele.offen

    override suspend fun spieleMit(belegungId: String): PlatzErgebnis {
        beitretenFehler?.let { return PlatzErgebnis(false, it) }
        beigetreten += belegungId
        return PlatzErgebnis(true, "Du spielst mit.")
    }
}
