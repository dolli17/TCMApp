/*
 * Freie Plaetze
 *
 * Portierung aus packages/core/src/booking.ts (canStartAt, nextSlotMinute,
 * latestStart, freeCourtsNow), wie Kern/Belegung.swift der iOS-App - fuer
 * "Jetzt frei" auf Home. Durchgesetzt wird die Regel weiterhin nur in
 * buchung_anlegen; die App blendet nur aus, was die Datenbank ohnehin
 * ablehnen wuerde.
 */

package de.tcmuckensturm.kern

import java.time.Duration
import java.time.Instant
import kotlin.math.ceil

/** Eine Belegung, wie tagesplan sie liefert - nur was die Frei-Rechnung braucht (OccupiedSlot). */
interface BelegterSlot : Zeitraum {
    val platzId: String
}

data class FreeWindow(
    val courtId: String,
    /** Erste Startzeit im Raster ab jetzt, in Minuten seit Mitternacht */
    val fromMinute: Int,
    /** Beginn der naechsten Belegung auf diesem Platz, sonst Schluss */
    val untilMinute: Int,
)

object Belegung {
    /** Der spaeteste Beginn, den buchung_anlegen jetzt noch annimmt: now() plus buchung.vorlauf_tage Tage. */
    fun latestStart(leadDays: Int, now: Instant = Instant.now()): Instant = now.plus(Duration.ofDays(leadDays.toLong()))

    /** Kann auf diesem Platz um genau diese Minute eine Buchung beginnen? (gegen die volle Dauer) */
    fun canStartAt(
        day: String,
        courtId: String,
        minute: Int,
        durationMinutes: Int,
        closingMinutes: Int,
        occupied: List<BelegterSlot>,
        leadDays: Int? = null,
        now: Instant = Instant.now(),
    ): Boolean {
        if (!zeitBuchbar(Zeit.berlinTime(day, minute), leadDays, now)) return false
        if (minute + durationMinutes > closingMinutes) return false
        return occupied.none { b ->
            b.platzId == courtId &&
                Zeit.minutesOf(b.beginn) < minute + durationMinutes &&
                Zeit.minutesOf(b.ende) > minute
        }
    }

    /** Nicht vorbei und nicht hinter dem Vorlauf? */
    internal fun zeitBuchbar(beginn: Instant, leadDays: Int?, now: Instant): Boolean =
        beginn >= now && (leadDays == null || beginn <= latestStart(leadDays, now))

    /** Die naechste Startzeit im Raster ab jetzt - vor der Oeffnung die Oeffnung. */
    fun nextSlotMinute(openingMinutes: Int, slotMinutes: Int, now: Instant = Instant.now()): Int {
        // Angebrochene Minuten zaehlen als vorbei: um 13:30:20 ist 13:30 schon Vergangenheit.
        val angebrochen = if (now.toEpochMilli() % 60_000 != 0L) 1 else 0
        val jetzt = Zeit.localMinutes(now) + angebrochen
        if (jetzt <= openingMinutes) return openingMinutes
        val schritte = ceil((jetzt - openingMinutes).toDouble() / slotMinutes).toInt()
        return openingMinutes + schritte * slotMinutes
    }

    /**
     * Welche Plaetze sind ab jetzt frei - und bis wann? Ab der naechsten
     * Startzeit im Raster muss die volle Dauer frei sein; "bis" ist der Beginn
     * der naechsten Belegung oder der Schluss. Die laengste Luecke zuerst.
     */
    fun freeCourtsNow(
        day: String,
        courtIds: List<String>,
        openingMinutes: Int,
        closingMinutes: Int,
        slotMinutes: Int,
        durationMinutes: Int,
        occupied: List<BelegterSlot>,
        leadDays: Int? = null,
        now: Instant = Instant.now(),
    ): List<FreeWindow> {
        val ab = nextSlotMinute(openingMinutes, slotMinutes, now)

        val out = courtIds.filter { courtId ->
            canStartAt(day, courtId, ab, durationMinutes, closingMinutes, occupied, leadDays, now)
        }.map { courtId ->
            val naechste = occupied
                .filter { it.platzId == courtId && Zeit.minutesOf(it.ende) > ab }
                .map { Zeit.minutesOf(it.beginn) }
            FreeWindow(courtId, ab, (naechste + closingMinutes).min())
        }
        // sortedByDescending ist stabil wie Array.prototype.sort.
        return out.sortedByDescending { it.untilMinute }
    }
}
