/*
 * Was ein Knopf beim Laden zeigt und wie er einen Fehler meldet
 * (docs/design/bewegung.md, Abschnitte 3 bis 5)
 *
 * [Knopfvorgang] weiss, was gerade geschieht: ein Zustand je Versuch, vom
 * Tipp bis zum Ergebnis. Er ueberlebt Drehen und Schriftwechsel und endet mit
 * der Seite. [Knopfbild] macht daraus die Bewegung, [KnopfGruppe] setzt den
 * Grund des Fehlers an den Knopf. Was nach dem gruenen Haken kommt, steht in
 * [Blatt].
 *
 * Der Knopf haelt nichts auf: Gesperrt ist er, solange der Vorgang laeuft, nicht
 * solange sich etwas bewegt. Nur wenn der naechste Tipp etwas anderes bedeutet,
 * wartet er, bis man das lesen konnte ([Knopfvorgang.ungelesen]).
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.retain.RetainObserver
import androidx.compose.runtime.retain.retain
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.lerp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Auf dem Knopf, wo Wiederholen sicher ist; auf schmalen Knoepfen der kuerzere Satz. */
const val ERNEUT_VERSUCHEN = "Erneut versuchen"
const val NOCH_EINMAL = "Noch einmal"

/** Die Kurve "schwung" aus bewegung.md. */
private val SCHWUNG = CubicBezierEasing(0.65f, 0f, 0.25f, 1f)

private const val ZUSAMMEN = 220
private const val ZURUECK = 320
private const val ZUM_HAKEN = 340
private const val HAKEN = 240
private const val AUF = 320
private const val ZU = 200
private const val SCHRIFT_AUS = 80
private const val UEBERBLENDEN = 120

/** So lange steht etwas Neues am Knopf, bevor er wieder etwas annimmt ([Knopfvorgang.ungelesen]). */
private const val LESEZEIT = 400L

/** So lange bleibt der Knopf nach dem bestaetigten Erfolg stehen: Kreis und Haken. In Millisekunden. */
internal const val HAKEN_STEHT = (ZUM_HAKEN + HAKEN).toLong()

/** Zeilenhoehe des Grunds. */
private val ZEILE = 20.sp

/** So weit ragt die Karte ueber die Knopfgruppe hinaus. */
private val UEBERSTAND = 8.dp

// ---- Vorgang ---------------------------------------------------------------------

/**
 * Warum ein Versuch gescheitert ist. `erneut`: Der Knopf darf zum Wiederholen
 * einladen, weil es nichts doppelt tut. `feld`: Der Grund steht an diesem Feld
 * ([Knopfvorgang.feldfehler]) statt am Knopf. `ohneAntwort`: Vielleicht hat es
 * trotzdem geklappt. `sofort`: Ein Teil hat geklappt; der Grund kommt ohne roten
 * Kreis. `erstLesen`: Der naechste Tipp bedeutet etwas anderes, etwa einen neuen
 * Betrag ([Knopfvorgang.ungelesen]). Keine data class: Derselbe Text beim
 * naechsten Versuch ist ein neuer Fehler.
 */
@Stable
class Knopffehler(
    text: String,
    val erneut: Boolean = false,
    val feld: String? = null,
    ohneAntwort: Boolean = false,
    val sofort: Boolean = false,
    val erstLesen: Boolean = false,
) {
    // Beides kann sich aendern, solange der Grund dasteht: Der Bericht von "Rückgängig" folgt dem, was danach geschieht.
    // Es bleibt derselbe Fehler, man spuert ihn also nicht noch einmal.
    var text by mutableStateOf(text)
    var ohneAntwort by mutableStateOf(ohneAntwort)
}

/** Ohne Antwort, und ein zweiter Versuch koennte doppelt wirken: erst nachsehen. */
fun zuerstNachsehen(vielleicht: String) =
    Knopffehler("Keine Antwort erhalten. $vielleicht Schließe das Blatt, lade neu und sieh zuerst nach.", ohneAntwort = true)

@Immutable
sealed interface Knopfstand {
    data object Ruhe : Knopfstand

    /** Nur als Ergebnis: danach [Ruhe], aber der Knopf heisst anders und tut etwas anderes. */
    data object Umbenannt : Knopfstand

    data object Laedt : Knopfstand

    /** Ohne Haken. Bleibt gesperrt, bis die Seite wechselt oder [Knopfvorgang.freigeben] kommt. */
    data object Erfolg : Knopfstand

    /**
     * Bestaetigt: Der Knopf zeigt Kreis und Haken, dann geht es weiter ([Blatt]). `text` ist die Meldung dazu.
     * `bleibt`: Das Blatt schliesst nicht, es zeigt den Text danach selbst. `danach` laeuft einmal mit dem Wechsel,
     * auch wenn jemand vorher geht.
     */
    class Geschafft(val text: String, val bleibt: Boolean = false, val danach: () -> Unit = {}) : Knopfstand

    data class Gescheitert(val fehler: Knopffehler) : Knopfstand
}

/** Wie der Wechsel nach dem Haken zustande kam. */
internal enum class Abschluss {
    /** Der Haken stand bis zum Schluss da. */
    GESEHEN,

    /** Die Seite war gerade nicht zu sehen, oder der Knopf nicht. */
    VERPASST,

    /** Jemand ist vorher gegangen. */
    VERLASSEN,
}

/** Der Vorgang hinter einem Knopf. Auf Seiten ueber [rememberKnopfvorgang]; `anfang` nur fuer Vorschau und Tests. */
@Stable
class Knopfvorgang(anfang: Knopfstand = Knopfstand.Ruhe) : RetainObserver {
    private val arbeitet = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    var stand: Knopfstand by mutableStateOf(anfang)
        private set

    /** Unterwegs, oder am Ziel, ohne dass der Knopf es zeigt. */
    val laeuft: Boolean get() = stand == Knopfstand.Laedt || stand == Knopfstand.Erfolg

    /** Der Haken steht am Knopf, der Wechsel folgt. */
    val bestaetigt: Boolean get() = stand is Knopfstand.Geschafft
    val gesperrt: Boolean get() = laeuft || bestaetigt

    /**
     * Der naechste Tipp bedeutet etwas anderes als der letzte: Der Knopf heisst anders, oder ohne Antwort taete ein
     * zweiter Versuch vielleicht etwas doppelt. Bis man das lesen konnte, gilt ein Tipp noch dem Stand davor und zaehlt
     * nicht. [KnopfGruppe] nimmt es zurueck.
     */
    internal var ungelesen by mutableStateOf(false)

    /** Der Knopf nimmt nichts an, Eingaben vielleicht schon wieder. */
    internal val knopfZu: Boolean get() = gesperrt || ungelesen

    /** Jeder Versuch zaehlt fuer sich, auch wenn er genauso endet wie der vorige. */
    internal var nummer by mutableIntStateOf(0)
        private set

    /** Der Fehler, dem der Platz am Knopf gehoert. Beim naechsten Versuch bleibt er, bis das Ergebnis da ist. */
    internal var grund: Knopffehler? by mutableStateOf((anfang as? Knopfstand.Gescheitert)?.fehler)
        private set

    // Was der Knopf davon schon gezeigt hat. Steht hier, damit nach dem Drehen nichts ein zweites Mal kommt.

    /** Der Grund, der wirklich am Knopf steht; ein neuer kommt erst nach dem roten Kreis. */
    internal var steht: Knopffehler? = null

    /** Der Versuch, dessen Fehler schon zu spueren war oder dessen Erfolg schon weitergegeben ist. */
    internal var gemeldet = 0

    /** Der Versuch, dessen Grund schon vorgelesen oder von der Seite gemeldet ist. */
    internal var angesagt = 0

    /** Der Versuch, dessen Haken schon zu spueren war. */
    private var gespuert = 0

    /** Null, solange der Wechsel nach dem Haken noch aussteht. */
    internal var abschluss: Abschluss? by mutableStateOf(null)
        private set

    /** Was nach dem Haken im Blatt selbst steht ([Knopfstand.Geschafft.bleibt]). */
    internal val ergebnis: String?
        get() = (stand as? Knopfstand.Geschafft)?.takeIf { it.bleibt && abschluss != null && abschluss != Abschluss.VERLASSEN }?.text

    /** Der Wechsel ist dran oder schon vorbei: Das Blatt gehoert zu. */
    internal val sollWeg: Boolean get() = bestaetigt && abschluss != null && ergebnis == null

    /** Nimmt die Meldung eines Erfolgs an, je Versuch hoechstens einmal. Setzt [rememberBlatt]. */
    internal var melden: (text: String, gesehen: Boolean) -> Unit = { _, _ -> }

    /** Ob die Seite gerade da ist. Geht sie, bevor der Wechsel dran war, hat niemand den Haken ganz gesehen. */
    internal var zuSehen: Boolean
        get() = da
        set(wert) {
            da = wert
            if (!wert) abschliessen(Abschluss.VERPASST)
        }
    private var da by mutableStateOf(true)

    /** Das Blatt gleitet schon nach unten: Ein Tipp sendet dann nichts mehr. Setzt [BlattFenster]. */
    internal var gehtZu: () -> Boolean = { false }

    /** Ob der Knopf im sichtbaren Teil der Seite liegt. Setzt [KnopfGruppe]. */
    internal var imBild: () -> Boolean = { true }

    /**
     * Vom Absenden bis zum Wechsel zeigt das Blatt den Stand, auf dem die Eingaben beruhen, auch wenn dahinter schon
     * neu geladen ist ([Blatt.fest]). Fehlt die Antwort, bleibt er fuer den naechsten Versuch stehen.
     */
    internal var haelt by mutableStateOf(false)
        private set

    /** Zeit des ersten Bilds nach dem Tipp. */
    internal var beginn: Long? = null

    /** So weit ist der Balken; 0, solange es keinen gibt. */
    internal var anteil by mutableFloatStateOf(0f)

    /** Abgeleitet, damit TalkBack nicht mit jedem Bild des Balkens neu liest. */
    internal val mitBalken: Boolean by derivedStateOf { anteil > 0f }

    /**
     * Der Balken stand schon da, als der Erfolg kam, und laeuft voll. Sonst erscheint er zu seiner Zeit, falls der
     * Knopf dann noch auf die naechste Seite wartet.
     */
    internal var laeuftVoll = false
        private set

    /** Die Seite blendet schon aus: Ein Balken, der noch nicht da ist, kommt nicht mehr. */
    internal var seiteGeht = false

    /** Fuer Knoepfe ohne Haken: `arbeit` gibt bei Erfolg null zurueck. */
    fun starten(arbeit: suspend () -> Knopffehler?) =
        senden { arbeit()?.let(Knopfstand::Gescheitert) ?: Knopfstand.Erfolg }

    /**
     * Sperrt sofort, nicht erst mit dem naechsten Bild: Ein zweiter Tipp startet nichts. `arbeit` gibt zurueck, wie
     * es ausging; [Knopfstand.Ruhe] heisst, dass am Knopf nichts zu melden ist (etwa weil eine Rueckfrage folgt).
     */
    fun senden(arbeit: suspend () -> Knopfstand) {
        if (knopfZu || gehtZu()) return
        nummer++
        beginn = null
        anteil = 0f
        abschluss = null
        // Platz behaelt nur, was schon dastand. Sonst klappte mitten im Laden noch ein Grund auf.
        grund = grund?.let { if (it.feld != null) it else steht }
        stand = Knopfstand.Laedt
        haelt = true
        arbeitet.launch {
            var ergebnis: Knopfstand = Knopfstand.Ruhe
            try {
                ergebnis = arbeit()
            } finally {
                laeuftVoll = anteil > 0f
                stand = if (ergebnis == Knopfstand.Umbenannt) Knopfstand.Ruhe else ergebnis
                if (ergebnis !is Knopfstand.Geschafft) haelt = (ergebnis as? Knopfstand.Gescheitert)?.fehler?.ohneAntwort == true
                grund = (ergebnis as? Knopfstand.Gescheitert)?.fehler
                val offen = grund?.let { it.erstLesen || it.ohneAntwort && !it.erneut && it.feld == null } == true
                ungelesen = offen || ergebnis == Knopfstand.Umbenannt
                if (!zuSehen) abschliessen(Abschluss.VERPASST)
            }
        }
    }

    /** Der Wechsel nach dem Haken ist dran, je Versuch einmal. */
    internal fun abschliessen(wie: Abschluss) {
        val erfolg = stand as? Knopfstand.Geschafft ?: return
        if (abschluss != null) return
        abschluss = wie
        // Bleibt das Blatt, steht der Text dort.
        if (!erfolg.bleibt || wie == Abschluss.VERLASSEN) melden(erfolg.text, wie == Abschluss.GESEHEN)
        erfolg.danach()
    }

    internal fun spueren(haptik: HapticFeedback) {
        if (gespuert == nummer) return
        gespuert = nummer
        haptik.performHapticFeedback(HapticFeedbackType.Confirm)
    }

    /** Der Grund, der an diesem Feld steht. */
    fun feldfehler(feld: String): String? = grund?.takeIf { it.feld == feld }?.text

    /**
     * Um jede Eingabe, die zum Knopf gehoert: Wer etwas aendert, hat den Fehler gelesen. Nach dem Absenden aendert
     * sich nichts mehr, gleich ob Finger, Tastatur oder TalkBack; das Feld behaelt dabei Fokus und Aussehen.
     */
    fun <T> eingabe(feld: String? = null, setzen: (T) -> Unit): (T) -> Unit = {
        if (!gesperrt) {
            fehlerVerwerfen(feld)
            setzen(it)
        }
    }

    /** Wie [eingabe], fuer einen Tipp ohne Wert ("Zeile entfernen"). */
    fun tipp(tun: () -> Unit): () -> Unit {
        val nehmen = eingabe<Unit> { tun() }
        return { nehmen(Unit) }
    }

    /**
     * Wer etwas aendert, was zum Knopf gehoert, hat den Fehler gelesen. Mit `feld` bleibt der Grund an einem anderen
     * Feld stehen. Laeuft schon ein neuer Versuch, geht nur der alte Grund. Was noch niemand lesen konnte, bleibt.
     */
    fun fehlerVerwerfen(feld: String? = null) {
        if (ungelesen) return
        val an = grund?.feld
        if (feld != null && an != null && an != feld) return
        grund = null
        if (stand is Knopfstand.Gescheitert) stand = Knopfstand.Ruhe
    }

    /** Nach einem Erfolg, wenn derselbe Knopf noch einmal gebraucht wird. */
    fun freigeben() {
        if (stand == Knopfstand.Erfolg) stand = Knopfstand.Ruhe
    }

    internal fun beenden() = arbeitet.cancel()

    override fun onRetired() = beenden()
    override fun onUnused() = beenden()
    override fun onRetained() = Unit
    override fun onEnteredComposition() = Unit
    override fun onExitedComposition() = Unit
}

/**
 * Haelt den Vorgang ueber Drehen und Schriftwechsel; beim Verlassen der Seite
 * bricht er ab. `beiErfolg` laeuft je Versuch einmal und nur, solange die Seite
 * steht.
 */
@Composable
fun rememberKnopfvorgang(beiErfolg: () -> Unit = {}): Knopfvorgang {
    val vorgang = retain { Knopfvorgang() }
    val weiter by rememberUpdatedState(beiErfolg)
    LaunchedEffect(vorgang, vorgang.nummer, vorgang.stand) {
        if (vorgang.stand == Knopfstand.Erfolg && vorgang.gemeldet != vorgang.nummer) {
            vorgang.gemeldet = vorgang.nummer
            weiter()
        }
    }
    return vorgang
}

// ---- Bild ------------------------------------------------------------------------

/** Was vom Vorgang gerade zu sehen ist. Neu mit jedem Aufbau der Seite und dann sofort am Ziel. */
@Stable
class Knopfbild internal constructor(internal val vorgang: Knopfvorgang) {
    /**
     * Der Grund, der gerade am Knopf steht. Folgt [Knopfvorgang.grund], bei einem neuen Fehler aber erst nach dem
     * roten Kreis. Kam der Fehler, als der Knopf nicht zu sehen war, steht der Kreis noch aus.
     */
    internal var amKnopf: Knopffehler? by mutableStateOf(
        vorgang.grund.ohneFeld().takeIf {
            vorgang.stand !is Knopfstand.Gescheitert || vorgang.gemeldet == vorgang.nummer
        },
    )
        private set

    init {
        vorgang.steht = amKnopf
    }

    /** Dunkler Grund mit Balken. */
    internal val balken = Animatable(if (vorgang.gesperrt && vorgang.anteil > 0f) 1f else 0f)

    private val geschafft = if (vorgang.bestaetigt) 1f else 0f

    /** 0 der ganze Knopf, 1 ein Kreis. */
    internal val kreis = Animatable(geschafft)
    internal val rot = Animatable(0f)
    internal val ausruf = Animatable(0f)
    internal val gruen = Animatable(geschafft)

    /** So viel vom Haken ist gezeichnet. */
    internal val haken = Animatable(geschafft)

    /** Der Kreis kommt etwas kleiner an und federt mit dem Haken auf; rote Knoepfe nicht. */
    internal val mass = Animatable(1f)
    internal var federt = true

    /** Animationen aus: Der fertige Kreis mit Haken loest den Knopf ab, nichts zieht sich zusammen. */
    internal val fertig = Animatable(0f)
    internal val schrift = Animatable(1f - geschafft)
    internal var ohneBewegung = false

    /** Der Balken ist hier erschienen und nicht schon vor einem Neuaufbau: TalkBack sagt "Laedt" nur einmal an. */
    internal var sagtLadenAn by mutableStateOf(false)
        private set

    // Aus der Anordnung
    internal var groesse by mutableStateOf(IntSize.Zero)
    internal var schriftBreite by mutableIntStateOf(0)

    /** Was auf dem Knopf steht. Gilt auch, solange der Kreis die Schrift verdeckt. */
    internal var name by mutableStateOf("")

    internal val sichtbareBreite: Float get() = lerp(groesse.width.toFloat(), groesse.height.toFloat(), kreis.value)
    internal val schriftPasst: Boolean get() = schriftBreite <= sichtbareBreite

    /** Spielt, was seit dem letzten Mal geschehen ist. Ein neuer Stand loest den alten ab, wo er gerade ist. */
    internal suspend fun zeigen(beiFehler: () -> Unit, beiHaken: () -> Unit) = coroutineScope {
        val stand = vorgang.stand
        // Der Wechsel wartet immer gleich lang, also laeuft auch der Haken nicht im Tempo der Entwickleroptionen.
        if (stand is Knopfstand.Geschafft) return@coroutineScope withContext(EIGENE_DAUER) { gelingen(beiHaken) }
        if (stand is Knopfstand.Gescheitert) {
            if (vorgang.gemeldet == vorgang.nummer) return@coroutineScope
            vorgang.gemeldet = vorgang.nummer
            beiFehler()
            return@coroutineScope scheitern(stand.fehler)
        }
        // Eine Fehlerbewegung, die noch laeuft, endet mit jedem anderen Stand.
        launch { formLoesen() }
        launch { benennen(vorgang.grund.ohneFeld()) }
        when {
            stand == Knopfstand.Ruhe -> blenden(balken, 0f)
            stand == Knopfstand.Erfolg && vorgang.laeuftVoll -> fuellen()
            else -> laden()
        }
    }

    /** Der Balken stand beim Erfolg schon da und laeuft voll. Erschien er gerade erst, blendet er noch ganz ein. */
    private suspend fun fuellen() = coroutineScope {
        if (!vorgang.laeuftVoll) return@coroutineScope
        launch { blenden(balken, 1f) }
        animate(vorgang.anteil, 1f, animationSpec = tween(180)) { wert, _ -> vorgang.anteil = wert }
    }

    /**
     * Kreis, dann Haken. Der Knopf bleibt so stehen, bis die Seite wechselt, und mit ihm der Platz des Grunds vom
     * Versuch davor ([amKnopf]): Sonst rueckte der Inhalt noch einmal.
     */
    private suspend fun gelingen(beiHaken: () -> Unit): Unit = coroutineScope {
        launch { blenden(ausruf, 0f) }
        launch { blenden(rot, 0f) }
        if (ohneBewegung) {
            beiHaken()
            return@coroutineScope blenden(fertig, 1f)
        }
        launch { fuellen() }
        launch { schrift.animateTo(0f, tween(SCHRIFT_AUS)) }
        launch { gruen.animateTo(1f, tween(260)) }
        if (federt) launch { mass.animateTo(0.94f, tween(ZUM_HAKEN, easing = SCHWUNG)) }
        kreis.animateTo(1f, tween(ZUM_HAKEN, easing = SCHWUNG))
        beiHaken()
        launch { mass.animateTo(1f, spring(dampingRatio = 0.61f, stiffness = 2600f)) }
        haken.animateTo(1f, tween(HAKEN, easing = LinearOutSlowInEasing))
    }

    private suspend fun laden() = coroutineScope {
        val beginn = vorgang.beginn ?: withFrameNanos { it }.also { vorgang.beginn = it }
        if (vorgang.anteil == 0f) balken.snapTo(0f)
        var erscheint = false
        do {
            val seit = (withFrameNanos { it } - beginn) / 1_000_000_000f - BALKEN_AB
            if (seit < 0f || vorgang.anteil == 0f && vorgang.seiteGeht) continue
            if (!erscheint) launch { blenden(balken, 1f) }
            erscheint = true
            if (vorgang.anteil == 0f) sagtLadenAn = true
            vorgang.anteil = balkenAnteil(seit)
            // Danach ist kein Unterschied mehr zu sehen; der Balken steht.
        } while (seit < BALKEN_STEHT)
    }

    private suspend fun scheitern(fehler: Knopffehler) {
        if (ohneBewegung || fehler.sofort) {
            coroutineScope {
                launch { formLoesen() }
                launch { blenden(balken, 0f) }
                benennen(fehler)
            }
            return
        }
        coroutineScope {
            launch { schrift.animateTo(0f, tween(SCHRIFT_AUS)) }
            launch { rot.animateTo(1f, tween(160)) }
            launch { ausruf.animateTo(1f, tween(60, delayMillis = ZUSAMMEN - 60)) }
            kreis.animateTo(1f, tween(ZUSAMMEN, easing = SCHWUNG))
        }
        hinstellen(fehler)
        coroutineScope {
            balken.snapTo(0f)
            launch { ausruf.animateTo(0f, tween(SCHRIFT_AUS)) }
            launch { rot.animateTo(0f, tween(200)) }
            launch { schriftZeigen() }
            kreis.animateTo(0f, tween(ZURUECK, easing = Weich))
        }
    }

    /** Bricht eine Fehlerbewegung ab, die noch laeuft. */
    private suspend fun formLoesen() = coroutineScope {
        launch { blenden(ausruf, 0f) }
        launch { blenden(rot, 0f) }
        launch { kreis.animateTo(0f, tween(UEBERBLENDEN, easing = Weich)) }
    }

    /** Setzt den Fehler an den Knopf oder nimmt ihn weg; heisst der Knopf danach anders, wechselt die Schrift. */
    private suspend fun benennen(fehler: Knopffehler?) {
        if ((fehler?.erneut == true) != (amKnopf?.erneut == true)) blenden(schrift, 0f, SCHRIFT_AUS)
        hinstellen(fehler)
        schriftZeigen()
    }

    private fun hinstellen(fehler: Knopffehler?) {
        amKnopf = fehler.ohneFeld()
        vorgang.steht = amKnopf
    }

    private suspend fun schriftZeigen() {
        snapshotFlow { schriftPasst }.first { it }
        blenden(schrift, 1f)
    }

    /** Ueberblenden bleibt auch mit "Animationen entfernen" erlaubt. */
    private suspend fun blenden(wert: Animatable<Float, *>, ziel: Float, dauer: Int = UEBERBLENDEN) {
        if (wert.value == ziel) return wert.snapTo(ziel)
        withContext(if (ohneBewegung) EIGENE_DAUER else EmptyCoroutineContext) { wert.animateTo(ziel, tween(dauer)) }
    }

    internal companion object {
        /** Geht es vorher weiter oder scheitert der Versuch, gibt es keinen Balken. In Sekunden. */
        const val BALKEN_AB = 0.3f
        const val BALKEN_STEHT = 10f

        /** Geschaetzt, denn der Server sagt nicht, wie weit er ist; ganz voll wird der Balken nur bei Erfolg. */
        fun balkenAnteil(seit: Float): Float = 0.04f + 0.88f * (1f - exp(-seit / 1.4f))
    }
}

/** Was am Knopf steht; der Grund an einem Feld gehoert dorthin. */
private fun Knopffehler?.ohneFeld(): Knopffehler? = this?.takeIf { it.feld == null }

/** Der Umriss des Knopfs auf dem Weg zum Kreis, zur Mitte hin. */
private data class Zusammengezogen(val kreis: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val breite = lerp(size.width, size.height, kreis)
        val links = (size.width - breite) / 2f
        return Outline.Rounded(RoundRect(links, 0f, links + breite, size.height, CornerRadius(size.height / 2f)))
    }
}

internal fun Knopfbild.umriss(form: Shape): Shape = if (kreis.value == 0f) form else Zusammengezogen(kreis.value)

/**
 * Ueber dem Grund des Knopfs: der Balken in seiner Farbe auf dunklerem Grund, beim Fehler Rot mit Ausrufezeichen,
 * beim Erfolg Gruen mit Haken. `getoent` ist die Schriftfarbe eines Knopfs mit hellem Grund: Dort toent der Balken nur.
 */
internal fun Modifier.ladebild(
    bild: Knopfbild,
    farbe: Color,
    rot: Color,
    gruen: Color,
    zeichen: Color,
    getoent: Color? = null,
): Modifier = onSizeChanged { bild.groesse = it }.drawBehind {
    val balken = bild.balken.value
    if (balken > 0f) {
        val gefuellt = Size(size.width * bild.vorgang.anteil, size.height)
        if (getoent == null) drawRect(Color.Black, alpha = 0.3f * balken)
        drawRect(getoent ?: farbe, size = gefuellt, alpha = if (getoent == null) balken else 0.08f * balken)
    }
    if (bild.rot.value > 0f) drawRect(rot, alpha = bild.rot.value)
    if (bild.ausruf.value > 0f) {
        val h = 26.dp.toPx()
        val dick = 3.5.dp.toPx()
        val oben = center.y - h / 2f + dick / 2f
        val punkt = center.y + h / 2f - dick / 2f
        drawLine(zeichen, Offset(center.x, oben), Offset(center.x, punkt - 2.3f * dick), dick, StrokeCap.Round, alpha = bild.ausruf.value)
        drawCircle(zeichen, dick * 0.62f, Offset(center.x, punkt), alpha = bild.ausruf.value)
    }
    if (bild.gruen.value > 0f) drawRect(gruen, alpha = bild.gruen.value)
    if (bild.haken.value > 0f) hakenImKreis(zeichen, bild.haken.value)
}

/** Ohne Bewegung blendet der Knopf aus und der fertige Kreis mit Haken ein. */
internal fun Modifier.fertigbild(bild: Knopfbild, gruen: Color, zeichen: Color): Modifier = drawBehind {
    val da = bild.fertig.value
    if (da == 0f) return@drawBehind
    drawCircle(gruen, size.height / 2f, alpha = da)
    hakenImKreis(zeichen, 1f, deckung = da)
}.graphicsLayer { alpha = 1f - bild.fertig.value }

/** So gross wie das Ausrufezeichen, waechst aber mit dem Kreis. */
private fun DrawScope.hakenImKreis(farbe: Color, anteil: Float, deckung: Float = 1f) {
    val seite = size.height / 2f
    haken(farbe, anteil, Rect(center, seite / 2f), strich = size.height * 0.052f, deckung = deckung)
}

/** Der Ladezustand fuer TalkBack, auch wenn der Fokus nach dem Absenden ueber die Tastatur noch im Feld steht. */
internal fun Modifier.ladezustand(bild: Knopfbild): Modifier = semantics {
    if (bild.vorgang.laeuft && bild.vorgang.mitBalken) {
        stateDescription = "Lädt"
        if (bild.sagtLadenAn) liveRegion = LiveRegionMode.Polite
    }
}

/**
 * Die Aufschrift. `titel` bestimmt immer den Platz, damit der Knopf seine
 * Groesse behaelt. Laedt er zum Wiederholen ein, steht dort die laengste
 * Fassung, die in eine Zeile passt; passt keine, bleibt der Titel.
 */
@Composable
internal fun Knopfaufschrift(titel: String, farbe: Color, bild: Knopfbild, stil: TextStyle = Entwurf.schrift(17.sp, FontWeight.Bold)) {
    val erneut = bild.amKnopf?.erneut == true
    Layout(
        content = {
            Text(titel, style = stil, color = farbe, textAlign = TextAlign.Center)
            if (erneut) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Filled.Refresh, contentDescription = null, tint = farbe, modifier = Modifier.size(20.dp))
                    Text(ERNEUT_VERSUCHEN, style = stil, color = farbe, maxLines = 1)
                }
                Text(ERNEUT_VERSUCHEN, style = stil, color = farbe, maxLines = 1)
                Text(NOCH_EINMAL, style = stil, color = farbe, maxLines = 1)
            }
        },
        modifier = Modifier
            // Vor der Durchsichtigkeit: Der Knopf behaelt seinen Namen, auch wenn die Schrift gerade fehlt.
            .clearAndSetSemantics { text = AnnotatedString(bild.name.ifEmpty { titel }) }
            // Nie nur ein Stueck der Schrift: Ist der Knopf schon schmaler, fehlt sie ganz.
            .graphicsLayer { alpha = if (bild.schriftPasst) bild.schrift.value else 0f },
    ) { teile, grenzen ->
        val frei = grenzen.copy(minWidth = 0, minHeight = 0)
        val eigen = teile[0].measure(frei)
        val wahl = (1..teile.lastIndex).firstOrNull { teile[it].maxIntrinsicWidth(grenzen.maxHeight) <= grenzen.maxWidth }
        val steht = wahl?.let { teile[it].measure(frei) } ?: eigen
        bild.name = when (wahl) {
            null -> titel
            teile.lastIndex -> NOCH_EINMAL
            else -> ERNEUT_VERSUCHEN
        }
        bild.schriftBreite = steht.width
        val breite = maxOf(eigen.width, steht.width)
        layout(breite, eigen.height) { steht.place((breite - steht.width) / 2, (eigen.height - steht.height) / 2) }
    }
}

// ---- Gruppe ----------------------------------------------------------------------

/**
 * Der Knopf mit dem Platz fuer den Grund, wenn es nicht geklappt hat. In einer
 * Leiste unten steht er darueber (`inLeiste`), sonst darunter. Dahinter liegt
 * eine Karte, die selbst keinen Platz braucht.
 *
 * `meldungen`: Ist der Knopf gerade aus dem Bild gescrollt, steht der Fehler
 * dort, statt dass die Seite zurueckspringt. Ohne Angabe kommt der Knopf ins
 * Bild. `rot`: Eine gefaehrliche Aktion gelingt ohne Nachfedern. `mitKarte`: In
 * einer Listenzeile und unter einem Schalter steht der Grund ohne Karte.
 */
@Composable
fun KnopfGruppe(
    vorgang: Knopfvorgang,
    modifier: Modifier = Modifier,
    inLeiste: Boolean = false,
    meldungen: SnackbarHostState? = null,
    rot: Boolean = false,
    mitKarte: Boolean = true,
    knopf: @Composable (Knopfbild) -> Unit,
) {
    val f = TcmTheme.farben
    val context = LocalContext.current
    val haptik = LocalHapticFeedback.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val bild = remember(vorgang) { Knopfbild(vorgang) }
    bild.federt = !rot
    val grund = remember(bild) { Grundbild(offen = bild.amKnopf != null) }
    val gruppeZeigen = remember { BringIntoViewRequester() }
    val knopfZeigen = remember { BringIntoViewRequester() }
    val ort = remember { arrayOfNulls<LayoutCoordinates>(1) }
    DisposableEffect(vorgang) {
        val imBild = { ort[0] == null || ort[0].istZuSehen() }
        vorgang.imBild = imBild
        onDispose { if (vorgang.imBild === imBild) vorgang.imBild = { false } }
    }

    val stand = vorgang.stand
    LaunchedEffect(bild, vorgang.nummer, stand, vorgang.grund) {
        // Das Ergebnis kam noch vor diesem Effekt: Der naechste Aufbau zeigt es. Er braeche hier ab, was schon laeuft.
        if (vorgang.stand != stand) return@LaunchedEffect
        bild.ohneBewegung = animationenAus(context)
        grund.ohneBewegung = bild.ohneBewegung
        // Ueber die Tastatur abgeschickt, liegt der Knopf vielleicht darunter.
        if (vorgang.stand == Knopfstand.Laedt && vorgang.beginn == null) launch { knopfZeigen.bringIntoView() }
        if (vorgang.bestaetigt) {
            launch { grund.verblassen() }
            // Aus dem Bild gescrollt: Den Haken saehe niemand, also geht es gleich weiter.
            if (!vorgang.imBild()) vorgang.abschliessen(Abschluss.VERPASST)
        }
        bild.zeigen(
            beiFehler = { haptik.performHapticFeedback(HapticFeedbackType.Reject) },
            beiHaken = { vorgang.spueren(haptik) },
        )
        // Erst wenn der neue Name oder der Grund dasteht, laeuft die Zeit zum Lesen, und nur im Vordergrund.
        if (vorgang.ungelesen) {
            lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                delay(LESEZEIT)
                vorgang.ungelesen = false
            }
        }
    }

    // Der Grund, der am Knopf steht und noch gilt: Beim naechsten Versuch gilt er nicht mehr, auch wenn sein Platz bleibt.
    val gilt = bild.amKnopf?.takeIf { it === (vorgang.stand as? Knopfstand.Gescheitert)?.fehler }
    // Gemeldet wird er je Versuch einmal, gleich ob er nach dem roten Kreis dasteht oder nach einem Neuaufbau.
    LaunchedEffect(bild, gilt) {
        val versuch = vorgang.nummer
        if (gilt == null || vorgang.angesagt == versuch) return@LaunchedEffect
        // Erst mit dem naechsten Bild steht fest, ob der Knopf zu sehen ist.
        withFrameNanos {}
        vorgang.angesagt = versuch
        if (meldungen == null || ort[0].istZuSehen()) {
            grund.vorlesen = gilt
            // Folgt dem Grund beim Aufklappen. Scrollt jemand selbst, bricht das ab.
            do {
                withFrameNanos {}
                gruppeZeigen.bringIntoView()
            } while (grund.aufgeklappt !== gilt)
        } else {
            // Beim naechsten Versuch und beim Weitertippen gilt der Grund nicht mehr, dann geht auch die Meldung.
            meldungen.showSnackbar(RueckmeldungVisuals(gilt.text, ok = false))
        }
    }
    val amFeld = (vorgang.stand as? Knopfstand.Gescheitert)?.fehler?.takeIf { it.feld != null && vorgang.angesagt != vorgang.nummer }

    Box(modifier.fillMaxWidth()) {
        Box(
            Modifier
                .matchParentSize()
                .ueberstehend()
                .bringIntoViewRequester(gruppeZeigen)
                .graphicsLayer { alpha = grund.sicht.value }
                .drawBehind {
                    if (mitKarte) drawRoundRect(
                        f.red.copy(alpha = 0.11f).compositeOver(f.surf),
                        cornerRadius = CornerRadius(bild.groesse.height / 2f + UEBERSTAND.toPx()),
                    )
                },
        )
        Column {
            if (inLeiste) Grund(bild.amKnopf, gilt != null, grund, inLeiste = true)
            Box(Modifier.bringIntoViewRequester(knopfZeigen).onPlaced { ort[0] = it }) { knopf(bild) }
            if (!inLeiste) Grund(bild.amKnopf, gilt != null, grund, inLeiste = false)
        }
        // Den Grund an einem Feld liest TalkBack dort nicht von selbst vor.
        Ansage(amFeld?.text, versuch = vorgang.nummer) { vorgang.angesagt = vorgang.nummer }
    }
}

/** Ragt ringsum in den freien Abstand hinein, ohne selbst Platz zu brauchen. */
private fun Modifier.ueberstehend(): Modifier = layout { messbar, grenzen ->
    val rand = UEBERSTAND.roundToPx()
    val p = messbar.measure(Constraints.fixed(grenzen.maxWidth + 2 * rand, grenzen.maxHeight + 2 * rand))
    layout(grenzen.maxWidth, grenzen.maxHeight) { p.place(-rand, -rand) }
}

/** Mindestens die halbe Hoehe liegt im sichtbaren Teil der Seite. */
private fun LayoutCoordinates?.istZuSehen(): Boolean =
    this != null && isAttached && boundsInRoot().height >= size.height / 2f

/** Wie weit der Grund aufgeklappt ist. */
@Stable
private class Grundbild(offen: Boolean) {
    val sicht = Animatable(if (offen) 1f else 0f)

    /** In Pixeln; unter 0 heisst: noch nie bewegt, der Grund steht so da, wie er ist. */
    val hoehe = Animatable(-1f)
    var voll by mutableIntStateOf(0)
    var ohneBewegung = false

    /** Diesen Fehler liest TalkBack vor: nicht noch einmal nach dem Drehen und nicht, wenn ihn die Seite meldet. */
    var vorlesen: Knopffehler? by mutableStateOf(null)

    var aufgeklappt: Knopffehler? = null
        private set

    suspend fun klappen(fehler: Knopffehler?) {
        aufgeklappt = null
        // Erst mit dem naechsten Bild ist der neue Text gemessen.
        withFrameNanos {}
        val offen = fehler != null
        val ziel = if (offen) voll.toFloat() else 0f
        when {
            hoehe.value < 0f -> {
                // Kommt der Grund gleich im ersten Bild der Seite, stand er hier noch nicht: Dann fehlt auch die Deckkraft.
                hoehe.snapTo(ziel)
                sicht.snapTo(if (offen) 1f else 0f)
            }
            ohneBewegung -> withContext(EIGENE_DAUER) {
                if (offen) hoehe.snapTo(ziel)
                sicht.animateTo(if (offen) 1f else 0f, tween(UEBERBLENDEN))
                hoehe.snapTo(ziel)
            }
            else -> coroutineScope {
                launch { sicht.animateTo(if (offen) 1f else 0f, tween(200)) }
                hoehe.animateTo(ziel, if (offen) tween(AUF, easing = Weich) else tween(ZU, easing = SCHWUNG))
            }
        }
        aufgeklappt = fehler
    }

    /** Beim Erfolg geht der alte Grund, sein Platz bleibt bis zum Wechsel. */
    suspend fun verblassen() = withContext(if (ohneBewegung) EIGENE_DAUER else EmptyCoroutineContext) {
        sicht.animateTo(0f, tween(UEBERBLENDEN))
    }
}

@Composable
private fun Grund(fehler: Knopffehler?, gilt: Boolean, bild: Grundbild, inLeiste: Boolean) {
    // Beim Zuklappen steht der letzte Text noch da.
    val letzter = remember { arrayOfNulls<Knopffehler>(1) }
    if (fehler != null) letzter[0] = fehler
    LaunchedEffect(bild, fehler, bild.voll) { bild.klappen(fehler) }

    val f = TcmTheme.farben
    Box(
        Modifier
            .fillMaxWidth()
            .clipToBounds()
            .layout { messbar, grenzen ->
                val p = messbar.measure(grenzen.copy(minHeight = 0))
                bild.voll = p.height
                val h = if (bild.hoehe.value < 0f) (if (fehler != null) p.height else 0) else bild.hoehe.value.roundToInt()
                // Am Knopf fest: Der Text bleibt stehen und wird freigelegt.
                layout(p.width, h) { p.place(0, if (inLeiste) h - p.height else 0) }
            }
            .graphicsLayer { alpha = bild.sicht.value }
            .then(
                // Gilt er beim naechsten Versuch nicht mehr, liest TalkBack denselben Text danach wieder als neuen vor.
                if (gilt) Modifier.semantics(mergeDescendants = true) { if (bild.vorlesen === fehler) liveRegion = LiveRegionMode.Polite }
                else Modifier.clearAndSetSemantics {},
            ),
    ) {
        letzter[0]?.let {
            Row(
                Modifier.padding(start = 8.dp, end = 8.dp, top = if (inLeiste) 4.dp else 10.dp, bottom = if (inLeiste) 10.dp else 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                // Mittig zur ersten Zeile, auch bei grosser Schrift
                Box(Modifier.height(with(LocalDensity.current) { ZEILE.toDp() }), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
                }
                Text(it.text, style = Entwurf.schrift(14.sp, FontWeight.Medium).copy(lineHeight = ZEILE), color = f.redInk)
            }
        }
    }
}
