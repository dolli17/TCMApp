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
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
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
    val client = LocalSitzung.current.client
    val zustand = LocalVereinZustand.current
    val context = LocalContext.current.applicationContext
    val modell = viewModel {
        VeranstaltungenModell(Vereinsdaten(client), zustand) { WidgetBruecke.veranstaltungenAblegen(context, it) }
    }
    // Zurueck aus dem Detail oder auf den Tab: still nachladen.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (modell.stand.events != null) modell.laden(Ladeart.STILL)
    }
    var vergangen by rememberSaveable { mutableStateOf(false) }
    VeranstaltungenSeite(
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
fun VeranstaltungenSeite(
    stand: VeranstaltungenStand,
    jetzt: Instant,
    vergangen: Boolean,
    kopf: @Composable () -> Unit,
    nachladen: () -> Unit,
    umschalten: () -> Unit,
    oeffne: (String) -> Unit,
) {
    val f = TcmTheme.farben
    // Arbeitsdienste haben ihren eigenen Reiter.
    val liste = VereinLogik.ohneArbeitsdienst(stand.events.orEmpty())
    val gruppen = Veranstaltungen.eventMonatsGruppen(liste, jetzt, vergangen)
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
            stand.fehler?.let {
                Box(Modifier.padding(top = Abstand.gruppe)) { FehlerGruppe(it, stand.aktualisiert, nachladen) }
            }
            if (stand.laedt && stand.events == null) {
                Ladekreis()
            } else if (stand.events != null) {
                if (gruppen.isEmpty()) {
                    if (vergangen) GruppenKopf("Vergangene Veranstaltungen") else Spacer(Modifier.height(Abstand.gruppe))
                    Gruppe {
                        GruppenZeile(
                            if (vergangen) "Noch keine vergangenen Veranstaltungen." else "Gerade ist nichts geplant.",
                            titelFarbe = f.muted,
                            erste = true,
                        )
                    }
                }
                gruppen.forEachIndexed { i, g ->
                    GruppenKopf(if (i == 0 && vergangen) "Vergangene Veranstaltungen · ${g.titel}" else g.titel)
                    Gruppe {
                        g.events.forEachIndexed { j, e -> EventZeile(e, jetzt, erste = j == 0) { oeffne(e.id) } }
                    }
                }
                Gruppe(Modifier.padding(top = Abstand.gruppe)) {
                    GruppenZeile(
                        if (vergangen) "Kommende Veranstaltungen" else "Vergangene Veranstaltungen",
                        titelFarbe = f.blueInk,
                        erste = true,
                        aktion = umschalten,
                    )
                }
            }
        }
    }
}
