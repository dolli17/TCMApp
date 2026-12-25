/*
 * Eingabefelder in Bewegung (docs/design/bewegung.md, Abschnitt 1)
 *
 * Im leeren Feld steht der Feldname gross; beim Antippen gleitet er klein nach
 * oben, und der Kasten bekommt den blauen Rand mit Ring. Bewegt wird nur die
 * Darstellung: Das Textfeld ist das von Compose und sofort beschreibbar, die
 * Hoehe des Kastens ist in jedem Zustand dieselbe.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorProducer
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Kennung des gezeichneten Feldnamens fuer die Tests; TalkBack hoert den Namen nur am Textfeld. */
internal const val FELDNAME = "feldname"

private const val GLEITEN = 200
private const val FAERBEN = 160
private const val BLENDEN = 120

/** Die Kurve "weich" aus bewegung.md. */
private val Weich = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)

private object VolleDauer : MotionDurationScale {
    override val scaleFactor = 1f
}

/**
 * Laeuft nach 1, solange `an` gilt, sonst nach 0. Beginnt am Ziel: Beim Laden
 * bewegt sich nichts. Mit "Animationen entfernen" setzt Compose jede Dauer auf
 * 0; das kurze Ueberblenden, das dort erlaubt ist, laeuft deshalb mit eigener.
 */
@Composable
private fun anteil(an: Boolean, dauer: Int, kurve: Easing, sofort: Boolean = false): State<Float> {
    val still = ruhig()
    val wert = remember { Animatable(if (an) 1f else 0f) }
    LaunchedEffect(an) {
        val ziel = if (an) 1f else 0f
        if (sofort) {
            wert.snapTo(ziel)
        } else if (still) {
            withContext(VolleDauer) { wert.animateTo(ziel, tween(BLENDEN, easing = LinearEasing)) }
        } else {
            wert.animateTo(ziel, tween(dauer, easing = kurve))
        }
    }
    return wert.asState()
}

/**
 * Flaeche und Rand eines Felds; aktiv mit blauem Rand und einem Ring aussen
 * herum. `ruhe` ist der Rand ohne Fokus (grau hinterlegte Felder haben keinen).
 */
@Composable
internal fun Modifier.feldRand(fokus: Boolean, flaeche: Color, radius: Dp, ruhe: Color? = null, fehler: Boolean = false): Modifier {
    val f = TcmTheme.farben
    val rand = anteil(fokus, FAERBEN, Weich)
    val ring = anteil(fokus, GLEITEN, Weich)
    return drawWithContent {
        // Ein Strich der Breite `b`, `aussen` neben der Kante (negativ: innen).
        fun strich(farbe: Color, b: Float, aussen: Float, deckung: Float = 1f) = drawRoundRect(
            farbe,
            topLeft = Offset(-aussen, -aussen),
            size = Size(size.width + 2 * aussen, size.height + 2 * aussen),
            cornerRadius = CornerRadius(radius.toPx() + aussen),
            style = Stroke(b),
            alpha = deckung,
        )
        val duenn = ceil(1.dp.toPx())
        val breit = 3.dp.toPx()
        strich(f.blueSoft, breit, breit / 2, ring.value)
        drawRoundRect(flaeche, cornerRadius = CornerRadius(radius.toPx()))
        drawContent()
        strich(if (fehler) f.red else lerp(ruhe ?: f.blue.copy(alpha = 0f), f.blue, rand.value), duenn, -duenn / 2)
    }
}

/**
 * Platzhalter eines Such- oder Zeilenfelds: blendet beim Antippen aus und kommt
 * zurueck, wenn es leer verlassen wird. `stumm`, wenn das Feld selbst schon so heisst.
 */
@Composable
internal fun Platzhalter(text: String, leer: Boolean, fokus: Boolean, stil: TextStyle, zeilen: Int = 1, stumm: Boolean = false) {
    val deckung = anteil(leer && !fokus, BLENDEN, LinearEasing)
    if (!leer) return
    Text(
        text,
        style = stil,
        color = TcmTheme.farben.muted,
        maxLines = zeilen,
        modifier = Modifier
            .graphicsLayer { alpha = deckung.value }
            .then(if (stumm) Modifier.clearAndSetSemantics {} else Modifier),
    )
}

/**
 * Der Kasten eines Eingabefelds mit Namen, Rand, Hinweis und Fehler. Das
 * Textfeld selbst baut `feld` mit dem Modifier und der Dekoration von hier;
 * so teilen sich beide Arten von Compose (Text und TextFieldState) alles
 * andere. `hinweis` steht dauerhaft unter dem Feld.
 */
@Composable
internal fun FeldKasten(
    name: String,
    leer: Boolean,
    modifier: Modifier = Modifier,
    bedienName: String = name,
    inhaltsTyp: ContentType? = null,
    flaeche: Color = TcmTheme.farben.chip,
    rand: Color? = null,
    hoehe: Dp = 56.dp,
    einzug: Dp = 16.dp,
    gesperrt: Boolean = false,
    hinweis: String? = null,
    fehler: String? = null,
    rechts: (@Composable () -> Unit)? = null,
    feld: @Composable (modifier: Modifier, dekoration: @Composable (@Composable () -> Unit) -> Unit) -> Unit,
) {
    val f = TcmTheme.farben
    var fokus by remember { mutableStateOf(false) }
    val radius = 14.dp
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .feldRand(fokus, flaeche, radius, rand, fehler != null)
                // Compose hinterlegt ausgefuellte Felder (Autofill) als Rechteck.
                .clip(RoundedCornerShape(radius)),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            feld(
                Modifier
                    .weight(1f)
                    .onFocusChanged { fokus = it.isFocused }
                    .semantics {
                        contentDescription = bedienName
                        if (inhaltsTyp != null) contentType = inhaltsTyp
                        if (fehler != null) error(fehler)
                    },
            ) { inneres ->
                val blau = anteil(fokus, FAERBEN, Weich)
                val ruhe = if (fehler != null) f.redInk else if (leer && !gesperrt) f.muted else f.ink2
                GleitenderName(
                    name,
                    farbe = { lerp(ruhe, f.blueInk, blau.value) },
                    oben = fokus || !leer || gesperrt,
                    // Vorbelegt, Autofill, Passwortmanager: ohne Bewegung.
                    sofort = !fokus && (!leer || gesperrt),
                    hoehe = hoehe,
                    einzug = einzug,
                    ende = if (rechts == null) 8.dp else 0.dp,
                    inneres = inneres,
                )
            }
            rechts?.invoke()
        }
        if (hinweis != null) Text(hinweis, style = Entwurf.footnote, color = f.ink2, modifier = Modifier.padding(horizontal = 4.dp))
        if (fehler != null) Text(fehler, style = Entwurf.footnote, color = f.redInk, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

/**
 * Der Name und darunter die Eingabe. Der Platz fuer den kleinen Namen ist immer
 * reserviert, bewegt wird er nur gezeichnet. Bei grosser Schrift steht ein
 * langer Name im leeren Feld so gross, wie die Zeile es zulaesst; passt er
 * auch klein nicht hinein, bricht er um.
 */
@Composable
private fun GleitenderName(
    name: String,
    farbe: ColorProducer,
    oben: Boolean,
    sofort: Boolean,
    hoehe: Dp,
    einzug: Dp,
    ende: Dp,
    inneres: @Composable () -> Unit,
) {
    val still = ruhig()
    val lage = anteil(oben, GLEITEN, Weich, sofort)
    val eingabe = Entwurf.body
    val etikett = Entwurf.caption
    Layout(
        content = {
            BasicText(name, Modifier.clearAndSetSemantics { testTag = FELDNAME }, style = eingabe, color = farbe)
            Box(propagateMinConstraints = true) { inneres() }
        },
    ) { (namensteil, feldteil), grenzen ->
        val klein = etikett.fontSize.toPx() / eingabe.fontSize.toPx()
        val breite = max(0, grenzen.maxWidth - (einzug + ende).roundToPx())
        val n = namensteil.measure(Constraints(maxWidth = (breite / klein).toInt()))
        val e = feldteil.measure(Constraints(minWidth = breite, maxWidth = breite))
        val gross = if (n.width > breite) max(klein, breite / n.width.toFloat()) else 1f

        // Ein mehrzeiliges Feld beginnt oben auf derselben Hoehe wie ein einzeiliges.
        val abstand = (n.height * klein).roundToInt() + 2.dp.roundToPx()
        val kopf = abstand + min(n.height, e.height)
        val luft = max(8.dp.roundToPx(), (hoehe.roundToPx() - kopf) / 2)
        val kasten = max(hoehe.roundToPx(), luft + abstand + e.height + luft)
        layout(grenzen.maxWidth, kasten) {
            e.place(einzug.roundToPx(), luft + abstand)
            n.placeWithLayer(einzug.roundToPx(), luft) {
                val anteil = if (sofort) 1f else lage.value
                // Ohne Animationen: am alten Ort aus-, am neuen einblenden.
                val ort = if (!still) anteil else if (anteil < 0.5f) 0f else 1f
                val mass = lerp(gross, klein, ort)
                transformOrigin = TransformOrigin(0f, 0f)
                scaleX = mass
                scaleY = mass
                translationY = lerp((kasten - n.height * gross) / 2 - luft, 0f, ort)
                alpha = if (still) abs(2 * anteil - 1) else 1f
            }
        }
    }
}
