package de.tcmuckensturm.app.bildschirme.verein

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.daten.Anfrage
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.start.StartAnsicht
import de.tcmuckensturm.app.start.Testsitzung
import de.tcmuckensturm.app.start.bis
import de.tcmuckensturm.app.start.bisText
import de.tcmuckensturm.app.start.zeigt
import de.tcmuckensturm.kern.Geld
import java.time.Duration
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Weggehen, drehen und abmelden in den echten Tabs, waehrend bei den Getraenken noch etwas laeuft. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1400dp-xxhdpi")
class GetraenkeTabTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val test by lazy { Testsitzung() }
    private val server get() = test.server

    /** Was in der Datenbank steht. */
    private val entnahmen = CopyOnWriteArrayList<String>()
    private val sperren = CopyOnWriteArrayList<CountDownLatch>()

    @Volatile private var saftAntwort: (Anfrage) -> Antwort = { gebucht("saft") }
    @Volatile private var liste: () -> Unit = {}

    @After
    fun schliessen() {
        sperren.forEach { it.countDown() }
        test.schliessen()
    }

    private fun sperre() = CountDownLatch(1).also { sperren += it }
    private fun CountDownLatch.warte() = check(await(60, TimeUnit.SECONDS))

    private fun gebucht(id: String): Antwort {
        val kennung = KENNUNG.getValue(id)
        val jetzt = Instant.now()
        entnahmen += """{"id":"$kennung","getraenk_name":"${titel(id)}","menge":1,"summe_cent":150,""" +
            """"angelegt_am":"$jetzt","stornierbar_bis":"${jetzt.plus(Duration.ofMinutes(15))}"}"""
        return Antwort(200, "\"$kennung\"")
    }

    private fun zeige() = compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }

    private fun melde(token: String, email: String, id: String) {
        server.auth("token") { Antwort.sitzung(token, email, id) }
        compose.bisText("Willkommen zurück auf dem Platz.")
        runBlocking { assertNull(test.sitzung.anmelden(email, "Testbeispiel-123")) }
    }

    private fun alsA(karteDa: Boolean = true) {
        test.sonstLeer()
        test.anmeldungGelingt("""{"zugang":true,"mitglied":true,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        if (karteDa) karteKommt() else server.rpc("getraenkekarte", Antwort.dbFehler("Die Karte lädt nicht."))
        server.rpc("meine_entnahmen") {
            liste()
            Antwort(200, entnahmen.joinToString(",", "[", "]"))
        }
        server.rpc("entnahme_buchen") { a ->
            when (val id = a.json["p_getraenk"]!!.jsonPrimitive.content) {
                "saft" -> saftAntwort(a)
                else -> gebucht(id)
            }
        }
        zeige()
        melde("zugang-a", "max@tcm.local", Antwort.NUTZER_ID)
        tab("Verein")
        if (karteDa) gibt("Wasser: eins mehr") else compose.bisText("Die Karte lädt nicht.")
    }

    private fun karteKommt() = server.rpc(
        "getraenkekarte",
        listOf("wasser", "saft", "bier").joinToString(",", "[", "]") { """{"id":"$it","name":"${titel(it)}","preis_cent":150}""" },
    )

    private fun titel(id: String) = id.replaceFirstChar { it.uppercase() }

    private fun knoepfe(name: String) = compose.onAllNodes((hasText(name) or hasContentDescription(name, substring = true)) and hasClickAction())
    private fun gibt(name: String) = compose.bis("Knopf $name") { knoepfe(name).fetchSemanticsNodes().isNotEmpty() }

    private fun tippe(name: String) {
        gibt(name)
        knoepfe(name).onLast().performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
    }

    private fun tab(titel: String) {
        val tab = hasText(titel) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
        compose.bis("Tab $titel") { compose.onAllNodes(tab).fetchSemanticsNodes().isNotEmpty() }
        compose.onNode(tab).performClick()
    }

    private fun zurueck() {
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
    }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        zeige()
        compose.waitForIdle()
    }

    private val gesendet get() = server.rpcs("entnahme_buchen").map { it.kopf["Authorization"] to it.json["p_getraenk"]!!.jsonPrimitive.content }
    private val nurEinmal = listOf("Bearer zugang-a" to "wasser", "Bearer zugang-a" to "saft")

    // ---- Auftrag und Korb ------------------------------------------------------------

    /** Das Wasser ist bestaetigt, der Saft unterwegs, da geht jemand zurueck zu "Start". */
    private fun wegWaehrendDesEintragens(): CountDownLatch {
        val saft = sperre()
        val antwort = saftAntwort
        saftAntwort = { saft.warte(); antwort(it) }
        alsA()
        tippe("Wasser: eins mehr")
        tippe("Saft: eins mehr")
        tippe("Jetzt eintragen")
        compose.bis("Saft unterwegs") { gesendet.size == 2 }
        zurueck()
        tippe("Später")
        compose.bis("auf Start") { !compose.zeigt("Getränkekarte") }
        return saft
    }

    @Test
    fun dasEintragenLaeuftNachDemVerlassenZuEnde() {
        val saft = wegWaehrendDesEintragens()
        tab("Verein")
        gibt("Wasser: eins mehr")
        tippe("Jetzt eintragen")
        saft.countDown()
        compose.bisText("Eingetragen: 1× Wasser, 1× Saft.")
        assertEquals("nichts doppelt", nurEinmal, gesendet)
        assertEquals("der Korb ist leer", 0, knoepfe("Jetzt eintragen").fetchSemanticsNodes().size)
    }

    @Test
    fun auchNachDemDrehen() {
        val saft = wegWaehrendDesEintragens()
        drehen()
        tab("Verein")
        gibt("Wasser: eins mehr")
        tippe("Jetzt eintragen")
        saft.countDown()
        compose.bisText("Eingetragen: 1× Wasser, 1× Saft.")
        assertEquals("nichts doppelt", nurEinmal, gesendet)
        assertEquals("der Korb ist leer", 0, knoepfe("Jetzt eintragen").fetchSemanticsNodes().size)
    }

    /** Die Antwort fehlt, waehrend niemand hinsieht. Das steht beim Zurueckkommen da, und der Saft liegt nicht mehr im Korb. */
    @Test
    fun wasOffenBliebStehtBeimZurueckkommenDa() {
        saftAntwort = { Antwort(504, "<html>Gateway</html>", "text/html") }
        val saft = wegWaehrendDesEintragens()
        saft.countDown()
        ohneUhr()
        drehen()
        tab("Verein")
        compose.bisText("1× Saft ist vielleicht schon eingetragen.", teil = true)
        assertEquals(0, knoepfe("Jetzt eintragen").fetchSemanticsNodes().size)
        assertEquals(nurEinmal, gesendet)
    }

    /** Die Rueckfrage steht noch da, wenn der Auftrag fertig ist: Dann ist nichts mehr einzutragen. */
    @Test
    fun dieErinnerungFolgtDemAuftrag() {
        val saft = sperre()
        saftAntwort = { saft.warte(); gebucht("saft") }
        alsA()
        tippe("Saft: eins mehr")
        tippe("Jetzt eintragen")
        compose.bis("Saft unterwegs") { gesendet.size == 1 }
        zurueck()
        compose.bisText("Noch nicht eingetragen")
        saft.countDown()
        compose.bis("Rueckfrage weg") { !compose.zeigt("Noch nicht eingetragen") }
        tab("Verein")
        compose.bisText("Eingetragen: 1× Saft.")
    }

    @Test
    fun mitDemAbmeldenEndenAuftragUndKorb() {
        val saft = sperre()
        saftAntwort = { saft.warte(); gebucht("saft") }
        alsA()
        tippe("Saft: eins mehr")
        tippe("Bier: eins mehr")
        tippe("Jetzt eintragen")
        compose.bis("Saft unterwegs") { gesendet.size == 1 }
        runBlocking { test.sitzung.abmelden() }
        entnahmen.clear()
        melde("zugang-b", "erika@tcm.local", "22222222-2222-4333-8444-555555555555")
        tab("Verein")
        gibt("Wasser: eins mehr")
        saft.countDown()
        val ende = System.currentTimeMillis() + 1_500
        compose.bis("abgewartet") { System.currentTimeMillis() > ende }
        assertEquals("das Bier geht nicht an B", listOf("Bearer zugang-a" to "saft"), gesendet)
        assertEquals("B erbt keinen Korb", 0, knoepfe("Jetzt eintragen").fetchSemanticsNodes().size)
        assertFalse(compose.zeigt("Eingetragen", teil = true) || compose.zeigt("vielleicht", teil = true))
    }

    /** Das Modell bleibt, also muss es beim Wiederkommen selbst neu laden. */
    @Test
    fun nachGescheitertemLadenLaedtDerReiterBeimWiederkommen() {
        alsA(karteDa = false)
        zurueck()
        karteKommt()
        tab("Verein")
        gibt("Wasser: eins mehr")
        assertFalse(compose.zeigt("Die Karte lädt nicht."))
    }

    // ---- Der offene Hinweis ----------------------------------------------------------

    private val offen = "1× Saft ist vielleicht schon eingetragen."

    /** Der Saft blieb ohne Antwort, und die neue Liste haengt, waehrend "Zuletzt" offen ist. */
    private fun zuletztOhneListe(): CountDownLatch {
        saftAntwort = {
            gebucht("saft")
            Antwort(504, "<html>Gateway</html>", "text/html")
        }
        alsA()
        tippe("Saft: eins mehr")
        val haengt = sperre()
        liste = { haengt.warte() }
        tippe("Jetzt eintragen")
        compose.bisText(offen, teil = true)
        compose.mainClock.advanceTimeBy(1_000)
        tippe("Entnahmen ansehen")
        compose.bisText(ZULETZT, teil = true)
        compose.mainClock.advanceTimeBy(1_000)
        assertFalse(compose.zeigt("Bisher"))
        return haengt
    }

    /** Laesst arbeiten, was die Antwort ausloest, ohne dass die Uhr der Animationen weiterlaeuft. */
    private fun ohneUhr() {
        val ende = System.currentTimeMillis() + 1_500
        while (System.currentTimeMillis() < ende) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    /** Die Liste kam, als "Zuletzt" nicht zu sehen war. Wer den Reiter wieder oeffnet, sieht sie dort und hat nachgesehen. */
    @Test
    fun wiederhergestelltesZuletztBeantwortetDenHinweis() {
        val haengt = zuletztOhneListe()
        tab("Start")
        compose.bis("auf Start") { !compose.zeigt(ZULETZT, teil = true) }
        haengt.countDown()
        ohneUhr()
        tab("Verein")
        compose.bisText("Bisher")
        compose.bisText(Geld.formatCents(150))
        zurueck()
        gibt("Wasser: eins mehr")
        compose.bis("Hinweis weg") { !compose.zeigt(offen, teil = true) }
        // Damit gibt es nach dem naechsten Eintragen wieder "Rückgängig".
        tippe("Wasser: eins mehr")
        tippe("Jetzt eintragen")
        compose.bisText("Eingetragen: 1× Wasser.")
        gibt("Rückgängig")
    }

    /** Die Antwort bleibt aus, waehrend die Karte schon ausblendet: Den Hinweis konnte dort niemand lesen. */
    @Test
    fun beimWechselZuZuletztIstNichtsGelesen() {
        val saft = sperre()
        saftAntwort = {
            saft.warte()
            gebucht("saft")
            Antwort(504, "<html>Gateway</html>", "text/html")
        }
        alsA()
        tippe("Saft: eins mehr")
        tippe("Jetzt eintragen")
        compose.bis("Saft unterwegs") { gesendet.size == 1 }
        compose.mainClock.autoAdvance = false
        knoepfe("Summe diesen Monat").onLast().performSemanticsAction(SemanticsActions.OnClick)
        compose.mainClock.advanceTimeBy(200)
        saft.countDown()
        ohneUhr()
        compose.mainClock.advanceTimeByFrame()
        compose.mainClock.advanceTimeByFrame()
        assertTrue("der Hinweis kam noch auf der ausblendenden Karte an", compose.zeigt(offen, teil = true))
        compose.mainClock.autoAdvance = true
        compose.bisText("Bisher")
        compose.bis("Karte weg") { !compose.zeigt(offen, teil = true) }
        compose.mainClock.advanceTimeBy(2_000)
        zurueck()
        gibt("Wasser: eins mehr")
        compose.mainClock.advanceTimeBy(2_000)
        assertTrue(compose.zeigt(offen, teil = true))
    }

    /** Die Liste kommt, waehrend "Zuletzt" schon ausblendet: Das liest niemand mehr. */
    @Test
    fun beimAusblendenIstNichtsBeantwortet() {
        val haengt = zuletztOhneListe()
        compose.mainClock.autoAdvance = false
        tab("Start")
        compose.mainClock.advanceTimeBy(450)
        haengt.countDown()
        ohneUhr()
        compose.mainClock.advanceTimeByFrame()
        compose.mainClock.advanceTimeByFrame()
        assertTrue("die Liste kam noch auf der ausblendenden Seite an", compose.zeigt("Bisher"))
        compose.mainClock.autoAdvance = true
        compose.bis("auf Start") { !compose.zeigt("Bisher") }
        // Von "Start" geht es gleich auf die Karte, an "Zuletzt" vorbei.
        tippe("Getränk eintragen")
        gibt("Wasser: eins mehr")
        compose.mainClock.advanceTimeBy(2_000)
        assertTrue(compose.zeigt(offen, teil = true))
    }

    private companion object {
        /** Steht nur auf der Seite "Zuletzt". */
        const val ZULETZT = "wird mit der Monatsabrechnung eingezogen"
        val KENNUNG = mapOf(
            "wasser" to "6e0f8f3a-0000-4000-a000-00000000000a",
            "saft" to "6e0f8f3a-0000-4000-a000-00000000000b",
            "bier" to "6e0f8f3a-0000-4000-a000-00000000000c",
        )
    }
}
