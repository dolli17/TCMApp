package de.tcmuckensturm.app.bildschirme.anmeldung

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.keinzugang.KeinZugangInhalt
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.start.PasswortZustand
import de.tcmuckensturm.app.start.Testsitzung
import de.tcmuckensturm.app.start.bis
import de.tcmuckensturm.app.start.bisText
import de.tcmuckensturm.app.start.zeigt
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Anmeldefehler
import de.tcmuckensturm.kern.ZugangsGrund
import java.util.concurrent.CountDownLatch
import kotlinx.coroutines.awaitCancellation
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Die Anmeldeseiten bedient: Felder, "Anzeigen" am Passwort, Knoepfe und
 * Verweise - erst ohne Sitzung (nur die Ansicht), dann der ganze Bildschirm
 * mit Sitzung gegen nachgebaute Antworten von Supabase Auth.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1200dp-xxhdpi")
class AnmeldungTest {
    @get:Rule val compose = createComposeRule()

    private val geoeffnet = mutableListOf<String>()
    private val links = object : UriHandler {
        override fun openUri(uri: String) {
            geoeffnet += uri
        }
    }
    private var test: Testsitzung? = null

    @After
    fun schliessen() {
        test?.schliessen()
    }

    private fun zeige(inhalt: @Composable () -> Unit) {
        compose.setContent {
            TcmTheme(dunkel = false) { CompositionLocalProvider(LocalUriHandler provides links) { inhalt() } }
        }
    }

    // ---- Anmelden: die Ansicht ----------------------------------------------------

    @Test
    fun anmeldenFelderUndKnoepfe() {
        val email = TextFieldState()
        val passwort = TextFieldState()
        var angemeldet = 0
        var vergessen = 0
        zeige {
            AnmeldenInhalt(email, passwort, Knopfvorgang(), antrag = "https://tcm.test/antrag",
                beimVergessen = { vergessen++ }, beimAnmelden = { angemeldet++ })
        }
        compose.onNodeWithContentDescription("TC Muckensturm").assertIsDisplayed()
        compose.onNodeWithText("Willkommen zurück auf dem Platz.").assertIsDisplayed()

        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        compose.onNodeWithContentDescription("Passwort").performTextInput("geheim123")
        assertEquals("max@tcm.local", email.text.toString())
        assertEquals("geheim123", passwort.text.toString())

        compose.onNodeWithText("Anmelden").performClick()
        assertEquals(1, angemeldet)
        // "Los" auf der Tastatur im Passwortfeld meldet ebenfalls an.
        compose.onNodeWithContentDescription("Passwort").performImeAction()
        assertEquals(2, angemeldet)
        compose.onNodeWithText("Passwort vergessen?").performClick()
        assertEquals(1, vergessen)

        compose.onNodeWithText("Noch kein Mitglied?").assertIsDisplayed()
        compose.onNodeWithText("Antrag stellen").performClick()
        assertEquals(listOf("https://tcm.test/antrag"), geoeffnet)
    }

    /** Ein gehaltenes Enter schickt einmal ab. Scheitert das, versucht es die Wiederholung der Taste nicht gleich wieder. */
    @Test
    fun gehaltenesEnterSchicktEinmalAb() {
        val vorgang = Knopfvorgang()
        var versuche = 0
        zeige {
            AnmeldenInhalt(TextFieldState(), TextFieldState(), vorgang, antrag = null, beimVergessen = {}, beimAnmelden = {
                vorgang.starten { versuche++; Knopffehler("Falsch.") }
            })
        }
        val feld = compose.onNodeWithContentDescription("Passwort")
        feld.performClick()
        feld.performKeyInput {
            keyDown(Key.Enter)
            advanceEventTime(2_000)
            keyUp(Key.Enter)
        }
        compose.waitForIdle()
        assertEquals(1, versuche)
        feld.performKeyInput { pressKey(Key.Enter) }
        compose.waitForIdle()
        assertEquals(2, versuche)
    }

    /** "Anzeigen" am Passwortfeld sagt TalkBack seinen Zustand und wechselt die Beschriftung. */
    @Test
    fun passwortAnzeigen() {
        zeige {
            AnmeldenInhalt(TextFieldState(), TextFieldState("geheim123"), Knopfvorgang(), antrag = null, beimVergessen = {}, beimAnmelden = {})
        }
        fun zustand(wert: String) = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, wert)
        // Das Auge rechts im Feld (wie in iOS); TalkBack hoert Name und Zustand.
        compose.onNodeWithContentDescription("Passwort anzeigen").assertIsDisplayed().assert(zustand("Aus"))
        compose.onNodeWithContentDescription("Passwort anzeigen").performClick()
        compose.onNodeWithContentDescription("Passwort anzeigen").assert(zustand("Ein"))
        compose.onNodeWithContentDescription("Passwort anzeigen").performClick()
        compose.onNodeWithContentDescription("Passwort anzeigen").assert(zustand("Aus"))
        // Die Beschriftung steht im Feld, nicht als Kicker darueber.
        compose.onNodeWithText("PASSWORT").assertDoesNotExist()
        // Ohne Webadresse (lokal) gibt es keine Zeile zum Mitgliedsantrag.
        compose.onNodeWithText("Antrag stellen").assertDoesNotExist()
    }

    @Test
    fun anmeldenFehlerUndLaufend() {
        val vorgang = Knopfvorgang(Knopfstand.Gescheitert(Knopffehler(Anmeldefehler.ANMELDEDATEN_FALSCH)))
        var angemeldet = 0
        zeige { AnmeldenInhalt(TextFieldState(), TextFieldState(), vorgang, null, {}, { angemeldet++ }) }
        compose.onNodeWithText(Anmeldefehler.ANMELDEDATEN_FALSCH).assertIsDisplayed()
        compose.runOnUiThread { vorgang.starten { awaitCancellation() } }
        compose.onNodeWithText("Anmelden").assertIsDisplayed().performClick()
        assertEquals(0, angemeldet)
    }

    // ---- Passwort vergessen: die Ansicht --------------------------------------------

    @Test
    fun passwortVergessenAnsicht() {
        val email = TextFieldState()
        var gesendetAn by mutableStateOf<String?>(null)
        var feldfehler by mutableStateOf<String?>(null)
        val vorgang = Knopfvorgang()
        var abgesendet = 0
        var zurueck = 0
        zeige { PasswortVergessenInhalt(email, gesendetAn, feldfehler, vorgang, zurueck = { zurueck++ }, absenden = { abgesendet++ }) }

        compose.onNodeWithText(PasswortTexte.VERGESSEN_TITEL).assertIsDisplayed()
        compose.onNodeWithText(PasswortTexte.VERGESSEN_UNTERZEILE).assertIsDisplayed()
        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        assertEquals("max@tcm.local", email.text.toString())
        compose.onNodeWithText("Link anfordern").performClick()
        compose.onNodeWithContentDescription("E-Mail").performImeAction()
        assertEquals(2, abgesendet)
        compose.onNodeWithContentDescription("Zurück").performClick()
        assertEquals(1, zurueck)

        // Danach die Seite "Schau in dein Postfach" - dieselbe, ob es die Adresse gibt oder nicht.
        gesendetAn = "max@tcm.local"
        compose.onNodeWithText(PasswortTexte.POSTFACH_TITEL).assertIsDisplayed()
        compose.onNodeWithText("max@tcm.local", substring = true).assertIsDisplayed()
        compose.onNodeWithText(PasswortTexte.SPAM, substring = true).assertIsDisplayed()
        compose.onNodeWithText("Zurück zur Anmeldung").performClick()
        assertEquals(2, zurueck)
        gesendetAn = null
        feldfehler = PasswortTexte.EMAIL_UNGUELTIG
        compose.onNodeWithText(PasswortTexte.EMAIL_UNGUELTIG).assertIsDisplayed()
        compose.runOnUiThread { vorgang.starten { awaitCancellation() } }
        compose.onNodeWithText("Link anfordern").assertIsDisplayed().performClick()
        assertEquals(2, abgesendet)
    }

    /** Scrollt die Leiste mit und ist der Knopf nicht zu sehen, steht der Fehler unten auf der Seite, bis man es noch einmal versucht. */
    @Test
    fun fehlerAmVerdecktenKnopfMeldetDieSeite() {
        val vorgaenge = listOf(Knopfvorgang(), Knopfvorgang())
        var festlegen by mutableStateOf(false)
        zeige {
            Box(Modifier.height(130.dp)) {
                if (festlegen) {
                    PasswortSetzenInhalt(PasswortZustand.Bereit("max@tcm.local", "m1"), TextFieldState(), TextFieldState(), null, vorgaenge[1], {}, {}, {}, {})
                } else {
                    PasswortVergessenInhalt(TextFieldState(), null, null, vorgaenge[0], zurueck = {}, absenden = {})
                }
            }
        }
        fun zuSehen() = compose.onAllNodesWithText(PasswortTexte.LINK_OFFEN).fetchSemanticsNodes().count { it.boundsInRoot.height > 0f }
        for ((i, vorgang) in vorgaenge.withIndex()) {
            festlegen = i == 1
            compose.waitForIdle()
            compose.runOnUiThread { vorgang.starten { Knopffehler(PasswortTexte.LINK_OFFEN) } }
            compose.bis("Meldung auf Seite $i") { zuSehen() == 1 }
            compose.runOnUiThread { vorgang.starten { awaitCancellation() } }
            compose.bis("Meldung ist weg") { zuSehen() == 0 }
        }
    }

    // ---- Kein Zugang ------------------------------------------------------------------

    @Test
    fun keinZugangMitUndOhneKontakt() {
        var kontakt by mutableStateOf<String?>("https://tcm.test/impressum#kontakt")
        var zurAnmeldung = 0
        zeige { KeinZugangInhalt(ZugangsGrund.GESPERRT, kontakt) { zurAnmeldung++ } }
        compose.onNodeWithText("Kein Zugang mehr").assertIsDisplayed()
        compose.onNodeWithText("Der Verein hat deinen Zugang gesperrt.").assertIsDisplayed()
        compose.onNodeWithText("Vorstand kontaktieren").performClick()
        assertEquals(listOf("https://tcm.test/impressum#kontakt"), geoeffnet)
        compose.onNodeWithText("Mit einem anderen Konto anmelden").performClick()
        assertEquals(1, zurAnmeldung)

        // Ohne Webadresse (lokal) fuehrt der Hauptknopf zur Anmeldung.
        kontakt = null
        compose.onNodeWithText("Vorstand kontaktieren").assertDoesNotExist()
        compose.onNodeWithText("Zur Anmeldung").performClick()
        assertEquals(2, zurAnmeldung)
    }

    // ---- Mit Sitzung ------------------------------------------------------------------

    private fun bildschirm(): Testsitzung {
        val t = Testsitzung().also { test = it }
        zeige { CompositionLocalProvider(LocalSitzung provides t.sitzung) { AnmeldenBildschirm() } }
        return t
    }

    private fun anmelden(email: String, passwort: String) {
        compose.onNodeWithContentDescription("E-Mail").performTextInput(email)
        compose.onNodeWithContentDescription("Passwort").performTextInput(passwort)
        compose.onNodeWithText("Anmelden").performClick()
    }

    @Test
    fun falscheAnmeldedaten() {
        val t = bildschirm()
        t.server.auth("token") { Antwort.authFehler(400, "invalid_credentials", "Invalid login credentials") }
        anmelden(" max@tcm.local ", "falsch")
        compose.bisText(Anmeldefehler.ANMELDEDATEN_FALSCH)
        val anfrage = t.server.auths("token").single()
        assertEquals("\"max@tcm.local\"", anfrage.json["email"].toString())
        assertEquals("\"falsch\"", anfrage.json["password"].toString())
        // Der Knopf ist wieder frei; ein zweiter Versuch ohne Netz nennt die Verbindung.
        t.server.ohneNetz = true
        compose.onNodeWithText("Anmelden").performClick()
        compose.bisText(Anmeldefehler.VERBINDUNG)
        compose.onNodeWithText(Anmeldefehler.ANMELDEDATEN_FALSCH).assertDoesNotExist()
    }

    @Test
    fun erfolgreicheAnmeldungZeigtKeinenFehler() {
        val t = bildschirm()
        t.anmeldungGelingt()
        anmelden("max@tcm.local", "geheim123")
        compose.bis("angemeldet") { t.server.rpcs("ich").isNotEmpty() }
        compose.bis("Knopf wieder frei") { compose.onAllNodes(hasText("Anmelden")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText(Anmeldefehler.ANMELDEDATEN_FALSCH).assertDoesNotExist()
    }

    /** Auth hat sofort geantwortet, ich() noch nicht: Der gesperrte Knopf zeigt trotzdem, dass etwas laeuft. */
    @Test
    fun nachDerAnmeldungLaedtDerKnopfBisDieRechteDaSind() {
        val t = bildschirm()
        t.anmeldungGelingt()
        val tor = CountDownLatch(1)
        t.server.rpc("ich") {
            tor.await()
            Antwort(200, """{"zugang":true,"mitglied":false,"grund":null,"onboarding_offen":false,"person":{"id":"m1","vorname":"Max","nachname":"Muster"}}""")
        }
        val laedt = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Lädt")
        try {
            compose.bis("Anmeldung steht") { t.sitzung.anmeldungBereit.value }
            // Die Uhr steht: Fuer den Knopf ist die Anmeldung sofort durch, lange vor dem Balken.
            compose.mainClock.autoAdvance = false
            anmelden("max@tcm.local", "geheim123")
            compose.bis("angemeldet, Rechte angefragt") { !t.sitzung.anmeldungBereit.value && t.server.rpcs("ich").isNotEmpty() }
            compose.onNodeWithText("Anmelden").assert(laedt.not())
            compose.mainClock.advanceTimeBy(400)
            compose.onNodeWithText("Anmelden").assert(laedt).assertIsNotEnabled()
        } finally {
            tor.countDown()
        }
    }

    /** Scheitert die Anmeldung, waehrend "Passwort vergessen?" offen ist, meldet sie sich nach der Rueckkehr nicht mehr. */
    @Test
    fun verlasseneAnmeldungMeldetSichNichtMehr() {
        val t = bildschirm()
        val tor = CountDownLatch(1)
        t.server.auth("token") {
            tor.await()
            Antwort.authFehler(400, "invalid_credentials", "Invalid login credentials")
        }
        anmelden("max@tcm.local", "falsch")
        compose.onNodeWithText("Passwort vergessen?").performClick()
        // Danach geht noch eine ganze Anfrage hin und her; bis dahin ist die Antwort auf die Anmeldung da.
        tor.countDown()
        t.server.auth("recover") { Antwort(200, "{}") }
        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        compose.onNodeWithText("Link anfordern").performClick()
        compose.bisText(PasswortTexte.POSTFACH_TITEL)
        compose.onNodeWithText("Zurück zur Anmeldung").performClick()
        compose.onNodeWithText("Anmelden").assertIsEnabled()
        compose.onNodeWithText(Anmeldefehler.ANMELDEDATEN_FALSCH).assertDoesNotExist()
    }

    /** Das Postfach nennt die Adresse, an die der Link ging, nicht was inzwischen im Feld steht. */
    @Test
    fun postfachNenntDieAdresseDesVersuchs() {
        val t = bildschirm()
        val tor = CountDownLatch(1)
        t.server.auth("recover") {
            tor.await()
            Antwort(200, "{}")
        }
        compose.onNodeWithText("Passwort vergessen?").performClick()
        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        compose.onNodeWithText("Link anfordern").performClick()
        compose.onNodeWithContentDescription("E-Mail").performTextReplacement("erika@tcm.local")
        tor.countDown()
        compose.bisText(PasswortTexte.POSTFACH_TITEL)
        compose.onNodeWithText("max@tcm.local", substring = true).assertIsDisplayed()
        assertEquals("\"max@tcm.local\"", t.server.auths("recover").single().json["email"].toString())
        // Zurueck im Formular steht, was zuletzt getippt wurde.
        compose.onNodeWithText("Noch einmal").performClick()
        compose.onNodeWithText("erika@tcm.local").assertIsDisplayed()
    }

    /** "Passwort vergessen?" liegt ueber der Anmeldung: Link anfordern, Meldung lesen, zurueck. */
    @Test
    fun passwortVergessenMitSitzung() {
        val t = bildschirm()
        t.server.auth("recover") { Antwort(200, "{}") }
        compose.onNodeWithText("Passwort vergessen?").performClick()
        compose.onNodeWithText(PasswortTexte.VERGESSEN_TITEL).assertIsDisplayed()

        compose.onNodeWithContentDescription("E-Mail").performTextInput("max@tcm.local")
        compose.onNodeWithText("Link anfordern").performClick()
        compose.bisText(PasswortTexte.POSTFACH_TITEL)
        val anfrage = t.server.auths("recover").single()
        assertEquals("\"max@tcm.local\"", anfrage.json["email"].toString())
        assertEquals("tcmlokal://passwort-setzen", anfrage.abfrage["redirect_to"])

        // "Noch einmal" fuehrt zurueck ins Formular; eine Stoerung steht dann dort.
        compose.onNodeWithText("Noch einmal").performClick()
        t.server.ohneNetz = true
        compose.onNodeWithText("Link anfordern").performClick()
        compose.bisText(PasswortTexte.LINK_OFFEN)
        compose.onNodeWithText(PasswortTexte.POSTFACH_TITEL).assertDoesNotExist()
        t.server.ohneNetz = false
        compose.onNodeWithText("Link anfordern").performClick()
        compose.bisText(PasswortTexte.POSTFACH_TITEL)

        compose.onNodeWithText("Zurück zur Anmeldung").performClick()
        compose.onNodeWithText("Willkommen zurück auf dem Platz.").assertIsDisplayed()
    }

    /** Ein Link aus der E-Mail ist geoeffnet, die Felder sind da. */
    private fun passwortFestlegen(): Testsitzung {
        val t = Testsitzung().also { test = it }
        t.anmeldungGelingt()
        t.server.auth("verify") { Antwort.sitzung("at-link", "erika@tcm.local") }
        zeige {
            val zustand by t.sitzung.passwort.collectAsState()
            val runde by t.sitzung.linkRunde.collectAsState()
            CompositionLocalProvider(LocalSitzung provides t.sitzung) { zustand?.let { key(runde) { PasswortSetzenBildschirm(it) } } }
        }
        t.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=abc123&type=recovery")
        compose.bis("Felder") { compose.onAllNodes(hasContentDescription("Neues Passwort")).fetchSemanticsNodes().isNotEmpty() }
        return t
    }

    /** "Zu kurz" gilt weiter, wenn sich nur die Wiederholung aendert. "Stimmt nicht ueberein" haengt an beiden Feldern. */
    @Test
    fun feldfehlerGehtErstMitSeinemFeld() {
        passwortFestlegen()
        val erstes = compose.onNodeWithContentDescription("Neues Passwort")
        val zweites = compose.onNodeWithContentDescription("Passwort wiederholen")
        val knopf = compose.onNode(hasText("Passwort festlegen") and hasClickAction())
        erstes.performTextInput("kurz")
        knopf.performClick()
        compose.bisText(PasswortTexte.ZU_KURZ)
        zweites.performTextInput("kurz")
        compose.waitForIdle()
        compose.onNodeWithText(PasswortTexte.ZU_KURZ).assertExists()
        erstes.performTextReplacement("neues-passwort")
        compose.bis("zu kurz ist weg") { !compose.zeigt(PasswortTexte.ZU_KURZ) }

        for ((feld, text) in listOf(zweites to "neues-passwor", erstes to "neues-passwort-2")) {
            knopf.performClick()
            compose.bisText(PasswortTexte.UNGLEICH)
            feld.performTextReplacement(text)
            compose.bis("ungleich ist weg") { !compose.zeigt(PasswortTexte.UNGLEICH) }
        }
    }

    /** Ohne Antwort ist offen, ob das Passwort schon gilt. Wer weitertippt, hat den Grund gelesen. */
    @Test
    fun passwortFestlegenMitSitzung() {
        val t = passwortFestlegen()
        val knopf = compose.onNode(hasText("Passwort festlegen") and hasClickAction())
        compose.onNodeWithContentDescription("Neues Passwort").performTextInput("neues-passwort")
        compose.onNodeWithContentDescription("Passwort wiederholen").performTextInput("neues-passwort")

        t.server.auth("user") { Antwort(503, "Service Unavailable") }
        knopf.performClick()
        compose.bisText(PasswortTexte.PASSWORT_OFFEN)
        compose.mainClock.advanceTimeBy(1_000)
        knopf.assertIsDisplayed()
        compose.onNodeWithContentDescription("Passwort wiederholen").performTextInput("x")
        compose.bis("Grund ist weg") { !compose.zeigt(PasswortTexte.PASSWORT_OFFEN) }
        compose.onNodeWithContentDescription("Passwort wiederholen").performTextReplacement("neues-passwort")

        t.server.auth("user") { Antwort(200, Antwort.nutzer("erika@tcm.local")) }
        knopf.performClick()
        compose.bis("Seite schliesst") { t.sitzung.passwort.value == null }
        assertEquals(2, t.server.auths("user").count { it.methode == "PUT" })
    }

    /** Haelt die Antwort an, bis der Balken da ist. Danach steht das Ergebnis am Knopf, und die Uhr steht still. */
    private fun festlegenBisZumErgebnis(t: Testsitzung, antwort: Antwort): SemanticsNodeInteraction {
        val tor = CountDownLatch(1)
        t.server.auth("user") {
            tor.await()
            antwort
        }
        compose.onNodeWithContentDescription("Neues Passwort").performTextInput("neues-passwort")
        compose.onNodeWithContentDescription("Passwort wiederholen").performTextInput("neues-passwort")
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        val knopf = compose.onNode(hasText("Passwort festlegen") and hasClickAction())
        fun laedt() = knopf.fetchSemanticsNode().config.contains(SemanticsProperties.StateDescription)
        knopf.performClick()
        compose.bis("Balken") { compose.mainClock.advanceTimeByFrame(); laedt() }
        tor.countDown()
        compose.bis("Ergebnis") { compose.mainClock.advanceTimeByFrame(); !laedt() }
        return knopf
    }

    /** Der Server hat das Passwort vielleicht schon. Ein Tipp, bevor der Grund dasteht, schickt es nicht noch einmal. */
    @Test
    fun ungeduldigerTippLegtDasPasswortNichtNochmalFest() {
        val t = passwortFestlegen()
        val knopf = festlegenBisZumErgebnis(t, Antwort(503, "Service Unavailable"))
        knopf.performSemanticsAction(SemanticsActions.OnClick)
        compose.mainClock.autoAdvance = true
        compose.bisText(PasswortTexte.PASSWORT_OFFEN)
        compose.mainClock.advanceTimeBy(1_000)
        knopf.assertIsEnabled()
        assertEquals(1, t.server.auths("user").count { it.methode == "PUT" })
    }

    /** Mitten im Haken kommt der naechste Link: Er bleibt offen, und ueber ihm steht nichts vom alten. */
    @Test
    fun neuerLinkWaehrendDesHakens() {
        val t = passwortFestlegen()
        festlegenBisZumErgebnis(t, Antwort(200, Antwort.nutzer("erika@tcm.local")))
        assertNotNull(t.sitzung.passwort.value)
        t.sitzung.linkOeffnen("tcmlokal://passwort-setzen?token_hash=def456&type=recovery")
        compose.mainClock.autoAdvance = true
        compose.waitForIdle()
        assertNull(t.sitzung.meldung.value)
        assertNotNull("der neue bleibt offen", t.sitzung.passwort.value)
    }
}
