/*
 * Push-Marken in der Datenbank an- und abmelden
 *
 * Wie Daten/Pushdaten.swift der iOS-App, aber mit der FCM-Marke:
 * push_geraet_anmelden mit p_plattform 'android' und p_anbieter 'fcm',
 * push_geraet_abmelden und push_geraet_aktiv (docs/native/app-api.md,
 * Push). Alle ohne Kopf: das Geraet gehoert der angemeldeten Person. Versandt wird von der Edge Function
 * notification-pushes direkt an FCM (supabase/functions/notification-pushes/fcm.ts).
 */

package de.tcmuckensturm.app.daten

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.postgrest.postgrest
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Was die PushZentrale von der Datenbank braucht; im Test ohne Netz ersetzbar. */
interface Pushkonto {
    /** Wer gerade angemeldet ist (Nutzer-ID). */
    val nutzer: String?

    suspend fun anmelden(marke: String, geraet: String?): Ergebnis
    suspend fun abmelden(marke: String): Ergebnis

    /** true nur fuer die eigene, nicht stillgelegte Marke; null ohne Antwort. */
    suspend fun aktiv(marke: String): Boolean?
}

class Pushdaten(private val client: SupabaseClient) : Pushkonto {
    override val nutzer: String? get() = client.auth.currentUserOrNull()?.id

    override suspend fun anmelden(marke: String, geraet: String?): Ergebnis = try {
        client.nurMitGueltigerSitzung()
        client.postgrest.rpc(
            "push_geraet_anmelden",
            buildJsonObject {
                put("p_token", marke)
                put("p_plattform", "android")
                if (!geraet.isNullOrBlank()) put("p_geraetename", geraet)
                put("p_anbieter", "fcm")
            },
        )
        Ergebnis.erfolg("Benachrichtigungen sind eingeschaltet.")
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Meldung.aus(e).let { Ergebnis.fehler(it.text, ohneAntwort = it.ohneAntwort) }
    }

    override suspend fun abmelden(marke: String): Ergebnis = try {
        client.postgrest.rpc("push_geraet_abmelden", buildJsonObject { put("p_token", marke) })
        Ergebnis.erfolg("Benachrichtigungen sind ausgeschaltet.")
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Meldung.aus(e).let { Ergebnis.fehler(it.text, ohneAntwort = it.ohneAntwort) }
    }

    override suspend fun aktiv(marke: String): Boolean? = try {
        client.postgrest.rpc("push_geraet_aktiv", buildJsonObject { put("p_token", marke) }).decodeAs<Boolean>()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
