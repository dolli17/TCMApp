package de.tcmuckensturm.app.daten

import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.start.Umgebung
import io.github.jan.supabase.auth.MemorySessionManager
import io.github.jan.supabase.auth.auth
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.okhttp.OkHttpEngine
import java.io.BufferedInputStream
import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import okhttp3.Dns
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Wie oft eine Anfrage wirklich beim Server ankommt: der Client der App mit dem echten OkHttp gegen einen kleinen
 * Server auf diesem Rechner. OkHttp wiederholt nur auf einer schon benutzten Verbindung, deshalb laedt jeder Test
 * vorher etwas, so wie die App vor jedem Knopf eine Seite laedt.
 */
@RunWith(AndroidJUnit4::class)
class NetzTest {
    private val server = Testserver()
    private val engine: HttpClientEngine = SupabaseVerbindung.netz()
    private val client by lazy {
        supabaseVorbereiten()
        val umgebung = Umgebung("http://tcm.test:${server.port}", Serverattrappe.SCHLUESSEL, siteUrl = null, urlSchema = "tcmlokal")
        SupabaseVerbindung.client(umgebung, MemorySessionManager(), engine = engine)
    }
    private val rpc by lazy { Rpc(client) }

    init {
        adressen("127.0.0.1")
    }

    @After
    fun schliessen() = runBlocking {
        server.close()
        client.close()
        engine.close()
    }

    /** Wohin der Name des Servers zeigt, in dieser Reihenfolge. */
    private fun adressen(vararg ip: String) {
        (engine as OkHttpEngine).config.dns = Dns { ip.map(InetAddress::getByName) }
    }

    /** Laedt dreimal gleichzeitig: danach liegen drei benutzte Verbindungen im Vorrat. */
    private fun seiteLaden() = runBlocking {
        val rpc = rpc // Der Client entsteht auf dem Hauptfaden.
        val alleDa = CountDownLatch(3)
        server.antwort = { alleDa.countDown(); alleDa.await(5, TimeUnit.SECONDS); JSON }
        List(3) { async(Dispatchers.IO) { rpc.aufruf("plaetze_aktiv") } }.awaitAll()
        assertEquals(3, server.angekommen("rpc/plaetze_aktiv"))
        server.angekommen.clear()
    }

    private fun senden() = assertThrows(Meldung::class.java) { runBlocking { rpc.aufruf("rueckmeldung_anlegen") } }

    @Test
    fun abbruchNachDemEmpfangSendetNichtNocheinmal() {
        seiteLaden()
        server.antwort = { null }
        assertTrue(senden().ohneAntwort)
        assertEquals(1, server.angekommen("rpc/rueckmeldung_anlegen"))
    }

    @Test
    fun aufforderungZurWiederholungSendetNichtNocheinmal() {
        for (status in listOf("503 Service Unavailable\r\nRetry-After: 0", "408 Request Timeout")) {
            seiteLaden()
            server.antwort = { "HTTP/1.1 $status\r\nContent-Length: 0\r\n\r\n" }
            assertTrue(senden().ohneAntwort)
            assertEquals(status, 1, server.angekommen("rpc/rueckmeldung_anlegen"))
            server.angekommen.clear()
        }
    }

    /** Hier ist die Wiederholung gewollt, sonst bliebe die Sitzung liegen oder der Start naehme die falsche Abzweigung. */
    @Test
    fun sitzungUndZugangWerdenWiederholt() {
        seiteLaden()
        server.antwort = { if (server.angekommen("token") == 1) null else ok(Antwort.sitzung("at-2").text) }
        assertEquals("at-2", runBlocking { client.auth.refreshSession("rt-1") }.accessToken)
        assertEquals(2, server.angekommen("token"))

        server.antwort = { if (server.angekommen("rpc/ich") == 1) null else JSON }
        runBlocking { rpc.aufruf("ich") }
        assertEquals(2, server.angekommen("rpc/ich"))
    }

    /** OkHttp prueft eine Verbindung, die zehn Sekunden lag, vor dem Senden. Kuerzer geht dieser Test deshalb nicht. */
    @Test
    fun ladenNachToterVerbindungGelingt() {
        seiteLaden()
        server.verbindungenSchliessen()
        Thread.sleep(10_500)
        server.antwort = { JSON }
        runBlocking { rpc.aufruf("plaetze_aktiv") }
        assertEquals(1, server.angekommen("rpc/plaetze_aktiv"))
    }

    @Test
    fun weichtAufDieZweiteAdresseAus() {
        adressen("::1", "127.0.0.1") // Der Server hoert nur auf der zweiten.
        server.antwort = { JSON }
        runBlocking { rpc.aufruf("rueckmeldung_anlegen") }
        assertEquals(1, server.angekommen("rpc/rueckmeldung_anlegen"))
    }

    private companion object {
        fun ok(text: String) =
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ${text.toByteArray().size}\r\n\r\n$text"

        val JSON = ok("{}")
    }
}

/** Ein HTTP-Server, der jede Anfrage ganz liest, sie zaehlt und dann antwortet oder ohne Antwort auflegt. */
private class Testserver : AutoCloseable {
    private val lauscher = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
    private val verbindungen = CopyOnWriteArrayList<Socket>()
    val port: Int get() = lauscher.localPort

    /** Die Pfade aller Anfragen, die ganz angekommen sind. */
    val angekommen = CopyOnWriteArrayList<String>()

    /** Die rohe Antwort; null legt ohne Antwort auf. */
    @Volatile var antwort: () -> String? = { null }

    init {
        thread(isDaemon = true) {
            while (true) {
                val verbindung = runCatching { lauscher.accept() }.getOrNull() ?: break
                verbindungen += verbindung
                thread(isDaemon = true) { runCatching { verbindung.use(::bedienen) } }
            }
        }
    }

    fun angekommen(ende: String): Int = angekommen.count { it.endsWith(ende) }

    fun verbindungenSchliessen() = verbindungen.forEach { it.close() }

    override fun close() {
        lauscher.close()
        verbindungenSchliessen()
    }

    private fun bedienen(verbindung: Socket) {
        val ein = BufferedInputStream(verbindung.getInputStream())
        while (true) {
            val pfad = ein.zeile().split(' ').getOrNull(1) ?: return
            val kopf = generateSequence { ein.zeile().ifEmpty { null } }.toList()
            val laenge = kopf.firstOrNull { it.startsWith("Content-Length:", ignoreCase = true) }
            repeat(laenge?.substringAfter(':')?.trim()?.toInt() ?: 0) { ein.read() }
            angekommen += pfad.substringBefore('?')
            val text = antwort() ?: return
            verbindung.getOutputStream().run { write(text.toByteArray()); flush() }
        }
    }

    private fun InputStream.zeile(): String =
        generateSequence { read().takeIf { it != -1 && it != '\n'.code } }.map { it.toChar() }.joinToString("").trimEnd('\r')
}
