/*
 * Tab Verwaltung: Navigationsgraph, Einstieg und wer ihn sieht
 *
 * Den Tab gibt es nur mit Platzrechten (`ich().platz_rechte` bzw. `admin`),
 * wie VerwaltungZugang in der iOS-App. Das ist wie im Web nur die
 * Oberflaeche - die RPCs pruefen selbst. Start ist VerwaltungBildschirm;
 * Sperren und Serien sind Bottom Sheets darueber, keine eigenen Ziele. Mit
 * vollen Rechten fuehrt das Segment "Mitglieder" in eigene Ziele (TCM-134):
 * Alle Mitglieder, ein Mitglied, eine Forderung, Beitragsarten, Rechtstexte.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.bildschirme.nachrichten.neuigkeiten
import de.tcmuckensturm.app.bildschirme.nachrichten.VerwaltungNeuigkeiten
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import androidx.navigation.compose.navigation
import androidx.navigation.toRoute
import androidx.compose.runtime.remember
import de.tcmuckensturm.app.daten.Zugangsdaten
import io.github.jan.supabase.SupabaseClient
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.Serializable

/** Der Graph des Tabs (HauptTab.graph). */
@Serializable
data object VerwaltungGraph

/** Der erste Bildschirm im Tab. */
@Serializable
data object VerwaltungStart

/** Segment Mitglieder -> Alle Mitglieder (TCM-134). */
@Serializable
data object VerwaltungMitglieder

/** Ein Mitglied: Schluessel, Beitrag, Bank & Mandat, Forderungen. */
@Serializable
data class VerwaltungMitglied(val personId: String)

/** Eine Forderung mit Verlauf. */
@Serializable
data class VerwaltungForderung(val id: String)

/** Die Beitragsarten mit dem Anteil im Eintrittsjahr. */
@Serializable
data object VerwaltungBeitragsarten

/** Die Rechtstexte mit ihren Fassungen. */
@Serializable
data object VerwaltungRechtstexte

/** Eine Fassung eines Rechtstexts zum Lesen; das Modell gehoert der Seite Rechtstexte. */
@Serializable
data class VerwaltungRechtstext(val id: String)

fun NavGraphBuilder.verwaltungGraph(nav: NavHostController) {
    navigation<VerwaltungGraph>(startDestination = VerwaltungStart) {
        composable<VerwaltungStart> { VerwaltungBildschirm(wege(nav)) }
        composable<VerwaltungMitglieder> { MitgliederListeBildschirm(wege(nav)) }
        composable<VerwaltungMitglied> { MitgliedBildschirm(it.toRoute<VerwaltungMitglied>().personId, wege(nav)) }
        composable<VerwaltungForderung> { ForderungBildschirm(it.toRoute<VerwaltungForderung>().id, wege(nav)) }
        composable<VerwaltungBeitragsarten> { BeitragsartenBildschirm(wege(nav)) }
        composable<VerwaltungRechtstexte> { RechtstexteBildschirm(wege(nav)) }
        composable<VerwaltungRechtstext> {
            val liste = remember(it) { nav.getBackStackEntry<VerwaltungRechtstexte>() }
            RechtstextBildschirm(it.toRoute<VerwaltungRechtstext>().id, wege(nav), modellOwner = liste)
        }
        neuigkeiten<VerwaltungNeuigkeiten>(nav)
    }
}

private fun wege(nav: NavHostController) = VerwaltungWege(
    zuMitgliedern = { nav.navigate(VerwaltungMitglieder) { launchSingleTop = true } },
    zuMitglied = { nav.navigate(VerwaltungMitglied(it)) { launchSingleTop = true } },
    zuForderung = { nav.navigate(VerwaltungForderung(it)) { launchSingleTop = true } },
    zuBeitragsarten = { nav.navigate(VerwaltungBeitragsarten) { launchSingleTop = true } },
    zuRechtstexten = { nav.navigate(VerwaltungRechtstexte) { launchSingleTop = true } },
    zuRechtstext = { nav.navigate(VerwaltungRechtstext(it)) { launchSingleTop = true } },
    zurueck = { nav.popBackStack() },
)

/** Fragt beim Oeffnen der Tabs einmal ich(); ein Fehler zaehlt als "keine Rechte". */
@Composable
fun rememberVerwaltungSichtbar(client: SupabaseClient): Boolean {
    var sichtbar by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(client) {
        sichtbar = VerwaltungLogik.sichtbar(
            try {
                Zugangsdaten(client).ich()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            },
        )
    }
    return sichtbar
}
