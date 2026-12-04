/*
 * Arbeitsdienst, der dritte Reiter von "Verein"
 *
 * Wie Bildschirme/Verein/ArbeitsdienstAnsicht.swift der iOS-App: oben der
 * eigene Stand des Jahres (my_work_duty) mit Balken, darunter die kommenden
 * Einsaetze - Veranstaltungen der Art "arbeitsdienst" mit den Stunden, die
 * es dafuer gibt -, ganz unten was schon gutgeschrieben ist
 * (my_work_duty_entries). Ein Einsatz fuehrt ins Detail der Veranstaltung,
 * dort meldet man sich an. Aus dem Konto fuehrt die Zeile "Arbeitsdienst"
 * hierher (VereinZiel.Arbeitsdienst).
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl, steht dort der Fehler.
 * ArbeitsdienstModell laedt, ArbeitsdienstSeite zeichnet nur - so entstehen
 * die Bildschirmfotos ohne Netz.
 */

package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.draw.clip
import androidx.compose.material.icons.filled.Check
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.konto.KontoLogik
import de.tcmuckensturm.app.daten.Arbeitsdienst
import de.tcmuckensturm.app.daten.ArbeitsdienstEintrag
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zahlen
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

data class ArbeitsdienstInhalt(
    val stand: Abschnitt<Arbeitsdienst?>,
    val einsaetze: Abschnitt<List<MitgliedEvent>>,
    val eintraege: Abschnitt<List<ArbeitsdienstEintrag>>,
)

data class ArbeitsdienstStand(
    val inhalt: ArbeitsdienstInhalt? = null,
    val aktualisiert: Boolean = false,
)

class ArbeitsdienstModell(
    private val daten: Vereinsdaten,
    private val zustand: VereinZustand,
    private val jetzt: () -> Instant = Instant::now,
) : ViewModel() {
    var stand by mutableStateOf(ArbeitsdienstStand())
        private set

    init {
        laden(Ladeart.ERSTES)
    }

    fun laden(art: Ladeart) {
        viewModelScope.launch {
            if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
            launch { ladeName(daten, zustand) }
            val jahr = VereinLogik.jahr(jetzt())
            val neu = coroutineScope {
                val dienst = async { Abschnitt.von { daten.arbeitsdienst() } }
                val einsaetze = async { Abschnitt.von { VereinLogik.einsaetze(daten.veranstaltungen()) } }
                val eintraege = async { Abschnitt.von { daten.arbeitsdienstEintraege(jahr) } }
                ArbeitsdienstInhalt(dienst.await(), einsaetze.await(), eintraege.await())
            }
            stand = ArbeitsdienstStand(inhalt = neu, aktualisiert = false)
        }
    }
}

@Composable
fun ArbeitsdienstAnsicht(kopf: @Composable () -> Unit, oeffne: (String) -> Unit) {
    val client = LocalSitzung.current.client
    val zustand = LocalVereinZustand.current
    val modell = viewModel { ArbeitsdienstModell(Vereinsdaten(client), zustand) }
    // Zurueck aus dem Detail, etwa nach dem Anmelden: still nachladen.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (modell.stand.inhalt != null) modell.laden(Ladeart.STILL)
    }
    var vergangen by rememberSaveable { mutableStateOf(false) }
    ArbeitsdienstSeite(
        stand = modell.stand,
        jetzt = Instant.now(),
        vergangen = vergangen,
        kopf = kopf,
        nachladen = { modell.laden(Ladeart.NACHLADEN) },
        umschalten = { vergangen = !vergangen },
        oeffne = oeffne,
    )
}

@Composable
fun ArbeitsdienstSeite(
    stand: ArbeitsdienstStand,
    jetzt: Instant,
    vergangen: Boolean,
    kopf: @Composable () -> Unit,
    nachladen: () -> Unit,
    umschalten: () -> Unit,
    oeffne: (String) -> Unit,
) {
    val f = TcmTheme.farben
    TennisAktualisieren(stand.aktualisiert, nachladen, Modifier.fillMaxSize().background(f.bg)) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = Entwurf.rand)
                .padding(bottom = 28.dp),
        ) {
            kopf()
            Spacer(Modifier.height(18.dp))
            val d = stand.inhalt
            if (d == null) {
                Ladekreis()
            } else {
                val erneut = { nachladen() }
                DeinStand(d.stand, stand.aktualisiert, erneut)
                Einsaetze(d.einsaetze, jetzt, vergangen, stand.aktualisiert, erneut, umschalten, oeffne)
                Spacer(Modifier.height(26.dp))
                Geleistet(d.eintraege, jetzt, stand.aktualisiert, erneut)
            }
        }
    }
}

// ---- Stand -------------------------------------------------------------------------

/** Wie im Entwurf: Karte mit Ring, in der Mitte "4 / 10 h", darunter der Satz. */
@Composable
private fun DeinStand(stand: Abschnitt<Arbeitsdienst?>, laeuft: Boolean, erneut: () -> Unit) {
    val f = TcmTheme.farben
    stand.fehler?.let {
        KleinKopf("Dein Stand", Modifier.padding(bottom = 10.dp))
        FehlerKarte(it, laeuft, erneut)
        Spacer(Modifier.height(26.dp))
        return
    }
    val d = stand.wert ?: return
    val soll = d.requiredHours ?: 0.0
    val ist = d.completedHours ?: 0.0
    val erledigt = soll > 0 && ist >= soll
    val form = RoundedCornerShape(24.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .background(f.surf, form)
            .border(1.dp, f.line, form)
            .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Text(
            "Dein Stand ${d.year ?: ""}".trim().uppercase(),
            style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.8.sp),
            color = f.ink2,
        )
        val anteil = if (soll > 0) KontoLogik.dienstAnteil(d).toFloat() else 0f
        val bogen = if (erledigt) f.green else f.blue
        val spur = f.blueSoft
        // Der Ring ist 180 hoch, sein unterer Teil bleibt offen: 62 weniger Hoehe wie in iOS.
        Box(
            Modifier
                .size(width = 180.dp, height = 118.dp)
                .clearAndSetSemantics { contentDescription = "Arbeitsdienst, ${KontoLogik.dienstBedienText(d)}" },
            contentAlignment = Alignment.TopCenter,
        ) {
            Canvas(Modifier.size(180.dp)) {
                val breite = 16.dp.toPx()
                val innen = Size(size.width - breite, size.height - breite)
                val ecke = Offset(breite / 2, breite / 2)
                val strich = Stroke(width = breite, cap = StrokeCap.Round)
                drawArc(spur, 165.6f, 208.8f, false, ecke, innen, style = strich)
                if (anteil > 0f) drawArc(bogen, 165.6f, 208.8f * anteil, false, ecke, innen, style = strich)
            }
            Row(Modifier.padding(top = 74.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(Zahlen.deutsch(ist), style = Entwurf.schrift(46.sp, FontWeight.ExtraBold).copy(fontFeatureSettings = "tnum"), color = f.ink)
                Text(
                    if (soll > 0) "/ ${Zahlen.deutsch(soll)} h" else "h",
                    style = Entwurf.schrift(22.sp, FontWeight.Bold),
                    color = f.ink2,
                    modifier = Modifier.padding(bottom = 8.dp),
                )
            }
        }
        if (erledigt) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = f.greenInk, modifier = Modifier.size(18.dp))
                Text("Erledigt", style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.greenInk)
            }
        }
        Text(KontoLogik.dienstText(d), style = Entwurf.schrift(16.sp), color = f.ink2, textAlign = TextAlign.Center)
    }
    Spacer(Modifier.height(26.dp))
}

/** Der Balken des Arbeitsdienstes in blue; auch im Konto. */
@Composable
fun DienstBalken(d: Arbeitsdienst) {
    val f = TcmTheme.farben
    LinearProgressIndicator(
        progress = { KontoLogik.dienstAnteil(d).toFloat() },
        color = f.blue,
        trackColor = f.surf2,
        gapSize = 0.dp,
        drawStopIndicator = {},
        modifier = Modifier
            .fillMaxWidth()
            .height(4.dp)
            .clearAndSetSemantics { contentDescription = KontoLogik.dienstBedienText(d) },
    )
}

// ---- Einsaetze ---------------------------------------------------------------------

@Composable
private fun Einsaetze(
    einsaetze: Abschnitt<List<MitgliedEvent>>,
    jetzt: Instant,
    vergangen: Boolean,
    laeuft: Boolean,
    erneut: () -> Unit,
    umschalten: () -> Unit,
    oeffne: (String) -> Unit,
) {
    val f = TcmTheme.farben
    val alle = Veranstaltungen.eventMonatsGruppen(einsaetze.wert.orEmpty(), jetzt, vergangen).flatMap { it.events }
    val fehler = einsaetze.fehler
    AbschnittKopf(if (vergangen) "Vergangene Einsätze" else "Kommende Einsätze", Modifier.padding(bottom = 4.dp))
    when {
        fehler != null -> FehlerKarte(fehler, laeuft, erneut)
        alle.isEmpty() -> GrauFlaeche {
            Text(
                if (vergangen) "Noch keine vergangenen Einsätze." else "Gerade ist kein Arbeitsdienst geplant.",
                style = Entwurf.body,
                color = f.ink2,
            )
        }
        else -> alle.forEachIndexed { j, e ->
            if (j > 0) Trennlinie(60.dp)
            EventZeile(e, jetzt, arbeitsdienst = true) { oeffne(e.id) }
        }
    }
    Box(
        Modifier
            .padding(top = 12.dp)
            .fillMaxWidth()
            .heightIn(min = 50.dp)
            .clip(CircleShape)
            .background(f.chip)
            .clickable(role = Role.Button, onClick = umschalten),
        contentAlignment = Alignment.Center,
    ) {
        Text(if (vergangen) "Kommende Einsätze" else "Vergangene Einsätze", style = Entwurf.headline, color = f.blueInk)
    }
}

// ---- Gutschriften ------------------------------------------------------------------

@Composable
private fun Geleistet(eintraege: Abschnitt<List<ArbeitsdienstEintrag>>, jetzt: Instant, laeuft: Boolean, erneut: () -> Unit) {
    val f = TcmTheme.farben
    AbschnittKopf("Geleistet ${VereinLogik.jahr(jetzt)}", Modifier.padding(bottom = 6.dp))
    val fehler = eintraege.fehler
    if (fehler != null) {
        FehlerKarte(fehler, laeuft, erneut)
        return
    }
    val liste = eintraege.wert.orEmpty()
    if (eintraege.wert != null && liste.isEmpty()) {
        GrauFlaeche { Text("Noch keine Stunden eingetragen.", style = Entwurf.body, color = f.ink2) }
    }
    liste.forEachIndexed { i, e ->
        val bestaetigt = e.bestaetigt == true
        if (i > 0) Trennlinie(46.dp)
        Row(
            Modifier
                .fillMaxWidth()
                .padding(vertical = 12.dp)
                .semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(
                Modifier.size(32.dp).background(if (bestaetigt) f.green.copy(alpha = 0.14f) else f.chip, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    if (bestaetigt) Icons.Filled.Check else Symbol.uhr,
                    contentDescription = null,
                    tint = if (bestaetigt) f.greenInk else f.ink2,
                    modifier = Modifier.size(17.dp),
                )
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(VereinLogik.eintragTitel(e), style = Entwurf.headline, color = f.ink)
                Text(VereinLogik.eintragZeile(e), style = Entwurf.subheadline, color = f.ink2)
            }
            Text(
                VereinLogik.eintragStunden(e),
                style = Entwurf.schrift(17.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                color = if (bestaetigt) f.ink else f.muted,
            )
        }
    }
}
