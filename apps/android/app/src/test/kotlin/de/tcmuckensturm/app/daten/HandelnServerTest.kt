package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Der Kopf x-tcm-person auf dem Draht: welche Person bei welcher RPC
 * mitgeht, und was passiert, wenn die Datenbank ihn ablehnt
 * (zurueck zur eigenen Person, ich() neu laden, Satz der Datenbank).
 */
class HandelnServerTest : ServerTest() {
    private val kopf = IchLogik.HANDELN_KOPF

    /** Anna handelt fuer Ben (vertreten) und zahlt fuer Lena (nur Abrechnung). */
    private val ich = testIch(
        id = "anna", vorname = "Anna", nachname = "Meier",
        weitere = listOf(
            IchPerson("ben", "Ben", "Meier", minderjaehrig = true, art = "vertretung"),
            IchPerson("lena", "Lena", "Meier", art = "zahler"),
        ),
    )

    private suspend fun handeln(fuer: String?): Handeln = Handeln().also {
        it.ichSetzen(ich)
        if (fuer != null) it.waehlen(fuer)
    }

    @Test
    fun eigenePersonOhneKopf() = runBlocking {
        server.rpc("meine_buchungen", "[]")
        server.rpc("meine_forderungen", "[]")
        val h = handeln(null)
        Rpc(client, h).aufruf("meine_buchungen")
        Rpc(client, h).aufruf("meine_forderungen")
        assertNull(server.rpcAnfrage("meine_buchungen").kopf[kopf])
        assertNull(server.rpcAnfrage("meine_forderungen").kopf[kopf])
    }

    @Test
    fun fuerBenGehtDerKopfMit() = runBlocking {
        server.rpc("meine_buchungen", "[]")
        server.rpc("mein_beitrag", "{}")
        server.rpc("mandat_erteilen", "{}")
        server.rpc("plaetze_aktiv", "[]")
        server.rpc("meine_benachrichtigungen", "[]")
        val rpc = Rpc(client, handeln("ben"))
        rpc.aufruf("meine_buchungen")
        rpc.aufruf("mein_beitrag")
        rpc.aufruf("mandat_erteilen")
        rpc.aufruf("plaetze_aktiv")
        rpc.aufruf("meine_benachrichtigungen")
        assertEquals("ben", server.rpcAnfrage("meine_buchungen").kopf[kopf])
        assertEquals("ben", server.rpcAnfrage("mein_beitrag").kopf[kopf])
        // TCM-97: plaetze_aktiv prueft die Mitgliedschaft der betroffenen Person und nimmt den Kopf.
        assertEquals("ben", server.rpcAnfrage("plaetze_aktiv").kopf[kopf])
        // Ohne Kopf: das Mandat gilt immer fuers angemeldete Konto, die Glocke liest nur die angemeldete Person.
        assertNull(server.rpcAnfrage("mandat_erteilen").kopf[kopf])
        assertNull(server.rpcAnfrage("meine_benachrichtigungen").kopf[kopf])
    }

    /** Fuer Lena zahlt Anna nur: der Kopf geht an die Abrechnung, nicht ans Handeln. */
    @Test
    fun fuerLenaNurDieAbrechnung() = runBlocking {
        server.rpc("meine_forderungen", "[]")
        server.rpc("mein_beitrag", "{}")
        server.rpc("meine_buchungen", "[]")
        val rpc = Rpc(client, handeln("lena"))
        rpc.aufruf("meine_forderungen")
        rpc.aufruf("mein_beitrag")
        rpc.aufruf("meine_buchungen")
        assertEquals("lena", server.rpcAnfrage("meine_forderungen").kopf[kopf])
        assertEquals("lena", server.rpcAnfrage("mein_beitrag").kopf[kopf])
        assertNull(server.rpcAnfrage("meine_buchungen").kopf[kopf])
    }

    /** Ohne Handeln (Widgets, Push): nie ein Kopf. */
    @Test
    fun ohneHandelnNieEinKopf() = runBlocking {
        server.rpc("meine_buchungen", "[]")
        Rpc(client).aufruf("meine_buchungen")
        assertNull(server.rpcAnfrage("meine_buchungen").kopf[kopf])
    }

    @Test
    fun abgelehnterKopfFuehrtZurueck() = runBlocking {
        val h = handeln("ben")
        var neuGeladen = 0
        h.ichNeuLaden = { neuGeladen++ }
        server.rpc("meine_buchungen", Antwort.dbFehler(DbFehler.HANDELN_ABGELEHNT_TEXT, code = "42501", status = 403))
        val fehler = runCatching { Rpc(client, h).aufruf("meine_buchungen") }.exceptionOrNull()
        assertTrue(fehler is Meldung)
        assertEquals(DbFehler.HANDELN_ABGELEHNT_TEXT, (fehler as Meldung).text)
        assertEquals("anna", h.handelndePerson?.id)
        assertNull(h.fuerAndere)
        assertEquals(DbFehler.HANDELN_ABGELEHNT_TEXT, h.abgelehnt.value)
        assertEquals(1, neuGeladen)
        // Der naechste Aufruf geht ohne Kopf.
        server.rpc("meine_buchungen", "[]")
        Rpc(client, h).aufruf("meine_buchungen")
        assertNull(server.rpcs("meine_buchungen").last().kopf[kopf])
    }

    /** Ein anderer 42501 ist kein abgelehnter Kopf: die Wahl bleibt. */
    @Test
    fun andereBerechtigungBleibt() = runBlocking {
        val h = handeln("ben")
        server.rpc("meine_buchungen", Antwort.dbFehler("permission denied", code = "42501", status = 403))
        runCatching { Rpc(client, h).aufruf("meine_buchungen") }
        assertEquals("ben", h.handelndePerson?.id)
        assertNull(h.abgelehnt.value)
    }
}
