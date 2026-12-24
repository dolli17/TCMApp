/*
 * Die zwei Sichten des Tabs Plaetze (wie PlaetzeZustand in PlaetzeBildschirm.swift)
 *
 * Oben unter dem Titel steht der Umschalter "Belegung | Meine & offene
 * Spiele". Die Sicht liegt hier und nicht im Bildschirm: HauptTabs haelt sie,
 * damit Home ueber LocalZuPlaetze gezielt in eine Sicht fuehrt ("Meine
 * Spiele", "Mitspielen").
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/** Die zwei Sichten (Bereichsreiter.tsx). */
enum class PlaetzeSicht(val label: String) {
    BELEGUNG("Belegung"),
    SPIELE("Meine & offene Spiele"),
}

/** Start kann auch nur den nächsten buchbaren Tag anfordern. */
data class Platzwunsch(val tag: String, val platzId: String? = null, val minute: Int? = null, val sperreId: String? = null)

/** Wohin ein Sprung in den Tab fuehrt. */
sealed interface PlaetzeZiel {
    data object Belegung : PlaetzeZiel

    /** `offeneZuerst`: wer ueber "Mitspielen" kommt, sucht die offenen Spiele (U75). */
    data class Spiele(val offeneZuerst: Boolean, val spiel: String? = null) : PlaetzeZiel
    data class Plan(val wunsch: Platzwunsch) : PlaetzeZiel
}

class PlaetzeZustand {
    var sicht by mutableStateOf(PlaetzeSicht.BELEGUNG)

    /** Die offenen Spiele oben (U75). */
    var offeneZuerst by mutableStateOf(false)
    var spiel by mutableStateOf<String?>(null)
    var wunsch by mutableStateOf<Platzwunsch?>(null)

    fun oeffne(ziel: PlaetzeZiel) {
        wunsch = null
        spiel = null
        when (ziel) {
            PlaetzeZiel.Belegung -> sicht = PlaetzeSicht.BELEGUNG
            is PlaetzeZiel.Plan -> {
                wunsch = ziel.wunsch
                sicht = PlaetzeSicht.BELEGUNG
            }
            is PlaetzeZiel.Spiele -> {
                spiel = ziel.spiel
                offeneZuerst = ziel.offeneZuerst
                sicht = PlaetzeSicht.SPIELE
            }
        }
    }

    /** Per Umschalter: die Spiele wieder in der gewohnten Reihenfolge. */
    fun wechsle(neu: PlaetzeSicht) {
        wunsch = null
        spiel = null
        if (neu == PlaetzeSicht.SPIELE) offeneZuerst = false
        sicht = neu
    }
}

/** Der Zustand des Tabs; ohne HauptTabs (Vorschau, Bildschirmfotos) ein eigener. */
val LocalPlaetzeZustand = staticCompositionLocalOf { PlaetzeZustand() }

/** Springt in den Tab Plaetze und dort in die Sicht des Ziels. */
val LocalZuPlaetze = staticCompositionLocalOf<(PlaetzeZiel) -> Unit> { {} }
