/*
 * Seite mit fester Leiste unten (docs/design/bewegung.md, Abschnitt 4)
 *
 * Der Inhalt scrollt, die Leiste mit der Hauptaktion steht. Bleibt daneben
 * kein Platz mehr fuer ein Feld (grosse Schrift, offene Tastatur, Querformat),
 * scrollt sie als letztes Stueck der Seite mit.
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
 * verdeckt waere, in dem man gerade schreibt.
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
    val bereich = Modifier
        .layout { messbar, grenzen ->
            val p = messbar.measure(grenzen)
            ende.nachfuehren()
            layout(p.width, p.height) { p.place(0, 0) }
        }
        .verticalScroll(scroll)

    // Sonst haelt der Scrollbereich das Feld ueber der Tastatur; der neue weiss davon noch nichts.
    val view = LocalView.current
    val zeigen = remember { BringIntoViewRequester() }
    val ort = remember { arrayOfNulls<LayoutCoordinates>(1) }
    var schreibt by remember { mutableStateOf(false) }
    LaunchedEffect(scrolltMit) {
        withFrameNanos {}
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
                hoeheLeiste = it.height
                ende.leisteGemessen(it.height)
            },
            inhalt = leiste,
        )
    }
}

/** War man am Ende der Seite, bleibt das Ende sichtbar, wenn die Leiste waechst. */
private class EndeHalten(private val scroll: ScrollState) {
    private var vorher = 0
    private var weg = 0

    /** Kommt vor dem neuen Scrollbereich: [ScrollState.maxValue] gilt hier noch fuer die alte Leiste. */
    fun leisteGemessen(hoehe: Int) {
        val mehr = hoehe - vorher
        if (vorher > 0 && mehr > 0 && Snapshot.withoutReadObservation { scroll.value >= scroll.maxValue }) weg += mehr
        vorher = hoehe
    }

    fun nachfuehren() {
        if (weg == 0) return
        val um = weg.toFloat()
        weg = 0
        Snapshot.withoutReadObservation { scroll.dispatchRawDelta(um) }
    }
}
