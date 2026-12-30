/*
 * Tab Verwaltung: Navigationsgraph, Einstieg und wer ihn sieht
 *
 * Den Tab gibt es nur mit Platzrechten (`ich().platz_rechte` bzw. `admin`),
 * wie VerwaltungZugang in der iOS-App. Das ist wie im Web nur die
 * Oberflaeche - die RPCs pruefen selbst. Start ist VerwaltungBildschirm;
 * Sperren und Serien sind Bottom Sheets darueber, keine eigenen Ziele.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.bildschirme.nachrichten.neuigkeiten
import de.tcmuckensturm.app.bildschirme.nachrichten.VerwaltungNeuigkeiten
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import androidx.navigation.compose.navigation
import de.tcmuckensturm.app.start.Sitzung
import kotlinx.serialization.Serializable

/** Der Graph des Tabs (HauptTab.graph). */
@Serializable
data object VerwaltungGraph

/** Der erste Bildschirm im Tab. */
@Serializable
data object VerwaltungStart

fun NavGraphBuilder.verwaltungGraph(nav: NavHostController) {
    navigation<VerwaltungGraph>(startDestination = VerwaltungStart) {
        composable<VerwaltungStart> { VerwaltungBildschirm() }
        neuigkeiten<VerwaltungNeuigkeiten>(nav)
    }
}

/** Nach der letzten Antwort von ich(). Fehlt sie oder steht nur der letzte Stand da (ohne Rollen), zaehlt das als "keine Rechte". */
@Composable
fun rememberVerwaltungSichtbar(sitzung: Sitzung): Boolean {
    val ich by sitzung.ich.collectAsState()
    return VerwaltungLogik.sichtbar(ich)
}
