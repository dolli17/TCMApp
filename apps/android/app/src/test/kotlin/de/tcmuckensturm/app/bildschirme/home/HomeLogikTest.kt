package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.TerminPerson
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
        assertEquals("mit Erika, Jonas", HomeLogik.mitText(buchung(listOf("Max", "Erika", "Jonas"))))
        assertEquals("Du hast gebucht", HomeLogik.mitText(buchung(listOf("Max"), bucher = true)))
        assertEquals("von Max", HomeLogik.mitText(buchung(emptyList(), bucher = false)))
        assertEquals("mit Erika", HomeLogik.mitText(buchung(listOf("Max", null, "", "Erika"))))
        val t = buchung(null)
        assertEquals("17:00 – 18:00", HomeLogik.zeitSpanne(t))
        assertEquals("Platz 3 · von Max", HomeLogik.terminOrt(t))
        assertEquals("Dein Termin: Heute · in 3 Stunden, 17:00 – 18:00, Platz 3 · von Max", HomeLogik.terminLabel(t, jetzt))
        // Kopf der Gruppe und gelber Marker
        assertEquals("Heute" to "in 3 Stunden", HomeLogik.terminKicker(t, jetzt))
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
    fun glockeUndNachrichten() {
        assertEquals("3", HomeLogik.glockenZahl(3))
        assertEquals("9+", HomeLogik.glockenZahl(12))
        assertEquals("Benachrichtigungen", HomeLogik.glockenLabel(0))
        assertEquals("Benachrichtigungen, 2 ungelesen", HomeLogik.glockenLabel(2))

        val liste = listOf(
            Benachrichtigung("n1", titel = "Storniert", text = "Platz 1 um 17 Uhr", angelegtAm = "2026-09-28T11:55:00Z"),
        )
        assertEquals("Neu: Storniert. Platz 1 um 17 Uhr. vor 5 Min.", HomeLogik.nachrichtLabel(liste[0], true, jetzt))
        assertTrue(HomeLogik.zeigeAlleGelesen(liste, alleGesehen = false))
        assertFalse(HomeLogik.zeigeAlleGelesen(liste, alleGesehen = true))
        assertFalse(HomeLogik.zeigeAlleGelesen(null, alleGesehen = false))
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

    // ---- Termine der Vertretenen (Teil 22, N-h) --------------------------------

    private val max = HomeLogik.selbst("max", MeinName("Max", "Muster"))

    @Test
    fun kreisFuehrtEigeneUndKinderZusammen() {
        val e = Beispiele.eltern
        val kreis = HomeLogik.kreisTermine(e.termine.wert!!, max, e.vertreten, Beispiele.jetzt)
        // Kais Training beginnt vor Max' Einzel und kommt zuerst; der gemeinsame der Geschwister steht einmal da.
        assertEquals(listOf("k1", "b1", "g1", "b2"), kreis.map { it.termin.belegungId })
        assertEquals("Kai", HomeLogik.fuerText(kreis[0]))
        assertEquals(null, HomeLogik.fuerText(kreis[1]))
        assertEquals("Kai, Lina", HomeLogik.fuerText(kreis[2]))
        assertEquals(listOf("lina"), kreis[2].auch.map { it.id })
        // Die Kennung nimmt die Person dazu.
        assertEquals("kai|g1", HomeLogik.kennung(kreis[2]))
        assertEquals(kreis.size, kreis.map(HomeLogik::kennung).toSet().size)
    }

    @Test
    fun geschwisterImSelbenTerminOhneEigenen() {
        val e = Beispiele.eltern
        val kreis = HomeLogik.kreisTermine(emptyList(), max, e.vertreten, Beispiele.jetzt)
        val g = kreis.single { it.termin.belegungId == "g1" }
        assertEquals("kai", g.person.id)
        assertEquals("Kai, Lina", HomeLogik.fuerText(g))
    }

    @Test
    fun aufteilenInKarteZeilenUndRest() {
        val e = Beispiele.eltern
        val (erster, zeilen, weitere) = HomeLogik.aufteilen(HomeLogik.kreisTermine(e.termine.wert!!, max, e.vertreten, Beispiele.jetzt))
        assertEquals("k1", erster?.termin?.belegungId)
        // Unter der Karte nur Termine der Kinder; der eigene b2 zaehlt in "weitere".
        assertEquals(listOf("g1"), zeilen.map { it.termin.belegungId })
        assertEquals(2, weitere)
        assertEquals(Triple(null, emptyList<Any>(), 0), HomeLogik.aufteilen(emptyList()))
    }

    /**
     * Z-i (Teil 23): In den Zeilen steht je Person hoechstens ein Termin, ihr
     * naechster. Ein Kind mit vielen Terminen verdraengt das Geschwisterkind nicht.
     */
    @Test
    fun jePersonHoechstensEineZeile() {
        fun b(id: String, tag: Int) = MeineBuchung(
            belegungId = id,
            beginn = "2026-10-%02dT15:00:00Z".format(tag),
            ende = "2026-10-%02dT16:00:00Z".format(tag),
            platzName = "Platz 1",
        )
        val vertreten = listOf(
            VertreteneTermine(Beispiele.kai, buchungen = listOf(b("k1", 1), b("k2", 2), b("k3", 3), b("k4", 4))),
            VertreteneTermine(Beispiele.lina, buchungen = listOf(b("l1", 5), b("l2", 6))),
        )
        val kreis = HomeLogik.kreisTermine(listOf(b("m1", 7)), max, vertreten, Beispiele.jetzt)
        val (erster, zeilen, weitere) = HomeLogik.aufteilen(kreis)
        assertEquals("k1", erster?.termin?.belegungId)
        // Kai mit seinem naechsten Termin nach der Karte, Lina mit ihrem; der eigene m1 steht nie in den Zeilen.
        assertEquals(listOf("k2", "l1"), zeilen.map { it.termin.belegungId })
        // k3, k4, l2 und m1 zaehlen in "und N weitere Termine".
        assertEquals(4, weitere)
        assertEquals(kreis.size, 1 + zeilen.size + weitere)
    }

    /** Hoechstens drei Zeilen, auch bei vier Kindern; massgeblich ist die erste Person des Termins. */
    @Test
    fun hoechstensDreiZeilenUndErstePersonZaehlt() {
        fun b(id: String, tag: Int) = MeineBuchung(
            belegungId = id,
            beginn = "2026-10-%02dT15:00:00Z".format(tag),
            ende = "2026-10-%02dT16:00:00Z".format(tag),
        )
        fun kind(id: String) = IchPerson(id, id.replaceFirstChar { it.uppercase() }, "Muster", minderjaehrig = true, mitglied = true, art = "vertretung")
        val geteilt = b("g", 2)
        val vertreten = listOf(
            VertreteneTermine(kind("a"), buchungen = listOf(b("a1", 1), geteilt, b("a3", 3))),
            VertreteneTermine(kind("b"), buchungen = listOf(geteilt, b("b4", 4))),
            VertreteneTermine(kind("c"), buchungen = listOf(b("c5", 5))),
            VertreteneTermine(kind("d"), buchungen = listOf(b("d6", 6))),
        )
        val (erster, zeilen, weitere) = HomeLogik.aufteilen(HomeLogik.kreisTermine(emptyList(), max, vertreten, Beispiele.jetzt))
        assertEquals("a1", erster?.termin?.belegungId)
        // g gehoert A (erste Person, B steht in `auch`); B bekommt deshalb noch b4.
        assertEquals(listOf("g", "b4", "c5"), zeilen.map { it.termin.belegungId })
        assertEquals(2, weitere)
    }

    @Test
    fun ohneKinderWieBisher() {
        val kreis = HomeLogik.kreisTermine(Beispiele.termine, max, emptyList(), Beispiele.jetzt)
        assertEquals(listOf("b1", "b2"), kreis.map { it.termin.belegungId })
        assertTrue(kreis.all { HomeLogik.fuerText(it) == null })
        assertEquals("mit Erika Muster", HomeLogik.mitText(kreis[0]))
    }

    @Test
    fun texteAmTerminEinesKindes() {
        val e = Beispiele.eltern
        val kreis = HomeLogik.kreisTermine(e.termine.wert!!, max, e.vertreten, Beispiele.jetzt)
        assertEquals("Kai hat gebucht", HomeLogik.gebuchtText(kreis[0]))
        assertEquals("Kai hat gebucht", HomeLogik.mitText(kreis[0]))
        assertEquals("Du hast gebucht", HomeLogik.gebuchtText(kreis[1]))
        assertEquals("KM", HomeLogik.kreisInitialen(kreis[0], e.name, e.vertreten))
        assertEquals("MM", HomeLogik.kreisInitialen(kreis[1], e.name, e.vertreten))
        assertTrue(HomeLogik.kreisLabel(kreis[0], Beispiele.jetzt).startsWith("Termin von Kai: Heute"))
        assertTrue(HomeLogik.kreisLabel(kreis[1], Beispiele.jetzt).startsWith("Dein Termin: "))
    }

    /** Ein Tipp stellt den Umschalter auf die Person des Termins, wenn nicht schon fuer sie gehandelt wird. */
    @Test
    fun wechselZiel() {
        val kai = TerminPerson("kai", "Kai", false)
        assertEquals("kai", HomeLogik.wechselZiel(kai, "max"))
        assertEquals(null, HomeLogik.wechselZiel(kai, "kai"))
        assertEquals("max", HomeLogik.wechselZiel(max, "kai"))
        assertEquals(null, HomeLogik.wechselZiel(max, "max"))
        assertEquals(null, HomeLogik.wechselZiel(HomeLogik.selbst(null, null), "kai"))
    }

    @Test
    fun veranstaltungenDerKinder() {
        val e = Beispiele.eltern
        val liste = HomeLogik.vertreteneEvents(e.vertreten, Beispiele.jetzt)
        assertEquals(listOf("e2"), liste.map { it.event.id })
        assertEquals(listOf("kai", "lina"), liste[0].fuer.map { it.first.id })
        assertEquals("Kai (Warteliste), Lina", HomeLogik.eventFuerText(liste[0]))
        assertTrue(HomeLogik.eventKreisLabel(liste[0]).startsWith("Veranstaltung von Kai (Warteliste), Lina: "))
        // Nicht angemeldet, abgesagt oder vorbei: nicht dabei.
        val p = IchPerson("p", "P", "X", art = "vertretung")
        val ev = Beispiele.events[1]
        val nicht = listOf(
            ev.copy(id = "a", meinStand = null),
            ev.copy(id = "b", stand = "abgesagt"),
            ev.copy(id = "c", beginn = "2026-09-01T07:00:00Z", ende = "2026-09-01T09:00:00Z"),
        )
        assertTrue(HomeLogik.vertreteneEvents(listOf(VertreteneTermine(p, events = nicht)), Beispiele.jetzt).isEmpty())
        // Hoechstens drei.
        val viele = (1..5).map { ev.copy(id = "v$it") }
        assertEquals(3, HomeLogik.vertreteneEvents(listOf(VertreteneTermine(p, events = viele)), Beispiele.jetzt).size)
    }
}
