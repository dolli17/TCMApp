package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.start.StartAnsicht
import de.tcmuckensturm.app.start.Testsitzung
import de.tcmuckensturm.app.start.bis
import de.tcmuckensturm.app.start.bisText
import de.tcmuckensturm.app.start.zeigt
import de.tcmuckensturm.kern.Lk
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Das Onboarding gegen eine nachgebaute Datenbank: Was kommt bei ihr an, wenn unterwegs Antworten fehlen? */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1600dp-xxhdpi")
class OnboardingServerAblaufTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private val test by lazy { Testsitzung() }
    private val server get() = test.server

    /** Bis dahin haengen Antworten, die darauf warten. */
    private val antwort = CountDownLatch(1)

    // Was in der Datenbank steht
    private val erledigt = mutableSetOf("passwort", "stammdaten", "rechtliches")
    private val gesetzt = mutableSetOf<String>()
    private var text = "Ich ermächtige den Verein."

    /** So oft antwortet `mein_onboarding` nur mit einer Seite von davor. */
    private var ladenScheitert = 0

    /** `mein_onboarding` antwortet erst mit [antwort]. */
    private var ladenHaengt = false

    private val gateway = Antwort(503, "<html>Gateway</html>", "text/html")

    @After
    fun schliessen() {
        antwort.countDown()
        test.schliessen()
    }

    private fun beginne(vararg schritte: String = arrayOf("passwort", "stammdaten", "rechtliches", "mandat", "tennis", "einstellungen")) {
        test.sonstLeer()
        test.anmeldungGelingt("""{"zugang":true,"mitglied":false,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        server.rpc("mein_onboarding") {
            if (ladenHaengt) check(antwort.await(20, TimeUnit.SECONDS))
            if (ladenScheitert > 0) {
                ladenScheitert--
                gateway
            } else {
                val liste = schritte.joinToString(",") {
                    """{"schluessel":"$it","pflicht":${it in listOf("passwort", "stammdaten", "rechtliches", "mandat")},"erledigt":${it in erledigt}}"""
                }
                Antwort(200, """{"person_id":"m1","schritte":[$liste],"mandat_vorschau":{"moeglich":true,"mandatstext":"$text"}}""")
            }
        }
        server.rpc("mein_profil", """{"id":"m1","vorname":"Max","nachname":"Muster"}""")
        server.rpc("meine_merkmale") {
            Antwort(200, listOf("foto", "liste").joinToString(",", "[", "]") {
                val am = if (it in gesetzt) "\"2026-12-01\"" else "null"
                """{"code":"$it","name":"Merkmal $it","wertart":"ja_nein","einwilligung":true,"darf_ich":true,"gesetzt_am":$am}"""
            })
        }
        server.rpc("mandat_erteilen") { erteilt() }
        server.rpc("onboarding_abschliessen", "\"2026-12-28T10:00:00+00:00\"")
        compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }
        compose.bisText("Willkommen zurück auf dem Platz.")
        runBlocking { assertNull(test.sitzung.anmelden("max@tcm.local", "Testbeispiel-123")) }
    }

    private fun erteilt(): Antwort {
        erledigt += "mandat"
        return Antwort(200, "\"6e0f8f3a-0000-4000-a000-000000000001\"")
    }

    private fun hat(text: String) = compose.onAllNodes(hasText(text) and hasClickAction()).fetchSemanticsNodes().isNotEmpty()

    private fun tippe(text: String) {
        compose.bis("Knopf $text") { hat(text) }
        compose.onNode(hasText(text) and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
    }

    /** Der Hauptknopf nach einem Fehler, gleich wie er gerade heisst. */
    private fun nochmal(name: String) = tippe(if (hat("Erneut versuchen")) "Erneut versuchen" else if (hat(name)) name else "Weiter")

    private fun fuelle(feld: String, wert: String) {
        compose.bis("Feld $feld") { compose.onAllNodes(hasContentDescription(feld)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription(feld).performTextReplacement(wert)
        compose.waitForIdle()
    }

    private val zustimmung get() = compose.onNode(hasContentDescription("Ich erteile dieses Mandat", substring = true))

    private fun fuelleMandat() {
        fuelle("Kontoinhaber", "Max Muster")
        fuelle("IBAN", "DE89370400440532013000")
        zustimmung.performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
    }

    private fun bisGrund() = compose.bis("Grund") {
        listOf("Keine Antwort", "Keine Verbindung", "nicht geklappt").any { compose.zeigt(it, teil = true) }
    }

    private val mandate get() = server.rpcs("mandat_erteilen").size

    /** `mandat_erteilen` legt jedes Mal ein neues an: Steht das Mandat, darf nur noch der Rest nachgeholt werden. */
    @Test
    fun scheitertNurDasNachladenGibtEsKeinZweitesMandat() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen") {
            ladenScheitert = 1
            erteilt()
        }
        tippe("Mandat erteilen")
        bisGrund()
        nochmal("Mandat erteilen")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        assertEquals(1, mandate)
    }

    @Test
    fun scheitertNurDieFreischaltungGibtEsKeinZweitesMandat() {
        beginne()
        fuelleMandat()
        server.rpc("onboarding_abschliessen", gateway)
        tippe("Mandat erteilen")
        bisGrund()
        server.rpc("onboarding_abschliessen", "\"2026-12-28T10:00:00+00:00\"")
        nochmal("Mandat erteilen")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        assertEquals(1, mandate)
    }

    /** Das Mandat kam an, nur die Antwort fehlt: Der neue Stand sagt es. */
    @Test
    fun ohneAntwortEntscheidetDerNeueStand() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen") {
            erteilt()
            gateway
        }
        tippe("Mandat erteilen")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        assertEquals(1, mandate)
    }

    /** Auch das Nachladen kam nicht durch: Vor dem naechsten Senden sieht die App noch einmal nach. */
    @Test
    fun vorDemZweitenVersuchSiehtDieAppNach() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen") {
            erteilt()
            ladenScheitert = 1
            gateway
        }
        tippe("Mandat erteilen")
        bisGrund()
        assertFalse("lädt zum Wiederholen ein", hat("Erneut versuchen"))
        // Der Knopf nimmt erst wieder etwas an, wenn man den Grund lesen konnte.
        compose.mainClock.advanceTimeBy(1_500)
        tippe("Mandat erteilen")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        assertEquals(1, mandate)
    }

    /** Seit dem Oeffnen kam anderswo ein Mandat dazu, etwa im Web: Schon der erste Tipp ersetzte es sonst. */
    @Test
    fun einInzwischenErteiltesMandatWirdNichtErsetzt() {
        beginne()
        fuelleMandat()
        erledigt += "mandat"
        tippe("Mandat erteilen")
        compose.bisText(OnboardingLogik.MANDAT_INZWISCHEN)
        assertEquals(0, mandate)
        assertEquals(0, server.rpcs("onboarding_abschliessen").size)
    }

    /** Wer inzwischen einem anderen Text zustimmen muesste, tut das nicht mit dem alten Haken. */
    @Test
    fun einNeuerMandatstextBrauchtEineNeueZustimmung() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen") {
            ladenScheitert = 1
            gateway
        }
        tippe("Mandat erteilen")
        bisGrund()
        text = "Ich ermächtige den neuen Verein."
        compose.mainClock.advanceTimeBy(1_500)
        tippe("Mandat erteilen")
        compose.bisText(text)
        zustimmung.assertIsOff()
        assertEquals(1, mandate)
    }

    /** Eine Seite von davor hat Status 200, bestaetigt aber nichts. */
    @Test
    fun eineHtmlSeiteBestaetigtKeinMandat() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen", Antwort(200, "<html>Wartung</html>", "text/html"))
        tippe("Mandat erteilen")
        bisGrund()
        assertEquals(0, server.rpcs("onboarding_abschliessen").size)
    }

    /** Dieselbe Seite statt `mein_onboarding` hiesse sonst "keine Person", und das Onboarding waere uebersprungen. */
    @Test
    fun eineHtmlSeiteUeberspringtDasOnboardingNicht() {
        beginne()
        fuelleMandat()
        server.rpc("mein_onboarding", Antwort(200, "<html>Wartung</html>", "text/html"))
        tippe("Mandat erteilen")
        bisGrund()
        assertEquals(0, server.rpcs("onboarding_abschliessen").size)
    }

    @Test
    fun drehenWaehrendDesLadensSendetNichtNochEinmal() {
        beginne()
        fuelleMandat()
        server.rpc("mandat_erteilen") {
            check(antwort.await(20, TimeUnit.SECONDS))
            erteilt()
        }
        tippe("Mandat erteilen")
        compose.bis("gesendet") { mandate == 1 }
        compose.activityRule.scenario.recreate()
        compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }
        tippe("Mandat erteilen")
        antwort.countDown()
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        assertEquals(1, mandate)
    }

    /** Die App sieht noch nach, als jemand "Abmelden" tippt. Kommt die Antwort vor dem Ende der Abmeldung, sendet sie nichts mehr. */
    @Test
    fun nachAbmeldenGehtKeinMandatMehrHinaus() {
        val logout = CountDownLatch(1)
        beginne()
        server.auth("logout") {
            check(logout.await(20, TimeUnit.SECONDS))
            Antwort.LEER
        }
        fuelleMandat()
        val vorher = server.rpcs("mein_onboarding").size
        ladenHaengt = true
        tippe("Mandat erteilen")
        compose.bis("sieht nach") { server.rpcs("mein_onboarding").size > vorher }
        tippe("Abmelden")
        compose.bis("Abmeldung unterwegs") { server.auths("logout").isNotEmpty() }
        // Drehen haelt die Abmeldung nicht auf.
        compose.activityRule.scenario.recreate()
        compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }
        antwort.countDown()
        val ende = System.currentTimeMillis() + 1_500
        compose.bis("abgewartet") { System.currentTimeMillis() > ende }
        assertEquals(0, mandate)
        logout.countDown()
        compose.bisText("Willkommen zurück auf dem Platz.")
    }

    @Test
    fun einTennisfehlerStehtNurAmFeld() {
        erledigt += "mandat"
        beginne()
        tippe("Weiter")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        tippe("Weiter")
        fuelle(Lk.FELD_LABEL, "99")
        tippe("Weiter")
        val saetze = { compose.onAllNodes(hasText(Lk.TEXT_BEREICH), useUnmergedTree = true).fetchSemanticsNodes().size }
        compose.bis("Fehler am Feld") { saetze() > 0 }
        compose.mainClock.advanceTimeBy(1_500)
        assertEquals(1, saetze())
        assertEquals(0, server.rpcs("person_aendern").size)
    }

    /** Die Datenbank lehnt denselben Wert ein zweites Mal ab: Ein neuer Versuch schickt nur, was noch fehlt. */
    @Test
    fun einwilligungenSchickenNurDenRest() {
        erledigt += "mandat"
        beginne("passwort", "stammdaten", "rechtliches", "mandat", "einwilligungen", "tennis")
        server.rpc("merkmal_setzen") { a ->
            val code = a.json["p_code"]!!.jsonPrimitive.content
            when {
                code in gesetzt -> Antwort.dbFehler("Für „Merkmal $code“ ist nur ein Wert vorgesehen.", code = "23514")
                code == "liste" && server.rpcs("merkmal_setzen").size == 2 -> gateway
                else -> Antwort.LEER.also { gesetzt += code }
            }
        }
        tippe("Weiter")
        compose.bisText(OnboardingLogik.FREIGESCHALTET_TITEL)
        tippe("Weiter")
        val schalter = listOf("Merkmal foto", "Merkmal liste").map { compose.onNode(hasText(it) and isToggleable()) }
        compose.bisText("Merkmal foto")
        schalter.forEach { it.performSemanticsAction(SemanticsActions.OnClick) }
        tippe("Weiter")
        bisGrund()
        schalter.forEach { it.assertIsOn() }
        nochmal("Weiter")
        compose.bis("Tennis") { compose.onAllNodes(hasContentDescription(Lk.FELD_LABEL)).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(
            listOf("foto", "liste", "liste"),
            server.rpcs("merkmal_setzen").map { it.json["p_code"]!!.jsonPrimitive.content },
        )
    }
}
