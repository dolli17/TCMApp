package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.Arbeitsdienst
import de.tcmuckensturm.app.daten.ArbeitsdienstEintrag
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import androidx.compose.ui.test.onRoot
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.VeranstaltungDetail
import de.tcmuckensturm.app.daten.Vereinsdaten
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
    private fun Getraenke(korb: Map<String, Int>, meldung: Meldungstext? = null) = GetraenkeSeite(
        stand = GetraenkeStand(
            inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen, stornoFenster = 15),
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
                inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen, stornoFenster = 15),
                laedt = false,
                meldung = Meldungstext(true, "Eingetragen: 2× Bier, 1× Apfelschorle."),
            ),
            jetzt = Beispiele.jetzt,
            zurueck = {},
            aktionen = GetraenkeAktionen(),
        )
    }

    @Test
    fun getraenkeZuletztDunkel() = foto("verein-getraenke-zuletzt-dunkel", dunkel = true) {
        ZuletztSeite(
            stand = GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen, 15), laedt = false),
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
            GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen, 15), laedt = false),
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
                    stand = GetraenkeStand(inhalt = GetraenkeInhalt(Beispiele.karte, Beispiele.buchungen, 15), laedt = false),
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
        assertEquals(listOf("radler" to 1, "bier" to -1), geaendert)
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

    // ---- Arbeitsdienst ----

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
        compose.onNodeWithText("15.03. · bestätigt von Uwe Engel").assertExists()
        compose.onNode(hasContentDescription("Arbeitsdienst: Plätze winterfest", substring = true)).performClick()
        assertEquals("dienst", geoeffnet)
    }

    // ---- Detail ----

    @Composable
    private fun Detail(e: MitgliedEvent, wartePlatz: Int? = null, meldung: Vereinsdaten.Ergebnis? = null) = VeranstaltungSeite(
        stand = VeranstaltungStand(detail = VeranstaltungDetail(e, wartePlatz), laedt = false, meldung = meldung),
        jetzt = Beispiele.jetzt,
        aktionen = VeranstaltungAktionen(),
    )

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungAngemeldetHell() = foto("verein-veranstaltung-hell", dunkel = false) {
        Detail(Beispiele.fest, meldung = Vereinsdaten.Ergebnis(true, "Du bist angemeldet."))
    }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungAngemeldetDunkel() = foto("verein-veranstaltung-dunkel", dunkel = true) {
        Detail(Beispiele.fest, meldung = Vereinsdaten.Ergebnis(true, "Du bist angemeldet."))
    }

    @Test
    @Config(qualifiers = "w412dp-h1400dp-xxhdpi")
    fun veranstaltungAnmelden() = foto("verein-veranstaltung-anmelden", dunkel = false) {
        Detail(Beispiele.fest.copy(meinStatus = null, meineBegleitpersonen = null, meineBemerkung = null, meineForderungCents = null))
    }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun veranstaltungWarteliste() = foto("verein-veranstaltung-warteliste", dunkel = true) {
        Detail(
            Beispiele.fest.copy(personen = 80, warteliste = 3, meinStatus = "waitlisted", meineForderungCents = null),
            wartePlatz = 2,
        )
    }

    @Test
    fun arbeitsdienst() = foto("verein-arbeitsdienst", dunkel = false) { Detail(Beispiele.dienst) }

    // ---- Anmeldeblatt ----

    @Test
    @Config(qualifiers = "w412dp-h1100dp-xxhdpi")
    fun anmeldeblattHell() = foto("verein-anmeldeblatt-hell", dunkel = false) {
        AnmeldeBlattInhalt(Beispiele.fest.copy(meinStatus = null, meineBegleitpersonen = null, meineBemerkung = null), AnmeldeArt.NEU, { _, _, _, _ -> }, {}, {})
    }

    @Test
    fun anmeldeblattArbeitsdienstDunkel() = foto("verein-anmeldeblatt-arbeitsdienst-dunkel", dunkel = true) {
        AnmeldeBlattInhalt(Beispiele.dienst, AnmeldeArt.NEU, { _, _, _, _ -> }, {}, {})
    }

    /** Das Blatt schickt Begleitpersonen und Bemerkung; ein Fehler bleibt im Blatt stehen. */
    @Test
    fun anmeldeblattBedienen() {
        val geschickt = mutableListOf<Triple<Boolean, Int, String>>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                AnmeldeBlattInhalt(
                    Beispiele.fest.copy(meinStatus = null, meineBegleitpersonen = null, meineBemerkung = null),
                    AnmeldeArt.NEU,
                    { neu, b, text, fertig ->
                        geschickt += Triple(neu, b, text)
                        fertig(Vereinsdaten.Ergebnis(false, "Die Anmeldefrist ist abgelaufen."))
                    },
                    {},
                    {},
                )
            }
        }
        compose.onNodeWithContentDescription("Eine Begleitperson mehr").performClick()
        compose.onNodeWithContentDescription("1 Begleitperson").assertExists()
        compose.onNodeWithText("2 Personen", substring = true).assertExists()
        compose.onNode(hasText("anmelden", substring = true, ignoreCase = true) and hasClickAction()).performClick()
        assertEquals(listOf(Triple(true, 1, "")), geschickt)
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
                    jetzt = Beispiele.jetzt,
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
        Getraenk("bier", "Bier", "drink", "0,33 l", 250, 1),
        Getraenk("radler", "Radler", "drink", "0,33 l", 250, 2),
        Getraenk("apfelschorle", "Apfelschorle", "drink", "0,5 l", 200, 3),
        Getraenk("wasser", "Wasser still", "drink", "0,5 l", 150, 4),
        Getraenk("brezel", "Brezel", "food", null, 180, 5),
    )

    val buchungen = listOf(
        EigenesGetraenk("k3", "Bier", 2, 250, 500, "2026-10-20T09:52:00Z", null, "app"),
        EigenesGetraenk("k2", "Wasser", 1, 150, 150, "2026-10-17T16:10:00Z", "2026-10-17T16:11:00Z", "app"),
        EigenesGetraenk("k1", "Apfelschorle", 3, 200, 600, "2026-10-12T15:30:00Z", null, "kiosk"),
    )

    val fest = MitgliedEvent(
        id = "fest",
        kind = "fest",
        status = "published",
        title = "Saisonabschlussfest",
        description = "Wir feiern den Saisonabschluss mit Buffet und Musik im Clubhaus. Getränke gibt es an der Theke.",
        location = "Clubhaus",
        startsAt = "2026-11-06T18:00:00Z",
        endsAt = "2026-11-06T22:30:00Z",
        registrationEnabled = true,
        registrationDeadline = "2026-10-30T22:59:00Z",
        maxParticipants = 80,
        companionsAllowed = true,
        feeCents = 1800,
        personen = 62,
        warteliste = 0,
        meinStatus = "registered",
        meineBegleitpersonen = 1,
        meineBemerkung = "vegetarisch",
        meineForderungCents = 3600,
        meineForderungStatus = "open",
    )

    val dienst = MitgliedEvent(
        id = "dienst",
        kind = "arbeitsdienst",
        status = "published",
        title = "Arbeitsdienst: Plätze winterfest",
        location = "Anlage",
        startsAt = "2026-11-14T08:00:00Z",
        endsAt = "2026-11-14T12:00:00Z",
        registrationEnabled = true,
        registrationDeadline = "2026-11-13T12:00:00Z",
        maxParticipants = 12,
        workHours = 4.0,
        personen = 7,
    )

    val arbeitsdienst = ArbeitsdienstInhalt(
        stand = Abschnitt.Wert(Arbeitsdienst(year = 2026, requiredHours = 10.0, completedHours = 6.5, missingHours = 3.5)),
        einsaetze = Abschnitt.Wert(listOf(dienst)),
        eintraege = Abschnitt.Wert(
            listOf(
                ArbeitsdienstEintrag("w2", 4.0, "2026-09-26", "Hecke schneiden", false, null),
                ArbeitsdienstEintrag("w1", 2.5, "2026-03-15", "Plätze abziehen", true, "Uwe Engel"),
            ),
        ),
    )

    val events = listOf(
        fest,
        dienst,
        MitgliedEvent(
            id = "termin",
            kind = "termin",
            status = "published",
            title = "Mitgliederversammlung",
            location = "Clubhaus",
            startsAt = "2026-12-04T18:30:00Z",
            registrationEnabled = false,
        ),
        MitgliedEvent(
            id = "abgesagt",
            kind = "fest",
            status = "cancelled",
            title = "Glühweinabend",
            location = "Terrasse",
            startsAt = "2026-12-11T17:00:00Z",
            registrationEnabled = true,
        ),
    )
}
