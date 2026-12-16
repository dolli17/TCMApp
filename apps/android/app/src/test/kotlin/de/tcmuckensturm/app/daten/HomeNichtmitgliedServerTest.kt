package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.home.HomeModell
import de.tcmuckensturm.kern.IchLogik
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * TCM-97: Wer kein Mitglied ist (ein Elternteil wie Eva, ein ausgetretenes
 * Mitglied wie Otto, das Thekengeraet), bekam auf Home vier rote Karten
 * „Das geht nur für Mitglieder.“ Wie im Web (apps/web/src/app/page.tsx,
 * `nurMitglied`) fragt Home die RPCs fuer Mitglieder dann gar nicht erst;
 * die Termine der Kinder mit Mitgliedschaft kommen weiter mit ihrem Kopf.
 */
class HomeNichtmitgliedServerTest : ServerTest() {
    private val kopf = IchLogik.HANDELN_KOPF

    /** Die RPCs, die private.ist_mitglied() fuer die handelnde Person pruefen. */
    private val nurMitglieder = listOf(
        "meine_buchungen", "plaetze_aktiv", "tagesplan", "buchungsregeln",
        "belegungsarten_aktiv", "offene_spiele", "veranstaltungen_fuer_mich",
    )

    private val abgelehnt = Antwort.dbFehler("Das geht nur für Mitglieder.", code = "42501", status = 403)

    private fun buchung(id: String) = """{"belegung_id":"$id","beginn":"2030-10-30T15:00:00Z","ende":"2030-10-30T16:00:00Z"}"""

    /** Wie die Datenbank: ohne Kopf (Eva selbst) abgelehnt, fuer Kai mit Kopf erlaubt. */
    private fun datenbankWieLokal() {
        for (rpc in nurMitglieder) {
            server.rpc(rpc) { a ->
                when {
                    a.kopf[kopf] == null -> abgelehnt
                    rpc == "meine_buchungen" -> Antwort(200, "[${buchung("b-" + a.kopf[kopf])}]")
                    else -> Antwort(200, "[]")
                }
            }
        }
    }

    @Test
    fun elternteilOhneMitgliedschaftSiehtKeineFehler() = runBlocking {
        server.rpc(
            "ich",
            """{"zugang":true,"mitglied":false,"person":{"id":"eva","vorname":"Eva","nachname":"Elternteil"},
                "personen":[{"id":"eva","vorname":"Eva","nachname":"Elternteil","art":"selbst","mitglied":false},
                            {"id":"kai","vorname":"Kai","nachname":"Elternteil","art":"vertretung","mitglied":true,"minderjaehrig":true}]}""",
        )
        datenbankWieLokal()
        val inhalt = HomeModell.lade(Startdaten(client))
        assertFalse(inhalt.mitglied)
        assertNull(inhalt.termine.fehler)
        assertNull(inhalt.frei.fehler)
        assertNull(inhalt.offen.fehler)
        assertNull(inhalt.events.fehler)
        // Ohne Kopf fragt Home keine RPC fuer Mitglieder.
        assertTrue(server.anfragen.filter { it.rpc in nurMitglieder }.all { it.kopf[kopf] == "kai" })
        // Die Termine von Kai kommen weiter.
        assertEquals(listOf("kai"), inhalt.vertreten.map { it.person.id })
        assertEquals(listOf("b-kai"), inhalt.vertreten[0].buchungen.map { it.belegungId })
    }

    @Test
    fun ausgetretenesMitgliedSiehtKeineFehler() = runBlocking {
        server.rpc(
            "ich",
            """{"zugang":true,"mitglied":false,"person":{"id":"otto","vorname":"Otto","nachname":"Ausgetreten"},
                "personen":[{"id":"otto","vorname":"Otto","nachname":"Ausgetreten","art":"selbst","mitglied":false}]}""",
        )
        datenbankWieLokal()
        val inhalt = HomeModell.lade(Startdaten(client))
        assertFalse(inhalt.mitglied)
        assertNull(inhalt.termine.fehler)
        assertNull(inhalt.events.fehler)
        assertTrue(inhalt.vertreten.isEmpty())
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
        assertEquals("meine_buchungen" in server.gefragt, true)
    }
}
