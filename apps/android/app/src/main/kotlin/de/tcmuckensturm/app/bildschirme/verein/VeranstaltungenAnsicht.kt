/*
 * Veranstaltungen (apps/mobile/app/(tabs)/verein/(reiter)/veranstaltungen.tsx)
 *
 * Wie Bildschirme/Verein/VeranstaltungenAnsicht.swift der iOS-App:
 * Kommendes nach Monat, darunter ein Schalter fuer Vergangenes. Gruppierung
 * und Texte kommen aus dem Kern (eventMonatsGruppen, eventKartenZeile) -
 * dieselben wie im Web. Je Monat eine Gruppe, jede Veranstaltung eine Zeile
 * (EventZeile in VereinZeilen.kt); Arbeitsdienste stehen im eigenen Reiter.
 * Eine Zeile fuehrt ins Detail; zurueck von dort wird still nachgeladen,
 * etwa nach dem Anmelden.
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Alignment
import androidx.compose.material3.Text
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.widgets.WidgetBruecke
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

data class VeranstaltungenStand(
    val events: List<MitgliedEvent>? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
)

class VeranstaltungenModell(
    private val daten: Vereinsdaten,
    private val zustand: VereinZustand,
    /** Fuer das Widget "Nächste Veranstaltung" (WidgetBruecke). */
    private val ablegen: suspend (List<MitgliedEvent>) -> Unit = {},
) : ViewModel() {
    var stand by mutableStateOf(VeranstaltungenStand())
        private set

    init {
        laden(Ladeart.ERSTES)
    }

    fun laden(art: Ladeart) {
        viewModelScope.launch {
            if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
            launch { ladeName(daten, zustand) }
            stand = try {
                daten.veranstaltungen().let { events ->
                    launch { ablegen(events) }
                    stand.copy(events = events, fehler = null)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                stand.copy(fehler = Meldung.aus(e).text)
            }
            stand = stand.copy(laedt = false, aktualisiert = false)
        }
    }
}

/** Der Name fuer den Avatar; schlaegt es fehl, bleibt der alte. */
internal suspend fun ladeName(daten: Vereinsdaten, zustand: VereinZustand) {
    try {
        daten.meinName()?.let { zustand.name = it }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
    }
}

@Composable
fun VeranstaltungenAnsicht(kopf: @Composable () -> Unit, oeffne: (String) -> Unit) {
    val sitzung = LocalSitzung.current
    val zustand = LocalVereinZustand.current
    val context = LocalContext.current.applicationContext
    val modell = viewModel {
        VeranstaltungenModell(Vereinsdaten(sitzung.client), zustand) { WidgetBruecke.veranstaltungenAblegen(context, it) }
    }
    // Zurueck aus dem Detail oder auf den Tab: still nachladen.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (modell.stand.events != null) modell.laden(Ladeart.STILL)
    }
    var vergangen by rememberSaveable { mutableStateOf(false) }
    val ich by sitzung.ich.collectAsState()
    VeranstaltungenSeite(
        stand = modell.stand,
        jetzt = Instant.now(),
        vergangen = vergangen,
        kopf = kopf,
        nachladen = { modell.laden(Ladeart.NACHLADEN) },
        umschalten = { vergangen = !vergangen },
        oeffne = oeffne,
        mitglied = ich?.mitglied,
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

@Composable
fun VeranstaltungenSeite(
    stand: VeranstaltungenStand,
    jetzt: Instant,
    vergangen: Boolean,
    kopf: @Composable () -> Unit,
    nachladen: () -> Unit,
    umschalten: () -> Unit,
    oeffne: (String) -> Unit,
    /** false: kein Mitglied, statt der Liste der Weg zum Antrag. */
    mitglied: Boolean? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    // Arbeitsdienste haben ihren eigenen Reiter.
    val liste = VereinLogik.ohneArbeitsdienst(stand.events.orEmpty())
    val gruppen = Veranstaltungen.eventMonatsGruppen(liste, jetzt, vergangen)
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
            Spacer(Modifier.height(22.dp))
            if (mitglied == false) {
                nurMitglieder(NurMitglieder.VERANSTALTUNGEN)
                return@Column
            }
            stand.fehler?.let {
                FehlerKarte(it, stand.aktualisiert, nachladen)
                Spacer(Modifier.height(16.dp))
            }
            if (stand.laedt && stand.events == null) {
                Ladekreis()
            } else if (stand.events != null) {
                if (gruppen.isEmpty()) {
                    GrauFlaeche {
                        Text(
                            if (vergangen) "Noch keine vergangenen Veranstaltungen." else "Gerade ist nichts geplant.",
                            style = Entwurf.body,
                            color = f.ink2,
                        )
                    }
                }
                // Wie im Entwurf: der Monat als Titel, darunter die Veranstaltungen offen auf Weiss.
                for (g in gruppen) {
                    Text(
                        g.titel,
                        style = Entwurf.schrift(21.sp, FontWeight.Bold),
                        color = f.ink,
                        modifier = Modifier.padding(top = 4.dp).semantics { heading() },
                    )
                    g.events.forEachIndexed { j, e ->
                        if (j > 0) Trennlinie(60.dp)
                        EventZeile(e, jetzt) { oeffne(e.id) }
                    }
                    Spacer(Modifier.height(18.dp))
                }
                Box(
                    Modifier
                        .padding(top = 6.dp)
                        .fillMaxWidth()
                        .heightIn(min = 50.dp)
                        .clip(CircleShape)
                        .background(f.chip)
                        .clickable(role = Role.Button, onClick = umschalten),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        if (vergangen) "Kommende Veranstaltungen" else "Vergangene Veranstaltungen",
                        style = Entwurf.headline,
                        color = f.blueInk,
                    )
                }
            }
        }
    }
}
