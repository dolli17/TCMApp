/*
 * Die Seite Neuigkeiten in jedem Tab
 *
 * Wie in iOS oeffnet die Glocke die Neuigkeiten im Stapel des Tabs, in dem
 * sie steht; die Tab-Leiste bleibt dabei auf dem Tab. Jeder Graph haengt
 * deshalb seine eigene Route an (der Graph von Home hat `Nachrichten`).
 */

package de.tcmuckensturm.app.bildschirme.nachrichten

import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.bildschirme.verein.VereinZiel
import kotlinx.serialization.Serializable

@Serializable
data object PlaetzeNeuigkeiten

@Serializable
data object VereinNeuigkeiten

@Serializable
data object KontoNeuigkeiten

@Serializable
data object VerwaltungNeuigkeiten

/** Haengt die Seite Neuigkeiten unter der Route `T` an den Graphen eines Tabs. */
inline fun <reified T : Any> NavGraphBuilder.neuigkeiten(nav: NavHostController) {
    composable<T> {
        val zuVerein = LocalZuVerein.current
        NachrichtenBildschirm(
            zurueck = { nav.popBackStack() },
            zuVeranstaltung = { zuVerein(VereinZiel.Veranstaltung(it)) },
        )
    }
}
