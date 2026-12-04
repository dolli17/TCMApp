/*
 * Tab Konto: Navigationsgraph und Einstieg
 *
 * Die Seite KontoBildschirm, dahinter Einstellungen (KontoEinstellungen),
 * die Posten (KontoAbrechnung) und je Formular eine Seite (KontoFormular:
 * Meine Daten, Notfallkontakt, Tennis, Einwilligungen, Mandat, Passwort) -
 * alle mit dem Modell von KontoStart -, dazu Mannschaft (MannschaftBildschirm).
 * Nur die Kuendigung bleibt ein Blatt, wie in der iOS-App.
 */

package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.bildschirme.nachrichten.neuigkeiten
import de.tcmuckensturm.app.bildschirme.nachrichten.KontoNeuigkeiten
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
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

/** Konto -> Mannschaft: Kader, Einladungen, MF-Funktionen. */
@Serializable
data object KontoMannschaft

/**
 * Oeffnet von ueberall den Bildschirm Mannschaft (Tab Konto) - fuer die
 * Glocke und die Neuigkeiten; HauptTabs stellt es bereit. null in Tests.
 */
val LocalZuMannschaft = staticCompositionLocalOf<(() -> Unit)?> { null }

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
            KontoBildschirm(KontoSeite.FORMULAR, wege(nav), modellOwner = start, formular = art)
        }
        composable<KontoAbrechnung> {
            val start = remember(it) { nav.getBackStackEntry<KontoStart>() }
            KontoBildschirm(KontoSeite.ABRECHNUNG, wege(nav), modellOwner = start)
        }
        composable<KontoMannschaft> { MannschaftBildschirm(zurueck = { nav.popBackStack() }) }
        neuigkeiten<KontoNeuigkeiten>(nav)
    }
}

@Composable
private fun wege(nav: NavHostController): KontoWege {
    return KontoWege(
        zuMannschaft = { nav.navigate(KontoMannschaft) { launchSingleTop = true } },
        zuEinstellungen = { nav.navigate(KontoEinstellungen) { launchSingleTop = true } },
        zuFormular = { nav.navigate(KontoFormular(it.name)) { launchSingleTop = true } },
        zuAbrechnung = { nav.navigate(KontoAbrechnung) { launchSingleTop = true } },
        zurueck = { nav.popBackStack() },
    )
}
