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
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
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

@OptIn(ExperimentalMaterial3Api::class)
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
    PullToRefreshBox(
        isRefreshing = stand.aktualisiert,
        onRefresh = nachladen,
        modifier = Modifier.fillMaxSize().background(f.gruppenGrund),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = Abstand.gruppenRand)
                .padding(bottom = Abstand.abschnitt * 2),
        ) {
            kopf()
            val d = stand.inhalt
            if (d == null) {
                Ladekreis()
            } else {
                val erneut = { nachladen() }
                DeinStand(d.stand, stand.aktualisiert, erneut)
                Einsaetze(d.einsaetze, jetzt, vergangen, stand.aktualisiert, erneut, umschalten, oeffne)
                Geleistet(d.eintraege, jetzt, stand.aktualisiert, erneut)
            }
        }
    }
}

// ---- Stand -------------------------------------------------------------------------

@Composable
private fun DeinStand(stand: Abschnitt<Arbeitsdienst?>, laeuft: Boolean, erneut: () -> Unit) {
    val f = TcmTheme.farben
    stand.fehler?.let {
        GruppenKopf("Dein Stand")
        FehlerGruppe(it, laeuft, erneut)
        return
    }
    val d = stand.wert ?: return
    val soll = d.requiredHours ?: 0.0
    GruppenKopf("Dein Stand ${d.year ?: ""}".trim())
    Gruppe {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = Abstand.gruppenRand, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    KontoLogik.dienstWert(d),
                    style = TcmSchrift.rolle(Schrift.Rolle.grosseZahl).copy(fontFeatureSettings = "tnum"),
                    color = f.ink,
                    modifier = Modifier.weight(1f),
                )
                if (soll > 0 && (d.completedHours ?: 0.0) >= soll) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = f.greenInk, modifier = Modifier.size(18.dp))
                        Text(
                            "Erledigt",
                            style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontWeight = Schrift.gewichtHalbfett),
                            color = f.greenInk,
                        )
                    }
                }
            }
            if (soll > 0) DienstBalken(d)
        }
    }
    GruppenFuss(KontoLogik.dienstText(d))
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
    val gruppen = Veranstaltungen.eventMonatsGruppen(einsaetze.wert.orEmpty(), jetzt, vergangen)
    val fehler = einsaetze.fehler
    when {
        fehler != null -> {
            GruppenKopf("Einsätze")
            FehlerGruppe(fehler, laeuft, erneut)
        }
        gruppen.isEmpty() -> {
            GruppenKopf(if (vergangen) "Vergangene Einsätze" else "Kommende Einsätze")
            Gruppe {
                GruppenZeile(
                    if (vergangen) "Noch keine vergangenen Einsätze." else "Gerade ist kein Arbeitsdienst geplant.",
                    titelFarbe = f.muted,
                    erste = true,
                )
            }
        }
        else -> gruppen.forEachIndexed { i, g ->
            GruppenKopf(VereinLogik.einsatzKopf(i, vergangen, g.titel))
            Gruppe {
                g.events.forEachIndexed { j, e -> EventZeile(e, jetzt, erste = j == 0) { oeffne(e.id) } }
            }
        }
    }
    Gruppe(Modifier.padding(top = Abstand.gruppe)) {
        GruppenZeile(
            if (vergangen) "Kommende Einsätze" else "Vergangene Einsätze",
            titelFarbe = f.blueInk,
            erste = true,
            aktion = umschalten,
        )
    }
}

// ---- Gutschriften ------------------------------------------------------------------

@Composable
private fun Geleistet(eintraege: Abschnitt<List<ArbeitsdienstEintrag>>, jetzt: Instant, laeuft: Boolean, erneut: () -> Unit) {
    val f = TcmTheme.farben
    GruppenKopf("Geleistet ${VereinLogik.jahr(jetzt)}")
    val fehler = eintraege.fehler
    if (fehler != null) {
        FehlerGruppe(fehler, laeuft, erneut)
        return
    }
    val liste = eintraege.wert.orEmpty()
    Gruppe {
        if (liste.isEmpty()) GruppenZeile("Noch keine Stunden eingetragen.", titelFarbe = f.muted, erste = true)
        liste.forEachIndexed { i, e ->
            val bestaetigt = e.bestaetigt == true
            Column(Modifier.fillMaxWidth()) {
                if (i > 0) GruppenTrenner(Abstand.gruppenRand + 24.dp + Abstand.m)
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = Groesse.zeile)
                        .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp)
                        .semantics(mergeDescendants = true) {},
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Abstand.m),
                ) {
                    Icon(
                        if (bestaetigt) Icons.Filled.CheckCircle else Icons.Outlined.DateRange,
                        contentDescription = null,
                        tint = if (bestaetigt) f.green else f.muted,
                        modifier = Modifier.size(24.dp),
                    )
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(VereinLogik.eintragTitel(e), style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink)
                        Text(VereinLogik.eintragZeile(e), style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
                    }
                    Text(
                        VereinLogik.eintragStunden(e),
                        style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"),
                        color = if (bestaetigt) f.ink else f.muted,
                    )
                }
            }
        }
    }
}
