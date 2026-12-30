/*
 * Ein Aufruf einer RPC, an einer Stelle fuer alle Bereiche
 *
 * Uebersetzt jeden Fehler mit translateDbError. Lesende Aufrufe werfen den
 * Satz als Meldung, schreibende geben ihn als Schreibergebnis zurueck
 * (docs/native/app-api.md, "Fehler").
 */

package de.tcmuckensturm.app.daten

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.result.PostgrestResult
import io.ktor.http.HttpHeaders
import java.io.IOException
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject

/** Schreibergebnis eines schreibenden Aufrufs: ok, sonst der Satz fuer die Anzeige. */
sealed interface Schreibergebnis<out T> {
    data class Ok<T>(val wert: T) : Schreibergebnis<T>

    /** `ohneAntwort`: Ob der Aufruf trotzdem ankam, ist offen ([Meldung.ohneAntwort]). */
    data class Fehler(val meldung: String, val ohneAntwort: Boolean = false) : Schreibergebnis<Nothing>

    val ok: Boolean get() = this is Ok
}

/**
 * Beim Start und bei der Rueckkehr laedt oder erneuert supabase-kt die Sitzung noch, waehrend die Seiten schon stehen.
 * Wer jetzt fragte, fragte ohne Anmeldung und bekaeme eine Absage. Erneuert supabase-kt vergeblich, kann das Minuten
 * dauern: Laenger als eine Anfrage wartet deshalb niemand.
 */
suspend fun SupabaseClient.sitzungAbwarten() {
    if (auth.sessionStatus.value is SessionStatus.Initializing) withTimeoutOrNull(10.seconds) { auth.awaitInitialization() }
}

/** Angemeldet, aber das Token liess sich nicht erneuern: Das ist eine Stoerung, keine fehlende Berechtigung. Nichts geht hinaus. */
suspend fun SupabaseClient.nurMitGueltigerSitzung() {
    val angemeldet = auth.sessionStatus.value !is SessionStatus.NotAuthenticated
    sitzungAbwarten()
    if (angemeldet && auth.sessionStatus.value !is SessionStatus.Authenticated) throw IOException("Sitzung nicht erneuert")
}

class Rpc(private val client: SupabaseClient) {
    /** Der Aufruf; Fehler kommen als Meldung heraus. */
    suspend fun aufruf(name: String, parameter: JsonObject = JsonObject(emptyMap())): PostgrestResult = try {
        client.nurMitGueltigerSitzung()
        client.postgrest.rpc(name, parameter)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        throw Meldung.aus(e)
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

    /**
     * Wie [json], glaubt aber nur der Datenbank: `stimmt` erkennt ihre Antwort. Der Leser machte sonst aus einer
     * Seite von davor "gibt es nicht", und wo das etwas erlaubt, darf er nicht raten.
     */
    suspend fun jsonGeprueft(name: String, stimmt: (JsonElement?) -> Boolean): JsonElement? =
        json(name).also { antwort -> dekodiert(name) { require(stimmt(antwort)) } }

    /**
     * Ein schreibender Aufruf ohne Rueckgabe. Glaubt nur der Datenbank: Wo sie nichts zurueckgibt, kommt alles andere als nichts von dem,
     * was davor steht, und bestaetigt auch mit Status 200 nichts.
     */
    suspend fun schreibenGeprueft(name: String, parameter: JsonObject = JsonObject(emptyMap())): Schreibergebnis<Unit> =
        bestaetigt(name, parameter) { if (it.isNotBlank()) Json.decodeFromString<JsonNull>(it) }

    /** Ein schreibender Aufruf, der die Kennung des Neuen zurueckgibt. Alles andere bestaetigt nichts. */
    suspend fun schreibenMitKennung(name: String, parameter: JsonObject = JsonObject(emptyMap())): Schreibergebnis<String> =
        bestaetigt(name, parameter) { UUID.fromString(Json.decodeFromString<String>(it)).toString() }

    private suspend fun <T> bestaetigt(name: String, parameter: JsonObject, lesen: (String) -> T): Schreibergebnis<T> = try {
        val antwort = aufruf(name, parameter)
        val wert = dekodiert(name) {
            // Auch eine leere Seite kommt nicht von der Datenbank.
            require(antwort.headers[HttpHeaders.ContentType]?.startsWith("text/html", ignoreCase = true) != true)
            lesen(antwort.data)
        }
        Schreibergebnis.Ok(wert)
    } catch (e: Meldung) {
        Schreibergebnis.Fehler(e.text, e.ohneAntwort)
    }

    /** Ein schreibender Aufruf mit Rueckgabe (etwa die neue Zahl der Stimmen). */
    suspend inline fun <reified T : Any> schreibenMit(name: String, parameter: JsonObject = JsonObject(emptyMap())): Schreibergebnis<T> =
        try {
            Schreibergebnis.Ok(wert<T>(name, parameter))
        } catch (e: Meldung) {
            Schreibergebnis.Fehler(e.text, e.ohneAntwort)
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
