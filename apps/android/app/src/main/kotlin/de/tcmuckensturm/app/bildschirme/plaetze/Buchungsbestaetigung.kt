package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.R
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.theme.TcmTheme

/** Bleibt als Snackbar am Plan, damit der gebuchte Block sichtbar bleibt. */
@Composable
fun Buchungsbestaetigung(info: Buchungsinfo, schliessen: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(24.dp)
    Row(
        Modifier
            .shadow(8.dp, form)
            .background(f.surf, form)
            .clip(form)
            .clickable(onClickLabel = "Meldung schließen", onClick = schliessen)
            .padding(start = 10.dp, end = 16.dp, top = 8.dp, bottom = 8.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Platzbild()
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(info.titel, style = Entwurf.schrift(16.sp, FontWeight.Bold), color = f.greenInk)
            Text(info.zeile, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
    }
}

/** Zwei Wurfparabeln im Raster von tcm_platz.svg. Nur der Ball zeichnet sich pro Bild neu. */
@Composable
private fun Platzbild() {
    val still = ruhig()
    val zeit = remember { Animatable(0f) }
    val ball = painterResource(R.drawable.tcm_ball)
    LaunchedEffect(still) {
        if (!still) zeit.animateTo(620f, tween(620, easing = LinearEasing))
    }
    Box(Modifier.size(96.dp, 64.2.dp)) {
        Image(painterResource(R.drawable.tcm_platz), contentDescription = null, modifier = Modifier.matchParentSize())
        Canvas(Modifier.matchParentSize()) {
            val t = if (still) 620f else zeit.value
            val u = (t / 350f).coerceAtMost(1f)
            val v = ((t - 350f) / 270f).coerceAtLeast(0f)
            val x = 42 + 156 * u + 13 * v * (2 - v)
            val y = 138 - 20 * u - 4 * v
            val hoehe = (67 + 124 * u) * (1 - u) + 48 * v * (1 - v)
            val k = size.width / 320
            val r = (8 + 2.6f * u) * k
            drawOval(
                Color.Black.copy(alpha = .44f - hoehe / 215),
                Offset((x + .12f * hoehe - 11) * k, (y - 3.8f) * k),
                Size(22 * k, 7.6f * k),
            )
            translate(x * k - r, (y - hoehe) * k - 2 * r) {
                rotate(-256 + 187 * u + 69 * v, pivot = Offset(r, r)) {
                    with(ball) { draw(Size(2 * r, 2 * r), alpha = (t / 58).coerceAtMost(1f)) }
                }
            }
        }
    }
}
