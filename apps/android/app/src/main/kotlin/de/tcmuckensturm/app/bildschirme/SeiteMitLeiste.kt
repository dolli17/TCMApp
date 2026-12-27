/*
 * Seite mit fester Leiste unten (docs/design/bewegung.md, Abschnitt 4)
 *
 * Der Inhalt scrollt, die Leiste mit der Hauptaktion steht. Ist das Fenster zu
 * niedrig fuer ein Feld und die Leiste samt Fehler (grosse Schrift, offene
 * Tastatur, geteilter Bildschirm), scrollt sie als letztes Stueck der Seite
 * mit. Das steht vorher fest: Ein Fehler wechselt nie von einem zum anderen,
 * sonst spraenge die Seite. [ScrollSeite] ist dieselbe Seite ohne Leiste.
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
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * `verdeckt`: so viel verdeckt die Statusleiste oben, in Pixeln. Beide Formen
 * scrollen dieselben Kinder um denselben Weg; beim Wechsel bleiben Eingaben,
 * Fokus und Scrollstand. Der Inhalt bewegt sich nur, wenn sonst das Feld
 * verdeckt waere, in dem man gerade schreibt. `fuellt` aus: Ein Blatt ist nur
 * so hoch wie sein Inhalt.
 */
@Composable
fun SeiteMitLeiste(
    leiste: @Composable ColumnScope.() -> Unit,
    modifier: Modifier = Modifier,
    verdeckt: Int = 0,
    scroll: ScrollState = rememberScrollState(),
    fuellt: Boolean = true,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val ende = remember(scroll) { EndeHalten(scroll) }
    var fenster by remember { mutableStateOf(IntSize.Zero) }
    // Ein Feld, der Knopf und der laengste Grund (PASSWORT_OFFEN), samt Abstaenden. In einer Zeile waere
    // er rund 64-mal so breit wie seine Schriftgroesse; neben ihm sind 82 dp belegt.
    val scrolltMit = fenster != IntSize.Zero && with(LocalDensity.current) {
        val zeilen = 14.sp.toDp() * 64 / (fenster.width.toDp() - 82.dp).coerceAtLeast(1.dp)
        (fenster.height - verdeckt).toDp() < 130.dp + 20.sp.toDp() * (4 + zeilen)
    }
    val bereich = Modifier.bereich(ende)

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

    // Der Platz, den es gibt, nicht der, den ein Blatt gerade braucht.
    val messen = Modifier.layout { messbar, grenzen ->
        fenster = IntSize(grenzen.maxWidth, grenzen.maxHeight)
        val p = messbar.measure(grenzen)
        layout(p.width, p.height) { p.place(0, 0) }
    }
    Column(modifier.then(messen).then(if (fuellt) Modifier.fillMaxSize() else Modifier.fillMaxWidth()).then(if (scrolltMit) bereich else Modifier)) {
        Column(
            Modifier
                .fillMaxWidth()
                .then(if (scrolltMit) Modifier else Modifier.weight(1f, fill = fuellt).then(bereich))
                .bringIntoViewRequester(zeigen)
                .onPlaced { ort[0] = it }
                .onFocusChanged { schreibt = it.hasFocus },
            content = inhalt,
        )
        FussLeiste(
            Modifier.onSizeChanged { ende.gemessen(it.height) },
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

private fun Modifier.bereich(ende: EndeHalten): Modifier = this
    .layout { messbar, grenzen ->
        val p = messbar.measure(grenzen)
        ende.nachfuehren()
        layout(p.width, p.height) { p.place(0, 0) }
    }
    .verticalScroll(ende.scroll)

/**
 * War man am Ende der Seite, bleibt das Ende sichtbar, wenn die Leiste oder der Inhalt waechst. Passte sie
 * bisher ganz ins Fenster, bleibt sie oben stehen.
 */
private class EndeHalten(val scroll: ScrollState) {
    private var vorher = 0
    private var weg = 0

    /** Kommt vor dem neuen Scrollbereich: [ScrollState.maxValue] gilt hier noch fuer die alte Hoehe. */
    fun gemessen(hoehe: Int) {
        val mehr = hoehe - vorher
        val amEnde = Snapshot.withoutReadObservation { scroll.maxValue > 0 && scroll.value >= scroll.maxValue }
        if (vorher > 0 && mehr > 0 && amEnde) weg += mehr
        vorher = hoehe
    }

    fun nachfuehren() {
        if (weg == 0) return
        val um = weg.toFloat()
        weg = 0
        Snapshot.withoutReadObservation { scroll.dispatchRawDelta(um) }
    }
}
