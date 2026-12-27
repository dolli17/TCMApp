/*
 * Tab Konto: Navigationsgraph und Einstieg
 *
 * Die Seite KontoBildschirm, dahinter Einstellungen (KontoEinstellungen),
 * die Posten (KontoAbrechnung) und je Formular eine Seite (KontoFormular:
 * Meine Daten, Notfallkontakt, Tennis, Einwilligungen, Mandat, Passwort) -
 * alle mit dem Modell von KontoStart. Nur die Kuendigung bleibt ein Blatt, wie in der iOS-App.
 * Unter "App" die Ideen (KontoIdeen, eigenes Modell) und das Blatt "Fehler melden".
 */

package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.bildschirme.nachrichten.neuigkeiten
import de.tcmuckensturm.app.bildschirme.nachrichten.KontoNeuigkeiten
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import androidx.navigation.compose.navigation
import androidx.navigation.toRoute
import kotlinx.serialization.Serializable

/** Der Graph des Tabs (HauptTab.graph). */
@Serializable
data object KontoGraph

/** Der erste Bildschirm im Tab. */
@Serializable
data object KontoStart

/** Konto -> Einstellungen: Erscheinungsbild, Mitteilungen, Passwort. */
@Serializable
data object KontoEinstellungen

/** Konto -> ein Formular als eigene Seite; art ist der Name eines KontoBlatt. */
@Serializable
data class KontoFormular(val art: String)

/** Konto -> Abrechnung: die Posten im Einzelnen. */
@Serializable
data object KontoAbrechnung

/** Konto -> App -> Ideen (TCM-103): die Liste mit Herzen. */
@Serializable
data object KontoIdeen

fun NavGraphBuilder.kontoGraph(nav: NavHostController) {
    navigation<KontoGraph>(startDestination = KontoStart) {
        composable<KontoStart> { KontoBildschirm(KontoSeite.START, wege(nav)) }
        composable<KontoEinstellungen> {
            val start = remember(it) { nav.getBackStackEntry<KontoStart>() }
            KontoBildschirm(KontoSeite.EINSTELLUNGEN, wege(nav), modellOwner = start)
        }
        composable<KontoFormular> {
            val start = remember(it) { nav.getBackStackEntry<KontoStart>() }
            val art = KontoBlatt.valueOf(it.toRoute<KontoFormular>().art)
            // Nur das eigene Formular: Ein zweites Zurueck traefe sonst die Seite dahinter.
            val zurueck: () -> Unit = { if (nav.currentBackStackEntry?.id == it.id) nav.popBackStack() }
            KontoBildschirm(KontoSeite.FORMULAR, wege(nav, zurueck), modellOwner = start, formular = art)
        }
        composable<KontoAbrechnung> {
            val start = remember(it) { nav.getBackStackEntry<KontoStart>() }
            KontoBildschirm(KontoSeite.ABRECHNUNG, wege(nav), modellOwner = start)
        }
        composable<KontoIdeen> { IdeenBildschirm(zurueck = { nav.popBackStack() }) }
        neuigkeiten<KontoNeuigkeiten>(nav)
    }
}

@Composable
private fun wege(nav: NavHostController, zurueck: () -> Unit = { nav.popBackStack() }): KontoWege {
    return KontoWege(
        zuEinstellungen = { nav.navigate(KontoEinstellungen) { launchSingleTop = true } },
        zuFormular = { nav.navigate(KontoFormular(it.name)) { launchSingleTop = true } },
        zuAbrechnung = { nav.navigate(KontoAbrechnung) { launchSingleTop = true } },
        zurueck = zurueck,
        zuMandat = { nav.navigate(KontoFormular(KontoBlatt.MANDAT.name)) { launchSingleTop = true } },
        zuIdeen = { nav.navigate(KontoIdeen) { launchSingleTop = true } },
    )
}
