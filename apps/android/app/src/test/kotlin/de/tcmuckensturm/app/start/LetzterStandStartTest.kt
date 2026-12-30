package de.tcmuckensturm.app.start

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.home.HomeModell
import de.tcmuckensturm.app.daten.AesGcm
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.LetzterStand
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.Serverattrappe
import de.tcmuckensturm.app.daten.StandAblage
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.daten.Verschluesselung
import de.tcmuckensturm.app.daten.Verwaltungsdaten
import de.tcmuckensturm.app.daten.client
import de.tcmuckensturm.app.daten.warteBis
import de.tcmuckensturm.app.widgets.SupabaseWidgetQuelle
import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.ZugangsGrund
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.MemorySessionManager
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.user.UserInfo
import io.github.jan.supabase.auth.user.UserSession
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import javax.crypto.KeyGenerator
import kotlin.time.Clock
import kotlin.time.Duration.Companion.hours
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Der Start mit dem letzten Stand: wann er dasteht, wem er gehoert, wann er verschwindet und was erst die frische
 * Antwort zeigt. Wie im Betrieb laeuft die Sitzung auf dem Hauptfaden.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h500dp-xxhdpi")
class LetzterStandStartTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    @get:Rule val ordner = TemporaryFolder()

    private val server = Serverattrappe()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var client: SupabaseClient? = null
    private var vergessen = 0

    /** Bis dahin haengt, worum es im Test geht. */
    private val tor = CountDownLatch(1)

    private val schluessel = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private val datei by lazy { File(ordner.root, StandAblage.DATEINAME) }
    private val ablage by lazy { StandAblage(datei, AesGcm { schluessel }) }

    private val morgen = Instant.now().plus(1, ChronoUnit.DAYS).truncatedTo(ChronoUnit.HOURS)
    private val danach = morgen.plus(1, ChronoUnit.HOURS)
    private val max = Ich(zugang = true, mitglied = true, person = IchKurz("m1", "Max", "Muster"))

    @Before
    fun derServer() {
        server.sonst = { Antwort(200, "[]") }
        ich()
        server.rpc("meine_buchungen", """[{"belegung_id":"b1","beginn":"$morgen","ende":"$danach","platz_name":"Platz 5"}]""")
        server.rpc("plaetze_aktiv", """[{"id":"c1","name":"Platz 1"}]""")
        server.rpc("belegungsarten_aktiv", """[{"schluessel":"einzel","name":"Einzel","dauer_minuten":60}]""")
        server.rpc("buchungsregeln", """[{"oeffnung":"08:00:00","schluss":"21:00:00","raster_minuten":30,"vorlauf_tage":7}]""")
        server.auth("token") { Antwort.sitzung("at-neu") }
        server.auth("logout") { Antwort.LEER }
    }

    @After
    fun aufraeumen() = runBlocking<Unit> {
        tor.countDown()
        scope.cancel()
        client?.close()
    }

    private fun haengt() = check(tor.await(20, TimeUnit.SECONDS))

    private fun ich(felder: String = "", vorher: () -> Unit = {}) = server.rpc("ich") {
        vorher()
        val alle = linkedMapOf("zugang" to "true", "mitglied" to "true", "onboarding_offen" to "false", "person" to """{"id":"m1","vorname":"Max","nachname":"Muster"}""")
        felder.split(";").filter { it.isNotEmpty() }.forEach { alle[it.substringBefore("=")] = it.substringAfter("=") }
        Antwort(200, alle.entries.joinToString(",", "{", "}") { "\"${it.key}\":${it.value}" })
    }

    private fun stand(nutzer: String = Antwort.NUTZER_ID, geladen: Instant = Instant.now()) = LetzterStand.aus(
        nutzer, max,
        termine = listOf(MeineBuchung("b1", "$morgen", "$danach", platzName = "Platz 3")),
        offen = listOf(OffenesSpiel("o1", "$morgen", "$danach", platzName = "Platz 2", bucherName = "Erika Muster")),
        events = List(6) { MitgliedEvent("e$it", titel = "Fest $it", beginn = "$morgen", ende = "$danach") },
        geladen = geladen,
    )!!

    private fun gespeichert(abgelaufen: Boolean = false, id: String = Antwort.NUTZER_ID) = UserSession(
        accessToken = "at-alt", refreshToken = "rt-alt", expiresIn = 3600, tokenType = "bearer",
        user = UserInfo(aud = "authenticated", id = id),
        expiresAt = Clock.System.now() + (if (abgelaufen) (-1).hours else 1.hours),
    )

    /** Das Lesen haengt, bis das Tor aufgeht. */
    private fun langsam(vorher: () -> Unit = {}) = StandAblage(datei, object : Verschluesselung by AesGcm({ schluessel }) {
        override fun entschluesseln(geheimtext: ByteArray): ByteArray {
            vorher()
            haengt()
            return AesGcm { schluessel }.entschluesseln(geheimtext)
        }
    })

    private fun gemerkt(stand: LetzterStand = stand()) = runBlocking { ablage.schreiben(stand) { true } }

    private fun start(sitzung: UserSession? = gespeichert(), ablage: StandAblage = this.ablage): Sitzung {
        val c = server.client(MemorySessionManager(sitzung)).also { client = it }
        return Sitzung(Serverattrappe.UMGEBUNG, c, scope, nachAbmelden = { vergessen++ }, ablage = ablage)
            .also { s -> compose.runOnUiThread { s.starten() } }
    }

    private fun Sitzung.zeigen() = also { s -> compose.runOnUiThread { compose.activity.setContent { StartAnsicht(s) } } }

    private fun Sitzung.wartetAuf(ziel: StartZiel) = warteBis("Ziel $ziel, ist ${this.ziel.value}") { this.ziel.value == ziel }

    private fun geloescht() {
        warteBis("Stand geloescht") { !datei.exists() }
        abwarten()
        assertFalse("wieder angelegt", datei.exists())
    }

    private fun abwarten(ms: Long = 300) {
        val ende = System.currentTimeMillis() + ms
        compose.bis("abgewartet") { System.currentTimeMillis() > ende }
    }

    private fun termin(platz: String) = hasContentDescription("Dein Termin", substring = true) and hasContentDescription(platz, substring = true)
    private fun da(was: SemanticsMatcher) = compose.onAllNodes(was).fetchSemanticsNodes().isNotEmpty()
    private fun bisDa(worauf: String, was: SemanticsMatcher) = compose.bis(worauf) { da(was) }
    private val jetztFrei = hasText("Gerade ist kein Platz frei.") or hasContentDescription("frei bis", substring = true)
    private val standHinweis = hasText("Du siehst den Stand von", substring = true)

    // ---- Sofort da, das Neue kommt still nach ----------------------------------------

    /** Token abgelaufen und das Erneuern haengt: Home steht trotzdem da. Danach fragt der Start ich() genau einmal. */
    @Test
    fun homeStehtDaBevorJemandAntwortet() {
        server.auth("token") {
            haengt()
            Antwort.sitzung("at-neu")
        }
        gemerkt()
        start(gespeichert(abgelaufen = true)).zeigen()
        bisDa("Termin aus dem letzten Stand", termin("Platz 3"))
        assertTrue(compose.zeigt("Hallo, Max"))
        assertFalse("Jetzt frei nur frisch", da(jetztFrei))
        assertEquals("ohne gueltige Sitzung keine Frage", emptyList<String>(), server.gefragt)

        tor.countDown()
        bisDa("frischer Termin", termin("Platz 5"))
        bisDa("Jetzt frei", jetztFrei)
        abwarten()
        assertEquals(1, server.rpcs("ich").size)
        assertEquals(setOf("Bearer at-neu"), server.anfragen.filter { it.rpc != null }.map { it.kopf["Authorization"] }.toSet())
        assertFalse(da(standHinweis))
        val neu = runBlocking { ablage.lesen() }
        assertEquals("Platz 5", neu?.termine?.single()?.platzName)
    }

    @Test
    fun dieStartseiteWartetNichtAufIch() {
        ich { haengt() }
        gemerkt()
        start().zeigen()
        compose.bis("Home fragt schon") { server.gefragt.containsAll(listOf("ich", "meine_buchungen", "tagesplan", "offene_spiele", "veranstaltungen_fuer_mich")) }
        assertEquals(1, server.rpcs("ich").size)
    }

    /** Die neuen Werte ersetzen die alten an Ort und Stelle: Der Scrollstand bleibt, und die Karte behaelt ihren Knoten, an dem TalkBack haengt. */
    @Test
    fun nichtsSpringt() {
        server.rpc("offene_spiele", """[{"belegung_id":"o1","beginn":"$morgen","ende":"$danach","platz_name":"Platz 2","bucher_name":"Erika Muster"}]""")
        server.rpc("veranstaltungen_fuer_mich", """[{"id":"e0","titel":"Fest 0","beginn":"$morgen","ende":"$danach"}]""")
        ich { haengt() }
        gemerkt()
        start().zeigen()
        bisDa("Termin", termin("Platz 3"))
        val seite = SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)
        fun scrollstand() = compose.onAllNodes(seite).fetchSemanticsNodes().first().config[SemanticsProperties.VerticalScrollAxisRange].value()
        compose.onAllNodes(seite).onFirst().performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 100f) }
        compose.waitForIdle()
        val vorher = scrollstand()
        assertEquals("laesst sich scrollen", 100f, vorher, 0.5f)
        val knoten = compose.onNode(termin("Platz 3")).fetchSemanticsNode().id

        tor.countDown()
        bisDa("frischer Termin", termin("Platz 5"))
        bisDa("Jetzt frei", jetztFrei)
        assertEquals(vorher, scrollstand(), 0.5f)
        assertEquals(knoten, compose.onNode(termin("Platz 5")).fetchSemanticsNode().id)
    }

    /** Rechte koennen entzogen sein: Der Tab Verwaltung kommt erst mit der frischen Antwort. */
    @Test
    fun verwaltungErstMitDerAntwort() {
        ich("""rollen=["vorstand"];volle_rechte=true""") { haengt() }
        gemerkt()
        val s = start().zeigen()
        bisDa("Termin", termin("Platz 3"))
        assertFalse(compose.zeigt("Verwaltung"))
        assertEquals(false, s.ich.value?.platzRechte)
        tor.countDown()
        compose.bisText("Verwaltung")
    }

    // ---- Wem er gehoert ----------------------------------------------------------------

    @Test
    fun nieDerStandEinesAnderenKontos() {
        ich { haengt() }
        gemerkt(stand(nutzer = "99999999-2222-4333-8444-555555555555"))
        val s = start().zeigen()
        geloescht()
        assertEquals(StartZiel.Laden, s.ziel.value)
        assertNull(s.letzterStand)
        tor.countDown()
        bisDa("eigener Termin", termin("Platz 5"))
    }

    @Test
    fun ohneGespeicherteAnmeldungBleibtErWeg() {
        gemerkt()
        val s = start(sitzung = null)
        s.wartetAuf(StartZiel.Anmelden)
        geloescht()
        assertNull(s.letzterStand)
        assertNull(s.ich.value)
    }

    /** A hat noch geladen, als es sich abmeldete und B sich anmeldete: As Stand kommt in keinem Moment wieder. */
    @Test
    fun spaeteAntwortNachDemKontowechsel() {
        val s = start()
        s.wartetAuf(StartZiel.Tabs)
        val belegA = scope.async { s.beleg() }.also { warteBis("Beleg") { it.isCompleted } }
        val a = runBlocking { belegA.await() }!!
        scope.launch { s.abmelden() }
        s.wartetAuf(StartZiel.Anmelden)
        fun merken() = scope.launch { s.standMerken(a, max, emptyList(), emptyList(), emptyList(), Instant.now()) }.let { warteBis("gemerkt") { it.isCompleted } }
        merken()
        assertFalse("niemand angemeldet", datei.exists())
        server.auth("token") { Antwort.sitzung("at-b", "erika@tcm.local", "99999999-2222-4333-8444-555555555555") }
        scope.launch { s.anmelden("erika@tcm.local", "geheim123") }
        s.wartetAuf(StartZiel.Tabs)
        merken()
        assertFalse("B angemeldet", datei.exists())
    }

    // ---- Wann er verschwindet -----------------------------------------------------------

    @Test
    fun abmeldenLoeschtIhn() {
        gemerkt()
        val s = start()
        s.wartetAuf(StartZiel.Tabs)
        assertTrue(datei.exists())
        scope.launch { s.abmelden() }
        s.wartetAuf(StartZiel.Anmelden)
        warteBis("Widgets vergessen") { vergessen == 1 }
        assertFalse(datei.exists())
        assertNull(s.letzterStand)
    }

    /** Woanders beendet, abgelaufen oder das Konto geloescht: Das Erneuern lehnt Auth ab. */
    @Test
    fun beendeteSitzungNimmtIhnMit() {
        server.auth("token") {
            haengt()
            Antwort.authFehler(400, "refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found")
        }
        gemerkt()
        val s = start(gespeichert(abgelaufen = true)).zeigen()
        bisDa("Termin", termin("Platz 3"))
        tor.countDown()
        s.wartetAuf(StartZiel.Anmelden)
        geloescht()
        compose.bis("nichts mehr davon zu sehen") { !da(termin("Platz 3")) && !compose.zeigt("Hallo, Max") }
    }

    /** Auch wenn der Stand schon dasteht: Die Antwort holt aus den Tabs, wie sie ohne ihn gar nicht erst hineinliesse. */
    @Test
    fun sperreUndOnboardingGehenVor() {
        for ((felder, ziel) in listOf(
            """zugang=false;grund="gesperrt";mitglied=false""" to StartZiel.KeinZugang(ZugangsGrund.GESPERRT),
            "onboarding_offen=true" to StartZiel.Onboarding,
        )) {
            val antwort = CountDownLatch(1)
            ich(felder) { check(antwort.await(20, TimeUnit.SECONDS)) }
            gemerkt()
            val s = start()
            s.wartetAuf(StartZiel.Tabs)
            antwort.countDown()
            s.wartetAuf(ziel)
            geloescht()
            runBlocking { client?.close() }
        }
    }

    /** Auch wenn nur die Arbeit der Widgets im Hintergrund die Sperre erfaehrt. */
    @Test
    fun dieWidgetsErfahrenVonDerSperre() {
        ich("""zugang=false;grund="gesperrt";mitglied=false""")
        gemerkt()
        val c = server.client(MemorySessionManager(gespeichert())).also { client = it }
        val quelle = SupabaseWidgetQuelle(Sitzung(Serverattrappe.UMGEBUNG, c, scope, ablage = ablage))
        val zugang = scope.async { quelle.angemeldet() to quelle.zugang() }
        warteBis("gefragt") { zugang.isCompleted }
        assertEquals(true to StartZiel.KeinZugang(ZugangsGrund.GESPERRT), runBlocking { zugang.await() })
        assertFalse(datei.exists())
    }

    /** Dieselbe Sperre, waehrend der Start den Stand noch liest: Er kommt auch im Speicher nicht wieder. */
    @Test
    fun eineSperreWaehrendDesLesens() {
        val liest = CountDownLatch(1)
        val antwort = CountDownLatch(1)
        ich { check(antwort.await(20, TimeUnit.SECONDS)) }
        gemerkt()
        val s = start(ablage = langsam { liest.countDown() })
        warteBis("liest") { liest.count == 0L }
        compose.runOnUiThread { s.uebernehmen(max.copy(zugang = false)) }
        tor.countDown()
        geloescht()
        assertNull(s.letzterStand)
        assertEquals(StartZiel.Laden, s.ziel.value)
        antwort.countDown()
    }

    /** Oder die Verwaltung, die ihre Rechte selbst neu fragt. */
    @Test
    fun dieVerwaltungErfaehrtVonDerSperre() {
        gemerkt()
        val s = start()
        s.wartetAuf(StartZiel.Tabs)
        warteBis("Antwort") { s.beantwortet.value > 0 }
        ich("""zugang=false;grund="gesperrt";mitglied=false""")
        scope.launch { Verwaltungsdaten(s.client, s.startdaten).ich() }
        geloescht()
    }

    @Test
    fun dieThekeMerktSichNichts() {
        ich("theke=true;person=null;mitglied=false") { haengt() }
        gemerkt()
        val s = start().zeigen()
        compose.bisText("Hallo, Max")
        tor.countDown()
        warteBis("Theke") { s.ich.value?.theke == true }
        geloescht()
        assertEquals(StartZiel.Tabs, s.ziel.value)
        compose.bisText("Hallo")
    }

    @Test
    fun derLinkAusDerMailGehtVor() {
        ich { haengt() }
        gemerkt()
        val s = start()
        compose.runOnUiThread { s.linkOeffnen("tcmlokal://passwort-setzen?token_hash=b&type=recovery") }
        s.zeigen()
        s.wartetAuf(StartZiel.Tabs)
        compose.bisText("Fortfahren")
        assertFalse(da(termin("Platz 3")))
    }

    /** Ausgetreten: Die Startseite zeigt den Hinweis fuer Nichtmitglieder, keine Absagen und keine alten Termine. */
    @Test
    fun ausgetreten() {
        ich("mitglied=false") { haengt() }
        server.rpc("meine_buchungen", Antwort.dbFehler("Nur fuer Mitglieder", code = "42501", status = 403))
        gemerkt()
        start().zeigen()
        bisDa("Termin", termin("Platz 3"))
        tor.countDown()
        compose.bis("alter Termin weg") { !da(termin("Platz 3")) }
        assertTrue(compose.zeigt("Mitglied", teil = true))
        assertFalse(da(standHinweis))
        assertFalse(compose.zeigt("Berechtigung", teil = true))
    }

    // ---- Kein oder ein haengendes Netz ---------------------------------------------------

    /** Der Stand bleibt, die Seite sagt, von wann er ist und dass das Laden scheiterte. Ist das Netz zurueck, kommt das Neue von selbst. */
    @Test
    fun ohneNetzStehtDerStandMitHinweisDa() {
        server.ohneNetz = true
        gemerkt()
        val s = start(gespeichert(abgelaufen = true)).zeigen()
        bisDa("Hinweis", standHinweis)
        assertTrue(da(termin("Platz 3")))
        assertFalse(da(jetztFrei))
        assertTrue(compose.zeigt(DbFehler.VERBINDUNGSFEHLER_TEXT, teil = true))
        assertTrue("bleibt fuer den naechsten Start", datei.exists())

        server.ohneNetz = false
        ich("""rollen=["vorstand"];volle_rechte=true""")
        scope.launch { client!!.auth.importSession(client!!.auth.refreshSession("rt-alt")) }
        bisDa("frischer Termin", termin("Platz 5"))
        compose.bis("Hinweis weg") { !da(standHinweis) }
        compose.bis("Rechte nachgeholt") { s.ich.value?.platzRechte == true }
    }

    /** Ohne Netz faellt ich() sofort aus, das Lesen dauert laenger: Der Stand kommt trotzdem. */
    @Test
    fun derAusfallIstSchnellerAlsDasLesen() {
        gemerkt()
        server.ohneNetz = true
        val s = start(ablage = langsam())
        warteBis("gefragt") { server.rpcs("ich").isNotEmpty() }
        abwarten()
        assertEquals(StartZiel.Laden, s.ziel.value)
        tor.countDown()
        s.wartetAuf(StartZiel.Tabs)
        assertNotNull(s.letzterStand)
    }

    /** Ohne gemerkten Stand und mit haengendem Netz: hoechstens START_FRIST vor dem Logo. Kommt die Antwort doch noch, gilt sie. */
    @Test
    fun niemandStehtLangeVorDemLogo() {
        ich("""zugang=false;grund="gesperrt";mitglied=false""") { haengt() }
        val s = start()
        warteBis("gefragt") { server.rpcs("ich").isNotEmpty() }
        val frist = Duration.ofMillis(Sitzung.START_FRIST.inWholeMilliseconds)
        shadowOf(Looper.getMainLooper()).idleFor(frist.minusMillis(500))
        abwarten()
        assertEquals(StartZiel.Laden, s.ziel.value)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(1))
        s.wartetAuf(StartZiel.Tabs)
        tor.countDown()
        s.wartetAuf(StartZiel.KeinZugang(ZugangsGrund.GESPERRT))
    }

    /** Haengt das Erneuern, fragt niemand ohne Anmeldung: Die Datenbank meldete sonst eine fehlende Berechtigung. */
    @Test
    fun ohneGueltigeSitzungGehtNichtsHinaus() {
        server.auth("token") {
            haengt()
            Antwort.authFehler(400, "refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found")
        }
        val s = start(gespeichert(abgelaufen = true))
        val passwort = scope.async { s.passwortSpeichern("neues-passwort", imKonto = true) }
        val frage = scope.async { runCatching { Startdaten(s.client).meineBuchungen() } }
        abwarten()
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(11))
        warteBis("aufgegeben") { frage.isCompleted }
        val fehler = runBlocking { frage.await() }.exceptionOrNull() as Meldung
        assertEquals(DbFehler.VERBINDUNGSFEHLER_TEXT to true, fehler.text to fehler.ohneAntwort)
        warteBis("Passwort") { passwort.isCompleted }
        assertEquals("nicht: neu anmelden", DbFehler.VERBINDUNGSFEHLER_TEXT, runBlocking { passwort.await() }?.text)

        // Lehnt Auth das Erneuern ab, waehrend jemand wartet, geht auch dann nichts anonym hinaus.
        val zweite = scope.async { runCatching { Startdaten(s.client).meineBuchungen() } }
        tor.countDown()
        s.wartetAuf(StartZiel.Anmelden)
        warteBis("aufgegeben") { zweite.isCompleted }
        assertEquals(emptyList<String>(), server.gefragt)
    }

    /** Auch wer kein Mitglied ist, erfaehrt, dass das Laden scheiterte. */
    @Test
    fun nichtmitgliedOhneNetz() {
        server.ohneNetz = true
        gemerkt(stand().copy(mitglied = false))
        start().zeigen()
        bisDa("Hinweis", standHinweis)
        assertTrue(compose.zeigt("Hallo, Max"))
        server.ohneNetz = false
        compose.onNode(hasText("Noch einmal")).performSemanticsAction(SemanticsActions.OnClick)
        bisDa("inzwischen Mitglied", termin("Platz 5"))
        assertFalse(da(standHinweis))
    }

    /** Die erste Antwort haengt und faellt dann aus, die naechste sagt `danach`. */
    private fun ersteAntwortFaelltAus(danach: String) {
        val fragen = AtomicInteger()
        server.rpc("ich") {
            if (fragen.incrementAndGet() > 1) return@rpc Antwort(200, danach)
            haengt()
            Antwort(503, "<html>Gateway</html>", "text/html")
        }
    }

    /** Solange ueber den Bildschirm noch nichts entschieden ist, sperrt auch die nachgeholte Antwort. */
    @Test
    fun dieNachgeholteAntwortSperrt() {
        ersteAntwortFaelltAus("""{"zugang":false,"grund":"gesperrt","mitglied":false,"person":null}""")
        gemerkt()
        val s = start().zeigen()
        bisDa("Termin", termin("Platz 3"))
        tor.countDown()
        compose.bis("gesperrt") { s.ziel.value == StartZiel.KeinZugang(ZugangsGrund.GESPERRT) }
        geloescht()
    }

    /** Die nachgeholte Antwort sagt: kein Mitglied mehr. Auch Home richtet sich danach, selbst wenn es gerade noch laedt. */
    @Test
    fun dieNachgeholteAntwortErreichtHome() {
        ersteAntwortFaelltAus("""{"zugang":true,"mitglied":false,"onboarding_offen":false,"theke":true,"person":null}""")
        val buchungen = CountDownLatch(1)
        server.rpc("meine_buchungen") {
            check(buchungen.await(20, TimeUnit.SECONDS))
            Antwort(200, "[]")
        }
        gemerkt()
        val s = start().zeigen()
        compose.bis("Home laedt") { server.gefragt.contains("meine_buchungen") }
        tor.countDown()
        compose.bis("Theke") { s.ich.value?.theke == true }
        assertTrue(compose.zeigt("Hallo, Max"))
        buchungen.countDown()
        compose.bis("alter Name und Termin weg") { compose.zeigt("Hallo") && !da(termin("Platz")) }
        assertFalse(da(standHinweis))
    }

    /** Auch wenn sie dasselbe sagt wie der gemerkte Stand: Der Hinweis geht weg, und das Neue wird gemerkt. */
    @Test
    fun dieselbeAntwortNachgeholt() {
        ersteAntwortFaelltAus("""{"zugang":true,"mitglied":true,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        val erste = AtomicInteger()
        server.rpc("meine_buchungen") {
            if (erste.incrementAndGet() == 1) Antwort(503, "<html>Gateway</html>", "text/html")
            else Antwort(200, """[{"belegung_id":"b1","beginn":"$morgen","ende":"$danach","platz_name":"Platz 5"}]""")
        }
        gemerkt()
        val s = start().zeigen()
        compose.bis("Home laedt") { server.gefragt.contains("meine_buchungen") }
        tor.countDown()
        bisDa("frischer Termin", termin("Platz 5"))
        compose.bis("Hinweis weg") { !da(standHinweis) }
        warteBis("gemerkt") { s.letzterStand?.termine?.single()?.platzName == "Platz 5" }
    }

    /** Etwas faellt dauernd aus, und ich() antwortet zuletzt: Home faengt nicht immer wieder von vorn an. */
    @Test
    fun einAusfallLaeuftNichtImKreis() {
        ich { Thread.sleep(150) }
        server.rpc("meine_buchungen") { Antwort(503, "<html>Gateway</html>", "text/html") }
        gemerkt()
        start().zeigen()
        bisDa("Hinweis", standHinweis)
        abwarten(1500)
        // Einmal darf es sein: Meldet sich die gueltige Sitzung erst nach dem Laden, kommt ein Versuch dazu.
        val gefragt = server.rpcs("ich").size
        assertTrue("$gefragt Mal gefragt", gefragt <= 2)
    }

    /** Was die Datenbank verweigert, zeigt auch der naechste Start nicht mehr. */
    @Test
    fun eineAbsageNimmtDenStandMit() {
        server.rpc("meine_buchungen", Antwort.dbFehler("permission denied", code = "42501", status = 403))
        gemerkt()
        val s = start().zeigen()
        compose.bis("abgelehnt") { server.gefragt.contains("meine_buchungen") && !da(termin("Platz 3")) }
        geloescht()
        assertNull(s.letzterStand)
    }

    /** Ohne gemerkten Stand und mit haengendem ich(): Der Name kommt nach, und der Stand wird gemerkt. */
    @Test
    fun derNameKommtNach() {
        ersteAntwortFaelltAus("""{"zugang":true,"mitglied":true,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        start().zeigen()
        warteBis("gefragt") { server.rpcs("ich").isNotEmpty() }
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(6))
        compose.bisText("Hallo")
        tor.countDown()
        compose.bisText("Hallo, Max")
        warteBis("gemerkt") { datei.exists() }
    }

    /** Nach dem Abmelden blendet Home noch aus. Kommt dann die Antwort, bleibt das Widget trotzdem leer. */
    @Test
    fun spaeteAntwortFuelltDasWidgetNicht() {
        server.rpc("meine_buchungen") {
            haengt()
            Antwort(200, "[]")
        }
        val s = start()
        s.wartetAuf(StartZiel.Tabs)
        var abgelegt = 0
        val modell = HomeModell(s) { abgelegt++ }
        warteBis("Home laedt") { server.gefragt.contains("meine_buchungen") }
        scope.launch { s.abmelden() }
        s.wartetAuf(StartZiel.Anmelden)
        tor.countDown()
        warteBis("geladen") { !modell.zustand.value.laedt }
        abwarten()
        assertEquals(0, abgelegt)
        assertFalse(datei.exists())
    }

    // ---- Die App bleibt im Speicher, die Activity entsteht neu -----------------------------

    /** Dann beginnt Home mit dem juengsten Stand, nicht mit dem vom Start, und fragt ich() neu. */
    @Test
    fun eineZweiteStartseiteBeginntMitDemJuengstenStand() {
        gemerkt()
        val s = start().zeigen()
        bisDa("frischer Termin", termin("Platz 5"))
        warteBis("gemerkt") { s.letzterStand?.termine?.single()?.platzName == "Platz 5" }
        compose.runOnUiThread { compose.activity.setContent { } }
        compose.bis("alte Seite weg") { !da(termin("Platz 5")) }
        compose.runOnUiThread { compose.activity.viewModelStore.clear() }

        ich("""rollen=["vorstand"];volle_rechte=true""") { haengt() }
        s.zeigen()
        bisDa("Termin", termin("Platz 5"))
        assertFalse(da(termin("Platz 3")))
        compose.bis("fragt neu, ${server.gefragt}") { server.rpcs("ich").size == 2 }
        tor.countDown()
        compose.bis("neue Rechte") { s.ich.value?.platzRechte == true }
        assertEquals(2, server.rpcs("ich").size)
    }
}
