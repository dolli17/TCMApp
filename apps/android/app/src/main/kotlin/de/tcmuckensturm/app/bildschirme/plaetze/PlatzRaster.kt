/*
 * Der Belegungsplan als Raster im iOS-Stil (PlatzRaster.swift der iOS-App,
 * docs/design/ios-stil.md Abschnitt 3)
 *
 * Links die vollen Stunden, 64 dp je Stunde, daneben je Platz eine Spalte.
 * Wie im Entwurf ("hell und luftig") liegt das Raster offen auf Weiss: je
 * Stunde und Platz eine weisse Zelle mit feiner Linie, auch in vergangenen
 * Stunden; antippbar ist nur, was frei ist (hellblau ausgewaehlt). Gebucht
 * wird erst ueber die Leiste unten und das Blatt. Belegungen: eigen gelb mit
 * Rand und "Du", belegt hellblau, Mitspieler gesucht weiss gestrichelt mit
 * Personensymbol, Training grau, gesperrt schraffiert.
 *
 * Eine Spalte ist mindestens 34 dp breit. Passen nicht alle Plaetze, wischt
 * man waagerecht; die Zeitspalte bleibt stehen. Der Kopf mit den Nummern
 * bleibt beim senkrechten Rollen oben stehen (`kopfVersatz`, vom Bildschirm
 * aus der Rollposition gerechnet). Was frei ist, rechnet der Kern (freeGaps),
 * was TalkBack vorliest ebenfalls (occupancyLabel).
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Symbol
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.updateTransition
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.schluckeTipps
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.FreeGap
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.TimelineKind
import androidx.compose.ui.text.style.TextOverflow
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.math.ceil
import kotlin.math.floor

/** Masse des Rasters (Mass in PlatzRaster.swift). */
object RasterMass {
    /** Eine halbe Stunde ist 32 dp hoch. */
    val stunde = 64.dp
    val kopf = 34.dp
    val zeit = 38.dp

    /** Schmaler wird eine Platzspalte nicht; passen nicht alle, wischt man waagerecht. */
    val spalteMin = 34.dp
    val rand = 2.5.dp
    val ecke = 9.dp

    fun px(minuten: Int): Dp = stunde * (minuten / 60f)

    /** Breite einer Platzspalte bei gegebener Rasterbreite. */
    fun spalte(breite: Dp, anzahl: Int): Dp =
        maxOf(spalteMin, floor((breite - zeit - 1.dp).value / maxOf(1, anzahl)).dp)

    /** Passen alle Spalten nebeneinander? Sonst wischt man waagerecht. */
    fun passt(breite: Dp, anzahl: Int): Boolean = breite > 0.dp && zeit + 1.dp + spalteMin * maxOf(1, anzahl) <= breite
}

/**
 * Das Raster. `kopfVersatz` schiebt den Kopf mit den Platznummern nach unten,
 * damit er beim Rollen oben stehen bleibt (in Pixeln, 0 = an seinem Platz).
 */
@Composable
fun PlatzRaster(m: PlaetzeModell, kopfVersatz: () -> Float = { 0f }) {
    val f = TcmTheme.farben
    // Jede Minute neu: rote Linie und freie Flaechen ruecken mit der Uhr.
    val jetzt = rememberJetzt(m)
    val jetztMin = if (m.datum == Zeit.berlinDay(jetzt)) Zeit.localMinutes(jetzt) else null
    if (m.plaetze.isEmpty()) return
    val hoehe = RasterMass.px(m.schluss - m.oeffnung)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val anzahl = m.plaetze.size
        val spalte = RasterMass.spalte(maxWidth, anzahl)
        val passt = RasterMass.passt(maxWidth, anzahl)
        // Der Kopf darf hoechstens bis zum Ende des Rasters wandern.
        val grenze = with(LocalDensity.current) { hoehe.toPx() }
        val versatz = { kopfVersatz().coerceIn(0f, grenze) }
        Row {
            Column(Modifier.width(RasterMass.zeit)) {
                Box(
                    Modifier
                        .zIndex(1f)
                        .graphicsLayer { translationY = versatz() }
                        .schluckeTipps()
                        .width(RasterMass.zeit)
                        .height(RasterMass.kopf + 1.dp)
                        .background(f.bg),
                )
                Zeitspalte(m, hoehe)
            }
            Spacer(Modifier.width(1.dp))
            Column(
                Modifier
                    .then(if (passt) Modifier else Modifier.horizontalScroll(rememberScrollState()))
                    .semantics { contentDescription = "Belegung nach Plätzen und Uhrzeit" },
            ) {
                Kopfzeile(
                    m.plaetze,
                    m.auswahl?.platzId,
                    spalte,
                    Modifier
                        .zIndex(1f)
                        .graphicsLayer { translationY = versatz() }
                        .schluckeTipps(),
                )
                Tag(m, jetzt, jetztMin, spalte, hoehe)
            }
        }
    }
}

/** Die Plaetze als Spaltenkoepfe: nur die Nummer, der Name steht fuer TalkBack dabei. */
@Composable
private fun Kopfzeile(plaetze: List<AktiverPlatz>, gewaehlt: String?, spalte: Dp, modifier: Modifier) {
    val f = TcmTheme.farben
    // Die Spalten sind schmal: hier waechst die Schrift nicht mit.
    val dichte = LocalDensity.current
    Row(
        modifier
            .height(RasterMass.kopf + 1.dp)
            .background(f.bg),
    ) {
        for (p in plaetze) {
            Box(
                Modifier
                    .width(spalte)
                    .height(RasterMass.kopf)
                    .semantics(mergeDescendants = true) {
                        contentDescription = p.name ?: ""
                        heading()
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    PlaetzeLogik.platzNummer(p.name, p.kurzname),
                    style = Entwurf.schrift(with(dichte) { 17.dp.toSp() }, FontWeight.Bold),
                    // Der Platz der Auswahl steht blau.
                    color = if (p.id == gewaehlt) f.blueInk else f.ink,
                    maxLines = 1,
                )
            }
        }
    }
}

/** Wie im Entwurf: nur die vollen Stunden, klein und fett oben an der Zelle. */
@Composable
private fun Zeitspalte(m: PlaetzeModell, hoehe: Dp) {
    val f = TcmTheme.farben
    val dichte = LocalDensity.current
    val marken = generateSequence(ceil(m.oeffnung / 60.0).toInt() * 60) { it + 60 }.takeWhile { it < m.schluss }.toList()
    Box(
        Modifier
            .width(RasterMass.zeit)
            .height(hoehe)
            .clearAndSetSemantics {},
    ) {
        for (s in marken) {
            Text(
                "%02d".format(s / 60),
                style = Entwurf.schrift(with(dichte) { 13.dp.toSp() }, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                color = f.ink2,
                maxLines = 1,
                modifier = Modifier.offset(x = 4.dp, y = RasterMass.px(s - m.oeffnung) + 2.dp),
            )
        }
    }
}

@Composable
private fun Tag(m: PlaetzeModell, jetzt: Instant, jetztMin: Int?, spalte: Dp, hoehe: Dp) {
    val f = TcmTheme.farben
    val oeffnung = m.oeffnung
    val schluss = m.schluss
    val heute = Zeit.berlinDay(jetzt)
    val vorbeiBis = PlaetzeLogik.vorbeiBis(m.datum, heute, Zeit.localMinutes(jetzt), oeffnung, schluss)
    val schleier = vorbeiFarbe(f.ink)
    Row(
        Modifier
            .height(hoehe)
            .drawWithContent {
                drawContent()
                // Was vorbei ist, leicht abgedunkelt: dort wird nicht mehr gebucht.
                // Nur gezeichnet, nicht antippbar - vergangene Spiele bleiben offen.
                if (vorbeiBis > oeffnung) {
                    drawRect(schleier, size = Size(size.width, RasterMass.px(vorbeiBis - oeffnung).toPx()))
                }
                // Rot wie die Jetzt-Linie der Kalender-App, links ein Punkt; ueber den Bloecken.
                if (jetztMin != null && jetztMin in oeffnung..schluss) {
                    val y = RasterMass.px(jetztMin - oeffnung).toPx()
                    val punkt = 3.5.dp.toPx()
                    drawLine(f.red, Offset(0f, y), Offset(size.width, y), 1.5.dp.toPx())
                    drawCircle(f.red, radius = punkt, center = Offset(punkt, y))
                }
            },
    ) {
        for (p in m.plaetze) Spalte(m, p, jetzt, spalte)
    }
}

@Composable
private fun Spalte(m: PlaetzeModell, platz: AktiverPlatz, jetzt: Instant, breite: Dp) {
    val f = TcmTheme.farben
    val oeffnung = m.oeffnung
    val hier = remember(m.belegung, platz.id) { m.belegung.filter { it.platzId == platz.id } }
    val luecken = remember(m.datum, platz.id, oeffnung, m.schluss, m.raster, m.dauer, hier, m.vorlauf, jetzt) {
        Platzplan.freeGaps(m.datum, platz.id, oeffnung, m.schluss, m.raster, m.dauer, hier, m.vorlauf, jetzt)
    }
    val innen = breite - RasterMass.rand * 2
    val zelle = f.surf
    val linie = f.line2.mal(0.7f)
    Box(
        Modifier
            .width(breite)
            .fillMaxHeight()
            .drawBehind {
                // Wie im Entwurf steht das Gitter ueberall, auch in vergangenen Stunden; antippbar ist nur, was frei ist.
                val r = CornerRadius(RasterMass.ecke.toPx())
                val rand = RasterMass.rand.toPx()
                val b = 1.dp.toPx()
                var s = (oeffnung / 60) * 60
                while (s < m.schluss) {
                    val von = maxOf(s, oeffnung)
                    val bis = minOf(s + 60, m.schluss)
                    val oben = RasterMass.px(von - oeffnung).toPx() + rand
                    val h = maxOf(RasterMass.px(bis - von).toPx() - 2 * rand, 4.dp.toPx())
                    val w = size.width - 2 * rand
                    drawRoundRect(zelle, Offset(rand, oben), Size(w, h), r)
                    drawRoundRect(linie, Offset(rand + b / 2, oben + b / 2), Size(w - b, h - b), r, style = Stroke(b))
                    s += 60
                }
            },
    ) {
        for (l in luecken) {
            FreieFlaeche(platz, l, innen, Modifier.offset(x = RasterMass.rand, y = RasterMass.px(l.from - oeffnung))) { minute ->
                m.auswahl = Auswahl(platz.id, Platzplan.startInGap(l, minute, m.raster, m.dauer), l.until)
            }
        }
        // Beim Nachladen nur die betroffene Buchung ein- oder ausblenden.
        val still = ruhig()
        val wechsel = updateTransition(hier, label = "Platzbelegung")
        val sichtbar = if (still || hier == wechsel.currentState) hier else (hier + wechsel.currentState).distinctBy { it.belegungId }
        for (b in sichtbar) key(b.belegungId) {
            val da = hier.any { it.belegungId == b.belegungId }
            val deckung = wechsel.animateFloat(
                transitionSpec = { tween(if (still) 0 else if (da) 200 else 250) },
                label = "Belegung",
            ) { liste -> if (liste.any { it.belegungId == b.belegungId }) 1f else 0f }
            val von = maxOf(oeffnung, Zeit.minutesOf(b.beginn))
            val bis = minOf(m.schluss, Zeit.minutesOf(b.ende))
            if (bis > von) {
                Block(
                    belegung = b,
                    platz = platz,
                    breite = innen,
                    hoehe = maxOf(RasterMass.px(bis - von) - RasterMass.rand * 2, 10.dp),
                    kannAuf = da && m.oeffnebar(b),
                    markiert = m.markiert?.trifft(b) == true,
                    modifier = Modifier.offset(x = RasterMass.rand, y = RasterMass.px(von - oeffnung) + RasterMass.rand)
                        .graphicsLayer { alpha = deckung.value }
                        .then(if (da) Modifier else Modifier.clearAndSetSemantics {}),
                ) { m.oeffne(b) }
            }
        }
        AuswahlFlaeche(m, platz.id, innen)
    }
}

/** Die ausgewaehlte Zeit. Nur sie liest `m.auswahl`, und nur auf ihrem Platz: Ein Tipp rechnet sonst alle Spalten neu. */
@Composable
private fun AuswahlFlaeche(m: PlaetzeModell, platzId: String, breite: Dp) {
    val f = TcmTheme.farben
    val still = ruhig()
    val hier by remember(m, platzId) { derivedStateOf { m.auswahl?.takeIf { it.platzId == platzId } } }
    val auswahl = updateTransition(hier, label = "Platzwahl")
    val a = auswahl.targetState ?: return
    val deckung = auswahl.animateFloat(transitionSpec = { tween(if (still) 0 else 180) }, label = "Auswahl") {
        if (it == a) 1f else 0f
    }
    // Ausgewaehlt ist hellblau mit blauer Linie - Gelb bleibt dem eigenen Spiel.
    val ecke = RoundedCornerShape(RasterMass.ecke)
    Box(
        Modifier
            .offset(x = RasterMass.rand, y = RasterMass.px(a.minute - m.oeffnung) + RasterMass.rand)
            .size(breite, RasterMass.px(m.dauer) - RasterMass.rand * 2)
            .graphicsLayer { alpha = deckung.value }
            .background(f.blueSoft, ecke)
            .border(2.dp, f.blue, ecke)
            .clearAndSetSemantics {},
        contentAlignment = Alignment.Center,
    ) {
        Text(
            Zeit.minutesToTime(a.minute),
            style = TcmSchrift.display(Schrift.gewichtFett, with(LocalDensity.current) { 10.5.dp.toSp() })
                .copy(fontFeatureSettings = "tnum"),
            color = f.blueInk,
            maxLines = 1,
        )
    }
}

/**
 * Eine freie Zeit als antippbare Flaeche ueber dem Gitter. Die Stelle des Fingers bestimmt den Beginn; TalkBack
 * tippt ohne Stelle und bekommt den fruehesten.
 */
@Composable
private fun FreieFlaeche(platz: AktiverPlatz, luecke: FreeGap, breite: Dp, modifier: Modifier, wahl: (Int) -> Unit) {
    val stundePx = with(LocalDensity.current) { RasterMass.stunde.toPx() }
    // Die Zellen zeichnet das Gitter darunter; hier nur die antippbare Flaeche.
    Box(
        modifier
            .size(breite, RasterMass.px(luecke.until - luecke.from))
            .pointerInput(luecke) {
                detectTapGestures { ort -> wahl(luecke.from + floor(ort.y / stundePx * 60).toInt()) }
            }
            .clearAndSetSemantics {
                contentDescription = "${platz.name ?: ""}, frei von ${Zeit.minutesToTime(luecke.from)} bis ${Zeit.minutesToTime(luecke.until)} Uhr"
                role = Role.Button
                onClick(label = "${Zeit.minutesToTime(luecke.from)} Uhr zum Buchen auswählen") {
                    wahl(luecke.from)
                    true
                }
            },
    )
}

/** Die schmalen Spalten zeigen „Du“ oder das Mitspielersymbol. Details stehen im Blatt. */
@Composable
private fun Block(
    belegung: TagesBelegung,
    platz: AktiverPlatz,
    breite: Dp,
    hoehe: Dp,
    kannAuf: Boolean,
    markiert: Boolean,
    modifier: Modifier,
    aktion: () -> Unit,
) {
    val f = TcmTheme.farben
    val l = Platzplan.occupancyLabel(belegung)
    val form = RoundedCornerShape(RasterMass.ecke)
    Box(
        modifier
            .size(breite, hoehe)
            .clip(form)
            .belegungsFlaeche(l.art, f, RasterMass.ecke)
            .then(if (markiert) Modifier.border(2.5.dp, f.blue, form) else Modifier)
            .clickable(enabled = kannAuf, onClickLabel = "Öffnet die Buchung", role = Role.Button, onClick = aktion)
            .semantics(mergeDescendants = true) { contentDescription = "${platz.name ?: ""}, ${l.spoken}" },
        contentAlignment = Alignment.Center,
    ) {
        if (hoehe >= 20.dp && l.art == TimelineKind.SUCHT) {
            Icon(Symbol.personPlus, contentDescription = null, modifier = Modifier.size(18.dp), tint = f.blueInk)
        } else if (hoehe >= 20.dp && l.art == TimelineKind.EIGEN) {
            Text(
                "Du",
                style = Entwurf.schrift(with(LocalDensity.current) { 14.dp.toSp() }, FontWeight.Bold),
                color = belegungsText(l.art, f),
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

/**
 * Legende ueber dem Raster, umbrechend wie im Entwurf. Jedes Kaestchen mit
 * Rand oder Muster: die Toenungen allein liegen unter 3:1 (U29).
 */
@Composable
fun RasterLegende() {
    val f = TcmTheme.farben
    val ecke = RoundedCornerShape(5.dp)
    Legende(
        listOf(
            "frei" to Modifier.background(f.surf, ecke).border(1.dp, f.line2, ecke),
            "vorbei" to Modifier.background(f.surf, ecke).background(vorbeiFarbe(f.ink), ecke).border(1.dp, f.line2, ecke),
            "belegt" to Modifier.belegungsFlaeche(TimelineKind.BELEGT, f, 5.dp),
            "Du" to Modifier.belegungsFlaeche(TimelineKind.EIGEN, f, 5.dp),
            "sucht Mitspieler" to Modifier.belegungsFlaeche(TimelineKind.SUCHT, f, 5.dp),
            "Training" to Modifier.belegungsFlaeche(TimelineKind.SERIE, f, 5.dp),
            "gesperrt" to Modifier.belegungsFlaeche(TimelineKind.GESPERRT, f, 5.dp),
        ),
        breite = 18.dp,
        hoehe = 18.dp,
    )
}

/** Schleier ueber vergangener Zeit (im Web --vorbei: 5 % Textfarbe) */
private fun vorbeiFarbe(ink: Color): Color = ink.copy(alpha = 0.07f)
