package de.tcmuckensturm.app.start

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.konto.KontoLogik
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.kern.Mandatregeln
import io.github.jan.supabase.auth.auth
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Waehrend noch etwas laeuft, uebernimmt ueber einen Link aus der E-Mail ein
 * anderes Konto. Was danach noch schriebe oder abmeldete, traefe dieses.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1400dp-xxhdpi")
class KontowechselTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val test by lazy { Testsitzung() }
    private val server get() = test.server

    /** Bis dahin haengt die Antwort, auf die A wartet. */
    private val antwort = CountDownLatch(1)

    @After
    fun schliessen() {
        antwort.countDown()
        test.schliessen()
    }

    private fun haengt() = check(antwort.await(20, TimeUnit.SECONDS))

    private val angemeldet get() = test.client.auth.currentUserOrNull()?.email

    private fun alsA(rechte: String = "", onboarding: Boolean = false) {
        test.sonstLeer()
        test.anmeldungGelingt("""{"zugang":true,"onboarding_offen":$onboarding,"person":{"id":"m1","vorname":"Max","nachname":"Muster","mitglied":false}$rechte}""")
        server.auth("verify") { Antwort.sitzung("zugang-b", "erika@tcm.local", "22222222-2222-4333-8444-555555555555") }
        compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }
        compose.bisText("Willkommen zurück auf dem Platz.")
        runBlocking { assertNull(test.sitzung.anmelden("max@tcm.local", "Testbeispiel-123")) }
    }

    private fun tab(titel: String) {
        val tab = hasText(titel) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
        compose.bis("Tab $titel") { compose.onAllNodes(tab).fetchSemanticsNodes().isNotEmpty() }
        compose.onNode(tab).performClick()
    }

    private fun tippe(text: String) {
        compose.bisText(text)
        compose.onAllNodes(hasText(text) and hasClickAction()).onLast().performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
    }

    private fun fuelle(feld: String, wert: String) {
        compose.bis("Feld $feld") { compose.onAllNodes(hasContentDescription(feld)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription(feld).performTextReplacement(wert)
        compose.waitForIdle()
    }

    private fun link() = compose.runOnUiThread { assertTrue(test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=b&type=recovery")) }

    private fun bUebernimmt() {
        link()
        tippe("Fortfahren")
        compose.bisText("Für erika@tcm.local")
        assertEquals("erika@tcm.local", angemeldet)
    }

    /** Die Antwort an A kommt; was sie noch ausloeste, haette danach Zeit genug. */
    private fun antwortAnA() {
        antwort.countDown()
        val ende = System.currentTimeMillis() + 1_500
        compose.bis("abgewartet") { System.currentTimeMillis() > ende }
    }

    private fun zugaenge(rpc: String) = server.rpcs(rpc).map { it.kopf["Authorization"] }

    /** Der zweite Versuch sieht erst nach. Kommt das erst unter B an, ginge As IBAN mit Bs Zugang raus. */
    @Test
    fun dasMandatGehtNichtAnDasNaechsteKonto() {
        var gescheitert = false
        server.rpc("mein_mandat") {
            if (gescheitert) haengt()
            Antwort(200, """{"mandat":null,"braucht_mandat":true,"laufende_lastschriften":[]}""")
        }
        server.rpc("mein_profil", """{"id":"m1","vorname":"Max","nachname":"Muster","mitglied":true}""")
        server.rpc("mandat_vorschau", """{"moeglich":true,"mandatstext":"Ein Beispiel."}""")
        server.rpc("mandat_erteilen", Antwort(503, "<html>Gateway</html>", "text/html"))
        alsA()
        tab("Konto")
        tippe("Bankverbindung & Mandat")
        tippe(Mandatregeln.HINZUFUEGEN)
        fuelle("Kontoinhaber", "Max Muster")
        fuelle("IBAN", "DE89 3704 0044 0532 0130 00")
        compose.onNode(isToggleable()).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        tippe(Mandatregeln.HINZUFUEGEN)
        compose.bisText(KontoLogik.MANDAT_OFFEN)
        compose.mainClock.advanceTimeBy(2_000)
        gescheitert = true
        val gefragt = server.rpcs("mein_mandat").size
        tippe(Mandatregeln.HINZUFUEGEN)
        compose.bis("sieht nach") { server.rpcs("mein_mandat").size > gefragt }

        bUebernimmt()
        antwortAnA()
        assertEquals(listOf("Bearer at-1"), zugaenge("mandat_erteilen"))
    }

    /** Auch vor einer neuen Fassung sieht die App erst nach. */
    @Test
    fun dieNeueFassungGehtNichtAnDasNaechsteKonto() {
        var bereit = false
        server.rpc("rechtstexte_uebersicht") {
            if (bereit) haengt()
            Antwort(200, """[{"id":"r1","code":"satzung","fassung":2,"titel":"Satzung","gilt_fuer":"mitglieder","aktiv":true,"text_md":"x","gueltig_ab":"2026-10-01","zustimmungen":3,"aenderbar":false}]""")
        }
        alsA(""","rollen":["vorstand"],"volle_rechte":true""")
        tab("Verwaltung")
        tippe("Mitglieder")
        tippe("Rechtstexte")
        compose.bis("Neue Fassung") { compose.onAllNodes(hasContentDescription("Satzung: Neue Fassung")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription("Satzung: Neue Fassung").performSemanticsAction(SemanticsActions.OnClick)
        fuelle("Text", "Ein neuer Text")
        tippe("Veröffentlichen")
        compose.bisText("Neue Fassung veröffentlichen?")
        bereit = true
        val gefragt = server.rpcs("rechtstexte_uebersicht").size
        tippe("Veröffentlichen")
        compose.bis("sieht nach") { server.rpcs("rechtstexte_uebersicht").size > gefragt }

        bUebernimmt()
        antwortAnA()
        assertEquals(emptyList<String>(), zugaenge("rechtstext_anlegen"))
    }

    private fun loescheKonto() {
        server.rpc("mein_profil", """{"id":"m1","vorname":"Max","nachname":"Muster","mitglied":false}""")
        server.rpc("konto_loeschen") {
            haengt()
            Antwort.LEER
        }
        alsA()
        tab("Konto")
        tippe("Konto löschen")
        fuelle("Nachname", "Muster")
        tippe("Konto löschen")
        tippe("Ja, Konto löschen")
        compose.bis("Löschen unterwegs") { server.rpcs("konto_loeschen").isNotEmpty() }
    }

    @Test
    fun dieSpaeteLoeschantwortMeldetDasNaechsteKontoNichtAb() {
        loescheKonto()
        bUebernimmt()
        antwortAnA()
        assertEquals("erika@tcm.local", angemeldet)
        assertEquals(listOf("Bearer at-1"), server.auths("logout").map { it.kopf["Authorization"] })
    }

    /** Solange niemand anderes uebernommen hat, laeuft es auch hinter einem offenen Link zu Ende. */
    @Test
    fun hinterDerRueckfrageMeldetSichDasGeloeschteKontoAb() {
        loescheKonto()
        link()
        compose.bisText("Fortfahren")
        antwort.countDown()
        compose.bis("abgemeldet") { angemeldet == null }
    }

    @Test
    fun nachDemDrehenMeldetSichDasGeloeschteKontoAb() {
        loescheKonto()
        compose.activityRule.scenario.recreate()
        compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }
        tab("Konto")
        antwort.countDown()
        compose.bis("abgemeldet") { angemeldet == null }
    }

    private val stammdatenOffen =
        """{"person_id":"m1","schritte":[{"schluessel":"stammdaten","pflicht":true,"erledigt":false},{"schluessel":"tennis","pflicht":false,"erledigt":false}]}"""

    /** A und B haben beide ihr Onboarding vor sich, A meldet sich an. Jede Antwort gehoert dem Konto, das fragt. */
    private fun alsAImOnboarding() {
        server.rpc("mein_onboarding", stammdatenOffen)
        server.rpc("mein_profil") {
            val vorname = if (it.kopf["Authorization"] == "Bearer zugang-b") "Erika" else "Max"
            Antwort(200, """{"id":"m1","vorname":"$vorname","nachname":"Muster","geburtsdatum":"1990-01-15","geschlecht":"divers","mobil":"0170 1234567","strasse":"Testweg 1","plz":"70372","ort":"Stuttgart"}""")
        }
        server.rpc("onboarding_stammdaten_speichern", Antwort.LEER)
        server.rpc("onboarding_abschliessen", "\"2026-12-28T10:00:00+00:00\"")
        alsA(onboarding = true)
        compose.bisText("Max")
    }

    /** Zwei Einladungen nacheinander auf demselben Handy, etwa Elternteil und Kind. */
    @Test
    fun dasOnboardingBeginntMitDenDatenDesNaechstenKontos() {
        alsAImOnboarding()
        bUebernimmt()
        compose.runOnUiThread { test.sitzung.passwortSchliessen() }
        tippe("Weiter")
        compose.bis("gespeichert") { server.rpcs("onboarding_stammdaten_speichern").isNotEmpty() }
        val anfrage = server.rpcAnfrage("onboarding_stammdaten_speichern")
        assertEquals("Bearer zugang-b", anfrage.kopf["Authorization"])
        assertEquals("Erika", anfrage.json["p_daten"]!!.jsonObject["vorname"]!!.jsonPrimitive.content)
    }

    /** Nach dem Speichern liest der Assistent neu und schaltet dann frei. Kaeme das erst unter B an, waere Bs Konto freigeschaltet. */
    @Test
    fun derSchrittImOnboardingLaeuftNichtBeimNaechstenKontoWeiter() {
        alsAImOnboarding()
        server.rpc("mein_onboarding") {
            if (it.kopf["Authorization"] == "Bearer at-1") haengt()
            Antwort(200, stammdatenOffen)
        }
        tippe("Weiter")
        compose.bis("liest neu") { server.rpcs("mein_onboarding").size == 2 }

        bUebernimmt()
        compose.runOnUiThread { test.sitzung.passwortSchliessen() }
        antwortAnA()
        assertEquals(emptyList<String>(), zugaenge("onboarding_abschliessen"))
        assertTrue("B beginnt von vorn", compose.zeigt("Erika"))
    }

    /** Waehrend die Seiten nach dem Abmelden ausblenden, stehen ihre Modelle noch. */
    @Test
    fun modelleHaltenBisIhrKontoSichAbmeldet() {
        val konto = MutableStateFlow<String?>("a")
        val bereich = Kontobereich(konto)
        var beendet = 0
        fun modell() = bereich.viewModelStore.put("m", object : ViewModel() {
            override fun onCleared() {
                beendet++
            }
        })
        compose.runOnUiThread {
            modell()
            bereich.zuSehen = true
            bereich.zuSehen = false
            assertEquals("gedreht", 0, beendet)
            bereich.zuSehen = true
            konto.value = null
        }
        compose.waitForIdle()
        assertEquals("blendet aus", 0, beendet)
        compose.runOnUiThread { bereich.zuSehen = false }
        assertEquals("abgemeldet", 1, beendet)

        compose.runOnUiThread { konto.value = "b" }
        compose.waitForIdle()
        compose.runOnUiThread {
            modell()
            bereich.zuSehen = true
            bereich.zuSehen = false
        }
        assertEquals("angemeldet", 1, beendet)
        compose.runOnUiThread { konto.value = "a" }
        compose.waitForIdle()
        assertEquals("gewechselt", 2, beendet)
    }

    internal class Seite : ViewModel()

    /** Zurueck, waehrend der Link schon einloest: As Seiten blenden noch aus, da ist B schon angemeldet. */
    @Test
    fun kommtDasNaechsteKontoSchonBeimAusblendenFaengtAllesNeuAn() {
        val konto = MutableStateFlow<String?>("a")
        lateinit var gezeigt: Seite
        compose.runOnUiThread { compose.activity.setContent { ImKonto("tabs", konto) { gezeigt = viewModel { Seite() } } } }
        compose.waitForIdle()
        val vonA = gezeigt
        konto.value = null
        compose.waitForIdle()
        assertTrue("blendet aus", vonA.viewModelScope.isActive)
        konto.value = "b"
        compose.waitForIdle()
        assertFalse("A laeuft unter B weiter", vonA.viewModelScope.isActive)
        assertTrue("B sieht As Stand", gezeigt !== vonA && gezeigt.viewModelScope.isActive)
    }

    /** Vom Onboarding in die Tabs blenden beide ineinander. Ist das Onboarding weg, blenden die Tabs beim Abmelden trotzdem in Ruhe aus. */
    @Test
    fun dasEndeDesOnboardingsLaesstDieTabsStehen() {
        val konto = MutableStateFlow<String?>("a")
        var onboarding by mutableStateOf(true)
        lateinit var tabs: Seite
        compose.runOnUiThread {
            compose.activity.setContent {
                if (onboarding) ImKonto("onboarding", konto) {}
                ImKonto("tabs", konto) { tabs = viewModel { Seite() } }
            }
        }
        compose.waitForIdle()
        onboarding = false
        compose.waitForIdle()
        konto.value = null
        compose.waitForIdle()
        assertTrue(tabs.viewModelScope.isActive)
    }

    /** Ein Vorgang wartet auf das Laden eines anderen Modells: Dessen Ende ist kein Zeichen zum Weitermachen. */
    @Test
    fun wasAufEinAnderesModellWartetKommtNichtMehrZumZug() {
        for (wartendesZuerst in listOf(true, false)) {
            val konto = MutableStateFlow<String?>("a")
            val bereich = Kontobereich(konto)
            var geschrieben = false
            compose.runOnUiThread {
                val laedt = object : ViewModel() {}
                val wartet = object : ViewModel() {}
                for (m in if (wartendesZuerst) listOf(wartet, laedt) else listOf(laedt, wartet)) bereich.viewModelStore.put("$m", m)
                val laden = laedt.viewModelScope.launch { awaitCancellation() }
                wartet.viewModelScope.launch {
                    laden.join()
                    geschrieben = true
                }
            }
            // Wie im Betrieb von einem anderen Faden: Dann raeumt der Hauptfaden ausserhalb jeder Coroutine-Schleife auf.
            thread { konto.value = null }.join()
            compose.waitForIdle()
            assertFalse("wartendes zuerst: $wartendesZuerst", geschrieben)
        }
    }
}
