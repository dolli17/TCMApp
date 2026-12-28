package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.click
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.performClick
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.ArbeitsdienstEintrag
import androidx.compose.runtime.remember
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.daten.Anmeldung
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import androidx.compose.ui.test.onRoot
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.VeranstaltungDetail
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Bildschirmfotos des Tabs Verein mit Beispieldaten, ohne Netz und ohne Geraet
 * (wie BildschirmfotoTest). Gezeichnet werden die zustandslosen Seiten
 * (GetraenkeSeite, ZuletztSeite, VeranstaltungenSeite, ArbeitsdienstSeite,
 * VeranstaltungSeite); die PNGs nach
 * apps/android/docs schreibt `./gradlew :app:recordRoborazziLokalDebug`.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class VereinBildschirmfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    // ---- Getraenke ----

    @Composable
    private fun Getraenke(korb: Map<String, Int>, meldung: Hinweis? = null) = GetraenkeSeite(
        stand = GetraenkeStand(
            inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen),
            laedt = false,
            meldung = meldung,
        ),
        korb = korb,
        jetzt = Beispiele.jetzt,
        kopf = { VereinKopf(VereinReiter.GETRAENKE, Beispiele.name, {}) { GlockeKnopf(2) {} } },
        aktionen = GetraenkeAktionen(),
    )

    @Test
    fun getraenkeHell() = foto("verein-getraenke-hell", dunkel = false) { Getraenke(mapOf("bier" to 2, "apfelschorle" to 1)) }

    @Test
    fun getraenkeDunkel() = foto("verein-getraenke-dunkel", dunkel = true) { Getraenke(mapOf("bier" to 2, "apfelschorle" to 1)) }

    /** "Zuletzt" hinter "Dein Monat", mit der Meldung nach dem Eintragen. */
    @Test
    fun getraenkeZuletzt() = foto("verein-getraenke-zuletzt", dunkel = false) {
        ZuletztSeite(
            stand = GetraenkeStand(
                inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen),
                laedt = false,
                meldung = Hinweis(true, "Eingetragen: 2× Bier, 1× Apfelschorle."),
            ),
            jetzt = Beispiele.jetzt,
            zurueck = {},
            aktionen = GetraenkeAktionen(),
        )
    }

    @Test
    fun getraenkeZuletztDunkel() = foto("verein-getraenke-zuletzt-dunkel", dunkel = true) {
        ZuletztSeite(
            stand = GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen), laedt = false),
            jetzt = Beispiele.jetzt,
            zurueck = {},
            aktionen = GetraenkeAktionen(),
        )
    }

    /** Auf "Zuletzt": Zuruecknehmen nur im Stornofenster; ein Ladefehler zeigt "Noch einmal" statt eines Ladekreises. */
    @Test
    fun zuletztBedienen() {
        val zurueck = mutableListOf<String>()
        var nachgeladen = 0
        var stand by mutableStateOf(
            GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen), laedt = false),
        )
        compose.setContent {
            TcmTheme(dunkel = false) {
                ZuletztSeite(
                    stand = stand,
                    jetzt = Beispiele.jetzt,
                    zurueck = {},
                    aktionen = GetraenkeAktionen(zuruecknehmen = { zurueck += it }, nachladen = { nachgeladen++ }),
                )
            }
        }
        // k3 ist 8 Minuten alt, k1 acht Tage, k2 schon zurueckgenommen: nur k3 laesst sich zuruecknehmen.
        compose.onAllNodes(hasContentDescription("zurücknehmen", substring = true)).assertCountEquals(1)
        compose.onNodeWithContentDescription("Bier zurücknehmen").performClick()
        assertEquals(listOf("k3"), zurueck)

        stand = GetraenkeStand(fehler = "Keine Verbindung.", laedt = false)
        compose.onNodeWithText("Noch einmal").performClick()
        assertEquals(1, nachgeladen)
    }

    /** "Dein Monat" fuehrt zu "Zuletzt"; das Plus legt in den Korb, die Kapsel nimmt heraus. */
    @Test
    fun getraenkeBedienen() {
        var zuletzt = 0
        val geaendert = mutableListOf<Pair<String, Int>>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                GetraenkeSeite(
                    stand = GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen), laedt = false),
                    korb = mapOf("bier" to 2),
                    jetzt = Beispiele.jetzt,
                    kopf = {},
                    aktionen = GetraenkeAktionen(aendern = { id, um -> geaendert += id to um }, zuletzt = { zuletzt++ }),
                )
            }
        }
        compose.onNodeWithText("Dein Monat".uppercase(), useUnmergedTree = true).assertExists()
        compose.onNodeWithText("Essen & Snacks").assertExists()
        compose.onNode(hasContentDescription("Summe diesen Monat", substring = true)).performClick()
        assertEquals(1, zuletzt)
        compose.onNodeWithContentDescription("Radler: eins mehr").performClick()
        compose.onNodeWithContentDescription("Bier: eins weniger").performClick()
        compose.onNodeWithContentDescription("2 gewählt, noch nicht eingetragen").assertExists()
        // TalkBack liest nur die Zusammenfassung, ohne die sichtbaren Einzeltexte zu wiederholen.
        compose.onNode(hasContentDescription("2 Getränke · 1 Sorte", substring = true))
            .assert(hasClickAction())
            .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.Text))
        assertEquals(listOf("radler" to 1, "bier" to -1), geaendert)
    }

    @Test
    fun ausblendendeKorbleisteFaengtDenZweitenTippAb() {
        val karte = List(16) { Getraenk("s$it", "Saft $it", "getraenk", "0,3 l", 150, it) }
        var korb by mutableStateOf(mapOf("s0" to 1))
        var tipps = 0
        compose.setContent {
            TcmTheme(dunkel = false) {
                GetraenkeSeite(
                    stand = GetraenkeStand(
                        inhalt = GetraenkeInhalt(karte, if (korb.isEmpty()) null else emptyList()),
                        laedt = false,
                        meldung = if (korb.isEmpty()) Hinweis(false, "Eintrag für 1× Saft 0 nicht bestätigt.") else null,
                    ),
                    korb = korb,
                    jetzt = Beispiele.jetzt,
                    kopf = {},
                    aktionen = GetraenkeAktionen(aendern = { _, _ -> tipps++ }, eintragen = { korb = emptyMap() }),
                )
            }
        }
        val leiste = compose.onNode(hasContentDescription("Jetzt eintragen", substring = true))
        val davor = leiste.fetchSemanticsNode().boundsInRoot
        compose.mainClock.autoAdvance = false
        try {
            leiste.performClick()
            compose.mainClock.advanceTimeBy(64)
            leiste.assertDoesNotExist()
            compose.onNodeWithText("Jetzt eintragen", useUnmergedTree = true).assertExists()
            // Derselbe Tipp trifft das Plus erst, wenn die Leiste vollständig verschwunden ist.
            val plus = compose.onAllNodes(hasContentDescription(": eins mehr", substring = true))
                .fetchSemanticsNodes().map { it.boundsInRoot }.firstOrNull { davor.contains(it.center) }
                ?: error("Für den Test muss ein Plus unter der Korbleiste liegen.")
            compose.onRoot().performTouchInput { click(plus.center) }
            assertEquals(0, tipps)
            compose.mainClock.advanceTimeBy(300)
            compose.onRoot().performTouchInput { click(plus.center) }
            assertEquals(1, tipps)
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    // ---- Veranstaltungen ----

    @Composable
    private fun Liste() = VeranstaltungenSeite(
        stand = VeranstaltungenStand(events = Beispiele.events, laedt = false),
        jetzt = Beispiele.jetzt,
        vergangen = false,
        kopf = { VereinKopf(VereinReiter.VERANSTALTUNGEN, Beispiele.name, {}) { GlockeKnopf(2) {} } },
        nachladen = {},
        umschalten = {},
        oeffne = {},
    )

    /** Schrift 200 %: Kopf, Segmente und Karten ohne abgeschnittene Texte. */
    @Test
    @Config(qualifiers = "w412dp-h1800dp-xxhdpi", fontScale = 2f)
    fun veranstaltungenSchrift200() = foto("verein-schrift-200", dunkel = false) { Liste() }

    @Test
    fun veranstaltungenHell() = foto("verein-veranstaltungen-hell", dunkel = false) { Liste() }

    @Test
    fun veranstaltungenDunkel() = foto("verein-veranstaltungen-dunkel", dunkel = true) { Liste() }

    /** Arbeitsdienste stehen nicht unter den Veranstaltungen, sondern im eigenen Reiter. */
    @Test
    fun veranstaltungenOhneArbeitsdienst() {
        compose.setContent { TcmTheme(dunkel = false) { Liste() } }
        compose.onNode(hasContentDescription("Saisonabschlussfest", substring = true)).assertExists()
        compose.onAllNodes(hasContentDescription("Arbeitsdienst: Plätze winterfest", substring = true)).assertCountEquals(0)
        compose.onNodeWithText("Vergangene Veranstaltungen").assertExists()
    }

    /** Ohne Mitgliedschaft steht der Weg zum Antrag da, nicht die Ablehnung des Servers mit „Noch einmal“. */
    @Test
    fun veranstaltungenOhneMitgliedschaft() {
        compose.setContent {
            TcmTheme(dunkel = false) {
                VeranstaltungenSeite(
                    stand = VeranstaltungenStand(fehler = "Das geht nur für Mitglieder.", laedt = false),
                    jetzt = Beispiele.jetzt, vergangen = false, kopf = {}, nachladen = {}, umschalten = {}, oeffne = {},
                    mitglied = false,
                )
            }
        }
        compose.onNodeWithText(NurMitglieder.VERANSTALTUNGEN).assertExists()
        compose.onNodeWithText("Das geht nur für Mitglieder.").assertDoesNotExist()
    }

    // ---- Arbeitsdienst ----

    @Test
    fun arbeitsdienstOhneMitgliedschaft() {
        val inhalt = ArbeitsdienstInhalt(
            stand = Abschnitt.Wert(ArbeitsdienstZeile(jahr = 2026, soll = 0.0, ist = 0.0, fehlend = 0.0)),
            einsaetze = Abschnitt.Fehler("Das geht nur für Mitglieder."),
            eintraege = Abschnitt.Wert(emptyList()),
        )
        compose.setContent {
            TcmTheme(dunkel = false) {
                ArbeitsdienstSeite(
                    stand = ArbeitsdienstStand(inhalt = inhalt),
                    jetzt = Beispiele.jetzt, vergangen = false, kopf = {}, nachladen = {}, umschalten = {}, oeffne = {},
                    mitglied = false,
                )
            }
        }
        compose.onNodeWithText(NurMitglieder.ARBEITSDIENST).assertExists()
        compose.onNodeWithText("Das geht nur für Mitglieder.").assertDoesNotExist()
        compose.onNodeWithText("Geleistet 2026").assertDoesNotExist()
    }

    @Composable
    private fun Arbeitsdienst(inhalt: ArbeitsdienstInhalt = Beispiele.arbeitsdienst, vergangen: Boolean = false, oeffne: (String) -> Unit = {}) =
        ArbeitsdienstSeite(
            stand = ArbeitsdienstStand(inhalt = inhalt),
            jetzt = Beispiele.jetzt,
            vergangen = vergangen,
            kopf = { VereinKopf(VereinReiter.ARBEITSDIENST, Beispiele.name, {}) { GlockeKnopf(2) {} } },
            nachladen = {},
            umschalten = {},
            oeffne = oeffne,
        )

    @Test
    fun arbeitsdienstReiterHell() = foto("verein-arbeitsdienst-reiter-hell", dunkel = false) { Arbeitsdienst() }

    @Test
    fun arbeitsdienstReiterDunkel() = foto("verein-arbeitsdienst-reiter-dunkel", dunkel = true) { Arbeitsdienst() }

    /** Schlaegt eine Quelle fehl, steht nur dort der Fehler; der Rest bleibt gefuellt. */
    @Test
    fun arbeitsdienstReiterFehler() = foto("verein-arbeitsdienst-reiter-fehler", dunkel = false) {
        Arbeitsdienst(Beispiele.arbeitsdienst.copy(eintraege = Abschnitt.Fehler("Keine Verbindung.")))
    }

    /** Reihenfolge wie in iOS: Dein Stand, Kommende Einsätze, Geleistet; ein Einsatz oeffnet das Detail. */
    @Test
    fun arbeitsdienstReiterBedienen() {
        var geoeffnet: String? = null
        compose.setContent { TcmTheme(dunkel = false) { Arbeitsdienst(oeffne = { geoeffnet = it }) } }
        val stand = compose.onNodeWithText("Dein Stand 2026".uppercase()).fetchSemanticsNode().boundsInRoot.top
        val kommend = compose.onNodeWithText("Kommende Einsätze").fetchSemanticsNode().boundsInRoot.top
        val geleistet = compose.onNodeWithText("Geleistet 2026").fetchSemanticsNode().boundsInRoot.top
        assertTrue(stand < kommend && kommend < geleistet)
        compose.onNode(hasContentDescription("6 von 10 Stunden bestätigt")).assertExists()
        compose.onNodeWithText("4 h geplant · noch nicht bestätigt").assertExists()
        compose.onNodeWithText("4 h fehlen").assertExists()
        compose.onNodeWithText("15.03.").assertExists()
        compose.onNode(hasContentDescription("Arbeitsdienst: Plätze winterfest", substring = true)).performClick()
        assertEquals("dienst", geoeffnet)
    }

    // ---- Detail ----

    @Composable
    private fun Detail(e: MitgliedEvent, wartePlatz: Int? = null, meldung: String? = null) = VeranstaltungSeite(
        stand = VeranstaltungStand(detail = VeranstaltungDetail(e, wartePlatz), laedt = false, meldung = meldung),
        uhrzeit = Beispiele.jetzt,
        aktionen = VeranstaltungAktionen(),
    )

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungAngemeldetHell() = foto("verein-veranstaltung-hell", dunkel = false) {
        Detail(Beispiele.fest, meldung = "Du bist angemeldet.")
    }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungAngemeldetDunkel() = foto("verein-veranstaltung-dunkel", dunkel = true) {
        Detail(Beispiele.fest, meldung = "Du bist angemeldet.")
    }

    @Test
    @Config(qualifiers = "w412dp-h1400dp-xxhdpi")
    fun veranstaltungAnmelden() = foto("verein-veranstaltung-anmelden", dunkel = false) {
        Detail(Beispiele.fest.copy(meinStand = null, meineBegleitpersonen = null, meineBemerkung = null, meineGebuehrCent = null))
    }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungWarteliste() = foto("verein-veranstaltung-warteliste", dunkel = true) {
        Detail(
            Beispiele.fest.copy(personen = 80, warteliste = 3, meinStand = "wartend", meineGebuehrCent = null),
            wartePlatz = 2,
        )
    }

    @Test
    fun nachrueckenBeiRueckkehrAusDemHintergrund() {
        val app = object : LifecycleOwner {
            override val lifecycle = LifecycleRegistry(this).apply { currentState = Lifecycle.State.STARTED }
        }
        val wartend = Beispiele.fest.copy(meinStand = "wartend", warteliste = 1, meineGebuehrCent = null)
        var detail by mutableStateOf(VeranstaltungDetail(wartend, 1))
        val aktionen = VeranstaltungAktionen(wiederDa = { detail = VeranstaltungDetail(Beispiele.fest, null) })
        compose.setContent {
            CompositionLocalProvider(LocalLifecycleOwner provides app) {
                TcmTheme(dunkel = false) {
                    VeranstaltungSeite(VeranstaltungStand(detail = detail, laedt = false), Beispiele.jetzt, aktionen)
                }
            }
        }
        compose.onNodeWithText("Du stehst auf der Warteliste").assertExists()
        compose.runOnIdle { app.lifecycle.currentState = Lifecycle.State.RESUMED }
        compose.onNodeWithText("Du bist angemeldet").assertExists()
        compose.onNodeWithText("36,00", substring = true).assertExists()
        compose.onNodeWithText("Du stehst auf der Warteliste").assertDoesNotExist()
    }

    @Test
    fun arbeitsdienst() = foto("verein-arbeitsdienst", dunkel = false) { Detail(Beispiele.dienst) }

    // ---- Anmeldeblatt ----

    @Test
    @Config(qualifiers = "w412dp-h1100dp-xxhdpi")
    fun anmeldeblattHell() = foto("verein-anmeldeblatt-hell", dunkel = false) {
        AnmeldeBlattInhalt(Beispiele.fest.copy(meinStand = null, meineBegleitpersonen = null, meineBemerkung = null), AnmeldeArt.NEU, { _, _ -> Knopfstand.Ruhe }, Blatt())
    }

    @Test
    fun anmeldeblattArbeitsdienstDunkel() = foto("verein-anmeldeblatt-arbeitsdienst-dunkel", dunkel = true) {
        AnmeldeBlattInhalt(Beispiele.dienst, AnmeldeArt.NEU, { _, _ -> Knopfstand.Ruhe }, Blatt())
    }

    /** Das Blatt schickt Begleitpersonen und Bemerkung; ein Fehler bleibt im Blatt stehen. */
    @Test
    fun anmeldeblattBedienen() {
        val geschickt = mutableListOf<Pair<Anmeldung, String?>>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                AnmeldeBlattInhalt(
                    Beispiele.fest.copy(meinStand = null, meineBegleitpersonen = null, meineBemerkung = null),
                    AnmeldeArt.NEU,
                    { a, erwartet ->
                        geschickt += a to erwartet
                        Knopfstand.Gescheitert(Knopffehler("Die Anmeldefrist ist abgelaufen."))
                    },
                    remember { Blatt() },
                )
            }
        }
        compose.onNodeWithContentDescription("Eine Begleitperson mehr").performClick()
        compose.onNodeWithContentDescription("1 Begleitperson").assertExists()
        compose.onNodeWithText("2 Personen", substring = true).assertExists()
        compose.onNode(hasText("anmelden", substring = true, ignoreCase = true) and hasClickAction()).performClick()
        assertEquals(listOf(Anmeldung(neu = true, 1, "") to "angemeldet"), geschickt)
        compose.onNodeWithText("Die Anmeldefrist ist abgelaufen.").assertExists()
    }

    /** Angemeldet: unten "Anmeldung ändern" und "Abmelden"; Abmelden fragt erst nach. */
    @Test
    fun abmeldenFragtNach() {
        var abgemeldet = 0
        compose.setContent {
            TcmTheme(dunkel = false) {
                VeranstaltungSeite(
                    stand = VeranstaltungStand(detail = VeranstaltungDetail(Beispiele.fest, null), laedt = false),
                    uhrzeit = Beispiele.jetzt,
                    aktionen = VeranstaltungAktionen(meldeAb = { abgemeldet++ }),
                )
            }
        }
        compose.onNodeWithText("Anmeldung ändern").assertExists()
        compose.onNodeWithText("Abmelden").performClick()
        assertEquals(0, abgemeldet)
    }

    // ---- Erinnerung ----

    @Test
    fun erinnerung() = foto("verein-erinnerung", dunkel = false) {
        Getraenke(mapOf("bier" to 2))
        Erinnerung(VereinLogik.erinnerung(2, 500), spaeter = {}, zuGetraenken = {})
    }
}

/** Beispieldaten wie im Seed (supabase/seed.sql), Stand 20.10.2026. */
private object Beispiele {
    val jetzt: Instant = Zeit.datum("2026-10-20T10:00:00Z")!!

    val name = MeinName("Lucas", "Dollmann")

    val karte = listOf(
        Getraenk("bier", "Bier", "getraenk", "0,33 l", 250, 1, stornoMinuten = 15),
        Getraenk("radler", "Radler", "getraenk", "0,33 l", 250, 2),
        Getraenk("apfelschorle", "Apfelschorle", "getraenk", "0,5 l", 200, 3),
        Getraenk("wasser", "Wasser still", "getraenk", "0,5 l", 150, 4),
        Getraenk("brezel", "Brezel", "speise", null, 180, 5),
    )

    val buchungen = listOf(
        EigenesGetraenk("k3", "Bier", 2, 500, "2026-10-20T09:52:00Z", null, stornierbarBis = "2026-10-20T10:07:00Z", quelle = "app"),
        EigenesGetraenk("k2", "Wasser", 1, 150, "2026-10-17T16:10:00Z", "2026-10-17T16:11:00Z", quelle = "app"),
        EigenesGetraenk("k1", "Apfelschorle", 3, 600, "2026-10-12T15:30:00Z", null, quelle = "theke"),
    )

    val fest = MitgliedEvent(
        id = "fest",
        art = "fest",
        stand = "veroeffentlicht",
        titel = "Saisonabschlussfest",
        beschreibung = "Wir feiern den Saisonabschluss mit Buffet und Musik im Clubhaus. Getränke gibt es an der Theke.",
        ort = "Clubhaus",
        beginn = "2026-11-06T18:00:00Z",
        ende = "2026-11-06T22:30:00Z",
        mitAnmeldung = true,
        anmeldeschluss = "2026-10-30T22:59:00Z",
        plaetze = 80,
        begleitpersonenErlaubt = true,
        gebuehrCent = 1800,
        personen = 62,
        warteliste = 0,
        meinStand = "angemeldet",
        meineBegleitpersonen = 1,
        meineBemerkung = "vegetarisch",
        meineGebuehrCent = 3600,
        meineForderungStand = "offen",
    )

    val dienst = MitgliedEvent(
        id = "dienst",
        art = "arbeitseinsatz",
        stand = "veroeffentlicht",
        titel = "Arbeitsdienst: Plätze winterfest",
        ort = "Anlage",
        beginn = "2026-11-14T08:00:00Z",
        ende = "2026-11-14T12:00:00Z",
        mitAnmeldung = true,
        anmeldeschluss = "2026-11-13T12:00:00Z",
        plaetze = 12,
        stunden = 4.0,
        personen = 7,
    )

    val arbeitsdienst = ArbeitsdienstInhalt(
        stand = Abschnitt.Wert(ArbeitsdienstZeile(jahr = 2026, soll = 10.0, ist = 6.0, fehlend = 4.0)),
        einsaetze = Abschnitt.Wert(listOf(dienst.copy(meinStand = "angemeldet"))),
        eintraege = Abschnitt.Wert(
            listOf(
                ArbeitsdienstEintrag("w2", 3.0, "2026-09-26", "Hecke schneiden"),
                ArbeitsdienstEintrag("w1", 3.0, "2026-03-15", "Plätze abziehen"),
            ),
        ),
    )

    val events = listOf(
        fest,
        dienst,
        MitgliedEvent(
            id = "termin",
            art = "termin",
            stand = "veroeffentlicht",
            titel = "Mitgliederversammlung",
            ort = "Clubhaus",
            beginn = "2026-12-04T18:30:00Z",
            mitAnmeldung = false,
        ),
        MitgliedEvent(
            id = "abgesagt",
            art = "fest",
            stand = "abgesagt",
            titel = "Glühweinabend",
            ort = "Terrasse",
            beginn = "2026-12-11T17:00:00Z",
            mitAnmeldung = true,
        ),
    )
}
