package de.tcmuckensturm.app.bildschirme

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import de.tcmuckensturm.app.R
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Zeit
import java.time.Instant

/** Dieselben Panoramen wie im Web und in iOS. */
@DrawableRes
fun tagesmotiv(jetzt: Instant): Int = when {
    Zeit.localMinutes(jetzt) >= 17 * 60 -> R.drawable.tcm_abend
    else -> when (Zeit.berlinDay(jetzt).substring(5, 7).toInt()) {
        in 3..5 -> R.drawable.tcm_fruehling
        in 6..8 -> R.drawable.tcm_sommer
        in 9..11 -> R.drawable.tcm_herbst
        else -> R.drawable.tcm_winter
    }
}

@DrawableRes
fun veranstaltungsbild(e: MitgliedEvent): Int {
    val titel = e.titel.orEmpty().lowercase()
    return when {
        e.art == "arbeitseinsatz" -> R.drawable.tcm_arbeit
        "turnier" in titel || "meisterschaft" in titel || "medenspiel" in titel || titel.endsWith("cup") -> R.drawable.tcm_turnier
        "saisoneröffnung" in titel || "saisonstart" in titel || "anspielen" in titel -> R.drawable.tcm_fruehling
        "saisonabschluss" in titel || "saisonende" in titel || "abspielen" in titel -> R.drawable.tcm_herbst
        "versammlung" in titel || "sitzung" in titel -> R.drawable.tcm_clubhaus
        e.art == "fest" -> R.drawable.tcm_fest
        else -> R.drawable.tcm_sommer
    }
}

@Composable
fun Vereinsbild(@DrawableRes motiv: Int, modifier: Modifier = Modifier, format: Float = 25f / 9, licht: Boolean = false) {
    val beleuchtung = if (licht && !ruhig()) {
        val deckkraft = remember(motiv) { Animatable(0f) }
        val verlauf = remember { Brush.linearGradient(listOf(Color.White.copy(alpha = .18f), Color.Transparent)) }
        LaunchedEffect(motiv) {
            deckkraft.animateTo(1f, tween(1600))
            deckkraft.animateTo(0f, tween(2200))
        }
        Modifier.drawWithContent { drawContent(); drawRect(verlauf, alpha = deckkraft.value) }
    } else Modifier
    Image(
        painterResource(motiv),
        contentDescription = null,
        modifier = modifier.fillMaxWidth().aspectRatio(format).then(beleuchtung),
        contentScale = ContentScale.Crop,
    )
}
