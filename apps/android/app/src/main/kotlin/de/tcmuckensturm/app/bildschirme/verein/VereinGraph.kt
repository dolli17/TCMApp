/*
 * Tab Verein: Navigationsgraph und Einstieg (apps/mobile/app/(tabs)/verein/)
 *
 * Wie Bildschirme/Verein/VereinBildschirm.swift der iOS-App: drei Reiter,
 * Getraenke, Veranstaltungen und Arbeitsdienst, unter dem grossen Kopf mit
 * dem Segment; darueber gestapelt eine Veranstaltung im Detail
 * (VeranstaltungZiel) oder "Zuletzt" hinter "Dein Monat" (GetraenkeZuletzt),
 * mit Zurueck-Geste zur Liste. Der Tab oeffnet auf dem zuletzt gewaehlten Reiter
 * (VereinZustand), beim ersten Mal auf den Getraenken.
 *
 * Andere Tabs fasst diese Datei nicht an; Spruenge dorthin gehen ueber
 * LocalZuTab, Spruenge hierher ueber LocalZuVerein (VereinZustand.kt).
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import de.tcmuckensturm.app.bildschirme.nachrichten.neuigkeiten
import de.tcmuckensturm.app.bildschirme.nachrichten.VereinNeuigkeiten
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import androidx.navigation.compose.navigation
import androidx.navigation.toRoute
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import kotlinx.serialization.Serializable

/** Der Graph des Tabs (HauptTab.graph). */
@Serializable
data object VereinGraph

/** Der erste Bildschirm im Tab: die beiden Reiter. */
@Serializable
data object VereinStart

/** Die Entnahmen des Monats hinter "Dein Monat". */
@Serializable
data object GetraenkeZuletzt

/** Eine Veranstaltung im Detail. */
@Serializable
data class VeranstaltungZiel(val id: String)

fun NavGraphBuilder.vereinGraph(nav: NavHostController) {
    navigation<VereinGraph>(startDestination = VereinStart) {
        composable<VereinStart> {
            VereinBildschirm(
                oeffne = { id -> nav.navigate(VeranstaltungZiel(id)) },
                zuletzt = { nav.navigate(GetraenkeZuletzt) { launchSingleTop = true } },
            )
        }
        composable<GetraenkeZuletzt> {
            // Dasselbe Modell wie der Reiter: Korb, Meldung und Hervorhebung bleiben eins.
            val start = remember(it) { nav.getBackStackEntry<VereinStart>() }
            ZuletztAnsicht(getraenkeModell(start), zurueck = { nav.popBackStack() })
        }
        composable<VeranstaltungZiel> { eintrag ->
            VeranstaltungBildschirm(id = eintrag.toRoute<VeranstaltungZiel>().id, zurueck = { nav.popBackStack() })
        }
        neuigkeiten<VereinNeuigkeiten>(nav)
    }
}

@Composable
fun VereinBildschirm(oeffne: (String) -> Unit, zuletzt: () -> Unit) {
    val zustand = LocalVereinZustand.current
    val kopf: @Composable () -> Unit = {
        VereinKopf(zustand.reiter, zustand.name, zustand::wechsle) {
            Glocke()
        }
        VereinFuer(zustand.handeln, Modifier.padding(top = 12.dp), waehlen = zustand::waehlen)
    }
    val gewaehlt by zustand.handeln.gewaehlt.collectAsState()
    CompositionLocalProvider(LocalFuerName provides gewaehlt.let { zustand.handeln.fuerAndere?.vorname }) {
        when (zustand.reiter) {
            VereinReiter.GETRAENKE -> GetraenkeAnsicht(kopf, zuletzt)
            VereinReiter.VERANSTALTUNGEN -> VeranstaltungenAnsicht(kopf, oeffne)
            VereinReiter.ARBEITSDIENST -> ArbeitsdienstAnsicht(kopf, oeffne)
        }
    }
}
