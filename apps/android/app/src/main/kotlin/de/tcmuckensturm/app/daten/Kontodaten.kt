/*
 * Was der Konto-Tab von Supabase liest und schreibt
 *
 * Wie Daten/Kontodaten.swift der iOS-App, nur ueber RPCs
 * (docs/native/app-api.md, Abschnitt Konto): mein_profil und person_aendern
 * fuer Stammdaten, Notfallkontakt und Tennis; meine_merkmale,
 * merkmal_setzen/entfernen; mein_mandat, mandat_vorschau, mandat_erteilen, meine_forderungen;
 * kuendigen, kuendigung_zuruecknehmen,
 * konto_loeschen_pruefen und konto_loeschen. Die jsonb-Antworten liest der
 * Kern (Profil, Abrechnung), ohne zu werfen.
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`, schreibende
 * geben ein `Ergebnis` zurueck, dessen Meldung im Formular erscheint.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.Iban
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.MeinMandat
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Onboarding
import de.tcmuckensturm.kern.Profil
import io.github.jan.supabase.SupabaseClient
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// ---- Modelle ----------------------------------------------------------------

/** Eine Zeile aus meine_merkmale - je Merkmal und gesetztem Wert eine. */
@Serializable
data class MerkmalZeile(
    val code: String,
    val name: String? = null,
    val beschreibung: String? = null,
    /** liste, text, datum, ja_nein, zahl */
    val wertart: String? = null,
    val mehrfach: Boolean? = null,
    val optionen: List<Option>? = null,
    @SerialName("option_wert") val optionWert: String? = null,
    @SerialName("option_bezeichnung") val optionBezeichnung: String? = null,
    val textwert: String? = null,
    @SerialName("gesetzt_am") val gesetztAm: String? = null,
    @SerialName("selbst_aenderbar") val selbstAenderbar: Boolean? = null,
    @SerialName("darf_ich") val darfIch: Boolean? = null,
    val einwilligung: Boolean? = null,
) {
    @Serializable
    data class Option(val wert: String, val bezeichnung: String? = null)
}

/** Ergebnis eines schreibenden Aufrufs. */
data class Ergebnis(
    val ok: Boolean,
    val meldung: String,
    /** Bei Pruefungsfehlern: welches Feld gemeint ist, damit das Formular es markiert. */
    val feld: String? = null,
    /** Ob es trotzdem geklappt hat, ist offen ([Meldung.ohneAntwort]). */
    val ohneAntwort: Boolean = false,
) {
    companion object {
        fun erfolg(meldung: String) = Ergebnis(ok = true, meldung = meldung)
        fun fehler(meldung: String, feld: String? = null, ohneAntwort: Boolean = false) =
            Ergebnis(ok = false, meldung = meldung, feld = feld, ohneAntwort = ohneAntwort)
    }
}

// ---- Laden und Speichern ----------------------------------------------------

/** Schreiben gilt nur mit einer Antwort der Datenbank ([Rpc.schreibenGeprueft]). */
class Kontodaten(client: SupabaseClient) {
    companion object {
        /** Was dem Mandat noch fehlt, ohne dass etwas hinausgeht; sonst null. */
        fun mandatFehler(iban: String, bestaetigt: Boolean): Ergebnis? = when {
            !bestaetigt -> Ergebnis.fehler("Bitte bestätige das Mandat ausdrücklich.")
            !Iban.istGueltig(iban) -> Ergebnis.fehler("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.", "iban")
            else -> null
        }
    }

    private val rpc = Rpc(client)

    /** Schreibt und macht aus jedem Fehler die Meldung fuer das Formular. */
    private suspend fun schreiben(
        erfolg: String,
        name: String,
        parameter: JsonObject = JsonObject(emptyMap()),
        gibtKennung: Boolean = false,
    ): Ergebnis {
        val e = if (gibtKennung) rpc.schreibenMitKennung(name, parameter) else rpc.schreibenGeprueft(name, parameter)
        return when (e) {
            is Schreibergebnis.Ok -> Ergebnis.erfolg(erfolg)
            is Schreibergebnis.Fehler -> Ergebnis.fehler(e.meldung, ohneAntwort = e.ohneAntwort)
        }
    }

    suspend fun profil(): MeinProfil = Profil.meinProfilLesen(rpc.json("mein_profil"))

    suspend fun forderungen(): List<ForderungZeile> = Abrechnung.meineForderungenLesen(rpc.json("meine_forderungen"))

    suspend fun mandat(): MeinMandat = Abrechnung.meinMandatLesen(
        rpc.jsonGeprueft("mein_mandat") { a -> (a as? JsonObject)?.get("mandat").let { it is JsonObject || it is JsonNull } },
    )

    /** Was zum eigenen Mandat geht, mit dem Mandatstext. */
    suspend fun mandatVorschau(): MandatVorschau =
        Onboarding.mandatVorschauLesen(rpc.jsonGeprueft("mandat_vorschau") { it is JsonObject && "mandatstext" in it })

    /**
     * Erteilt das SEPA-Mandat (mandat_erteilen), im Onboarding wie im Konto
     * (TCM-123); ein bisheriges widerruft die Datenbank dabei.
     */
    suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean): Ergebnis {
        mandatFehler(iban, bestaetigt)?.let { return it }
        return schreiben(
            "Das Mandat ist erteilt.",
            "mandat_erteilen",
            buildJsonObject {
                put("p_iban", Iban.normalisiert(iban))
                put("p_inhaber", kontoinhaber.trim())
                put("p_zustimmung", true)
            },
            gibtKennung = true,
        )
    }

    suspend fun merkmale(): List<MerkmalZeile> = rpc.liste("meine_merkmale")

    /** Das Objekt fuer person_aendern: Feld -> Wert, null leert. */
    private fun aenderung(werte: Map<String, String?>) = buildJsonObject {
        put("p_aenderung", JsonObject(werte.mapValues { (_, v) -> v?.let(::JsonPrimitive) ?: JsonNull }))
    }

    /**
     * Stammdaten oder Notfallkontakt speichern (person_aendern). Erst pruefen
     * (Profil.speichern), dann nur die geaenderten Felder schicken; leer wird null.
     */
    suspend fun speichereProfil(neu: Map<String, String?>, alt: Map<String, String?>): Ergebnis =
        when (val schritt = Profil.speichern(neu, alt)) {
            Profil.Speichern.NichtsGeaendert -> Ergebnis.fehler("Nichts geändert.")
            is Profil.Speichern.Fehlerhaft -> Ergebnis.fehler(schritt.fehler.meldung, schritt.fehler.feld)
            is Profil.Speichern.Senden -> schreiben("Gespeichert.", "person_aendern", aenderung(schritt.aenderung))
        }

    /** LK und nuLiga-ID (person_aendern); es gehen immer beide mit, null loescht. */
    suspend fun speichereTennis(lk: String, nuligaId: String): Ergebnis =
        when (val t = Profil.tennisEingabePruefen(lk, nuligaId)) {
            is Profil.Tennis.Fehler -> Ergebnis.fehler(t.meldung, "lk")
            is Profil.Tennis.Ok -> schreiben("Gespeichert.", "person_aendern", aenderung(mapOf("lk" to t.lk, "nuliga_id" to t.nuligaId)))
        }

    /** Optionale Parameter fehlen, statt null zu sein (Grundsaetze in app-api.md). */
    suspend fun setzeMerkmal(code: String, option: String? = null, text: String? = null): Ergebnis =
        schreiben(
            "Gespeichert.",
            "merkmal_setzen",
            buildJsonObject {
                put("p_code", code)
                option?.let { put("p_option", it) }
                text?.let { put("p_textwert", it) }
            },
        )

    suspend fun entferneMerkmal(code: String, option: String? = null): Ergebnis =
        schreiben(
            "Entfernt.",
            "merkmal_entfernen",
            buildJsonObject {
                put("p_code", code)
                option?.let { put("p_option", it) }
            },
        )

    // ---- Kuendigung und Konto loeschen ---------------------------------------

    /** Kuendigung einreichen, immer zum 31.12.; der Vorstand bestaetigt sie. */
    suspend fun kuendigen(grund: String?): Ergebnis = when (val e = Kuendigung.pruefen(grund)) {
        is Kuendigung.Eingabe.Fehler -> Ergebnis.fehler(e.meldung, "grund")
        is Kuendigung.Eingabe.Ok -> schreiben(
            Kuendigung.EINGEREICHT,
            "kuendigen",
            buildJsonObject { e.grund?.let { put("p_grund", it) } },
        )
    }

    /** Solange der Vorstand nicht bestaetigt hat. Steht in app-api.json. */
    suspend fun kuendigungZuruecknehmen(): Ergebnis = schreiben(Kuendigung.ZURUECKGENOMMEN, "kuendigung_zuruecknehmen")

    /** Was gegen das Loeschen spricht, als fertige Saetze; leer heisst: loeschen geht. */
    suspend fun loeschHindernisse(): List<String> = rpc.liste("konto_loeschen_pruefen")

    /** Konto loeschen; die Bestaetigung ist der Nachname. */
    suspend fun kontoLoeschen(bestaetigung: String, nachname: String): Ergebnis {
        KontoLoeschen.pruefen(bestaetigung, nachname)?.let { return Ergebnis.fehler(it, "bestaetigung") }
        return schreiben(
            KontoLoeschen.GELOESCHT,
            "konto_loeschen",
            buildJsonObject { put("p_bestaetigung", bestaetigung.trim()) },
        )
    }
}
