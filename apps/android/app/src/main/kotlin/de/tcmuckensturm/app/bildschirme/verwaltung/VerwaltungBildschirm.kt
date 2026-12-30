/*
 * Verwaltung: Plaetze & Serien (apps/mobile/app/(tabs)/verwaltung/,
 * Bildschirme/Verwaltung/VerwaltungBildschirm.swift)
 *
 * Verwaltet wird am Rechner (Web unter /admin). Am Handy bleibt, was
 * kurzfristig an den Plaetzen passiert: Plaetze sperren und Serien pflegen,
 * fuer alle mit Platzrechten gleich. Zwei Segmente; der blaue Knopf oben
 * rechts passt zum Segment (Plaetze sperren / Serie anlegen), wie in iOS. Die
 * Plaetze stehen nur zum Lesen da, mit dem, was gerade auf ihnen liegt - eine
 * Sperrung fuehrt in den Tab Plaetze, wo sie bearbeitet und aufgehoben wird.
 * Unten steht, was es nur im Web gibt.
 *
 * Den Tab gibt es nur mit Platzrechten (rememberVerwaltungSichtbar,
 * HauptTabs). Das ist wie im Web nur die Oberflaeche: die RPCs pruefen selbst.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.Leise
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.ImVordergrund
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.VerwalteterPlatz
import de.tcmuckensturm.app.daten.VerwaltungsStand
import de.tcmuckensturm.app.daten.Verwaltungsdaten
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.bildschirme.plaetze.LocalZuPlaetze
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeZiel
import de.tcmuckensturm.app.bildschirme.plaetze.Platzwunsch
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import de.tcmuckensturm.kern.Zeit
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Groesse

@Composable
fun VerwaltungBildschirm() {
    val sitzung = LocalSitzung.current
    val m = viewModel { VerwaltungModell(Verwaltungsdaten(sitzung.client, sitzung.startdaten)) }

    LaunchedEffect(Unit) { m.ladeIch() }
    LaunchedEffect(Unit) { m.laden() }
    ImVordergrund { m.still() }

    VerwaltungInhalt(m, glocke = { Glocke() })

    m.blatt?.let { VerwaltungBlattFenster(m, it) }
}

/** Die Seite ohne Sitzung - so zeichnen sie auch die Screenshot-Tests. */
@Composable
fun VerwaltungInhalt(m: VerwaltungModell, glocke: @Composable () -> Unit = {}) {
    val f = TcmTheme.farben
    val zuPlaetze = LocalZuPlaetze.current
    val s = m.stand
    val serien = m.ansicht == VerwaltungAnsicht.SERIEN
    TennisAktualisieren(
        laeuft = m.aktualisiert,
        aktualisieren = m::vonHand,
        modifier = Modifier.fillMaxSize().background(f.bg),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = Entwurf.rand)
                .padding(bottom = 24.dp),
        ) {
            Column(Modifier.padding(top = 2.dp, bottom = 22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                SeitenKopf("Verwaltung") {
                    glocke()
                    if (s != null) {
                        // Wie im Entwurf: blau und rund; auf "Plätze" sperrt er, auf "Serien" legt er an.
                        val druck = rememberKnopfdruck(haptik = false)
                        Box(
                            Modifier
                                .size(48.dp)
                                .druckbar(druck) {
                                    m.blatt = if (serien) VerwaltungBlatt.SerieAnlegen else VerwaltungBlatt.Sperren
                                }
                                .semantics { contentDescription = if (serien) "Serie anlegen" else "Plätze sperren" },
                            contentAlignment = Alignment.Center,
                        ) {
                            Box(Modifier.size(44.dp).eintauchen(druck, CircleShape, f.blue, klein = true), contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.Add, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(24.dp))
                            }
                        }
                    }
                }
                ReiterWahl(VerwaltungAnsicht.entries.map { it to it.label }, m.ansicht, beschriftung = "Plätze und Serien", wahl = m::waehle)
            }
            m.fehler?.let { text ->
                Box(Modifier.padding(bottom = 16.dp)) { FehlerKarte(text, laeuft = m.aktualisiert, erneut = m::vonHand) }
            }
            if (m.laedt && s == null) {
                Box(Modifier.fillMaxWidth().padding(vertical = 24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = f.muted)
                }
            } else if (s != null) {
                Inhalt(m, s) { id ->
                    zuPlaetze(PlaetzeZiel.Plan(Platzwunsch(Zeit.berlinDay(m.jetzt), sperreId = id)))
                }
            }
        }
    }
}

@Composable
private fun Inhalt(m: VerwaltungModell, s: VerwaltungsStand, zuPlaetzen: (String) -> Unit) {
    val f = TcmTheme.farben
    m.meldung?.let {
        Row(
            Modifier.padding(bottom = 14.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                if (it.ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
                contentDescription = null,
                tint = if (it.ok) f.greenInk else f.redInk,
                modifier = Modifier.size(20.dp),
            )
            Text(it.meldung, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (it.ok) f.greenInk else f.redInk)
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (m.ansicht == VerwaltungAnsicht.SERIEN) {
            KleinKopf("Laufend", zusatz = "${s.serien.size} Serien")
            SerienListe(s.serien) { m.blatt = VerwaltungBlatt.SerieAendern(it) }
        } else {
            KleinKopf("Jetzt", zusatz = "${s.plaetze.count { it.aktiv }} Plätze aktiv")
            PlatzListe(s.plaetze, s.zustand, zuPlaetzen)
        }
    }
    // Erst wenn ich() geantwortet hat, steht fest, was es im Web noch gibt.
    m.ich?.let { Leise(VerwaltungLogik.webHinweis(it.volleRechte), Modifier.padding(top = 18.dp)) }
}

// ---- Listen -----------------------------------------------------------------------------

/** Die Plaetze mit dem, was jetzt auf ihnen liegt; nur eine Sperrung ist tippbar. */
@Composable
private fun PlatzListe(plaetze: List<VerwalteterPlatz>, zustand: Map<String, PlatzJetzt>?, zuPlaetzen: (String) -> Unit) {
    Karte {
        plaetze.forEachIndexed { i, p ->
            if (i > 0) Trennlinie(64.dp)
            val jetzt = if (p.aktiv) zustand?.get(p.id) else null
            val (hinweis, ton) = VerwaltungLogik.platzHinweis(p.aktiv, bekannt = zustand != null, jetzt)
            val tippbar = VerwaltungLogik.fuehrtZuPlaetzen(jetzt)
            VerwaltungZeile(
                kachel = Kachel.Platz(p.kurzname ?: p.name ?: "", gesperrt = ton == HinweisTon.ROT, aktiv = p.aktiv),
                titel = p.name ?: "",
                kontext = p.zusatz,
                hinweis = hinweis,
                ton = ton,
                // Bearbeitet und aufgehoben wird eine Sperrung im Platzplan.
                aktion = if (tippbar) jetzt?.sperreId?.let { id -> { zuPlaetzen(id) } } else null,
                aktionLabel = "Platzplan öffnen",
            )
        }
    }
}

/** Die angelegten Serien; ein Tippen oeffnet das Blatt zum Aendern. */
@Composable
private fun SerienListe(serien: List<Serie>, oeffnen: (Serie) -> Unit) {
    if (serien.isEmpty()) {
        LeerKarte(Symbol.wiederholen, "Noch keine Serien angelegt.")
        return
    }
    Karte {
        serien.forEachIndexed { i, s ->
            if (i > 0) Trennlinie(64.dp)
            VerwaltungZeile(
                kachel = Kachel.Tag(VerwaltungLogik.kurzeWochentage[((s.wochentag ?: 0) % 7 + 7) % 7]),
                titel = s.titel ?: "",
                zeit = VerwaltungLogik.serienZeit(s.wochentag, s.beginn, s.ende),
                kontext = VerwaltungLogik.serienKontext(s.artName, s.platzName, s.gueltigBis),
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
    /** Platz-Kuerzel im blauen Kreis; rot, wenn gerade gesperrt, muted, wenn der Platz ruht. */
    data class Platz(val kurz: String, val gesperrt: Boolean, val aktiv: Boolean) : Kachel

    /** Wochentag einer Serie auf blueSoft. */
    data class Tag(val kurz: String) : Kachel
}

/**
 * Eine Zeile der Verwaltung (VerwaltungZeile in iOS): Kachel, Titel,
 * Kontext, rechts der Stand als Pille. Mit `aktion` tippbar und mit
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
    // Der Stand als Pille wie im Entwurf: frei gruen, Serie blau, gesperrt rot, sonst grau.
    val (farbe, grund) = when (ton) {
        HinweisTon.LEISE -> f.ink2 to f.surf3.copy(alpha = 0.6f)
        HinweisTon.ROT -> f.redInk to f.red.copy(alpha = 0.12f)
        // "gold" im Kern meint einen Stand, kein "deins": blau.
        HinweisTon.GOLD -> f.blueInk to f.blueSoft
        HinweisTon.GRUEN -> f.greenInk to f.green.copy(alpha = 0.14f)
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
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Das Kuerzel steht auch im Titel; TalkBack liest es nicht doppelt.
        GedeckelteSchrift {
            when (kachel) {
                is Kachel.Platz -> Box(
                    Modifier
                        .size(34.dp)
                        .background(
                            when {
                                kachel.gesperrt -> f.red
                                kachel.aktiv -> f.blue
                                else -> f.muted
                            },
                            CircleShape,
                        )
                        .clearAndSetSemantics {},
                    contentAlignment = Alignment.Center,
                ) {
                    Text(VerwaltungLogik.platzChip(kachel.kurz), style = Entwurf.schrift(15.sp, FontWeight.Bold), color = Color.White, maxLines = 1)
                }
                is Kachel.Tag -> Box(
                    Modifier
                        .size(38.dp)
                        .background(f.blueSoft, RoundedCornerShape(10.dp))
                        .clearAndSetSemantics {},
                    contentAlignment = Alignment.Center,
                ) {
                    Text(kachel.kurz, style = Entwurf.schrift(12.sp, FontWeight.Bold), color = f.blueInk, maxLines = 1)
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (zeit != null) {
                Text(zeit, style = Entwurf.schrift(15.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"), color = f.ink)
            }
            if (!kontext.isNullOrEmpty()) {
                Text(kontext, style = Entwurf.schrift(14.sp), color = f.ink2)
            }
        }
        if (hinweis != null) {
            Text(
                hinweis,
                style = Entwurf.schrift(13.sp, FontWeight.Bold),
                color = farbe,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                // Begrenzt, damit der Titel Platz behaelt.
                modifier = Modifier
                    .widthIn(max = 150.dp)
                    .heightIn(min = 26.dp)
                    .background(grund, CircleShape)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        if (aktion != null) ZeilenPfeil()
    }
}
