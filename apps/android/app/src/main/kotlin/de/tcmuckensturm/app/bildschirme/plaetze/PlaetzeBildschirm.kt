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

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarVisuals
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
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
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Fehlerzustand
import de.tcmuckensturm.app.bildschirme.GrosserKopf
import de.tcmuckensturm.app.bildschirme.ImVordergrund
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.Knopf
import de.tcmuckensturm.app.bildschirme.Knopfstufe
import de.tcmuckensturm.app.bildschirme.Leise
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Platzdaten
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Zeit
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

@Composable
fun PlaetzeBildschirm() {
    val client = LocalSitzung.current.client
    val m = viewModel { PlaetzeModell(quelle = Platzdaten(client)) }
    val spiele = viewModel { SpieleModell(SpieleDaten(Startdaten(client), Platzdaten(client))) }
    PlaetzeInhalt(m, spiele, glocke = { Glocke() })
}

/** Die Spiele aus Startdaten (my_bookings, open_matches) und Platzdaten (join_booking). */
private class SpieleDaten(private val start: Startdaten, private val plaetze: Platzdaten) : SpieleQuelle {
    override suspend fun meineBuchungen() = start.meineBuchungen()

    override suspend fun offeneSpiele() = start.offeneSpiele()

    override suspend fun spieleMit(bookingId: String) = plaetze.spieleMit(bookingId)
}

/** Eine Snackbar mit Haken oder Warnung. */
private class HinweisSnackbar(val hinweis: Hinweis) : SnackbarVisuals {
    override val message = hinweis.text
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
) {
    val f = TcmTheme.farben
    val snackbar = remember { SnackbarHostState() }
    val belegung = zustand.sicht == PlaetzeSicht.BELEGUNG || spiele == null

    // Erstes Laden und jeder Tageswechsel; der Kanal plan-<datum> wird je Tag neu aufgebaut.
    LaunchedEffect(m.datum) { m.laden(still = m.geladenFuer == m.datum) }
    if (m.live) {
        LaunchedEffect(m.datum) { m.beobachte(m.datum) }
        ImVordergrund {
            m.imVordergrund()
            if (spiele?.inhalt != null) spiele.still()
        }
    }
    // Ein eigener Termin oeffnet seine Karte in einem eigenen Modell, auf den Tag des Spiels
    // geladen (wie SpieleBildschirm.swift) - der Plan der Belegung bleibt, wo er war.
    val bereich = rememberCoroutineScope()
    val karte = karteVonAussen ?: remember(m) { PlaetzeModell(quelle = m.quelle, uhr = m.uhr, live = false, bereich = bereich) }
    // Die Spiele laden beim ersten Zeigen, danach still.
    LaunchedEffect(belegung) {
        if (spiele == null || belegung) return@LaunchedEffect
        if (spiele.inhalt == null) spiele.laden() else spiele.still()
    }
    // Nach der Karte (storniert, ausgetragen, Mitspieler geaendert) die Spiele neu.
    var karteWarOffen by remember { mutableStateOf(false) }
    LaunchedEffect(karte.fenster == null) {
        if (karte.fenster != null) {
            karteWarOffen = true
        } else if (karteWarOffen) {
            karteWarOffen = false
            spiele?.still()
        }
    }
    // Die Hervorhebung nach einer Aktion bleibt fuenf Sekunden.
    LaunchedEffect(m.markiert) {
        if (m.markiert == null) return@LaunchedEffect
        delay(5_000)
        m.markiert = null
    }
    LaunchedEffect(m.meldung) {
        val h = m.meldung ?: return@LaunchedEffect
        snackbar.showSnackbar(HinweisSnackbar(h))
        if (m.meldung == h) m.meldung = null
    }
    LaunchedEffect(karte.meldung) {
        val h = karte.meldung ?: return@LaunchedEffect
        snackbar.showSnackbar(HinweisSnackbar(h))
        if (karte.meldung == h) karte.meldung = null
    }
    LaunchedEffect(spiele?.meldung) {
        val h = spiele?.meldung ?: return@LaunchedEffect
        snackbar.showSnackbar(HinweisSnackbar(h))
        if (spiele.meldung == h) spiele.meldung = null
    }

    // Heute rollt der Plan einmal zur aktuellen Uhrzeit - morgens liegt sie sonst unter dem Rand.
    val rollen = rememberScrollState()
    var rasterOben by remember { mutableIntStateOf(-1) }
    var gerolltFuer by rememberSaveable { mutableStateOf<String?>(null) }
    val dichte = LocalDensity.current
    LaunchedEffect(m.geladenFuer, rasterOben, belegung) {
        val tag = m.geladenFuer ?: return@LaunchedEffect
        if (!belegung || rasterOben < 0 || gerolltFuer == tag) return@LaunchedEffect
        gerolltFuer = tag
        val jetzt = m.uhr()
        if (tag != Zeit.berlinDay(jetzt)) return@LaunchedEffect
        val minuten = Zeit.localMinutes(jetzt).coerceIn(m.oeffnung, m.schluss) - m.oeffnung
        // Eine Stunde vor jetzt steht direkt unter dem stehenden Kopf. rasterOben zaehlt ab dem
        // Inhalt der Spalte, also schon unter der Statusleiste.
        val ziel = rasterOben + with(dichte) { RasterMass.px(minuten - 60).roundToPx() }
        if (ziel > 0) rollen.scrollTo(ziel)
    }

    Box(Modifier.fillMaxSize().background(f.gruppenGrund)) {
        PullToRefreshBox(
            isRefreshing = if (belegung) m.aktualisiert else spiele.aktualisiert,
            onRefresh = { if (belegung) m.vonHand() else spiele.vonHand() },
            modifier = Modifier.fillMaxSize(),
        ) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rollen)
                    .statusBarsPadding()
                    .padding(horizontal = Abstand.gruppenRand)
                    .padding(bottom = Abstand.abschnitt * 2 + if (belegung && m.auswahl != null) 80.dp else 0.dp),
                verticalArrangement = Arrangement.spacedBy(Abstand.m),
            ) {
                GrosserKopf(
                    "Plätze",
                    unterzeile = if (m.geladenFuer != null) PlaetzeLogik.kopfzeile(m.plaetze.size, m.oeffnung, m.schluss) else null,
                    glocke = glocke,
                )
                if (spiele != null) {
                    Segment(
                        PlaetzeSicht.entries.map { it to it.label },
                        zustand.sicht,
                        beschriftung = "Ansicht",
                    ) { zustand.wechsle(it) }
                }
                if (belegung) {
                    Belegung(m, rollen) { rasterOben = it }
                } else {
                    Column {
                        SpieleAbschnitte(
                            spiele,
                            offeneZuerst = zustand.offeneZuerst,
                            zuBelegung = { zustand.wechsle(PlaetzeSicht.BELEGUNG) },
                        ) { b -> karte.oeffneBuchung(b.bookingId, b.startsAt) }
                    }
                }
            }
        }

        Column(
            Modifier.align(Alignment.BottomCenter).padding(horizontal = Abstand.m, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            SnackbarHost(snackbar) { daten ->
                val h = (daten.visuals as? HinweisSnackbar)?.hinweis ?: Hinweis(true, daten.visuals.message)
                HinweisZeile(h) { daten.dismiss() }
            }
            val a = m.auswahl
            val p = a?.let { m.platz(it.courtId) }
            AnimatedVisibility(
                belegung && a != null && p != null && m.fenster == null,
                enter = slideInVertically { it } + fadeIn(),
                exit = slideOutVertically { it } + fadeOut(),
            ) {
                if (a != null && p != null) BuchenLeiste(p, a, m.dauer) { m.buchenAuf(p, a.minute) }
            }
        }
    }

    m.fenster?.let { Buchungsblatt(m, it) }
    karte.fenster?.let { Buchungsblatt(karte, it) }
}

/** Die Sicht Belegung: Datumsleiste, Kontingent, Legende und Raster mit stehendem Kopf. */
@Composable
private fun Belegung(m: PlaetzeModell, rollen: ScrollState, rasterOben: (Int) -> Unit) {
    val f = TcmTheme.farben
    var oben by remember { mutableIntStateOf(-1) }
    Tagesleiste(m)
    m.ladeFehler?.let {
        if (m.geladenFuer == null) {
            Fehlerzustand(it, m.aktualisiert, erneut = m::vonHand)
        } else {
            FehlerGruppe(it, laeuft = m.aktualisiert, erneut = m::vonHand)
        }
    }
    if (m.laedt && m.geladenFuer != m.datum) {
        Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = f.muted)
        }
    } else if (m.geladenFuer != null) {
        PlaetzeLogik.kontingentText(m.kontingent)?.let { Leise(it) }
        RasterLegende()
        Box(
            Modifier.onGloballyPositioned {
                oben = it.positionInParent().y.roundToInt()
                rasterOben(oben)
            },
        ) {
            // Der Kopf bleibt unter der Statusleiste stehen, solange das Raster im Bild ist. `oben`
            // zaehlt ab dem Inhalt der Spalte (unter statusBarsPadding), die Statusleiste steckt schon darin.
            PlatzRaster(m) { if (oben < 0) 0f else (rollen.value - oben).toFloat() }
        }
    }
}

// ---- Datumsleiste -------------------------------------------------------------------------

/** Die buchbaren Tage als Kreise - nur so viele, wie lead_days erlaubt. Der gewaehlte Tag ist blau. */
@Composable
private fun Tagesleiste(m: PlaetzeModell) {
    LazyRow(
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        contentPadding = PaddingValues(horizontal = Abstand.gruppenRand),
        modifier = Modifier
            .randlos(Abstand.gruppenRand)
            .semantics { contentDescription = "Tag wählen" },
    ) {
        items(m.tage) { t ->
            TagKachel(t, heute = m.heute, aktiv = t == m.datum) { m.waehleTag(t) }
        }
    }
}

// ---- Leiste und Snackbar ----------------------------------------------------------------

/** Unten ueber dem Inhalt: Platz und Zeit der Auswahl, daneben "Buchen" - die eine Hauptaktion des Screens. */
@Composable
private fun BuchenLeiste(platz: AktiverPlatz, auswahl: Auswahl, dauer: Int, aktion: () -> Unit) {
    val f = TcmTheme.farben
    // Kapsel mit Schatten wie BuchenLeiste in iOS.
    val form = Kapsel
    val schatten = TcmTheme.schatten.schwebend
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 68.dp)
            .shadow(schatten.elevation, form, ambientColor = schatten.farbe, spotColor = schatten.farbe)
            .background(f.surf, form)
            .border(1.dp, f.line2, form)
            .padding(start = 22.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                "${platz.name ?: ""} · ${Zeit.minutesToTime(auswahl.minute)} – ${Zeit.minutesToTime(auswahl.minute + dauer)}",
                style = TcmSchrift.display(Schrift.gewichtFett, 16.sp).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                "frei bis ${Zeit.minutesToTime(auswahl.bis)}",
                style = TcmSchrift.text(Schrift.gewichtNormal, Schrift.klein),
                color = f.muted,
                maxLines = 1,
            )
        }
        Knopf(
            "Buchen",
            stufe = Knopfstufe.HAUPT,
            breit = false,
            beschreibung = "${platz.name ?: ""} um ${Zeit.minutesToTime(auswahl.minute)} Uhr buchen",
            aktion = aktion,
        )
    }
}

/** Rueckmeldung nach einer Aktion (Toast.tsx): dunkle Snackbar mit Haken oder Warnung. */
@Composable
fun HinweisZeile(h: Hinweis, schliessen: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .shadow(8.dp, RoundedCornerShape(Radius.karte))
            .background(f.ink, RoundedCornerShape(Radius.karte))
            .clickable(onClickLabel = "Meldung schließen", onClick = schliessen)
            .padding(horizontal = 20.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(
            if (h.ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
            contentDescription = null,
            tint = if (h.ok) f.green else f.red,
        )
        Text(h.text, style = TcmSchrift.text(Schrift.gewichtHalbfett, 15.sp), color = f.bg, modifier = Modifier.weight(1f))
    }
}
