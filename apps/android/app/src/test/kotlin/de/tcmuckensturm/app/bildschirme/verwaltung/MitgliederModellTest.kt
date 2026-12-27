package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.MitgliederQuelle
import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.SchluesselAktion
import kotlinx.coroutines.async
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Die Modelle der Verwaltung Mitglieder gegen die Attrappe (TCM-134): je Aktion, ohne Netz. */
class MitgliederModellTest {
    private fun TestScope.mitglied(q: MitgliederAttrappe = MitgliederAttrappe()): MitgliedModell =
        MitgliedModell(q, "clara", uhr = { MitgliederAttrappe.JETZT }, bereich = backgroundScope).also {
            it.erscheinen()
            runCurrent()
        }

    // ---- Laden ------------------------------------------------------------------------

    /** Ein Modell, dessen Antworten der Test einzeln freigibt. */
    private class Gestaffelt(bereich: kotlinx.coroutines.CoroutineScope) : SeitenModell<String>(bereich) {
        val antworten = ArrayDeque<kotlinx.coroutines.CompletableDeferred<String>>()
        override suspend fun holen(): String = kotlinx.coroutines.CompletableDeferred<String>().also { antworten.addLast(it) }.await()
        fun tun(aufruf: suspend () -> Schreibergebnis<Unit>) = aktion("Erledigt.", aufruf)
        suspend fun ausDemBlatt(aufruf: suspend () -> Schreibergebnis<Unit>) = schreibe("Erledigt.", "Vielleicht.", aufruf)
    }

    /** Wie in der Suche: Eine aeltere Antwort ueberschreibt eine neuere nicht. */
    @Test
    fun aeltereAntwortUeberschreibtNeuereNicht() = runTest {
        val m = Gestaffelt(backgroundScope)
        m.erscheinen()
        runCurrent()
        m.vonHand()
        runCurrent()
        val (alt, neu) = m.antworten.toList()
        neu.complete("neu")
        runCurrent()
        assertEquals("neu", m.stand)
        assertFalse(m.aktualisiert)
        alt.complete("alt")
        runCurrent()
        assertEquals("neu", m.stand)
    }

    /** Auch ein spaeter Fehler einer aelteren Anfrage bleibt aus. */
    @Test
    fun aeltererFehlerBleibtAus() = runTest {
        val m = Gestaffelt(backgroundScope)
        m.erscheinen()
        runCurrent()
        m.vonHand()
        runCurrent()
        val (alt, neu) = m.antworten.toList()
        neu.complete("neu")
        runCurrent()
        alt.completeExceptionally(Meldung("Keine Verbindung."))
        runCurrent()
        assertEquals("neu", m.stand)
        assertNull(m.fehler)
    }

    // ---- Zu erledigen -------------------------------------------------------------------

    @Test
    fun startLaedtHinweiseUndAbhakenLaedtNeu() = runTest {
        val q = MitgliederAttrappe()
        val m = MitgliederStartModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals(2, m.stand?.size)
        m.abhaken(m.stand!!.first())
        runCurrent()
        assertEquals(listOf("pfand_erledigen ms-clara zurueckzahlen"), q.aufrufe)
        assertEquals("Hinweis abgehakt.", m.meldung?.text)
        assertTrue(m.meldung!!.ok)
        assertEquals(2, q.ladeZaehler)
        assertFalse(m.arbeitet)
    }

    @Test
    fun abhakenFehlerStehtObenUndLaedtNeu() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Dafür fehlt dir die Berechtigung.")
        val m = MitgliederStartModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        m.abhaken(m.stand!!.first())
        runCurrent()
        assertEquals("Dafür fehlt dir die Berechtigung.", m.meldung?.text)
        assertFalse(m.meldung!!.ok)
        // Abgelehnt (etwa 23514, der Hinweis hat sich geaendert): die Seite laedt neu.
        assertEquals(2, q.ladeZaehler)
    }

    /**
     * Nach einem Segmentwechsel (meldungVergessen) stellt die spaete Antwort auf
     * "Abhaken" die Erfolgsmeldung nicht wieder her; eine Ablehnung steht trotzdem oben.
     */
    @Test
    fun spaeterErfolgNachDemWeitergehenKommtNicht() = runTest {
        val q = MitgliederAttrappe()
        val m = MitgliederStartModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        m.abhaken(m.stand!!.first())
        runCurrent()
        m.meldungVergessen()
        halten.complete(Unit)
        runCurrent()
        assertNull(m.meldung)
        assertEquals(2, q.ladeZaehler)

        val wieder = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = wieder
        q.schreibfehler = "Dafür fehlt dir die Berechtigung."
        m.abhaken(m.stand!!.first())
        runCurrent()
        m.meldungVergessen()
        wieder.complete(Unit)
        runCurrent()
        assertEquals("Dafür fehlt dir die Berechtigung.", m.meldung?.text)
    }

    /** Lehnt der Server das Nachladen ab (42501), bleibt die geladene Akte nicht stehen. */
    @Test
    fun ablehnungNimmtDieAkteWeg() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        assertEquals("clara", m.stand?.akte?.person?.id)
        q.ladefehler = "Dafür fehlt dir die Berechtigung."
        q.ladefehlerCode = "42501"
        m.vonHand()
        runCurrent()
        assertNull(m.stand)
        assertEquals("Dafür fehlt dir die Berechtigung.", m.fehler)
    }

    /** Ein anderer Fehler beim Nachladen laesst die Akte stehen. */
    @Test
    fun verbindungsfehlerLaesstDieAkte() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        q.ladefehler = "Keine Verbindung zum Server."
        m.vonHand()
        runCurrent()
        assertEquals("clara", m.stand?.akte?.person?.id)
    }

    /**
     * Ohne Stand nach dem Laden schliessen die Blaetter (blattErlaubt): nur nach
     * einer Ablehnung, nicht waehrend des ersten Ladens (auch nach einem
     * Prozessende) und nicht bei einem Netzfehler mit stehender Akte. Eine alte
     * Meldung steht dann nicht ueber der Ablehnung.
     */
    @Test
    fun ohneStandNurNachEinerAblehnung() = runTest {
        val q = MitgliederAttrappe()
        val neu = MitgliedModell(q, "clara", uhr = { MitgliederAttrappe.JETZT }, bereich = backgroundScope)
        assertFalse(neu.ohneStand)
        val m = mitglied(q)
        assertFalse(m.ohneStand)
        q.ladefehler = "Keine Verbindung zum Server."
        m.vonHand()
        runCurrent()
        assertFalse(m.ohneStand)
        m.blattVeraltet()
        q.ladefehler = "Dafür fehlt dir die Berechtigung."
        q.ladefehlerCode = "42501"
        m.vonHand()
        runCurrent()
        assertTrue(m.ohneStand)
        assertNull(m.meldung)
        assertEquals("Dafür fehlt dir die Berechtigung.", m.fehler)
    }

    @Test
    fun ladefehlerStehtAufDerSeite() = runTest {
        val m = MitgliederStartModell(MitgliederAttrappe(ladefehler = "Keine Verbindung zum Server."), backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals("Keine Verbindung zum Server.", m.fehler)
        assertNull(m.stand)
        assertFalse(m.laedt)
    }

    // ---- Suche --------------------------------------------------------------------------

    @Test
    fun sucheWartetUndNurDieNeuesteAntwortZaehlt() = runTest {
        val q = MitgliederAttrappe().apply { suchenHalten = true }
        val m = MitgliederSucheModell(q, backgroundScope, warten = 300)
        m.suchen("Cl")
        advanceTimeBy(200)
        runCurrent()
        // Noch nicht gefragt: Die Eingabe ist juenger als die Wartezeit.
        assertEquals(emptyList<String>(), q.suchen)
        advanceTimeBy(200)
        runCurrent()
        assertEquals(listOf("Cl|true"), q.suchen)
        // Waehrend "Cl" laeuft, kommt "Kai": Die alte Antwort darf nicht mehr zaehlen.
        val alt = q.offeneSuchen.getValue("Cl")
        m.suchen("Kai")
        advanceTimeBy(400)
        runCurrent()
        q.offeneSuchen.getValue("Kai").complete(listOf(PersonZeile("kai", "Kai", "Beispiel", "1043", "mitglied")))
        runCurrent()
        alt.complete(listOf(PersonZeile("clara", "Clara", "Beispiel", "1042", "mitglied")))
        runCurrent()
        assertEquals(listOf("kai"), m.personen?.map { it.id })
        assertFalse(m.sucht)
    }

    @Test
    fun ohneSuchtextNurMitgliederMitSuchtextAuchAusgetretene() = runTest {
        val q = MitgliederAttrappe()
        val m = MitgliederSucheModell(q, backgroundScope, warten = 0)
        m.erscheinen()
        runCurrent()
        assertEquals(listOf("clara", "kai", "eva"), m.personen?.map { it.id })
        m.suchen("o")
        advanceTimeBy(1)
        runCurrent()
        assertEquals(listOf("otto"), m.personen?.map { it.id })
    }

    /** Keine Rechte mehr (42501): Die Treffer bleiben nicht stehen; ein Verbindungsfehler laesst sie. */
    @Test
    fun ablehnungLeertDieTreffer() = runTest {
        val q = MitgliederAttrappe()
        val m = MitgliederSucheModell(q, backgroundScope, warten = 0)
        m.erscheinen()
        runCurrent()
        q.ladefehler = "Keine Verbindung."
        m.vonHand()
        runCurrent()
        assertEquals(3, m.personen?.size)
        q.ladefehler = "Dafür fehlen dir die Rechte."
        q.ladefehlerCode = "42501"
        m.vonHand()
        runCurrent()
        assertNull(m.personen)
        assertEquals("Dafür fehlen dir die Rechte.", m.fehler)
    }

    // ---- Schluessel ---------------------------------------------------------------------

    /** Der Erfolg von vorhin stuende sonst auf der Seite, wenn das Blatt nach einem Fehler zugeht. */
    @Test
    fun gescheiterterVersuchNimmtDenErfolgDavorMit() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Dafür fehlt dir die Berechtigung.")
        val m = mitglied(q)
        m.melden("Schlüssel ausgegeben.", gesehen = false)
        assertEquals("Dafür fehlt dir die Berechtigung.", grund(m.ausgeben("ms-clara", ohneForderung = false)))
        assertNull(m.meldung)
    }

    @Test
    fun schluesselAusgebenMitUndOhneForderung() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        assertEquals(listOf(SchluesselAktion.AUSGEBEN), m.schluessel?.aktionen)
        assertEquals("Schlüssel ausgegeben.", geschafft(m.ausgeben("ms-clara", ohneForderung = false)))
        geschafft(m.ausgeben("ms-clara", ohneForderung = true))
        runCurrent()
        assertEquals(
            listOf("schluessel ms-clara true ohneForderung=false", "schluessel ms-clara true ohneForderung=true"),
            q.aufrufe,
        )
        assertNull("gemeldet wird erst nach dem Haken", m.meldung)
        assertEquals(3, q.ladeZaehler)
    }

    /**
     * Der Satz schickt auf den neuen Stand: Vorher steht er nicht da, und auch kein alter Erfolg. Scheitert das
     * Neuladen, steht dort noch der alte Stand, und der Satz sagt es. Kommt eine Ablehnung, steht nur sie.
     */
    @Test
    fun ohneAntwortKommtDerSatzErstNachDemNeuenStand() = runTest {
        val abgelehnt = Meldung("Dazu fehlt dir die Berechtigung.", code = "42501")
        val ohneNetz = Meldung("Keine Verbindung zum Server.")
        for ((ladefehler, satz) in listOf(null to MitgliederLogik.SEITE_OFFEN, ohneNetz to MitgliederLogik.SEITE_ALT, abgelehnt to null)) {
            val m = Gestaffelt(backgroundScope)
            m.erscheinen()
            runCurrent()
            m.antworten.last().complete("alt")
            runCurrent()
            m.meldung = Hinweis(true, "Von vorhin.")
            m.tun { Schreibergebnis.Fehler("Keine Verbindung.", ohneAntwort = true) }
            runCurrent()
            assertNull(m.meldung)
            assertTrue(m.arbeitet)
            if (ladefehler != null) m.antworten.last().completeExceptionally(ladefehler) else m.antworten.last().complete("neu")
            runCurrent()
            assertEquals(satz, m.meldung?.text)
            assertFalse(m.arbeitet)
        }
    }

    /** Nach einer Rueckfrage steht der Grund auf der Seite, und die ist dann schon neu geladen. */
    @Test
    fun ohneAntwortSagtDieSeiteWasZuPruefenIst() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Keine Verbindung.").also { it.ohneAntwort = true }
        val m = MitgliederStartModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        m.abhaken(m.stand!!.first())
        runCurrent()
        assertEquals("Keine Antwort erhalten. Sieh hier nach, ob es trotzdem geklappt hat.", m.meldung?.text)
        assertEquals(2, q.ladeZaehler)
    }

    /** Fehlt die Antwort, waere ein zweiter Versuch vielleicht doppelt: Der Knopf laedt nicht dazu ein, sondern sagt, was zu pruefen ist. */
    @Test
    fun ohneAntwortSagtDerKnopfWasZuPruefenIst() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Keine Verbindung.").also { it.ohneAntwort = true }
        val m = mitglied(q)
        val fehler = (m.ausgeben("ms-clara", ohneForderung = false) as Knopfstand.Gescheitert).fehler
        assertEquals("Keine Antwort erhalten. Der Schlüssel ist vielleicht schon ausgegeben. Schließe das Blatt, lade neu und sieh zuerst nach.", fehler.text)
        assertTrue(fehler.ohneAntwort)
        assertFalse(fehler.erneut)
        runCurrent()
        assertEquals(2, q.ladeZaehler)
    }

    /** Das Pfand bestimmt der Verein beim Absenden. Der Knopf ist deshalb erst wieder frei, wenn der neue Stand dasteht. */
    @Test
    fun ohneAntwortStehtDerNeueStandVorDemGrundDa() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Keine Verbindung.").also { it.ohneAntwort = true }
        val m = mitglied(q)
        q.pfandCent = 8000
        m.ausgeben("ms-clara", ohneForderung = false)
        assertEquals(8000, m.stand?.akte?.pfandCent)
    }

    /** Laedt die Seite waehrenddessen noch einmal, zaehlt deren Stand. Auf den aelteren, der noch haengt, wartet niemand. */
    @Test
    fun ohneAntwortWartetDerKnopfAufDenJuengstenStand() = runTest {
        for (alterKommt in listOf(true, false)) {
            val m = Gestaffelt(backgroundScope)
            val knopf = backgroundScope.async { m.ausDemBlatt { Schreibergebnis.Fehler("Keine Verbindung.", ohneAntwort = true) } }
            runCurrent()
            m.erscheinen()
            runCurrent()
            val (alt, neu) = m.antworten.toList()
            if (alterKommt) alt.complete("alt")
            runCurrent()
            assertFalse(knopf.isCompleted)
            neu.complete("neu")
            runCurrent()
            assertTrue(knopf.isCompleted)
            assertEquals("neu", m.stand)
        }
    }

    @Test
    fun derErfolgAusDemBlattIstStillWennDerHakenZuSehenWar() = runTest {
        val m = mitglied(MitgliederAttrappe())
        m.melden("Schlüssel ausgegeben.", gesehen = true)
        assertTrue(m.meldung!!.still)
        m.melden("Schlüssel ausgegeben.", gesehen = false)
        assertFalse(m.meldung!!.still)
    }

    @Test
    fun ausgebenFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Die Mitgliedschaft ist beendet.")
        val m = mitglied(q)
        assertEquals("Die Mitgliedschaft ist beendet.", grund(m.ausgeben("ms-clara", ohneForderung = false)))
        runCurrent()
        assertNull(m.meldung)
        // Nach einer Ablehnung laedt die Seite hinter dem Blatt neu.
        assertEquals(2, q.ladeZaehler)
    }

    /** Gibt es inzwischen eine neuere Mitgliedschaft, schreibt ein Blatt vom Oeffnen nicht mehr. */
    @Test
    fun keinSchreibenAufEineNeuereMitgliedschaft() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        q.neuerStand = true
        m.vonHand()
        runCurrent()
        assertTrue(m.veraltet("ms-clara"))
        assertEquals(MitgliederLogik.MITGLIEDSCHAFT_NEU, grund(m.ausgeben("ms-clara", ohneForderung = false)))
        assertEquals(MitgliederLogik.MITGLIEDSCHAFT_NEU, grund(m.bilden("ms-clara", PersonZeile("kai", "Kai", "Beispiel"), "a-paar", korrektur = false)))
        assertEquals(emptyList<String>(), q.aufrufe)
    }

    /** Keine Rechte mehr (42501) beim Schreiben: Das Neuladen nimmt die Akte weg. */
    @Test
    fun ablehnungBeimSchreibenNimmtDieAkteWeg() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Dafür fehlen dir die Rechte.")
        val m = mitglied(q)
        q.ladefehler = "Dafür fehlen dir die Rechte."
        q.ladefehlerCode = "42501"
        m.ausgeben("ms-clara", ohneForderung = false)
        runCurrent()
        assertNull(m.stand)
    }

    @Test
    fun schluesselZuruecknehmenUndHinweisAbhaken() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        assertEquals(listOf(SchluesselAktion.ABHAKEN, SchluesselAktion.ZURUECKNEHMEN), m.schluessel?.aktionen)
        assertEquals("Schlüssel zurückfordern und Pfand zurückzahlen", m.schluessel?.hinweis)
        m.zuruecknehmen("ms-clara")
        runCurrent()
        assertEquals("Schlüssel zurückgenommen.", m.meldung?.text)
        m.abhaken(m.schluessel?.hinweisArt, "ms-clara")
        runCurrent()
        assertEquals("Hinweis abgehakt.", m.meldung?.text)
        assertEquals(listOf("schluessel ms-clara false ohneForderung=false", "pfand_erledigen ms-clara zurueckzahlen"), q.aufrufe)
    }

    @Test
    fun zweiterTippWaehrendEinerAktionGehtVerloren() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        m.zuruecknehmen("ms-clara")
        m.zuruecknehmen("ms-clara")
        runCurrent()
        assertEquals(1, q.aufrufe.size)
    }

    // ---- Beitragsgemeinschaft -----------------------------------------------------------

    @Test
    fun partnerOhneSichSelbstUndNurPaarArten() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        assertEquals(listOf("kai", "eva"), m.partnerSuchen("").map { it.id })
        assertEquals("|false", q.suchen.last())
        assertEquals(listOf("a-paar"), m.paarArten().map { it.id })
        assertEquals("beitragsarten 2026", q.aufrufe.last())
    }

    @Test
    fun bildenMitUndOhneKorrektur() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        val kai = PersonZeile("kai", "Kai", "Beispiel", "1043", "mitglied")
        assertEquals("Beitragsgemeinschaft gebildet.", geschafft(m.bilden("ms-clara", kai, "a-paar", korrektur = false)))
        geschafft(m.bilden("ms-clara", kai, "a-paar", korrektur = true))
        assertEquals(
            listOf("bilden ms-clara ms-kai a-paar korrektur=false", "bilden ms-clara ms-kai a-paar korrektur=true"),
            q.aufrufe,
        )
    }

    @Test
    fun bildenMitPartnerOhneMitgliedschaft() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        assertEquals("Olga Ohne hat keine Mitgliedschaft.", grund(m.bilden("ms-clara", PersonZeile("ohne", "Olga", "Ohne"), "a-paar", korrektur = false)))
        assertEquals(emptyList<String>(), q.aufrufe)
    }

    /** Scheitert schon das Laden der Partnerakte ohne Rechte (42501), laedt die Seite neu und die Akte geht weg. */
    @Test
    fun bildenOhneRechteBeimPartnerLaedtNeu() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        q.partnerfehler = Meldung("Dafür fehlt dir die Berechtigung.", "42501")
        q.ladefehler = "Dafür fehlt dir die Berechtigung."
        q.ladefehlerCode = "42501"
        assertEquals(
            "Dafür fehlt dir die Berechtigung.",
            grund(m.bilden("ms-clara", PersonZeile("kai", "Kai", "Beispiel"), "a-paar", korrektur = false)),
        )
        runCurrent()
        assertEquals(emptyList<String>(), q.aufrufe)
        assertNull(m.stand)
    }

    @Test
    fun bildenFehlerDerDatenbankBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Beide brauchen schon eine Beitragsart.")
        val m = mitglied(q)
        assertEquals(
            "Beide brauchen schon eine Beitragsart.",
            grund(m.bilden("ms-clara", PersonZeile("kai", "Kai", "Beispiel"), "a-paar", korrektur = true)),
        )
        assertNull(m.meldung)
        runCurrent()
        assertEquals(2, q.ladeZaehler)
    }

    @Test
    fun aufloesenNimmtDieGemeinschaftDerMitgliedschaft() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        m.aufloesen("bg-1")
        runCurrent()
        assertEquals(listOf("aufloesen bg-1"), q.aufrufe)
        assertEquals("Beitragsgemeinschaft aufgelöst.", m.meldung?.text)
    }

    // ---- Mandat -------------------------------------------------------------------------

    @Test
    fun sperreAufheben() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        m.entsperren("md-1")
        runCurrent()
        assertEquals(listOf("entsperren md-1"), q.aufrufe)
        assertEquals("Sperre aufgehoben.", m.meldung?.text)
        assertEquals(2, q.ladeZaehler)
    }

    @Test
    fun sperreAufhebenFehlerStehtOben() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Das Mandat ist nicht gesperrt.")
        val m = mitglied(q)
        m.entsperren("md-1")
        runCurrent()
        assertEquals("Das Mandat ist nicht gesperrt.", m.meldung?.text)
        assertFalse(m.meldung!!.ok)
    }

    // ---- Forderung ----------------------------------------------------------------------

    @Test
    fun zahlungUndErlassZuruecknehmen() = runTest {
        val q = MitgliederAttrappe()
        val bezahlt = ForderungModell(q, "f-1", backgroundScope).also { it.erscheinen() }
        val erlassen = ForderungModell(q, "f-2", backgroundScope).also { it.erscheinen() }
        runCurrent()
        assertEquals("Zahlung zurückgenommen.", geschafft(bezahlt.zuruecknehmenWieBeimOeffnen("Doppelt gebucht")))
        assertEquals("Erlass zurückgenommen.", geschafft(erlassen.zuruecknehmenWieBeimOeffnen("Versehen")))
        // Genau die Zahlung, die auf der Seite stand (ruecknehmbare_zahlung_id).
        assertEquals(listOf("zuruecknehmen f-1 z-f-1 Doppelt gebucht", "zuruecknehmen f-2 z-f-2 Versehen"), q.aufrufe)
    }

    @Test
    fun zuruecknehmenFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Bitte gib einen Grund an.")
        val m = ForderungModell(q, "f-1", backgroundScope).also { it.erscheinen() }
        runCurrent()
        assertEquals("Bitte gib einen Grund an.", grund(m.zuruecknehmenWieBeimOeffnen("")))
        assertNull(m.meldung)
    }

    /** Inzwischen eine andere Buchung (23514): Satz im Blatt, die Seite laedt den neuen Stand. */
    @Test
    fun zuruecknehmenAbgelehntLaedtNeu() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte lade die Seite neu.")
        val m = ForderungModell(q, "f-1", backgroundScope).also { it.erscheinen() }
        runCurrent()
        assertEquals(1, q.ladeZaehler)
        assertEquals("Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte lade die Seite neu.", grund(m.zuruecknehmenWieBeimOeffnen("Doppelt")))
        runCurrent()
        assertEquals(2, q.ladeZaehler)
    }

    // ---- Fruehere Mitgliedschaft ------------------------------------------------------

    @Test
    fun fruehereMitgliedschaftMitHinweisLaesstSichAbhaken() = runTest {
        val q = MitgliederAttrappe(frueher = true)
        val m = mitglied(q)
        val (ms, stand) = m.fruehereMitHinweis.single()
        assertEquals("ms-clara-alt", ms.id)
        assertEquals("Pfand zurückzahlen", stand.hinweis)
        m.abhaken(stand.hinweisArt, ms.id)
        runCurrent()
        assertEquals(listOf("pfand_erledigen ms-clara-alt zurueckzahlen"), q.aufrufe)
        // Ohne fruehere Hinweise bleibt die Liste leer.
        assertEquals(emptyList<Any>(), mitglied(MitgliederAttrappe()).fruehereMitHinweis)
    }

    // ---- Beitragsarten ------------------------------------------------------------------

    @Test
    fun beitragsartenNurAktiveUndStaffelErstGeprueft() = runTest {
        val q = MitgliederAttrappe()
        val m = BeitragsartenModell(q, uhr = { MitgliederAttrappe.JETZT }, bereich = backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals(listOf("a-einzel", "a-paar"), m.stand?.map { it.id })
        val art = m.stand!!.first()
        // Ueberlappende Monate: Der Kern meldet es, die Datenbank sieht nichts.
        val falsch = listOf(StaffelEingabe(7, 12, "50"), StaffelEingabe(10, 12, "25"))
        grund(m.staffelSpeichern(art, falsch))
        assertEquals(listOf("beitragsarten 2026"), q.aufrufe)
        assertEquals("Anteil im Eintrittsjahr gespeichert.", geschafft(m.staffelSpeichern(art, listOf(StaffelEingabe(7, 9, "50"), StaffelEingabe(10, 12, "25")))))
        assertEquals("staffel a-einzel 7-9:50.0,10-12:25.0", q.aufrufe[1])
    }

    @Test
    fun leereStaffelHeisstVollerBeitrag() = runTest {
        val q = MitgliederAttrappe()
        val m = BeitragsartenModell(q, uhr = { MitgliederAttrappe.JETZT }, bereich = backgroundScope)
        m.erscheinen()
        runCurrent()
        geschafft(m.staffelSpeichern(m.stand!!.first(), emptyList()))
        assertEquals("staffel a-einzel ", q.aufrufe.last())
    }

    // ---- Rechtstexte --------------------------------------------------------------------

    @Test
    fun rechtstexteAnlegenUndAendern() = runTest {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals("Satzung", m.fassung("r-satzung-1")?.titel)
        assertEquals("Die neue Fassung gilt jetzt.", geschafft(m.speichern(SATZUNG_NEU)))
        assertEquals("Text gespeichert.", geschafft(m.speichern(DATENSCHUTZ_NEU)))
        assertEquals(listOf("anlegen satzung Satzung 2027 mitglieder", "aendern r-datenschutz-1 1 Datenschutz"), q.aufrufe)
    }

    @Test
    fun rechtstextFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Dieser Text hat schon Zustimmungen.")
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals(1, q.ladeZaehler)
        assertEquals("Dieser Text hat schon Zustimmungen.", grund(m.speichern(DATENSCHUTZ_NEU)))
        assertNull(m.meldung)
        // Abgelehnt (23514, inzwischen geaendert): Die Liste hinter dem offenen Blatt ist neu geladen.
        assertEquals(2, q.ladeZaehler)
    }

    private fun gespeichertAls(e: Fassungsentwurf, id: String, fassung: Int) =
        RechtstextFassung(id, e.code, fassung, e.titel.trim(), e.giltFuer, true, e.text, "2026-12-22")

    /** Ging nur die Antwort verloren, sieht die App nach und meldet den Erfolg, statt zu einer zweiten Fassung einzuladen. */
    @Test
    fun rechtstextOhneAntwortGiltWennErDasteht() = runTest {
        for (entwurf in listOf(SATZUNG_NEU, DATENSCHUTZ_NEU)) {
            val q = MitgliederAttrappe(schreibfehler = "Keine Verbindung.").also { it.ohneAntwort = true }
            fun ankommen() { q.fassungen = mit(entwurf) }
            val m = RechtstexteModell(
                object : MitgliederQuelle by q {
                    override suspend fun rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String) =
                        q.rechtstextAnlegen(code, titel, text, giltFuer).also { ankommen() }
                    override suspend fun rechtstextAendern(id: String, fassung: Int?, titel: String, text: String) =
                        q.rechtstextAendern(id, fassung, titel, text).also { ankommen() }
                },
                backgroundScope,
            )
            m.erscheinen()
            runCurrent()
            geschafft(m.speichern(entwurf))
            assertEquals(1, q.aufrufe.size)
        }
    }

    /** Der Versuch davor kam doch noch an: Dieselbe Fassung entsteht kein zweites Mal. */
    @Test
    fun neueFassungDieSchonGiltGehtNichtNochEinmalHinaus() = runTest {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        q.fassungen = mit(SATZUNG_NEU)
        assertEquals("Die neue Fassung gilt jetzt.", geschafft(m.speichern(SATZUNG_NEU)))
        assertEquals(emptyList<String>(), q.aufrufe)
        assertEquals("Satzung 2027", m.stand!!.first { it.code == "satzung" }.aktiv?.titel)
    }

    /** Jemand anderes war schneller: Ersetzt wird nur, was die Rueckfrage genannt hat. */
    @Test
    fun neueFassungErsetztNurDieGenannte() = runTest {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        q.fassungen = mit(SATZUNG_NEU.copy(text = "Von jemand anderem."))
        assertEquals(MitgliederLogik.fassungNeuer(3), grund(m.speichern(SATZUNG_NEU)))
        assertEquals(emptyList<String>(), q.aufrufe)
        geschafft(m.speichern(SATZUNG_NEU.copy(ersetzt = 3)))
        assertEquals(1, q.aufrufe.size)
        // Ein Text verschwindet nicht: Kommt er nicht mit, war das keine Antwort.
        q.fassungen = emptyList()
        assertEquals(MitgliederLogik.FASSUNG_OFFEN, grund(m.speichern(SATZUNG_NEU.copy(vorher = null, ersetzt = 1))))
        assertEquals(1, q.aufrufe.size)
    }

    private fun mit(e: Fassungsentwurf) =
        MitgliederAttrappe.FASSUNGEN.filter { it.code != e.code } + gespeichertAls(e, e.id ?: "r-neu", e.vorher!! + 1)

    @Test
    fun rechtstextOhneAntwortBleibtOffenWennErNichtDasteht() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Keine Verbindung.").also { it.ohneAntwort = true }
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals(MitgliederLogik.FASSUNG_OFFEN, grund(m.speichern(SATZUNG_NEU)))
        assertEquals(MitgliederLogik.TEXT_OFFEN, grund(m.speichern(DATENSCHUTZ_NEU)))
        assertEquals(2, q.aufrufe.size)
        q.ladefehler = "Kein Netz."
        assertEquals("Kein Netz.", grund(m.speichern(SATZUNG_NEU)))
        assertEquals("nicht nachgesehen ist nicht nein", 2, q.aufrufe.size)
        q.ladefehler = null
        q.fassungen = emptyList()
        assertEquals(MitgliederLogik.FASSUNG_OFFEN, grund(m.speichern(SATZUNG_NEU)))
        assertEquals("eine leere Liste auch nicht", 2, q.aufrufe.size)
    }

    /** Derselbe Text von frueher, mit anderem Titel oder fuer einen anderen Kreis ist nicht der eigene Entwurf. */
    @Test
    fun entwurfGiltNurGenauSo() {
        val e = SATZUNG_NEU
        fun gilt(da: RechtstextFassung?, id: String? = null) = MitgliederLogik.entwurfGilt(da, e.vorher, id, " ${e.titel} ", e.text, e.giltFuer)
        val da = gespeichertAls(e, "r-neu", 3)
        assertTrue(gilt(da))
        assertFalse(gilt(null))
        assertFalse(gilt(da.copy(fassung = 2)))
        assertFalse(gilt(da.copy(titel = "Satzung")))
        assertFalse(gilt(da.copy(textMd = e.text + " ")))
        assertFalse(gilt(da.copy(giltFuer = "alle")))
        assertTrue("beim Bearbeiten zaehlt die Zeile", gilt(da.copy(giltFuer = "alle"), id = "r-neu"))
        assertFalse(gilt(da, id = "r-satzung-2"))
    }

    private companion object {
        val SATZUNG_NEU = Fassungsentwurf("satzung", vorher = 2, id = null, titel = "Satzung 2027", text = "Neu.", giltFuer = "mitglieder", ersetzt = 2)
        val DATENSCHUTZ_NEU = Fassungsentwurf("datenschutz", vorher = 1, id = "r-datenschutz-1", titel = "Datenschutz", text = "Neu.", giltFuer = "alle", ersetzt = 1)
    }
}

private fun geschafft(stand: Knopfstand): String = (stand as Knopfstand.Geschafft).text

private fun grund(stand: Knopfstand): String = (stand as Knopfstand.Gescheitert).fehler.text

/** Wie das Blatt: Zahlung und Stand, die beim Oeffnen auf der Seite standen. */
private suspend fun ForderungModell.zuruecknehmenWieBeimOeffnen(grund: String) =
    zuruecknehmen(grund, stand?.ruecknehmbareZahlungId, stand?.zeile?.stand ?: "")
