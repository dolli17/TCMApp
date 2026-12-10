/*
 * Ein Aufruf einer RPC, an einer Stelle fuer alle Bereiche
 *
 * Setzt den Kopf x-tcm-person nach Handeln.kopf, uebersetzt jeden Fehler mit
 * translateDbError und faengt den abgelehnten Kopf ab (istHandelnAbgelehnt):
 * dann geht die Wahl auf die eigene Person zurueck (Handeln.kopfAbgelehnt).
 * Lesende Aufrufe werfen den Satz als Meldung, schreibende geben ihn als
 * Schreibergebnis zurueck (docs/native/app-api.md, "Fehler").
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.DbFehler
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.annotations.SupabaseExperimental
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.result.PostgrestResult
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Schreibergebnis eines schreibenden Aufrufs: ok, sonst der Satz fuer die Anzeige. */
sealed interface Schreibergebnis<out T> {
    data class Ok<T>(val wert: T) : Schreibergebnis<T>

    data class Fehler(val meldung: String) : Schreibergebnis<Nothing>

    val ok: Boolean get() = this is Ok
    val meldungOderNull: String? get() = (this as? Fehler)?.meldung
}

class Rpc(val client: SupabaseClient, val handeln: Handeln = Handeln.OHNE) {
    /** Der Aufruf mit Kopf; Fehler kommen als Meldung heraus. */
    @OptIn(SupabaseExperimental::class)
    suspend fun aufruf(name: String, parameter: JsonObject = JsonObject(emptyMap())): PostgrestResult = try {
        val kopf = handeln.kopf(name)
        client.postgrest.rpc(name, parameter) {
            kopf.forEach { (k, v) -> headers.append(k, v) }
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Meldung) {
        throw e
    } catch (e: Exception) {
        val form = postgresFehler(e)
        val satz = DbFehler.translateDbError(form)
        if (DbFehler.istHandelnAbgelehnt(form)) handeln.kopfAbgelehnt(satz)
        throw Meldung(satz)
    }

    /** Liste von Zeilen (setof, returns table). */
    suspend inline fun <reified T : Any> liste(name: String, parameter: JsonObject = JsonObject(emptyMap())): List<T> =
        aufruf(name, parameter).let { r -> dekodiert(name) { r.decodeList<T>() } }

    /** Die erste Zeile; ohne Zeile null (buchungsregeln, mein_kontingent). */
    suspend inline fun <reified T : Any> ersteZeile(name: String, parameter: JsonObject = JsonObject(emptyMap())): T? =
        liste<T>(name, parameter).firstOrNull()

    /** Ein einzelner Wert (number, string, boolean, enum). */
    suspend inline fun <reified T : Any> wert(name: String, parameter: JsonObject = JsonObject(emptyMap())): T =
        aufruf(name, parameter).let { r -> dekodiert(name) { r.decodeAs<T>() } }

    /** jsonb fuer einen Leser des Kerns; die Leser werfen nie. */
    suspend fun json(name: String, parameter: JsonObject = JsonObject(emptyMap())): JsonElement? {
        val text = aufruf(name, parameter).data
        return if (text.isBlank()) null else de.tcmuckensturm.kern.Leser.parse(text)
    }

    /** Ein schreibender Aufruf ohne Rueckgabe. */
    suspend fun schreiben(name: String, parameter: JsonObject = JsonObject(emptyMap())): Schreibergebnis<Unit> = try {
        aufruf(name, parameter)
        Schreibergebnis.Ok(Unit)
    } catch (e: Meldung) {
        Schreibergebnis.Fehler(e.text)
    }

    /** Ein schreibender Aufruf mit Rueckgabe (etwa die neue Kennung). */
    suspend inline fun <reified T : Any> schreibenMit(name: String, parameter: JsonObject = JsonObject(emptyMap())): Schreibergebnis<T> =
        try {
            Schreibergebnis.Ok(wert<T>(name, parameter))
        } catch (e: Meldung) {
            Schreibergebnis.Fehler(e.text)
        }

    /** Eine Antwort, die nicht zum Modell passt, wird zum allgemeinen Satz. */
    inline fun <T> dekodiert(name: String, block: () -> T): T = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        throw Meldung.aus(e)
    }
}
