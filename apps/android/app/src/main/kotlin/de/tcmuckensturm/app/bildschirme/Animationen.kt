/*
 * Kleine Bewegungen nach Aktionen, wie im Entwurf (Seite "Animationen")
 *
 * Nachbau von Animationen.swift der iOS-App. Jede laeuft einmal je Aktion;
 * steht in den Entwickler- oder Bedienungshilfen "Animationen entfernen"
 * (Animator-Dauer 0), entfaellt sie und der Endzustand steht sofort da.
 */

package de.tcmuckensturm.app.bildschirme

import android.provider.Settings
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.R
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.delay

/** Sind Animationen abgeschaltet ("Animationen entfernen")? In Vorschauen und Bildschirmfotos nie. */
@Composable
fun ruhig(): Boolean {
    if (LocalInspectionMode.current) return false
    val context = LocalContext.current
    return remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
}

// ---- Knopf wird zur Bestaetigung ----------------------------------------------

enum class ErledigtStil { GRUEN, GELB, GRAU }

/** Endzustand eines Knopfs nach der Aktion: Haken und kurzer Text. */
data class Erledigt(val text: String, val stil: ErledigtStil = ErledigtStil.GRUEN) {
    @Composable
    fun vorne(): Color = when (stil) {
        ErledigtStil.GRUEN -> TcmTheme.farben.onBrand
        ErledigtStil.GELB -> TcmTheme.farben.onGold
        ErledigtStil.GRAU -> TcmTheme.farben.ink2
    }

    @Composable
    fun hinten(): Color = when (stil) {
        ErledigtStil.GRUEN -> TcmTheme.farben.green
        ErledigtStil.GELB -> TcmTheme.farben.gold
        ErledigtStil.GRAU -> TcmTheme.farben.chip
    }
}

/** Haken, der sich einzeichnet. */
@Composable
fun ZeichnenderHaken(farbe: Color, groesse: Dp = 20.dp, strich: Dp = 2.6.dp) {
    val still = ruhig()
    val anteil = remember { Animatable(if (still) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (!still) {
            delay(80)
            anteil.animateTo(1f, tween(300, easing = FastOutSlowInEasing))
        }
    }
    Canvas(Modifier.size(groesse)) {
        val w = size.width
        val h = size.height
        val punkte = listOf(Offset(w * 0.2f, h * 0.52f), Offset(w * 0.4f, h * 0.72f), Offset(w * 0.8f, h * 0.3f))
        val l1 = (punkte[1] - punkte[0]).getDistance()
        val l2 = (punkte[2] - punkte[1]).getDistance()
        val bis = anteil.value * (l1 + l2)
        val p = Path().apply {
            moveTo(punkte[0].x, punkte[0].y)
            if (bis <= l1) {
                val t = bis / l1
                lineTo(punkte[0].x + (punkte[1].x - punkte[0].x) * t, punkte[0].y + (punkte[1].y - punkte[0].y) * t)
            } else {
                lineTo(punkte[1].x, punkte[1].y)
                val t = (bis - l1) / l2
                lineTo(punkte[1].x + (punkte[2].x - punkte[1].x) * t, punkte[1].y + (punkte[2].y - punkte[1].y) * t)
            }
        }
        drawPath(p, farbe, style = Stroke(strich.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** Inhalt eines Knopfs im erledigten Zustand: Haken und Text. TalkBack sagt den Text an. */
@Composable
fun ErledigtInhalt(erledigt: Erledigt, schrift: TextStyle = Entwurf.schrift(17.sp, FontWeight.Bold)) {
    val haptik = LocalHapticFeedback.current
    LaunchedEffect(erledigt) {
        if (erledigt.stil != ErledigtStil.GRAU) haptik.performHapticFeedback(HapticFeedbackType.Confirm)
    }
    Row(
        Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        ZeichnenderHaken(erledigt.vorne())
        Text(erledigt.text, style = schrift, color = erledigt.vorne())
    }
}

/** Gibt beim Wechsel kurz nach und federt zurueck (Knopf nach der Aktion). */
@Composable
fun Modifier.nachgeben(wert: Any?): Modifier {
    val still = ruhig()
    val s = remember { Animatable(1f) }
    val erster = remember { booleanArrayOf(true) }
    LaunchedEffect(wert) {
        if (erster[0]) {
            erster[0] = false
            return@LaunchedEffect
        }
        if (still) return@LaunchedEffect
        s.animateTo(0.94f, tween(100))
        s.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium))
    }
    return this.graphicsLayer { scaleX = s.value; scaleY = s.value }
}

// ---- Zahlen --------------------------------------------------------------------

/** Zahl rollt beim Aendern (Anzahl, Betrag, freie Plaetze): die neue kommt von unten bzw. oben. */
@Composable
fun RollendeZahl(text: String, style: TextStyle, farbe: Color, modifier: Modifier = Modifier, wert: Double? = null) {
    if (ruhig()) {
        Text(text, style = style, color = farbe, modifier = modifier)
        return
    }
    val vorher = remember { doubleArrayOf(wert ?: 0.0) }
    AnimatedContent(
        targetState = text,
        transitionSpec = {
            val hoch = (wert ?: 0.0) >= vorher[0]
            vorher[0] = wert ?: 0.0
            (slideInVertically(tween(350)) { if (hoch) it else -it } + fadeIn(tween(350)))
                .togetherWith(slideOutVertically(tween(350)) { if (hoch) -it else it } + fadeOut(tween(250)))
        },
        modifier = modifier,
        label = "Zahl",
    ) { t -> Text(t, style = style, color = farbe) }
}

// ---- Spiel laeuft ---------------------------------------------------------------

/** Gruener Punkt, der dezent einen Ring aussendet, solange das Spiel laeuft. */
@Composable
fun LaeuftPunkt(groesse: Dp = 8.dp) {
    val gruen = TcmTheme.farben.green
    val still = ruhig()
    val t = rememberInfiniteTransition(label = "Puls")
    val p by t.animateFloat(
        0f,
        1f,
        infiniteRepeatable(keyframes { durationMillis = 2400; 0f at 600; 1f at 2400 }, RepeatMode.Restart),
        label = "Puls",
    )
    Canvas(Modifier.size(groesse)) {
        val r = size.minDimension / 2
        if (!still) drawCircle(gruen.copy(alpha = 0.45f * (1 - p)), radius = r * (1 + 1.8f * p))
        drawCircle(gruen, radius = r)
    }
}

// ---- Logo -------------------------------------------------------------------------

/** Das Vereinslogo als Ebene (630 x 270); im Dunkeln weiss. */
@Composable
fun LogoEbene(id: Int, modifier: Modifier = Modifier) {
    Image(
        painterResource(id),
        contentDescription = null,
        colorFilter = if (TcmTheme.dunkel) ColorFilter.tint(Color.White) else null,
        modifier = modifier,
    )
}

/** Das ganze Logo, hell farbig, dunkel weiss. */
@Composable
fun VereinsLogo(modifier: Modifier = Modifier) {
    Image(
        painterResource(if (TcmTheme.dunkel) R.drawable.logo_weiss else R.drawable.logo_farbig),
        contentDescription = "TC Muckensturm",
        modifier = modifier,
    )
}

/** Der gelbe Ball aus dem Logo, mit Naht (Masse auf 54 x 54). */
@Composable
fun LogoBall(groesse: Dp = 54.dp, modifier: Modifier = Modifier) {
    Canvas(modifier.size(groesse)) {
        val k = size.width / 54f
        drawCircle(Color(0xFFF8B800))
        val naht = Path().apply {
            moveTo(3 * k, 19 * k)
            quadraticTo(23 * k, 15 * k, 33 * k, 33 * k)
            quadraticTo(43 * k, 51 * k, 51 * k, 53 * k)
        }
        drawPath(naht, Color.White, style = Stroke(4 * k, cap = StrokeCap.Round))
    }
}

/** Waehrend die App ihre Daten holt: der Ball aus dem Logo hüpft. */
@Composable
fun LadeLogo(breite: Dp = 200.dp) {
    val s = breite.value / 630f
    val still = ruhig()
    val t = rememberInfiniteTransition(label = "Ball")
    val y by t.animateFloat(
        0f,
        0f,
        infiniteRepeatable(
            keyframes {
                durationMillis = 1040
                0f at 150
                -46f at 470 using FastOutSlowInEasing
                0f at 790 using FastOutSlowInEasing
                0f at 1040
            },
        ),
        label = "Ball",
    )
    Box(
        Modifier
            .size(breite, breite * 270f / 630f)
            .semantics { contentDescription = "TC Muckensturm wird geladen" },
    ) {
        LogoEbene(R.drawable.logo_ohne_ball, Modifier.size(breite, breite * 270f / 630f))
        LogoBall(
            54.dp * s,
            Modifier.offset(x = (592 - 27).dp * s, y = (207 - 27).dp * s + (if (still) 0f else y).dp * s),
        )
    }
}

// ---- Kurze Pille ------------------------------------------------------------------

/** Kurze dunkle Pille ("Im Kalender eingetragen"); der Aufrufer blendet sie nach zwei Sekunden aus. */
@Composable
fun KurzPille(text: String) {
    val f = TcmTheme.farben
    Text(
        text,
        style = Entwurf.schrift(14.sp, FontWeight.SemiBold),
        color = f.bg,
        modifier = Modifier
            .shadow(10.dp, Kapsel)
            .background(f.ink, Kapsel)
            .padding(horizontal = 12.dp, vertical = 7.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
    )
}

// ---- Rueckgaengig -------------------------------------------------------------------

/**
 * Dunkle Leiste nach dem Eintragen: was eingetragen ist, "Rückgängig",
 * darunter eine Linie, die in acht Sekunden ablaeuft. Ob die Ruecknahme noch
 * geht, entscheidet die Datenbank (void_drink_purchase).
 */
@Composable
fun RueckgaengigLeiste(text: String, laeuft: Boolean, dauer: Int = 8000, modifier: Modifier = Modifier, rueckgaengig: () -> Unit) {
    val f = TcmTheme.farben
    val still = ruhig()
    val rest = remember { Animatable(1f) }
    LaunchedEffect(Unit) { if (!still) rest.animateTo(0f, tween(dauer, easing = LinearEasing)) }
    Column(
        modifier
            .fillMaxWidth()
            .shadow(8.dp, RoundedCornerShape(22.dp))
            .background(f.ink, RoundedCornerShape(22.dp))
            .semantics { liveRegion = LiveRegionMode.Polite },
    ) {
        Row(
            Modifier.padding(start = 16.dp, end = 10.dp, top = 4.dp, bottom = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = f.green, modifier = Modifier.size(20.dp))
            Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.bg, modifier = Modifier.weight(1f))
            Box(
                Modifier
                    .heightIn(min = 48.dp)
                    .widthIn(min = 48.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .clickable(enabled = !laeuft, onClick = rueckgaengig)
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                if (laeuft) {
                    CircularProgressIndicator(color = f.gold, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                } else {
                    Text("Rückgängig", style = Entwurf.schrift(15.sp, FontWeight.Bold), color = f.gold)
                }
            }
        }
        Box(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 8.dp).fillMaxWidth().height(3.dp)) {
            Box(
                Modifier
                    .fillMaxWidth(rest.value)
                    .height(3.dp)
                    .background(f.gold.copy(alpha = 0.9f), Kapsel),
            )
        }
    }
}

// ---- Ziehen zum Aktualisieren ---------------------------------------------------------

/** Der gelbe Ball dreht sich, solange nachgeladen wird. */
@Composable
fun TennisballKreisel(modifier: Modifier = Modifier) {
    val still = ruhig()
    val t = rememberInfiniteTransition(label = "Kreisel")
    val w by t.animateFloat(0f, 360f, infiniteRepeatable(tween(800, easing = LinearEasing)), label = "Kreisel")
    LogoBall(26.dp, modifier.rotate(if (still) 0f else w).semantics { contentDescription = "Wird aktualisiert" })
}

/**
 * Wie PullToRefreshBox, aber statt des Kreisels dreht sich oben ein
 * Tennisball (wie `tennisAktualisieren` in iOS). Beim Ziehen waechst er mit.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TennisAktualisieren(
    laeuft: Boolean,
    aktualisieren: () -> Unit,
    modifier: Modifier = Modifier,
    inhalt: @Composable BoxScope.() -> Unit,
) {
    val zustand = rememberPullToRefreshState()
    PullToRefreshBox(
        isRefreshing = laeuft,
        onRefresh = aktualisieren,
        modifier = modifier,
        state = zustand,
        indicator = {
            val anteil = if (laeuft) 1f else zustand.distanceFraction.coerceIn(0f, 1f)
            Box(
                Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 18.dp)
                    .graphicsLayer {
                        alpha = anteil
                        scaleX = 0.4f + 0.6f * anteil
                        scaleY = 0.4f + 0.6f * anteil
                        translationY = (zustand.distanceFraction.coerceAtMost(1f) - 1f) * 40f
                    },
            ) {
                if (laeuft) {
                    TennisballKreisel()
                } else if (anteil > 0f) {
                    LogoBall(26.dp, Modifier.rotate(anteil * 270f))
                }
            }
        },
        content = inhalt,
    )
}

/** Erscheint von unten und verschwindet wieder (Rueckgaengig-Leiste, Meldungen). */
@Composable
fun VonUnten(sichtbar: Boolean, modifier: Modifier = Modifier, inhalt: @Composable () -> Unit) {
    AnimatedVisibility(
        sichtbar,
        modifier = modifier,
        enter = slideInVertically { it } + fadeIn(),
        exit = slideOutVertically { it } + fadeOut(),
    ) { inhalt() }
}

