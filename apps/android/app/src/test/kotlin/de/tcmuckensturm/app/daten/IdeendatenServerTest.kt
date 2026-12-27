package de.tcmuckensturm.app.daten

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Ideen & Fehler (TCM-103) auf dem Draht: ideen, idee_stimme_setzen und
 * rueckmeldung_anlegen (docs/native/app-api.md, "Ideen & Fehler"). Immer
 * ohne Kopf, optionale Parameter fehlen statt null, Fehler kommen als Satz
 * der Datenbank.
 */
class IdeendatenServerTest : ServerTest() {
    private val daten by lazy { Ideendaten(client, "0.1.0") }

    /** So antwortet PostgREST auf ideen(): beschreibung fehlt bei der eigenen Idee (null). */
    private val beispiel = """
        [
          {"id":"a1","titel":"Warteliste für ausgebuchte Plätze","beschreibung":"Bescheid bekommen, sobald jemand storniert.",
           "angelegt_am":"2026-12-11T18:30:00+00:00","stimmen":24,"meine_stimme":false,"ist_eigene":false},
          {"id":"b2","titel":"Flutlicht-Plätze kennzeichnen","beschreibung":null,
           "angelegt_am":"2026-12-13T09:00:00+00:00","stimmen":3,"meine_stimme":true,"ist_eigene":true}
        ]
    """.trimIndent()

    @Test
    fun ideenAusDerBeispielantwort() = runBlocking {
        server.rpc("ideen", beispiel)
        val liste = daten.ideen(IdeenSortierung.BELIEBT)
        assertEquals(2, liste.size)
        assertEquals(
            Idee(
                id = "a1",
                titel = "Warteliste für ausgebuchte Plätze",
                beschreibung = "Bescheid bekommen, sobald jemand storniert.",
                angelegtAm = "2026-12-11T18:30:00+00:00",
                stimmen = 24,
                meineStimme = false,
                istEigene = false,
            ),
            liste[0],
        )
        assertNull(liste[1].beschreibung)
        assertEquals(true, liste[1].istEigene)
        val a = server.rpcAnfrage("ideen")
        assertEquals("""{"p_sortierung":"beliebt"}""", a.parameter)
    }

    @Test
    fun fehlendeFelderSindOptional() = runBlocking {
        server.rpc("ideen", """[{"id":"x","angelegt_am":"2026-12-11T18:30:00+00:00"}]""")
        val i = daten.ideen(IdeenSortierung.NEU).single()
        assertNull(i.titel)
        assertNull(i.stimmen)
        assertNull(i.meineStimme)
        assertEquals("""{"p_sortierung":"neu"}""", server.rpcAnfrage("ideen").parameter)
    }

    @Test
    fun stimmeSetzenLiefertDieNeueZahl() = runBlocking {
        server.rpc("idee_stimme_setzen", "25")
        assertEquals(Schreibergebnis.Ok(25), daten.stimmeSetzen("a1", true))
        val a = server.rpcAnfrage("idee_stimme_setzen")
        assertEquals("""{"p_dafuer":true,"p_id":"a1"}""", a.parameter)
    }

    @Test
    fun stimmeAbgelehntKommtAlsSatzDerDatenbank() = runBlocking {
        server.rpc("idee_stimme_setzen", Antwort.dbFehler("Diese Idee gibt es nicht.", code = "P0002"))
        assertEquals(Schreibergebnis.Fehler("Diese Idee gibt es nicht."), daten.stimmeSetzen("weg", false))
    }

    @Test
    fun ideeEinreichenMitBeschreibung() = runBlocking {
        server.rpc("rueckmeldung_anlegen", "\"$KENNUNG\"")
        assertEquals(Schreibergebnis.Ok(KENNUNG), daten.einreichen(RueckmeldungsArt.IDEE, "  Flutlicht  ", " Abends sehen. "))
        assertEquals(
            """{"p_art":"idee","p_beschreibung":"Abends sehen.","p_plattform":"android","p_titel":"Flutlicht","p_version":"0.1.0"}""",
            server.rpcAnfrage("rueckmeldung_anlegen").parameter,
        )
    }

    /** Ohne Beschreibung fehlt der Parameter, statt null zu sein. */
    @Test
    fun fehlerEinreichenOhneBeschreibung() = runBlocking {
        server.rpc("rueckmeldung_anlegen", "\"$KENNUNG\"")
        assertEquals(Schreibergebnis.Ok(KENNUNG), daten.einreichen(RueckmeldungsArt.FEHLER, "Absturz", "   "))
        assertEquals(
            """{"p_art":"fehler","p_plattform":"android","p_titel":"Absturz","p_version":"0.1.0"}""",
            server.rpcAnfrage("rueckmeldung_anlegen").parameter,
        )
    }

    @Test
    fun ohneVersionFehltDerParameter() = runBlocking {
        server.rpc("rueckmeldung_anlegen", "\"$KENNUNG\"")
        Ideendaten(client, null).einreichen(RueckmeldungsArt.IDEE, "Titel", null)
        assertEquals(
            """{"p_art":"idee","p_plattform":"android","p_titel":"Titel"}""",
            server.rpcAnfrage("rueckmeldung_anlegen").parameter,
        )
    }

    /** Nur die neue Kennung bestaetigt; was sonst mit Status 200 kommt, laesst offen, ob die Idee ankam. */
    @Test
    fun ohneKennungIstNichtsEingereicht() = runBlocking {
        for (keine in Antwort.KEINE_KENNUNG) {
            server.rpc("rueckmeldung_anlegen", keine)
            val e = daten.einreichen(RueckmeldungsArt.IDEE, "Flutlicht", null)
            assertTrue(keine.text, e is Schreibergebnis.Fehler && e.ohneAntwort)
        }
    }

    @Test
    fun einreichenAbgelehnt() = runBlocking {
        val satz = "Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal."
        server.rpc("rueckmeldung_anlegen", Antwort.dbFehler(satz, code = "23514"))
        assertEquals(Schreibergebnis.Fehler(satz), daten.einreichen(RueckmeldungsArt.IDEE, "Noch eine", null))
    }

    @Test
    fun ladefehlerKommtAlsMeldung() = runBlocking {
        server.rpc("ideen", Antwort.dbFehler("Bitte melde dich an.", code = "42501", status = 403))
        assertEquals("Bitte melde dich an.", meldung { daten.ideen(IdeenSortierung.BELIEBT) })
    }
}
