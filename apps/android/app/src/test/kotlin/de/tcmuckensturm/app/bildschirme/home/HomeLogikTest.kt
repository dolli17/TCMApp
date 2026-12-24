package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Zeit
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Texte und Auswahl von Home, Glocke und Neuigkeiten (HomeLogik) - wie HomeLogikTests.swift. */
class HomeLogikTest {
    private val jetzt = Zeit.datum("2026-09-28T12:00:00Z")!!

    private fun buchung(players: List<String?>?, owner: String? = "Max", bucher: Boolean? = null) = MeineBuchung(
        belegungId = "b1",
        beginn = "2026-09-28T15:00:00Z",
        ende = "2026-09-28T16:00:00Z",
        platzName = "Platz 3",
        bucherName = owner,
        binBucher = bucher,
        spieler = players,
    )

    @Test
    fun titel() {
        assertEquals("Hallo, Max", HomeLogik.titel("Max"))
        assertEquals("Hallo", HomeLogik.titel(""))
        assertEquals("Hallo", HomeLogik.titel(null))
    }

    @Test
    fun terminkarte() {
        assertEquals("mit Erika, Jonas", HomeLogik.mitText(buchung(listOf("Erika", "Jonas"), bucher = true), ich = null))
        assertEquals("Du hast gebucht", HomeLogik.mitText(buchung(emptyList(), bucher = true), ich = null))
        assertEquals("Du spielst mit", HomeLogik.mitText(buchung(emptyList(), owner = null, bucher = false), ich = null))
        val t = buchung(null)
        assertEquals("17:00 – 18:00", HomeLogik.zeitSpanne(t))
        assertEquals("Platz 3 · mit Max", HomeLogik.terminOrt(t, ich = null))
        assertEquals("Dein Termin: Heute · in 3 Stunden, 17:00 – 18:00, Platz 3 · mit Max", HomeLogik.terminLabel(t, ich = null, jetzt))
        // Kopf der Gruppe und gelber Marker
        assertEquals("Heute" to "in 3 Stunden", HomeLogik.terminKicker(t, jetzt))
    }

    /** Wer mitspielt, sieht den Bucher und nicht sich selbst (TCM-140, wie termin.test.ts im Web). */
    @Test
    fun mitWemManSpielt() {
        val ich = MeinName("Erika", "Muster")
        // Selbst gebucht: alle anderen, auch wenn jemand genauso heisst wie man selbst.
        assertEquals(listOf("Jonas", "Max"), HomeLogik.mitNamen(buchung(listOf("Jonas", "", null, "Max"), bucher = true), ich))
        // Eingetragen: der Bucher zuerst, man selbst fehlt.
        val eingetragen = buchung(listOf("Jonas", "Erika Muster"), bucher = false)
        assertEquals(listOf("Max", "Jonas"), HomeLogik.mitNamen(eingetragen, ich))
        assertEquals("mit Max, Jonas", HomeLogik.mitText(eingetragen, ich))
        // Heisst noch jemand genauso, bleibt dieser Name stehen.
        assertEquals(listOf("Max", "Erika Muster"), HomeLogik.mitNamen(buchung(listOf("Erika Muster", "Erika Muster"), bucher = false), ich))
        // Eigener Name unbekannt: lieber nur der Bucher als man selbst.
        assertEquals(listOf("Max"), HomeLogik.mitNamen(eingetragen, ich = null))
    }

    @Test
    fun datumszeile() {
        assertEquals("Montag, 28. September · TC Muckensturm", HomeLogik.datumszeile(jetzt))
    }

    @Test
    fun jetztFrei() {
        val belegung = listOf(
            TagesBelegung("x", "c1", "2026-09-28T14:00:00Z", "2026-09-28T15:00:00Z", sorte = "buchung"),
        )
        val plaetze = listOf(AktiverPlatz("c1", "Platz 1"), AktiverPlatz("c2", "Platz 2"))
        val einstellungen = Buchungsregeln("08:00:00", "21:00:00", rasterMinuten = 30, vorlaufTage = 7)
        val d = FreiDaten("2026-09-28", plaetze, belegung, einstellungen, 60)
        val karten = HomeLogik.jetztFreiKarten(d, jetzt)
        // 14:00 Berlin: Platz 2 frei bis Schluss, Platz 1 bis 16:00 (Belegung 16-17 Uhr)
        assertEquals(listOf("Platz 2", "Platz 1"), karten.map { it.name })
        assertEquals(listOf("21:00", "16:00"), karten.map { it.bis })
        assertEquals(14 * 60, karten.first().minute)
        val spaeter = HomeLogik.naechsteZeit(d.copy(plaetze = plaetze.take(1)), Zeit.datum("2026-09-28T14:05:00Z")!!)
        assertEquals("c1", spaeter?.platzId)
        assertEquals(17 * 60, spaeter?.minute)
        assertEquals(1, karten[1].segmente.size)
        assertEquals((14 * 60 - 480).toDouble() / (1260 - 480) * 100, karten[0].jetzt, 0.0001)
    }

    @Test
    fun jetztFreiOhneEinstellungen() {
        // Ohne booking_settings: 08:00 bis 21:00, Raster 30
        val d = FreiDaten("2026-09-28", listOf(AktiverPlatz("c1")), emptyList(), null, 60)
        val karten = HomeLogik.jetztFreiKarten(d, jetzt)
        assertEquals(listOf("21:00"), karten.map { it.bis })
        assertEquals("", karten[0].name)
    }

    @Test
    fun nachDemSpiel() {
        val liste = listOf(buchung(null))
        assertFalse(HomeLogik.nachSpiel(liste, jetzt))
        assertTrue(HomeLogik.nachSpiel(liste, Zeit.datum("2026-09-28T16:05:00Z")!!))
        assertFalse(HomeLogik.nachSpiel(liste, Zeit.datum("2026-09-28T17:30:00Z")!!))
    }

    @Test
    fun glockeUndNachrichten() {
        assertEquals("3", HomeLogik.glockenZahl(3))
        assertEquals("9+", HomeLogik.glockenZahl(12))
        assertEquals("Benachrichtigungen", HomeLogik.glockenLabel(0))
        assertEquals("Benachrichtigungen, 2 ungelesen", HomeLogik.glockenLabel(2))

        val liste = listOf(
            Benachrichtigung("n1", titel = "Storniert", text = "Platz 1 um 17 Uhr", angelegtAm = "2026-09-28T11:55:00Z"),
        )
        assertEquals("Neu: Storniert. Platz 1 um 17 Uhr. vor 5 Min.", HomeLogik.nachrichtLabel(liste[0], true, jetzt))
    }

    @Test
    fun offeneSpiele() {
        val o = Beispiele.offen
        assertEquals("Doppel · Platz 2 · Erika Muster", HomeLogik.offenesSpielZeile(o[0]))
        assertEquals("Doppel · Platz 2 · dein Spiel", HomeLogik.offenesSpielZeile(o[0], eigenes = true))
        assertEquals("Doppel · Platz 2 · Jemand", HomeLogik.offenesSpielZeile(o[0].copy(bucherName = " ")))
        assertEquals(setOf("b1"), HomeLogik.eigeneBuchungen(Beispiele.termine))
        assertEquals(3, HomeLogik.offeneSpiele(o + o).size)
        assertEquals("Heute, 18:00", HomeLogik.offenesSpielWann(o[0].copy(beginn = "2026-09-28T16:00:00Z"), jetzt))
        assertEquals("Morgen, 10:00", HomeLogik.offenesSpielWann(o[0].copy(beginn = "2026-09-29T08:00:00Z"), jetzt))
        assertEquals("Mi, 18:30", HomeLogik.offenesSpielWann(o[0].copy(beginn = "2026-09-30T16:30:00Z"), jetzt))
    }

    @Test
    fun zaehlerDerStartseite() {
        assertEquals("und 1 weiterer Termin", HomeLogik.weitereTermine(1))
        assertEquals("und 3 weitere Termine", HomeLogik.weitereTermine(3))
        assertEquals("1 Platz", HomeLogik.freiZaehler(1))
        assertEquals("3 Plätze", HomeLogik.freiZaehler(3))
        assertEquals(3, HomeLogik.FREI_ZEILEN)
    }

    @Test
    fun abschnittFaengtFehler() = runTest {
        assertEquals(Abschnitt.Wert(3), Abschnitt.von { 3 })
        assertEquals(Abschnitt.Fehler("Ging nicht."), Abschnitt.von<Int> { throw Meldung("Ging nicht.") })
    }
}
