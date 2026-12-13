/*
 * Wer bin ich, und darf ich herein? - ich()
 *
 * ich() ersetzt mein_zugang und die frueheren Tabellenzugriffe (members,
 * member_roles): Person, Rollen, volle Rechte, Theke, Zugang und Grund und die
 * Personen fuer den Umschalter. Gelesen mit IchLogik.ichLesen, das nie wirft.
 * Laeuft immer ohne Kopf (docs/native/app-api.md).
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import io.github.jan.supabase.SupabaseClient
import kotlin.coroutines.cancellation.CancellationException

class Zugangsdaten(private val client: SupabaseClient) {
    /** ich(); wirft eine Meldung. */
    suspend fun ich(): Ich = IchLogik.ichLesen(Rpc(client).json("ich"))

    /** ich() fuer die Weiche; null, wenn das Lesen ausfaellt (siehe StartLogik). */
    suspend fun ichOderNull(): Ich? = try {
        ich()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}
