/*
 * Der letzte bekannte Stand: damit steht der Start sofort da, das Neue kommt still nach
 *
 * Je Konto eine verschluesselte Datei unter noBackupFilesDir (Verschluesselung.kt, derselbe Schluessel wie die
 * Sitzung). Die Sitzung zeigt ihn erst, wenn die gespeicherte Anmeldung zum selben Konto gehoert, und loescht ihn mit
 * jedem Abmelden (start/Sitzung.kt).
 *
 * Darin steht nur, was der Start auch alt zeigen darf (docs/native/app-api.md, "Letzter Stand"): der eigene Name, ob
 * man Mitglied ist, die eigenen Termine, offene Spiele und Veranstaltungen. Keine Rollen, denn Rechte koennen
 * inzwischen entzogen sein, und kein Tagesplan, denn "Jetzt frei" waere falsch.
 */

package de.tcmuckensturm.app.daten

import android.util.AtomicFile
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import de.tcmuckensturm.kern.MitgliedEvent
import java.io.File
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class LetzterStand(
    /** Steigt, wenn aeltere Dateien nicht mehr passen; die gelten dann nicht. */
    val version: Int,
    /** Die Nutzer-ID der Anmeldung (nicht die der Person). */
    val nutzer: String,
    val geladenMillis: Long,
    val personId: String,
    val vorname: String,
    val nachname: String,
    val mitglied: Boolean,
    val termine: List<MeineBuchung>,
    val offen: List<OffenesSpiel>,
    val events: List<MitgliedEvent>,
) {
    val geladen: Instant get() = Instant.ofEpochMilli(geladenMillis)

    /** Ohne Rollen: Was nur die Verwaltung darf, erscheint erst mit der frischen Antwort. */
    val ich: Ich get() = Ich(zugang = true, person = IchKurz(personId, vorname, nachname), mitglied = mitglied)

    /** Aelteres hilft niemandem mehr: Gebucht wird nur wenige Tage im Voraus. Aus der Zukunft kommt nur eine verstellte Uhr. */
    fun brauchbar(jetzt: Instant): Boolean =
        version == VERSION && geladen > jetzt.minus(HOECHSTALTER) && geladen < jetzt.plus(Duration.ofMinutes(5))

    companion object {
        const val VERSION = 1
        val HOECHSTALTER: Duration = Duration.ofDays(7)

        /** Nur wer beim naechsten Start auch ohne Rueckfrage in die Tabs kaeme. Die Theke bleibt aussen vor. */
        fun merkbar(ich: Ich): Boolean = ich.zugang && !ich.onboardingOffen && !ich.theke && ich.person != null

        /** null, wenn sich dieses Konto nichts merken laesst. */
        fun aus(
            nutzer: String,
            ich: Ich,
            termine: List<MeineBuchung>,
            offen: List<OffenesSpiel>,
            events: List<MitgliedEvent>,
            geladen: Instant,
        ): LetzterStand? {
            val person = ich.person?.takeIf { merkbar(ich) } ?: return null
            return LetzterStand(
                VERSION, nutzer, geladen.toEpochMilli(), person.id, person.vorname, person.nachname, ich.mitglied, termine,
                // Wer schon mitspielt, zeigt der Start nicht.
                offen.map { it.copy(bucherId = null, spieler = null) },
                events,
            )
        }
    }
}

/** Die Datei. Wirft nie: Was sich nicht lesen laesst, gilt als nicht da und wird geloescht. */
class StandAblage(datei: File, private val verschluesselung: Verschluesselung) {
    private val datei = AtomicFile(datei)

    /** Schreiben und Loeschen nacheinander, damit ein laufendes Schreiben nichts Geloeschtes wieder anlegt. */
    private val reihe = Mutex()

    suspend fun lesen(jetzt: Instant = Instant.now()): LetzterStand? = nacheinander {
        if (!datei.baseFile.exists()) return@nacheinander null
        val stand = runCatching {
            json.decodeFromString(LetzterStand.serializer(), verschluesselung.entschluesseln(datei.readFully()).decodeToString())
        }.getOrNull()?.takeIf { it.brauchbar(jetzt) }
        if (stand == null) datei.delete()
        stand
    }

    /** `gilt` entscheidet erst, wenn dieses Schreiben an der Reihe ist: Wer danach loescht, loescht auch das. */
    suspend fun schreiben(stand: LetzterStand, gilt: () -> Boolean) = nacheinander {
        if (!gilt()) return@nacheinander
        runCatching {
            val geheim = verschluesselung.verschluesseln(json.encodeToString(LetzterStand.serializer(), stand).encodeToByteArray())
            val strom = datei.startWrite()
            try {
                strom.write(geheim)
                datei.finishWrite(strom)
            } catch (e: Exception) {
                datei.failWrite(strom)
            }
        }
    }

    suspend fun loeschen() = nacheinander { datei.delete() }

    private suspend fun <T> nacheinander(arbeit: () -> T): T = reihe.withLock { withContext(Dispatchers.IO) { arbeit() } }

    companion object {
        const val DATEINAME = "letzter-stand"

        private val json = Json {
            ignoreUnknownKeys = true
            explicitNulls = false
        }
    }
}
