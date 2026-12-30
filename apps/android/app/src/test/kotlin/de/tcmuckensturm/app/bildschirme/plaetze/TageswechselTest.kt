package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Planmeldung
import de.tcmuckensturm.app.daten.Planmeldung.Art
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.PlatzQuelle
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Zeit
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Wie lange der Plan beim Tageswechsel auf sich warten laesst und was dafuer hinausgeht. Jede Antwort braucht 120 ms,
 * hoechstens fuenf Anfragen laufen zugleich, die Uhr ist gestellt.
 */
class TageswechselTest {
    private class Netz(val innen: PlatzAttrappe = PlatzAttrappe(), val planMs: Long = 120) : PlatzQuelle by innen {
        private val leitung = Semaphore(5)
        val gefragt = mutableListOf<String>()
        var planFehler: String? = null

        /** Gesetzt, dauert der naechste Tagesplan einmal so lange. */
        var naechsterPlanMs: Long? = null

        private suspend fun <T> rpc(name: String, dauer: Long = 120, antwort: suspend () -> T): T {
            gefragt += name
            return leitung.withPermit {
                // Was der Server liest, steht fest, bevor die Antwort unterwegs ist.
                val r = runCatching { antwort() }
                delay(dauer)
                r.getOrThrow()
            }
        }

        override suspend fun plaetze() = rpc("plaetze", antwort = innen::plaetze)
        override suspend fun kontingent() = rpc("kontingent", antwort = innen::kontingent)
        override suspend fun buchungsregeln() = rpc("regeln", antwort = innen::buchungsregeln)
        override suspend fun buchungsarten() = rpc("arten", antwort = innen::buchungsarten)
        override suspend fun blockungsarten() = rpc("sperrarten", antwort = innen::blockungsarten)
        override suspend fun verzeichnis() = rpc("verzeichnis", antwort = innen::verzeichnis)
        override suspend fun ich() = rpc("ich", antwort = innen::ich)
        override suspend fun tagesplan(tag: String) = rpc("plan+${tage.indexOf(tag)}", (naechsterPlanMs ?: planMs).also { naechsterPlanMs = null }) {
            planFehler?.let { throw Meldung(it) }
            innen.tagesplan(tag)
        }

        /** Was seit dem letzten Mal hinausging. */
        fun neu() = gefragt.toList().also { gefragt.clear() }
    }

    /** Der Bildschirm: Er laedt nach jedem Wechsel und bricht dabei ab, was fuer den Tag davor noch wartet. */
    private class Schirm(private val test: TestScope, val netz: Netz) {
        private val bereich: CoroutineScope get() = test.backgroundScope
        val m = PlaetzeModell(netz, uhr = { PlatzAttrappe.JETZT.plusMillis(test.currentTime) }, bereich = bereich)
        private var laden: Job? = null
        private var kanal: Job? = null

        fun erscheine() {
            laden?.cancel()
            laden = bereich.launch { m.tagLaden() }
            kanal = bereich.launch { m.beobachte() }
            test.runCurrent()
        }

        fun verschwinde() {
            laden?.cancel()
            kanal?.cancel()
            m.veraltet()
        }

        fun tippe(tag: String) {
            m.waehleTag(tag)
            laden?.cancel()
            laden = bereich.launch { m.tagLaden() }
            test.runCurrent()
        }

        /** Millisekunden, bis der gewaehlte Tag dasteht. */
        fun bisErSteht(): Long {
            val seit = test.currentTime
            while (m.geladenFuer != m.datum) {
                check(test.currentTime - seit < 5_000) { "Der Tag kommt nicht: ${m.ladeFehler}" }
                test.warte(1)
            }
            return test.currentTime - seit
        }

        fun melde(art: Art, id: String?, tag: String? = null, sperrung: Boolean = false, warten: Long = 3_000) {
            val beginn = tag?.let { Zeit.berlinTime(it, 10 * 60) }
            check(netz.innen.aenderungen.tryEmit(Planmeldung(art, id, beginn, beginn?.plusSeconds(3_600), sperrung)))
            test.warte(warten)
        }
    }

    private companion object {
        val tage = PlaetzeLogik.tage(PlatzAttrappe.TAG, 7)
        val ALLES = setOf("plaetze", "kontingent", "regeln", "arten", "sperrarten", "verzeichnis", "ich", "plan+0")

        fun TestScope.warte(ms: Long) {
            advanceTimeBy(ms)
            runCurrent()
        }
    }

    private fun TestScope.schirm(netz: Netz = Netz()) = Schirm(this, netz).apply {
        erscheine()
        bisErSteht()
        warte(2_000)
        netz.neu()
    }

    private fun buchung(id: String, tag: String) = PlatzAttrappe.FREMD.copy(
        belegungId = id, platzId = "p2", beginn = Zeit.iso(Zeit.berlinTime(tag, 17 * 60)), ende = Zeit.iso(Zeit.berlinTime(tag, 18 * 60)),
    )

    // ---- Tageswechsel ----------------------------------------------------------------

    @Test
    fun beimErstenMalAllesUndDerNaechsteTag() = runTest {
        val s = Schirm(this, Netz())
        s.erscheine()
        assertEquals("acht Anfragen, fuenf zugleich", 240, s.bisErSteht())
        warte(1_000)
        assertEquals(ALLES + "plan+1", s.netz.neu().also { assertEquals(9, it.size) }.toSet())
    }

    /** Vorher: 24 Anfragen und zweimal warten. */
    @Test
    fun hinUndZurueckOhneWarten() = runTest {
        val s = schirm()
        s.tippe(tage[1])
        assertEquals(0, s.bisErSteht())
        assertFalse(s.m.laedt)
        s.tippe(tage[0])
        assertEquals(0, s.bisErSteht())
        warte(1_000)
        assertEquals(listOf("plan+2"), s.netz.neu())
    }

    @Test
    fun fuenfTageWeiterOhneWarten() = runTest {
        val s = schirm()
        for (i in 1..5) {
            s.tippe(tage[i])
            assertEquals("Tag $i", 0, s.bisErSteht())
            warte(1_000)
        }
        assertEquals("je Wechsel nur der Tag danach", (2..6).map { "plan+$it" }, s.netz.neu())
    }

    /** Ein Tag, der noch nicht bereitliegt, wartet nur auf seinen Plan. Schnelles Tippen laedt nichts doppelt. */
    @Test
    fun unbekannterTagWartetNurAufSeinenPlan() = runTest {
        val s = schirm()
        s.tippe(tage[4])
        assertTrue(s.m.laedt)
        assertEquals(120, s.bisErSteht())
        warte(10)
        s.tippe(tage[5])
        assertEquals("schon unterwegs", 110, s.bisErSteht())
        warte(1_000)
        assertEquals(listOf("plan+4", "plan+5", "plan+3", "plan+6"), s.netz.neu())

        val langsam = schirm(Netz(planMs = 300))
        langsam.tippe(tage[4])
        assertEquals("sonst wartet er auf nichts", 300, langsam.bisErSteht())
    }

    /** Nach zehn Sekunden steht der gehaltene Plan sofort da und laedt dahinter neu. Beitritte meldet kein Kanal. */
    @Test
    fun gehaltenerPlanFrischtStillAuf() = runTest {
        val s = schirm()
        warte(20_000)
        s.netz.innen.andereTage[tage[1]] = listOf(buchung("neu", tage[1]))
        s.tippe(tage[1])
        assertEquals(tage[1], s.m.geladenFuer)
        assertFalse(s.m.laedt)
        s.m.auswahl = Auswahl("p2", 17 * 60, 21 * 60)
        warte(120)
        assertEquals(listOf("neu"), s.m.belegung.map { it.belegungId })
        assertNull("die Zeit ist inzwischen weg", s.m.auswahl)
        assertEquals(NICHT_FREI, s.m.meldung?.text)
        warte(1_000)
        assertEquals(listOf("plan+1", "plan+2"), s.netz.neu())
    }

    @Test
    fun spaeteAntwortZeigtNichtDenAltenTag() = runTest {
        val s = schirm()
        s.netz.innen.andereTage[tage[4]] = listOf(buchung("vier", tage[4]))
        s.netz.innen.andereTage[tage[6]] = listOf(buchung("sechs", tage[6]))
        s.tippe(tage[4])
        warte(60)
        s.tippe(tage[6])
        warte(60)
        assertEquals("die Antwort fuer den alten Tag ist da", tage[0], s.m.geladenFuer)
        warte(60)
        assertEquals(tage[6], s.m.geladenFuer)
        assertEquals(listOf("sechs"), s.m.belegung.map { it.belegungId })
        s.netz.neu()
        s.tippe(tage[4])
        assertEquals("umsonst war sie nicht", 0, s.bisErSteht())
        assertEquals(listOf("vier"), s.m.belegung.map { it.belegungId })
    }

    @Test
    fun ladefehlerBeimAuffrischenStehtUeberDemGehaltenenPlan() = runTest {
        val s = schirm()
        warte(20_000)
        s.netz.planFehler = "Keine Verbindung zum Server."
        s.tippe(tage[1])
        warte(1_000)
        assertEquals("Keine Verbindung zum Server.", s.m.ladeFehler)
        assertEquals(tage[1], s.m.geladenFuer)
        s.netz.planFehler = null
        s.tippe(tage[0])
        warte(1_000)
        assertNull(s.m.ladeFehler)
    }

    /** Das Vorladen scheiterte still. Waehlt man den Tag, laedt er; es steht kein Fehler da. */
    @Test
    fun gescheitertesVorladenIstKeinFehler() = runTest {
        val s = schirm()
        s.netz.planFehler = "Keine Verbindung zum Server."
        s.tippe(tage[1])
        warte(1_000)
        assertNull(s.m.ladeFehler)
        s.netz.planFehler = null
        s.tippe(tage[2])
        assertNull(s.m.ladeFehler)
        assertTrue(s.m.laedt)
        assertEquals(120, s.bisErSteht())
    }

    /** Was aeltere Fragen noch ergeben, aendert nichts daran, wie die letzte ausging. */
    @Test
    fun esZaehltWieDieLetzteFrageAusging() = runTest {
        val s = schirm()
        s.netz.naechsterPlanMs = 1_000
        s.m.vonHand()
        warte(10)
        s.netz.planFehler = "Keine Verbindung zum Server."
        s.m.vonHand()
        warte(600)
        assertEquals("Keine Verbindung zum Server.", s.m.ladeFehler)
        warte(1_000)
        assertEquals("die aeltere Antwort ist da", "Keine Verbindung zum Server.", s.m.ladeFehler)

        s.netz.naechsterPlanMs = 1_000
        s.m.vonHand()
        warte(10)
        s.netz.planFehler = null
        s.m.vonHand()
        warte(600)
        assertNull(s.m.ladeFehler)
        warte(1_000)
        assertNull("der aeltere Fehler ist da", s.m.ladeFehler)
    }

    /** Was sich waehrend des Ladens aendert, steht vielleicht nicht in der Antwort. */
    @Test
    fun waehrendDesLadensVeraltet() = runTest {
        val s = schirm()
        s.m.vonHand()
        warte(10)
        s.netz.innen.belegung += buchung("neu", tage[0])
        s.m.veraltet()
        backgroundScope.launch { s.m.holen() }
        warte(1_000)
        assertTrue(s.m.belegung.any { it.belegungId == "neu" })
        assertEquals(2, s.netz.neu().count { it == "plan+0" })
    }

    // ---- Rechte und Regeln -----------------------------------------------------------

    @Test
    fun rechteUndRegelnKommenFrischWieder() = runTest {
        val s = schirm()
        s.netz.innen.platzrechte = true
        s.m.imVordergrund()
        warte(1_000)
        assertEquals(ALLES, s.netz.neu().also { assertEquals(8, it.size) }.toSet())
        assertTrue(s.m.darfPlaetze)

        s.netz.innen.platzrechte = false
        s.m.vonHand()
        warte(1_000)
        assertEquals(8, s.netz.neu().size)
        assertFalse(s.m.darfPlaetze)

        s.netz.innen.platzrechte = true
        warte(Duration.ofMinutes(5).toMillis())
        s.tippe(tage[1])
        assertEquals("darauf wartet niemand", 0, s.bisErSteht())
        warte(1_000)
        assertTrue(s.m.darfPlaetze)
    }

    /** Ohne Kanal hat niemand hingesehen: Der gezeigte Tag laedt neu, und auch der gehaltene gilt nicht mehr als frisch. */
    @Test
    fun zurueckAufDemTab() = runTest {
        val s = schirm()
        s.verschwinde()
        s.erscheine()
        assertEquals(tage[0], s.m.geladenFuer)
        warte(1_000)
        assertEquals(listOf("plan+0", "kontingent", "plan+1"), s.netz.neu())
    }

    // ---- Realtime --------------------------------------------------------------------

    @Test
    fun meldungLaedtNurWasBetroffenIst() = runTest {
        val s = schirm()
        s.melde(Art.NEU, "x", tage[3], sperrung = true)
        assertEquals("ein Tag, den hier niemand haelt", emptyList<String>(), s.netz.neu())
        s.melde(Art.NEU, "x", tage[3])
        assertEquals("vielleicht die eigene", listOf("kontingent"), s.netz.neu())
        s.netz.innen.belegung -= PlatzAttrappe.EIGENE
        s.melde(Art.GEAENDERT, "eigen", tage[3])
        assertEquals("verlegt: nur die Kennung verraet den alten Tag", listOf("plan+0", "kontingent"), s.netz.neu())
        s.netz.innen.belegung += buchung("x", tage[0])
        s.melde(Art.GEAENDERT, "x", tage[0])
        assertEquals("hierher verlegt", listOf("plan+0", "kontingent"), s.netz.neu())
        s.netz.innen.belegung += buchung("neu", tage[0])
        s.melde(Art.NEU, "neu", tage[0])
        assertEquals("wem sie gehoert, steht nicht darin", listOf("plan+0", "kontingent"), s.netz.neu())
        s.melde(Art.NEU, "neu", tage[0])
        assertEquals("steht schon da", listOf("kontingent"), s.netz.neu())
        s.netz.innen.belegung = s.netz.innen.belegung.dropLast(1)
        s.melde(Art.WEG, "neu")
        assertEquals("geloescht: nur die Kennung", listOf("plan+0", "kontingent"), s.netz.neu())
        s.melde(Art.WEG, "neu", tage[0])
        assertEquals("fehlt schon", listOf("kontingent"), s.netz.neu())
        s.melde(Art.NEU, "sperre2", tage[0], sperrung = true)
        assertEquals("eine Sperrung", listOf("plan+0"), s.netz.neu())
        s.melde(Art.GEAENDERT, "ohne Zeit")
        assertEquals("im Zweifel beides", listOf("plan+0", "kontingent"), s.netz.neu())
    }

    /** Ein gehaltener Tag laedt erst, wenn man ihn ansieht, dann aber auch in den ersten zehn Sekunden. */
    @Test
    fun meldungFuerEinenGehaltenenTag() = runTest {
        val s = schirm()
        s.netz.innen.kontingent = Kontingent(0, 0)
        s.m.vonHand()
        warte(1_000)
        s.tippe(tage[1])
        warte(1_000)
        s.tippe(tage[0])
        warte(1_000)
        s.netz.neu()
        s.netz.innen.andereTage[tage[1]] = listOf(buchung("neu", tage[1]))
        s.melde(Art.NEU, "neu", tage[1])
        assertEquals("ohne Grenze ist nichts zu tun", emptyList<String>(), s.netz.neu())
        s.tippe(tage[1])
        assertEquals(0, s.bisErSteht())
        assertEquals(listOf("plan+1"), s.netz.neu())
        warte(120)
        assertEquals(listOf("neu"), s.m.belegung.map { it.belegungId })
    }

    /** Der Kanal war weg: Was dabei geschah, meldet niemand nach. Der gezeigte Tag laedt einmal, die anderen beim Ansehen. */
    @Test
    fun nachEinerUnterbrechungGiltNichtsMehr() = runTest {
        val s = schirm()
        s.netz.innen.belegung += buchung("verpasst", tage[0])
        s.melde(Art.GEAENDERT, null)
        assertEquals(listOf("plan+0", "kontingent"), s.netz.neu())
        assertTrue(s.m.belegung.any { it.belegungId == "verpasst" })
        s.tippe(tage[1])
        assertEquals("gehalten, aber veraltet", 0, s.bisErSteht())
        assertTrue("plan+1" in s.netz.neu())
    }

    @Test
    fun kontingentKommtMitDerEigenenBuchung() = runTest {
        val s = schirm()
        s.netz.innen.belegung += buchung("web", tage[0]).copy(istEigene = true)
        s.netz.innen.kontingent = Kontingent(3, 3)
        s.melde(Art.NEU, "web", tage[0])
        assertEquals(listOf("plan+0", "kontingent"), s.netz.neu())
        assertTrue(s.m.kontingentAus)
        // An einem Tag, den hier niemand haelt, ist gerade eine eigene weggefallen.
        s.netz.innen.kontingent = Kontingent(2, 3)
        s.melde(Art.WEG, "irgendwo", tage[6])
        assertEquals(listOf("kontingent"), s.netz.neu())
        assertFalse(s.m.kontingentAus)
        // Der Plan zeigt sie schon, das Kontingent ist aber aelter.
        s.netz.innen.belegung += buchung("web2", tage[0]).copy(istEigene = true)
        s.netz.innen.kontingent = Kontingent(3, 3)
        warte(20_000)
        s.tippe(tage[1])
        warte(1_000)
        s.tippe(tage[0])
        warte(1_000)
        s.netz.neu()
        s.melde(Art.NEU, "web2", tage[0])
        assertEquals(listOf("kontingent"), s.netz.neu())
        assertTrue(s.m.kontingentAus)
    }

    /** Einem Doppel an einem anderen Tag beigetreten: Der gehaltene Plan nennt die Buchung noch fremd. */
    @Test
    fun beigetretenZaehltAuchAnderswo() = runTest {
        val s = schirm()
        s.netz.innen.andereTage[tage[1]] = listOf(buchung("doppel", tage[1]))
        s.m.vonHand()
        warte(20_000)
        s.tippe(tage[1])
        warte(1_000)
        s.tippe(tage[0])
        warte(1_000)
        s.netz.neu()
        for (art in listOf(Art.WEG, Art.GEAENDERT)) {
            s.netz.innen.kontingent = if (art == Art.WEG) Kontingent(2, 3) else Kontingent(3, 3)
            s.melde(art, "doppel", tage[1])
            assertEquals(listOf("kontingent"), s.netz.neu())
            assertEquals(art != Art.WEG, s.m.kontingentAus)
        }
        // Ein eigenes Spiel ist vorbei. Das meldet niemand.
        s.netz.innen.kontingent = Kontingent(2, 3)
        warte(20_000)
        s.tippe(tage[1])
        warte(1_000)
        assertFalse(s.m.kontingentAus)
    }

    /** Mit dem Bildschirm endet auch, was noch auf die Drossel wartet. */
    @Test
    fun ohneBildschirmLaedtNichts() = runTest {
        val s = schirm()
        s.melde(Art.NEU, "b", tage[0], warten = 0)
        s.melde(Art.NEU, "c", tage[0], warten = 10)
        s.netz.neu()
        s.melde(Art.NEU, "d", tage[0], warten = 0)
        s.verschwinde()
        warte(5_000)
        assertEquals(emptyList<String>(), s.netz.neu())
    }

    /** Eine Serienanlage: sechzig Meldungen, hoechstens ein Laden je Sekunde. */
    @Test
    fun serieLaedtHoechstensEinmalJeSekunde() = runTest {
        val s = schirm()
        repeat(60) {
            s.netz.innen.aenderungen.tryEmit(Planmeldung(Art.NEU, "serie$it", Zeit.berlinTime(tage[0], 600), Zeit.berlinTime(tage[0], 660), sperrung = true))
            warte(50)
        }
        warte(3_000)
        assertTrue("${s.netz.gefragt}", s.netz.gefragt.size in 2..4)
        assertEquals(setOf("plan+0"), s.netz.neu().toSet())
        repeat(60) {
            s.netz.innen.aenderungen.tryEmit(
                Planmeldung(Art.NEU, "serie$it", Zeit.berlinTime(tage[5], 600), Zeit.berlinTime(tage[5], 660), sperrung = true),
            )
        }
        warte(3_000)
        assertEquals(emptyList<String>(), s.netz.neu())
    }

    // ---- Eigene Vorgaenge ------------------------------------------------------------

    private suspend fun PlaetzeModell.bucheP2(tag: String) = buchen("p2", tag, 17 * 60, "einzel", listOf("m1"), emptyList(), sucht = false)

    private fun meine(tag: String) = buchung("meine", tag).copy(
        artSchluessel = "einzel", istEigene = true, spielerIds = listOf("m1"), gaeste = emptyList(),
    )

    /** Die eigene Meldung kommt, waehrend der Plan schon laedt, oder kurz danach. Vorher: 16 Anfragen. */
    @Test
    fun eigeneBuchungLaedtEinmal() = runTest {
        for (spaeter in listOf(50L, 500L)) {
            val s = schirm()
            s.netz.innen.belegung += meine(tage[0])
            assertEquals(Knopfstand.Erfolg, s.m.bucheP2(tage[0]))
            warte(spaeter)
            s.melde(Art.NEU, "meine", tage[0])
            assertEquals(listOf("plan+0", "kontingent", "kontingent"), s.netz.neu())
            assertTrue(s.m.belegung.any { it.belegungId == "meine" })

            s.netz.innen.stornoAntwort = PlatzErgebnis(true, "Buchung storniert.")
            s.netz.innen.belegung = s.netz.innen.belegung.dropLast(1)
            assertTrue(s.m.stornieren("meine", "") is Knopfstand.Geschafft)
            warte(spaeter)
            s.melde(Art.WEG, "meine", tage[0])
            assertEquals(listOf("plan+0", "kontingent", "kontingent"), s.netz.neu())
        }
    }

    /** Meist ist die Meldung schneller als die Antwort auf die eigene Aktion. */
    @Test
    fun meldungVorDerAntwortLaedtEinmal() = runTest {
        val s = schirm()
        s.netz.innen.schreibenMs = 400
        backgroundScope.launch { s.m.bucheP2(tage[0]) }
        warte(100)
        s.netz.innen.belegung += meine(tage[0])
        s.melde(Art.NEU, "meine", tage[0])
        assertEquals(listOf("plan+0", "kontingent"), s.netz.neu())
        assertTrue(s.m.belegung.any { it.belegungId == "meine" })
    }

    /** Ein Beitritt, den der gehaltene Plan nicht kennt: Das Blatt darf niemanden austragen, den es nicht zeigt. */
    @Test
    fun altesBlattTraegtNiemandenAus() = runTest {
        val s = schirm()
        s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]))
        s.m.vonHand()
        warte(1_000)
        s.tippe(tage[1])
        warte(1_000)
        s.tippe(tage[0])
        s.tippe(tage[1])
        s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]).copy(spielerIds = listOf("m1", "m2")))
        s.m.oeffne(s.m.belegung.single())
        val stand = s.m.speichern("meine", emptyList(), emptyList())
        assertEquals(BELEGUNG_NEU, (stand as Knopfstand.Gescheitert).fehler.text)
        s.netz.planFehler = "Keine Verbindung zum Server."
        assertTrue("ungeprueft geht nichts hinaus", (s.m.speichern("meine", emptyList(), emptyList()) as Knopfstand.Gescheitert).fehler.erneut)
        s.netz.planFehler = null
        assertEquals(emptyList<String>(), s.netz.innen.geschrieben)
        s.m.vonHand()
        warte(1_000)
        s.m.schliesseFenster()
        s.m.oeffne(s.m.belegung.single())
        assertTrue(s.m.speichern("meine", listOf("m2"), emptyList()) is Knopfstand.Geschafft)
        assertEquals(listOf("update_booking_players:meine"), s.netz.innen.geschrieben)
    }

    /** Die Sperrung liegt inzwischen woanders. Wer nur den Grund aendert, darf sie nicht zurueckschieben. */
    @Test
    fun altesBlattVerschiebtKeineSperrung() = runTest {
        val s = schirm(Netz(PlatzAttrappe(platzrechte = true)))
        val alt = PlatzAttrappe.SPERRE.copy(belegungId = "s", beginn = Zeit.iso(Zeit.berlinTime(tage[1], 600)), ende = Zeit.iso(Zeit.berlinTime(tage[1], 660)))
        suspend fun aendere() = s.m.sperreAendern("s", listOf("p3"), tage[1], 600, 660, "platzpflege", "Regen", false) {}
        s.netz.innen.andereTage[tage[1]] = listOf(alt)
        s.m.vonHand()
        warte(1_000)
        s.tippe(tage[1])
        warte(1_000)
        s.tippe(tage[0])
        s.tippe(tage[1])
        s.netz.innen.andereTage[tage[1]] = listOf(alt.copy(platzId = "p2"))
        s.m.oeffne(s.m.belegung.single())
        assertEquals(BELEGUNG_NEU, (aendere() as Knopfstand.Gescheitert).fehler.text)
        assertEquals(emptyList<String>(), s.netz.innen.geschrieben)
        warte(1_000)
        s.m.schliesseFenster()
        s.m.oeffne(s.m.belegung.single())
        assertTrue(aendere() is Knopfstand.Geschafft)
        warte(1_000)

        // Hinter dem offenen Blatt verlegt. Die Meldung ist da, das Laden wartet noch auf die Drossel.
        s.melde(Art.NEU, "x", tage[1], sperrung = true, warten = 200)
        s.netz.innen.andereTage[tage[1]] = listOf(alt.copy(platzId = "p4"))
        s.melde(Art.GEAENDERT, "s", tage[1], sperrung = true, warten = 0)
        assertEquals(BELEGUNG_NEU, (aendere() as Knopfstand.Gescheitert).fehler.text)
        warte(3_000)

        // Verlegt, waehrend der Plan laedt: Was gerade ankommt, hat der Server schon davor gelesen.
        s.m.schliesseFenster()
        s.m.oeffne(s.m.belegung.single())
        s.melde(Art.NEU, "y", tage[1], sperrung = true, warten = 50)
        s.netz.innen.andereTage[tage[1]] = listOf(alt.copy(platzId = "p2"))
        s.melde(Art.GEAENDERT, "s", tage[1], sperrung = true, warten = 100)
        assertEquals("der alte Stand kam an", "p4", s.m.belegung.single().platzId)
        assertEquals(BELEGUNG_NEU, (aendere() as Knopfstand.Gescheitert).fehler.text)
    }

    /** Beitritte meldet niemand. Auch der gezeigte Plan ist nach einer Weile kein Vergleich mehr. */
    @Test
    fun einLangeGezeigterPlanLaedtHinterDemBlatt() = runTest {
        val s = schirm()
        warte(60_000)
        s.netz.innen.belegung = s.netz.innen.belegung.map { if (it.belegungId == "eigen") it.copy(spielerIds = listOf("m1", "m2")) else it }
        s.m.oeffne(s.m.belegung.first { it.belegungId == "eigen" })
        warte(1_000)
        assertEquals(listOf("plan+0"), s.netz.neu())
        assertEquals(BELEGUNG_NEU, (s.m.speichern("eigen", emptyList(), emptyList()) as Knopfstand.Gescheitert).fehler.text)
        // Und nach einer Absage ist sie gar nicht mehr da.
        s.netz.innen.belegung = emptyList()
        warte(1_000)
        assertEquals(BELEGUNG_NEU, (s.m.speichern("eigen", emptyList(), emptyList()) as Knopfstand.Gescheitert).fehler.text)
        assertEquals(emptyList<String>(), s.netz.innen.geschrieben)
    }

    /** Vorgeladen, bevor jemand beitrat, und beim Wechsel noch unterwegs: Zeigen darf man das, vergleichen nicht. */
    @Test
    fun auchDasLaufendeVorladenBeweistNichts() = runTest {
        val s = schirm()
        s.netz.innen.andereTage[tage[5]] = listOf(meine(tage[5]))
        s.tippe(tage[4])
        warte(130)
        s.netz.innen.andereTage[tage[5]] = listOf(meine(tage[5]).copy(spielerIds = listOf("m1", "m2")))
        s.tippe(tage[5])
        s.bisErSteht()
        s.m.oeffne(s.m.belegung.single { it.spielerIds == listOf("m1") })
        warte(1_000)
        assertEquals("hinter dem Blatt neu geladen", 2, s.netz.neu().count { it == "plan+5" })
        val stand = s.m.speichern("meine", emptyList(), emptyList())
        assertEquals(BELEGUNG_NEU, (stand as Knopfstand.Gescheitert).fehler.text)
    }

    /**
     * Die Buchung gab es schon, nur der gehaltene Plan kennt sie nicht. Bleibt der neue Versuch ohne Antwort, ist sie kein
     * Beweis: Sie ist nicht von ihm.
     */
    @Test
    fun gehaltenerPlanBeweistNichts() = runTest {
        val s = schirm()
        warte(20_000)
        s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]))
        s.netz.innen.buchAntwort = PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true, erfolg = "Platz gebucht.")
        s.tippe(tage[1])
        assertEquals("gezeigt wird noch der gehaltene", emptyList<TagesBelegung>(), s.m.belegung)
        val stand = s.m.bucheP2(tage[1])
        assertTrue("$stand", (stand as Knopfstand.Gescheitert).fehler.ohneAntwort)
        assertNull(s.m.meldung)
    }

    /** Dasselbe, solange der gehaltene noch als frisch gilt. Das Blatt laedt ihn beim Oeffnen neu, dann taugt er. */
    @Test
    fun auchEinFrischGehaltenerBeweistNichts() = runTest {
        for (imBlatt in listOf(false, true)) {
            val s = schirm()
            s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]))
            s.netz.innen.buchAntwort = PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true, erfolg = "Platz gebucht.")
            s.tippe(tage[1])
            s.netz.neu()
            if (imBlatt) {
                s.m.buchenAuf(PlatzAttrappe.PLAETZE[1], 17 * 60)
                runCurrent()
                assertEquals(listOf("plan+1"), s.netz.neu())
                warte(120)
            }
            assertTrue((s.m.bucheP2(tage[1]) as Knopfstand.Gescheitert).fehler.ohneAntwort)
            assertNull(s.m.meldung)
        }
    }

    /**
     * Der eigene Versuch kam nie an, dann belegt jemand anderes die Zeit. Der alte Plan zeigt es beim Oeffnen noch
     * nicht, der frische kommt hinter dem Blatt.
     */
    @Test
    fun fremdesHinterDemBlattIstNichtDasEigene() = runTest {
        for ((frisch, gewechselt) in listOf(true to true, false to true, true to false)) {
            val s = schirm()
            s.tippe(tage[1])
            s.m.buchenAuf(PlatzAttrappe.PLAETZE[1], 17 * 60)
            warte(1_000)
            s.netz.innen.buchAntwort = PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true)
            assertTrue((s.m.bucheP2(tage[1]) as Knopfstand.Gescheitert).fehler.ohneAntwort)
            s.m.schliesseFenster()
            warte(1_000)
            if (gewechselt) s.tippe(tage[0])
            warte(20_000)
            s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]))
            s.netz.innen.buchAntwort = PlatzErgebnis(false, "Der Platz ist belegt.")
            if (gewechselt) s.tippe(tage[1])
            s.m.buchenAuf(PlatzAttrappe.PLAETZE[1], 17 * 60)
            if (frisch) warte(1_000)
            assertEquals("Der Platz ist belegt.", (s.m.bucheP2(tage[1]) as Knopfstand.Gescheitert).fehler.text)
        }
    }

    /** Und umgekehrt: Der gehaltene Plan zeigt sie noch nicht, der frische beweist sie. */
    @Test
    fun beweisKommtImmerVomServer() = runTest {
        val s = schirm()
        s.tippe(tage[1])
        s.m.buchenAuf(PlatzAttrappe.PLAETZE[1], 17 * 60)
        warte(1_000)
        s.netz.neu()
        s.netz.innen.buchAntwort = PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true, erfolg = "Platz gebucht.")
        assertTrue((s.m.bucheP2(tage[1]) as Knopfstand.Gescheitert).fehler.ohneAntwort)
        s.netz.innen.andereTage[tage[1]] = listOf(meine(tage[1]))
        s.netz.neu()
        assertEquals(Knopfstand.Erfolg, s.m.bucheP2(tage[1]))
        assertTrue("nachgesehen", "plan+1" in s.netz.neu())
    }
}
