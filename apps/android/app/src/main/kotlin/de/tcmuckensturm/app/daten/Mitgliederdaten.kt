/*
 * Was die Verwaltung zu Mitgliedern und Verein liest und schreibt (TCM-134)
 *
 * Vertrag: docs/native/app-api.md, Abschnitte "Verwaltung Mitglieder" und
 * "Verwaltung Verein". Nur mit vollen Rechten; jede RPC prueft sie selbst
 * (der Platzwart bekommt 42501). jsonb-Antworten gehen durch die Leser des
 * Kerns (Akte, Verwaltung), Tabellen werden direkt dekodiert.
 *
 * Lesen wirft den uebersetzten Satz als `Meldung`, Schreiben gibt ein
 * `Schreibergebnis` zurueck und wirft nie (ausser beim Abbrechen).
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Akte
import de.tcmuckensturm.kern.ForderungAkte
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.PersonAkte
import de.tcmuckensturm.kern.PersonFinanzen
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.StaffelZeile
import de.tcmuckensturm.kern.Verwaltung
import io.github.jan.supabase.SupabaseClient
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

// ---- Modelle --------------------------------------------------------------------

/** Eine Zeile aus pfand_hinweise(): art ist "zurueckzahlen" oder "zurueckfordern". */
@Serializable
data class PfandHinweis(
    @SerialName("mitgliedschaft_id") val mitgliedschaftId: String,
    @SerialName("person_id") val personId: String,
    val name: String? = null,
    val nummer: String? = null,
    val art: String? = null,
    @SerialName("betrag_cent") val betragCent: Int? = null,
    /** "2026-12-20" */
    val seit: String? = null,
    /** Der Schluessel ist noch draussen. */
    val schluessel: Boolean = false,
)

/** Eine Zeile aus personen_uebersicht. */
@Serializable
data class PersonZeile(
    val id: String,
    val vorname: String? = null,
    val nachname: String? = null,
    val nummer: String? = null,
    /** mitglied, kuenftig, ausgetreten, ohne_mitgliedschaft */
    val stand: String? = null,
) {
    val name: String get() = listOfNotNull(vorname, nachname).joinToString(" ").trim()
}

/** Eine Zeile aus beitragsarten_uebersicht(p_jahr). `staffel` liest Verwaltung.staffelLesen. */
@Serializable
data class Beitragsart(
    val id: String,
    val name: String? = null,
    val code: String? = null,
    /** Enum gemeinschaftsart: einzeln, paar, … */
    val gemeinschaft: String? = null,
    val aktiv: Boolean? = null,
    @SerialName("preis_cent") val preisCent: Int? = null,
    val staffel: JsonElement? = null,
) {
    val staffelZeilen: List<StaffelZeile> get() = Verwaltung.staffelLesen(staffel)
}

/** Eine Zeile aus beitragszuordnungen(p_mitgliedschaft_id), nach gueltig_ab. */
@Serializable
data class Beitragszuordnung(
    val id: String,
    @SerialName("beitragsart_id") val beitragsartId: String? = null,
    @SerialName("beitragsart_name") val beitragsartName: String? = null,
    val gemeinschaft: String? = null,
    @SerialName("gueltig_ab") val gueltigAb: String? = null,
    @SerialName("gueltig_bis") val gueltigBis: String? = null,
    val jahr: Int? = null,
    @SerialName("preis_cent") val preisCent: Int? = null,
    @SerialName("betrag_cent") val betragCent: Int? = null,
    @SerialName("anteil_prozent") val anteilProzent: Int? = null,
)

/** Alles, was die Seite eines Mitglieds auf einmal laedt. */
data class MitgliedStand(
    val akte: PersonAkte,
    val finanzen: PersonFinanzen,
    /** Die Zuordnungen der juengsten Mitgliedschaft; ohne Mitgliedschaft leer. */
    val zuordnungen: List<Beitragszuordnung>,
    val forderungen: List<ForderungZeile>,
)

// ---- Quelle -----------------------------------------------------------------------

/** Alles, was die Verwaltung der Mitglieder braucht; die Tests nehmen eine Attrappe ohne Netz. */
interface MitgliederQuelle {
    suspend fun hinweise(): List<PfandHinweis>

    /** Ohne Suchtext nur Mitglieder, mit Suchtext alle (auch Ausgetretene), wenn [auchAusgetretene]. */
    suspend fun personen(suche: String, auchAusgetretene: Boolean): List<PersonZeile>

    suspend fun mitglied(personId: String): MitgliedStand

    /** Nur die Akte, etwa fuer die Mitgliedschaft des Partners. */
    suspend fun akte(personId: String): PersonAkte

    suspend fun forderung(id: String): ForderungAkte

    suspend fun beitragsarten(jahr: Int): List<Beitragsart>

    suspend fun rechtstexte(): List<RechtstextFassung>

    suspend fun schluesselSetzen(mitgliedschaftId: String, schluessel: Boolean, ohneForderung: Boolean): Schreibergebnis<Unit>

    /** `art` ist der gezeigte Hinweis (p_art); verlangt er inzwischen etwas anderes, lehnt die Datenbank ab (23514). */
    suspend fun pfandErledigen(mitgliedschaftId: String, art: String?): Schreibergebnis<Unit>

    suspend fun gemeinschaftBilden(a: String, b: String, beitragsartId: String, korrektur: Boolean): Schreibergebnis<Unit>

    suspend fun gemeinschaftAufloesen(id: String): Schreibergebnis<Unit>

    suspend fun mandatEntsperren(id: String): Schreibergebnis<Unit>

    /** `zahlungId` ist ruecknehmbare_zahlung_id aus forderung_akte; gibt es inzwischen eine andere Buchung, lehnt die Datenbank ab. */
    suspend fun zahlungZuruecknehmen(forderungId: String, zahlungId: String?, grund: String): Schreibergebnis<Unit>

    suspend fun staffelSetzen(beitragsartId: String, staffel: List<StaffelZeile>): Schreibergebnis<Unit>

    suspend fun rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String): Schreibergebnis<Unit>

    /** `fassung` ist die Nummer beim Oeffnen (p_fassung): Hat inzwischen jemand anderes den Text geaendert, lehnt die Datenbank ab. */
    suspend fun rechtstextAendern(id: String, fassung: Int?, titel: String, text: String): Schreibergebnis<Unit>
}

// ---- Laden und Schreiben --------------------------------------------------------

class Mitgliederdaten(client: SupabaseClient) : MitgliederQuelle {
    private val rpc = Rpc(client)

    override suspend fun hinweise(): List<PfandHinweis> = rpc.liste("pfand_hinweise")

    override suspend fun personen(suche: String, auchAusgetretene: Boolean): List<PersonZeile> {
        val text = suche.trim()
        return rpc.liste(
            "personen_uebersicht",
            buildJsonObject {
                put("p_filter", if (text.isNotEmpty() && auchAusgetretene) "alle" else "mitglieder")
                if (text.isNotEmpty()) put("p_suche", text)
            },
        )
    }

    override suspend fun akte(personId: String): PersonAkte =
        Akte.personAkteLesen(rpc.json("person_akte", buildJsonObject { put("p_person_id", personId) }))

    /**
     * Akte, Finanzen und Forderungen zugleich, danach die Zuordnungen der
     * juengsten Mitgliedschaft. Faellt eines aus, steht der Fehler auf der Seite.
     */
    override suspend fun mitglied(personId: String): MitgliedStand = coroutineScope {
        val akte = async { akte(personId) }
        val finanzen = async { Akte.personFinanzenLesen(rpc.json("person_finanzen", buildJsonObject { put("p_person", personId) })) }
        val forderungen = async {
            Akte.forderungenLesen(
                rpc.json("forderungen_uebersicht", buildJsonObject { putJsonObject("p_filter") { put("person_id", personId); put("grenze", 200) } }),
            )
        }
        val a = akte.await()
        val zuordnungen = a.mitgliedschaften.firstOrNull()?.let { m ->
            rpc.liste<Beitragszuordnung>("beitragszuordnungen", buildJsonObject { put("p_mitgliedschaft_id", m.id) })
        }.orEmpty()
        MitgliedStand(a, finanzen.await(), zuordnungen, forderungen.await())
    }

    override suspend fun forderung(id: String): ForderungAkte =
        Akte.forderungAkteLesen(rpc.json("forderung_akte", buildJsonObject { put("p_forderung", id) }))

    override suspend fun beitragsarten(jahr: Int): List<Beitragsart> =
        rpc.liste("beitragsarten_uebersicht", buildJsonObject { put("p_jahr", jahr) })

    override suspend fun rechtstexte(): List<RechtstextFassung> =
        Verwaltung.rechtstexteLesen(rpc.jsonGeprueft("rechtstexte_uebersicht") { a -> a is JsonArray && a.all { it is JsonObject && "code" in it } })

    // ---- Schreiben ------------------------------------------------------------------

    override suspend fun schluesselSetzen(mitgliedschaftId: String, schluessel: Boolean, ohneForderung: Boolean) = rpc.schreibenGeprueft(
        "schluessel_setzen",
        buildJsonObject {
            put("p_mitgliedschaft_id", mitgliedschaftId)
            put("p_schluessel", schluessel)
            if (ohneForderung) put("p_ohne_forderung", true)
        },
    )

    override suspend fun pfandErledigen(mitgliedschaftId: String, art: String?) = rpc.schreibenGeprueft(
        "pfand_erledigen",
        buildJsonObject {
            put("p_mitgliedschaft_id", mitgliedschaftId)
            if (art != null) put("p_art", art)
        },
    )

    /** Ohne `korrektur` faellt p_angaben weg: Der Beitrag wechselt zum naechsten 01.01. */
    override suspend fun gemeinschaftBilden(a: String, b: String, beitragsartId: String, korrektur: Boolean): Schreibergebnis<Unit> =
        when (
            val e = rpc.schreibenMitKennung(
                "beitragsgemeinschaft_bilden",
                buildJsonObject {
                    put("p_mitgliedschaft_a", a)
                    put("p_mitgliedschaft_b", b)
                    put("p_beitragsart_id", beitragsartId)
                    if (korrektur) putJsonObject("p_angaben") { put("korrektur", true) }
                },
            )
        ) {
            is Schreibergebnis.Ok -> Schreibergebnis.Ok(Unit)
            is Schreibergebnis.Fehler -> e
        }

    override suspend fun gemeinschaftAufloesen(id: String) =
        rpc.schreibenGeprueft("beitragsgemeinschaft_aufloesen", buildJsonObject { put("p_id", id) })

    override suspend fun mandatEntsperren(id: String) = rpc.schreibenGeprueft("mandat_entsperren", buildJsonObject { put("p_id", id) })

    override suspend fun zahlungZuruecknehmen(forderungId: String, zahlungId: String?, grund: String) = rpc.schreibenGeprueft(
        "zahlung_zuruecknehmen",
        buildJsonObject {
            put("p_forderung", forderungId)
            put("p_grund", grund.trim())
            if (zahlungId != null) put("p_zahlung", zahlungId)
        },
    )

    /** Ersetzt die ganze Staffel; leer heisst voller Beitrag. */
    override suspend fun staffelSetzen(beitragsartId: String, staffel: List<StaffelZeile>) = rpc.schreibenGeprueft(
        "beitragsstaffel_setzen",
        buildJsonObject {
            put("p_beitragsart_id", beitragsartId)
            putJsonArray("p_staffel") {
                staffel.sortedBy { it.monatVon }.forEach { z ->
                    addJsonObject {
                        put("monat_von", z.monatVon)
                        put("monat_bis", z.monatBis)
                        put("anteil_prozent", z.anteilProzent.toInt())
                    }
                }
            }
        },
    )

    /** Rueckgabe ist die Kennung der neuen Fassung; die Seite laedt ohnehin neu. */
    override suspend fun rechtstextAnlegen(code: String, titel: String, text: String, giltFuer: String): Schreibergebnis<Unit> =
        when (
            val e = rpc.schreibenMitKennung(
                "rechtstext_anlegen",
                buildJsonObject {
                    put("p_code", code)
                    put("p_titel", titel.trim())
                    put("p_text_md", text)
                    put("p_gilt_fuer", giltFuer)
                },
            )
        ) {
            is Schreibergebnis.Ok -> Schreibergebnis.Ok(Unit)
            is Schreibergebnis.Fehler -> e
        }

    override suspend fun rechtstextAendern(id: String, fassung: Int?, titel: String, text: String) = rpc.schreibenGeprueft(
        "rechtstext_aendern",
        buildJsonObject {
            put("p_id", id)
            if (fassung != null) put("p_fassung", fassung)
            put("p_titel", titel.trim())
            put("p_text_md", text)
        },
    )
}
