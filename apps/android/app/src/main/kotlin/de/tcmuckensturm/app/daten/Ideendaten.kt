/*
 * Ideen & Fehler (TCM-99, TCM-103): was die App von Supabase liest und schreibt
 *
 * Drei RPCs aus docs/native/app-api.md, Abschnitt "Ideen & Fehler": ideen,
 * idee_stimme_setzen und rueckmeldung_anlegen. Sie handeln immer als die
 * angemeldete Person, der Kopf x-tcm-person wirkt nicht; deshalb ruft diese
 * Datei ohne Handeln (Rpc mit Handeln.OHNE), auch wenn unter "Familie" eine
 * andere Person gewaehlt ist. Fehler gehen durch translateDbError (Rpc) und
 * erscheinen unveraendert. Die Regeln (Laenge des Titels, 5 Meldungen in
 * 24 Stunden …) prueft nur die Datenbank.
 */

package de.tcmuckensturm.app.daten

import io.github.jan.supabase.SupabaseClient
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Eine Zeile aus ideen(); ohne Namen. Optional ist alles ausser Kennung und Zeitpunkt (app-api.md, "Nullbarkeit"). */
@Serializable
data class Idee(
    val id: String,
    val titel: String? = null,
    /** Fehlt, wenn es keine Beschreibung gibt; dann entfaellt die Zeile. */
    val beschreibung: String? = null,
    @SerialName("angelegt_am") val angelegtAm: String,
    val stimmen: Int? = null,
    @SerialName("meine_stimme") val meineStimme: Boolean? = null,
    /** Traegt die Marke "Deine Idee". */
    @SerialName("ist_eigene") val istEigene: Boolean? = null,
)

/** p_sortierung von ideen(); der Wert geht so an die Datenbank. */
enum class IdeenSortierung(val wert: String, val label: String) {
    BELIEBT("beliebt", "Beliebt"),
    NEU("neu", "Neu"),
}

/** p_art von rueckmeldung_anlegen. */
enum class RueckmeldungsArt(val wert: String, val label: String) {
    IDEE("idee", "Idee"),
    FEHLER("fehler", "Fehler"),
}

/** Woher die Ideen kommen; in der App Ideendaten, in den Tests eine Attrappe. */
interface IdeenQuelle {
    /** Wirft den Satz der Datenbank als Meldung. */
    suspend fun ideen(sortierung: IdeenSortierung): List<Idee>

    /** Die neue Zahl der Stimmen, sonst der Satz der Datenbank. */
    suspend fun stimmeSetzen(id: String, dafuer: Boolean): Schreibergebnis<Int>

    /** Die Kennung der neuen Idee oder des Fehlers, sonst der Satz der Datenbank. */
    suspend fun einreichen(art: RueckmeldungsArt, titel: String, beschreibung: String?): Schreibergebnis<String>
}

class Ideendaten(
    client: SupabaseClient,
    /** versionName der App; geht als p_version mit (hoechstens 30 Zeichen prueft die Datenbank). */
    private val version: String?,
) : IdeenQuelle {
    /** Immer ohne Kopf: die angemeldete Person stimmt ab und meldet. */
    private val rpc = Rpc(client, Handeln.OHNE)

    override suspend fun ideen(sortierung: IdeenSortierung): List<Idee> =
        rpc.liste("ideen", buildJsonObject { put("p_sortierung", sortierung.wert) })

    override suspend fun stimmeSetzen(id: String, dafuer: Boolean): Schreibergebnis<Int> =
        rpc.schreibenMit(
            "idee_stimme_setzen",
            buildJsonObject {
                put("p_id", id)
                put("p_dafuer", dafuer)
            },
        )

    /** Optionale Parameter fehlen, statt null zu sein; die Beschreibung nur, wenn etwas drinsteht. */
    override suspend fun einreichen(art: RueckmeldungsArt, titel: String, beschreibung: String?): Schreibergebnis<String> =
        rpc.schreibenMit(
            "rueckmeldung_anlegen",
            buildJsonObject {
                put("p_art", art.wert)
                put("p_titel", titel.trim())
                beschreibung?.trim()?.takeIf { it.isNotEmpty() }?.let { put("p_beschreibung", it) }
                put("p_plattform", PLATTFORM)
                version?.takeIf { it.isNotBlank() }?.let { put("p_version", it) }
            },
        )

    companion object {
        const val PLATTFORM = "android"
    }
}
