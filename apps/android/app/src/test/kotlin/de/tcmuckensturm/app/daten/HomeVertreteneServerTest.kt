package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.home.HomeModell
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * N-h (Teil 22): Die Startseite fragt die Termine jeder vertretenen Person
 * mit ihrem Kopf ab (meine_buchungen, veranstaltungen_fuer_mich). Personen
 * mit art = zahler werden nicht gefragt; die Wahl im Umschalter bleibt.
 */
class HomeVertreteneServerTest : ServerTest() {
    private val kopf = IchLogik.HANDELN_KOPF

    private val ich = testIch(
        id = "anna", vorname = "Anna", nachname = "Meier",
        weitere = listOf(
            IchPerson("kai", "Kai", "Meier", minderjaehrig = true, mitglied = true, art = "vertretung"),
            IchPerson("lina", "Lina", "Meier", minderjaehrig = true, mitglied = true, art = "vertretung"),
            IchPerson("paul", "Paul", "Meier", art = "zahler"),
        ),
    )

    private fun buchung(id: String) = """{"belegung_id":"$id","beginn":"2030-10-30T15:00:00Z","ende":"2030-10-30T16:00:00Z"}"""

    @Test
    fun jeKindEinAufrufMitSeinemKopf() = runBlocking {
        server.rpc("meine_buchungen") { a -> Antwort(200, "[${buchung("b-" + (a.kopf[kopf] ?: "anna"))}]") }
        server.rpc("veranstaltungen_fuer_mich", "[]")
        val je = HomeModell.ladeVertretene(Startdaten(client), ich)
        assertEquals(listOf("kai", "lina"), je.map { it.person.id })
        assertEquals(listOf("b-kai"), je[0].buchungen.map { it.belegungId })
        assertEquals(listOf("b-lina"), je[1].buchungen.map { it.belegungId })
        // Je Kind ein Aufruf mit seinem Kopf; Paul (nur Zahler) wird nicht gefragt, Anna hier nicht.
        assertEquals(setOf("kai", "lina"), server.rpcs("meine_buchungen").map { it.kopf[kopf] }.toSet())
        assertEquals(2, server.rpcs("meine_buchungen").size)
        assertEquals(setOf("kai", "lina"), server.rpcs("veranstaltungen_fuer_mich").map { it.kopf[kopf] }.toSet())
    }

    @Test
    fun ohneKinderKeinAufruf() = runBlocking {
        val je = HomeModell.ladeVertretene(Startdaten(client), testIch())
        assertTrue(je.isEmpty())
        assertTrue(server.anfragen.isEmpty())
    }

    /**
     * Z-j (Teil 23): Fuer eine vertretene Person ohne laufende Mitgliedschaft
     * fragt die Startseite keine Termine ab (wie das Web, apps/web/src/app/page.tsx);
     * meine_buchungen und veranstaltungen_fuer_mich lehnen sie ohnehin ab.
     */
    @Test
    fun kindOhneMitgliedschaftWirdNichtGefragt() = runBlocking {
        server.rpc("meine_buchungen") { a -> Antwort(200, "[${buchung("b-" + (a.kopf[kopf] ?: "anna"))}]") }
        server.rpc("veranstaltungen_fuer_mich", "[]")
        val mitOhne = testIch(
            id = "anna", vorname = "Anna", nachname = "Meier",
            weitere = listOf(
                IchPerson("kai", "Kai", "Meier", minderjaehrig = true, mitglied = true, art = "vertretung"),
                IchPerson("mia", "Mia", "Meier", minderjaehrig = true, mitglied = false, art = "vertretung"),
            ),
        )
        val je = HomeModell.ladeVertretene(Startdaten(client), mitOhne)
        assertEquals(listOf("kai"), je.map { it.person.id })
        assertEquals(listOf("kai"), server.rpcs("meine_buchungen").map { it.kopf[kopf] })
        assertEquals(listOf("kai"), server.rpcs("veranstaltungen_fuer_mich").map { it.kopf[kopf] })
    }

    /** Scheitert die Abfrage eines Kindes, bleiben nur seine Listen leer. */
    @Test
    fun fehlerEinesKindesLeertNurSeineListe() = runBlocking {
        server.rpc("meine_buchungen") { a ->
            if (a.kopf[kopf] == "kai") Antwort.dbFehler("Für diese Person darfst du nicht handeln.", code = "42501", status = 403)
            else Antwort(200, "[${buchung("b-lina")}]")
        }
        server.rpc("veranstaltungen_fuer_mich", "[]")
        val je = HomeModell.ladeVertretene(Startdaten(client), ich)
        assertTrue(je[0].buchungen.isEmpty())
        assertEquals(listOf("b-lina"), je[1].buchungen.map { it.belegungId })
    }

    /** Die ganze Startseite: eigene Termine ohne Kopf, dazu die der Kinder; der Name kommt aus ich(). */
    @Test
    fun startseiteMitKindern() = runBlocking {
        server.rpc(
            "ich",
            """{"zugang":true,"mitglied":true,"person":{"id":"anna","vorname":"Anna","nachname":"Meier"},
                "personen":[{"id":"anna","vorname":"Anna","nachname":"Meier","art":"selbst","mitglied":true},
                            {"id":"kai","vorname":"Kai","nachname":"Meier","art":"vertretung","mitglied":true,"minderjaehrig":true},
                            {"id":"paul","vorname":"Paul","nachname":"Meier","art":"zahler"}]}""",
        )
        server.rpc("meine_buchungen") { a -> Antwort(200, "[${buchung("b-" + (a.kopf[kopf] ?: "anna"))}]") }
        server.rpc("veranstaltungen_fuer_mich", "[]")
        val inhalt = HomeModell.lade(Startdaten(client))
        assertEquals("Anna", inhalt.name?.vorname)
        assertEquals("anna", inhalt.selbstId)
        assertEquals(listOf("b-anna"), inhalt.termine.wert?.map { it.belegungId })
        assertEquals(listOf("kai"), inhalt.vertreten.map { it.person.id })
        assertEquals(listOf("b-kai"), inhalt.vertreten[0].buchungen.map { it.belegungId })
        // ich() laeuft ohne Kopf, die eigenen Termine auch.
        assertNull(server.rpcAnfrage("ich").kopf[kopf])
        assertEquals(1, server.rpcs("meine_buchungen").count { it.kopf[kopf] == null })
    }
}
