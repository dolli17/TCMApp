/*
 * Plaetze - der Belegungsplan im iOS-Stil (docs/design/ios-stil.md,
 * Abschnitte 3 und 4; PlaetzeBildschirm.swift der iOS-App)
 *
 * Grosser Titel "Plätze" mit der Unterzeile "8 Plätze · 08 bis 21 Uhr",
 * darunter das Segment "Belegung | Meine & offene Spiele". In der Belegung
 * folgen Datumsleiste mit Kreisen, Kontingent, Legende und das Raster -
 * Plaetze als Spalten, die Uhrzeit von oben nach unten. Eine freie Flaeche
 * waehlt Platz und Beginn aus; gebucht wird ueber die Leiste unten und das
 * Blatt. Die zweite Sicht zeigt Deine Termine und Offene Spiele (SpieleAnsicht).
 *
 * Ob gebucht werden kann, entscheidet canStartAt (Kern); durchgesetzt wird
 * es ausschliesslich in create_booking. Der Plan haelt sich ueber Realtime
 * aktuell, laedt per Herunterziehen und beim Zurueckkehren in den
 * Vordergrund nach. Rueckmeldungen kommen als Snackbar.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.clickable
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.selected
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarVisuals
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Ansage
import de.tcmuckensturm.app.bildschirme.ImVordergrund
import de.tcmuckensturm.app.bildschirme.Rueckmeldung
import de.tcmuckensturm.app.bildschirme.RueckmeldungVisuals
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.Platzdaten
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.kern.Zeit
import kotlin.math.roundToInt
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

@Composable
fun PlaetzeBildschirm() {
    val sitzung = LocalSitzung.current
    val client = sitzung.client
    val m = viewModel { PlaetzeModell(quelle = Platzdaten(client, sitzung.startdaten)) }
    val spiele = viewModel { SpieleModell(SpieleDaten(Startdaten(client), Platzdaten(client))) }
    val ich by sitzung.ich.collectAsState()
    PlaetzeInhalt(
        m,
        spiele,
        glocke = { Glocke() },
        mitglied = ich?.mitglied,
        ich = ich?.name,
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

/** Die Spiele aus Startdaten (meine_buchungen, offene_spiele) und Platzdaten (buchung_mitspielen). */
private class SpieleDaten(private val start: Startdaten, private val plaetze: Platzdaten) : SpieleQuelle {
    override suspend fun meineBuchungen() = start.meineBuchungen()

    override suspend fun offeneSpiele() = start.offeneSpiele()

    override suspend fun spieleMit(bookingId: String) = plaetze.spieleMit(bookingId)
}

/** Eine Snackbar mit Haken oder Warnung. */
private class HinweisSnackbar(val hinweis: Hinweis) : SnackbarVisuals {
    override val message = hinweis.buchung?.let { "${it.titel}, ${it.zeile}" } ?: hinweis.text
    override val actionLabel: String? = null
    override val withDismissAction = false
    override val duration = SnackbarDuration.Short
}

/**
 * Der Tab ohne eigene Datenquelle; `glocke` ist austauschbar fuer die
 * Bildschirmfotos. Ohne `spiele` zeigt das Segment nur die Belegung.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlaetzeInhalt(
    m: PlaetzeModell,
    spiele: SpieleModell? = null,
    zustand: PlaetzeZustand = LocalPlaetzeZustand.current,
    glocke: @Composable () -> Unit = {},
    /** Das Modell der Karte eines eigenen Termins; die Tests reichen es herein, um sie zu pruefen. */
    karteVonAussen: PlaetzeModell? = null,
    /** false: kein Mitglied, statt Belegung und Spielen der Weg zum Antrag. null: noch unbekannt. */
    mitglied: Boolean? = null,
    /** Der eigene Name, um sich unter den Mitspielern nicht selbst zu zeigen. */
    ich: MeinName? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val keinMitglied = mitglied == false
    val f = TcmTheme.farben
    val snackbar = remember { SnackbarHostState() }
    val belegung = zustand.sicht == PlaetzeSicht.BELEGUNG || spiele == null

    // Mitspielen meldet der Kanal nicht: Aendern sich die Spiele, stimmt ein gehaltener Plan vielleicht nicht mehr.
    // Steht vor dem Laden, sonst gaelte dessen Antwort gleich als veraltet.
    LaunchedEffect(spiele?.inhalt) { if (spiele?.inhalt != null) m.veraltet() }
    // Erstes Laden, Rueckkehr auf den Tab und jeder Tageswechsel.
    LaunchedEffect(m.datum) {
        val wunsch = zustand.wunsch
        if (wunsch != null && wunsch.tag != m.datum) {
            m.waehleTag(wunsch.tag)
            return@LaunchedEffect
        }
        if (wunsch != null) m.auswahl = null
        m.tagLaden()
        if (wunsch == null) return@LaunchedEffect
        // Bei einem Ladefehler auf „Noch einmal“ oder eine neue Wahl warten.
        if (m.ladeFehler != null) {
            snapshotFlow { m.ladeFehler == null || zustand.wunsch != wunsch }.first { it }
        }
        if (zustand.wunsch == wunsch && wunsch.tag == m.datum && m.geladenFuer == m.datum) {
            zustand.wunsch = null
            if (m.auswahl == null && m.fenster == null) m.wunschOeffnen(wunsch)
        }
    }
    // Der Tag blieb, aber die Spiele haben sich geaendert: Auch der gezeigte Plan laedt neu, sobald man ihn sieht.
    LaunchedEffect(belegung, spiele?.inhalt) { if (belegung) m.holen() }
    // Ein eigener Termin oeffnet seine Karte in einem eigenen Modell, auf den Tag des Spiels
    // geladen (wie SpieleBildschirm.swift) - der Plan der Belegung bleibt, wo er war.
    val karte = karteVonAussen ?: viewModel(key = "karte") {
        PlaetzeModell(quelle = m.quelle, uhr = m.uhr, live = false, unbeantwortet = m.unbeantwortet)
    }
    if (m.live) {
        LaunchedEffect(m) { m.beobachte() }
        // Ab jetzt sieht niemand hin, auch der Kanal nicht. Nicht am Ende von beobachte: Das wartet noch, bis er
        // abgemeldet ist.
        DisposableEffect(m) { onDispose { m.veraltet() } }
        ImVordergrund {
            m.imVordergrund()
            karte.allesVeraltet()
            if (spiele?.inhalt != null) spiele.still()
        }
    }
    // Die Spiele laden beim ersten Zeigen, danach still.
    LaunchedEffect(belegung) {
        if (spiele == null || belegung) return@LaunchedEffect
        if (spiele.inhalt == null) spiele.laden() else spiele.still()
    }
    // Nach jeder Aktion in der Karte (storniert, ausgetragen, Mitspieler geaendert) die Spiele neu.
    LaunchedEffect(karte.geschrieben) { if (karte.geschrieben > 0) spiele?.still() }
    // Die Hervorhebung nach einer Aktion bleibt fuenf Sekunden.
    LaunchedEffect(m.markiert) {
        if (m.markiert == null) return@LaunchedEffect
        delay(5_000)
        m.markiert = null
    }

    // Heute rollt der Plan einmal zur aktuellen Uhrzeit, wenn sie sonst nicht im Bild waere.
    val rollen = rememberScrollState()
    var rasterOben by remember { mutableIntStateOf(-1) }
    var gerolltFuer by rememberSaveable { mutableStateOf<String?>(null) }
    val dichte = LocalDensity.current
    val statusleiste = WindowInsets.statusBars.getTop(dichte)
    val verdeckt = if (belegung && m.auswahl != null) platzFuerBuchungsleiste else 0.dp
    LaunchedEffect(belegung, zustand.spiel, m.nurFrei) {
        if (!belegung || m.nurFrei) rollen.scrollTo(0)
    }
    LaunchedEffect(m.geladenFuer, rasterOben, belegung, m.nurFrei) {
        val tag = m.geladenFuer ?: return@LaunchedEffect
        if (!belegung || m.nurFrei || rasterOben < 0 || gerolltFuer == tag) return@LaunchedEffect
        gerolltFuer = tag
        val jetzt = m.uhr()
        if (tag != Zeit.berlinDay(jetzt)) return@LaunchedEffect
        val jetztMin = Zeit.localMinutes(jetzt).coerceIn(m.oeffnung, m.schluss)
        val bis = PlaetzeLogik.jetztBis(jetztMin, m.raster, m.dauer, m.schluss) - m.oeffnung
        val unten = statusleiste + rasterOben + with(dichte) { (RasterMass.kopf + RasterMass.px(bis) + verdeckt).roundToPx() }
        if (rollen.value > 0 || unten <= rollen.viewportSize) return@LaunchedEffect
        val minuten = jetztMin - m.oeffnung
        // Eine Stunde vor jetzt steht direkt unter dem stehenden Kopf. rasterOben zaehlt ab dem
        // Inhalt der Spalte, also schon unter der Statusleiste.
        val ziel = rasterOben + with(dichte) { RasterMass.px(minuten - 60).roundToPx() }
        if (ziel > 0) rollen.scrollTo(ziel)
    }

    Box(Modifier.fillMaxSize().background(f.bg)) {
        // Hinter einem Blatt saehe und hoerte sie niemand: Sie wartet, bis es ganz zu ist.
        val frei = m.fenster == null && karte.fenster == null
        Melden(m.meldung.takeIf { frei }, snackbar) { if (m.meldung == it) m.meldung = null }
        Melden(karte.meldung.takeIf { frei }, snackbar) { if (karte.meldung == it) karte.meldung = null }
        if (spiele != null) Melden(spiele.meldung.takeIf { frei }, snackbar) { if (spiele.meldung == it) spiele.meldung = null }
        TennisAktualisieren(
            laeuft = if (belegung) m.aktualisiert else spiele.aktualisiert,
            aktualisieren = { if (belegung) m.vonHand() else spiele.vonHand() },
            modifier = Modifier.fillMaxSize(),
        ) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rollen)
                    .statusBarsPadding()
                    .padding(horizontal = Entwurf.rand)
                    .padding(bottom = Abstand.abschnitt * 2 + verdeckt),
                verticalArrangement = Arrangement.spacedBy(Abstand.m),
            ) {
                // Wie im Entwurf: gross "Plätze" mit Unterzeile und Glocke, die Reiter als Kapseln, in der Belegung die Tage.
                Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    SeitenKopf(
                        "Plätze",
                        unterzeile = if (m.geladenFuer != null) PlaetzeLogik.kopfzeile(m.plaetze.size, m.oeffnung, m.schluss) else null,
                    ) { glocke() }
                    if (spiele != null && !keinMitglied) {
                        ReiterWahl(
                            PlaetzeSicht.entries.map { it to it.label },
                            zustand.sicht,
                            beschriftung = "Ansicht",
                        ) { zustand.wechsle(it) }
                    }
                    if (belegung && !keinMitglied) Tagesleiste(m, zustand)
                }
                if (keinMitglied) {
                    nurMitglieder(NurMitglieder.BUCHEN)
                } else if (belegung) {
                    Belegung(m, rollen) { rasterOben = it }
                } else {
                    Column {
                        SpieleAbschnitte(
                            spiele,
                            offeneZuerst = zustand.offeneZuerst,
                            spiel = zustand.spiel,
                            zuBelegung = { zustand.wechsle(PlaetzeSicht.BELEGUNG) },
                            ich = ich,
                            meldungen = snackbar,
                        ) { b ->
                            if (zustand.spiel == b.belegungId) zustand.spiel = null
                            karte.oeffneBuchung(b.belegungId, b.beginn)
                        }
                    }
                }
            }
        }

        Column(
            Modifier.align(Alignment.BottomCenter).padding(horizontal = Abstand.m, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            SnackbarHost(snackbar, Modifier.align(Alignment.CenterHorizontally)) { daten ->
                val h = (daten.visuals as? HinweisSnackbar)?.hinweis
                    ?: Hinweis((daten.visuals as? RueckmeldungVisuals)?.ok ?: true, daten.visuals.message)
                if (h.buchung != null) {
                    Buchungsbestaetigung(h.buchung) { daten.dismiss() }
                } else {
                    Rueckmeldung(h.text, h.ok) { daten.dismiss() }
                }
            }
            val a = m.auswahl
            val p = a?.let { m.platz(it.platzId) }
            AnimatedVisibility(
                belegung && !keinMitglied && a != null && p != null && m.fenster == null,
                enter = slideInVertically { it } + fadeIn(),
                exit = slideOutVertically { it } + fadeOut(),
            ) {
                if (a != null && p != null) BuchenLeiste(p, a, m.dauer, m.datum) { m.buchenAuf(p, a.minute) }
            }
        }
    }

    // Nur ein Blatt zugleich, beide halten ihren Vorgang am selben Ort: Was schon offen ist, bleibt.
    val vorn = remember { arrayOf(m) }
    listOf(vorn[0], m, karte).firstOrNull { it.fenster != null }?.let { offen ->
        vorn[0] = offen
        offen.fenster?.let { key(offen, it) { Buchungsblatt(offen, it) } }
    }
}

/**
 * Zeigt eine Rueckmeldung in der Leiste. Stand der Haken schon am Knopf, wird sie nur vorgelesen. Abgehakt ist sie, sobald
 * sie dasteht: Nach Tabwechsel oder Hell/Dunkel kommt nichts noch einmal, und was hinter einer anderen Meldung wartet, geht
 * nicht verloren. Gezeigt wird im eigenen Scope, weil das Abhaken den Effekt beendet.
 */
@Composable
private fun Melden(h: Hinweis?, snackbar: SnackbarHostState, weg: (Hinweis) -> Unit) {
    val scope = rememberCoroutineScope()
    val zuletzt = remember { arrayOf<Job?>(null) }
    LaunchedEffect(h) {
        if (h == null || h.still) return@LaunchedEffect
        val zeigen = HinweisSnackbar(h)
        zuletzt[0]?.cancel()
        zuletzt[0] = scope.launch { snackbar.showSnackbar(zeigen) }
        snapshotFlow { snackbar.currentSnackbarData?.visuals }.first { it === zeigen }
        weg(h)
    }
    Ansage(h?.takeIf { it.still }?.text) { h?.let(weg) }
}

private val platzFuerBuchungsleiste = 90.dp

/** Die Sicht Belegung: Datumsleiste, Kontingent, Legende und Raster mit stehendem Kopf. */
@Composable
private fun Belegung(m: PlaetzeModell, rollen: ScrollState, rasterOben: (Int) -> Unit) {
    val f = TcmTheme.farben
    var oben by remember { mutableIntStateOf(-1) }
    m.ladeFehler?.let { FehlerKarte(it, m.aktualisiert, m::vonHand) }
    if (m.laedt && m.geladenFuer != m.datum) {
        Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = f.muted)
        }
    } else if (m.geladenFuer == m.datum) {
        PlaetzeLogik.kontingentText(m.kontingent)?.let { Text(it, style = Entwurf.subheadline, color = f.ink2) }
        ZeitenKnopf("Nur freie Zeiten", m.nurFrei) {
            m.auswahl = null
            m.nurFrei = !m.nurFrei
        }
        if (m.nurFrei) {
            FreieZeiten(m)
            return
        }
        RasterLegende()
        Box(
            Modifier.onGloballyPositioned {
                oben = it.positionInParent().y.roundToInt()
                rasterOben(oben)
            },
        ) {
            // Der Kopf bleibt unter der Statusleiste stehen, solange das Raster im Bild ist. `oben`
            // zaehlt ab dem Inhalt der Spalte (unter statusBarsPadding), die Statusleiste steckt schon darin.
            // Je Tag ein eigenes Raster, sonst blendeten die Belegungen des alten Tages in die des neuen ueber.
            key(m.datum) { PlatzRaster(m) { if (oben < 0) 0f else (rollen.value - oben).toFloat() } }
        }
    }
}

@Composable
private fun ZeitenKnopf(text: String, aktiv: Boolean, modifier: Modifier = Modifier, label: String = text, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Text(
        text,
        modifier = modifier
            .clip(CircleShape)
            .background(if (aktiv) f.blue else f.surf)
            .border(1.dp, if (aktiv) f.blue else f.line2, CircleShape)
            .clickable(role = androidx.compose.ui.semantics.Role.Button, onClick = aktion)
            .clearAndSetSemantics { contentDescription = label; selected = aktiv }
            .heightIn(min = 44.dp)
            .padding(horizontal = 16.dp, vertical = 11.dp),
        style = Entwurf.subheadline,
        color = if (aktiv) f.onBrand else f.blueInk,
    )
}

@Composable
private fun FreieZeiten(m: PlaetzeModell) {
    val jetzt = rememberJetzt(m)
    // Wenn die Leiste über der Liste erscheint, bleibt die gewählte Zeit darüber sichtbar.
    val wahl = remember { BringIntoViewRequester() }
    var hoehe by remember { mutableIntStateOf(0) }
    val abstand = with(LocalDensity.current) { platzFuerBuchungsleiste.toPx() }
    LaunchedEffect(m.auswahl, hoehe, abstand) {
        if (m.auswahl != null && hoehe > 0) wahl.bringIntoView(Rect(0f, 0f, 1f, hoehe + abstand))
    }
    val zeiten = remember(m.datum, m.belegung, m.plaetze, m.einstellungen, m.dauer, m.kontingent, jetzt) { m.freieZeiten(jetzt) }
    if (zeiten.isEmpty() && !m.kontingentAus) {
        Text("An diesem Tag ist keine Zeit mehr frei.", style = Entwurf.subheadline, color = TcmTheme.farben.ink2)
    }
    for ((minute, plaetze) in zeiten) {
        val von = Zeit.minutesToTime(minute)
        Text("$von – ${Zeit.minutesToTime(minute + m.dauer)}", style = Entwurf.headline, color = TcmTheme.farben.ink)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (p in plaetze) {
                val name = m.platz(p.courtId)?.name ?: "Platz"
                val aktiv = m.auswahl?.let { it.platzId == p.courtId && it.minute == minute } == true
                val sichtbar = if (aktiv) Modifier.bringIntoViewRequester(wahl).onSizeChanged { hoehe = it.height } else Modifier
                ZeitenKnopf(name, aktiv, sichtbar, "$name um $von wählen") {
                    m.auswahl = if (aktiv) null else Auswahl(p.courtId, minute, p.until)
                }
            }
        }
        Box(Modifier.fillMaxWidth().heightIn(min = 1.dp).background(TcmTheme.farben.line))
    }
}

// ---- Datumsleiste -------------------------------------------------------------------------

/** Die buchbaren Tage als Kreise - nur so viele, wie lead_days erlaubt. Der gewaehlte Tag ist blau. */
@Composable
private fun Tagesleiste(m: PlaetzeModell, zustand: PlaetzeZustand) {
    val liste = rememberLazyListState()
    // Der gewaehlte Tag rutscht in die Mitte, wenn er sich aendert.
    LaunchedEffect(m.datum) {
        val i = m.tage.indexOf(m.datum)
        if (i > 2) liste.animateScrollToItem(i - 2)
    }
    LazyRow(
        state = liste,
        contentPadding = PaddingValues(horizontal = Entwurf.rand),
        modifier = Modifier
            .randlos(Entwurf.rand)
            .semantics { contentDescription = "Tag wählen" },
    ) {
        items(m.tage) { t ->
            TagKachel(t, heute = m.heute, aktiv = t == m.datum) {
                zustand.wunsch = null
                m.waehleTag(t)
            }
        }
    }
}

// ---- Leiste ---------------------------------------------------------------------------------

/** Unten ueber dem Inhalt: Platz und Zeit der Auswahl, daneben gross "Buchen" - die eine Hauptaktion des Screens. */
@Composable
private fun BuchenLeiste(platz: AktiverPlatz, auswahl: Auswahl, dauer: Int, tag: String?, aktion: () -> Unit) {
    val f = TcmTheme.farben
    // Wie im Entwurf: weisse Karte mit Schatten, links Platz und Zeit, rechts gross "Buchen".
    val form = RoundedCornerShape(24.dp)
    val schatten = Color.Black.copy(alpha = 0.12f)
    Row(
        Modifier
            .fillMaxWidth()
            .shadow(14.dp, form, ambientColor = schatten, spotColor = schatten)
            .background(f.surf, form)
            .border(1.dp, f.line, form)
            .padding(start = 18.dp, end = 10.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                "${platz.name ?: ""} · ${Zeit.minutesToTime(auswahl.minute)} – ${Zeit.minutesToTime(auswahl.minute + dauer)}",
                style = Entwurf.schrift(19.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                listOfNotNull(tag?.let(PlaetzeLogik::wochentagLang), "frei bis ${Zeit.minutesToTime(auswahl.bis)}").joinToString(" · "),
                style = Entwurf.subheadline,
                color = f.ink2,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Box(
            Modifier
                .heightIn(min = 50.dp)
                .knopf(CircleShape, f.blue, aktion = aktion)
                .clearAndSetSemantics { contentDescription = "${platz.name ?: ""} um ${Zeit.minutesToTime(auswahl.minute)} Uhr buchen" }
                .padding(horizontal = 24.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text("Buchen", style = Entwurf.schrift(19.sp, FontWeight.Bold), color = f.onBrand)
        }
    }
}
