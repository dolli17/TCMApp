package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.kern.SchluesselAktion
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

    // ---- Schluessel ---------------------------------------------------------------------

    @Test
    fun schluesselAusgebenMitUndOhneForderung() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        assertEquals(listOf(SchluesselAktion.AUSGEBEN), m.schluessel?.aktionen)
        assertNull(m.ausgeben(ohneForderung = false))
        assertNull(m.ausgeben(ohneForderung = true))
        runCurrent()
        assertEquals(
            listOf("schluessel ms-clara true ohneForderung=false", "schluessel ms-clara true ohneForderung=true"),
            q.aufrufe,
        )
        assertEquals("Schlüssel ausgegeben.", m.meldung?.text)
        assertEquals(3, q.ladeZaehler)
    }

    @Test
    fun ausgebenFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Die Mitgliedschaft ist beendet.")
        val m = mitglied(q)
        assertEquals("Die Mitgliedschaft ist beendet.", m.ausgeben(ohneForderung = false))
        runCurrent()
        assertNull(m.meldung)
        assertEquals(1, q.ladeZaehler)
    }

    @Test
    fun schluesselZuruecknehmenUndHinweisAbhaken() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        assertEquals(listOf(SchluesselAktion.ABHAKEN, SchluesselAktion.ZURUECKNEHMEN), m.schluessel?.aktionen)
        assertEquals("Schlüssel zurückfordern und Pfand zurückzahlen", m.schluessel?.hinweis)
        m.zuruecknehmen()
        runCurrent()
        assertEquals("Schlüssel zurückgenommen.", m.meldung?.text)
        m.abhaken(m.schluessel?.hinweisArt)
        runCurrent()
        assertEquals("Hinweis abgehakt.", m.meldung?.text)
        assertEquals(listOf("schluessel ms-clara false ohneForderung=false", "pfand_erledigen ms-clara zurueckzahlen"), q.aufrufe)
    }

    @Test
    fun zweiterTippWaehrendEinerAktionGehtVerloren() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        m.zuruecknehmen()
        m.zuruecknehmen()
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
        assertNull(m.bilden(kai, "a-paar", korrektur = false))
        assertNull(m.bilden(kai, "a-paar", korrektur = true))
        assertEquals(
            listOf("bilden ms-clara ms-kai a-paar korrektur=false", "bilden ms-clara ms-kai a-paar korrektur=true"),
            q.aufrufe,
        )
        assertEquals("Beitragsgemeinschaft gebildet.", m.meldung?.text)
    }

    @Test
    fun bildenMitPartnerOhneMitgliedschaft() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        assertEquals("Olga Ohne hat keine Mitgliedschaft.", m.bilden(PersonZeile("ohne", "Olga", "Ohne"), "a-paar", korrektur = false))
        assertEquals(emptyList<String>(), q.aufrufe)
    }

    @Test
    fun bildenFehlerDerDatenbankBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Beide brauchen schon eine Beitragsart.")
        val m = mitglied(q)
        assertEquals(
            "Beide brauchen schon eine Beitragsart.",
            m.bilden(PersonZeile("kai", "Kai", "Beispiel"), "a-paar", korrektur = true),
        )
        assertNull(m.meldung)
        runCurrent()
        assertEquals(2, q.ladeZaehler)
    }

    @Test
    fun aufloesenNimmtDieGemeinschaftDerMitgliedschaft() = runTest {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        m.aufloesen()
        runCurrent()
        assertEquals(listOf("aufloesen bg-1"), q.aufrufe)
        assertEquals("Beitragsgemeinschaft aufgelöst.", m.meldung?.text)
    }

    @Test
    fun aufloesenOhneGemeinschaftTutNichts() = runTest {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        m.aufloesen()
        runCurrent()
        assertEquals(emptyList<String>(), q.aufrufe)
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
        assertNull(bezahlt.zuruecknehmen("Doppelt gebucht"))
        assertNull(erlassen.zuruecknehmen("Versehen"))
        // Genau die Zahlung, die auf der Seite stand (ruecknehmbare_zahlung_id).
        assertEquals(listOf("zuruecknehmen f-1 z-f-1 Doppelt gebucht", "zuruecknehmen f-2 z-f-2 Versehen"), q.aufrufe)
        assertEquals("Zahlung zurückgenommen.", bezahlt.meldung?.text)
        assertEquals("Erlass zurückgenommen.", erlassen.meldung?.text)
    }

    @Test
    fun zuruecknehmenFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Bitte gib einen Grund an.")
        val m = ForderungModell(q, "f-1", backgroundScope).also { it.erscheinen() }
        runCurrent()
        assertEquals("Bitte gib einen Grund an.", m.zuruecknehmen(""))
        assertNull(m.meldung)
    }

    /** Inzwischen eine andere Buchung (23514): Satz im Blatt, die Seite laedt den neuen Stand. */
    @Test
    fun zuruecknehmenAbgelehntLaedtNeu() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte lade die Seite neu.")
        val m = ForderungModell(q, "f-1", backgroundScope).also { it.erscheinen() }
        runCurrent()
        assertEquals(1, q.ladeZaehler)
        assertEquals("Zu dieser Forderung gibt es inzwischen eine andere Buchung. Bitte lade die Seite neu.", m.zuruecknehmen("Doppelt"))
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
        assertTrue(m.staffelSpeichern(art, falsch) != null)
        assertEquals(listOf("beitragsarten 2026"), q.aufrufe)
        assertNull(m.staffelSpeichern(art, listOf(StaffelEingabe(7, 9, "50"), StaffelEingabe(10, 12, "25"))))
        assertEquals("staffel a-einzel 7-9:50.0,10-12:25.0", q.aufrufe[1])
        assertEquals("Anteil im Eintrittsjahr gespeichert.", m.meldung?.text)
    }

    @Test
    fun leereStaffelHeisstVollerBeitrag() = runTest {
        val q = MitgliederAttrappe()
        val m = BeitragsartenModell(q, uhr = { MitgliederAttrappe.JETZT }, bereich = backgroundScope)
        m.erscheinen()
        runCurrent()
        assertNull(m.staffelSpeichern(m.stand!!.first(), emptyList()))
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
        assertNull(m.anlegen("satzung", "Satzung 2027", "Neu.", "mitglieder"))
        assertEquals("Die neue Fassung gilt jetzt.", m.meldung?.text)
        assertNull(m.aendern("r-datenschutz-1", 1, "Datenschutz", "Neu."))
        assertEquals("Text gespeichert.", m.meldung?.text)
        assertEquals(listOf("anlegen satzung Satzung 2027 mitglieder", "aendern r-datenschutz-1 1 Datenschutz"), q.aufrufe)
    }

    @Test
    fun rechtstextFehlerBleibtImBlatt() = runTest {
        val q = MitgliederAttrappe(schreibfehler = "Dieser Text hat schon Zustimmungen.")
        val m = RechtstexteModell(q, backgroundScope)
        m.erscheinen()
        runCurrent()
        assertEquals(1, q.ladeZaehler)
        assertEquals("Dieser Text hat schon Zustimmungen.", m.aendern("r-satzung-2", 2, "Satzung", "x"))
        assertNull(m.meldung)
        // Abgelehnt (23514, inzwischen geaendert): Die Liste hinter dem offenen Blatt laedt neu.
        runCurrent()
        assertEquals(2, q.ladeZaehler)
    }
}
