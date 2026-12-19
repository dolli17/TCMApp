/*
 * Wer bin ich?
 *
 * Portierung aus packages/core/src/ich.ts, wie Kern/Ich.swift der iOS-App.
 * public.ich() liefert Zugang und Grund, Rollen, volle Rechte, ob die Person
 * Mitglied ist und offene Schritte (Onboarding, Mandat). Ein Konto ist genau
 * eine Person: Jeder Aufruf handelt fuer die angemeldete Person (TCM-128).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement

data class IchKurz(val id: String, val vorname: String, val nachname: String)

/** Antwort von public.ich(). */
data class Ich(
    val zugang: Boolean = false,
    val grund: String? = null,
    val theke: Boolean = false,
    val person: IchKurz? = null,
    val rollen: List<String> = emptyList(),
    val volleRechte: Boolean = false,
    val mitglied: Boolean = false,
    val onboardingOffen: Boolean = false,
    val brauchtMandat: Boolean = false,
    val hatMandat: Boolean = false,
) {
    /** Platzrechte: Platzwart oder volle Rechte (hatPlatzRechte in rollen.ts). */
    val platzRechte: Boolean get() = IchLogik.hatPlatzRechte(rollen) || volleRechte
}

object IchLogik {
    /** Liest die Antwort von ich(). Wirft nie; Fehlendes bekommt die Vorgabe. */
    fun ichLesen(json: JsonElement?): Ich {
        val o = Leser.objekt(json)
        val p = Leser.objektOderNull(o["person"])
        return Ich(
            zugang = Leser.wahr(o["zugang"]),
            grund = Leser.textOderNull(o["grund"]),
            theke = Leser.wahr(o["theke"]),
            person = p?.let { IchKurz(Leser.text(it["id"]), Leser.text(it["vorname"]), Leser.text(it["nachname"])) },
            rollen = Leser.textListe(o["rollen"]),
            volleRechte = Leser.wahr(o["volle_rechte"]),
            mitglied = Leser.wahr(o["mitglied"]),
            onboardingOffen = Leser.wahr(o["onboarding_offen"]),
            brauchtMandat = Leser.wahr(o["braucht_mandat"]),
            hatMandat = Leser.wahr(o["hat_mandat"]),
        )
    }

    /** Vorstand, App Admin oder Platzwart (rollen.ts, hatPlatzRechte). */
    fun hatPlatzRechte(rollen: List<String>): Boolean = rollen.any { it in PLATZ_ROLLEN }

    /** Vorstand oder App Admin (rollen.ts, hatVolleRechte); fuer die eigene Person gilt volleRechte. */
    fun hatVolleRechte(rollen: List<String>): Boolean = rollen.any { it in VOLL_ROLLEN }

    private val VOLL_ROLLEN = setOf("vorstand", "app_admin")
    private val PLATZ_ROLLEN = setOf("vorstand", "app_admin", "platzwart")
}
