package de.tcmuckensturm.app.daten

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Die FCM-Marke in der Datenbank an- und abmelden (push_geraet_anmelden, push_geraet_abmelden, push_geraet_aktiv). */
class PushdatenTest : ServerTest() {
    private val daten by lazy { Pushdaten(client) }

    @Test
    fun anmelden() = runBlocking {
        server.rpc("push_geraet_anmelden", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Benachrichtigungen sind eingeschaltet."), daten.anmelden("fcm-1", "Pixel von Anna"))
        // Ohne Geraetenamen fehlt der Parameter, statt null oder leer zu sein.
        daten.anmelden("fcm-2", null)
        daten.anmelden("fcm-3", "  ")
        assertEquals(
            listOf(
                """{"p_anbieter":"fcm","p_geraetename":"Pixel von Anna","p_plattform":"android","p_token":"fcm-1"}""",
                """{"p_anbieter":"fcm","p_plattform":"android","p_token":"fcm-2"}""",
                """{"p_anbieter":"fcm","p_plattform":"android","p_token":"fcm-3"}""",
            ),
            server.rpcs("push_geraet_anmelden").map { it.parameter },
        )
    }

    @Test
    fun abmelden() = runBlocking {
        server.rpc("push_geraet_abmelden", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Benachrichtigungen sind ausgeschaltet."), daten.abmelden("fcm-1"))
        assertEquals("""{"p_token":"fcm-1"}""", server.rpcAnfrage("push_geraet_abmelden").parameter)
    }

    @Test
    fun aktiv() = runBlocking {
        server.rpc("push_geraet_aktiv", "true")
        assertTrue(daten.aktiv("fcm-1"))
        server.rpc("push_geraet_aktiv", "false")
        assertFalse(daten.aktiv("fcm-1"))
        assertEquals("""{"p_token":"fcm-1"}""", server.rpcs("push_geraet_aktiv").first().parameter)
    }

    /** Ein Fehler steht als Satz im Ergebnis und haelt nichts auf; `aktiv` ist dann einfach false. */
    @Test
    fun fehler() = runBlocking {
        server.rpc("push_geraet_anmelden", Antwort.dbFehler("Du bist nicht angemeldet."))
        assertEquals(Ergebnis.fehler("Du bist nicht angemeldet."), daten.anmelden("fcm-1", null))
        server.rpc("push_geraet_abmelden", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(Ergebnis.fehler(ALLGEMEIN), daten.abmelden("fcm-1"))
        server.rpc("push_geraet_aktiv", Antwort.SITZUNG_ABGELAUFEN)
        assertFalse(daten.aktiv("fcm-1"))
        server.rpc("push_geraet_aktiv", "null")
        assertFalse(daten.aktiv("fcm-1"))

        server.ohneNetz = true
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.anmelden("fcm-1", null))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.abmelden("fcm-1"))
        assertFalse(daten.aktiv("fcm-1"))
    }
}
