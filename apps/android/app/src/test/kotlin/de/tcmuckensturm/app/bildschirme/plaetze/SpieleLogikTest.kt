package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.Beispiele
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

    @Test
    fun reihenfolge() {
        assertEquals(listOf(SpieleAbschnitt.MEINE, SpieleAbschnitt.OFFEN), SpieleLogik.abschnitte(offeneZuerst = false))
        assertEquals(listOf(SpieleAbschnitt.OFFEN, SpieleAbschnitt.MEINE), SpieleLogik.abschnitte(offeneZuerst = true))
    }

    @Test
    fun deineTermine() {
        assertEquals(listOf("b1", "b2"), SpieleLogik.termine(termine, jetzt).map { it.belegungId })
        assertEquals(setOf("b1"), SpieleLogik.eigene(termine))
        assertEquals("1 Buchung", SpieleLogik.terminZaehler(1))
        assertEquals("2 Buchungen", SpieleLogik.terminZaehler(2))
        assertEquals("Platz 3 · Einzel", SpieleLogik.terminTitel(termine[0]))
        assertEquals("mit Erika Muster", SpieleLogik.terminZeile(termine[0]))
        assertEquals("nur du", SpieleLogik.terminZeile(termine[0].copy(spieler = listOf("Max Muster"))))
        assertEquals("du bist eingetragen · gebucht von Jonas Weber", SpieleLogik.terminZeile(termine[1]))
        assertEquals("Heute, 17:00 – 18:00, Platz 3 · Einzel, mit Erika Muster", SpieleLogik.terminLabel(termine[0], jetzt))
    }

    @Test
    fun laeuftAbBeginn() {
        assertFalse(SpieleLogik.laeuft(termine[0], jetzt))
        val spaeter = Zeit.datum("2026-09-28T15:30:00Z")!!
        assertTrue(SpieleLogik.laeuft(termine[0], spaeter))
        assertTrue(SpieleLogik.terminLabel(termine[0], spaeter).endsWith(", läuft"))
    }

    @Test
    fun offeneSpiele() {
        val o = offen[0]
        assertEquals("Doppel · 1 von 3 dabei", SpieleLogik.besetzung(o))
        assertEquals("Platz 2 · Doppel · 1 von 3 dabei", SpieleLogik.ortUndBesetzung(o))
        assertEquals("Erika Muster sucht 2 Mitspieler", SpieleLogik.offenesSpielText(o, emptySet()).kopf)
        assertEquals("Du suchst 2 Mitspieler", SpieleLogik.offenesSpielText(o, setOf("o1")).kopf)
        assertTrue(SpieleLogik.darfMitspielen(o, emptySet(), jetzt))
        // Nicht beim eigenen, schon besetzten oder begonnenen Spiel
        assertFalse(SpieleLogik.darfMitspielen(o, setOf("o1"), jetzt))
        assertFalse(SpieleLogik.darfMitspielen(o.copy(frei = 0), emptySet(), jetzt))
        assertFalse(SpieleLogik.darfMitspielen(offen[1], emptySet(), jetzt))
        assertFalse(SpieleLogik.darfMitspielen(o, emptySet(), Zeit.datum("2026-09-28T16:00:00Z")!!))
        assertEquals("Mitspielen: Doppel Heute 18:00", SpieleLogik.mitspielenLabel(o, jetzt))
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

    // ---- Handeln ohne Umschalter (Entscheidung 13.12.2026) ----

    private val ich = de.tcmuckensturm.kern.IchPerson("ich", "Lucas", "Beispiel", mitglied = true, art = "selbst")
    private val kai = de.tcmuckensturm.kern.IchPerson("kai", "Kai", "Beispiel", mitglied = true, art = "vertretung")

    private fun termin(id: String, beginn: String, bucher: Boolean) = de.tcmuckensturm.app.daten.MeineBuchung(
        belegungId = id, beginn = beginn, ende = beginn, binBucher = bucher, bucherName = "Max", spieler = emptyList(),
    )

    @Test
    fun kreisTermineEigeneSichtGehtVorKinderMitNamenNachBeginn() {
        val gemeinsam = termin("g", "2026-10-30T10:00:00Z", bucher = true)
        val kaiAllein = termin("k", "2026-10-29T10:00:00Z", bucher = false)
        val liste = SpieleLogik.kreisTermine(
            "ich",
            listOf(kai to listOf(gemeinsam.copy(binBucher = false), kaiAllein), ich to listOf(gemeinsam)),
        )
        assertEquals(listOf("k", "g"), liste.map { it.belegungId })
        assertEquals("Kai", liste[0].fuerName)
        assertEquals("kai", liste[0].fuerId)
        assertNull(liste[1].fuerName)
        assertTrue(liste[1].binBucher == true)
    }

    @Test
    fun terminMarkerUndZeileNennenDasKind() {
        val k = termin("k", "2026-10-29T10:00:00Z", bucher = true).copy(fuerId = "kai", fuerName = "Kai")
        assertEquals("Gebucht für Kai", SpieleLogik.terminMarker(k))
        assertEquals("nur Kai", SpieleLogik.terminZeile(k))
        val dabei = k.copy(binBucher = false)
        assertEquals("Kai ist dabei", SpieleLogik.terminMarker(dabei))
        assertEquals("Kai ist eingetragen · gebucht von Max", SpieleLogik.terminZeile(dabei))
        assertEquals("Dein Spiel", SpieleLogik.terminMarker(k.copy(fuerId = null, fuerName = null)))
    }

    @Test
    fun kreisOffeneMarkiertWerDabeiIst() {
        val offen = listOf(
            de.tcmuckensturm.app.daten.OffenesSpiel("a", "2026-10-29T10:00:00Z", "2026-10-29T11:00:00Z", binDabei = false),
            de.tcmuckensturm.app.daten.OffenesSpiel("b", "2026-10-29T10:00:00Z", "2026-10-29T11:00:00Z", binDabei = true),
            de.tcmuckensturm.app.daten.OffenesSpiel("c", "2026-10-29T10:00:00Z", "2026-10-29T11:00:00Z", binDabei = false),
        )
        val meine = listOf(
            termin("a", "2026-10-29T10:00:00Z", bucher = false).copy(fuerId = "kai", fuerName = "Kai"),
            termin("b", "2026-10-29T10:00:00Z", bucher = false),
        )
        val r = SpieleLogik.kreisOffene(offen, meine)
        assertTrue(r[0].binDabei == true)
        assertEquals("Kai", r[0].kindName)
        assertTrue(r[1].binDabei == true)
        assertNull(r[1].kindName)
        assertFalse(r[2].binDabei == true)
    }

    @Test
    fun mitspielenFuerEinKindGehtAnDieQuelle() = runTest {
        val q = SpieleAttrappe()
        val s = SpieleModell(q, uhr = { Beispiele.jetzt }, bereich = TestScope(testScheduler), live = false)
        s.mitspielen(Beispiele.offen.first(), "kai")
        advanceUntilIdle()
        assertEquals(listOf("${Beispiele.offen.first().belegungId} für kai"), q.beigetreten)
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

    override suspend fun spieleMit(belegungId: String, fuer: String?): PlatzErgebnis {
        beitretenFehler?.let { return PlatzErgebnis(false, it) }
        beigetreten += belegungId + (fuer?.let { " für $it" } ?: "")
        return PlatzErgebnis(true, "Du spielst mit.")
    }
}
