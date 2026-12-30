/*
 * Die Benachrichtigungsglocke (Glocke.tsx)
 *
 * Wie Glocke.swift der iOS-App: rund, 44 dp, im grossen Kopf neben dem
 * Avatar. Der Zaehler wird bei jedem Erscheinen neu geholt, sonst bliebe die
 * rote Marke stehen, nachdem die Nachrichten gelesen wurden. Ein Fehler beim
 * Zaehlen zaehlt als 0.
 *
 * Ein Tippen oeffnet die Neuigkeiten als eigene Seite im Stapel des Tabs
 * (Entwurf "hell und luftig"); die Seite markiert sie gelesen, die
 * Hervorhebung laesst sich danach unabhaengig vom Lesestatus umschalten.
 */

package de.tcmuckensturm.app.bildschirme.nachrichten

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.druckbild
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.mitbewegt
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Schrift
import kotlinx.coroutines.flow.first

/**
 * Oeffnet die Neuigkeiten als Seite im Stapel des Tabs, in dem die Glocke
 * steht (HauptTabs gibt das vor). Ohne Tabs (Vorschau) tut es nichts.
 */
val LocalZuNeuigkeiten = staticCompositionLocalOf<() -> Unit> { {} }

@Composable
fun Glocke() {
    val sitzung = LocalSitzung.current
    val zuNeuigkeiten = LocalZuNeuigkeiten.current
    var ungelesen by remember { mutableIntStateOf(0) }

    // Bei jedem Erscheinen neu zaehlen, auch zurueck aus den Neuigkeiten: die Zahl ist dann 0.
    LaunchedEffect(Unit) {
        // Beim Start steht sie schon da, bevor die Sitzung gilt.
        sitzung.gilt.first()
        ungelesen = Startdaten(sitzung.client).ungelesen()
    }

    GlockeKnopf(ungelesen, zuNeuigkeiten)
}

/** Der runde Knopf mit der blauen Zahl. */
@Composable
fun GlockeKnopf(ungelesen: Int, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val druck = rememberKnopfdruck(haptik = false)
    Box(
        Modifier
            .size(44.dp)
            .druckbar(druck, aktion = aktion)
            .clearAndSetSemantics {
                contentDescription = HomeLogik.glockenLabel(ungelesen)
                role = Role.Button
            }
            // Kreis und Zahl tauchen zusammen ein; nur der Kreis schneidet ab, die Zahl steht ueber.
            .mitbewegt(druck, klein = true),
    ) {
        // Wie im Entwurf: grauer Kreis, oben rechts die Zahl blau mit weissem Ring.
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(f.chip).druckbild(druck, CircleShape, f.chip),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Symbol.glocke, contentDescription = null, tint = f.ink, modifier = Modifier.size(22.dp))
        }
        if (ungelesen > 0) {
            Box(
                Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 2.dp, y = (-1).dp)
                    .border(2.dp, f.bg, Kapsel)
                    .padding(2.dp)
                    .defaultMinSize(minWidth = 18.dp, minHeight = 18.dp)
                    .clip(Kapsel)
                    .background(f.blue)
                    .padding(horizontal = 5.dp),
                contentAlignment = Alignment.Center,
            ) {
                GedeckelteSchrift {
                    Text(
                        HomeLogik.glockenZahl(ungelesen),
                        style = TcmSchrift.text(Schrift.gewichtFett, 11.sp),
                        color = f.onBrand,
                    )
                }
            }
        }
    }
}
