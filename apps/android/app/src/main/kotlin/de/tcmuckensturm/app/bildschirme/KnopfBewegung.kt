/*
 * Knoepfe in Bewegung (docs/design/bewegung.md, Abschnitt 2)
 *
 * Beim Druecken taucht der Knopf ein: 2 dp tiefer, insgesamt 4 dp schmaler,
 * Schatten nach innen. Beim Loslassen oder Wegziehen federt er zurueck. Bewegt
 * wird nur das Bild. Die Flaeche, die Tipps annimmt, liegt darum herum und
 * bleibt stehen - sonst ginge ein Tipp am Rand verloren.
 */

package de.tcmuckensturm.app.bildschirme

import android.content.Context
import android.provider.Settings
import android.view.ViewConfiguration
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.withContext

private const val EINTAUCHEN = 80
private const val BLENDEN = 120

private val AUSLAUFEND = CubicBezierEasing(0f, 0f, 0.58f, 1f)

/** Die Kurve "feder" aus bewegung.md: rund 9 % ueber das Ziel hinaus, nach 420 ms in Ruhe. */
private val FEDER = spring(dampingRatio = 0.61f, stiffness = 870f, visibilityThreshold = 0.00065f)

private val SCHMALER = 4.dp
private val TIEFER = 2.dp
private val TIEFER_KLEIN = 1.dp

/** Beim Druecken hinter der Schrift von Textknoepfen; Grau hebt sich auf hellem wie dunklem Grund ab. */
private val TOENUNG = Color.Gray.copy(alpha = 0.16f)

/** Weiter wackelt ein ruhender Finger nicht. */
private val WANDERT = 2.dp

/** Mit "Animationen entfernen" setzt Compose jede Dauer auf 0; erlaubt ist dort aber ein kurzes Ueberblenden. */
private val EIGENE_DAUER = object : MotionDurationScale {
    override val scaleFactor = 1f
}

/** Wie weit ein Knopf eingetaucht ist. Verbindet die Flaeche fuer Tipps ([druckbar]) mit dem Bild ([eintauchen]). */
@Stable
class Knopfdruck internal constructor() {
    internal val quelle = MutableInteractionSource()

    /** Fokus und Maus zeigt der Knopf wie gewohnt, aber keine Welle beim Druecken: Das macht [druckbild]. */
    internal val ohneDruck = object : InteractionSource {
        override val interactions = quelle.interactions.filter { it !is PressInteraction }
    }

    /** Der letzte Finger auf dem Knopf, auch wenn er schon wieder weg ist. */
    internal var finger: Finger? = null

    /** Der Druck, dessen Ende noch aussteht. */
    internal var gilt: PressInteraction.Press? = null

    /** 0 in Ruhe, 1 ganz unten; beim Zurueckfedern kurz unter 0. */
    internal val tiefe = Animatable(0f)

    /** Animationen aus: nur der Schatten blendet, die Form bleibt stehen. */
    internal var ohneBewegung by mutableStateOf(false)

    /** Gesperrt: Wer gerade drueckt, dessen Druck zaehlt nicht mehr, auch wenn Compose ihn erst noch meldet. */
    internal fun verwerfen() {
        gilt?.let { quelle.tryEmit(PressInteraction.Cancel(it)) }
        finger?.takeIf { it.liegt.isActive }?.verfallen = true
    }
}

/**
 * Ein Finger vom Aufsetzen bis zum Abheben, selbst gemerkt. Compose meldet das
 * Ende eines Drucks nicht immer: Wird der Knopf im Scrollbereich gesperrt, bevor
 * der Druck nach 100 ms ankommt, kommt er trotzdem noch, sein Ende aber nie.
 */
internal class Finger(private val ort: Offset, val seit: Long, vorher: Finger?) {
    /** Endet, sobald kein Finger mehr liegt. */
    val liegt = Job()

    /** Er hat sich seit dem Aufsetzen bewegt: Es kann noch ein Wischen werden. */
    var wandert = false

    /** Der Knopf wurde gesperrt, waehrend er lag. */
    var verfallen = false

    /** Der naechste Druck kann noch der des vorigen Fingers sein. */
    var nachzuegler = vorher != null && vorher.verfallen && seit - vorher.seit < 2 * ViewConfiguration.getTapTimeout()

    /** Gehoert dieser Druck zu diesem Finger, oder zu einer Taste oder einem frueheren? */
    fun gab(press: PressInteraction.Press) = press.pressPosition == ort
}

/**
 * `ruht`: gesperrt oder laedt. Der Knopf taucht nicht ein, auch wenn er
 * gesperrt noch Tipps annimmt. `haptik` nur fuer Haupt- und Zweitknoepfe, und
 * nicht, wo die Aktion selbst schon einen Impuls gibt.
 */
@Composable
fun rememberKnopfdruck(ruht: Boolean = false, haptik: Boolean = true): Knopfdruck {
    val druck = remember { Knopfdruck() }
    val still by rememberUpdatedState(ruht)
    val spuerbar by rememberUpdatedState(haptik)
    val impuls by rememberUpdatedState(LocalHapticFeedback.current)
    val context by rememberUpdatedState(LocalContext.current)
    SideEffect { if (ruht) druck.verwerfen() }
    LaunchedEffect(druck) {
        var begonnen = false
        fun beginnen() {
            begonnen = true
            // Frisch gelesen: ruhig() merkt sich die Einstellung, solange der Bildschirm steht.
            druck.ohneBewegung = animationenAus(context)
            if (spuerbar) impuls.performHapticFeedback(HapticFeedbackType.ContextClick)
        }
        // Was nichts bewegt, faellt vor collectLatest heraus. Sonst hielte es das Zurueckfedern auf halbem Weg an.
        druck.quelle.interactions.mapNotNull { i ->
            when (i) {
                is PressInteraction.Press -> {
                    val finger = druck.finger
                    if (still || finger?.run { verfallen && gab(i) } == true) return@mapNotNull null
                    druck.gilt = i
                    begonnen = false
                    // In Scrollbereichen meldet Compose den Druck erst nach 100 ms oder beim Loslassen. Unten bleibt der
                    // Knopf nur unter einem ruhenden Finger, sonst entscheidet das Loslassen, ob es ein Tipp war.
                    val ruhig = finger?.run { liegt.isActive && !wandert && !nachzuegler && gab(i) } == true
                    finger?.nachzuegler = false
                    i.takeIf { ruhig }
                }
                is PressInteraction.Release -> i.takeIf { it.press == druck.gilt }?.also { druck.gilt = null }
                is PressInteraction.Cancel -> i.takeIf { it.press == druck.gilt }?.also { druck.gilt = null }?.takeIf { begonnen }
                else -> null
            }
        }.collectLatest { i ->
            when (i) {
                is PressInteraction.Press -> {
                    beginnen()
                    druck.hinunter()
                    druck.finger?.liegt?.join()
                }
                // Ein sehr kurzer Tipp taucht trotzdem ganz ein; wer wegzieht, laesst sofort los.
                is PressInteraction.Release -> {
                    if (!begonnen) beginnen()
                    druck.hinunter()
                }
            }
            druck.hinauf()
        }
    }
    return druck
}

private suspend fun Knopfdruck.hinunter() {
    val rest = 1f - tiefe.value
    if (rest <= 0f) return
    if (ohneBewegung) withContext(EIGENE_DAUER) { tiefe.animateTo(1f, tween(BLENDEN)) }
    else tiefe.animateTo(1f, tween((EINTAUCHEN * rest).toInt(), easing = AUSLAUFEND))
}

private suspend fun Knopfdruck.hinauf() {
    if (ohneBewegung) withContext(EIGENE_DAUER) { tiefe.animateTo(0f, tween(BLENDEN)) }
    else tiefe.animateTo(0f, FEDER)
}

private fun animationenAus(context: Context): Boolean =
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

/** Nimmt die Tipps an. Steht vor [eintauchen] und bewegt sich nie mit. */
fun Modifier.druckbar(druck: Knopfdruck, gesperrt: Boolean = false, aktion: () -> Unit): Modifier =
    pointerInput(druck) { fingerMerken(druck) }
        .clickable(druck.quelle, indication = null, enabled = !gesperrt, role = Role.Button, onClick = aktion)

/** Liest nur mit und verbraucht nichts. Mit einem zweiten Finger ist ebenso offen, ob es ein Tipp wird. */
private suspend fun PointerInputScope.fingerMerken(druck: Knopfdruck) = awaitEachGesture {
    val start = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
    val finger = Finger(start.position, start.uptimeMillis, druck.finger)
    druck.finger = finger
    try {
        do {
            val alle = awaitPointerEvent(PointerEventPass.Initial).changes
            if (alle.any { it.id != start.id || (it.position - start.position).getDistance() > WANDERT.toPx() }) finger.wandert = true
        } while (alle.any { it.pressed })
    } finally {
        finger.liegt.complete()
    }
}

/** Alles danach taucht mit ein. Allein nur, wo etwas ueber die Form hinausragt (Glocke), sonst [eintauchen]. */
fun Modifier.mitbewegt(druck: Knopfdruck, klein: Boolean = false): Modifier = graphicsLayer { tauche(druck, klein) }

private fun GraphicsLayerScope.tauche(druck: Knopfdruck, klein: Boolean) {
    val weg = if (druck.ohneBewegung) 0f else druck.tiefe.value
    // Feste Punkte statt Prozent, sonst schrumpfen breite Knoepfe zu stark.
    val mass = if (size.width > 0f) 1f - SCHMALER.toPx() * weg / size.width else 1f
    scaleX = mass
    scaleY = mass
    translationY = (if (klein) TIEFER_KLEIN else TIEFER).toPx() * weg
}

/**
 * Das Bild des Knopfs, statt clip und background: Form und Grund, beim Druecken
 * eingetaucht mit Schatten nach innen. Ohne Grund (Textknopf) toent sich
 * stattdessen die Flaeche. `schwebt` ist die Hoehe ueber der Seite, mit Schatten
 * in der Farbe des Grunds.
 */
@Composable
fun Modifier.eintauchen(druck: Knopfdruck, form: Shape, grund: Color, klein: Boolean = false, schwebt: Dp = 0.dp): Modifier =
    this
        .graphicsLayer {
            tauche(druck, klein)
            shape = form
            clip = true
            if (schwebt > 0.dp) {
                shadowElevation = schwebt.toPx()
                ambientShadowColor = grund.copy(alpha = 0.3f)
                spotShadowColor = grund.copy(alpha = 0.3f)
            }
        }
        .background(grund)
        .druckbild(druck, form, grund)

/**
 * Schatten nach innen auf der Form, bei Textknoepfen eine Toenung. Eine Welle
 * dazu naehme der Schrift im Dunklen den Kontrast (4,2 statt 4,5 : 1).
 */
@Composable
internal fun Modifier.druckbild(druck: Knopfdruck, form: Shape, grund: Color): Modifier {
    val hell = grund.compositeOver(TcmTheme.farben.surf).luminance() > 0.5f
    return this
        .drawWithCache {
            // Der Schatten selbst bleibt immer gleich, nur seine Deckkraft folgt dem Druck. Modifier.innerShadow mit
            // bewegtem Wert wuerde ihn in jedem Bild neu weichzeichnen. 4 dp entsprechen hier 5 px Unschaerfe in CSS.
            val schatten = Shadow(4.dp, Color.Black, offset = DpOffset(0.dp, 2.dp), alpha = if (hell) 0.16f else 0.28f)
            val innen = obtainShadowContext().createInnerShadowPainter(form, schatten)
            onDrawBehind {
                val sichtbar = druck.tiefe.value.coerceIn(0f, 1f)
                when {
                    sichtbar == 0f -> Unit
                    grund == Color.Transparent -> drawRect(TOENUNG, alpha = sichtbar)
                    else -> with(innen) { draw(size, sichtbar) }
                }
            }
        }
        .indication(druck.ohneDruck, LocalIndication.current)
}

/** Der Normalfall fuer einen Knopf ohne eigenen Baustein: ersetzt clip, background und clickable. */
@Composable
fun Modifier.knopf(
    form: Shape,
    grund: Color,
    klein: Boolean = false,
    gesperrt: Boolean = false,
    haptik: Boolean = true,
    aktion: () -> Unit,
): Modifier {
    val druck = rememberKnopfdruck(gesperrt, haptik)
    return druckbar(druck, gesperrt, aktion).eintauchen(druck, form, grund, klein)
}
