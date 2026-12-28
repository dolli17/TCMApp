/*
 * Wer bin ich, und darf ich herein? - ich()
 *
 * ich() ersetzt mein_zugang und die frueheren Tabellenzugriffe (members,
 * member_roles): Person, Rollen, volle Rechte, Theke, Zugang und Grund.
 * Gelesen mit IchLogik.ichLesen, das nie wirft.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import io.github.jan.supabase.SupabaseClient
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

class Zugangsdaten(private val client: SupabaseClient) {
    /** ich(); wirft eine Meldung. Eine Seite von davor hiesse sonst "kein Zugang, kein Mitglied". */
    suspend fun ich(): Ich = IchLogik.ichLesen(
        Rpc(client).jsonGeprueft("ich") { a -> a is JsonObject && istWahrheitswert(a["zugang"]) && istWahrheitswert(a["mitglied"]) },
    )

    private fun istWahrheitswert(wert: JsonElement?) = wert is JsonPrimitive && !wert.isString && wert.booleanOrNull != null

    /** ich() fuer die Weiche; null, wenn das Lesen ausfaellt (siehe StartLogik). */
    suspend fun ichOderNull(): Ich? = try {
        ich()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
