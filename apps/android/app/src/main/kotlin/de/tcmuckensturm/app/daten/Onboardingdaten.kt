/*
 * Was der Onboarding-Assistent von Supabase liest und schreibt
 *
 * Wie Daten/Onboardingdaten.swift der iOS-App und apps/web/src/app/onboarding:
 * Welche Schritte es gibt, was Pflicht und was erledigt ist, sagt
 * mein_onboarding(). Die Werte der Formulare kommen aus mein_profil,
 * meine_zustimmungen und meine_merkmale. Gespeichert wird je Schritt:
 * onboarding_stammdaten_speichern, rechtstexte_zustimmen, person_aendern
 * (Notfallkontakt, Tennis), mandat_erteilen, merkmal_setzen/entfernen,
 * onboarding_abschliessen. Die Datenbank prueft
 * alles selbst; vorher prueft die App nur memberProfileSchema
 * (kern/Profil.kt), damit der Satz am Feld steht.
 *
 * meine_zustimmungen steht seit Teil 21 (S13) in app-api.json.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.MeinOnboarding
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Onboarding
import de.tcmuckensturm.kern.OnboardingSchritt
import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Profil
import io.github.jan.supabase.SupabaseClient
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// ---- Modell -----------------------------------------------------------------

/** Eine Zeile aus meine_zustimmungen. */
@Serializable
data class Zustimmung(
    val code: String,
    val titel: String? = null,
    val fassung: Int? = null,
    val offen: Boolean = true,
)

/** Eine Einwilligung (Merkmal ja/nein) fuer den Schritt Einwilligungen. */
data class Einwilligung(val code: String, val name: String, val beschreibung: String?, val gesetzt: Boolean, val darfIch: Boolean)

/** Alles, was der Assistent zeigt, in einem Zug gelesen. */
data class OnboardingZustand(
    val onboarding: MeinOnboarding,
    val profil: MeinProfil,
    val dokumente: List<Zustimmung> = emptyList(),
    val merkmale: List<Einwilligung> = emptyList(),
    /** Die Werte des Merkmals mailbenachrichtigung; leer, wenn es das Merkmal nicht gibt. */
    val mailOptionen: List<MerkmalZeile.Option> = emptyList(),
) {
    val abgeschlossenAm: String? get() = onboarding.abgeschlossenAm

    /** Die Schritte der Datenbank, die die App kennt, in ihrer Reihenfolge. */
    val schritte: List<OnboardingSchritt> get() = onboarding.schritte.filter { it.key != null }

    fun schritt(key: OnboardingSchrittKey): OnboardingSchritt? = schritte.firstOrNull { it.key == key }

    fun erledigt(key: OnboardingSchrittKey): Boolean = schritt(key)?.erledigt == true

    val naechsterPflichtschritt: OnboardingSchrittKey?
        get() = schritte.firstOrNull { it.pflicht && !it.erledigt && it.key !in NACH_ABSCHLUSS }?.key

    val mandat: MandatVorschau? get() = onboarding.mandatVorschau

    /** Gewaehlte Mail-Vorliebe; ohne Wahl gilt in der Datenbank "wichtige". */
    val mail: String? get() = onboarding.mailbenachrichtigung

    companion object {
        /** Erst nach dem Abschluss, freiwillig (NACH_ABSCHLUSS im Web). */
        val NACH_ABSCHLUSS = setOf(OnboardingSchrittKey.EINWILLIGUNGEN, OnboardingSchrittKey.TENNIS, OnboardingSchrittKey.EINSTELLUNGEN)

        /** Code des Merkmals fuer die E-Mail-Benachrichtigungen. */
        const val MAIL_MERKMAL = "mailbenachrichtigung"
    }
}

/** Ergebnis von onboarding_abschliessen; fehlt noch etwas, nennt die Meldung es. */
data class Abschluss(val ergebnis: Ergebnis)

// ---- Laden und Speichern ----------------------------------------------------

class Onboardingdaten(client: SupabaseClient) {
    private val rpc = Rpc(client)
    private val konto = Kontodaten(client)

    private suspend fun schreiben(erfolg: String, name: String, parameter: JsonObject = JsonObject(emptyMap())): Ergebnis =
        ergebnis(erfolg, rpc.schreibenGeprueft(name, parameter))

    private fun ergebnis(erfolg: String, e: Schreibergebnis<*>): Ergebnis = when (e) {
        is Schreibergebnis.Ok -> Ergebnis.erfolg(erfolg)
        is Schreibergebnis.Fehler -> Ergebnis.fehler(e.meldung, ohneAntwort = e.ohneAntwort)
    }

    /** Eine Seite von davor ist weder ein Objekt noch null: Sie hiesse sonst "keine Person" oder leere Stammdaten. */
    private suspend fun objekt(name: String): JsonElement =
        rpc.wert<JsonElement>(name).also { rpc.dekodiert(name) { require(it is JsonObject || it is JsonNull) } }

    /** Alles fuer den Assistenten in einem Zug; null ohne Person (Thekengeraet). Wirft eine Meldung. */
    suspend fun laden(): OnboardingZustand? = coroutineScope {
        val profil = async { Profil.meinProfilLesen(objekt("mein_profil")) }
        val zustimmungen = async { rpc.liste<Zustimmung>("meine_zustimmungen") }
        val merkmale = async { konto.merkmale() }
        val onboarding = Onboarding.meinOnboardingLesen(objekt("mein_onboarding"))
        if (onboarding.personId.isEmpty()) {
            profil.cancel(); zustimmungen.cancel(); merkmale.cancel()
            return@coroutineScope null
        }
        val zeilen = merkmale.await()
        val einwilligungen = zeilen
            .filter { it.einwilligung == true && it.wertart == "ja_nein" }
            .associateBy { it.code }
            .values
            .map { Einwilligung(it.code, it.name ?: it.code, it.beschreibung, it.gesetztAm != null, it.darfIch == true) }
        OnboardingZustand(
            onboarding = onboarding,
            profil = profil.await(),
            dokumente = zustimmungen.await(),
            merkmale = einwilligungen,
            mailOptionen = zeilen.firstOrNull { it.code == OnboardingZustand.MAIL_MERKMAL }?.optionen.orEmpty(),
        )
    }

    /**
     * Stammdaten speichern und bestaetigen (onboarding_stammdaten_speichern).
     * Auch unveraendert geht der Aufruf raus: er setzt den Schritt erledigt.
     * `werte` mit den Feldnamen der Datenbank, das Geburtsdatum als JJJJ-MM-TT.
     */
    suspend fun speichereStammdaten(werte: Map<String, String>): Ergebnis {
        Profil.pruefen(werte)?.let { return Ergebnis.fehler(it.meldung, it.feld) }
        val daten = JsonObject(
            werte.mapValues { (_, v) -> v.trim().takeIf { it.isNotEmpty() }?.let(::JsonPrimitive) ?: JsonNull },
        )
        return schreiben("Deine Daten sind gespeichert.", "onboarding_stammdaten_speichern", buildJsonObject { put("p_daten", daten) })
    }

    /**
     * Stimmt den Texten in der Fassung zu, die auf dem Bildschirm stand
     * (p_fassungen in derselben Reihenfolge wie p_codes). Gilt inzwischen eine
     * neue, lehnt die Datenbank ab (23514 mit Meldung); dann neu laden.
     */
    suspend fun akzeptiereDokumente(texte: List<Zustimmung>): Ergebnis {
        if (texte.isEmpty()) return Ergebnis.erfolg("")
        val fassungen = texte.map { it.fassung }
        return schreiben(
            "Zustimmung gespeichert.",
            "rechtstexte_zustimmen",
            buildJsonObject {
                put("p_codes", JsonArray(texte.map { JsonPrimitive(it.code) }))
                // Ohne Fassung (aeltere Antwort) gilt die jeweils aktive, wie bisher.
                if (fassungen.all { it != null }) put("p_fassungen", JsonArray(fassungen.map { JsonPrimitive(it) }))
            },
        )
    }

    /** Notfallkontakt (person_aendern). Name und Telefon beide oder keins, wie in der Datenbank. */
    suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String): Ergebnis {
        val werte = mapOf("notfall_name" to name, "notfall_telefon" to telefon, "notfall_beziehung" to beziehung)
        Profil.pruefen(werte)?.let { return Ergebnis.fehler(it.meldung, it.feld) }
        val aenderung = JsonObject(werte.mapValues { (_, v) -> v.trim().takeIf { it.isNotEmpty() }?.let(::JsonPrimitive) ?: JsonNull })
        return schreiben("Notfallkontakt gespeichert.", "person_aendern", buildJsonObject { put("p_aenderung", aenderung) })
    }

    /** Das SEPA-Mandat, wie im Konto (Kontodaten.erteileMandat). */
    suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean): Ergebnis =
        konto.erteileMandat(iban, kontoinhaber, bestaetigt)

    /** LK und nuLiga-ID, wie im Konto. */
    suspend fun speichereTennis(lk: String, nuligaId: String): Ergebnis = konto.speichereTennis(lk, nuligaId)

    /** Schaltet das Konto frei; die Datenbank antwortet mit dem Zeitpunkt. Fehlt noch etwas, nennt ihre Meldung es. */
    suspend fun schliesseAb(): Abschluss =
        Abschluss(ergebnis("Dein Konto ist freigeschaltet.", rpc.schreibenMit<String>("onboarding_abschliessen")))
}
