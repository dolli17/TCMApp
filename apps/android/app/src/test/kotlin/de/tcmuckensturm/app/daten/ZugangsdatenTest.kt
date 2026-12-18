package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * ich() gegen nachgebaute Antworten: was gefragt wird, wie die Antwort
 * gelesen wird und was bei Fehlern herauskommt.
 */
class ZugangsdatenTest : ServerTest() {
    private val daten by lazy { Zugangsdaten(client) }

    @Test
    fun ichLiestDieAntwort() = runBlocking {
        server.rpc(
            "ich",
            """
            {"zugang":true,"grund":null,"theke":false,"person":{"id":"p1","vorname":"Max","nachname":"Muster"},
             "rollen":["vorstand","platzwart"],"volle_rechte":true,"mitglied":true,"onboarding_offen":false,
             "personen":[{"id":"p1","vorname":"Max","nachname":"Muster","art":"selbst","mitglied":true},
                         {"id":"k1","vorname":"Mia","nachname":"Muster","art":"vertretung","minderjaehrig":true}],
             "neu":1}
            """,
        )
        val ich = daten.ich()
        assertEquals(IchKurz("p1", "Max", "Muster"), ich.person)
        assertEquals(listOf("vorstand", "platzwart"), ich.rollen)
        assertEquals(true, ich.platzRechte)

        val anfrage = server.rpcAnfrage("ich")
        assertEquals("POST", anfrage.methode)
        assertEquals("{}", anfrage.parameter)
    }

    /** Ohne `personen` in der Antwort: die App braucht das Feld nicht. */
    @Test
    fun ichOhnePersonen() = runBlocking {
        server.rpc("ich", """{"zugang":true,"mitglied":true,"person":{"id":"p1","vorname":"Max","nachname":"Muster"},"rollen":[]}""")
        val ich = daten.ich()
        assertEquals(IchKurz("p1", "Max", "Muster"), ich.person)
        assertEquals(true, ich.mitglied)
    }

    /** Ohne Person (etwa die Theke): Zugang nach der Antwort, keine Personen. */
    @Test
    fun ichOhnePerson() = runBlocking {
        server.rpc("ich", """{"zugang":false,"grund":"keine_person","theke":false,"person":null,"rollen":[],"personen":[]}""")
        assertEquals(Ich(zugang = false, grund = "keine_person"), daten.ich())
    }

    /** Eine Antwort, die nicht passt, liest der Kern mit Vorgaben: kein Zugang, keine Person. */
    @Test
    fun ichUnerwarteteAntwort() = runBlocking {
        server.rpc("ich", """{"unerwartet":true}""")
        val ich = daten.ich()
        assertFalse(ich.zugang)
        assertNull(ich.person)
    }

    /** Faellt das Lesen aus, entscheidet die Weiche ohne Antwort (StartLogik) - es wirft nichts. */
    @Test
    fun ichOderNullBeiFehlern() = runBlocking {
        server.rpc("ich", Antwort.SITZUNG_ABGELAUFEN)
        assertNull(daten.ichOderNull())
        server.ohneNetz = true
        assertNull(daten.ichOderNull())
    }

    @Test
    fun ichWirftDenUebersetztenSatz() = runBlocking {
        suspend fun meldung() = meldung { daten.ich() }

        server.rpc("ich", Antwort.dbFehler("permission denied for function ich", code = "42501", status = 403))
        assertEquals("Dafür fehlt dir die Berechtigung.", meldung())

        // Abgelaufene Sitzung: PostgREST meldet englisch - angezeigt wird der allgemeine Satz.
        server.rpc("ich", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(DbFehler.ALLGEMEINER_FEHLER_TEXT, meldung())

        server.ohneNetz = true
        assertEquals(DbFehler.VERBINDUNGSFEHLER_TEXT, meldung())
        assertEquals(3, server.rpcs("ich").size)
    }
}
