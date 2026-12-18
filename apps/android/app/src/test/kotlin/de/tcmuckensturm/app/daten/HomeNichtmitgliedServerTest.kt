package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.home.HomeModell
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * TCM-97: Wer kein Mitglied ist (ein ausgetretenes Mitglied wie Otto, das
 * Thekengeraet), bekam auf Home vier rote Karten „Das geht nur für
 * Mitglieder.“ Wie im Web (apps/web/src/app/page.tsx, `nurMitglied`) fragt
 * Home die RPCs fuer Mitglieder dann gar nicht erst.
 */
class HomeNichtmitgliedServerTest : ServerTest() {
    /** Die RPCs, die private.ist_mitglied() pruefen. */
    private val nurMitglieder = listOf(
        "meine_buchungen", "plaetze_aktiv", "tagesplan", "buchungsregeln",
        "belegungsarten_aktiv", "offene_spiele", "veranstaltungen_fuer_mich",
    )

    private val abgelehnt = Antwort.dbFehler("Das geht nur für Mitglieder.", code = "42501", status = 403)

    /** Wie die Datenbank: wer kein Mitglied ist, wird abgelehnt. */
    private fun datenbankWieLokal() {
        for (rpc in nurMitglieder) server.rpc(rpc, abgelehnt)
    }

    /** Auch mit weiteren Personen in ich() (die Datenbank liefert sie noch) fragt Home nur ich(). */
    @Test
    fun ausgetretenesMitgliedSiehtKeineFehler() = runBlocking {
        server.rpc(
            "ich",
            """{"zugang":true,"mitglied":false,"person":{"id":"otto","vorname":"Otto","nachname":"Ausgetreten"},
                "personen":[{"id":"otto","vorname":"Otto","nachname":"Ausgetreten","art":"selbst","mitglied":false},
                            {"id":"kai","vorname":"Kai","nachname":"Ausgetreten","art":"vertretung","mitglied":true,"minderjaehrig":true}]}""",
        )
        datenbankWieLokal()
        val inhalt = HomeModell.lade(Startdaten(client))
        assertFalse(inhalt.mitglied)
        assertNull(inhalt.termine.fehler)
        assertNull(inhalt.frei.fehler)
        assertNull(inhalt.offen.fehler)
        assertNull(inhalt.events.fehler)
        assertEquals(listOf("ich"), server.gefragt)
    }

    @Test
    fun thekengeraetSiehtKeineFehler() = runBlocking {
        server.rpc("ich", """{"zugang":true,"theke":true,"mitglied":false,"person":null,"rollen":[],"personen":[]}""")
        datenbankWieLokal()
        val inhalt = HomeModell.lade(Startdaten(client))
        assertFalse(inhalt.mitglied)
        assertNull(inhalt.termine.fehler)
        assertEquals(listOf("ich"), server.gefragt)
    }

    /** Scheitert ich(), bleibt alles wie bisher: Home fragt und zeigt die Fehler der Abschnitte. */
    @Test
    fun ohneIchFragtHomeWieBisher() = runBlocking {
        server.rpc("ich", Antwort.dbFehler("kaputt", code = "XX000", status = 500))
        datenbankWieLokal()
        val inhalt = HomeModell.lade(Startdaten(client))
        assertTrue(inhalt.mitglied)
        assertTrue("meine_buchungen" in server.gefragt)
    }
}
