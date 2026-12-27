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
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val EINTAUCHEN = 80
private const val BLENDEN = 120

private val AUSLAUFEND = CubicBezierEasing(0f, 0f, 0.58f, 1f)

/** Die Kurve "feder" aus bewegung.md: rund 9 % ueber das Ziel hinaus, nach 420 ms in Ruhe. */
private val FEDER = spring(dampingRatio = 0.61f, stiffness = 870f, visibilityThreshold = 0.00065f)

private val SCHMALER = 4.dp
private val TIEFER = 2.dp
private val TIEFER_KLEIN = 1.dp

/** Solange der eigene Vorgang laeuft: 1,5 von 2 dp. */
private const val TIEFE_LADEN = 0.75f

/** Beim Druecken hinter der Schrift von Textknoepfen; Grau hebt sich auf hellem wie dunklem Grund ab. */
private val TOENUNG = Color.Gray.copy(alpha = 0.16f)

/** Weiter wackelt ein ruhender Finger nicht. */
private val WANDERT = 2.dp

/** Mit "Animationen entfernen" setzt Compose jede Dauer auf 0; erlaubt ist dort aber ein kurzes Ueberblenden. */
internal val EIGENE_DAUER = object : MotionDurationScale {
    override val scaleFactor = 1f
}

/** Wie weit ein Knopf eingetaucht ist. Verbindet die Flaeche fuer Tipps ([druckbar]) mit dem Bild ([eintauchen]). */
@Stable
class Knopfdruck internal constructor(private val vorgang: Knopfvorgang?, ohneBewegung: Boolean) {
    /** Die Seite sperrt den Knopf. */
    internal var zu by mutableStateOf(false)

    /**
     * Der Knopf ist grau: Ein Tipp gilt hoechstens dem Hinweis. Ein einfaches var genuegt: Niemand zeichnet danach, und
     * was ein Tipp ausloest, wechselt mit demselben Bild ([rememberKnopfdruck] setzt es, wo auch die Aktion neu ankommt).
     */
    internal var ruht = false

    /** Gesperrt durch den eigenen Vorgang, etwa solange er laeuft: Dabei behaelt er den Fokus der Tastatur. */
    internal val haelt: Boolean get() = vorgang?.knopfZu == true

    /** Nimmt keine Tipps an. Der eigene Vorgang sperrt sofort, nicht erst mit dem naechsten Bild. */
    internal val gesperrt: Boolean get() = zu || haelt

    /** Ein Druck gilt nur fuer den Versuch, in dem er begann. */
    internal val versuch: Int get() = vorgang?.nummer ?: 0
    internal val tastenSeit = mutableMapOf<Key, Int>()

    /** Meldet, was Finger und Tasten auf dem Knopf tun. Bei jedem Sperren und Freigeben eine neue. */
    internal var quelle by mutableStateOf(MutableInteractionSource())

    /** Der Finger hat sich seit dem Aufsetzen bewegt, oder ein zweiter liegt daneben: Es kann noch ein Wischen werden. */
    internal var wandert = false

    /** So tief steht der Knopf, wenn ihn niemand drueckt. */
    internal val ruhe: Float get() = if (vorgang?.laeuft == true) TIEFE_LADEN else 0f

    /** 0 in Ruhe, 1 ganz unten; beim Zurueckfedern kurz unter 0. */
    internal val tiefe = Animatable(ruhe)

    /** Animationen aus: nur der Schatten blendet, die Form bleibt stehen. */
    internal var ohneBewegung by mutableStateOf(ohneBewegung)
}

/**
 * `gesperrt`: nimmt keine Tipps an. `ruht`: taucht nicht ein, auch wenn er fuer
 * einen Hinweis noch Tipps annimmt. `haptik` nur fuer Haupt- und Zweitknoepfe,
 * und nicht, wo die Aktion selbst schon einen Impuls gibt. `vorgang`: Solange er
 * laeuft, bleibt der Knopf unten und gesperrt, auch wenn ihn die Tastatur ausgeloest hat.
 */
@Composable
fun rememberKnopfdruck(gesperrt: Boolean = false, ruht: Boolean = gesperrt, haptik: Boolean = true, vorgang: Knopfvorgang? = null): Knopfdruck {
    val context = LocalContext.current
    val druck = remember(vorgang) { Knopfdruck(vorgang, animationenAus(context)) }
    druck.zu = gesperrt
    druck.ruht = ruht
    // Im Scrollbereich meldet Compose einen Druck erst nach 100 ms, auch wenn der Knopf inzwischen gesperrt wurde, und
    // sein Ende dann nie. Er landet in der alten Quelle, der niemand mehr zuhoert. Wo der Knopf gesperrt noch Tipps
    // annimmt oder nur der eigene Vorgang laeuft, passen Druck und Ende zusammen; dort kostete eine neue Quelle nur
    // Fokusanzeige und gehaltene Tasten.
    druck.quelle = remember(druck, gesperrt) { MutableInteractionSource() }

    val impulse = LocalHapticFeedback.current
    val stehtStill = ruht || druck.haelt
    val still by rememberUpdatedState(stehtStill)
    val beginnen by rememberUpdatedState {
        // Frisch gelesen: ruhig() merkt sich die Einstellung, solange der Bildschirm steht.
        druck.ohneBewegung = animationenAus(context)
        if (haptik) impulse.performHapticFeedback(HapticFeedbackType.ContextClick)
    }
    // Laeuft weiter, wenn die Aktion den Knopf sperrt. Jede neue Bewegung loest die vorige ab.
    val bewegung = rememberCoroutineScope()
    // Finger und Tasten, unter denen der Knopf eingetaucht ist. Er bleibt unten, solange einer davon drueckt.
    val offen = remember { mutableSetOf<PressInteraction.Press>() }
    LaunchedEffect(druck.quelle) {
        if (offen.isNotEmpty()) bewegung.launch { druck.hinauf() }
        offen.clear()
        druck.quelle.interactions.collect { i ->
            when (i) {
                // Ist der Finger schon unterwegs, entscheidet erst das Loslassen, ob es ein Tipp war.
                is PressInteraction.Press -> if (!still && !druck.wandert) {
                    offen += i
                    beginnen()
                    bewegung.launch { druck.hinunter() }
                }
                // Jedes Loslassen ist ein Tipp. Taucht der Knopf dafuer noch nicht ein, holt er es ganz nach.
                is PressInteraction.Release -> {
                    val neu = !offen.remove(i.press)
                    if (neu && !still) beginnen()
                    if (offen.isEmpty() && !still) bewegung.launch { druck.hinunter(); druck.hinauf() }
                }
                is PressInteraction.Cancel -> if (offen.remove(i.press) && offen.isEmpty()) bewegung.launch { druck.hinauf() }
            }
        }
    }
    // Was vor einem Versuch drueckte, zaehlt danach nicht mehr und haelt den Knopf auch nicht unten.
    LaunchedEffect(druck.versuch) {
        if (offen.isNotEmpty()) bewegung.launch { druck.hinauf() }
        offen.clear()
    }
    LaunchedEffect(druck.ruhe) {
        if (druck.tiefe.targetValue == druck.ruhe) return@LaunchedEffect
        druck.ohneBewegung = animationenAus(context)
        bewegung.launch { druck.hinauf() }
    }
    LaunchedEffect(stehtStill) {
        if (offen.isNotEmpty()) bewegung.launch { if (stehtStill) druck.hinauf() else druck.hinunter() }
    }
    return druck
}

private suspend fun Knopfdruck.hinunter() {
    val rest = 1f - tiefe.value
    // Auch ganz unten: Das Zurueckfedern kann schon begonnen haben und muss dann enden.
    if (rest <= 0f) return tiefe.snapTo(1f)
    if (ohneBewegung) withContext(EIGENE_DAUER) { tiefe.animateTo(1f, tween(BLENDEN)) }
    else tiefe.animateTo(1f, tween((EINTAUCHEN * rest).toInt(), easing = AUSLAUFEND))
}

private suspend fun Knopfdruck.hinauf() {
    if (ohneBewegung) withContext(EIGENE_DAUER) { tiefe.animateTo(ruhe, tween(BLENDEN)) }
    else tiefe.animateTo(ruhe, FEDER)
}

internal fun animationenAus(context: Context): Boolean =
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

/**
 * Nimmt die Tipps an. Steht vor [eintauchen] und bewegt sich nie mit. Was
 * aufsetzt, solange der Knopf gesperrt ist, zaehlt auch beim Loslassen nicht,
 * und was vor einem Versuch aufsetzt, danach nicht mehr. Wird ein grauer Knopf
 * unter dem Finger frei, entfaellt der Tipp ganz: Der Hinweis gilt nicht mehr,
 * und die Aktion hat niemand gemeint.
 */
fun Modifier.druckbar(druck: Knopfdruck, aktion: () -> Unit): Modifier =
    pointerInput(druck) { fingerLesen(druck) }
        .onPreviewKeyEvent { it.key in AUSLOESER && druck.schluckt(it) }
        .semantics { if (druck.gesperrt) disabled() }
        // Ganz abgeschaltet gaebe clickable den Fokus ab.
        .clickable(druck.quelle, indication = null, enabled = !druck.gesperrt || druck.haelt, role = Role.Button) {
            if (!druck.gesperrt) aktion()
        }

/** Die Tasten, die clickable als Tipp nimmt. */
private val AUSLOESER = setOf(Key.Enter, Key.NumPadEnter, Key.DirectionCenter, Key.Spacebar)

/** Die Wiederholung einer gehaltenen Taste. Fuer clickable und Textfelder ist sie sonst ein neuer Druck. */
internal val KeyEvent.wiederholt: Boolean get() = type == KeyEventType.KeyDown && nativeKeyEvent.repeatCount > 0

private fun Knopfdruck.schluckt(taste: KeyEvent): Boolean = when (taste.type) {
    KeyEventType.KeyDown -> (gesperrt || taste.wiederholt).also { if (!it) tastenSeit[taste.key] = versuch }
    KeyEventType.KeyUp -> (tastenSeit[taste.key] ?: 0) != versuch
    else -> false
}

private suspend fun PointerInputScope.fingerLesen(druck: Knopfdruck) = awaitEachGesture {
    val start = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
    val versuch = druck.versuch
    val ruhte = druck.ruht
    // clickable merkt sich den Finger sonst auch abgeschaltet. Scrollen geht trotzdem.
    if (druck.gesperrt) start.consume()
    try {
        do {
            val alle = awaitPointerEvent(PointerEventPass.Initial).changes
            if (druck.versuch != versuch || ruhte && !druck.ruht) alle.forEach { if (it.changedToUp()) it.consume() }
            if (alle.any { it.id != start.id || (it.position - start.position).getDistance() > WANDERT.toPx() }) druck.wandert = true
        } while (alle.any { it.pressed })
    } finally {
        druck.wandert = false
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
 * in der Farbe des Grunds. `bild` zeigt Laden und Ergebnis auf dem Grund und
 * zieht die Form zum Kreis zusammen; `getoent` wie in [ladebild].
 */
@Composable
fun Modifier.eintauchen(
    druck: Knopfdruck,
    form: Shape,
    grund: Color,
    klein: Boolean = false,
    schwebt: Dp = 0.dp,
    bild: Knopfbild? = null,
    getoent: Color? = null,
): Modifier =
    this
        .then(if (bild != null) Modifier.fertigbild(bild, TcmTheme.farben.greenSatt, TcmTheme.farben.onBrand) else Modifier)
        .graphicsLayer {
            tauche(druck, klein)
            if (bild != null) {
                scaleX *= bild.mass.value
                scaleY *= bild.mass.value
            }
            shape = bild?.umriss(form) ?: form
            clip = true
            if (schwebt > 0.dp) {
                shadowElevation = schwebt.toPx()
                ambientShadowColor = grund.copy(alpha = 0.3f)
                spotShadowColor = grund.copy(alpha = 0.3f)
            }
        }
        .background(grund)
        .then(if (bild != null) Modifier.ladebild(bild, grund, TcmTheme.farben.red, TcmTheme.farben.greenSatt, TcmTheme.farben.onBrand, getoent) else Modifier)
        .druckbild(druck, form, grund)

/**
 * Schatten nach innen auf der Form, bei Textknoepfen eine Toenung. Eine Welle
 * dazu naehme der Schrift im Dunklen den Kontrast (4,2 statt 4,5 : 1).
 */
@Composable
internal fun Modifier.druckbild(druck: Knopfdruck, form: Shape, grund: Color): Modifier {
    val hell = grund.compositeOver(TcmTheme.farben.surf).luminance() > 0.5f
    val quelle = druck.quelle
    // Fokus und Maus zeigt der Knopf wie gewohnt.
    val ohneDruck = remember(quelle) {
        object : InteractionSource { override val interactions = quelle.interactions.filter { it !is PressInteraction } }
    }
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
        .indication(ohneDruck, LocalIndication.current)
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
    val druck = rememberKnopfdruck(gesperrt, haptik = haptik)
    return druckbar(druck, aktion).eintauchen(druck, form, grund, klein)
}
