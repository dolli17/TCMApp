/*
 * Verwaltung -> Alle Mitglieder (TCM-134)
 *
 * Suchfeld und Liste aus personen_uebersicht: ohne Suchtext die Mitglieder,
 * mit Suchtext alle (auch Ausgetretene, denn Hinweise zum Pfand betreffen
 * auch sie). Die Suche wartet kurz, und nur die Antwort auf die neueste
 * Eingabe zaehlt (MitgliederSucheModell). Zeile: Name und Mitgliedsnummer.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.Mitgliederdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme

@Composable
fun MitgliederListeBildschirm(wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { MitgliederSucheModell(Mitgliederdaten(sitzung.client)) }
    LaunchedEffect(Unit) { m.erscheinen() }
    MitgliederListe(m, wege, glocke = { Glocke() })
}

@Composable
fun MitgliederListe(m: MitgliederSucheModell, wege: VerwaltungWege, glocke: @Composable () -> Unit = {}) {
    val f = TcmTheme.farben
    val personen = m.personen
    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding()) {
        TennisAktualisieren(laeuft = m.aktualisiert, aktualisieren = m::vonHand, modifier = Modifier.weight(1f).fillMaxWidth()) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = Entwurf.rand)
                    .padding(top = 8.dp, bottom = 28.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ZurueckVerweis("Verwaltung", wege.zurueck)
                    SeitenKopf("Alle Mitglieder", rechts = { glocke() })
                }
                SuchFeld("Name oder E-Mail", m.suche, m::suchen, bedienName = "Mitglieder suchen")
                m.fehler?.let { FehlerKarte(it, laeuft = m.sucht, erneut = m::vonHand) }
                when {
                    personen == null && m.sucht -> Ladekreis()
                    personen == null -> {}
                    personen.isEmpty() -> LeerKarte(Symbol.personen2, if (m.suche.isBlank()) "Noch keine Mitglieder." else "Niemand gefunden.")
                    else -> {
                        KleinKopf(if (m.suche.isBlank()) "Mitglieder" else "Gefunden", zusatz = "${personen.size}")
                        Karte {
                            personen.forEachIndexed { i, p ->
                                if (i > 0) Trennlinie(14.dp)
                                KartenZeile(
                                    titel = p.name,
                                    unterzeile = p.nummer?.let { "Nr. $it" },
                                    marke = MitgliederLogik.personStand(p.stand),
                                    aktionLabel = "Mitglied öffnen",
                                ) { wege.zuMitglied(p.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}
