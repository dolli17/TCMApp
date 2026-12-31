package de.tcmuckensturm.app.daten

import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.daten.Planmeldung.Art
import io.github.jan.supabase.annotations.SupabaseInternal
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.minimalConfig
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.realtime.Realtime
import io.github.jan.supabase.realtime.RealtimeMessage
import io.github.jan.supabase.realtime.RealtimeProtocolVersion
import io.github.jan.supabase.realtime.websocket.RealtimeWebsocket
import io.github.jan.supabase.realtime.websocket.RealtimeWebsocketFactory
import io.ktor.websocket.Frame
import java.io.IOException
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Der Kanal auf belegungen mit dem echten Realtime von supabase-kt, nur die Leitung ist nachgebaut. Sie antwortet wie
 * der Server: erst der Beitritt, eine Sekunde danach "Subscribed to PostgreSQL". Fristen wie im Betrieb, Uhr gestellt.
 */
@OptIn(SupabaseInternal::class)
@RunWith(AndroidJUnit4::class)
class PlatzkanalTest {
    private class Leitung(private val test: TestScope) : RealtimeWebsocket {
        private val eingang = Channel<Frame>(Channel.UNLIMITED)
        private var ref = 0
        private var thema = ""
        var stumm = false

        override val hasIncomingMessages = true
        override fun makeRef() = "${++ref}"
        override suspend fun receive() = eingang.receive()
        override suspend fun send(data: ByteArray) = Unit
        override suspend fun blockUntilDisconnect() = awaitCancellation()
        override fun disconnect() = Unit

        override suspend fun send(message: RealtimeMessage, vsn: RealtimeProtocolVersion) {
            if (stumm) return
            when (message.event) {
                "phx_join" -> {
                    thema = message.topic
                    kommt("phx_reply", """{"status":"ok","response":{"postgres_changes":[$ABO]}}""", message.ref)
                    test.backgroundScope.launch {
                        delay(1_000)
                        abonniert()
                    }
                }
                else -> kommt("phx_reply", """{"status":"ok","response":{}}""", message.ref, message.topic)
            }
        }

        fun kommt(ereignis: String, inhalt: String, ref: String? = null, thema: String = this.thema) {
            eingang.trySend(Frame.Text("""[null,${ref?.let { "\"$it\"" }},"$thema","$ereignis",$inhalt]"""))
        }

        fun abonniert() =
            kommt("system", """{"extension":"postgres_changes","status":"ok","message":"Subscribed to PostgreSQL","channel":"plan"}""")

        fun geloescht(id: String) = kommt(
            "postgres_changes",
            """{"ids":[7],"data":{"schema":"public","table":"belegungen","type":"DELETE","columns":[],""" +
                """"commit_timestamp":"2026-10-29T09:00:00Z","old_record":{"id":"$id"},"errors":null}}""",
        )

        fun reisst() {
            eingang.close(IOException("Software caused connection abort"))
        }
    }

    private class Kanal(private val test: TestScope) {
        val leitungen = mutableListOf<Leitung>()
        var ohneNetz = false
        val gemeldet = mutableListOf<Planmeldung>()
        private val client = createSupabaseClient("https://tcm.test", Serverattrappe.SCHLUESSEL) {
            httpEngine = Serverattrappe()
            coroutineDispatcher = StandardTestDispatcher(test.testScheduler)
            install(Auth) { minimalConfig() }
            install(Postgrest)
            install(Realtime) {
                accessToken = { null }
                websocketFactory = object : RealtimeWebsocketFactory {
                    override suspend fun create(url: String): RealtimeWebsocket {
                        if (ohneNetz) throw IOException("Network is unreachable")
                        return Leitung(test).also { leitungen += it }
                    }
                }
            }
        }

        init {
            test.backgroundScope.launch { Platzdaten(client).aenderungen().collect { gemeldet += it } }
        }

        /** Was seit dem letzten Mal ankam. */
        fun nach(sekunden: Int): List<Planmeldung> {
            test.advanceTimeBy(sekunden * 1_000L)
            test.runCurrent()
            return gemeldet.toList().also { gemeldet.clear() }
        }

        suspend fun schliessen() = client.close()
    }

    private companion object {
        const val ABO = """{"id":7,"schema":"public","table":"belegungen","event":"*"}"""
        val ALLES = Planmeldung(Art.GEAENDERT, id = null)
    }

    private fun kanalTest(test: suspend TestScope.(Kanal) -> Unit) = runTest {
        val kanal = Kanal(this)
        try {
            test(kanal)
        } finally {
            kanal.schliessen()
        }
    }

    @Test
    fun erstesVerbindenMeldetNichts() = kanalTest { k ->
        assertEquals(emptyList<Planmeldung>(), k.nach(60))
        k.leitungen.single().geloescht("b1")
        assertEquals(listOf(Planmeldung(Art.WEG, "b1")), k.nach(1))
    }

    /** Eine lange Serie auf einmal: supabase-kt haelt von sich aus nur 64 Meldungen und verwirft den Rest still. */
    @Test
    fun nichtsGehtUnter() = kanalTest { k ->
        k.nach(5)
        repeat(200) { k.leitungen.single().geloescht("b$it") }
        assertEquals(200, k.nach(1).size)
    }

    @Test
    fun jedeUnterbrechungMeldetEinmal() = kanalTest { k ->
        k.nach(5)
        repeat(2) {
            k.leitungen.last().reisst()
            // Wieder verbunden wird nach sieben Sekunden. Beigetreten ist er dann, abonniert erst eine Sekunde spaeter.
            assertEquals(emptyList<Planmeldung>(), k.nach(7))
            assertEquals(it + 2, k.leitungen.size)
            assertEquals(listOf(ALLES), k.nach(60))
        }
        k.leitungen.last().geloescht("b1")
        assertEquals("der neue Kanal lebt", listOf(Planmeldung(Art.WEG, "b1")), k.nach(1))
    }

    /** Im Funkloch scheitern mehrere Versuche, gemeldet wird erst der, der gelingt. */
    @Test
    fun langeOhneNetz() = kanalTest { k ->
        k.nach(5)
        k.ohneNetz = true
        k.leitungen.last().reisst()
        assertEquals(emptyList<Planmeldung>(), k.nach(60))
        k.ohneNetz = false
        assertEquals(listOf(ALLES), k.nach(60))
    }

    /** Beim Wechsel ins Mobilnetz reisst nichts, es kommt nur keine Antwort mehr. Das merkt der Herzschlag. */
    @Test
    fun verstummteLeitung() = kanalTest { k ->
        k.nach(5)
        k.leitungen.last().stumm = true
        assertEquals(listOf(ALLES), k.nach(60))
    }

    /** Der Server verliert die Datenbank und abonniert von sich aus neu, die Leitung bleibt stehen. */
    @Test
    fun serverAbonniertNeu() = kanalTest { k ->
        k.nach(5)
        k.leitungen.single().abonniert()
        assertEquals(listOf(ALLES), k.nach(1))
    }
}
