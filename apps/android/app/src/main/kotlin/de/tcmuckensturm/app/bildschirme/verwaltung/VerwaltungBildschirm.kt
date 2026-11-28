/*
 * Verwaltung: Plaetze & Serien (apps/mobile/app/(tabs)/verwaltung/,
 * Bildschirme/Verwaltung/VerwaltungBildschirm.swift)
 *
 * Verwaltet wird am PC (Web unter /admin). Am Handy bleibt, was kurzfristig
 * an den Plaetzen passiert: Plaetze sperren und Serien pflegen. Zwei
 * Segmente; das Symbol oben rechts passt zum Segment (Schloss: Plaetze
 * sperren, Plus: Serie anlegen), wie in der iOS-Leiste. Die Plaetze stehen nur zum Lesen da, mit dem, was gerade auf
 * ihnen liegt - eine Sperrung fuehrt in den Tab Plaetze, wo sie bearbeitet
 * und aufgehoben wird. Unten verweist eine Zeile ins Web: Admins auf
 * /admin, den Platzwart auf /admin/plaetze, geoeffnet als Custom Tab.
 *
 * Den Tab gibt es nur mit Platzrechten (rememberVerwaltungSichtbar,
 * HauptTabs). Das ist wie im Web nur die Oberflaeche: die RPCs pruefen selbst.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrosserKopf
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.bildschirme.ImVordergrund
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.VerwalteterPlatz
import de.tcmuckensturm.app.daten.VerwaltungsStand
import de.tcmuckensturm.app.daten.Verwaltungsdaten
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.navigation.HauptTab
import de.tcmuckensturm.app.navigation.LocalZuTab
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift

@Composable
fun VerwaltungBildschirm() {
    val sitzung = LocalSitzung.current
    val context = LocalContext.current
    val zuVerein = LocalZuVerein.current
    val m = viewModel { VerwaltungModell(Verwaltungsdaten(sitzung.client)) }
    val farbe = TcmTheme.farben.bg
    val dunkel = TcmTheme.dunkel

    LaunchedEffect(Unit) { m.ladeIch() }
    LaunchedEffect(Unit) { m.laden() }
    ImVordergrund { m.still() }

    VerwaltungInhalt(
        m = m,
        webLink = { sitzung.umgebung.webLink(it) },
        oeffnen = { oeffneImBrowser(context, it, farbe, dunkel) },
        glocke = { Glocke() },
    )

    m.blatt?.let { VerwaltungBlattFenster(m, it) }
}

/**
 * Die Seite ohne Sitzung - so zeichnen sie auch die Screenshot-Tests.
 * `webLink` macht aus dem Pfad die Adresse (ohne Webadresse null), `oeffnen` zeigt sie.
 */
@Composable
fun VerwaltungInhalt(
    m: VerwaltungModell,
    webLink: (String) -> String?,
    oeffnen: (String) -> Unit,
    glocke: @Composable () -> Unit = {},
) {
    val f = TcmTheme.farben
    val zuTab = LocalZuTab.current
    val s = m.stand
    val serien = m.ansicht == VerwaltungAnsicht.SERIEN
    Box(Modifier.fillMaxSize().background(f.gruppenGrund)) {
        PullToRefreshBox(isRefreshing = m.aktualisiert, onRefresh = m::vonHand, modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                // Was nach oben rollt, laeuft nicht unter die Statusleiste; das Segment klebt darunter.
                Modifier.fillMaxSize().statusBarsPadding(),
            ) {
                item(key = "kopf") {
                    Rand {
                        GrosserKopf("Verwaltung", name = m.ich?.name) {
                            // Die eine Hauptaktion als Symbol oben rechts, wie in der iOS-Leiste.
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                if (s != null) {
                                    IconButton(onClick = { m.blatt = if (serien) VerwaltungBlatt.SerieAnlegen else VerwaltungBlatt.Sperren }) {
                                        Icon(
                                            if (serien) Icons.Filled.Add else Icons.Outlined.Lock,
                                            contentDescription = if (serien) "Serie anlegen" else "Plätze sperren",
                                            tint = f.blueInk,
                                        )
                                    }
                                }
                                glocke()
                            }
                        }
                    }
                }
                if (s != null) {
                    stickyHeader(key = "segmente") {
                        // Klebt beim Rollen oben wie in Plaetze und Verein (U74).
                        Box(Modifier.fillMaxWidth().background(f.gruppenGrund).padding(horizontal = Abstand.gruppenRand, vertical = Abstand.s)) {
                            Segment(
                                optionen = VerwaltungAnsicht.entries.map { it to it.label },
                                gewaehlt = m.ansicht,
                                beschriftung = "Plätze und Serien",
                                wahl = m::waehle,
                            )
                        }
                    }
                }
                m.fehler?.let { text ->
                    item(key = "fehler") { Rand { Box(Modifier.padding(top = Abstand.s)) { FehlerGruppe(text, laeuft = m.aktualisiert, erneut = m::vonHand) } } }
                }
                if (m.laedt && s == null) {
                    item(key = "laedt") {
                        Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = f.muted)
                        }
                    }
                } else if (s != null) {
                    item(key = "inhalt") {
                        Rand(unten = Abstand.abschnitt * 2) {
                            Inhalt(m, s, webLink, oeffnen, zuPlaetzen = { zuTab(HauptTab.PLAETZE) })
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Rand(unten: Dp = 0.dp, inhalt: @Composable () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(start = Abstand.gruppenRand, end = Abstand.gruppenRand, bottom = unten)) { inhalt() }
}

@Composable
private fun Inhalt(
    m: VerwaltungModell,
    s: VerwaltungsStand,
    webLink: (String) -> String?,
    oeffnen: (String) -> Unit,
    zuPlaetzen: () -> Unit,
) {
    val f = TcmTheme.farben
    Column {
        m.meldung?.let {
            Gruppe(Modifier.padding(top = Abstand.s)) {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = Groesse.zeile)
                        .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp)
                        .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(
                        if (it.ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
                        contentDescription = null,
                        tint = if (it.ok) f.greenInk else f.redInk,
                        modifier = Modifier.size(20.dp),
                    )
                    Text(it.meldung, style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = if (it.ok) f.greenInk else f.redInk)
                }
            }
        }
        if (m.ansicht == VerwaltungAnsicht.SERIEN) {
            GruppenKopf("Laufend", zusatz = "${s.serien.size} Serien")
            SerienListe(s.serien) { m.blatt = VerwaltungBlatt.SerieAendern(it) }
        } else {
            GruppenKopf("Jetzt", zusatz = "${s.plaetze.count { it.aktiv }} Plätze aktiv")
            PlatzListe(s.plaetze, s.zustand, zuPlaetzen)
        }
        // Erst wenn ich() geantwortet hat, steht fest, wohin der Weg ins Web fuehrt.
        m.ich?.let { ich ->
            val admin = ich.admin == true
            WebHinweis(admin, webLink(VerwaltungLogik.webPfad(admin)), oeffnen)
        }
    }
}

// ---- Listen -----------------------------------------------------------------------------

/** Einzug der Trennlinie: Rand, Kachel und Abstand - die Linie beginnt am Text. */
private val ZeilenEinzug = Abstand.gruppenRand + 36.dp + Abstand.m

/** Die Plaetze mit dem, was jetzt auf ihnen liegt; nur eine Sperrung ist tippbar. */
@Composable
private fun PlatzListe(plaetze: List<VerwalteterPlatz>, zustand: Map<String, PlatzJetzt>, zuPlaetzen: () -> Unit) {
    Gruppe {
        plaetze.forEachIndexed { i, p ->
            if (i > 0) GruppenTrenner(Abstand.gruppenRand + 29.dp + Abstand.m)
            val jetzt = if (p.aktiv) zustand[p.id] else null
            val (hinweis, ton) = VerwaltungLogik.platzHinweis(p.aktiv, jetzt)
            val tippbar = VerwaltungLogik.fuehrtZuPlaetzen(jetzt)
            VerwaltungZeile(
                kachel = Kachel.Platz(p.shortName ?: p.name ?: "", gesperrt = ton == HinweisTon.ROT, aktiv = p.aktiv),
                titel = p.name ?: "",
                kontext = p.subline,
                hinweis = hinweis,
                ton = ton,
                // Bearbeitet und aufgehoben wird eine Sperrung im Platzplan.
                aktion = if (tippbar) zuPlaetzen else null,
                aktionLabel = "Platzplan öffnen",
            )
        }
    }
}

/** Die angelegten Serien; ein Tippen oeffnet das Blatt zum Aendern. */
@Composable
private fun SerienListe(serien: List<Serie>, oeffnen: (Serie) -> Unit) {
    Gruppe {
        if (serien.isEmpty()) GruppenZeile("Noch keine Serien angelegt.", titelFarbe = TcmTheme.farben.muted, erste = true)
        serien.forEachIndexed { i, s ->
            if (i > 0) GruppenTrenner(ZeilenEinzug)
            VerwaltungZeile(
                kachel = Kachel.Tag(VerwaltungLogik.kurzeWochentage[((s.weekday ?: 0) % 7 + 7) % 7]),
                titel = s.title ?: "",
                zeit = VerwaltungLogik.serienZeit(s.weekday, s.startTime, s.endTime),
                kontext = VerwaltungLogik.serienKontext(s.typeName, s.courtName, s.validTo),
                hinweis = "${s.kuenftige ?: 0} offen",
                ton = HinweisTon.LEISE,
                aktion = { oeffnen(s) },
                aktionLabel = "Serie bearbeiten",
            )
        }
    }
}

/** Die Kachel vor einer Zeile der Verwaltung. */
sealed interface Kachel {
    /** Platz-Kuerzel auf blue; rot, wenn gerade gesperrt, muted, wenn der Platz ruht. */
    data class Platz(val kurz: String, val gesperrt: Boolean, val aktiv: Boolean) : Kachel

    /** Wochentag einer Serie im blueSoft-Kreis. */
    data class Tag(val kurz: String) : Kachel
}

/**
 * Eine Zeile der Verwaltung (VerwaltungZeile in iOS): Kachel, Titel,
 * Kontext, rechts der Stand in seiner Farbe. Mit `aktion` tippbar und mit
 * Chevron; ohne liest TalkBack sie als ein Element.
 */
@Composable
fun VerwaltungZeile(
    kachel: Kachel,
    titel: String,
    zeit: String? = null,
    kontext: String? = null,
    hinweis: String? = null,
    ton: HinweisTon = HinweisTon.LEISE,
    aktion: (() -> Unit)? = null,
    aktionLabel: String? = null,
) {
    val f = TcmTheme.farben
    val farbe = when (ton) {
        HinweisTon.LEISE -> f.muted
        HinweisTon.ROT -> f.redInk
        // "gold" im Kern meint einen Stand, kein "deins": blau.
        HinweisTon.GOLD -> f.blueInk
        // "frei" ist der Normalfall und bleibt grau.
        HinweisTon.GRUEN -> f.muted
    }
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Groesse.zeile)
            .then(
                if (aktion != null) {
                    Modifier.clickable(role = Role.Button, onClickLabel = aktionLabel, onClick = aktion)
                } else {
                    Modifier.semantics(mergeDescendants = true) {}
                },
            )
            .padding(start = Abstand.gruppenRand, end = if (aktion != null) 8.dp else Abstand.gruppenRand, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Abstand.m),
    ) {
        // Das Kuerzel steht auch im Titel; TalkBack liest es nicht doppelt.
        GedeckelteSchrift {
            when (kachel) {
                is Kachel.Platz -> Box(
                    Modifier
                        .size(29.dp)
                        .background(
                            when {
                                kachel.gesperrt -> f.red
                                kachel.aktiv -> f.blue
                                else -> f.muted
                            },
                            RoundedCornerShape(Radius.kachel),
                        )
                        .clearAndSetSemantics {},
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        VerwaltungLogik.platzChip(kachel.kurz),
                        style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontWeight = Schrift.gewichtFett),
                        color = f.onBrand,
                        maxLines = 1,
                    )
                }
                is Kachel.Tag -> Box(
                    Modifier
                        .size(36.dp)
                        .background(f.blueSoft, CircleShape)
                        .clearAndSetSemantics {},
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        kachel.kurz,
                        style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontWeight = Schrift.gewichtFett),
                        color = f.blueInk,
                        maxLines = 1,
                    )
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(
                titel,
                style = TcmSchrift.rolle(Schrift.Rolle.zeile),
                color = f.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (zeit != null) {
                Text(
                    zeit,
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontWeight = Schrift.gewichtMittel, fontFeatureSettings = "tnum"),
                    color = f.ink2,
                )
            }
            if (!kontext.isNullOrEmpty()) {
                Text(kontext, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
            }
        }
        if (hinweis != null) {
            Text(
                hinweis,
                style = TcmSchrift.rolle(Schrift.Rolle.nebentext),
                color = farbe,
                textAlign = TextAlign.End,
                // Begrenzt, damit der Titel Platz behaelt; bei grosser Schrift bricht er um (200 %).
                modifier = Modifier.widthIn(max = 160.dp),
            )
        }
        if (aktion != null) ZeilenPfeil()
    }
}

// ---- Web --------------------------------------------------------------------------------

/**
 * Mitglieder, Kasse, Getraenke und die Plaetze selbst gibt es nur im Web:
 * eine Zeile mit Kachel und Pfeil schraeg nach oben, darunter der Satz.
 * Ohne Webadresse (lokal) steht die Zeile ohne Verweis da.
 */
@Composable
private fun WebHinweis(admin: Boolean, link: String?, oeffnen: (String) -> Unit) {
    val f = TcmTheme.farben
    Gruppe(Modifier.padding(top = Abstand.gruppe)) {
        GruppenZeile(
            VerwaltungLogik.webTitel(admin),
            symbol = Icons.Outlined.Home,
            erste = true,
            pfeil = false,
            rechts = if (link != null) {
                {
                    Icon(
                        Icons.AutoMirrored.Outlined.ArrowForward,
                        contentDescription = null,
                        tint = f.line2,
                        modifier = Modifier
                            .padding(end = 4.dp)
                            .size(18.dp)
                            .rotate(-45f),
                    )
                }
            } else {
                null
            },
            aktionLabel = "Verwaltung im Browser öffnen",
            aktion = link?.let { { oeffnen(it) } },
        )
    }
    GruppenFuss(VerwaltungLogik.webText(admin))
}

/**
 * Oeffnet die Adresse als Custom Tab in den Farben der App; ohne Browser,
 * der Custom Tabs kann, als gewoehnlicher Link.
 */
fun oeffneImBrowser(context: Context, url: String, leiste: Color, dunkel: Boolean) {
    val uri = url.toUri()
    val farben = CustomTabColorSchemeParams.Builder().setToolbarColor(leiste.toArgb()).build()
    val tab = CustomTabsIntent.Builder()
        .setColorScheme(if (dunkel) CustomTabsIntent.COLOR_SCHEME_DARK else CustomTabsIntent.COLOR_SCHEME_LIGHT)
        .setDefaultColorSchemeParams(farben)
        .setShowTitle(true)
        .build()
    try {
        tab.launchUrl(context, uri)
    } catch (_: ActivityNotFoundException) {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: ActivityNotFoundException) {
            // Kein Browser auf dem Geraet: dann bleibt es beim Satz auf der Karte.
        }
    }
}
