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

/** Konto -> App -> Ideen (TCM-103): die Liste mit Herzen; nur aus dem eigenen Konto. */
@Serializable
data object KontoIdeen

/** Konto „Familie“: das Konto einer anderen Person (Entscheidung 13.12.2026). */
@Serializable
data class KontoFamilie(val id: String, val nurAbrechnung: Boolean = false)

/** Dahinter dieselben Unterseiten wie beim eigenen Konto, mit dem Modell von KontoFamilie. */
@Serializable
data class KontoFamilieEinstellungen(val id: String)

@Serializable
data class KontoFamilieFormular(val id: String, val art: String)

@Serializable
data class KontoFamilieAbrechnung(val id: String)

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
        composable<KontoIdeen> { IdeenBildschirm(zurueck = { nav.popBackStack() }) }
        composable<KontoFamilie> {
            val ziel = it.toRoute<KontoFamilie>()
            // Wer nur zahlt, hat nur seine Abrechnung (wie im Web).
            val seite = if (ziel.nurAbrechnung) KontoSeite.ABRECHNUNG else KontoSeite.START
            KontoBildschirm(seite, familienWege(nav, ziel.id), familie = ziel.id)
        }
        composable<KontoFamilieEinstellungen> {
            val id = it.toRoute<KontoFamilieEinstellungen>().id
            val start = remember(it) { nav.getBackStackEntry<KontoFamilie>() }
            KontoBildschirm(KontoSeite.EINSTELLUNGEN, familienWege(nav, id), modellOwner = start, familie = id)
        }
        composable<KontoFamilieFormular> {
            val ziel = it.toRoute<KontoFamilieFormular>()
            val start = remember(it) { nav.getBackStackEntry<KontoFamilie>() }
            KontoBildschirm(KontoSeite.FORMULAR, familienWege(nav, ziel.id), modellOwner = start, formular = KontoBlatt.valueOf(ziel.art), familie = ziel.id)
        }
        composable<KontoFamilieAbrechnung> {
            val id = it.toRoute<KontoFamilieAbrechnung>().id
            val start = remember(it) { nav.getBackStackEntry<KontoFamilie>() }
            KontoBildschirm(KontoSeite.ABRECHNUNG, familienWege(nav, id), modellOwner = start, familie = id)
        }
        neuigkeiten<KontoNeuigkeiten>(nav)
    }
}

@Composable
private fun wege(nav: NavHostController): KontoWege {
    return KontoWege(
        zuEinstellungen = { nav.navigate(KontoEinstellungen) { launchSingleTop = true } },
        zuFormular = { nav.navigate(KontoFormular(it.name)) { launchSingleTop = true } },
        zuAbrechnung = { nav.navigate(KontoAbrechnung) { launchSingleTop = true } },
        zurueck = { nav.popBackStack() },
        zuMandat = { zuMandat(nav) },
        zuFamilie = { nav.navigate(KontoFamilie(it.id, it.nurAbrechnung)) { launchSingleTop = true } },
        zuIdeen = { nav.navigate(KontoIdeen) { launchSingleTop = true } },
    )
}

@Composable
private fun familienWege(nav: NavHostController, id: String): KontoWege {
    return KontoWege(
        zuEinstellungen = { nav.navigate(KontoFamilieEinstellungen(id)) { launchSingleTop = true } },
        zuFormular = { nav.navigate(KontoFamilieFormular(id, it.name)) { launchSingleTop = true } },
        zuAbrechnung = { nav.navigate(KontoFamilieAbrechnung(id)) { launchSingleTop = true } },
        zurueck = { nav.popBackStack() },
        zuMandat = { zuMandat(nav) },
    )
}

/** Immer das eigene Konto mit dem Modell von KontoStart: Fuer ein Kind zahlt das Mandat des Elternteils. */
private fun zuMandat(nav: NavHostController) = nav.navigate(KontoFormular(KontoBlatt.MANDAT.name)) { launchSingleTop = true }
