/*
 * Bausteine des Tabs Plaetze: Farben einer Belegung, Legende, Knoepfe,
 * Segmente, Chips und Felder des Blatts
 *
 * Wie die gleichnamigen Views in PlatzRaster.swift und Buchungsblatt.swift
 * der iOS-App. Ziele mindestens 48 dp hoch (Material, U18).
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.SchalterZeile
import de.tcmuckensturm.app.bildschirme.Segment as SegmentSchalter
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.LeiserKnopf
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Palette
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.TimelineKind
import java.time.Instant
import kotlinx.coroutines.delay

// ---- Zeit ---------------------------------------------------------------------------

/** Die Zeit fuer Plan und Raster; jede volle Minute neu, solange das Modell live ist. */
@Composable
fun rememberJetzt(m: PlaetzeModell): Instant {
    var jetzt by remember { mutableStateOf(m.uhr()) }
    if (m.live) {
        LaunchedEffect(Unit) {
            while (true) {
                jetzt = m.uhr()
                delay(60_000L - jetzt.toEpochMilli() % 60_000L)
            }
        }
    }
    return jetzt
}

// ---- Belegungsfarben ------------------------------------------------------------------

/**
 * Farben einer Belegung wie Termine in der Kalender-App (BelegungsStil in
 * iOS, docs/design/ios-stil.md Abschnitt 3): eine getoente Flaeche mit
 * kraeftigem Streifen links (3). Eigen gelb ("deins"), fremd hellblau,
 * Mitspieler gesucht hellblau mit gestricheltem Rand und "+", Training grau,
 * gesperrt schraffiert.
 */
fun belegungsText(art: TimelineKind, f: Palette): Color = when (art) {
    TimelineKind.EIGEN -> f.ink
    TimelineKind.BELEGT, TimelineKind.SUCHT -> f.blueInk
    TimelineKind.SERIE -> f.ink2
    TimelineKind.GESPERRT -> f.muted
}

/** Deckkraft wie `.opacity` in SwiftUI: multipliziert, statt sie zu setzen (line ist dunkel schon durchscheinend). */
fun Color.mal(faktor: Float): Color = copy(alpha = alpha * faktor)

/** Was im Block steht: "Du" und "+", sonst nichts. */
fun belegungsZeichen(art: TimelineKind): String? = when (art) {
    TimelineKind.EIGEN -> "Du"
    TimelineKind.SUCHT -> "+"
    else -> null
}

/** Die Flaeche einer Belegung, gezeichnet hinter dem Inhalt. */
fun Modifier.belegungsFlaeche(art: TimelineKind, f: Palette, radius: Dp): Modifier = drawBehind {
    val r = CornerRadius(radius.toPx())
    val form = Path().apply { addRoundRect(RoundRect(0f, 0f, size.width, size.height, r)) }
    clipPath(form) {
        when (art) {
            TimelineKind.EIGEN -> drawRect(f.gold.mal(0.32f))
            TimelineKind.BELEGT, TimelineKind.SUCHT -> drawRect(f.blueSoft)
            TimelineKind.SERIE -> drawRect(f.surf3)
            TimelineKind.GESPERRT -> {
                drawRect(f.surf3)
                // Schraege Linien fuer Sperrungen
                val schritt = 6.dp.toPx()
                var x = -size.height
                while (x < size.width) {
                    drawLine(f.rahmen.mal(0.55f), Offset(x, size.height), Offset(x + size.height, 0f), 1.5.dp.toPx())
                    x += schritt
                }
            }
        }
        if (art == TimelineKind.SUCHT) {
            val b = 1.dp.toPx()
            drawRoundRect(
                f.blue.mal(0.6f),
                topLeft = Offset(b / 2, b / 2),
                size = size.copy(width = size.width - b, height = size.height - b),
                cornerRadius = r,
                style = Stroke(width = b, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.dp.toPx()))),
            )
        }
        val streifen = when (art) {
            TimelineKind.EIGEN -> f.gold
            TimelineKind.BELEGT -> f.blue.mal(0.55f)
            TimelineKind.SUCHT -> f.blue
            TimelineKind.SERIE -> f.ink2.mal(0.6f)
            TimelineKind.GESPERRT -> f.rahmen
        }
        drawRect(streifen, size = size.copy(width = 3.dp.toPx()))
    }
}

/** Gestrichelter Rand fuer leere Plaetze und die Knoepfe "+ Mitglied" / "+ Gast". */
fun Modifier.gestrichelt(farbe: Color, radius: Dp, breite: Dp = 1.5.dp): Modifier = drawBehind {
    val b = breite.toPx()
    drawRoundRect(
        farbe,
        topLeft = Offset(b / 2, b / 2),
        size = size.copy(width = size.width - b, height = size.height - b),
        cornerRadius = CornerRadius(radius.toPx()),
        style = Stroke(width = b, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))),
    )
}

/** Eine Legende als umbrechende Zeile; fuer TalkBack ohne Bedeutung, die Bloecke sagen es selbst. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Legende(eintraege: List<Pair<String, Modifier>>, breite: Dp, hoehe: Dp) {
    val f = TcmTheme.farben
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.clearAndSetSemantics {},
    ) {
        for ((name, kaestchen) in eintraege) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(kaestchen.size(breite, hoehe))
                Text(name, style = TcmSchrift.text(Schrift.gewichtNormal, 13.sp), color = f.ink2)
            }
        }
    }
}

// ---- Texte ------------------------------------------------------------------------------

@Composable
fun Feldname(text: String, zusatz: String? = null) {
    val f = TcmTheme.farben
    Text(
        buildAnnotatedString {
            withStyle(SpanStyle(color = f.muted)) { append(text.uppercase()) }
            if (zusatz != null) {
                withStyle(
                    SpanStyle(fontFamily = TcmSchrift.text, fontWeight = Schrift.gewichtNormal, color = f.muted, letterSpacing = 0.sp),
                ) { append(" · $zusatz") }
            }
        },
        style = TcmSchrift.kicker,
        modifier = Modifier.padding(bottom = 8.dp).semantics { heading() },
    )
}

/** Rueckmeldung der Datenbank, steht ueber dem Hauptknopf; TalkBack liest sie vor. */
@Composable
fun FehlerText(text: String?) {
    if (text == null) return
    Text(
        text,
        style = TcmSchrift.text(Schrift.gewichtMittel, 14.sp),
        color = TcmTheme.farben.redInk,
        modifier = Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite },
    )
}

@Composable
fun Fussnote(text: String) {
    Text(
        text,
        style = TcmSchrift.text(Schrift.gewichtNormal, Schrift.klein),
        color = TcmTheme.farben.muted,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth(),
    )
}

/** Was zum Buchen noch fehlt - neutral, es ist kein Fehler. */
@Composable
fun Besetzungshinweis(text: String) {
    val f = TcmTheme.farben
    Text(
        text,
        style = TcmSchrift.text(Schrift.gewichtNormal, 14.sp).copy(lineHeight = 19.sp),
        color = f.ink2,
        modifier = Modifier
            .fillMaxWidth()
            .background(f.chip, RoundedCornerShape(Radius.klein + 6.dp))
            .padding(vertical = 12.dp, horizontal = 14.dp),
    )
}

// ---- Knoepfe ----------------------------------------------------------------------------

/**
 * Kurzform fuer die Blaetter der Plaetze: neutral (weiss mit Linie), mit
 * `gefahr` roter Text mit roter Linie. Dahinter steht der zentrale Knopf.
 */
@Composable
fun Nebenknopf(
    text: String,
    modifier: Modifier = Modifier,
    gefahr: Boolean = false,
    gesperrt: Boolean = false,
    klein: Boolean = false,
    aktion: () -> Unit,
) = LeiserKnopf(text, modifier, rot = gefahr, klein = klein, gesperrt = gesperrt, aktion = aktion)

/** Runder Knopf mit Symbol (Vortag, Folgetag, Schliessen), 48 dp. */
@Composable
fun Rundknopf(
    beschriftung: String,
    aus: Boolean = false,
    hintergrund: Color = TcmTheme.farben.surf2,
    groesse: Dp = 48.dp,
    aktion: () -> Unit,
    symbol: @Composable () -> Unit,
) {
    Box(
        Modifier
            .size(groesse)
            .alpha(if (aus) 0.4f else 1f)
            .clip(CircleShape)
            .background(hintergrund)
            .clickable(enabled = !aus, role = Role.Button, onClick = aktion)
            .semantics { contentDescription = beschriftung },
        contentAlignment = Alignment.Center,
    ) { symbol() }
}

// ---- Eingaben ---------------------------------------------------------------------------

/** Eine Wahl aus Segmenten mit erkennbar aktivem Feld; einzelne Werte lassen sich abschalten. */
data class Segment<T>(val wert: T, val label: String, val aus: Boolean = false)

/** Der Segment-Schalter von iOS fuer zwei bis drei Werte (Beginn, Spielform, Fuer wen). */
@Composable
fun <T> Segmente(beschriftung: String, optionen: List<Segment<T>>, wert: T, wahl: (T) -> Unit, modifier: Modifier = Modifier) {
    val aus = optionen.filter { it.aus }.map { it.wert }.toSet()
    SegmentSchalter(
        optionen.map { it.wert to it.label },
        wert,
        modifier,
        beschriftung = beschriftung,
        gesperrt = optionen.isNotEmpty() && optionen.all { it.aus },
        rolle = Role.RadioButton,
        aus = { it in aus },
        wahl = wahl,
    )
}

/** Ein Wert mit Minus und Plus in einer Pille (Uhrzeit, LK), darueber sein Name. */
@Composable
fun Schrittfeld(
    name: String,
    wert: String,
    wertLabel: String,
    wenigerLabel: String,
    mehrLabel: String,
    wenigerAus: Boolean,
    mehrAus: Boolean,
    weniger: () -> Unit,
    mehr: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val f = TcmTheme.farben
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(name, style = TcmSchrift.text(Schrift.gewichtMittel, 14.sp), color = f.ink2)
        Row(
            Modifier
                .fillMaxWidth()
                .background(f.surf, Kapsel)
                .border(1.dp, f.line2, Kapsel)
                .padding(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Rundknopf(wenigerLabel, aus = wenigerAus, groesse = 44.dp, aktion = weniger) {
                Text("−", style = TcmSchrift.display(Schrift.gewichtFett, 20.sp), color = f.ink)
            }
            Text(
                wert,
                style = TcmSchrift.display(Schrift.gewichtFett, 18.sp).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
                textAlign = TextAlign.Center,
                maxLines = 1,
                modifier = Modifier.weight(1f).semantics { contentDescription = wertLabel },
            )
            Rundknopf(mehrLabel, aus = mehrAus, groesse = 44.dp, aktion = mehr) {
                Icon(Icons.Filled.Add, contentDescription = null, tint = f.ink, modifier = Modifier.size(18.dp))
            }
        }
    }
}

/** "Mitspieler gesucht" mit Erklaerung - ohne sie raet man, was das bewirkt. Eine Schalterzeile in einer Gruppe. */
@Composable
fun GesuchtKarte(an: Boolean, deaktiviert: Boolean = false, wechsel: (Boolean) -> Unit) {
    Gruppe(flaeche = TcmTheme.farben.gruppenGrund) {
        SchalterZeile(
            "Mitspieler gesucht",
            an,
            wechsel,
            erste = true,
            beschreibung = "Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.",
            gesperrt = deaktiviert,
        )
    }
}

/** Ein Mitspieler als Chip: Initialen im Kreis (ohne Buchstaben "?"), Name, optional ein X zum Entfernen. */
@Composable
fun Chip(
    kuerzel: String,
    name: String,
    gelb: Boolean = false,
    istGast: Boolean = false,
    leer: Boolean = false,
    weg: (() -> Unit)? = null,
    wegLabel: String? = null,
) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .heightIn(min = 40.dp)
            .then(
                if (leer) {
                    Modifier.gestrichelt(f.line2, 20.dp)
                } else {
                    Modifier.background(f.surf2, CircleShape).border(1.dp, f.line, CircleShape)
                },
            )
            .padding(start = 4.dp, end = if (weg == null) 14.dp else 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier
                .size(32.dp)
                .background(
                    when {
                        leer -> Color.Transparent
                        // Gelb heisst "du"; alle anderen hellblau, Gaeste neutral.
                        gelb -> f.gold
                        istGast -> f.surf3
                        else -> f.blueSoft
                    },
                    CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                kuerzel.ifEmpty { "?" },
                style = TcmSchrift.display(Schrift.gewichtFett, Schrift.kicker),
                color = when {
                    gelb -> f.onGold
                    istGast -> f.ink2
                    else -> f.blueInk
                },
            )
        }
        Text(
            name,
            style = TcmSchrift.text(Schrift.gewichtHalbfett, 14.5.sp),
            color = if (leer) f.muted else f.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (weg != null) {
            Box(
                Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .clickable(role = Role.Button, onClick = weg)
                    .semantics { contentDescription = wegLabel ?: "Entfernen" },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Close, contentDescription = null, tint = f.ink2, modifier = Modifier.size(16.dp))
            }
        }
    }
}

/**
 * Ein Tag der Tagesleiste wie in der Kalender-App (TagKachel in iOS): oben
 * der Wochentag klein, darunter die Zahl im Kreis 38. Gewaehlt ist der Kreis
 * blau mit der Zahl in onBrand, heute ist der Text blueInk. Kein Rand.
 */
@Composable
fun TagKachel(tag: String, heute: String? = null, aktiv: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val k = PlaetzeLogik.kachel(tag)
    val istHeute = tag == heute
    // Feste Flaeche: die Schrift ist gedeckelt wie bei den Datumskacheln der Veranstaltungen.
    GedeckelteSchrift {
        Column(
            Modifier
                .widthIn(min = 44.dp)
                .clip(RoundedCornerShape(10.dp))
                .clickable(role = Role.Tab, onClick = aktion)
                .semantics(mergeDescendants = true) {
                    contentDescription = PlaetzeLogik.lesbar(tag) + if (istHeute) ", heute" else ""
                    selected = aktiv
                }
                .padding(vertical = 2.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                k.wochentag,
                style = TcmSchrift.text(Schrift.gewichtHalbfett, 11.sp),
                color = if (istHeute) f.blueInk else f.muted,
                maxLines = 1,
            )
            Box(
                Modifier
                    .size(38.dp)
                    .clip(CircleShape)
                    .background(if (aktiv) f.blue else Color.Transparent),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    "${k.tag}",
                    style = TcmSchrift.text(if (aktiv || istHeute) Schrift.gewichtHalbfett else Schrift.gewichtNormal, 20.sp)
                        .copy(fontFeatureSettings = "tnum"),
                    color = when {
                        aktiv -> f.onBrand
                        istHeute -> f.blueInk
                        else -> f.ink
                    },
                )
            }
        }
    }
}

/** Schriftstil der Kopfzeilen in Tabellen ("BEGINN", "FREI"). */
val kopfStil @Composable get() = TcmSchrift.display(Schrift.gewichtFett, 11.sp, 1.1.sp).copy(color = TcmTheme.farben.muted)
