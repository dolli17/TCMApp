package de.tcmuckensturm.app.start

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.lifecycle.Lifecycle
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.theme.TcmTheme
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.status.SessionStatus
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Die Weiche auf dem Bildschirm: was StartAnsicht je nach Stand der Sitzung
 * zeigt - Anmeldung, kein Zugang, Onboarding, Tabs, Passwort setzen. Die
 * Sitzung ist echt, der Server nachgebaut.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1200dp-xxhdpi")
class StartAnsichtTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private var faden: CoroutineDispatcher = Dispatchers.Default
    private val test by lazy { Testsitzung(faden = faden) }

    @After
    fun schliessen() = test.schliessen()

    private fun zeige() {
        test.sonstLeer()
        setzeInhalt()
    }

    private fun setzeInhalt() = compose.runOnUiThread { compose.activity.setContent { StartAnsicht(test.sitzung) } }

    private fun drehen() {
        compose.activityRule.scenario.recreate()
        setzeInhalt()
        compose.waitForIdle()
    }

    private fun anmelden() {
        compose.bisText("Willkommen zurück auf dem Platz.")
        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        compose.onNodeWithContentDescription("Passwort").performTextInput("geheim123")
        compose.onNodeWithText("Anmelden").performClick()
    }

    private fun tab(titel: String) = compose.onNode(
        hasText(titel) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab),
        useUnmergedTree = false,
    )

    private fun tabDa(titel: String) =
        compose.onAllNodes(hasText(titel) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)).fetchSemanticsNodes().isNotEmpty()

    @Test
    fun ohneSitzungDieAnmeldung() {
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        assertEquals(StartZiel.Anmelden, test.sitzung.ziel.value)
        // Vor der Anmeldung fragt die App nichts aus der Datenbank.
        assertEquals(emptyList<String>(), test.server.gefragt)
    }

    @Test
    fun angemeldetDieTabs() {
        test.anmeldungGelingt()
        zeige()
        anmelden()
        compose.bis("Tabs") { tabDa("Start") }
        assertEquals(StartZiel.Tabs, test.sitzung.ziel.value)
        tab("Start").assertIsSelected()
        for (titel in listOf("Plätze", "Verein", "Konto", "Start")) {
            tab(titel).performClick()
            compose.bis("Tab $titel gewählt") {
                compose.onAllNodes(hasText(titel) and SemanticsMatcher.expectValue(SemanticsProperties.Selected, true))
                    .fetchSemanticsNodes().isNotEmpty()
            }
        }
        // Ohne Rolle im Verein gibt es keinen Tab Verwaltung.
        assertTrue(!tabDa("Verwaltung"))
    }

    /** ich() nennt den Vorstand: der fuenfte Tab erscheint. */
    @Test
    fun verwaltungFuerDenVorstand() {
        test.anmeldungGelingt()
        test.server.rpc(
            "ich",
            """{"zugang":true,"mitglied":false,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"},"rollen":["vorstand"],"volle_rechte":true}""",
        )
        zeige()
        anmelden()
        compose.bis("Tab Verwaltung") { tabDa("Verwaltung") }
        tab("Verwaltung").performClick()
        compose.bis("Verwaltung gewählt") {
            compose.onAllNodes(hasText("Verwaltung") and SemanticsMatcher.expectValue(SemanticsProperties.Selected, true))
                .fetchSemanticsNodes().isNotEmpty()
        }
    }

    private val keinMitglied = """{"zugang":true,"mitglied":false,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}"""

    /** ich() faellt beim Start aus, offen ist das Konto. Danach antwortet der Server wieder: kein Mitglied. */
    private fun ohneRechteGestartet() {
        test.anmeldungGelingt()
        test.server.rpc("ich", Antwort(500, """{"message":"kaputt"}"""))
        zeige()
        anmelden()
        compose.bis("Tabs") { tabDa("Start") }
        tab("Konto").performClick()
        compose.bisText("Abmelden")
        test.server.rpc("ich", keinMitglied)
    }

    /** Laedt eine Seite, die ich() ohnehin fragt, kennen danach alle die Antwort. Die Tabs bleiben, auch mit offenem Onboarding. */
    private fun holtDieRechteNach(titel: String) {
        ohneRechteGestartet()
        assertNull(test.sitzung.ich.value)
        tab(titel).performClick()
        compose.bis("Rechte") { test.sitzung.ich.value?.mitglied == false }
        assertEquals(StartZiel.Tabs, test.sitzung.ziel.value)
    }

    @Test
    fun dieStartseiteHoltDieRechteNach() = holtDieRechteNach("Start")

    @Test
    fun diePlaetzeHolenDieRechteNach() {
        ohneRechteGestartet()
        // Ohne Mitgliedschaft lehnt die Datenbank alles andere ab, und das schneller, als ich() antwortet.
        test.server.sonst = { Antwort.dbFehler("permission denied", code = "42501", status = 403) }
        val rechte = CountDownLatch(1)
        test.server.rpc("ich") {
            rechte.await(20, TimeUnit.SECONDS)
            Antwort(200, keinMitglied)
        }
        tab("Plätze").performClick()
        compose.bisText("Noch einmal")
        rechte.countDown()
        compose.bisText(NurMitglieder.BUCHEN)
    }

    @Test
    fun derVereinHoltDieRechteNach() {
        holtDieRechteNach("Verein")
        compose.bisText(NurMitglieder.GETRAENKE)
    }

    /** Zurueck in der App: auch auf einer Seite, die selbst nicht fragt, und nur, solange die Antwort fehlt. */
    @Test
    fun dieRueckkehrHoltDieRechteNach() {
        ohneRechteGestartet()
        val vorher = test.server.rpcs("ich").size
        repeat(2) {
            compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
            compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
            compose.bis("Rechte") { test.sitzung.ich.value?.mitglied == false }
        }
        assertEquals(vorher + 1, test.server.rpcs("ich").size)
    }

    @Test
    fun keinZugang() {
        test.anmeldungGelingt("""{"zugang":false,"mitglied":false,"grund":"gesperrt","onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        zeige()
        anmelden()
        compose.bisText("Kein Zugang mehr")
        compose.onNodeWithText("Der Verein hat deinen Zugang gesperrt.").assertIsDisplayed()
        // Lokal ohne Webadresse: der Knopf fuehrt zurueck zur Anmeldung.
        compose.onNodeWithText("Zur Anmeldung").performClick()
        compose.bisText("Willkommen zurück auf dem Platz.")
        assertEquals(StartZiel.Anmelden, test.sitzung.ziel.value)
    }

    /** Zurueck, waehrend die Weiche noch blendet: Dieselbe Anmeldung steht wieder da und laesst sich benutzen. */
    @Test
    fun vonKeinZugangSofortZurueck() {
        test.anmeldungGelingt("""{"zugang":false,"mitglied":false,"grund":"gesperrt","onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        compose.mainClock.autoAdvance = false
        anmelden()
        compose.bis("Kein Zugang") { test.sitzung.ziel.value is StartZiel.KeinZugang }
        compose.bis("blendet noch") {
            compose.mainClock.advanceTimeByFrame()
            compose.zeigt("Zur Anmeldung")
        }
        assertTrue("die Anmeldung ist noch da", compose.zeigt("Willkommen zurück auf dem Platz."))
        compose.onNodeWithText("Zur Anmeldung").performClick()
        compose.bis("Weiche") { test.sitzung.ziel.value == StartZiel.Anmelden }
        compose.mainClock.autoAdvance = true
        compose.bis("Anmelden ist frei") { anmeldenIstFrei() }
        assertTrue(!compose.zeigt("Zur Anmeldung"))

        // Auf derselben Seite noch einmal: Der Balken kommt wieder.
        val tor = CountDownLatch(1)
        test.server.auth("token") {
            tor.await()
            Antwort.sitzung()
        }
        try {
            compose.onNodeWithText("Anmelden").performClick()
            compose.bis("Knopf laedt") { knopfLaedt() }
        } finally {
            tor.countDown()
        }
    }

    /**
     * Die Rechte kommen kurz vor dem Balken: Er erscheint auch auf der Anmeldung nicht mehr, waehrend sie ausblendet.
     * Mit Balken bleibt er dagegen, bis die Seite weg ist.
     */
    private fun wechselNach(millis: Long, mitBalken: Boolean) {
        val tor = CountDownLatch(1)
        test.anmeldungGelingt()
        test.server.rpc("ich") {
            tor.await()
            Antwort(200, """{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        }
        try {
            zeige()
            compose.bisText("Willkommen zurück auf dem Platz.")
            compose.mainClock.autoAdvance = false
            anmelden()
            val tipp = compose.mainClock.currentTime
            compose.bis("Rechte angefragt") { test.server.rpcs("ich").isNotEmpty() }
            compose.mainClock.advanceTimeBy(millis)
            assertEquals(mitBalken, knopfLaedt())
            tor.countDown()
            compose.bis("Weiche") { test.sitzung.ziel.value == StartZiel.Tabs }
            var spaeteBilder = 0
            compose.bis("nur noch die Tabs") {
                compose.mainClock.advanceTimeByFrame()
                val seite = compose.zeigt("Willkommen zurück auf dem Platz.")
                if (seite) {
                    assertEquals("${compose.mainClock.currentTime - tipp} ms nach dem Tipp", mitBalken, knopfLaedt())
                    if (compose.mainClock.currentTime - tipp > 350) spaeteBilder++
                }
                !seite
            }
            assertTrue("die Seite blendete noch, als der Balken faellig war", spaeteBilder > 3)
        } finally {
            tor.countDown()
        }
    }

    @Test
    fun wechseltDieAnsichtVorDemBalkenErscheintErNicht() = wechselNach(200, mitBalken = false)

    @Test
    fun derBalkenBleibtBisDieAnsichtWechselt() = wechselNach(1_000, mitBalken = true)

    private fun knopfLaedt() = compose.onAllNodes(hasText("Anmelden") and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Lädt"))
        .fetchSemanticsNodes().isNotEmpty()

    private fun anmeldenIstFrei() = compose.onAllNodes(hasText("Anmelden") and isEnabled()).fetchSemanticsNodes().isNotEmpty()

    /** Die Abmeldung des Kontos ohne Zugang haengt noch. Meldet sich inzwischen ein anderes an, beendet sie dessen Sitzung nicht mit. */
    private fun spaeteAbmeldung(drehen: Boolean) {
        val tor = CountDownLatch(1)
        test.anmeldungGelingt("""{"zugang":false,"mitglied":false,"grund":"gesperrt","onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        test.server.auth("logout") {
            tor.await()
            Antwort.LEER
        }
        try {
            zeige()
            anmelden()
            compose.bisText("Kein Zugang mehr")
            compose.bis("Abmeldung unterwegs") { test.server.auths("logout").isNotEmpty() }
            compose.onNodeWithText("Zur Anmeldung").performClick()
            compose.bis("nur noch die Anmeldung") { !compose.zeigt("Zur Anmeldung") }

            test.anmeldungGelingt()
            test.server.auth("token") { Antwort.sitzung("at-2") }
            anmelden()
            if (drehen) drehen()
            compose.waitForIdle()
            assertTrue("wartet auf die Abmeldung", !anmeldenIstFrei())
            assertEquals(1, test.server.auths("token").size)
            tor.countDown()
            compose.bis("Tabs") { tabDa("Start") }
            assertEquals("at-2", test.client.auth.currentAccessTokenOrNull())
        } finally {
            tor.countDown()
        }
    }

    @Test
    fun dieAnmeldungWartetAufDieSpaeteAbmeldung() = spaeteAbmeldung(drehen = false)

    @Test
    fun auchNachDemDrehen() = spaeteAbmeldung(drehen = true)

    /** Die Sitzung ist schon wieder weg, bevor der Knopf vom Erfolg erfaehrt. */
    @Test
    fun abmeldungVorDemErfolg() {
        test.anmeldungGelingt()
        test.server.auth("token") { Antwort.sitzung("at-weg") }
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        // Unverzoegert: laeuft noch innerhalb von signInWith.
        val beendet = test.scope.launch(Dispatchers.Unconfined) {
            test.client.auth.sessionStatus.first { it is SessionStatus.Authenticated }
            test.client.auth.clearSession()
        }
        anmelden()
        compose.bis("Sitzung beendet") { beendet.isCompleted }
        compose.bis("Anmelden ist wieder frei") { test.sitzung.ziel.value == StartZiel.Anmelden && anmeldenIstFrei() }
    }

    /** Dasselbe gleich danach, und die Sitzung kommt und geht, bevor die Weiche sie ueberhaupt bemerkt. */
    @Test
    fun abmeldungVonDerWeicheUnbemerkt() = Executors.newSingleThreadExecutor().asCoroutineDispatcher().use { einFaden ->
        faden = einFaden
        test.anmeldungGelingt()
        zeige()
        compose.bis("Anmeldung steht") { compose.zeigt("Willkommen zurück auf dem Platz.") && test.sitzung.anmeldungBereit.value }
        val tor = CountDownLatch(1)
        einFaden.executor.execute { tor.await() }
        try {
            anmelden()
            compose.bis("angemeldet") { !test.sitzung.anmeldungBereit.value }
            runBlocking { test.client.auth.clearSession() }
        } finally {
            tor.countDown()
        }
        compose.bis("Anmelden ist wieder frei") { test.sitzung.ziel.value == StartZiel.Anmelden && anmeldenIstFrei() }
        assertEquals(emptyList<String>(), test.server.gefragt)
    }

    @Test
    fun offenesOnboarding() {
        test.anmeldungGelingt("""{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        // Ohne Antwort mit Person verliesse das Onboarding sich gleich wieder (wie beim Kiosk).
        test.server.rpc("mein_onboarding", """{"person_id":"m1","schritte":[{"schluessel":"passwort","pflicht":true,"erledigt":false}]}""")
        zeige()
        anmelden()
        compose.bis("Onboarding") { test.sitzung.ziel.value == StartZiel.Onboarding && !compose.zeigt("Willkommen zurück auf dem Platz.") }
        assertTrue(!tabDa("Start"))
        // Das Onboarding liest seinen Stand selbst.
        compose.bis("Onboarding fragt den Server") { test.server.gefragt.any { it != "ich" } }
    }

    /** Auch ohne Drehen baut Android die Seite neu auf, etwa wenn das Handy abends auf dunkel wechselt. */
    @Test
    fun drehenBehaeltDieEingabenImOnboarding() {
        test.anmeldungGelingt("""{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":true,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        test.server.rpc("mein_onboarding", """{"person_id":"m1","schritte":[{"schluessel":"stammdaten","pflicht":true,"erledigt":false}]}""")
        test.server.rpc("mein_profil", """{"id":"m1","vorname":"Max","nachname":"Muster"}""")
        zeige()
        anmelden()
        compose.bisText("Max")
        compose.onNodeWithContentDescription("Vorname").performTextReplacement("Maximilian")
        drehen()
        compose.bisText("Weiter")
        assertTrue(compose.zeigt("Maximilian"))
    }

    /** Der Link aus der E-Mail legt "Passwort setzen" ueber alles andere. */
    @Test
    fun passwortLink() {
        test.server.rpc("ich", """{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        test.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        test.server.auth("user") { Antwort(200, Antwort.nutzer("erika@tcm.local")) }
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        assertTrue(test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery"))
        compose.bis("Passwort setzen") { felderDa() }
        compose.onNodeWithContentDescription("Passwort wiederholen").assertIsDisplayed()
    }

    /** Wer beim Speichern zum Passwortmanager wechselt, sieht den Haken nicht. Dann sagt es die Seite, auf der es weitergeht. */
    @Test
    fun imHintergrundGespeichertesPasswort() {
        val tor = CountDownLatch(1)
        test.anmeldungGelingt()
        test.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        test.server.auth("user") {
            if (it.methode == "PUT") tor.await()
            Antwort(200, Antwort.nutzer("erika@tcm.local"))
        }
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery")
        compose.bis("Felder") { felderDa() }
        compose.onNodeWithContentDescription("Neues Passwort").performTextInput("neues-passwort")
        compose.onNodeWithContentDescription("Passwort wiederholen").performTextInput("neues-passwort")
        compose.onNode(hasText("Passwort festlegen") and hasClickAction()).performClick()
        compose.bis("Speichern unterwegs") { test.server.auths("user").any { it.methode == "PUT" } }
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
        assertTrue("Zurück wartet auf die Antwort", felderDa())

        compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        tor.countDown()
        compose.bis("gespeichert") { test.sitzung.meldung.value != null }
        compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        compose.bisText(PasswortTexte.GESPEICHERT)
        compose.bis("Tabs") { tabDa("Start") }
        compose.mainClock.advanceTimeBy(4_000) // So lange steht sie da (SnackbarDuration.Short).
        compose.bis("die Meldung geht wieder") { !compose.zeigt(PasswortTexte.GESPEICHERT) }
    }

    /** Auch was schon dasteht, gehoert nicht ueber den neuen Link. */
    @Test
    fun neuerLinkNimmtDieLeisteMit() {
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        test.sitzung.melden(Hinweis(ok = true, PasswortTexte.GESPEICHERT))
        compose.bisText(PasswortTexte.GESPEICHERT)
        test.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=neu&type=recovery")
        compose.bis("Felder") { felderDa() }
        compose.onNodeWithText(PasswortTexte.GESPEICHERT).assertDoesNotExist()
    }

    /** Ein neuer Link raeumt auf: weder die Seite "Passwort vergessen" noch die Eingaben des alten bleiben stehen. */
    @Test
    fun neuerLinkBeginntVonVorn() {
        test.anmeldungGelingt()
        test.server.auth("verify") { Antwort.authFehler(403, "otp_expired", "Email link is invalid or has expired") }
        zeige()
        compose.bisText("Willkommen zurück auf dem Platz.")
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=alt&type=recovery")
        compose.bisText("Neuen Link anfordern")
        compose.onNodeWithText("Neuen Link anfordern").performClick()
        compose.bisText(PasswortTexte.VERGESSEN_TITEL)

        test.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=neu&type=recovery")
        compose.bis("Felder") { felderDa() }
        compose.onNodeWithContentDescription("Neues Passwort").performTextInput("neues-passwort")

        // Derselbe Link noch einmal: Jetzt ist jemand angemeldet, und die App fragt erst.
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=neu&type=recovery")
        compose.bisText("Fortfahren")
        compose.onNodeWithText("Fortfahren").performClick()
        compose.bis("Felder") { felderDa() }
        assertEquals("", neuesPasswort())
    }

    /** Beim Lesen der E-Mail beendet Android die App. Der neue Link trifft auf ihren gespeicherten Zustand, aber auf eine neue Sitzung. */
    @Test
    fun neuerLinkBeginntAuchNachProzessendeVonVorn() {
        var prozess = test
        val wieder = StateRestorationTester(compose)
        test.server.auth("verify") { Antwort.authFehler(403, "otp_expired", "Email link is invalid or has expired") }
        test.server.auth("recover") { Antwort(200, "{}") }
        wieder.setContent { StartAnsicht(remember { prozess.sitzung }) }
        compose.bisText("Willkommen zurück auf dem Platz.")
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=alt&type=recovery")
        compose.bisText("Neuen Link anfordern")
        compose.onNodeWithText("Neuen Link anfordern").performClick()
        compose.bisText(PasswortTexte.VERGESSEN_TITEL)
        compose.onNodeWithContentDescription("E-Mail").performTextInput("erika@tcm.local")
        compose.onNodeWithText("Link anfordern").performClick()
        compose.bisText(PasswortTexte.POSTFACH_TITEL)

        prozess = Testsitzung()
        try {
            prozess.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
            prozess.server.rpc("ich", """{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
            wieder.emulateSavedInstanceStateRestore()
            prozess.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=neu&type=recovery")
            compose.bis("eingelöst") { prozess.sitzung.passwort.value is PasswortZustand.Bereit }
            compose.waitForIdle()
            assertTrue("die alte Postfach-Seite ist weg", !compose.zeigt(PasswortTexte.POSTFACH_TITEL))
            compose.bis("Felder") { felderDa() }
            assertEquals("", neuesPasswort())
        } finally {
            prozess.schliessen()
        }
    }

    /** Dieselbe Sitzung, derselbe Link: Die Eingaben bleiben. */
    @Test
    fun drehenBehaeltDieEingabenZumLink() {
        test.anmeldungGelingt()
        test.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        zeige()
        test.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery")
        compose.bis("Felder") { felderDa() }
        compose.onNodeWithContentDescription("Neues Passwort").performTextInput("neues-passwort")
        val vorher = neuesPasswort()
        drehen()
        compose.bis("Felder") { felderDa() }
        assertEquals(vorher, neuesPasswort())
        assertEquals("neues-passwort".length, vorher.length)
    }

    private fun neuesPasswort() = compose.onNodeWithContentDescription("Neues Passwort").fetchSemanticsNode().config[SemanticsProperties.InputText].text

    private fun felderDa() = compose.onAllNodes(hasContentDescription("Neues Passwort")).fetchSemanticsNodes().isNotEmpty()

    @Test
    fun konfigurationFehlt() {
        var fehler by androidx.compose.runtime.mutableStateOf<Throwable?>(Umgebung.Fehler.Fehlt("SUPABASE_URL"))
        compose.setContent { TcmTheme(dunkel = false) { KonfigurationFehlt(fehler) } }
        compose.onNodeWithText("Konfiguration fehlt").assertIsDisplayed()
        compose.onNodeWithText("In der Build-Konfiguration fehlt SUPABASE_URL.").assertIsDisplayed()
        fehler = Umgebung.Fehler.Ungueltig("SITE_URL")
        compose.onNodeWithText("SITE_URL in der Build-Konfiguration ist keine gültige Adresse.").assertIsDisplayed()
        fehler = null
        compose.onNodeWithText("Die Umgebung ließ sich nicht lesen.").assertIsDisplayed()
    }
}
