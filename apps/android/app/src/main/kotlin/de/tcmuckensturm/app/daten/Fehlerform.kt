/*
 * Ausnahmen von supabase-kt in die Formen, die @tcm/core zuordnet
 *
 * Auth: AuthFehlerForm fuer Anmeldefehler (kern/Anmeldefehler.kt).
 * RPCs: PostgresFehler fuer translateDbError (kern/DbFehler.kt), als Meldung
 * mit dem fertigen Satz. Wie AuthFehlerForm.aus und Meldung.aus in der iOS-App.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.start.Zeitueberschreitung
import de.tcmuckensturm.kern.AuthFehlerForm
import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.PostgresFehler
import io.github.jan.supabase.auth.exception.AuthRestException
import io.github.jan.supabase.auth.exception.SessionRequiredException
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.ktor.http.ContentType
import io.ktor.http.contentType
import java.io.IOException
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonPrimitive

/** Keine Antwort vom Server: kein Netz, Zeitueberschreitung, Verbindung abgerissen. */
fun istVerbindungsfehler(fehler: Throwable): Boolean =
    fehler is IOException || fehler is Zeitueberschreitung || fehler.cause?.let(::istVerbindungsfehler) == true

/**
 * Hier antwortet nicht Auth, sondern was davor steht: am Status zu erkennen (wie auth-js, dazu die Codes von
 * Cloudflare und 544 von Supabase) oder an einer Seite statt JSON. supabase-kt macht auch daraus eine Absage.
 */
private fun nurGateway(fehler: RestException): Boolean {
    val status = fehler.statusCode
    return status == 408 || status in 502..504 || status in 520..530 || status == 544 ||
        fehler.response.contentType()?.match(ContentType.Application.Json) != true
}

/** Was supabase-kt wirft, in die Form von auth-js gebracht. */
fun authFehlerForm(fehler: Throwable): AuthFehlerForm = when {
    fehler is RestException && nurGateway(fehler) ->
        AuthFehlerForm(status = fehler.statusCode, nachricht = fehler.description, ohneAntwort = true)
    // bad_jwt: das Token gehoert zu keiner Sitzung (mehr) - fuer die Anzeige wie session_not_found
    fehler is AuthRestException && fehler.error == "bad_jwt" ->
        AuthFehlerForm(code = "session_not_found", status = fehler.statusCode, nachricht = fehler.errorDescription)
    fehler is AuthRestException ->
        AuthFehlerForm(code = fehler.error, status = fehler.statusCode, nachricht = fehler.errorDescription)
    // Ohne Sitzung gar nicht erst gefragt (etwa updateUser): wie session_not_found von Auth
    fehler is SessionRequiredException -> AuthFehlerForm(code = "session_not_found")
    fehler is RestException -> AuthFehlerForm(status = fehler.statusCode, nachricht = fehler.description)
    // SerializationException: ein Erfolg, der keiner von Auth ist
    istVerbindungsfehler(fehler) || fehler is SerializationException ->
        AuthFehlerForm(nachricht = fehler.message, ohneAntwort = true)
    else -> AuthFehlerForm(nachricht = fehler.message)
}

/** Die Form, die translateDbError erwartet (wie der Fehler von supabase-js). */
fun postgresFehler(fehler: Throwable): PostgresFehler = when {
    fehler is PostgrestRestException -> PostgresFehler(
        code = fehler.code,
        message = fehler.error,
        details = fehler.details?.let { (it as? JsonPrimitive)?.content ?: it.toString() },
        hint = fehler.hint,
    )
    // Wie fetch in React Native: wird zu "Keine Verbindung zum Server."
    istVerbindungsfehler(fehler) -> PostgresFehler(message = "Network request failed")
    // Decodierfehler u. a.: englischer Text ohne Regel - landet beim allgemeinen Satz.
    else -> PostgresFehler(message = "unbekannt")
}

/**
 * Ein Fehler mit dem Satz fuer die Anzeige. `code` bewahrt den Fehlercode von
 * Postgres (etwa 42501) oder PostgREST. Bei `ohneAntwort` ist offen, ob eine
 * Buchung angekommen ist.
 */
class Meldung(val text: String, val code: String? = null, val ohneAntwort: Boolean = false) : Exception(text) {
    companion object {
        /** Fuer Auth: `text` ist der Satz aus kern/Anmeldefehler.kt zu dieser Form. */
        fun ausAuth(text: String, form: AuthFehlerForm) = Meldung(text, code = form.code, ohneAntwort = form.ohneAntwort)

        fun aus(fehler: Throwable): Meldung {
            if (fehler is Meldung) return fehler
            val pg = postgresFehler(fehler)
            // P0002 ist eine Absage, auch bei HTTP 500. Ein Gateway kann ohne Datenbankantwort ausfallen.
            val abgelehnt = pg.code.orEmpty().matches(Regex("[0-9A-Z]{5}|PGRST[1-3][0-9]{2}"))
            return Meldung(DbFehler.translateDbError(pg), code = pg.code, ohneAntwort = !abgelehnt)
        }
    }
}
