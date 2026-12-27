package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.rememberBlatt
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import kotlinx.coroutines.runBlocking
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
 * Verwaltung Mitglieder (TCM-134) ohne Geraet und ohne Netz: Bildschirmfotos
 * der neuen Seiten und Blaetter hell und dunkel (Beispieldaten aus
 * MitgliederAttrappe), dazu: Der Platzwart sieht das Segment nicht, eine
 * Rueckfrage loest die Aktion aus, ein Blatt mit Eingaben schliesst nicht
 * ungefragt. `./gradlew :app:recordRoborazziLokalDebug` schreibt die PNGs nach apps/android/docs.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class MitgliederBildschirmfotoTest {
    @get:Rule val compose = createComposeRule()

    private val web: (String) -> String? = { "https://dev.tennisclub-muckensturm.de$it" }

    private fun setze(dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.waitForIdle()
    }

    private fun foto(name: String) = compose.onRoot().captureRoboImage("../docs/$name.png")

    private fun <T, M : SeitenModell<T>> M.geladen(): M = also { runBlocking { it.laden() } }

    private fun verwaltung(admin: Boolean, ansicht: VerwaltungAnsicht = VerwaltungAnsicht.PLAETZE) =
        VerwaltungModell(VerwaltungAttrappe(admin = admin), uhr = { VerwaltungAttrappe.JETZT }).also {
            runBlocking {
                it.ladeIch()
                it.laden()
            }
            it.waehle(ansicht)
        }

    private fun start(q: MitgliederAttrappe = MitgliederAttrappe()) = MitgliederStartModell(q).geladen()

    private fun mitglied(q: MitgliederAttrappe = MitgliederAttrappe()) =
        MitgliedModell(q, "clara", uhr = { MitgliederAttrappe.JETZT }).geladen()

    /** Der Vorgang des Blatts, wie ihn sonst BlattFenster mitgibt. */
    @Composable
    private fun blatt(m: SeitenModell<*>, zu: () -> Unit = {}) = rememberBlatt(m::melden, zu)

    /** Das Blatt, wie es ueber der Seite liegt (ohne eigenes Fenster). */
    @Composable
    private fun Blatt(inhalt: @Composable () -> Unit) {
        val f = TcmTheme.farben
        Box(Modifier.fillMaxSize().background(f.ink.copy(alpha = 0.32f)).background(f.bg.copy(alpha = 0.5f))) {
            Column(
                Modifier
                    .padding(top = 24.dp)
                    .fillMaxSize()
                    .clip(RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt))
                    .background(f.bg),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.padding(vertical = 14.dp).size(32.dp, 4.dp).background(f.line2, RoundedCornerShape(2.dp)))
                Box(Modifier.fillMaxWidth()) { inhalt() }
            }
        }
    }

    // ---- Wer das Segment sieht ----------------------------------------------------------

    @Test
    fun platzwartSiehtKeinSegmentMitglieder() {
        setze(dunkel = false) { VerwaltungInhalt(verwaltung(admin = false), web, {}, mitglieder = start()) }
        assertTrue(compose.onAllNodes(hasText("Plätze", substring = true)).fetchSemanticsNodes().isNotEmpty())
        compose.onNode(hasText("Mitglieder")).assertDoesNotExist()
    }

    @Test
    fun vorstandSiehtSegmentMitglieder() {
        val m = verwaltung(admin = true)
        setze(dunkel = false) { VerwaltungInhalt(m, web, {}, mitglieder = start()) }
        compose.onNode(hasText("Mitglieder")).performClick()
        compose.waitForIdle()
        assertEquals(VerwaltungAnsicht.MITGLIEDER, m.ansicht)
        compose.onNodeWithText("Alle Mitglieder").assertExists()
        compose.onNodeWithText("Anteil im Eintrittsjahr").assertExists()
        compose.onNodeWithText("Satzung, Beitragsordnung, Datenschutz").assertExists()
    }

    // ---- Seiten -------------------------------------------------------------------------

    private fun segment(dunkel: Boolean) {
        setze(dunkel) {
            VerwaltungInhalt(verwaltung(admin = true, VerwaltungAnsicht.MITGLIEDER), web, {}, glocke = { GlockeKnopf(1) {} }, mitglieder = start())
        }
        compose.onNodeWithText("Pfand zurückzahlen · 50,00\u00a0€").assertExists()
        compose.onNodeWithText("seit 20.12.2026").assertExists()
        foto("verwaltung-mitglieder-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun segmentHell() = segment(dunkel = false)

    @Test fun segmentDunkel() = segment(dunkel = true)

    @Test
    fun abhakenFragtErst() {
        val q = MitgliederAttrappe()
        setze(dunkel = false) {
            VerwaltungInhalt(verwaltung(admin = true, VerwaltungAnsicht.MITGLIEDER), web, {}, mitglieder = start(q))
        }
        // TalkBack hoert, um wen es geht.
        compose.onNodeWithContentDescription("Hinweis zu Kai Beispiel abhaken").assertExists()
        compose.onNodeWithContentDescription("Hinweis zu Clara Beispiel abhaken").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Hinweis abhaken?").assertIsDisplayed()
        compose.onNodeWithText("Clara Beispiel, Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.").assertExists()
        assertEquals(emptyList<String>(), q.aufrufe)
        val knoepfe = compose.onAllNodes(hasText("Abhaken"))
        knoepfe[knoepfe.fetchSemanticsNodes().size - 1].performClick()
        compose.waitForIdle()
        assertEquals(listOf("pfand_erledigen ms-clara zurueckzahlen"), q.aufrufe)
        compose.onNodeWithText("Hinweis abgehakt.").assertExists()
        // Wer weitergeht, findet die Meldung bei der Rueckkehr nicht mehr vor.
        compose.onNodeWithText("Alle Mitglieder").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Hinweis abgehakt.").assertDoesNotExist()
    }

    private fun liste(dunkel: Boolean) {
        val m = MitgliederSucheModell(MitgliederAttrappe())
        m.erscheinen()
        setze(dunkel) { MitgliederListe(m, VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) }
        compose.waitUntil { m.personen != null }
        compose.waitForIdle()
        foto("verwaltung-mitglieder-liste-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun listeHell() = liste(dunkel = false)

    @Test fun listeDunkel() = liste(dunkel = true)

    private fun mitgliedFoto(dunkel: Boolean) {
        setze(dunkel) { MitgliedAnsicht(mitglied(), VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) {} }
        compose.onNodeWithText("Beitragsgemeinschaft mit Kai Beispiel").assertExists()
        foto("verwaltung-mitglied-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun mitgliedHell() = mitgliedFoto(dunkel = false)

    @Test fun mitgliedDunkel() = mitgliedFoto(dunkel = true)

    @Test
    fun mitgliedOhneSchluesselUndGemeinschaft() {
        setze(dunkel = false) { MitgliedAnsicht(mitglied(MitgliederAttrappe(schlicht = true)), VerwaltungWege()) {} }
        compose.onNodeWithText("Beitragsgemeinschaft bilden").assertExists()
        foto("verwaltung-mitglied-schlicht-hell")
    }

    /** Eine fruehere Mitgliedschaft mit offenem Hinweis hat eine eigene Karte mit "Abhaken". */
    @Test
    fun fruehereMitgliedschaftMitHinweis() {
        val q = MitgliederAttrappe(schlicht = true, frueher = true)
        setze(dunkel = false) { MitgliedAnsicht(mitglied(q), VerwaltungWege()) {} }
        compose.onNodeWithText("Schlüssel, Mitgliedschaft bis 31.12.2018", substring = true, ignoreCase = true).assertExists()
        compose.onNodeWithText("Abhaken").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Mitgliedschaft bis 31.12.2018, Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.").assertExists()
        compose.onAllNodes(hasText("Abhaken"))[1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        assertEquals(listOf("pfand_erledigen ms-clara-alt zurueckzahlen"), q.aufrufe)
    }

    /** Zwei offene Hinweise: Knopf und Rueckfrage der frueheren Mitgliedschaft nennen deren Ende. */
    @Test
    fun zweiHinweiseNennenDieMitgliedschaft() {
        val q = MitgliederAttrappe(frueher = true)
        setze(dunkel = false) { MitgliedAnsicht(mitglied(q), VerwaltungWege()) {} }
        assertEquals(2, compose.onAllNodes(hasText("Abhaken")).fetchSemanticsNodes().size)
        compose.onNodeWithContentDescription("Hinweis zur Mitgliedschaft bis 31.12.2018 abhaken").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Mitgliedschaft bis 31.12.2018, Pfand zurückzahlen: Bitte erst abhaken, wenn das erledigt ist.").assertExists()
        val knoepfe = compose.onAllNodes(hasText("Abhaken"))
        knoepfe[knoepfe.fetchSemanticsNodes().size - 1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        assertEquals(listOf("pfand_erledigen ms-clara-alt zurueckzahlen"), q.aufrufe)
    }

    @Test
    fun sperreAufhebenNachRueckfrage() {
        val q = MitgliederAttrappe()
        setze(dunkel = false) { MitgliedAnsicht(mitglied(q), VerwaltungWege()) {} }
        compose.onNodeWithText("Sperre aufheben").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Sperre aufheben?").assertIsDisplayed()
        compose.onNodeWithText("Danach zieht der Verein wieder über dieses Mandat ein.").assertExists()
        compose.onAllNodes(hasText("Sperre aufheben"))[1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        assertEquals(listOf("entsperren md-1"), q.aufrufe)
    }

    /**
     * Rueckfragen handeln an dem, was beim Oeffnen dastand: Laedt die Seite
     * inzwischen einen anderen Stand, geht die Aktion trotzdem an die alte
     * Mitgliedschaft bzw. Gemeinschaft (die Datenbank lehnt dann ab).
     */
    private fun rueckfrageMitAltemStand(knopf: String, frage: String, erwartet: String) {
        val q = MitgliederAttrappe()
        val m = mitglied(q)
        setze(dunkel = false) { MitgliedAnsicht(m, VerwaltungWege()) {} }
        compose.onNodeWithText(knopf).performClick()
        compose.waitForIdle()
        compose.onNodeWithText(frage).assertIsDisplayed()
        q.neuerStand = true
        runBlocking { m.laden() }
        compose.waitForIdle()
        val knoepfe = compose.onAllNodes(hasText(knopf))
        knoepfe[knoepfe.fetchSemanticsNodes().size - 1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        assertEquals(listOf(erwartet), q.aufrufe)
    }

    @Test
    fun aufloesenMitDerGemeinschaftBeimOeffnen() =
        rueckfrageMitAltemStand("Beitragsgemeinschaft auflösen", "Beitragsgemeinschaft auflösen?", "aufloesen bg-1")

    @Test
    fun schluesselZuruecknehmenMitDerMitgliedschaftBeimOeffnen() =
        rueckfrageMitAltemStand("Schlüssel zurücknehmen", "Schlüssel zurücknehmen?", "schluessel ms-clara false ohneForderung=false")

    @Test
    fun abhakenMitDerMitgliedschaftBeimOeffnen() =
        rueckfrageMitAltemStand("Abhaken", "Hinweis abhaken?", "pfand_erledigen ms-clara zurueckzahlen")

    @Test
    fun forderungOeffnetDasDetail() {
        var ziel: String? = null
        setze(dunkel = false) { MitgliedAnsicht(mitglied(), VerwaltungWege(zuForderung = { ziel = it })) {} }
        compose.onNodeWithText("Mitgliedsbeitrag 2026").performClick()
        assertEquals("f-1", ziel)
    }

    private fun forderung(id: String, name: String, dunkel: Boolean) {
        val m = ForderungModell(MitgliederAttrappe(), id).geladen()
        setze(dunkel) { ForderungAnsicht(m, VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) {} }
        foto(name)
    }

    @Test
    fun forderungHell() {
        forderung("f-1", "verwaltung-forderung-hell", dunkel = false)
        compose.onNodeWithText("Zahlung zurücknehmen").assertExists()
    }

    @Test fun forderungDunkel() = forderung("f-2", "verwaltung-forderung-dunkel", dunkel = true)

    /** Schlaegt das Nachladen fehl, bleibt kein alter Knopf stehen. */
    @Test
    fun forderungOhneKnopfNachLadefehler() {
        val q = MitgliederAttrappe()
        val m = ForderungModell(q, "f-1").geladen()
        q.ladefehler = "Keine Verbindung zum Server."
        runBlocking { m.laden(nachladen = true) }
        setze(dunkel = false) { ForderungAnsicht(m, VerwaltungWege()) {} }
        compose.onNodeWithText("Keine Verbindung zum Server.", substring = true).assertExists()
        compose.onNodeWithText("Zahlung zurücknehmen").assertDoesNotExist()
    }

    @Test
    fun offeneForderungOhneKnopf() {
        forderung("f-3", "verwaltung-forderung-offen-hell", dunkel = false)
        compose.onNodeWithText("Zahlung zurücknehmen").assertDoesNotExist()
        compose.onNodeWithText("Erlass zurücknehmen").assertDoesNotExist()
    }

    private fun beitragsarten(dunkel: Boolean) {
        val m = BeitragsartenModell(MitgliederAttrappe(), uhr = { MitgliederAttrappe.JETZT }).geladen()
        setze(dunkel) { BeitragsartenAnsicht(m, VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) {} }
        compose.onNodeWithText("Paare (alt)").assertDoesNotExist()
        foto("verwaltung-beitragsarten-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun beitragsartenHell() = beitragsarten(dunkel = false)

    @Test fun beitragsartenDunkel() = beitragsarten(dunkel = true)

    private fun rechtstexte(dunkel: Boolean) {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        setze(dunkel) { RechtstexteAnsicht(m, VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) { _, _ -> } }
        // Marken wie im Web: die geltende Fassung "gilt", die anderen "früher".
        assertEquals(2, compose.onAllNodes(hasText("gilt")).fetchSemanticsNodes().size)
        assertEquals(1, compose.onAllNodes(hasText("früher")).fetchSemanticsNodes().size)
        foto("verwaltung-rechtstexte-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun rechtstexteHell() = rechtstexte(dunkel = false)

    @Test fun rechtstexteDunkel() = rechtstexte(dunkel = true)

    @Test
    fun textBearbeitenNurOhneZustimmungen() {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        setze(dunkel = false) { RechtstexteAnsicht(m, VerwaltungWege()) { _, _ -> } }
        // Die Satzung hat Zustimmungen, die Datenschutzerklaerung noch nicht; "Neue Fassung" gibt es immer.
        assertEquals(1, compose.onAllNodes(hasText("Text bearbeiten")).fetchSemanticsNodes().size)
        assertEquals(3, compose.onAllNodes(hasText("Neue Fassung")).fetchSemanticsNodes().size)
        compose.onNodeWithText("Noch kein Text").assertExists()
        // Fuer TalkBack mit der Gruppe davor.
        compose.onNodeWithContentDescription("Satzung: Neue Fassung").assertExists()
        compose.onNodeWithContentDescription("Datenschutz: Text bearbeiten").assertExists()
    }

    private fun rechtstext(dunkel: Boolean) {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        setze(dunkel) { RechtstextAnsicht(m, "r-satzung-2", VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) }
        compose.onNodeWithText("§ 1 Name").assertExists()
        // Die erste #-Ueberschrift wiederholt den Titel oben nicht (ohneTitel wie im Web).
        assertEquals(1, compose.onAllNodes(hasText("Satzung des TC Muckensturm")).fetchSemanticsNodes().size)
        foto("verwaltung-rechtstext-${if (dunkel) "dunkel" else "hell"}")
    }

    @Test fun rechtstextHell() = rechtstext(dunkel = false)

    @Test fun rechtstextDunkel() = rechtstext(dunkel = true)

    /** "Text gespeichert." gehoert zur Liste, nicht auf die Leseseite. */
    @Test
    fun leseseiteOhneMeldungDesBlatts() {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        m.meldung = Hinweis(true, "Text gespeichert.")
        setze(dunkel = false) { RechtstextAnsicht(m, "r-satzung-2", VerwaltungWege()) }
        compose.onNodeWithText("§ 1 Name").assertExists()
        compose.onNodeWithText("Text gespeichert.").assertDoesNotExist()
    }

    /** Doppelte Schrift: Ein langer Knopftext bricht um, statt abgeschnitten zu werden. */
    @Test
    @Config(fontScale = 2.0f)
    fun langerKnopfBrichtBeiGrosserSchriftUm() {
        setze(dunkel = false) {
            Box(Modifier.width(240.dp).padding(8.dp)) { KartenKnopf("Beitragsgemeinschaft auflösen", KnopfArt.ROT) {} }
        }
        val text = mutableListOf<TextLayoutResult>()
        compose.onNodeWithText("Beitragsgemeinschaft auflösen", useUnmergedTree = true)
            .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(text) }
        assertTrue(text.single().lineCount > 1)
        assertFalse(text.single().hasVisualOverflow)
    }

    /** Die Seite eines Mitglieds bei 200 % Schrift: Knoepfe brechen um. */
    @Test
    @Config(fontScale = 2.0f)
    fun mitgliedGrosseSchrift() {
        setze(dunkel = false) { MitgliedAnsicht(mitglied(), VerwaltungWege(), glocke = { GlockeKnopf(1) {} }) {} }
        foto("verwaltung-mitglied-schrift-200")
    }

    // ---- Blaetter -----------------------------------------------------------------------

    private fun hd(dunkel: Boolean) = if (dunkel) "dunkel" else "hell"

    private fun schluessel(dunkel: Boolean) {
        val m = mitglied(MitgliederAttrappe(schlicht = true))
        setze(dunkel) { Blatt { SchluesselBlatt(m, blatt(m)) } }
        compose.onNodeWithText("Der Verein fordert 50,00\u00a0€ Schlüsselpfand, fällig heute.").assertExists()
        compose.onNodeWithText("Pfand schon vor der App bezahlt").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Es entsteht keine Forderung.").assertExists()
        foto("verwaltung-schluessel-${hd(dunkel)}")
    }

    @Test fun schluesselHell() = schluessel(dunkel = false)

    @Test fun schluesselDunkel() = schluessel(dunkel = true)

    @Test
    fun ausgebenOhneForderung() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { SchluesselBlatt(m, blatt(m) { zu++ }) } }
        compose.onNodeWithText("Pfand schon vor der App bezahlt").performClick()
        compose.onNodeWithText("Ausgeben").performClick()
        compose.waitForIdle()
        assertEquals(1, zu)
        assertEquals(listOf("schluessel ms-clara true ohneForderung=true"), q.aufrufe)
    }

    /** Welches Pfand entsteht, bestimmt der Verein beim Absenden: Vor dem zweiten Versuch steht da, was jetzt gilt. */
    @Test
    fun nachFehlenderAntwortZeigtDasBlattDasNeuePfand() {
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = "Keine Verbindung zum Server.")
        q.ohneAntwort = true
        val m = mitglied(q)
        setze(dunkel = false) { Blatt { SchluesselBlatt(m, blatt(m)) } }
        q.pfandCent = 8000
        compose.onNodeWithText("Ausgeben").performClick()
        compose.waitUntil { m.stand?.akte?.pfandCent == 8000 }
        compose.waitForIdle()
        compose.onNodeWithText(MitgliederLogik.AUSGEBEN_OFFEN, substring = true).assertExists()
        compose.onNodeWithText("Der Verein fordert 80,00\u00a0€ Schlüsselpfand, fällig heute.").assertExists()
    }

    /**
     * Ein offenes Blatt gehoert zur Mitgliedschaft beim Oeffnen: Gibt es nach
     * einem Neuladen eine neuere, schreibt es nicht, sondern schliesst mit
     * einem Satz oben.
     */
    @Test
    fun schluesselBlattSchreibtNichtAufEineNeueMitgliedschaft() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { SchluesselBlatt(m, blatt(m) { zu++ }) } }
        q.neuerStand = true
        runBlocking { m.laden() }
        compose.waitForIdle()
        compose.onNodeWithText("Ausgeben").performClick()
        compose.waitForIdle()
        assertEquals(emptyList<String>(), q.aufrufe)
        assertEquals(1, zu)
        assertEquals(MitgliederLogik.MITGLIEDSCHAFT_NEU, m.meldung?.text)
    }

    @Test
    fun gemeinschaftBlattSchreibtNichtAufEineNeueMitgliedschaft() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { GemeinschaftBlatt(m, blatt(m) { zu++ }) } }
        partnerWaehlen()
        compose.waitForIdle()
        q.neuerStand = true
        runBlocking { m.laden() }
        compose.waitForIdle()
        compose.onNodeWithText("Bilden").performClick()
        compose.waitForIdle()
        assertTrue(q.aufrufe.none { it.startsWith("bilden") })
        assertEquals(1, zu)
        assertEquals(MitgliederLogik.MITGLIEDSCHAFT_NEU, m.meldung?.text)
    }

    /** Erfolg, und das Neuladen danach zeigt eine neuere Mitgliedschaft: Die Erfolgsmeldung bleibt stehen. */
    @Test
    fun erfolgBleibtTrotzNeuererMitgliedschaft() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { SchluesselBlatt(m, blatt(m) { zu++ }) } }
        q.neuerStand = true
        compose.onNodeWithText("Ausgeben").performClick()
        compose.waitUntil { m.veraltet("ms-clara") }
        compose.waitForIdle()
        assertEquals("Schlüssel ausgegeben.", m.meldung?.text)
        assertEquals(1, zu)
    }

    /**
     * Keine Rechte mehr (42501) bei offenem Blatt: Das Fenster geht zu, die
     * Ablehnung steht auf der Seite, und kommen die Rechte wieder ("Noch
     * einmal"), geht das Blatt nicht von selbst wieder auf.
     */
    private fun ohneRechte(welches: MitgliedBlatt, knopf: String, vorbereiten: () -> Unit = {}) {
        val satz = "Das dürfen nur Vorstand und App Admin."
        val q = MitgliederAttrappe(schlicht = true, schreibfehler = satz)
        val m = mitglied(q)
        var blatt by mutableStateOf<MitgliedBlatt?>(welches)
        setze(dunkel = false) {
            MitgliedAnsicht(m, VerwaltungWege()) { blatt = it }
            if (blattErlaubt(m) { blatt = null }) blatt?.let { b ->
                BlattFenster(m::melden, weg = { blatt = null }) {
                    when (b) {
                        MitgliedBlatt.SCHLUESSEL -> SchluesselBlatt(m, it)
                        MitgliedBlatt.GEMEINSCHAFT -> GemeinschaftBlatt(m, it)
                    }
                }
            }
        }
        vorbereiten()
        compose.waitForIdle()
        q.ladefehler = satz
        q.ladefehlerCode = "42501"
        compose.onNodeWithText(knopf).performClick()
        compose.waitUntil { m.ohneStand }
        compose.waitForIdle()
        assertNull(blatt)
        compose.onNodeWithContentDescription("Schließen").assertDoesNotExist()
        compose.onNodeWithText(satz).assertExists()
        q.ladefehler = null
        q.ladefehlerCode = null
        runBlocking { m.laden() }
        compose.waitForIdle()
        assertEquals("clara", m.stand?.akte?.person?.id)
        assertNull(blatt)
        compose.onNodeWithContentDescription("Schließen").assertDoesNotExist()
    }

    @Test
    fun ohneRechteGehtDasSchluesselblattZu() = ohneRechte(MitgliedBlatt.SCHLUESSEL, "Ausgeben")

    @Test
    fun ohneRechteGehtDasGemeinschaftsblattZu() = ohneRechte(MitgliedBlatt.GEMEINSCHAFT, "Bilden") { partnerWaehlen() }

    /**
     * Erfolg, aber das Blatt schiebt sich noch zu (zu() entfernt es hier nicht)
     * und wird dabei wiederhergestellt: Der Knopf bleibt gesperrt, und das
     * wiederhergestellte Blatt schliesst sich gleich wieder.
     */
    @Test
    fun erfolgGiltErstNachDemSchliessen() {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q).geladen()
        val g = m.stand!!.first { it.code == "satzung" }
        var zu = 0
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent { TcmTheme(dunkel = false) { Blatt { FassungBlatt(m, g, FassungArt.NEU, blatt(m) { zu++ }) } } }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Satzung 2027")
        compose.onNodeWithText("Veröffentlichen").performClick()
        compose.waitForIdle()
        compose.onAllNodes(hasText("Veröffentlichen"))[1].performClick()
        compose.waitForIdle()
        assertEquals(1, zu)
        compose.onNodeWithText("Veröffentlichen").assertIsNotEnabled()
        wieder.emulateSavedInstanceStateRestore()
        compose.waitForIdle()
        compose.onNodeWithText("Veröffentlichen").assertIsNotEnabled()
        assertEquals(2, zu)
        assertEquals(1, q.aufrufe.size)
    }

    /** Waehrend des Speicherns schliesst das Kreuz nicht: die spaete Antwort gehoert zu diesem Blatt. */
    @Test
    fun kreuzSchliesstNichtWaehrendGespeichertWird() {
        val q = MitgliederAttrappe(schlicht = true)
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { SchluesselBlatt(m, blatt(m) { zu++ }) } }
        compose.onNodeWithText("Ausgeben").performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        compose.onNodeWithContentDescription("Schließen").performClick()
        compose.waitForIdle()
        assertEquals(0, zu)
        halten.complete(Unit)
        compose.waitForIdle()
        assertEquals(1, zu)
        // Bis das Blatt wirklich weg ist, bleibt es nach dem Erfolg gesperrt.
        compose.onNodeWithText("Ausgeben").assertIsNotEnabled()
    }

    /** Suchen und Kai als Partner waehlen. */
    private fun partnerWaehlen() {
        compose.onNodeWithContentDescription("Partner suchen").performTextInput("Kai")
        compose.waitUntil(3_000) { compose.onAllNodes(hasText("Kai Beispiel")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("Kai Beispiel").performClick()
    }

    private fun gemeinschaft(dunkel: Boolean) {
        val m = mitglied(MitgliederAttrappe(schlicht = true))
        setze(dunkel) { Blatt { GemeinschaftBlatt(m, blatt(m)) } }
        partnerWaehlen()
        compose.waitForIdle()
        compose.onNodeWithText("Der Beitrag wechselt für beide zum 01.01.2027. Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft.").assertExists()
        foto("verwaltung-gemeinschaft-${hd(dunkel)}")
    }

    @Test fun gemeinschaftHell() = gemeinschaft(dunkel = false)

    @Test fun gemeinschaftDunkel() = gemeinschaft(dunkel = true)

    @Test
    fun gemeinschaftSchonAbDiesemJahr() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        var zu = 0
        setze(dunkel = false) { Blatt { GemeinschaftBlatt(m, blatt(m) { zu++ }) } }
        partnerWaehlen()
        compose.waitForIdle()
        compose.onNodeWithText("Schon ab diesem Jahr").performClick()
        compose.waitForIdle()
        compose.onNodeWithText(MitgliederLogik.gemeinschaftSatz(true, "2026-12-22")).assertExists()
        compose.onNodeWithText("Bilden").performClick()
        compose.waitForIdle()
        assertEquals(1, zu)
        assertEquals("bilden ms-clara ms-kai a-paar korrektur=true", q.aufrufe.last())
    }

    /** Waehrend des Speicherns nimmt das Partnerblatt nichts an, sieht aber aus wie vorher. */
    @Test
    fun partnerblattSperrtBeimSpeichern() {
        val q = MitgliederAttrappe(schlicht = true)
        q.schreibenHalten = kotlinx.coroutines.CompletableDeferred()
        val m = mitglied(q)
        setze(dunkel = false) { Blatt { GemeinschaftBlatt(m, blatt(m)) } }
        partnerWaehlen()
        compose.waitForIdle()
        compose.onNodeWithText("Bilden").performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        compose.onNodeWithText("Ändern").performClick()
        compose.onNodeWithText("Schon ab diesem Jahr").performClick()
        // Auch TalkBack, das keinen Finger schickt.
        compose.onNodeWithText("Ändern").performSemanticsAction(SemanticsActions.OnClick)
        compose.onNodeWithText("Schon ab diesem Jahr").performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        compose.onNodeWithText("Kai Beispiel").assertExists()
        compose.onNodeWithText("Schon ab diesem Jahr").assertIsOff()
        compose.onNodeWithText("Bilden").assertIsNotEnabled()
    }

    /** Mehr als 8 Treffer: die ersten 8 und ein Satz, genauer zu suchen. */
    @Test
    fun partnersucheMitVielenTreffern() {
        val m = mitglied(MitgliederAttrappe(schlicht = true))
        setze(dunkel = false) { Blatt { GemeinschaftBlatt(m, blatt(m)) } }
        compose.onNodeWithContentDescription("Partner suchen").performTextInput("viele")
        compose.waitUntil(3_000) { compose.onAllNodes(hasText(MitgliederLogik.MEHR_TREFFER)).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(8, compose.onAllNodes(hasText("Person", substring = true)).fetchSemanticsNodes().size)
    }

    /** Ohne Treffer "Niemand gefunden."; ein Suchfehler verschwindet mit dem Leeren des Felds. */
    @Test
    fun partnersucheOhneTrefferUndLeeresFeld() {
        val q = MitgliederAttrappe(schlicht = true)
        val m = mitglied(q)
        setze(dunkel = false) { Blatt { GemeinschaftBlatt(m, blatt(m)) } }
        compose.onNodeWithContentDescription("Partner suchen").performTextInput("Zzz")
        compose.waitUntil(3_000) { compose.onAllNodes(hasText("Niemand gefunden.")).fetchSemanticsNodes().isNotEmpty() }
        q.ladefehler = "Keine Verbindung."
        compose.onNodeWithContentDescription("Partner suchen").performTextReplacement("Kai")
        compose.waitUntil(3_000) { compose.onAllNodes(hasText("Keine Verbindung.")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("Niemand gefunden.").assertDoesNotExist()
        compose.onNodeWithContentDescription("Partner suchen").performTextReplacement("")
        compose.waitForIdle()
        compose.onNodeWithText("Keine Verbindung.").assertDoesNotExist()
    }

    private fun zuruecknehmen(dunkel: Boolean) {
        val m = ForderungModell(MitgliederAttrappe(), "f-2").geladen()
        setze(dunkel) { Blatt { ZuruecknehmenBlatt(m, Ruecknahme("z-f-2", "erlassen"), blatt(m)) } }
        compose.onNodeWithText("Danach ist die Forderung wieder offen.").assertExists()
        foto("verwaltung-zuruecknehmen-${hd(dunkel)}")
    }

    @Test fun zuruecknehmenHell() = zuruecknehmen(dunkel = false)

    /**
     * Nach der Ablehnung "inzwischen eine andere Buchung" laedt die Seite neu.
     * Ein zweiter Tipp nimmt weiter die Zahlung beim Oeffnen zurueck, nicht die
     * neue, die im Blatt nie zu sehen war.
     */
    @Test
    fun zweiterTippNimmtDieZahlungBeimOeffnen() {
        val q = MitgliederAttrappe(schreibfehler = "Inzwischen gibt es eine andere Buchung.")
        val m = ForderungModell(q, "f-1").geladen()
        setze(dunkel = false) { Blatt { ZuruecknehmenBlatt(m, Ruecknahme("z-f-1", "bezahlt"), blatt(m)) } }
        q.zahlungsNachtrag = "-neu"
        compose.onNodeWithContentDescription("Grund").performTextReplacement("Doppelt")
        compose.onAllNodes(hasText("Zahlung zurücknehmen"))[1].performClick()
        compose.waitUntil { compose.onAllNodes(hasText("Inzwischen gibt es eine andere Buchung.")).fetchSemanticsNodes().isNotEmpty() }
        compose.waitUntil { m.stand?.ruecknehmbareZahlungId == "z-f-1-neu" }
        compose.onAllNodes(hasText("Zahlung zurücknehmen"))[1].performClick()
        compose.waitUntil { q.aufrufe.size == 2 }
        assertEquals(listOf("zuruecknehmen f-1 z-f-1 Doppelt", "zuruecknehmen f-1 z-f-1 Doppelt"), q.aufrufe)
    }

    @Test fun zuruecknehmenDunkel() = zuruecknehmen(dunkel = true)

    private fun staffel(dunkel: Boolean) {
        val m = BeitragsartenModell(MitgliederAttrappe(), uhr = { MitgliederAttrappe.JETZT }).geladen()
        setze(dunkel) { Blatt { StaffelBlatt(m, m.stand!!.first(), blatt(m)) } }
        compose.onNodeWithText(MitgliederLogik.STAFFEL_SATZ).assertExists()
        compose.onNodeWithContentDescription("Zeile 1 entfernen").assertExists()
        foto("verwaltung-staffel-${hd(dunkel)}")
    }

    @Test fun staffelHell() = staffel(dunkel = false)

    /** Alle Zeilen entfernt und dann gedreht: Die leere Staffel bleibt leer. */
    @Test
    fun leereStaffelUeberstehtDrehung() {
        val m = BeitragsartenModell(MitgliederAttrappe(), uhr = { MitgliederAttrappe.JETZT }).geladen()
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent { TcmTheme(dunkel = false) { Blatt { StaffelBlatt(m, m.stand!!.first(), blatt(m)) } } }
        compose.onNodeWithText("Zeile entfernen").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Zeile entfernen").assertDoesNotExist()
        wieder.emulateSavedInstanceStateRestore()
        compose.waitForIdle()
        compose.onNodeWithText("Zeile entfernen").assertDoesNotExist()
        compose.onNodeWithText("Speichern").assertIsEnabled()
    }

    /** Zeile hinzufuegen und gleich wieder entfernen ist keine Aenderung: kein Schutz, kein Speichern. */
    @Test
    fun staffelHinzufuegenUndEntfernenIstKeineAenderung() {
        val m = BeitragsartenModell(MitgliederAttrappe(), uhr = { MitgliederAttrappe.JETZT }).geladen()
        lateinit var offen: de.tcmuckensturm.app.bildschirme.Blatt
        setze(dunkel = false) { Blatt { StaffelBlatt(m, m.stand!!.first(), blatt(m).also { offen = it }) } }
        val vorher = compose.onAllNodes(hasText("Zeile entfernen")).fetchSemanticsNodes().size
        compose.onNodeWithText("Zeile hinzufügen").performClick()
        compose.waitForIdle()
        assertTrue(offen.ungesichert)
        compose.onAllNodes(hasText("Zeile entfernen"))[vorher].performClick()
        compose.waitForIdle()
        assertEquals(false, offen.ungesichert)
    }

    /** Waehrend des Speicherns sind die Eingaben gesperrt; scheitert es, bleibt das Blatt mit den Eingaben offen. */
    @Test
    fun rechtstextBearbeitenSperrtUndBleibtBeiFehlerOffen() {
        val q = MitgliederAttrappe(schreibfehler = "Inzwischen hat jemand anderes den Text geändert.")
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = RechtstexteModell(q).geladen()
        var zu = 0
        setze(dunkel = false) {
            Blatt { FassungBlatt(m, m.stand!!.first { it.code == "datenschutz" }, FassungArt.BEARBEITEN, blatt(m) { zu++ }) }
        }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Datenschutz neu")
        compose.onNodeWithText("Speichern").performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Zu spät")
        halten.complete(Unit)
        compose.waitUntil { compose.onAllNodes(hasText("Inzwischen hat jemand anderes den Text geändert.")).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(0, zu)
        assertEquals(listOf("aendern r-datenschutz-1 1 Datenschutz neu"), q.aufrufe)
        compose.onNodeWithContentDescription("Titel").assertIsEnabled()
        compose.onNodeWithText("Datenschutz neu").assertExists()
    }

    @Test fun staffelDunkel() = staffel(dunkel = true)

    /**
     * Eine Drehung waehrend "Veröffentlichen": Das wiederhergestellte Blatt ist
     * gesperrt (kein zweites Veroeffentlichen) und schliesst bei Erfolg.
     */
    @Test
    fun veroeffentlichenUeberstehtDrehung() {
        val q = MitgliederAttrappe()
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = RechtstexteModell(q).geladen()
        val g = m.stand!!.first { it.code == "satzung" }
        var zu = 0
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent { TcmTheme(dunkel = false) { Blatt { FassungBlatt(m, g, FassungArt.NEU, blatt(m) { zu++ }) } } }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Satzung 2027")
        compose.onNodeWithText("Veröffentlichen").performClick()
        compose.waitForIdle()
        compose.onAllNodes(hasText("Veröffentlichen"))[1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        wieder.emulateSavedInstanceStateRestore()
        compose.onNodeWithText("Veröffentlichen").assertIsNotEnabled()
        halten.complete(Unit)
        compose.waitForIdle()
        assertEquals(1, zu)
        assertEquals(listOf("anlegen satzung Satzung 2027 mitglieder"), q.aufrufe)
    }

    /**
     * Die Antwort kommt genau zwischen Abbau und Wiederaufbau des Blatts (die
     * Freigabe im onDispose, das nach dem des Blatts laeuft): Das
     * wiederhergestellte Blatt holt sie trotzdem ab und schliesst.
     */
    @Test
    fun antwortZwischenAbbauUndAufbau() {
        val q = MitgliederAttrappe()
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = RechtstexteModell(q).geladen()
        val g = m.stand!!.first { it.code == "satzung" }
        var zu = 0
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent {
            TcmTheme(dunkel = false) {
                Blatt {
                    androidx.compose.runtime.DisposableEffect(Unit) { onDispose { halten.complete(Unit) } }
                    FassungBlatt(m, g, FassungArt.NEU, blatt(m) { zu++ })
                }
            }
        }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Satzung 2027")
        compose.onNodeWithText("Veröffentlichen").performClick()
        compose.waitForIdle()
        compose.onAllNodes(hasText("Veröffentlichen"))[1].performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        wieder.emulateSavedInstanceStateRestore()
        compose.waitForIdle()
        assertEquals(1, zu)
        assertEquals(listOf("anlegen satzung Satzung 2027 mitglieder"), q.aufrufe)
    }

    /** Dasselbe mit einer Ablehnung: Sie steht im Blatt, nicht verdeckt oben auf der Seite. */
    @Test
    fun ablehnungZwischenAbbauUndAufbau() {
        val q = MitgliederAttrappe(schreibfehler = "Diesen Text hat inzwischen jemand anderes geändert.")
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = RechtstexteModell(q).geladen()
        val g = m.stand!!.first { it.code == "datenschutz" }
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent {
            TcmTheme(dunkel = false) {
                Blatt {
                    androidx.compose.runtime.DisposableEffect(Unit) { onDispose { halten.complete(Unit) } }
                    FassungBlatt(m, g, FassungArt.BEARBEITEN, blatt(m))
                }
            }
        }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Datenschutz neu")
        compose.onNodeWithText("Speichern").performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        wieder.emulateSavedInstanceStateRestore()
        compose.waitForIdle()
        compose.onNodeWithText("Diesen Text hat inzwischen jemand anderes geändert.").assertExists()
        assertNull(m.meldung)
    }

    /** Dasselbe mit einer Ablehnung: Sie steht im wiederhergestellten Blatt. */
    @Test
    fun ablehnungNachDrehungImBlatt() {
        val q = MitgliederAttrappe(schreibfehler = "Diesen Text hat inzwischen jemand anderes geändert.")
        val halten = kotlinx.coroutines.CompletableDeferred<Unit>()
        q.schreibenHalten = halten
        val m = RechtstexteModell(q).geladen()
        val g = m.stand!!.first { it.code == "datenschutz" }
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent { TcmTheme(dunkel = false) { Blatt { FassungBlatt(m, g, FassungArt.BEARBEITEN, blatt(m)) } } }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Datenschutz neu")
        compose.onNodeWithText("Speichern").performClick()
        compose.waitUntil { q.aufrufe.isNotEmpty() }
        wieder.emulateSavedInstanceStateRestore()
        halten.complete(Unit)
        compose.waitUntil { compose.onAllNodes(hasText("Diesen Text hat inzwischen jemand anderes geändert.")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithText("Speichern").assertIsEnabled()
    }

    /**
     * Nach einer Drehung (oder groesserer Schrift) zaehlt weiter die Fassung beim
     * Oeffnen: Hat inzwischen jemand anderes den Text geaendert, lehnt die
     * Datenbank ab, statt dass die Eingaben ihn still ueberschreiben.
     */
    @Test
    fun nachDerDrehungZaehltDieFassungBeimOeffnen() {
        val q = MitgliederAttrappe(schreibfehler = "Diesen Text hat inzwischen jemand anderes geändert.")
        val m = RechtstexteModell(q).geladen()
        val alt = m.stand!!.first { it.code == "datenschutz" }
        var g by mutableStateOf(alt)
        val wieder = androidx.compose.ui.test.junit4.StateRestorationTester(compose)
        wieder.setContent { TcmTheme(dunkel = false) { Blatt { FassungBlatt(m, g, FassungArt.BEARBEITEN, blatt(m)) } } }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Datenschutz neu")
        // Inzwischen hat jemand anderes Fassung 2 gespeichert, und die Seite hat neu geladen.
        g = alt.copy(aktiv = alt.aktiv!!.copy(id = "r-datenschutz-2", fassung = 2, titel = "Vom PC"))
        wieder.emulateSavedInstanceStateRestore()
        compose.onNodeWithText("Datenschutz neu").assertExists()
        compose.onNodeWithText("Speichern").performClick()
        compose.waitUntil { compose.onAllNodes(hasText("Diesen Text hat inzwischen jemand anderes geändert.")).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(listOf("aendern r-datenschutz-1 1 Datenschutz neu"), q.aufrufe)
        // Auch die Ablehnung uebersteht eine weitere Drehung.
        wieder.emulateSavedInstanceStateRestore()
        compose.onNodeWithText("Diesen Text hat inzwischen jemand anderes geändert.").assertExists()
    }

    private fun fassung(dunkel: Boolean) {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        setze(dunkel) { Blatt { FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, blatt(m)) } }
        compose.onNodeWithText(MitgliederLogik.MD_HILFE).assertExists()
        foto("verwaltung-fassung-${hd(dunkel)}")
    }

    @Test fun fassungHell() = fassung(dunkel = false)

    @Test fun fassungDunkel() = fassung(dunkel = true)

    /**
     * Doppelte Schrift: "Gilt für" als Kapseln, die umbrechen statt abzuschneiden.
     * Belegt durch das Foto; die Textmasse unter Robolectric melden auch bei
     * vollstaendig sichtbaren Kapseln einen Ueberlauf.
     */
    @Test
    @Config(fontScale = 2.0f)
    fun fassungGrosseSchrift() {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        setze(dunkel = false) { Blatt { FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, blatt(m)) } }
        compose.onNodeWithText(MitgliederLogik.FASSUNG_SATZ).performScrollTo()
        compose.onNodeWithText("Mitglieder").assertIsDisplayed()
        compose.onNodeWithText("Alle mit Zugang").assertIsDisplayed()
        foto("verwaltung-fassung-schrift-200")
    }

    @Test
    fun veroeffentlichenFragtErst() {
        val q = MitgliederAttrappe()
        val m = RechtstexteModell(q).geladen()
        var zu = 0
        setze(dunkel = false) { Blatt { FassungBlatt(m, m.stand!!.first { it.code == "satzung" }, FassungArt.NEU, blatt(m) { zu++ }) } }
        compose.onNodeWithContentDescription("Titel").performTextReplacement("Satzung 2027")
        compose.onNodeWithText("Veröffentlichen").performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Neue Fassung veröffentlichen?").assertIsDisplayed()
        assertEquals(emptyList<String>(), q.aufrufe)
        compose.onAllNodes(hasText("Veröffentlichen"))[1].performClick()
        compose.waitForIdle()
        assertEquals(1, zu)
        assertEquals(listOf("anlegen satzung Satzung 2027 mitglieder"), q.aufrufe)
    }

    // ---- Schliessen ---------------------------------------------------------------------

    /** Das echte Fenster (ModalBottomSheet) mit dem Formular einer neuen Fassung. */
    private fun fassungImFenster(zu: () -> Unit) {
        val m = RechtstexteModell(MitgliederAttrappe()).geladen()
        var offen by mutableStateOf(true)
        compose.setContent {
            TcmTheme(dunkel = false) {
                if (offen) {
                    BlattFenster(m::melden, weg = {
                        zu()
                        offen = false
                    }) { blatt ->
                        FassungBlatt(m, m.stand!!.first { it.code == "datenschutz" }, FassungArt.BEARBEITEN, blatt)
                    }
                }
            }
        }
        compose.waitForIdle()
    }

    @Test
    fun zurueckMitEingabenFragtErst() {
        var zu = 0
        fassungImFenster { zu++ }
        // Bearbeiten vergibt die naechste Fassungsnummer; das Blatt sagt es.
        compose.onNodeWithText(MitgliederLogik.BEARBEITEN_SATZ).assertExists()
        compose.onNodeWithText(MitgliederLogik.FASSUNG_SATZ).assertDoesNotExist()
        compose.onNodeWithContentDescription("Titel").performTextInput(" neu")
        compose.waitForIdle()
        Espresso.pressBack()
        compose.waitForIdle()
        assertEquals(0, zu)
        compose.onNodeWithText("Änderungen verwerfen?").assertIsDisplayed()
    }

    @Test
    fun zurueckOhneEingabenSchliesst() {
        var zu = 0
        fassungImFenster { zu++ }
        Espresso.pressBack()
        compose.waitForIdle()
        assertEquals(1, zu)
    }
}
