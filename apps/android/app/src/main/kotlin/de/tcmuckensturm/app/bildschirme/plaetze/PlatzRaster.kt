/*
 * Der Belegungsplan als Raster im iOS-Stil (PlatzRaster.swift der iOS-App,
 * docs/design/ios-stil.md Abschnitt 3)
 *
 * Links die Uhrzeiten von Oeffnung bis Schluss, 64 dp je Stunde, daneben je
 * Platz eine Spalte. Freie Zeiten sind weisse Zellen mit Linie; eine antippen
 * waehlt Platz und Beginn aus (hellblau). Gebucht wird erst ueber die Leiste
 * unten und das Blatt. Belegungen sind Bloecke wie Termine in der
 * Kalender-App: getoente Flaeche mit Streifen links, eigen gelb mit "Du",
 * Mitspieler gesucht gestrichelt mit "+", gesperrt schraffiert.
 *
 * Eine Spalte ist mindestens 34 dp breit. Passen nicht alle Plaetze, wischt
 * man waagerecht; die Zeitspalte bleibt stehen. Der Kopf mit den Nummern
 * bleibt beim senkrechten Rollen oben stehen (`kopfVersatz`, vom Bildschirm
 * aus der Rollposition gerechnet). Was frei ist, rechnet der Kern (freeGaps),
 * was TalkBack vorliest ebenfalls (occupancyLabel).
 */

package de.tcmuckensturm.app.bildschirme.plaetze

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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.FreeGap
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.TimelineKind
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.math.ceil
import kotlin.math.floor

/** Masse des Rasters (Mass in PlatzRaster.swift). */
object RasterMass {
    /** Eine halbe Stunde ist 32 dp hoch. */
    val stunde = 64.dp
    val kopf = 38.dp
    val zeit = 48.dp

    /** Schmaler wird eine Platzspalte nicht; passen nicht alle, wischt man waagerecht. */
    val spalteMin = 34.dp
    val rand = 1.5.dp
    val ecke = Radius.block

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
    val form = RoundedCornerShape(Radius.karte)
    if (m.plaetze.isEmpty()) return
    val hoehe = RasterMass.px(m.schluss - m.oeffnung)
    BoxWithConstraints(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(f.surf2)
            .border(1.dp, f.line, form),
    ) {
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
                        .background(f.surf)
                        .drawBehind { drawLine(f.line, Offset(0f, size.height - 0.5.dp.toPx()), Offset(size.width, size.height - 0.5.dp.toPx()), 1.dp.toPx()) },
                )
                Zeitspalte(m, hoehe)
            }
            Box(Modifier.width(1.dp).height(RasterMass.kopf + 1.dp + hoehe).background(f.line))
            Column(
                Modifier
                    .then(if (passt) Modifier else Modifier.horizontalScroll(rememberScrollState()))
                    .semantics { contentDescription = "Belegung nach Plätzen und Uhrzeit" },
            ) {
                Kopfzeile(
                    m.plaetze,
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

/**
 * Der stehende Kopf liegt ueber dem gerollten Raster: er faengt Tipps selbst ab,
 * sonst waehlte ein Tipp auf die Nummern unsichtbar die Zeit oder den Block darunter.
 */
private fun Modifier.schluckeTipps(): Modifier = pointerInput(Unit) { detectTapGestures { } }

/** Die Plaetze als Spaltenkoepfe: nur die Nummer, der Name steht fuer TalkBack dabei. */
@Composable
private fun Kopfzeile(plaetze: List<AktiverPlatz>, spalte: Dp, modifier: Modifier) {
    val f = TcmTheme.farben
    // Die Spalten sind schmal: hier waechst die Schrift nicht mit.
    val dichte = LocalDensity.current
    Row(
        modifier
            .height(RasterMass.kopf + 1.dp)
            .background(f.surf)
            .drawBehind { drawLine(f.line, Offset(0f, size.height - 0.5.dp.toPx()), Offset(size.width, size.height - 0.5.dp.toPx()), 1.dp.toPx()) },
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
                    PlaetzeLogik.platzNummer(p.name, p.shortName),
                    style = TcmSchrift.display(Schrift.gewichtFett, with(dichte) { 15.dp.toSp() }),
                    color = f.ink,
                    maxLines = 1,
                )
            }
        }
    }
}

/** Volle und halbe Stunden links, die vollen kraeftiger. */
@Composable
private fun Zeitspalte(m: PlaetzeModell, hoehe: Dp) {
    val f = TcmTheme.farben
    val dichte = LocalDensity.current
    val marken = generateSequence(ceil(m.oeffnung / 30.0).toInt() * 30) { it + 30 }.takeWhile { it < m.schluss }.toList()
    Box(
        Modifier
            .width(RasterMass.zeit)
            .height(hoehe)
            .clearAndSetSemantics {},
    ) {
        for (s in marken) {
            val voll = s % 60 == 0
            Box(
                Modifier
                    .offset(y = RasterMass.px(s - m.oeffnung))
                    .size(RasterMass.zeit, RasterMass.px(30)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    Zeit.minutesToTime(s),
                    style = TcmSchrift.display(
                        if (voll) Schrift.gewichtHalbfett else Schrift.gewichtNormal,
                        with(dichte) { 10.5.dp.toSp() },
                    ).copy(fontFeatureSettings = "tnum"),
                    color = if (voll) f.ink2 else f.muted,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun Tag(m: PlaetzeModell, jetzt: Instant, jetztMin: Int?, spalte: Dp, hoehe: Dp) {
    val f = TcmTheme.farben
    val oeffnung = m.oeffnung
    val schluss = m.schluss
    val volle = generateSequence(ceil(oeffnung / 60.0).toInt() * 60) { it + 60 }.takeWhile { it < schluss }.toList()

    Row(
        Modifier
            .height(hoehe)
            .drawBehind {
                // Stundenlinien unter den Zellen
                for (s in volle) {
                    val y = RasterMass.px(s - oeffnung).toPx()
                    if (y > 0f) drawLine(f.line, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
                }
            }
            .drawWithContent {
                drawContent()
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
    val luecken = Platzplan.freeGaps(
        m.datum, platz.id, oeffnung, m.schluss, m.raster, m.dauer, m.belegung, m.vorlauf, jetzt,
    )
    val hier = m.belegung.filter { it.courtId == platz.id }
    val innen = breite - RasterMass.rand * 2
    Box(
        Modifier
            .width(breite)
            .fillMaxHeight()
            .drawWithContent {
                drawContent()
                drawLine(f.line.mal(0.6f), Offset(0f, 0f), Offset(0f, size.height), 1.dp.toPx())
            },
    ) {
        for (l in luecken) {
            FreieFlaeche(platz, l, innen, Modifier.offset(x = RasterMass.rand, y = RasterMass.px(l.from - oeffnung))) { minute ->
                m.auswahl = Auswahl(platz.id, Platzplan.startInGap(l, minute, m.raster, m.dauer), l.until)
            }
        }
        for (b in hier) {
            val von = maxOf(oeffnung, Zeit.minutesOf(b.startsAt))
            val bis = minOf(m.schluss, Zeit.minutesOf(b.endsAt))
            if (bis > von) {
                Block(
                    belegung = b,
                    platz = platz,
                    breite = innen,
                    hoehe = maxOf(RasterMass.px(bis - von) - RasterMass.rand * 2, 10.dp),
                    kannAuf = m.oeffnebar(b),
                    markiert = m.markiert?.trifft(b) == true,
                    modifier = Modifier.offset(x = RasterMass.rand, y = RasterMass.px(von - oeffnung) + RasterMass.rand),
                ) { m.oeffne(b) }
            }
        }
        val a = m.auswahl
        if (a != null && a.courtId == platz.id) {
            // Ausgewaehlt ist hellblau mit blauer Linie - Gelb bleibt dem eigenen Spiel.
            val ecke = RoundedCornerShape(RasterMass.ecke)
            Box(
                Modifier
                    .offset(x = RasterMass.rand, y = RasterMass.px(a.minute - oeffnung) + RasterMass.rand)
                    .size(innen, RasterMass.px(m.dauer) - RasterMass.rand * 2)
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
    }
}

/**
 * Eine freie Zeit: je Stunde eine weisse Zelle mit Linie, zusammen eine
 * antippbare Flaeche. Die Stelle des Fingers bestimmt den Beginn; TalkBack
 * tippt ohne Stelle und bekommt den fruehesten.
 */
@Composable
private fun FreieFlaeche(platz: AktiverPlatz, luecke: FreeGap, breite: Dp, modifier: Modifier, wahl: (Int) -> Unit) {
    val f = TcmTheme.farben
    val stundePx = with(LocalDensity.current) { RasterMass.stunde.toPx() }
    // Eine Zelle je Stunde; beginnt oder endet die Luecke zur halben, ist die Zelle kuerzer.
    val grenzen = listOf(luecke.from) +
        generateSequence((luecke.from / 60 + 1) * 60) { it + 60 }.takeWhile { it < luecke.until }.toList() +
        listOf(luecke.until)
    Box(
        modifier
            .size(breite, RasterMass.px(luecke.until - luecke.from))
            .drawBehind {
                val r = CornerRadius(RasterMass.ecke.toPx())
                val rand = RasterMass.rand.toPx()
                val linie = 1.dp.toPx()
                for ((von, bis) in grenzen.zipWithNext()) {
                    val oben = RasterMass.px(von - luecke.from).toPx() + rand
                    val h = maxOf(RasterMass.px(bis - von).toPx() - 2 * rand, 4.dp.toPx())
                    drawRoundRect(f.surf, topLeft = Offset(0f, oben), size = Size(size.width, h), cornerRadius = r)
                    drawRoundRect(
                        f.line,
                        topLeft = Offset(linie / 2, oben + linie / 2),
                        size = Size(size.width - linie, h - linie),
                        cornerRadius = r,
                        style = Stroke(width = linie),
                    )
                }
            }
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

/** Eine Belegung als Block. Die Spalten sind schmal: im Block steht nur "Du" oder "+", der Rest im Blatt. */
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
    val zeichen = belegungsZeichen(l.art)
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
        if (zeichen != null && hoehe >= 20.dp) {
            Text(
                zeichen,
                style = TcmSchrift.display(Schrift.gewichtFett, with(LocalDensity.current) { (if (zeichen == "+") 16.dp else 12.5.dp).toSp() }),
                color = belegungsText(l.art, f),
                maxLines = 1,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

/**
 * Legende ueber dem Raster: bricht um und zeigt alle Arten, auch "gesperrt"
 * und "vorbei" (docs/design/ios-stil.md, Abschnitt 3). Jedes Kaestchen mit
 * Streifen oder Rand: die Toenungen allein liegen unter 3:1 (U29).
 */
@Composable
fun RasterLegende() {
    val f = TcmTheme.farben
    val ecke = RoundedCornerShape(4.dp)
    val frei = Modifier
        .background(f.surf, ecke)
        .border(1.dp, f.line2, ecke)
    val vorbei = Modifier
        .background(f.surf2, ecke)
        .border(1.dp, f.line, ecke)
    Legende(
        listOf(
            "frei" to frei,
            "belegt" to Modifier.belegungsFlaeche(TimelineKind.BELEGT, f, 4.dp),
            "Du" to Modifier.belegungsFlaeche(TimelineKind.EIGEN, f, 4.dp),
            "sucht Mitspieler" to Modifier.belegungsFlaeche(TimelineKind.SUCHT, f, 4.dp),
            "Training" to Modifier.belegungsFlaeche(TimelineKind.SERIE, f, 4.dp),
            "gesperrt" to Modifier.belegungsFlaeche(TimelineKind.GESPERRT, f, 4.dp),
            "vorbei" to vorbei,
        ),
        breite = 16.dp,
        hoehe = 16.dp,
    )
}
