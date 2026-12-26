/*
 * Seite mit fester Leiste unten (docs/design/bewegung.md, Abschnitt 4)
 *
 * Der Inhalt scrollt, die Leiste mit der Hauptaktion steht. Bleibt daneben
 * kein Platz mehr fuer ein Feld (grosse Schrift, offene Tastatur, Querformat),
 * scrollt sie als letztes Stueck der Seite mit. [ScrollSeite] ist dieselbe
 * Seite ohne Leiste.
 */

package de.tcmuckensturm.app.bildschirme

import android.graphics.Rect
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.toComposeRect
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * `verdeckt`: so viel verdeckt die Statusleiste oben, in Pixeln. Beide Formen
 * scrollen dieselben Kinder um denselben Weg; beim Wechsel bleiben Eingaben,
 * Fokus und Scrollstand. Der Inhalt bewegt sich nur, wenn sonst das Feld
 * verdeckt waere, in dem man gerade schreibt. Waechst die Leiste selbst zu
 * hoch, weil an ihrem Knopf ein Fehler aufklappt, bleibt sie im Bild.
 */
@Composable
fun SeiteMitLeiste(
    leiste: @Composable ColumnScope.() -> Unit,
    modifier: Modifier = Modifier,
    verdeckt: Int = 0,
    scroll: ScrollState = rememberScrollState(),
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val ende = remember(scroll) { EndeHalten(scroll) }
    var hoehe by remember { mutableIntStateOf(0) }
    var hoeheLeiste by remember { mutableIntStateOf(0) }
    val feld = with(LocalDensity.current) { (24.dp + 44.sp.toDp()).roundToPx() }
    val scrolltMit = hoehe > 0 && hoehe - verdeckt - hoeheLeiste < feld
    val bereich = Modifier.bereich(ende, scrolltMit)

    // Sonst haelt der Scrollbereich das Feld ueber der Tastatur; der neue weiss davon noch nichts.
    val view = LocalView.current
    val zeigen = remember { BringIntoViewRequester() }
    val ort = remember { arrayOfNulls<LayoutCoordinates>(1) }
    var schreibt by remember { mutableStateOf(false) }
    LaunchedEffect(scrolltMit) {
        withFrameNanos {}
        if (ende.leisteBleibt) {
            ende.leisteBleibt = false
            return@LaunchedEffect
        }
        val seite = ort[0]?.takeIf { it.isAttached }
        if (!schreibt || seite == null) return@LaunchedEffect
        val feld = Rect().also(view::getFocusedRect).toComposeRect()
        val oben = seite.localToRoot(Offset.Zero)
        zeigen.bringIntoView(feld.translate(-oben))
    }

    Column(modifier.fillMaxSize().onSizeChanged { hoehe = it.height }.then(if (scrolltMit) bereich else Modifier)) {
        Column(
            Modifier
                .fillMaxWidth()
                .then(if (scrolltMit) Modifier else Modifier.weight(1f).then(bereich))
                .bringIntoViewRequester(zeigen)
                .onPlaced { ort[0] = it }
                .onFocusChanged { schreibt = it.hasFocus },
            content = inhalt,
        )
        FussLeiste(
            Modifier.onSizeChanged {
                if (!scrolltMit && hoeheLeiste > 0 && hoehe - verdeckt - it.height < feld) ende.leisteBleibt = true
                hoeheLeiste = it.height
                ende.gemessen(it.height)
            },
            inhalt = leiste,
        )
    }
}

/** Der Knopf steht im Inhalt und scrollt mit. */
@Composable
fun ScrollSeite(modifier: Modifier = Modifier, scroll: ScrollState = rememberScrollState(), inhalt: @Composable ColumnScope.() -> Unit) {
    val ende = remember(scroll) { EndeHalten(scroll) }
    Column(modifier.fillMaxSize().bereich(ende).onSizeChanged { ende.gemessen(it.height) }, content = inhalt)
}

private fun Modifier.bereich(ende: EndeHalten, mitLeiste: Boolean = false): Modifier = this
    .layout { messbar, grenzen ->
        val p = messbar.measure(grenzen)
        ende.nachfuehren(mitLeiste)
        layout(p.width, p.height) { p.place(0, 0) }
    }
    .verticalScroll(ende.scroll)

/** War man am Ende der Seite, bleibt das Ende sichtbar, wenn die Leiste oder der Inhalt waechst. */
private class EndeHalten(val scroll: ScrollState) {
    private var vorher = 0
    private var weg = 0

    /** Die Leiste scrollt gleich mit, soll dabei aber stehen bleiben. Gilt fuer das Bild des Wechsels. */
    var leisteBleibt = false

    /** Kommt vor dem neuen Scrollbereich: [ScrollState.maxValue] gilt hier noch fuer die alte Hoehe. */
    fun gemessen(hoehe: Int) {
        val mehr = hoehe - vorher
        if (vorher > 0 && mehr > 0 && Snapshot.withoutReadObservation { scroll.value >= scroll.maxValue }) weg += mehr
        vorher = hoehe
    }

    fun nachfuehren(mitLeiste: Boolean) {
        if (leisteBleibt && mitLeiste) weg = Snapshot.withoutReadObservation { scroll.maxValue }
        if (weg == 0) return
        val um = weg.toFloat()
        weg = 0
        Snapshot.withoutReadObservation { scroll.dispatchRawDelta(um) }
    }
}
