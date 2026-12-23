/*
 * Neuigkeiten (app/nachrichten.tsx)
 *
 * Wie NachrichtenBildschirm.swift der iOS-App. Zwei Dinge sind anders als in
 * einer gewoehnlichen Liste: Gelesen markiert wird erst beim Oeffnen dieses
 * Bildschirms, und der ungelesene Zustand bleibt beim ersten Anzeigen
 * sichtbar - erst anzeigen, dann abhaken. Beim Herunterziehen unterbleibt
 * das Abhaken ganz. Der Schalter ändert nur die Hervorhebung.
 */

package de.tcmuckensturm.app.bildschirme.nachrichten

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** Was der Bildschirm gerade zeigt. */
data class NachrichtenZustand(
    val nachrichten: List<Benachrichtigung>? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    val ausgeblendet: Boolean = false,
)

@Composable
fun NachrichtenBildschirm(zurueck: () -> Unit, zuVeranstaltung: (String) -> Unit) {
    val daten = Startdaten(LocalSitzung.current.client)
    val scope = rememberCoroutineScope()
    var zustand by remember { mutableStateOf(NachrichtenZustand()) }
    var schonAbgehakt by rememberSaveable { mutableStateOf(false) }

    suspend fun laden(nachladen: Boolean) {
        if (nachladen) zustand = zustand.copy(aktualisiert = true)
        zustand = try {
            val liste = daten.benachrichtigungen()
            if (!schonAbgehakt && liste.any { it.gelesenAm == null }) {
                schonAbgehakt = true
                // Ohne Warten: die Liste soll sofort stehen, das Abhaken darf nachlaufen.
                scope.launch {
                    try {
                        daten.markiereGelesen()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        // Beim naechsten Oeffnen wieder
                    }
                }
            }
            zustand.copy(nachrichten = liste, fehler = null, ausgeblendet = false)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            zustand.copy(fehler = Meldung.aus(e).text)
        }.copy(laedt = false, aktualisiert = false)
    }

    LaunchedEffect(Unit) { laden(nachladen = false) }

    NachrichtenInhalt(
        zustand = zustand,
        zurueck = zurueck,
        nachladen = { scope.launch { laden(nachladen = true) } },
        umschalten = { zustand = zustand.copy(ausgeblendet = !zustand.ausgeblendet) },
        zuVeranstaltung = zuVeranstaltung,
    )
}

@Composable
fun NachrichtenInhalt(
    zustand: NachrichtenZustand,
    zurueck: () -> Unit,
    nachladen: () -> Unit,
    umschalten: () -> Unit,
    zuVeranstaltung: (String) -> Unit,
    jetzt: Instant = Instant.now(),
) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .fillMaxSize()
            .background(f.bg)
            .statusBarsPadding(),
    ) {
        ZurueckKopf("Neuigkeiten", aktion = zurueck)
        TennisAktualisieren(zustand.aktualisiert, nachladen, Modifier.fillMaxSize()) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(bottom = 28.dp),
            ) {
                if (zustand.laedt) {
                    NachrichtenLaedt()
                } else {
                    zustand.fehler?.let {
                        Box(Modifier.padding(start = 16.dp, end = 16.dp, top = 18.dp)) {
                            FehlerKarte(it, zustand.aktualisiert, nachladen)
                        }
                    }
                    zustand.nachrichten?.let {
                        val neu = it.count { n -> n.gelesenAm == null }
                        if (neu > 0) {
                            Text(
                                "$neu neu seit dem letzten Besuch",
                                style = Entwurf.schrift(16.sp, FontWeight.SemiBold),
                                color = f.ink,
                                modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 12.dp),
                            )
                            Text(
                                if (zustand.ausgeblendet) "Markierungen zeigen" else "Markierungen ausblenden",
                                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                                color = f.blueInk,
                                modifier = Modifier
                                    .padding(horizontal = 12.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable(role = Role.Button, onClick = umschalten)
                                    .padding(horizontal = 8.dp, vertical = 14.dp),
                            )
                        }
                        NachrichtenListe(it, zustand.ausgeblendet, jetzt, zuVeranstaltung)
                    }
                }
            }
        }
    }
}

/** Ladezustand wie im Entwurf: graue Kreise und Balken in der Form der Zeilen. */
@Composable
private fun NachrichtenLaedt() {
    val grau = TcmTheme.farben.chip
    Column(Modifier.semantics(mergeDescendants = true) { contentDescription = "Wird geladen" }) {
        Box(
            Modifier
                .padding(start = 20.dp, top = 18.dp, bottom = 6.dp)
                .size(60.dp, 12.dp)
                .background(grau, RoundedCornerShape(4.dp)),
        )
        repeat(5) {
            Row(Modifier.padding(horizontal = 20.dp, vertical = 14.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.size(42.dp).background(grau, CircleShape))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.fillMaxWidth(0.6f).height(16.dp).background(grau, RoundedCornerShape(6.dp)))
                    Box(Modifier.fillMaxWidth(0.9f).height(14.dp).background(grau, RoundedCornerShape(6.dp)))
                    Box(Modifier.fillMaxWidth(0.7f).height(14.dp).background(grau, RoundedCornerShape(6.dp)))
                }
            }
        }
    }
}
