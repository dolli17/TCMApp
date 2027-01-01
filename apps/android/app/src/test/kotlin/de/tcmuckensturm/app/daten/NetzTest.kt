package de.tcmuckensturm.app.daten

import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.verwaltung.VerwaltungLogik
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
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import okhttp3.ConnectionPool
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

    /** Der Vorrat an Verbindungen, den OkHttp sonst selbst anlegt, mit denselben Werten. */
    private val vorrat = ConnectionPool()

    init {
        adressen("127.0.0.1")
        (engine as OkHttpEngine).config.config { connectionPool(vorrat) }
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

    /** Laedt fuenfmal gleichzeitig: danach liegen fuenf benutzte Verbindungen im Vorrat, mehr nutzt der Client nicht. */
    private fun seiteLaden() = runBlocking {
        val rpc = rpc // Der Client entsteht auf dem Hauptfaden.
        val alleDa = CountDownLatch(5)
        server.antwort = { alleDa.countDown(); alleDa.await(5, TimeUnit.SECONDS); JSON }
        List(5) { async(Dispatchers.IO) { rpc.aufruf("plaetze_aktiv") } }.awaitAll()
        assertEquals(5, server.angekommen("rpc/plaetze_aktiv"))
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

    /** Ohne Wiederholung waere die Sitzung nach einem Funkloch weg. */
    @Test
    fun sitzungWirdWiederholt() {
        seiteLaden()
        server.antwort = { if (server.angekommen("token") == 1) null else ok(Antwort.sitzung("at-2").text) }
        assertEquals("at-2", runBlocking { client.auth.refreshSession("rt-1") }.accessToken)
        assertEquals(2, server.angekommen("token"))
    }

    /** Die Verwaltung meldet einen fehlenden Tagesplan nicht, der gesperrte Platz stuende dann als unbekannt da. */
    @Test
    fun ladenWirdWiederholt() {
        seiteLaden()
        server.antwort = { pfad ->
            when (pfad.substringAfterLast('/')) {
                "plaetze_uebersicht" -> ok("""[{"id":"c1","name":"Platz 1","aktiv":true}]""")
                "tagesplan" -> if (server.angekommen("rpc/tagesplan") == 1) null else ok(SPERRUNG)
                else -> ok("[]")
            }
        }
        val stand = runBlocking { Verwaltungsdaten(client).laden(Instant.parse("2026-10-29T15:30:00Z")) }
        assertEquals("gesperrt bis 17:00", VerwaltungLogik.platzHinweis(aktiv = true, bekannt = true, stand.zustand?.get("c1")).first)
        assertEquals(2, server.angekommen("rpc/tagesplan"))
    }

    /**
     * Stellt die Verbindungen im Vorrat so, als laegen sie schon so lange. OkHttp misst das mit System.nanoTime und
     * nimmt keine andere Uhr. Heissen die Felder nach einem Update anders, wird der Test hier rot.
     */
    private fun liegenSeit(sekunden: Long) {
        warteBis("alle Verbindungen liegen im Vorrat") { vorrat.connectionCount().let { it > 0 && it == vorrat.idleConnectionCount() } }
        val innen = ConnectionPool::class.java.getDeclaredField("delegate").apply { isAccessible = true }.get(vorrat)
        val alle = innen.javaClass.getDeclaredField("connections").apply { isAccessible = true }.get(innen) as Collection<*>
        for (verbindung in alle.filterNotNull()) {
            val idleAtNs = verbindung.javaClass.getDeclaredField("idleAtNs").apply { isAccessible = true }
            synchronized(verbindung) { idleAtNs.setLong(verbindung, System.nanoTime() - TimeUnit.SECONDS.toNanos(sekunden)) }
        }
    }

    /** OkHttp prueft eine Verbindung, die zehn Sekunden lag, vor dem Senden. */
    @Test
    fun ladenNachToterVerbindungGelingt() {
        seiteLaden()
        server.verbindungenSchliessen()
        liegenSeit(sekunden = 11)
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
        const val SPERRUNG =
            """[{"belegung_id":"b1","platz_id":"c1","beginn":"2026-10-29T15:00:00Z","ende":"2026-10-29T16:00:00Z","sorte":"sperrung"}]"""
    }
}

/** Ein HTTP-Server, der jede Anfrage ganz liest, sie zaehlt und dann antwortet oder ohne Antwort auflegt. */
private class Testserver : AutoCloseable {
    private val lauscher = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
    private val verbindungen = CopyOnWriteArrayList<Socket>()
    val port: Int get() = lauscher.localPort

    /** Die Pfade aller Anfragen, die ganz angekommen sind. */
    val angekommen = CopyOnWriteArrayList<String>()

    /** Die rohe Antwort zum Pfad; null legt ohne Antwort auf. */
    @Volatile var antwort: (String) -> String? = { null }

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
            val pfad = ein.zeile()?.split(' ')?.get(1)?.substringBefore('?') ?: return
            var laenge = 0
            while (true) {
                val kopf = ein.zeile() ?: return
                if (kopf.isEmpty()) break
                if (kopf.startsWith("Content-Length:", ignoreCase = true)) laenge = kopf.substringAfter(':').trim().toInt()
            }
            if (ein.readNBytes(laenge).size < laenge) return
            angekommen += pfad
            val text = antwort(pfad) ?: return
            verbindung.getOutputStream().run { write(text.toByteArray()); flush() }
        }
    }

    /** null: Die Verbindung endet mitten in der Zeile. */
    private fun InputStream.zeile(): String? = buildString {
        while (true) {
            val zeichen = read()
            if (zeichen == -1) return null
            if (zeichen == '\n'.code) break
            append(zeichen.toChar())
        }
    }.trimEnd('\r')
}
