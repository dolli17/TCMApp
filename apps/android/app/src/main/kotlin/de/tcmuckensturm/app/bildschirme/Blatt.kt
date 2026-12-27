/*
 * Was nach dem gruenen Haken kommt (docs/design/bewegung.md, Abschnitt 3)
 *
 * [Blatt] verbindet einen [Knopfvorgang] mit dem Blatt oder der Seite darum:
 * 580 ms nach dem bestaetigten Erfolg geht es weiter, je Versuch einmal. Geht
 * jemand vorher oder ist die Seite gerade nicht da (gedreht, anderer Tab, App
 * im Hintergrund), wartet niemand mehr, und die Seite dahinter meldet, was der
 * Haken nicht zeigen konnte. Gesendet wird dabei nie ein zweites Mal.
 *
 * [BlattFenster] ist das Blatt von unten, [BlattSchutz] die Rueckfrage bei
 * ungespeicherten Eingaben.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.dropWhile
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** Ein Blatt oder eine Formularseite mit dem Vorgang ihres Hauptknopfs und den Eingaben dazu. */
@Stable
class Blatt internal constructor(val vorgang: Knopfvorgang = Knopfvorgang()) {
    internal var weg: () -> Unit = {}

    /** Eingaben, die beim Schliessen verloren gingen. Setzt [BlattSchutz]. */
    internal var ungesichert by mutableStateOf(false)

    /** Die Rueckfrage vor dem Verwerfen ist offen. */
    internal var fragt by mutableStateOf(false)

    private val gemerkt = mutableMapOf<String, MutableState<*>>()
    private var festgehalten: Any? = null
    private var geladener: Any? = null

    /** Solange gesendet wird, bleibt das Blatt: Die Antwort gehoert zu ihm. */
    val laeuft: Boolean get() = vorgang.laeuft

    /** Was nach dem Haken im Blatt selbst steht ([Knopfstand.Geschafft.bleibt]). */
    val ergebnis: String? get() = vorgang.ergebnis

    /** ✕ und Zurueck: mit Eingaben erst nachfragen. Steht der Haken, geht es sofort. */
    fun zurueck() {
        if (ungesichert && !vorgang.gesperrt) fragt = true else schliessen()
    }

    /** Ohne Rueckfrage. */
    fun schliessen() {
        when {
            laeuft -> Unit
            vorgang.bestaetigt && vorgang.abschluss == null -> verlassen()
            else -> weg()
        }
    }

    /** Jemand geht, bevor der Haken fertig ist. */
    internal fun verlassen() = vorgang.abschliessen(Abschluss.VERLASSEN)

    /**
     * Ein Wert, der so lange lebt wie das Blatt, auch wenn die Antwort erst nach dem Drehen kommt. Anders als mit
     * rememberSaveable landet er nie im gespeicherten Zustand der App (IBAN).
     */
    @Suppress("UNCHECKED_CAST")
    fun <T> merken(name: String, anfang: () -> T): MutableState<T> = gemerkt.getOrPut(name) { mutableStateOf(anfang()) } as MutableState<T>

    /** Verwirft, was unter `ansicht` gemerkt ist: "Doch nicht" schliesst nur eine Ansicht im Blatt. */
    fun vergessen(ansicht: String) {
        gemerkt.keys.removeAll { it.startsWith("$ansicht.") }
    }

    /**
     * Haelt einen Wert vom Absenden bis zum Wechsel fest: Dahinter ist dann schon neu geladen, aber Inhalt, Knopfname
     * und Platz sollen bleiben. Einmal je Blatt. `auchOhneAntwort`: Der zweite Versuch gilt noch demselben Stand, weil
     * die Eingaben auf ihm beruhen. Sonst zeigt das Blatt dann wieder, was jetzt gilt.
     */
    @Suppress("UNCHECKED_CAST")
    fun <T> fest(wert: T, auchOhneAntwort: Boolean = false): T {
        if (!(if (auchOhneAntwort) vorgang.haelt else vorgang.gesperrt)) festgehalten = wert
        return festgehalten as T
    }

    /** Das Formular steht schon da, auf einem geladenen Stand ([geladen]). */
    val hatStand: Boolean get() = geladener != null

    /** Der letzte Stand, der sich laden liess: Scheitert das Nachladen, bleibt das Formular mit seinem Grund stehen. */
    @Suppress("UNCHECKED_CAST")
    fun <T> geladen(wert: T, gescheitert: (T) -> Boolean): T {
        if (!gescheitert(wert) || geladener == null || gescheitert(geladener as T)) geladener = wert
        return geladener as T
    }
}

/**
 * Haelt das offene Blatt am Eintrag der Navigation. So uebersteht es Drehen und Tabwechsel; ein neu geoeffnetes bringt
 * eine neue Kennung mit und beginnt von vorn.
 */
internal class Blattmodell : ViewModel() {
    private var kennung = ""
    private var offen = Blatt()

    fun blatt(fuer: String): Blatt {
        if (fuer != kennung) {
            offen.vorgang.beenden()
            offen = Blatt()
            kennung = fuer
        }
        return offen
    }

    override fun onCleared() = offen.vorgang.beenden()
}

/**
 * `melden` nimmt den Text des Erfolgs an, je Versuch einmal: `gesehen` heisst, der Haken stand bis zum Wechsel da. Es
 * kann noch kommen, wenn die Seite schon abgebaut ist, und darf deshalb nur Modelle anfassen. `weg` schliesst das
 * Blatt oder die Seite; es darf mehrmals kommen.
 */
@Composable
fun rememberBlatt(melden: (text: String, gesehen: Boolean) -> Unit, weg: () -> Unit): Blatt =
    rememberOffenesBlatt().also { BlattAblauf(it, melden, weg) }

@Composable
private fun rememberOffenesBlatt(): Blatt {
    val kennung = rememberSaveable { UUID.randomUUID().toString() }
    val modell = viewModel { Blattmodell() }
    return remember(modell, kennung) { modell.blatt(kennung) }
}

/** Was [rememberBlatt] tut, fuer ein Blatt mit eigenem Vorgang. */
@Composable
fun BlattAblauf(blatt: Blatt, melden: (text: String, gesehen: Boolean) -> Unit, weg: () -> Unit) {
    val vorgang = blatt.vorgang
    SideEffect {
        vorgang.melden = melden
        blatt.weg = weg
    }
    DisposableEffect(blatt) { onDispose { blatt.weg = {} } }
    LifecycleResumeEffect(blatt) {
        vorgang.zuSehen = true
        onPauseOrDispose { vorgang.zuSehen = false }
    }
    val haptik = LocalHapticFeedback.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(blatt, vorgang.nummer, vorgang.bestaetigt, vorgang.abschluss) {
        when {
            !vorgang.bestaetigt -> Unit
            vorgang.abschluss == null -> {
                delay(HAKEN_STEHT)
                // Inzwischen weggescrollt: Den Haken hat niemand ganz gesehen.
                vorgang.abschliessen(if (vorgang.imBild()) Abschluss.GESEHEN else Abschluss.VERPASST)
            }
            // Nur im Vordergrund und auch nach der Rueckkehr: Sonst traefe es den Tab, zu dem jemand gerade wechselt.
            else -> lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                vorgang.spueren(haptik)
                if (vorgang.sollWeg) blatt.weg()
            }
        }
    }
}

/**
 * Das Blatt von unten, ganz aufgezogen. Solange gesendet wird, springt es beim Wischen zurueck. `schuetzt`: mit
 * ungespeicherten Eingaben ebenso.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BlattFenster(
    melden: (text: String, gesehen: Boolean) -> Unit,
    weg: () -> Unit,
    schuetzt: Boolean = true,
    griff: Color = TcmTheme.farben.line2,
    grund: Color = TcmTheme.farben.bg,
    inhalt: @Composable (Blatt) -> Unit,
) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    val blatt = rememberOffenesBlatt()
    var schliesst by remember { mutableStateOf(false) }
    val zustand = rememberModalBottomSheetState(
        skipPartiallyExpanded = true,
        confirmValueChange = {
            val gehalten = blatt.laeuft || (schuetzt && blatt.ungesichert && !blatt.vorgang.bestaetigt)
            val darf = it != SheetValue.Hidden || schliesst || !gehalten
            // Weggewischt zaehlt mit dem Loslassen: Bis das Blatt unten ist, waere der Haken schon fertig.
            if (darf && it == SheetValue.Hidden && !schliesst) blatt.verlassen()
            darf
        },
    )
    // Sonst bliebe es unten liegen, samt der Antwort.
    DisposableEffect(blatt, zustand) {
        val gehtZu = { schliesst || zustand.targetValue == SheetValue.Hidden }
        blatt.vorgang.gehtZu = gehtZu
        onDispose { if (blatt.vorgang.gehtZu === gehtZu) blatt.vorgang.gehtZu = { false } }
    }
    // Gedreht, als der Wechsel schon dran war: Das Blatt geht nicht noch einmal auf, nur um wieder zuzugehen.
    val gleich = remember(blatt) { blatt.vorgang.sollWeg }
    BlattAblauf(blatt, melden) {
        if (gleich) {
            weg()
        } else if (!schliesst) {
            schliesst = true
            // Erst zuschieben, dann entfernen - sonst springt das Blatt weg. Ist es schon weg, traefe es ein neues.
            scope.launch {
                try {
                    zustand.hide()
                } finally {
                    if (isActive) weg()
                }
            }
        }
    }
    if (gleich) return
    // Wechselt der Inhalt seine Hoehe genau am Ende des Aufgehens, haelt Material (1.4) das Blatt fuer zu: Es steht am
    // falschen Platz und verschwindet vielleicht beim naechsten Wechsel. Dann geht es noch einmal auf.
    LaunchedEffect(blatt, zustand) {
        snapshotFlow { zustand.isAnimationRunning }.dropWhile { !it }.collect { bewegt ->
            if (!bewegt && !zustand.isVisible && !schliesst && blatt.vorgang.abschluss == null) launch { zustand.show() }
        }
    }
    ModalBottomSheet(
        onDismissRequest = { if (!schliesst) blatt.schliessen() },
        sheetState = zustand,
        containerColor = grund,
        contentColor = f.ink,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
        dragHandle = { BottomSheetDefaults.DragHandle(color = griff) },
    ) {
        inhalt(blatt)
    }
}

/**
 * Gehoert in jedes Formular: Solange gesendet wird, tut Zurueck nichts; mit Eingaben fragt es wie ✕ erst nach, und
 * steht der Haken, geht es sofort. Die Zurueck-Taste prueft Material bei `confirmValueChange` nicht (1.4), deshalb
 * faengt sie der BackHandler ab.
 */
@Composable
fun BlattSchutz(blatt: Blatt, ungesichert: Boolean, titel: String = "Änderungen verwerfen?", auchTaste: Boolean = true) {
    SideEffect { blatt.ungesichert = ungesichert }
    BackHandler(enabled = blatt.vorgang.gesperrt || (auchTaste && ungesichert), onBack = blatt::zurueck)
    if (blatt.fragt) {
        Rueckfrage(
            titel = titel,
            aktion = "Verwerfen",
            abbrechenText = "Weiter bearbeiten",
            abbrechen = { blatt.fragt = false },
            bestaetigen = {
                blatt.fragt = false
                blatt.schliessen()
            },
        )
    }
}

/**
 * Um die Eingaben eines Formulars: Nach dem Absenden nehmen sie keinen Finger mehr an, sehen aber aus wie vorher, und
 * die Tastatur bleibt offen. Scrollen geht weiter. Was nicht vom Finger kommt, haelt [Knopfvorgang.eingabe] auf.
 */
fun Modifier.eingabenStehen(vorgang: Knopfvorgang): Modifier = pointerInput(vorgang) {
    awaitPointerEventScope {
        while (true) {
            val e = awaitPointerEvent(PointerEventPass.Initial)
            if (vorgang.gesperrt) e.changes.forEach { if (it.changedToDown()) it.consume() }
        }
    }
}

/** Das Feld kommt ins Bild, wenn ein neuer Grund an ihm steht. */
@Composable
fun Modifier.zeigtFehler(vorgang: Knopfvorgang, feld: String): Modifier {
    val zeigen = remember { BringIntoViewRequester() }
    val vorher = remember(vorgang) { vorgang.nummer }
    val fehler = vorgang.feldfehler(feld).takeIf { vorgang.stand is Knopfstand.Gescheitert && vorgang.nummer != vorher }
    LaunchedEffect(fehler, vorgang.nummer) {
        if (fehler == null) return@LaunchedEffect
        withFrameNanos {}
        zeigen.bringIntoView()
    }
    return bringIntoViewRequester(zeigen)
}

/**
 * Liest `text` vor, ohne etwas zu zeigen: fuer ein Ergebnis, das man schon gesehen hat. `gesagt` hakt ihn ab. Braucht
 * keinen Platz; gehoert in eine Box ueber oder hinter den Inhalt. `warten`: Solange ein Blatt noch zugeht, laese
 * TalkBack darueber hinweg. `versuch`: Derselbe Text zu einem neuen Versuch ist eine neue Ansage.
 */
@Composable
fun Ansage(text: String?, warten: Long = 0, versuch: Int = 0, gesagt: () -> Unit) {
    var jetzt by remember { mutableStateOf("") }
    val fertig by rememberUpdatedState(gesagt)
    LaunchedEffect(text, versuch) {
        if (text != null) {
            // Auch derselbe Text ist eine neue Ansage.
            jetzt = ""
            delay(warten)
            // Im Hintergrund kommt kein Bild: Dann wartet die Ansage auf die Rueckkehr.
            withFrameNanos {}
            jetzt = text
            fertig()
        }
        if (jetzt.isNotEmpty()) {
            delay(ANSAGE_STEHT)
            jetzt = ""
        }
    }
    Box(
        Modifier.size(1.dp).semantics {
            liveRegion = LiveRegionMode.Polite
            if (jetzt.isNotEmpty()) contentDescription = jetzt
        },
    )
}

/** Danach findet auch das Wischen mit TalkBack den Text nicht mehr. */
private const val ANSAGE_STEHT = 3_000L

/** So lange braucht ein Blatt zum Zugehen. */
internal const val BLATT_ZU = 400L
