/*
 * Wer bin ich, und fuer wen handle ich?
 *
 * Portierung aus packages/core/src/ich.ts, wie Kern/Ich.swift der iOS-App.
 * public.ich() liefert Zugang und Grund, Rollen, volle Rechte, ob die Person
 * Mitglied ist und die Personen im Umschalter. Die Datenbank liest aus dem
 * Kopf x-tcm-person, fuer wen gehandelt wird; erlaubt sind die eigene Person
 * und Personen mit art = vertretung. Fuer art = zahler darf man nicht
 * handeln, man sieht nur ihre Abrechnung (abrechnungKopf: mein_beitrag,
 * meine_forderungen). Gepruefte Faelle: packages/core/golden/umschalter.json.
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Eine Person im Umschalter. Unbekannte Werte von art bleiben als Text stehen. */
data class IchPerson(
    val id: String,
    val vorname: String,
    val nachname: String,
    val minderjaehrig: Boolean = false,
    val mitglied: Boolean = false,
    /** "selbst", "vertretung" oder "zahler" */
    val art: String,
    val onboardingOffen: Boolean = false,
)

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
    val personen: List<IchPerson> = emptyList(),
) {
    /** Platzrechte: Platzwart oder volle Rechte (hatPlatzRechte in rollen.ts). */
    val platzRechte: Boolean get() = IchLogik.hatPlatzRechte(rollen) || volleRechte
}

object IchLogik {
    /** Name des Kopfs, aus dem die Datenbank liest, fuer wen gehandelt wird. */
    const val HANDELN_KOPF = "x-tcm-person"

    private fun personLesen(o: JsonObject) = IchPerson(
        id = Leser.text(o["id"]),
        vorname = Leser.text(o["vorname"]),
        nachname = Leser.text(o["nachname"]),
        minderjaehrig = Leser.wahr(o["minderjaehrig"]),
        mitglied = Leser.wahr(o["mitglied"]),
        art = Leser.text(o["art"]),
        onboardingOffen = Leser.wahr(o["onboarding_offen"]),
    )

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
            personen = Leser.objektListe(o["personen"], ::personLesen),
        )
    }

    /** Vorstand, App Admin oder Platzwart (rollen.ts, hatPlatzRechte). */
    fun hatPlatzRechte(rollen: List<String>): Boolean = rollen.any { it in PLATZ_ROLLEN }

    /** Vorstand oder App Admin (rollen.ts, hatVolleRechte); fuer die eigene Person gilt volleRechte. */
    fun hatVolleRechte(rollen: List<String>): Boolean = rollen.any { it in VOLL_ROLLEN }

    private val VOLL_ROLLEN = setOf("vorstand", "app_admin")
    private val PLATZ_ROLLEN = setOf("vorstand", "app_admin", "platzwart")

    private fun eigenePerson(ich: Ich): IchPerson? {
        val id = ich.person?.id ?: return null
        return ich.personen.firstOrNull { it.id == id && it.art == "selbst" } ?: ich.personen.firstOrNull { it.id == id }
    }

    /** Fuer wen die Person handeln kann: sie selbst zuerst, dann die Vertretenen. */
    fun handelbarePersonen(ich: Ich): List<IchPerson> {
        val selbst = eigenePerson(ich) ?: return emptyList()
        return listOf(selbst) + ich.personen.filter { it.art == "vertretung" && it.id != selbst.id }
    }

    /** Die Vertretenen ohne die eigene Person (art = vertretung); nie Personen mit art = zahler. */
    fun vertretenePersonen(ich: Ich): List<IchPerson> = handelbarePersonen(ich).drop(1)

    /** Personen, deren Abrechnung man als Zahler sieht, ohne fuer sie zu handeln. */
    fun zahlerPersonen(ich: Ich): List<IchPerson> = ich.personen.filter { it.art == "zahler" }

    /** Eigene Person, Vertretene, dann Zahler-Personen; jede nur einmal. */
    fun abrechnungsPersonen(ich: Ich): List<IchPerson> {
        val handelbar = handelbarePersonen(ich)
        if (handelbar.isEmpty()) return emptyList()
        val gesehen = handelbar.map { it.id }.toMutableSet()
        return handelbar + zahlerPersonen(ich).filter { gesehen.add(it.id) }
    }

    /** Die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene. Nie eine fremde. */
    fun gewaehltePerson(ich: Ich, personId: String?): IchPerson? {
        val erlaubt = handelbarePersonen(ich)
        return erlaubt.firstOrNull { it.id == personId } ?: erlaubt.firstOrNull()
    }

    /** Kopfzeilen fuer Aufrufe, die fuer die gewaehlte Person handeln; leer fuer die eigene. */
    fun handelnKopf(ich: Ich, personId: String?): Map<String, String> {
        val selbst = eigenePerson(ich)
        val gewaehlt = handelbarePersonen(ich).firstOrNull { it.id == personId }
        if (gewaehlt == null || selbst == null || gewaehlt.id == selbst.id) return emptyMap()
        return mapOf(HANDELN_KOPF to gewaehlt.id)
    }

    /** Kopfzeilen fuer mein_beitrag und meine_forderungen (auch Zahler-Personen). */
    fun abrechnungKopf(ich: Ich, personId: String?): Map<String, String> {
        val selbst = eigenePerson(ich)
        val gewaehlt = abrechnungsPersonen(ich).firstOrNull { it.id == personId }
        if (gewaehlt == null || selbst == null || gewaehlt.id == selbst.id) return emptyMap()
        return mapOf(HANDELN_KOPF to gewaehlt.id)
    }

    /** "Vorname Nachname", bei der eigenen Person "Ich (Vorname)". */
    fun umschalterText(ich: Ich, person: IchPerson): String {
        if (ich.person != null && person.id == ich.person.id) return "Ich (${person.vorname})"
        return "${person.vorname} ${person.nachname}".trim()
    }

    /** Gibt es mehr als die eigene Person? Dann zeigt das Konto den Umschalter. */
    fun zeigtUmschalter(ich: Ich): Boolean = handelbarePersonen(ich).size > 1
}
