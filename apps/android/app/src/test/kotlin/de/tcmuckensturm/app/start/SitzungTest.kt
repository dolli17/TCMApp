package de.tcmuckensturm.app.start

import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Pushdaten
import de.tcmuckensturm.app.daten.Serverattrappe
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.daten.client
import de.tcmuckensturm.app.daten.warteBis
import de.tcmuckensturm.app.push.Markenquelle
import de.tcmuckensturm.app.push.PushZentrale
import de.tcmuckensturm.kern.Anmeldefehler
import de.tcmuckensturm.kern.ZugangsGrund
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.MemorySessionManager
import io.github.jan.supabase.auth.SessionManager
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Clock
import kotlin.time.Duration.Companion.hours
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.plus
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Die Weiche mit dem echten Supabase-Client gegen nachgebaute Antworten von
 * Auth und PostgREST: wohin es nach dem Start und nach dem Anmelden geht, was
 * eine abgelaufene Sitzung bewirkt, An- und Abmelden, Passwort vergessen und
 * der Link aus der E-Mail. Die reine Entscheidung prueft StartLogikTest.
 */
@RunWith(AndroidJUnit4::class)
class SitzungTest {
    private val server = Serverattrappe()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var client: SupabaseClient? = null
    private var abgemeldet = 0

    @After
    fun aufraeumen() = runBlocking<Unit> {
        tor.countDown()
        scope.cancel()
        client?.close()
    }

    private fun sitzung(gespeichert: UserSession? = null, push: PushZentrale? = null) = sitzung(MemorySessionManager(gespeichert), push)

    private fun sitzung(ablage: SessionManager, push: PushZentrale? = null): Sitzung {
        val c = server.client(ablage).also { client = it }
        return Sitzung(Serverattrappe.UMGEBUNG, c, scope, push = push, nachAbmelden = { abgemeldet++ }).also { it.starten() }
    }

    /** Eine gespeicherte Sitzung; `abgelaufen`: das Zugriffstoken gilt seit einer Stunde nicht mehr. */
    private fun gespeichert(abgelaufen: Boolean = false) = UserSession(
        accessToken = "at-alt",
        refreshToken = "rt-alt",
        expiresIn = 3600,
        tokenType = "bearer",
        user = null,
        expiresAt = if (abgelaufen) Clock.System.now() - 1.hours else Clock.System.now() + 1.hours,
    )

    private fun Sitzung.wartetAuf(ziel: StartZiel) = warteBis("Ziel $ziel, ist ${this.ziel.value}") { this.ziel.value == ziel }

    private inline fun <reified T : PasswortZustand> Sitzung.wartetAufPasswort(): T {
        warteBis("Passwort-Zustand ${T::class.simpleName}, ist ${passwort.value}") { passwort.value is T }
        return passwort.value as T
    }

    private fun zugang(text: String = """{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""") = server.rpc("ich", text)

    private fun anmeldungGelingt(zugriff: String = "at-1", email: String = "max@tcm.local") =
        server.auth("token") { Antwort.sitzung(zugriff, email) }

    // ---- Start ----------------------------------------------------------------

    @Test
    fun ohneSitzungZurAnmeldung() = runBlocking<Unit> {
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        // Ohne Sitzung wird der Server gar nicht gefragt.
        assertTrue(server.anfragen.isEmpty())
    }

    @Test
    fun gespeicherteSitzungFuehrtInDieTabs() = runBlocking<Unit> {
        zugang()
        val s = sitzung(gespeichert())
        s.wartetAuf(StartZiel.Tabs)
        // Gefragt wird mit dem Token der gespeicherten Sitzung.
        assertEquals("Bearer at-alt", server.rpcs("ich").first().kopf["Authorization"])
        assertTrue(server.auths("token").isEmpty())
    }

    @Test
    fun wartelisteErstMitWiederhergestellterSitzungLaden() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        assertNull(s.anmelden("max@tcm.local", "geheim 123"))
        s.wartetAuf(StartZiel.Tabs)
        val c = s.client
        val prozess = ProcessLifecycleOwner.get().lifecycle as LifecycleRegistry
        warteBis("Sitzung wird aufgefrischt") { c.auth.isAutoRefreshRunning }
        prozess.handleLifecycleEvent(Lifecycle.Event.ON_STOP)
        warteBis("App im Hintergrund") { c.auth.sessionStatus.value is SessionStatus.Initializing }
        server.rpc("veranstaltungen_fuer_mich", """[{"id":"e1","beginn":"2026-07-04T16:00:00Z","mein_stand":"wartend","personen":1}]""")
        server.rpc("mein_wartelistenplatz", "1")
        // Wie beim Zurückkehren läuft das Laden schon los, bevor der Hauptfaden
        // die gespeicherte Sitzung an das SDK übergeben hat.
        val detail = scope.async(start = CoroutineStart.UNDISPATCHED) { Vereinsdaten(c).veranstaltung("e1") }
        prozess.handleLifecycleEvent(Lifecycle.Event.ON_START)
        warteBis("Veranstaltung") { detail.isCompleted }
        assertEquals(1, detail.await()?.wartePlatz)
        for (rpc in listOf("veranstaltungen_fuer_mich", "mein_wartelistenplatz")) {
            assertEquals("Bearer at-1", server.rpcAnfrage(rpc).kopf["Authorization"])
        }
    }

    /** Das Zugriffstoken ist abgelaufen, das Erneuern gelingt: weiter in die Tabs, mit dem neuen Token. */
    @Test
    fun abgelaufeneSitzungWirdErneuert() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt("at-neu")
        val s = sitzung(gespeichert(abgelaufen = true))
        s.wartetAuf(StartZiel.Tabs)
        val erneuern = server.auths("token").single()
        assertEquals("refresh_token", erneuern.abfrage["grant_type"])
        assertEquals("""{"refresh_token":"rt-alt"}""", erneuern.parameter)
        assertEquals("Bearer at-neu", server.rpcs("ich").last().kopf["Authorization"])
    }

    /** Auch das Erneuerungstoken gilt nicht mehr (lange nicht benutzt, woanders abgemeldet): zur Anmeldung. */
    @Test
    fun abgelaufeneSitzungOhneErneuernZurAnmeldung() = runBlocking<Unit> {
        zugang()
        server.auth("token") { Antwort.authFehler(400, "refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found") }
        val s = sitzung(gespeichert(abgelaufen = true))
        s.wartetAuf(StartZiel.Anmelden)
        assertEquals(1, server.auths("token").size)
        assertNull(client!!.auth.currentSessionOrNull())
    }

    /** Scheitert nur das Erneuern, weil das Netz fehlt, bleibt man angemeldet - die Tabs zeigen dann ihre Fehler. */
    @Test
    fun abgelaufeneSitzungOhneNetzBleibtAngemeldet() = runBlocking<Unit> {
        server.ohneNetz = true
        val s = sitzung(gespeichert(abgelaufen = true))
        s.wartetAuf(StartZiel.Tabs)
        assertEquals(0, abgemeldet)
        assertNull("gilt nicht als Abmelden", withTimeoutOrNull(200) { s.konto.map { it ?: "niemand" }.first() })
    }

    /** Die Rechte kommen nach, sobald die Sitzung wieder gilt: mit einer Anfrage und ohne die Tabs zu verlassen. */
    @Test
    fun ohneNetzGestartetKommenDieRechteNach() = runBlocking<Unit> {
        server.ohneNetz = true
        val s = sitzung(gespeichert(abgelaufen = true))
        s.wartetAuf(StartZiel.Tabs)
        scope.launch(start = CoroutineStart.UNDISPATCHED) { s.ichNachholen() }
        assertEquals("ohne gueltige Sitzung kein Versuch", 1, server.rpcs("ich").size)
        assertEquals("nicht: neu anmelden", Anmeldefehler.VERBINDUNG, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)

        server.ohneNetz = false
        zugang("""{"zugang":true,"mitglied":false,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        anmeldungGelingt("at-neu")
        client!!.auth.importSession(client!!.auth.refreshSession("rt-alt"))
        warteBis("Rechte nachgeholt") { s.ich.value?.person?.id == "m1" }
        assertEquals("Bearer at-neu", server.rpcs("ich").last().kopf["Authorization"])
        assertEquals(2, server.rpcs("ich").size)
        assertEquals(StartZiel.Tabs, s.ziel.value)
    }

    /** Zwei Seiten fragen zugleich ich(): Es gilt die juengere Frage, egal welche Antwort zuerst kommt. */
    @Test
    fun dieJuengereFrageNachDenRechtenGilt() = runBlocking<Unit> {
        zugang()
        val s = sitzung(gespeichert())
        s.wartetAuf(StartZiel.Tabs)
        for (reihenfolge in listOf(listOf(1, 0), listOf(0, 1))) {
            val tore = List(2) { CountDownLatch(1) }
            val angekommen = AtomicInteger()
            server.rpc("ich") {
                val nr = angekommen.getAndIncrement()
                check(tore[nr].await(20, TimeUnit.SECONDS))
                Antwort(200, """{"zugang":true,"mitglied":${nr == 1},"onboarding_offen":false,"person":null}""")
            }
            val fragen = List(2) { nr ->
                scope.async { s.ladeIch() }.also { warteBis("Frage $nr") { angekommen.get() == nr + 1 } }
            }
            for (nr in reihenfolge) {
                tore[nr].countDown()
                fragen[nr].await()
            }
            assertEquals("Antworten in der Reihenfolge $reihenfolge", true, s.ich.value?.mitglied)
        }
    }

    /** Status 200, aber nicht von der Datenbank (Anmeldeseite im WLAN): Niemand wird abgemeldet, Bekanntes bleibt. */
    @Test
    fun fremdeAntwortSagtNichtsUeberDieRechte() = runBlocking<Unit> {
        val seite = Antwort(200, "<html>Anmelden im WLAN</html>", typ = "text/html")
        server.rpc("ich", seite)
        val s = sitzung(gespeichert())
        warteBis("Weiche, ist ${s.ziel.value}") { s.ziel.value !in listOf(StartZiel.Laden, StartZiel.Anmelden) }
        assertEquals(StartZiel.Tabs, s.ziel.value)
        assertTrue(server.auths("logout").isEmpty())
        assertNull(s.ich.value)

        zugang("""{"zugang":true,"mitglied":true,"onboarding_offen":false,"person":null}""")
        s.ladeIch()
        server.rpc("ich", seite)
        assertTrue(runCatching { s.ladeIch() }.exceptionOrNull() is Meldung)
        assertEquals(true, s.ich.value?.mitglied)
    }

    /** Ohne Zugang kaeme man nach einem Start mit Netz nicht in die Tabs: Dort zeigt weiter die Datenbank, was nicht geht. */
    @Test
    fun ohneZugangGiltNichtAlsOhneMitgliedschaft() = runBlocking<Unit> {
        server.rpc("ich", Antwort(500, """{"message":"kaputt"}"""))
        val s = sitzung(gespeichert())
        s.wartetAuf(StartZiel.Tabs)
        for (grund in listOf("gesperrt", "keine_person")) {
            zugang("""{"zugang":false,"grund":"$grund","theke":false,"person":null,"mitglied":false}""")
            s.ladeIch()
            assertNull(grund, s.ich.value)
            zugang("""{"zugang":true,"grund":null,"theke":true,"person":null,"mitglied":false}""")
            s.ladeIch()
            assertEquals("die Theke ist kein Mitglied", false, s.ich.value?.mitglied)
        }
        assertEquals(StartZiel.Tabs, s.ziel.value)
    }

    // ---- Anmelden und die Weiche ----------------------------------------------

    @Test
    fun anmeldenFuehrtInDieTabs() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)

        assertNull(s.anmelden("  max@tcm.local ", " geheim 123 "))
        s.wartetAuf(StartZiel.Tabs)

        val anfrage = server.auths("token").single()
        assertEquals("password", anfrage.abfrage["grant_type"])
        // Die Adresse getrimmt, das Passwort unveraendert.
        assertEquals("\"max@tcm.local\"", anfrage.json["email"].toString())
        assertEquals("\" geheim 123 \"", anfrage.json["password"].toString())
        assertEquals("Bearer at-1", server.rpcAnfrage("ich").kopf["Authorization"])
    }

    @Test
    fun offenesOnboarding() = runBlocking<Unit> {
        zugang("""{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        anmeldungGelingt()
        val s = sitzung()
        assertNull(s.anmelden("max@tcm.local", "geheim123"))
        s.wartetAuf(StartZiel.Onboarding)

        // Fertig: in die Tabs - auch wenn ich() das Onboarding noch als offen meldet,
        // sonst pendelte die Weiche zwischen Onboarding und Tabs.
        s.onboardingVerlassen()
        s.wartetAuf(StartZiel.Tabs)
        assertEquals(2, server.rpcs("ich").size)
        // Ausserhalb des Onboardings tut der Aufruf nichts.
        s.onboardingVerlassen()
        assertEquals(StartZiel.Tabs, s.ziel.value)
        assertEquals(2, server.rpcs("ich").size)
    }

    /**
     * Ida schliesst ihr Onboarding ab und wird damit Mitglied.
     * Beim Verlassen laedt die Sitzung ich() neu, damit Plaetze und Getraenke die
     * Mitgliedschaft sehen, die es jetzt gibt (in iOS TCM-114).
     */
    @Test
    fun onboardingVerlassenLaedtIchNeu() = runBlocking<Unit> {
        zugang("""{"zugang":true,"grund":null,"onboarding_offen":true,"mitglied":false,"person":{"id":"k1","vorname":"Ida","nachname":"Muster"}}""")
        anmeldungGelingt()
        val s = sitzung()
        assertNull(s.anmelden("ida@tcm.local", "geheim123"))
        s.wartetAuf(StartZiel.Onboarding)
        assertFalse(s.ich.value!!.mitglied)

        zugang("""{"zugang":true,"grund":null,"onboarding_offen":false,"mitglied":true,"person":{"id":"k1","vorname":"Ida","nachname":"Muster"}}""")
        s.onboardingVerlassen()
        s.wartetAuf(StartZiel.Tabs)
        // Die Tabs erscheinen erst mit dem neuen Stand.
        assertTrue(s.ich.value!!.mitglied)
        assertEquals(false, s.ich.value!!.onboardingOffen)
    }

    /** Scheitert das Nachladen, geht es trotzdem in die Tabs, mit dem bisherigen Stand. */
    @Test
    fun onboardingVerlassenOhneAntwort() = runBlocking<Unit> {
        zugang("""{"zugang":true,"grund":null,"onboarding_offen":true,"mitglied":false,"person":{"id":"k1","vorname":"Ida","nachname":"Muster"}}""")
        anmeldungGelingt()
        val s = sitzung()
        assertNull(s.anmelden("ida@tcm.local", "geheim123"))
        s.wartetAuf(StartZiel.Onboarding)

        server.rpc("ich", Antwort(500, """{"message":"kaputt"}"""))
        s.onboardingVerlassen()
        s.wartetAuf(StartZiel.Tabs)
        assertEquals("k1", s.ich.value?.person?.id)
    }

    /** Ausgetreten, archiviert, gesperrt: Hinweis statt leerer Seiten - und abgemeldet, damit der naechste Start bei der Anmeldung beginnt. */
    @Test
    fun keinZugangMeldetAb() = runBlocking<Unit> {
        zugang("""{"zugang":false,"mitglied":false,"grund":"gesperrt","onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        anmeldungGelingt()
        server.auth("logout") { Antwort.LEER }
        val s = sitzung()
        assertNull(s.anmelden("max@tcm.local", "geheim123"))
        s.wartetAuf(StartZiel.KeinZugang(ZugangsGrund.GESPERRT))

        warteBis("nachAbmelden") { abgemeldet > 0 }
        assertEquals("global", server.auths("logout").single().abfrage["scope"])
        assertNull(client!!.auth.currentSessionOrNull())
        // Der Hinweis bleibt stehen, bis man selbst zur Anmeldung geht.
        assertEquals(StartZiel.KeinZugang(ZugangsGrund.GESPERRT), s.ziel.value)
        s.zurAnmeldung()
        assertEquals(StartZiel.Anmelden, s.ziel.value)
    }

    @Test
    fun unbekannterGrund() = runBlocking<Unit> {
        zugang("""{"zugang":false,"mitglied":false,"grund":"neu_erfunden","person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        anmeldungGelingt()
        server.auth("logout") { Antwort.LEER }
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.KeinZugang(ZugangsGrund.UNBEKANNT))
    }

    /** Faellt ich() aus, geht es in die Tabs: die Datenbank weist ein offenes Konto ohnehin selbst ab. */
    @Test
    fun ohneAntwortAufMeinZugangInDieTabs() = runBlocking<Unit> {
        server.rpc("ich", Antwort(500, """{"message":"kaputt"}"""))
        anmeldungGelingt()
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
    }

    @Test
    fun anmeldefehler() = runBlocking<Unit> {
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        suspend fun text(antwort: Antwort): String? {
            server.auth("token") { antwort }
            return s.anmelden("max@tcm.local", "falsch")?.text
        }

        assertEquals(Anmeldefehler.ANMELDEDATEN_FALSCH, text(Antwort.authFehler(400, "invalid_credentials", "Invalid login credentials")))
        assertEquals(Anmeldefehler.GESPERRT, text(Antwort.authFehler(400, "user_banned", "User is banned")))
        assertEquals(Anmeldefehler.NICHT_BESTAETIGT, text(Antwort.authFehler(400, "email_not_confirmed", "Email not confirmed")))
        assertEquals(Anmeldefehler.ZU_VIELE_VERSUCHE, text(Antwort.authFehler(429, "over_request_rate_limit", "Too many requests")))
        // Auch von dem, was vor Auth steht: Wer warten soll, wird nicht zum Wiederholen eingeladen.
        server.auth("token") { Antwort(429, "<html>Too many requests</html>", "text/html") }
        val gebremst = s.anmelden("max@tcm.local", "geheim123")
        assertEquals(Anmeldefehler.ZU_VIELE_VERSUCHE to false, gebremst?.text to gebremst?.ohneAntwort)
        assertEquals(Anmeldefehler.SERVER, text(Antwort(503, "Service Unavailable")))
        server.ohneNetz = true
        assertEquals(Anmeldefehler.VERBINDUNG, s.anmelden("max@tcm.local", "geheim123")?.text)
        // Nichts davon wechselt den Bildschirm.
        assertEquals(StartZiel.Anmelden, s.ziel.value)
    }

    // ---- Abmelden ---------------------------------------------------------------

    private class Marke : Markenquelle {
        var verworfen = 0
        override suspend fun marke() = "fcm-1"
        override suspend fun verwerfen() {
            verworfen++
        }
    }

    private fun zentrale(quelle: Markenquelle): PushZentrale {
        val ordner = Files.createTempDirectory("sitzung-push").toFile()
        val speicher = PreferenceDataStoreFactory.create(scope = scope) { File(ordner, "einstellungen.preferences_pb") }
        return PushZentrale(speicher, quelle, erlaubt = { true }, geraet = "Pixel")
    }

    /** Erst die Marke abmelden, solange die Sitzung noch gilt, dann alle Sitzungen des Kontos beenden. */
    @Test
    fun abmeldenMeldetErstDasGeraetAb() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.rpc("push_geraet_anmelden", Antwort.LEER)
        server.rpc("push_geraet_abmelden", Antwort.LEER)
        server.auth("logout") { Antwort.LEER }
        val marke = Marke()
        val push = zentrale(marke)
        val s = sitzung(push = push)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(push.anmelden(Pushdaten(client!!)).ok)

        s.abmelden()
        s.wartetAuf(StartZiel.Anmelden)

        val reihenfolge = server.anfragen.map { it.rpc ?: it.pfad }.filter { it == "push_geraet_abmelden" || it == "/auth/v1/logout" }
        assertEquals(listOf("push_geraet_abmelden", "/auth/v1/logout"), reihenfolge)
        assertEquals("Bearer at-1", server.rpcAnfrage("push_geraet_abmelden").kopf["Authorization"])
        assertEquals("global", server.auths("logout").single().abfrage["scope"])
        assertEquals(1, marke.verworfen)
        assertNull(client!!.auth.currentSessionOrNull())
        warteBis("nachAbmelden") { abgemeldet > 0 }
        assertEquals(1, abgemeldet)
    }

    /** Der Server braucht fuer das Abmelden, und jemand legt den Schalter noch einmal um: Das Geraet bliebe sonst nach dem Abmelden angemeldet. */
    @Test
    fun waehrendDesAbmeldensKeineNeueAnmeldungDesGeraets() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.rpc("push_geraet_anmelden", Antwort.LEER)
        server.rpc("push_geraet_abmelden", Antwort.LEER)
        server.auth("logout") {
            haengt()
            Antwort.LEER
        }
        val push = zentrale(Marke())
        val s = sitzung(push = push)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(push.anmelden(Pushdaten(client!!)).ok)

        scope.launch { s.abmelden() }
        warteBis("Abmelden unterwegs") { server.auths("logout").isNotEmpty() }
        val noch = scope.launch { push.anmelden(Pushdaten(client!!)) }
        abwarten()
        tor.countDown()
        // Auch danach nicht: Es traefe das naechste Konto.
        noch.join()
        assertEquals(1, server.rpcs("push_geraet_anmelden").size)
    }

    /** Kein Netz oder Server gestoert: abgemeldet ist man trotzdem. */
    @Test
    fun abmeldenOhneNetz() = runBlocking<Unit> {
        zugang()
        val s = sitzung(gespeichert())
        s.wartetAuf(StartZiel.Tabs)
        server.ohneNetz = true
        s.abmelden()
        s.wartetAuf(StartZiel.Anmelden)
        assertNull(client!!.auth.currentSessionOrNull())
    }

    /** Zwei Tipps, etwa im Onboarding: Der zweite hat nichts mehr zu tun und haelt die naechste Anmeldung nicht auf. */
    @Test
    fun zweimalAbmeldenOhneNetz() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.rpc("push_geraet_anmelden", Antwort.LEER)
        val zweiter = CompletableDeferred<Unit>()
        var versuche = 0
        val push = zentrale(object : Markenquelle {
            override suspend fun marke() = "fcm-1"
            override suspend fun verwerfen() {
                versuche++
                zweiter.await()
                throw IOException("SERVICE_NOT_AVAILABLE")
            }
        })
        val s = sitzung(push = push)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(push.anmelden(Pushdaten(client!!)).ok)
        server.ohneNetz = true
        val erster = scope.launch { s.abmelden() }
        warteBis("Marke wird verworfen") { versuche == 1 }
        val nochmal = scope.launch(start = CoroutineStart.UNDISPATCHED) { s.abmelden() }
        zweiter.complete(Unit)
        joinAll(erster, nochmal)
        assertEquals(1, versuche)
        assertNull(client!!.auth.currentSessionOrNull())
    }

    /** Endet die Sitzung von selbst, waehrend das Abmelden noch wartet, hat niemand die Marke verworfen: Das Geraet bekaeme sonst weiter Nachrichten. */
    @Test
    fun sitzungEndetVorDemAbmelden() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.rpc("push_geraet_anmelden", Antwort.LEER)
        server.auth("user") {
            haengt()
            Antwort(200, Antwort.nutzer())
        }
        val marke = Marke()
        val push = zentrale(marke)
        val s = sitzung(push = push)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(push.anmelden(Pushdaten(client!!)).ok)
        scope.launch { s.passwortSpeichern("neues-passwort", imKonto = true) }
        warteBis("Speichern unterwegs") { server.auths("user").isNotEmpty() }

        val abmelden = scope.launch(start = CoroutineStart.UNDISPATCHED) { s.abmelden() }
        // Das tut supabase-kt, wenn der Server das Erneuern endgueltig ablehnt.
        client!!.auth.clearSession()
        tor.countDown()
        abmelden.join()
        assertEquals(1, marke.verworfen)
    }

    /** Beim Zurueckkehren nennt supabase-kt kurz niemanden. Kommt die Sitzung wieder, bevor das Abmelden dran ist, gilt es ihr. */
    @Test
    fun abmeldenBeimZurueckkehren() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.auth("logout") { Antwort.LEER }
        server.auth("user") {
            haengt()
            Antwort(200, Antwort.nutzer())
        }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        scope.launch { s.passwortSpeichern("neues-passwort", imKonto = true) }
        warteBis("Speichern unterwegs") { server.auths("user").isNotEmpty() }
        val prozess = ProcessLifecycleOwner.get().lifecycle as LifecycleRegistry
        warteBis("Sitzung wird aufgefrischt") { client!!.auth.isAutoRefreshRunning }
        prozess.handleLifecycleEvent(Lifecycle.Event.ON_STOP)
        warteBis("App im Hintergrund") { client!!.auth.sessionStatus.value is SessionStatus.Initializing }

        scope.launch(start = CoroutineStart.UNDISPATCHED) { s.abmelden() }
        prozess.handleLifecycleEvent(Lifecycle.Event.ON_START)
        warteBis("Sitzung wieder da") { angemeldet == "max@tcm.local" }
        tor.countDown()
        s.wartetAuf(StartZiel.Anmelden)
        assertNull(angemeldet)
    }

    // ---- Passwort vergessen -----------------------------------------------------

    /** Kam die Bestaetigung im Hintergrund, steht sie noch aus, wenn der naechste Link kommt. Zu ihm gehoert sie nicht. */
    @Test
    fun neuerLinkNimmtDieMeldungDesAltenMit() = runBlocking<Unit> {
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.melden(Hinweis(ok = true, PasswortTexte.GESPEICHERT))
        assertTrue(s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery"))
        assertNull(s.meldung.value)
    }

    @Test
    fun passwortLinkAnfordern() = runBlocking<Unit> {
        server.auth("recover") { Antwort(200, "{}") }
        val s = sitzung()
        assertNull(s.passwortLinkAnfordern("  max@tcm.local "))
        val anfrage = server.auths("recover").single()
        assertEquals("\"max@tcm.local\"", anfrage.json["email"].toString())
        // Lokal ohne Web fuehrt der Link ueber das eigene Schema zurueck in die App.
        assertEquals("tcmlokal://passwort-setzen", anfrage.abfrage["redirect_to"])
    }

    /** Eine Stoerung wird gemeldet (sonst wartet jemand auf eine Mail, die nie kam) - "zu viele Versuche" nicht: das verriete, dass es die Adresse gibt. */
    @Test
    fun passwortLinkAnfordernFehler() = runBlocking<Unit> {
        val s = sitzung()
        server.auth("recover") { Antwort.authFehler(429, "over_email_send_rate_limit", "Email rate limit exceeded") }
        assertNull(s.passwortLinkAnfordern("max@tcm.local"))
        server.auth("recover") { Antwort(500, "Internal Server Error") }
        assertEquals(Anmeldefehler.SERVER, s.passwortLinkAnfordern("max@tcm.local")?.text)
        // Eine Absage in der Sache (unbekannte Adresse o. Ae.) bleibt stumm.
        server.auth("recover") { Antwort.authFehler(400, "validation_failed", "Unable to validate email address") }
        assertNull(s.passwortLinkAnfordern("max@tcm.local"))
        server.ohneNetz = true
        assertEquals(Anmeldefehler.VERBINDUNG, s.passwortLinkAnfordern("max@tcm.local")?.text)
    }

    /** Sagt der Server nein, ist nichts geschehen. Ohne Antwort (auch: nur das Gateway meldet sich) ist es offen. */
    @Test
    fun ohneAntwortIstKeineAbsage() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        suspend fun offen() = listOf(
            s.anmelden("max@tcm.local", "geheim123"),
            s.passwortLinkAnfordern("max@tcm.local"),
            s.passwortSpeichern("neues-passwort"),
        ).map { it?.ohneAntwort }
        fun antworten(antwort: Antwort) = listOf("token", "recover", "user").forEach { pfad -> server.auth(pfad) { antwort } }

        antworten(Antwort.authFehler(500, "unexpected_failure", "Unexpected failure"))
        assertEquals(listOf(false, false, false), offen())
        // Eine Absage in der Sache; beim Link bleibt sie stumm.
        antworten(Antwort.authFehler(403, "validation_failed", "Not allowed"))
        assertEquals(listOf(false, null, false), offen())
        for (gateway in listOf(408, 503, 522, 544)) {
            antworten(Antwort(gateway, """{"message":"Gateway"}"""))
            assertEquals("$gateway", listOf(true, true, true), offen())
        }
        // Eine Seite von dem, was vor Auth steht, ist keine Absage, gleich mit welchem Status.
        for (status in listOf(401, 403, 404, 500)) {
            for (seite in listOf("<html>Zugriff verweigert</html>", "Forbidden", "")) {
                antworten(Antwort(status, seite, "text/html"))
                assertEquals("$status mit '$seite'", listOf(true, true, true), offen())
            }
            assertEquals(if (status < 500) Anmeldefehler.VERBINDUNG else Anmeldefehler.SERVER, s.anmelden("max@tcm.local", "geheim123")?.text)
        }
        // Und kein Erfolg: Beim Link hiesse es sonst "Schau in dein Postfach", obwohl nichts verschickt wurde.
        for (typ in listOf("text/html", "text/plain", null)) {
            antworten(Antwort(200, "<html>Willkommen im WLAN</html>", typ))
            assertEquals("$typ", listOf(true, true, true), offen())
        }
        server.ohneNetz = true
        assertEquals(listOf(true, true, true), offen())
    }

    // ---- Der Link aus der E-Mail --------------------------------------------------

    @Test
    fun fremderLinkGehoertNichtHierher() = runBlocking<Unit> {
        val s = sitzung()
        assertFalse(s.linkOeffnen("tcmlokal://plaetze"))
        assertFalse(s.linkOeffnen("https://example.org/passwort-setzen?token_hash=x&type=recovery"))
        assertNull(s.passwort.value)
    }

    @Test
    fun linkEinloesenUndPasswortSpeichern() = runBlocking<Unit> {
        zugang()
        server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        server.auth("user") { Antwort(200, Antwort.nutzer("erika@tcm.local")) }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)

        assertTrue(s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery"))
        assertEquals("erika@tcm.local", s.wartetAufPasswort<PasswortZustand.Bereit>().konto)
        val einloesen = server.auths("verify").single()
        assertEquals("\"abc123\"", einloesen.json["token_hash"].toString())
        assertEquals("\"recovery\"", einloesen.json["type"].toString())

        assertNull(s.passwortSpeichern("neues-passwort"))
        val speichern = server.auths("user").last { it.methode == "PUT" }
        assertEquals("""{"password":"neues-passwort"}""", speichern.parameter)
        assertEquals("Bearer at-link", speichern.kopf["Authorization"])

        // Fertig: zurueck in die Weiche, die laengst in den Tabs steht.
        s.passwortSchliessen()
        assertNull(s.passwort.value)
        s.wartetAuf(StartZiel.Tabs)
    }

    @Test
    fun einladungWirdAlsEinladungEingeloest() = runBlocking<Unit> {
        zugang()
        server.auth("verify") { Antwort.sitzung("at-link", "neu@tcm.local") }
        val s = sitzung()
        assertTrue(s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc&type=invite"))
        s.wartetAufPasswort<PasswortZustand.Bereit>()
        assertEquals("\"invite\"", server.auths("verify").single().json["type"].toString())
    }

    @Test
    fun linkAbgelaufenOderOhneNetz() = runBlocking<Unit> {
        val s = sitzung()
        server.auth("verify") { Antwort.authFehler(403, "otp_expired", "Email link is invalid or has expired") }
        s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=alt&type=recovery")
        assertEquals(PasswortZustand.Fehler(PasswortTexte.ABGELAUFEN), s.wartetAufPasswort<PasswortZustand.Fehler>())

        // Ohne Netz soll niemand lesen, der Link sei abgelaufen - er gilt ja noch.
        s.passwortSchliessen()
        server.ohneNetz = true
        s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=alt&type=recovery")
        assertEquals(PasswortZustand.Fehler(PasswortTexte.KEIN_NETZ), s.wartetAufPasswort<PasswortZustand.Fehler>())

        // Ein Link, den Supabase schon als fehlerhaft zurueckgibt, fragt den Server gar nicht.
        s.passwortSchliessen()
        val vorher = server.anfragen.size
        s.linkOeffnen("tcmlokal://passwort-setzen?error=access_denied&error_code=otp_expired")
        assertEquals(PasswortZustand.Fehler(PasswortTexte.ABGELAUFEN), s.passwort.value)
        s.passwortSchliessen()
        s.linkOeffnen("tcmlokal://passwort-setzen")
        assertEquals(PasswortZustand.Fehler(PasswortTexte.OHNE_TOKEN), s.passwort.value)
        assertEquals(vorher, server.anfragen.size)
    }

    /** Ist ein anderes Konto angemeldet, fragt die App erst - und meldet es vor dem Einloesen ab. */
    @Test
    fun linkMitAngemeldetemKontoFragtNach() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        server.auth("logout") { Antwort.LEER }
        server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local", id = "99999999-2222-4333-8444-555555555555") }
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)

        assertTrue(s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc&type=recovery"))
        assertEquals(PasswortZustand.Rueckfrage("max@tcm.local"), s.passwort.value)
        assertTrue(server.auths("verify").isEmpty())

        // "Abbrechen": nichts passiert, man bleibt angemeldet.
        s.passwortSchliessen()
        assertNull(s.passwort.value)
        s.linkBestaetigen()
        assertNull(s.passwort.value)
        assertTrue(server.auths("logout").isEmpty())

        // "Fortfahren": abmelden, dann einloesen.
        s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc&type=recovery")
        s.linkBestaetigen()
        assertEquals("erika@tcm.local", s.wartetAufPasswort<PasswortZustand.Bereit>().konto)
        val reihenfolge = server.anfragen.map { it.pfad }.filter { it.endsWith("/logout") || it.endsWith("/verify") }
        assertEquals(listOf("/auth/v1/logout", "/auth/v1/verify"), reihenfolge)
        // Nur dieses Geraet: Gehoert der Link demselben Konto, traefe ein spaetes "global" auch die neue Sitzung.
        assertEquals("local", server.auths("logout").single().abfrage["scope"])
    }

    /** Ohne Link, aber angemeldet: das eigene Passwort aendern. */
    @Test
    fun linkOhneTokenMitSitzung() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(s.linkOeffnen("tcmlokal://passwort-setzen"))
        assertEquals(PasswortZustand.Bereit("max@tcm.local", Antwort.NUTZER_ID), s.passwort.value)
    }

    @Test
    fun passwortSpeichernFehler() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        server.auth("user") { Antwort.authFehler(422, "same_password", "New password should be different from the old password.") }
        assertEquals("Das neue Passwort muss sich vom bisherigen unterscheiden.", s.passwortSpeichern("geheim123")?.text)
        server.auth("user") { Antwort.authFehler(422, "weak_password", "Password should be at least 8 characters.") }
        assertEquals("Das Passwort ist zu schwach. Bitte wähle ein längeres.", s.passwortSpeichern("kurz")?.text)
        server.auth("user") { Antwort(500, "Internal Server Error") }
        assertEquals(Anmeldefehler.SERVER, s.passwortSpeichern("neues-passwort")?.text)
        server.ohneNetz = true
        assertEquals(Anmeldefehler.VERBINDUNG, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)
        server.ohneNetz = false
        // Die Sitzung gibt es beim Server nicht mehr (woanders abgemeldet). supabase-kt
        // verwirft sie danach auch auf dem Geraet; der zweite Versuch fragt gar nicht mehr.
        server.auth("user") { Antwort.authFehler(403, "session_not_found", "Session from session_id claim in JWT does not exist") }
        assertEquals("Der Link ist abgelaufen. Bitte fordere einen neuen an.", s.passwortSpeichern("neues-passwort")?.text)
        assertEquals(Anmeldefehler.NEU_ANMELDEN, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)
    }

    /** Das Token gehoert zu keiner Sitzung. Eigener Test: supabase-kt verwirft die alte Sitzung nebenher und traefe sonst auch eine neue. */
    @Test
    fun passwortSpeichernMitFremdemToken() = runBlocking<Unit> {
        zugang()
        anmeldungGelingt()
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        server.auth("user") { Antwort.authFehler(403, "bad_jwt", "invalid claim: missing sub claim") }
        assertEquals(Anmeldefehler.NEU_ANMELDEN, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)
    }

    /** Der Zugang ist abgelaufen, ohne dass supabase-kt ihn schon erneuert hat (Uhr verstellt, Handy schlief). */
    @Test
    fun passwortSpeichernMitAbgelaufenerSitzung() = runBlocking<Unit> {
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        zugang()
        client!!.auth.importSession(gespeichert(abgelaufen = true), autoRefresh = false)
        for (code in listOf("refresh_token_not_found", "refresh_token_already_used", "session_expired")) {
            server.auth("token") { Antwort.authFehler(400, code, "Invalid Refresh Token") }
            assertEquals(code, Anmeldefehler.NEU_ANMELDEN, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)
            assertEquals(code, "Der Link ist abgelaufen. Bitte fordere einen neuen an.", s.passwortSpeichern("neues-passwort")?.text)
        }
        // Ohne Antwort ist sie nicht verloren, und das Passwort ging nicht hinaus: "gilt vielleicht schon" waere falsch.
        suspend fun meldung() = s.passwortSpeichern("neues-passwort", imKonto = true).let { it?.text to it?.ohneAntwort }
        server.auth("token") { Antwort.authFehler(504, "request_timeout", "Processing this request timed out") }
        assertEquals(Anmeldefehler.SERVER to false, meldung())
        server.ohneNetz = true
        assertEquals(Anmeldefehler.VERBINDUNG to false, meldung())
        assertTrue(server.auths("user").isEmpty())

        server.ohneNetz = false
        anmeldungGelingt("at-neu")
        server.auth("user") { Antwort(200, Antwort.nutzer()) }
        assertNull(s.passwortSpeichern("neues-passwort", imKonto = true))
        assertEquals("Bearer at-neu", server.auths("user").single().kopf["Authorization"])
    }

    /**
     * Ohne Sitzung auf dem Geraet sagt "Passwort speichern", dass der Link
     * abgelaufen ist bzw. dass man sich neu anmelden muss. Frueher kam hier der
     * allgemeine Satz: supabase-kt fragt ohne Sitzung mit dem oeffentlichen
     * Schluessel, und Auth antwortet 403 bad_jwt.
     */
    @Test
    fun passwortSpeichernOhneSitzung() = runBlocking<Unit> {
        server.auth("user") { Antwort.authFehler(403, "bad_jwt", "invalid claim: missing sub claim") }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        assertEquals("Der Link ist abgelaufen. Bitte fordere einen neuen an.", s.passwortSpeichern("neues-passwort")?.text)
        assertEquals(Anmeldefehler.NEU_ANMELDEN, s.passwortSpeichern("neues-passwort", imKonto = true)?.text)
    }

    // ---- Zwei Links, und was sonst noch die Sitzung schreibt --------------------------

    private val alt = "tcmlokal://passwort-setzen?token_hash=alt&type=recovery"
    private val neu = "tcmlokal://passwort-setzen?token_hash=neu&type=recovery"

    /** Bis dahin haengt die Antwort, um die es im Test geht. */
    private val tor = CountDownLatch(1)

    private fun haengt() = check(tor.await(20, TimeUnit.SECONDS))

    /** Jeder Link gehoert einem eigenen Konto: <token_hash>@tcm.local. Speichern trifft das Konto des Tokens, wie bei Auth. */
    private fun kontoJeLink(vorAntwort: (String) -> Unit = {}) {
        zugang()
        fun nummer(name: String) = "${if (name == "alt") "aaaaaaaa" else "bbbbbbbb"}-2222-4333-8444-555555555555"
        server.auth("logout") { Antwort.LEER }
        server.auth("verify") {
            val name = it.json["token_hash"]!!.jsonPrimitive.content
            vorAntwort(name)
            Antwort.sitzung("at-$name", "$name@tcm.local", nummer(name))
        }
        server.auth("user") {
            val name = it.kopf["Authorization"]!!.substringAfter("Bearer at-")
            vorAntwort("user-$name")
            Antwort(200, Antwort.nutzer("$name@tcm.local", nummer(name)))
        }
    }

    private val eingeloest get() = server.auths("verify").map { it.json["token_hash"]!!.jsonPrimitive.content }
    private val angemeldet get() = client!!.auth.currentUserOrNull()?.email

    private fun abwarten() {
        val ende = System.currentTimeMillis() + 700
        warteBis("abgewartet") { System.currentTimeMillis() > ende }
    }

    /** Was die Antwort noch ausloeste, haette danach Zeit genug. */
    private fun antwortKommt() {
        tor.countDown()
        abwarten()
    }

    private fun Sitzung.fragtNachWegen(email: String?) {
        warteBis("Link geprueft") { passwort.value != PasswortZustand.Laden }
        assertEquals(PasswortZustand.Rueckfrage(email), passwort.value)
        assertEquals(emptyList<String>(), eingeloest)
    }

    /** Der Schirm nennt das neue Konto, angemeldet ist es auch, und das Passwort geht dorthin. */
    private suspend fun Sitzung.giltFuerDenNeuen() {
        warteBis("neuer Link eingeloest") { passwort.value is PasswortZustand.Bereit }
        antwortKommt()
        assertEquals("neu@tcm.local", (passwort.value as? PasswortZustand.Bereit)?.konto)
        assertEquals("neu@tcm.local", angemeldet)
        assertNull(passwortSpeichern("neues-passwort"))
        assertEquals("Bearer at-neu", server.auths("user").last { it.methode == "PUT" }.kopf["Authorization"])
    }

    /** Der alte Link ist schon unterwegs und antwortet nach dem neuen: Seine Sitzung darf nicht gewinnen. */
    @Test
    fun alteAntwortUeberschreibtDenNeuenLinkNicht() = runBlocking<Unit> {
        kontoJeLink { if (it == "alt") haengt() }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen(alt)
        warteBis("alter Link unterwegs") { eingeloest == listOf("alt") }
        s.linkOeffnen(neu)
        s.giltFuerDenNeuen()
    }

    /** "Zurueck", waehrend der Link eingeloest wird: Er meldet danach niemanden mehr an. */
    @Test
    fun verworfenerLinkMeldetNiemandenAn() = runBlocking<Unit> {
        kontoJeLink { if (it == "alt") haengt() }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen(alt)
        warteBis("Link unterwegs") { eingeloest == listOf("alt") }
        s.passwortSchliessen()
        warteBis("zurueck in der Weiche") { s.passwort.value == null }
        antwortKommt()
        assertNull(angemeldet)
        assertEquals(StartZiel.Anmelden, s.ziel.value)
    }

    /** Verworfen, als die Sitzung schon in der Ablage steht, aber noch nicht gilt: Sonst meldete der naechste Start sie an. */
    @Test
    fun verworfenerLinkBleibtNichtInDerAblage() = runBlocking<Unit> {
        kontoJeLink()
        val speicher = MemorySessionManager()
        val s = sitzung(object : SessionManager by speicher {
            override suspend fun saveSession(session: UserSession) {
                speicher.saveSession(session)
                awaitCancellation()
            }
        })
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen(alt)
        warteBis("in der Ablage") { runBlocking { speicher.loadSessionOrNull() } != null }
        s.passwortSchliessen()
        warteBis("zurueck in der Weiche") { s.passwort.value == null }
        assertNull(speicher.loadSessionOrNull())
    }

    /** "Zurueck", waehrend die App noch nachsieht, wer angemeldet ist: Das meldet niemanden ab. */
    @Test
    fun zurueckBeimNachsehenMeldetNiemandenAb() = runBlocking<Unit> {
        val speicher = MemorySessionManager(gespeichert())
        val gefragt = CountDownLatch(1)
        val s = sitzung(object : SessionManager by speicher {
            override suspend fun loadSession(): UserSession = awaitCancellation()
            override suspend fun loadSessionOrNull(): UserSession? {
                gefragt.countDown()
                awaitCancellation()
            }
        })
        s.linkOeffnen(alt)
        assertTrue(gefragt.await(5, TimeUnit.SECONDS))
        s.passwortSchliessen()
        warteBis("zurueck in der Weiche") { s.passwort.value == null }
        assertEquals("at-alt", speicher.loadSessionOrNull()?.accessToken)
    }

    /** Dasselbe beim Anmelden, etwa wenn die Frist ablaeuft: Die App meldet einen Fehler, also ist auch niemand angemeldet. */
    @Test
    fun abgebrocheneAnmeldungBleibtNichtInDerAblage() = runBlocking<Unit> {
        anmeldungGelingt()
        val speicher = MemorySessionManager()
        val s = sitzung(object : SessionManager by speicher {
            override suspend fun saveSession(session: UserSession) {
                speicher.saveSession(session)
                awaitCancellation()
            }
        })
        s.wartetAuf(StartZiel.Anmelden)
        val anmelden = scope.launch { s.anmelden("max@tcm.local", "geheim123") }
        warteBis("in der Ablage") { runBlocking { speicher.loadSessionOrNull() } != null }
        anmelden.cancelAndJoin()
        assertNull(speicher.loadSessionOrNull())
    }

    /** Gilt aus welchem Grund auch immer eine andere Sitzung als die genannte, bekommt sie das Passwort nicht. */
    @Test
    fun passwortNurFuerDasGenannteKonto() = runBlocking<Unit> {
        kontoJeLink()
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen(neu)
        s.wartetAufPasswort<PasswortZustand.Bereit>()
        client!!.auth.importSession(gespeichert().copy(user = client!!.auth.currentUserOrNull()!!.copy(id = Antwort.NUTZER_ID)))
        assertEquals("Der Link ist abgelaufen. Bitte fordere einen neuen an.", s.passwortSpeichern("neues-passwort")?.text)
        assertTrue(server.auths("user").none { it.methode == "PUT" })
    }

    /** Das alte Linkformat bringt eine Sitzung mit, die erst erneuert wird. Vorher weiss niemand, fuer wen das Passwort gilt. */
    @Test
    fun linkImAltenFormatNenntDasKonto() = runBlocking<Unit> {
        kontoJeLink()
        server.auth("token") {
            haengt()
            Antwort.sitzung("at-neu", "neu@tcm.local", "bbbbbbbb-2222-4333-8444-555555555555")
        }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen("tcmlokal://passwort-setzen#access_token=at-neu&refresh_token=rt-neu&type=recovery")
        warteBis("Erneuern unterwegs") { server.auths("token").isNotEmpty() }
        assertEquals(PasswortZustand.Laden, s.passwort.value)
        tor.countDown()
        s.giltFuerDenNeuen()
    }

    /** Lief die Seite des alten Kontos nach dem Speichern weiter? Das Onboarding ginge dann zum naechsten Schritt. */
    private var alteSeiteLiefWeiter = false

    /** Das Passwort ist unterwegs, da kommt der naechste Link; mit der alten Seite geht auch, wer auf die Antwort wartet. */
    private suspend fun speichertUndOeffnetDenNeuen(): Sitzung {
        kontoJeLink { if (it == "user-alt") haengt() }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.linkOeffnen(alt)
        s.wartetAufPasswort<PasswortZustand.Bereit>()
        val seite = scope.launch {
            s.passwortSpeichern("neues-passwort")
            alteSeiteLiefWeiter = true
        }
        warteBis("Speichern unterwegs") { server.auths("user").any { it.methode == "PUT" } }
        s.linkOeffnen(neu)
        assertEquals(PasswortZustand.Rueckfrage("alt@tcm.local"), s.passwort.value)
        seite.cancel()
        return s
    }

    @Test
    fun neuerLinkWaehrendDesSpeicherns() = runBlocking<Unit> {
        val s = speichertUndOeffnetDenNeuen()
        s.linkBestaetigen()
        abwarten()
        assertTrue("erst das Speichern, dann das Abmelden", server.auths("logout").isEmpty())
        tor.countDown()
        s.giltFuerDenNeuen()
        assertFalse(alteSeiteLiefWeiter)
    }

    /** Wie oben, aber "Abbrechen": Das Passwort steht, also bleibt man angemeldet. */
    @Test
    fun neuenLinkWaehrendDesSpeichernsAbbrechen() = runBlocking<Unit> {
        val s = speichertUndOeffnetDenNeuen()
        s.passwortSchliessen()
        assertEquals("wartet auf das Speichern", PasswortZustand.Laden, s.passwort.value)
        antwortKommt()
        assertNull(s.passwort.value)
        assertEquals("alt@tcm.local", angemeldet)
        assertEquals(StartZiel.Tabs, s.ziel.value)
        assertEquals(listOf("alt"), eingeloest)
    }

    /** "Fortfahren" ist getippt, waehrend des Abmeldens kommt ein zweiter Link: Nur der zweite wird eingeloest. */
    @Test
    fun zweiterLinkWaehrendDesAbmeldens() = runBlocking<Unit> {
        anmeldungGelingt()
        kontoJeLink()
        server.auth("logout") {
            haengt()
            Antwort.LEER
        }
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        s.linkOeffnen(alt)
        s.linkBestaetigen()
        warteBis("Abmelden unterwegs") { server.auths("logout").isNotEmpty() }
        s.linkOeffnen(neu)
        s.linkBestaetigen()
        antwortKommt()
        s.giltFuerDenNeuen()
        assertEquals(listOf("neu"), eingeloest)
    }

    /** Das Abmelden haengt am Server: Ein neuer Link wartet darauf nicht endlos. */
    @Test
    fun haengendeAbmeldungHaeltDenNeuenLinkNichtAuf() = runBlocking<Unit> {
        anmeldungGelingt()
        kontoJeLink()
        server.auth("logout") {
            haengt()
            Antwort.LEER
        }
        val s = sitzung()
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        s.linkOeffnen(neu)
        s.linkBestaetigen()
        warteBis("eingeloest, obwohl das Abmelden haengt", fristMs = 8_000) { s.passwort.value is PasswortZustand.Bereit }
        s.giltFuerDenNeuen()
    }

    /**
     * ich() des alten Kontos laesst auf sich warten und meldet dann "Kein Zugang", waehrend ein Link schon das naechste
     * anmeldet. Weder Hinweis noch Abmelden gelten dem neuen.
     */
    @Test
    fun spaeteRechteDesAltenKontosGeltenNichtDemNeuen() = runBlocking<Unit> {
        anmeldungGelingt()
        kontoJeLink { if (it == "neu") haengt() }
        val rechte = CountDownLatch(1)
        server.rpc("ich") {
            if (it.kopf["Authorization"] == "Bearer at-1") {
                check(rechte.await(20, TimeUnit.SECONDS))
                Antwort(200, """{"zugang":false,"mitglied":false,"grund":"gesperrt","person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
            } else {
                Antwort(200, """{"zugang":true,"mitglied":false,"onboarding_offen":false,"person":{"id":"m2","vorname":"Neu","nachname":"Muster"}}""")
            }
        }
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.anmelden("max@tcm.local", "geheim123")
        warteBis("Rechte angefragt") { server.rpcs("ich").isNotEmpty() }
        s.linkOeffnen(neu)
        s.linkBestaetigen()
        warteBis("neuer Link unterwegs") { eingeloest == listOf("neu") }
        rechte.countDown()
        antwortKommt()
        s.giltFuerDenNeuen()
        assertEquals("m2", s.ich.value?.person?.id)
        assertEquals(StartZiel.Tabs, s.ziel.value)
    }

    /** Dasselbe, wenn ich() erst nachgeholt wird: Die spaete Antwort landet nicht beim naechsten Konto. */
    @Test
    fun spaetNachgeholteRechteGeltenNichtDemNeuen() = runBlocking<Unit> {
        anmeldungGelingt()
        kontoJeLink()
        val rechte = CountDownLatch(1)
        server.rpc("ich", Antwort(500, """{"message":"kaputt"}"""))
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        server.rpc("ich") {
            val alt = it.kopf["Authorization"] == "Bearer at-1"
            if (alt) check(rechte.await(20, TimeUnit.SECONDS))
            Antwort(200, """{"zugang":true,"mitglied":false,"onboarding_offen":false,"person":{"id":"${if (alt) "m1" else "m2"}","vorname":"V","nachname":"N"}}""")
        }
        scope.launch { s.ichNachholen() }
        warteBis("Rechte werden nachgeholt") { server.rpcs("ich").size == 2 }
        s.linkOeffnen(neu)
        s.linkBestaetigen()
        warteBis("Rechte des neuen Kontos") { s.ich.value?.person?.id == "m2" }
        rechte.countDown()
        s.giltFuerDenNeuen()
        assertEquals("m2", s.ich.value?.person?.id)
    }

    /** Das alte Konto geht und das naechste kommt, bevor die Weiche etwas davon bemerkt: Auch dann gelten die neuen Rechte. */
    @Test
    fun kontowechselVonDerWeicheUnbemerkt() = Executors.newSingleThreadExecutor().asCoroutineDispatcher().use { faden ->
        runBlocking<Unit> {
            anmeldungGelingt()
            server.rpc("ich") {
                val person = if (it.kopf["Authorization"] == "Bearer at-1") "m1" else "m2"
                Antwort(200, """{"zugang":true,"mitglied":false,"onboarding_offen":false,"person":{"id":"$person","vorname":"V","nachname":"N"}}""")
            }
            val c = server.client().also { client = it }
            val s = Sitzung(Serverattrappe.UMGEBUNG, c, scope + faden, nachAbmelden = { abgemeldet++ }).also { it.starten() }
            s.wartetAuf(StartZiel.Anmelden)
            s.anmelden("max@tcm.local", "geheim123")
            warteBis("Rechte des alten Kontos") { s.ich.value?.person?.id == "m1" }
            val vorher = abgemeldet
            faden.executor.execute { haengt() }
            c.auth.clearSession()
            server.auth("token") { Antwort.sitzung("at-neu", "neu@tcm.local", "bbbbbbbb-2222-4333-8444-555555555555") }
            s.anmelden("neu@tcm.local", "geheim123")
            tor.countDown()
            warteBis("Rechte des neuen Kontos") { s.ich.value?.person?.id == "m2" }
            assertEquals("die Widgets vergessen das alte Konto", vorher + 1, abgemeldet)
        }
    }

    /** Aus der Mail-App zurueck: supabase-kt laedt die Sitzung gerade erst wieder und nennt noch niemanden. */
    @Test
    fun linkBeimZurueckkehrenFragtNach() = runBlocking<Unit> {
        anmeldungGelingt()
        kontoJeLink()
        val s = sitzung()
        s.wartetAuf(StartZiel.Anmelden)
        s.anmelden("max@tcm.local", "geheim123")
        s.wartetAuf(StartZiel.Tabs)
        warteBis("Sitzung wird aufgefrischt") { client!!.auth.isAutoRefreshRunning }
        (ProcessLifecycleOwner.get().lifecycle as LifecycleRegistry).handleLifecycleEvent(Lifecycle.Event.ON_STOP)
        warteBis("App im Hintergrund") { client!!.auth.sessionStatus.value is SessionStatus.Initializing }
        s.linkOeffnen(neu)
        s.fragtNachWegen("max@tcm.local")
        s.linkBestaetigen()
        s.giltFuerDenNeuen()
    }

    /** Ohne Netz mit abgelaufener Anmeldung gestartet: angemeldet ist man trotzdem. */
    @Test
    fun linkBeiAbgelaufenerSitzungFragtNach() = runBlocking<Unit> {
        kontoJeLink()
        server.ohneNetz = true
        val s = sitzung(gespeichert(abgelaufen = true))
        s.wartetAuf(StartZiel.Tabs)
        server.ohneNetz = false
        s.linkOeffnen(neu)
        s.fragtNachWegen(null)
        s.linkBestaetigen()
        s.giltFuerDenNeuen()
    }
}
