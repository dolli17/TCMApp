package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.click
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.captureRoboImage
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.Beispiele
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Bildschirmfotos des Tabs Plaetze ohne Geraet und ohne Netz (Robolectric +
 * Roborazzi, Beispieldaten aus PlatzAttrappe), hell und dunkel.
 *
 * `./gradlew test` zeichnet nur; die PNGs nach apps/android/docs schreibt
 * `./gradlew :app:recordRoborazziLokalDebug`. Das Blatt erscheint ohne
 * ModalBottomSheet (eigenes Fenster), als Flaeche mit runden Ecken oben.
 */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-xxhdpi")
class PlaetzeBildschirmfotoTest {
    @get:Rule val compose = createComposeRule()

    private fun modell(platzrechte: Boolean = false) = PlaetzeModell(
        quelle = PlatzAttrappe(platzrechte = platzrechte),
        uhr = { PlatzAttrappe.JETZT },
        live = false,
    ).also { runBlocking { it.laden() } }

    private fun foto(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    /** Das Blatt, wie es ueber dem Plan liegt. */
    @Composable
    private fun Blatt(m: PlaetzeModell, fenster: Fenster) {
        val f = TcmTheme.farben
        Box(Modifier.fillMaxSize().background(f.ink.copy(alpha = 0.32f)).background(f.bg.copy(alpha = 0.5f))) {
            Column(
                Modifier
                    .padding(top = 24.dp)
                    .fillMaxSize()
                    .clip(RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt))
                    .background(f.surf),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.padding(vertical = 14.dp).size(32.dp, 4.dp).background(f.line2, RoundedCornerShape(2.dp)))
                Box(Modifier.fillMaxWidth()) { BuchungsblattInhalt(m, fenster, Blatt()) }
            }
        }
    }

    // ---- Plan ---------------------------------------------------------------------------------

    /** Der Belegungsplan mit einer Auswahl - darunter die Leiste mit "Buchen". */
    private fun raster(): PlaetzeModell = modell().also {
        it.auswahl = Auswahl("p2", 17 * 60 + 30, 21 * 60)
    }

    @Composable
    private fun Plan(m: PlaetzeModell) = PlaetzeInhalt(m, spiele = spiele(), zustand = PlaetzeZustand(), glocke = { GlockeKnopf(2) {} })

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun rasterHell() = raster().let { m -> foto("plaetze-raster-hell", dunkel = false) { Plan(m) } }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun rasterDunkel() = raster().let { m -> foto("plaetze-raster-dunkel", dunkel = true) { Plan(m) } }

    /** Wie auf dem Telefon: Kopf, Tagesleiste, Legende und der Anfang des Rasters. */
    @Test
    fun rasterTelefon() = modell().let { m -> foto("plaetze-raster-telefon", dunkel = false) { Plan(m) } }

    @Test
    fun wunschVonStartUeberstehtLadefehler() {
        val quelle = PlatzAttrappe(fehler = "Keine Verbindung zum Server.")
        val m = PlaetzeModell(quelle = quelle, uhr = { PlatzAttrappe.JETZT }, live = false)
        val zustand = PlaetzeZustand().apply { oeffne(PlaetzeZiel.Plan(Platzwunsch(m.datum, "p1", 1050))) }
        compose.setContent { TcmTheme(dunkel = false) { PlaetzeInhalt(m, zustand = zustand) } }
        compose.waitForIdle()
        assertNull(m.fenster)

        quelle.fehler = null
        compose.onNodeWithText("Noch einmal").performClick()
        compose.waitForIdle()
        val blatt = m.fenster as Fenster.Buchen
        assertEquals("p1", blatt.platzId)
        assertEquals(1050, blatt.start)
        assertNull(zustand.wunsch)
    }

    @Test
    fun freieZeitenBisInsBlatt() {
        val m = modell()
        compose.setContent { TcmTheme(dunkel = false) { Plan(m) } }
        compose.onNode(hasContentDescription("Nur freie Zeiten")).performScrollTo().performClick()
        val wahl = compose.onNode(hasContentDescription("Platz 2 um 17:30 wählen"))
        wahl.performScrollTo().performClick()
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("../docs/plaetze-freie-zeiten.png")
        val buchen = compose.onNode(hasContentDescription("Platz 2 um 17:30 Uhr buchen"))
        assertTrue(
            "Die Buchungsleiste darf die gewählte Zeit nicht verdecken",
            wahl.fetchSemanticsNode().boundsInRoot.bottom <= buchen.fetchSemanticsNode().boundsInRoot.top,
        )
        buchen.performClick()
        compose.waitForIdle()
        val blatt = m.fenster as Fenster.Buchen
        assertEquals("p2", blatt.platzId)
        assertEquals(17 * 60 + 30, blatt.start)
        assertEquals(PlatzAttrappe.TAG, blatt.tag)
    }

    @Test
    fun gebucht() = modell().let { m ->
        m.meldung = Hinweis(true, "Platz gebucht.", buchung = Buchungsinfo("Platz 1 ist gebucht", "Donnerstag, 29.10. · 16:00 – 17:00"))
        foto("plaetze-gebucht", dunkel = false) { Plan(m) }
    }

    /** Schrift 200 %: Kopf, Tagesleiste und Legende ohne abgeschnittene Texte. */
    @Test
    @Config(qualifiers = "w412dp-h1600dp-xxhdpi", fontScale = 2f)
    fun rasterSchrift200() = modell().let { m -> foto("plaetze-schrift-200", dunkel = false) { Plan(m) } }

    /** Zehn Plaetze am schmalen Telefon: Spalten 34 breit, man wischt waagerecht; die Zeitspalte bleibt. */
    @Test
    @Config(qualifiers = "w360dp-h915dp-xxhdpi")
    fun rasterWischen() {
        val q = PlatzAttrappe().also { a -> a.plaetze = (1..10).map { AktiverPlatz("p$it", "Platz $it", "P$it", it) } }
        val m = PlaetzeModell(quelle = q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        foto("plaetze-raster-wischen", dunkel = false) { Plan(m) }
    }

    /** Ist die Uhrzeit ohnehin im Bild, bleiben Titel, Reiter und Tage beim Oeffnen stehen. */
    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun rasterRolltNurBeiBedarf() {
        val m = modell()
        compose.setContent { TcmTheme(dunkel = false) { Plan(m) } }
        compose.waitForIdle()
        compose.onNodeWithText("Plätze").assertIsDisplayed()
    }

    /** Heute rollt der Plan zur Uhrzeit, wenn sie unter dem Rand liegt; der Kopf mit den Nummern bleibt dabei oben stehen. */
    @Test
    @Config(qualifiers = "w412dp-h640dp-xxhdpi")
    fun rasterKopfBleibtStehen() {
        val m = modell()
        compose.setContent { TcmTheme(dunkel = false) { Plan(m) } }
        compose.waitForIdle()
        val kopf = compose.onNode(hasContentDescription("Platz 1")).fetchSemanticsNode().boundsInRoot
        val wurzel = compose.onRoot().fetchSemanticsNode().boundsInRoot
        assertEquals(wurzel.top, kopf.top, 1f)
        // Die Seite ist tatsaechlich gerollt: der Titel liegt oberhalb des Bildes.
        assertTrue(compose.onNodeWithText("Plätze").fetchSemanticsNode().positionInRoot.y < wurzel.top)
    }

    /**
     * Der stehende Kopf faengt Tipps selbst ab: liegt nach dem Rollen eine freie Zeit unter
     * den Platznummern, waehlt ein Tipp auf den Kopf sie nicht unsichtbar aus.
     */
    @Test
    @Config(qualifiers = "w412dp-h400dp-xxhdpi")
    fun rasterKopfFaengtTippsAb() {
        val m = modell()
        compose.setContent { TcmTheme(dunkel = false) { Plan(m) } }
        compose.waitForIdle()
        compose.onRoot().performTouchInput { repeat(4) { swipeUp() } }
        compose.waitForIdle()
        val kopf = compose.onNode(hasContentDescription("Platz 2")).fetchSemanticsNode().boundsInRoot
        val wurzel = compose.onRoot().fetchSemanticsNode().boundsInRoot
        assertEquals(wurzel.top, kopf.top, 1f)
        compose.onNode(hasContentDescription("Platz 2")).performTouchInput { click(center) }
        compose.waitForIdle()
        assertNull(m.auswahl)
        assertNull(m.fenster)
    }

    // ---- Meine & offene Spiele ------------------------------------------------------------------

    private fun spiele(): SpieleModell = SpieleModell(SpieleAttrappe(), uhr = { Beispiele.jetzt }, live = false).also { runBlocking { it.laden() } }

    @Composable
    private fun Spiele(s: SpieleModell, offeneZuerst: Boolean = false) = PlaetzeInhalt(
        modell(),
        spiele = s,
        zustand = PlaetzeZustand().also { z -> z.oeffne(PlaetzeZiel.Spiele(offeneZuerst)) },
        glocke = { GlockeKnopf(2) {} },
    )

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun spieleHell() = spiele().let { s -> foto("plaetze-spiele-hell", dunkel = false) { Spiele(s) } }

    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun spieleDunkel() = spiele().let { s -> foto("plaetze-spiele-dunkel", dunkel = true) { Spiele(s) } }

    /** Ueber "Mitspielen" von Home: die offenen Spiele oben (U75). */
    @Test
    fun spieleOffeneZuerst() {
        val s = spiele()
        compose.setContent { TcmTheme(dunkel = false) { Spiele(s, offeneZuerst = true) } }
        compose.waitForIdle()
        val offen = compose.onNodeWithText("Offene Spiele").fetchSemanticsNode().positionInRoot.y
        val meine = compose.onNodeWithText("Deine Termine").fetchSemanticsNode().positionInRoot.y
        assertTrue(offen < meine)
    }

    @Test
    fun spielErstNachBeidenListenAlsGeschlossenMelden() {
        val s = spiele()
        s.inhalt = SpieleInhalt(Abschnitt.Fehler("Termine nicht geladen."), Abschnitt.Wert(emptyList()))
        compose.setContent {
            TcmTheme(dunkel = false) { SpieleAbschnitte(s, offeneZuerst = true, zuBelegung = {}, spiel = "ziel") {} }
        }
        compose.onNodeWithText("Termine nicht geladen.").assertExists()
        val hinweis = compose.onNodeWithText("Dieses Spiel ist nicht mehr offen.")
        hinweis.assertDoesNotExist()
        compose.runOnIdle { s.inhalt = SpieleInhalt(Abschnitt.Wert(emptyList()), Abschnitt.Wert(emptyList())) }
        hinweis.assertExists()
    }

    /** Ein eigener Termin oeffnet seine Karte, ohne den Plan der Belegung umzustellen. */
    @Test
    fun spieleTerminOeffnetKarte() {
        val m = modell().also { it.waehleTag(PlaetzeLogik.verschiebe(PlatzAttrappe.TAG, 1)) }
        val q = SpieleAttrappe()
        // Der eigene Termin der Spiele liegt am Tag der Attrappe.
        q.termine = listOf(Beispiele.termine[0].copy(belegungId = "eigen", beginn = PlatzAttrappe.EIGENE.beginn, ende = PlatzAttrappe.EIGENE.ende))
        val s = SpieleModell(q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        val karte = PlaetzeModell(quelle = PlatzAttrappe(), uhr = { PlatzAttrappe.JETZT }, live = false)
        val zustand = PlaetzeZustand().also { it.oeffne(PlaetzeZiel.Spiele(false, "eigen")) }
        compose.setContent {
            TcmTheme(dunkel = false) {
                PlaetzeInhalt(
                    m,
                    spiele = s,
                    zustand = zustand,
                    karteVonAussen = karte,
                )
            }
        }
        compose.waitForIdle()
        compose.onNode(hasContentDescription("Platz 3 · Einzel", substring = true)).performClick()
        compose.waitForIdle()
        // Der Plan bleibt auf seinem Tag
        assertEquals(PlaetzeLogik.verschiebe(PlatzAttrappe.TAG, 1), m.datum)
        // Das Blatt geht auf: die eigene Buchung des Termins, auf ihrem Tag geladen
        val fenster = karte.fenster as Fenster.Bestehend
        assertEquals("eigen", fenster.belegung.belegungId)
        // Ein Austragen darf jetzt keine Warnung zum früheren Link erzeugen.
        assertNull(zustand.spiel)
        assertEquals(PlatzAttrappe.TAG, fenster.tag)
        // ... und steht im Bild: die Kopfzeile des Blatts gibt es nur dort.
        compose.onNodeWithText("Platz 1 · Donnerstag, 29. Oktober", substring = true).assertExists()
    }

    /** "Mitspielen" ruft join_booking; danach steht die Rueckmeldung im Modell. */
    @Test
    fun spieleMitspielen() {
        val q = SpieleAttrappe()
        val s = SpieleModell(q, uhr = { Beispiele.jetzt }, live = false).also { runBlocking { it.laden() } }
        compose.setContent { TcmTheme(dunkel = false) { Spiele(s) } }
        compose.waitForIdle()
        compose.onNode(hasContentDescription("Mitspielen: Doppel", substring = true)).performScrollTo().performClick()
        compose.waitForIdle()
        assertEquals(listOf("o1"), q.beigetreten)
    }

    /** Eine freie Flaeche antippen waehlt aus; das eigene Spiel oeffnet das Blatt. */
    @Test
    fun rasterTippen() {
        val m = modell()
        compose.setContent { TcmTheme(dunkel = false) { Plan(m) } }
        compose.waitForIdle()
        compose.onAllNodes(hasContentDescription("frei von", substring = true))[0].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        assertNotNull(m.auswahl)
        compose.onNode(hasContentDescription("deine Buchung", substring = true)).performScrollTo().performClick()
        compose.waitForIdle()
        assertNotNull(m.fenster)
    }

    // ---- Blatt --------------------------------------------------------------------------------

    private val buchen = Fenster.Buchen("p2", "Platz 2", PlatzAttrappe.TAG, stunde = 17 * 60, start = 1020)

    @Test
    fun buchenHell() = modell(platzrechte = true).let { m ->
        foto("plaetze-buchen-hell", dunkel = false) { Blatt(m, buchen) }
    }

    @Test
    fun buchenDunkel() = modell(platzrechte = true).let { m ->
        foto("plaetze-buchen-dunkel", dunkel = true) { Blatt(m, buchen) }
    }

    private val eigene = Fenster.Bestehend(PlatzAttrappe.EIGENE, "Platz 1", PlatzAttrappe.TAG)

    @Test
    fun eigeneBuchungHell() = modell().let { m ->
        foto("plaetze-eigene-buchung-hell", dunkel = false) { Blatt(m, eigene) }
    }

    @Test
    fun eigeneBuchungDunkel() = modell().let { m ->
        foto("plaetze-eigene-buchung-dunkel", dunkel = true) { Blatt(m, eigene) }
    }

    @Test
    fun mitspielen() = modell().let { m ->
        foto("plaetze-mitspielen", dunkel = true) { Blatt(m, Fenster.Bestehend(PlatzAttrappe.SUCHT, "Platz 4", PlatzAttrappe.TAG)) }
    }

    // ---- Namen in der Belegung aus (TCM-120) ---------------------------------------------------

    private fun ohneNamen(): PlaetzeModell = PlaetzeModell(
        quelle = PlatzAttrappe().also { it.belegung = it.belegung + PlatzAttrappe.OHNE_NAMEN },
        uhr = { PlatzAttrappe.JETZT },
        live = false,
    ).also { runBlocking { it.laden() } }

    /** Im Raster "Gebucht" mit der Art darunter; TalkBack sagt "gebucht, Einzel" statt eines Namens. */
    @Test
    @Config(qualifiers = "w412dp-h1300dp-xxhdpi")
    fun rasterOhneNamen() {
        val m = ohneNamen()
        foto("plaetze-raster-ohne-namen", dunkel = false) { Plan(m) }
        compose.onNode(hasContentDescription("20:00 bis 21:00 Uhr, gebucht, Einzel", substring = true)).assertExists()
    }

    /** Das Blatt einer Buchung ohne Namen: Zeit und "Einzel · gebucht", keine Spielerliste, keine Knoepfe. */
    @Test
    fun blattOhneNamen() {
        val m = ohneNamen()
        foto("plaetze-ohne-namen", dunkel = false) { Blatt(m, Fenster.Bestehend(PlatzAttrappe.OHNE_NAMEN, "Platz 4", PlatzAttrappe.TAG)) }
        compose.onNodeWithText("Einzel · gebucht").assertExists()
        assertTrue(compose.onAllNodes(hasText("Spieler")).fetchSemanticsNodes().isEmpty())
        assertTrue(compose.onAllNodes(hasText("Mitspielen")).fetchSemanticsNodes().isEmpty())
        assertTrue(compose.onAllNodes(hasText("Buchung stornieren")).fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun sperrung() = modell(platzrechte = true).let { m ->
        foto("plaetze-sperrung", dunkel = false) { Blatt(m, Fenster.Bestehend(PlatzAttrappe.SPERRE, "Platz 3", PlatzAttrappe.TAG)) }
    }

    // ---- Weitere Ansichten des Blatts ---------------------------------------------------

    /** Zweiter Schritt beim Stornieren: rot gefuellt neben "Abbrechen". */
    @Test
    fun stornierenBestaetigen() = modell().let { m ->
        fotoNach("plaetze-stornieren-bestaetigen", dunkel = false, { Blatt(m, eigene) }) {
            compose.onNodeWithText("Buchung stornieren").performClick()
        }
    }

    /** Wer mitspielt, traegt sich im Blatt wieder aus. Das storniert alles, deshalb erst nach der Rueckfrage. */
    @Test
    fun austragen() {
        val q = PlatzAttrappe()
        val m = PlaetzeModell(quelle = q, uhr = { PlatzAttrappe.JETZT }, live = false).also { runBlocking { it.laden() } }
        val dabei = Fenster.Bestehend(PlatzAttrappe.FREMD.copy(binDabei = true), "Platz 3", PlatzAttrappe.TAG)
        fotoNach("plaetze-austragen", dunkel = false, { Blatt(m, dabei) }) {
            compose.onNodeWithText("Mich austragen").performClick()
        }
        assertTrue(q.geschrieben.isEmpty())
        compose.onNodeWithText("Austragen und stornieren").performClick()
        compose.waitForIdle()
        assertEquals(listOf("leave_booking:fremd"), q.geschrieben)
    }

    @Test
    fun umsetzenHell() = modell(platzrechte = true).let { m ->
        fotoNach("plaetze-umsetzen-hell", dunkel = false, { Blatt(m, eigene) }) {
            compose.onNodeWithText("Umsetzen").performScrollTo().performClick()
        }
    }

    @Test
    fun umsetzenDunkel() = modell(platzrechte = true).let { m ->
        fotoNach("plaetze-umsetzen-dunkel", dunkel = true, { Blatt(m, eigene) }) {
            compose.onNodeWithText("Umsetzen").performScrollTo().performClick()
        }
    }

    @Test
    fun sperrungBearbeiten() = modell(platzrechte = true).let { m ->
        fotoNach("plaetze-sperrung-bearbeiten", dunkel = false, { Blatt(m, Fenster.Bestehend(PlatzAttrappe.SPERRE, "Platz 3", PlatzAttrappe.TAG)) }) {
            compose.onNodeWithText("Sperrung bearbeiten").performClick()
        }
    }

    @Test
    fun stattdessenSperren() = modell(platzrechte = true).let { m ->
        fotoNach("plaetze-sperren", dunkel = false, { Blatt(m, buchen) }) {
            compose.onNodeWithText("Stattdessen sperren").performScrollTo().performClick()
        }
    }

    // ---- Mitspielersuche mit Filter ------------------------------------------------------

    /** Zeichnet erst, dann wird im Blatt getippt, dann fotografiert. */
    private fun fotoNach(name: String, dunkel: Boolean, inhalt: @Composable () -> Unit, tippen: () -> Unit) {
        compose.setContent { TcmTheme(dunkel = dunkel) { inhalt() } }
        compose.waitForIdle()
        tippen()
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("../docs/$name.png")
    }

    /** Die beiden Griffe des LK-Schiebers. */
    private fun lkSchieber(von: Float, bis: Float) {
        val griffe = compose.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.SetProgress))
        griffe[0].performSemanticsAction(SemanticsActions.SetProgress) { it(von) }
        griffe[1].performSemanticsAction(SemanticsActions.SetProgress) { it(bis) }
    }

    private fun buchenMitFilter(name: String, dunkel: Boolean) = modell().let { m ->
        fotoNach(name, dunkel, { Blatt(m, buchen) }) {
            compose.onNodeWithText("Mitspieler gesucht").performClick()
            compose.waitForIdle()
            lkSchieber(100f, 160f)
            compose.onNodeWithText("Herren").performClick()
            compose.onNodeWithText("1 ist die beste, 25 die schwächste").performScrollTo()
        }
    }

    @Test
    fun buchenMitFilterHell() = buchenMitFilter("plaetze-suchfilter-buchen-hell", dunkel = false)

    @Test
    fun buchenMitFilterDunkel() = buchenMitFilter("plaetze-suchfilter-buchen-dunkel", dunkel = true)

    /** Die eigene Buchung sucht schon, nur für Damen ab LK 12,5. */
    private val eigeneSucht = Fenster.Bestehend(
        PlatzAttrappe.EIGENE.copy(
            spieler = emptyList(), spielerIds = emptyList(), frei = 1, suchtMitspieler = true,
            sucheLkVon = 12.5, sucheFuer = "weiblich",
        ),
        "Platz 1",
        PlatzAttrappe.TAG,
    )

    @Test
    fun eigeneSucheHell() = modell().let { m ->
        fotoNach("plaetze-suchfilter-eigene-hell", dunkel = false, { Blatt(m, eigeneSucht) }) {
            compose.onNodeWithText("1 ist die beste, 25 die schwächste").performScrollTo()
        }
    }

    /** Geaendert: bis LK 18 - dann erscheint "Suche ändern". */
    @Test
    fun eigeneSucheAendernDunkel() = modell().let { m ->
        fotoNach("plaetze-suchfilter-aendern-dunkel", dunkel = true, { Blatt(m, eigeneSucht) }) {
            lkSchieber(125f, 180f)
            compose.onNodeWithText("Suche ändern").performScrollTo()
        }
    }
}
