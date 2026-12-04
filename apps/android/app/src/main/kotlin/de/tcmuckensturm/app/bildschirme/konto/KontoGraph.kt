/*
 * Tab Konto: Navigationsgraph und Einstieg
 *
 * Vier Ziele: die Seite KontoBildschirm, dahinter "Persönlich und
 * Einstellungen" (KontoProfil) und die Posten (KontoAbrechnung) - beide mit
 * dem Modell von KontoStart -, und Mannschaft (MannschaftBildschirm). Die Formulare (Meine Daten,
 * Notfallkontakt, Einwilligungen, Mandat, Passwort, Kuendigung) sind Bottom
 * Sheets darueber, keine eigenen Ziele - wie die Blaetter in iOS und Expo.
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
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.bildschirme.verein.VereinZiel
import kotlinx.serialization.Serializable

/** Der Graph des Tabs (HauptTab.graph). */
@Serializable
data object KontoGraph

/** Der erste Bildschirm im Tab. */
@Serializable
data object KontoStart

/** Konto -> Profilzeile: Persönlich und Einstellungen. */
@Serializable
data object KontoProfil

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
        composable<KontoProfil> {
            val start = remember(it) { nav.getBackStackEntry<KontoStart>() }
            KontoBildschirm(KontoSeite.PROFIL, wege(nav), modellOwner = start)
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
    val zuVerein = LocalZuVerein.current
    return KontoWege(
        zuMannschaft = { nav.navigate(KontoMannschaft) { launchSingleTop = true } },
        zuProfil = { nav.navigate(KontoProfil) { launchSingleTop = true } },
        zuAbrechnung = { nav.navigate(KontoAbrechnung) { launchSingleTop = true } },
        zuArbeitsdienst = { zuVerein(VereinZiel.Arbeitsdienst) },
        zurueck = { nav.popBackStack() },
    )
}
