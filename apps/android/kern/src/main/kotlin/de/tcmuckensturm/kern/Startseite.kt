/*
 * Aufbereitung fuer die Startseite
 *
 * Portierung aus packages/core/src/home.ts, wie Kern/Startseite.swift der
 * iOS-App: welche Termine noch kommen, wie ein Termin ueberschrieben wird,
 * wie alt eine Nachricht ist, was im Monat an Getraenken aufgelaufen ist und
 * wie eine Belegung auf der kleinen Zeitleiste liegt. Gerechnet wird in
 * Europe/Berlin (Zeit).
 */

package de.tcmuckensturm.kern

import java.time.Duration
import java.time.Instant
import kotlin.math.floor

/** Etwas mit Beginn und Ende als ISO-Text (Buchung, Belegung, offenes Spiel) */
interface Zeitraum {
    val beginn: String
    val ende: String
}

/** Was eine Belegung ausmacht, soweit es fuer ihre Einordnung zaehlt (OccupancyFlags). */
interface Belegungsmerkmale {
    /** Enum belegungssorte: "buchung" oder "sperrung" */
    val sorte: String?
    /** Ich bin der Bucher (tagesplan.ist_eigene) */
    val istEigene: Boolean?
    /** Als Mitspieler eingetragen (tagesplan.bin_dabei); wer es nicht kennt, ist nicht eingetragen. */
    val binDabei: Boolean? get() = null
    val suchtMitspieler: Boolean?
    val frei: Int?
    val serieId: String?
}

/** Eine Zeile von meine_benachrichtigungen, soweit Startseite und Liste sie brauchen. */
interface Benachrichtigungsdaten {
    val angelegtAm: String
    val gelesenAm: String?
}

/** Eine Zeile von meine_entnahmen, soweit die Summe sie braucht. */
interface Getraenkekauf {
    val summeCent: Int?
    val storniertAm: String?
}

enum class TimelineKind(val wert: String) {
    BELEGT("belegt"),
    EIGEN("eigen"),
    SUCHT("sucht"),
    SERIE("serie"),
    GESPERRT("gesperrt"),
}

/** Wessen Termin: die Person aus dem Kreis, sie selbst oder ein Vertretener (TerminPerson in home.ts). */
data class TerminPerson(
    val id: String,
    val vorname: String,
    /** Die angemeldete Person selbst: dann steht kein Name am Termin. */
    val selbst: Boolean,
)

/** Ein Termin aus termineImKreis: bei der ersten Person, die ihn hat; die anderen aus dem Kreis in `auch`. */
data class KreisTermin<T>(
    val termin: T,
    val person: TerminPerson,
    val auch: List<TerminPerson> = emptyList(),
) {
    /** Die Kennung fuer Listen: Person und Termin. */
    fun kennung(schluessel: (T) -> String): String = "${person.id}|${schluessel(termin)}"
}

data class TimelineSegment(
    /** Anteil vom linken Rand, 0 bis 100 */
    val left: Double,
    /** Breite, 0 bis 100 */
    val width: Double,
    val art: TimelineKind,
)

object Startseite {
    /** So viele Tage bleibt eine gelesene Nachricht auf der Startseite stehen. */
    const val NEUIGKEITEN_TAGE = 7

    /** Termine, die noch nicht vorbei sind, der naechste zuerst (stabil wie Array.prototype.sort). */
    fun <T : Zeitraum> upcomingBookings(termine: List<T>, now: Instant = Instant.now()): List<T> =
        termine
            .filter { t -> Zeit.datum(t.ende)?.isAfter(now) == true }
            .sortedBy { it.beginn }

    /**
     * Die kommenden Termine des ganzen Kreises (Teil 21, W13): der angemeldeten
     * Person und aller, die sie vertritt. Jede Liste kommt aus einem eigenen
     * Aufruf mit dem Kopf der Person. Ein Termin, den mehrere aus dem Kreis
     * teilen, steht einmal da, bei der ersten Person in der Reihenfolge der
     * Listen (die eigene zuerst); die anderen stehen in `auch`.
     */
    fun <T : Zeitraum> termineImKreis(
        listen: List<Pair<TerminPerson, List<T>>>,
        schluessel: (T) -> String,
        now: Instant = Instant.now(),
    ): List<KreisTermin<T>> {
        val nachSchluessel = LinkedHashMap<String, Pair<T, TerminPerson>>()
        val auch = HashMap<String, MutableList<TerminPerson>>()
        for ((person, termine) in listen) {
            for (t in upcomingBookings(termine, now)) {
                val k = schluessel(t)
                val schon = nachSchluessel[k]
                if (schon == null) {
                    nachSchluessel[k] = t to person
                    auch[k] = mutableListOf()
                } else {
                    val weitere = auch.getValue(k)
                    if (schon.second.id != person.id && weitere.none { it.id == person.id }) weitere += person
                }
            }
        }
        return nachSchluessel.map { (k, v) -> KreisTermin(v.first, v.second, auch.getValue(k).toList()) }
            .sortedBy { it.termin.beginn }
    }

    /** Die Namen am Termin: null, wenn er nur die eigene Person betrifft. */
    fun terminNamen(person: TerminPerson, auch: List<TerminPerson>): String? {
        val andere = (listOf(person) + auch).filter { !it.selbst }.map { it.vorname }
        return if (andere.isNotEmpty()) andere.joinToString(", ") else null
    }

    fun terminNamen(t: KreisTermin<*>): String? = terminNamen(t.person, t.auch)

    /**
     * Die Marke einer Veranstaltung der Vertretenen (eventFuerText): je Person
     * der Vorname, wer wartet mit Zusatz, in der Reihenfolge der Personen:
     * "Kai (Warteliste), Lina" (Teil 23, Z-d; Teil 24, Y-c).
     */
    fun eventFuerText(fuer: List<Pair<String, String?>>): String =
        fuer.joinToString(", ") { (vorname, stand) -> if (stand == "wartend") "$vorname (Warteliste)" else vorname }

    /**
     * Die Zeile ueber der Uhrzeit einer Terminkarte: "Heute · in 3 Stunden",
     * "Heute · läuft gerade", "Morgen", "Mittwoch · 30.09.".
     */
    fun bookingKicker(beginn: String, ende: String, now: Instant = Instant.now()): String {
        val start = Zeit.datum(beginn) ?: return ""
        val tage = Zeit.tageZwischen(now, start)

        if (tage <= 0) {
            if (start <= now) {
                val schluss = Zeit.datum(ende) ?: start
                return if (schluss > now) "Heute · läuft gerade" else "Heute"
            }
            val minuten = jsRound(Duration.between(now, start).toMillis() / 60_000.0)
            if (minuten < 60) return "Heute · in $minuten ${if (minuten == 1) "Minute" else "Minuten"}"
            val stunden = jsRound(minuten / 60.0)
            return "Heute · in $stunden ${if (stunden == 1) "Stunde" else "Stunden"}"
        }
        if (tage == 1) return "Morgen"
        return "${Zeit.langerWochentag(start)} · ${Zeit.tagMonat(start)}"
    }

    /** "Heute", "Morgen", sonst "Donnerstag, 01.10." */
    fun dayLabel(beginn: String, now: Instant = Instant.now()): String {
        val start = Zeit.datum(beginn) ?: return ""
        val tage = Zeit.tageZwischen(now, start)
        if (tage == 0) return "Heute"
        if (tage == 1) return "Morgen"
        return "${Zeit.langerWochentag(start)}, ${Zeit.tagMonat(start)}"
    }

    /** Kurzer Tag fuer die Datumsmarke eines offenen Spiels: "HEUTE", "MORGEN", "MI". */
    fun dayTag(beginn: String, now: Instant = Instant.now()): String {
        val start = Zeit.datum(beginn) ?: return ""
        val tage = Zeit.tageZwischen(now, start)
        if (tage <= 0) return "HEUTE"
        if (tage == 1) return "MORGEN"
        return Zeit.kurzerWochentag(start).uppercase()
    }

    /**
     * Wie alt ist eine Nachricht? "gerade eben", "vor 5 Min.", "vor 2 Std.",
     * "gestern", innerhalb einer Woche der Wochentag ("Sa"), danach das Datum.
     */
    fun relativeTimeLabel(iso: String, now: Instant = Instant.now()): String {
        val zeit = Zeit.datum(iso) ?: return ""
        val minuten = floor(Duration.between(zeit, now).toMillis() / 60_000.0).toInt()
        val tage = Zeit.tageZwischen(zeit, now)

        if (tage <= 0) {
            if (minuten < 1) return "gerade eben"
            if (minuten < 60) return "vor $minuten Min."
            return "vor ${minuten / 60} Std."
        }
        if (tage == 1) return "gestern"
        if (tage < 7) return Zeit.kurzerWochentag(zeit)
        return Zeit.tagMonat(zeit)
    }

    /**
     * Was die Startseite unter "Neuigkeiten" zeigt: Ungelesenes, egal wie alt,
     * und Gelesenes der letzten sieben Tage, hoechstens `max` Stueck. Die
     * Reihenfolge bleibt die der Liste.
     */
    fun <T : Benachrichtigungsdaten> startseitenNeuigkeiten(
        liste: List<T>,
        now: Instant = Instant.now(),
        max: Int = 3,
    ): List<T> {
        val grenze = now.minus(Duration.ofDays(NEUIGKEITEN_TAGE.toLong()))
        return liste
            .filter { n -> n.gelesenAm == null || Zeit.datum(n.angelegtAm)?.let { it >= grenze } == true }
            .take(max)
    }

    /** Summe der Getraenke, die nicht zurueckgenommen wurden. */
    fun sumOpenDrinks(kaeufe: List<Getraenkekauf>): Int =
        kaeufe.sumOf { k -> if (k.storniertAm.isNullOrEmpty()) k.summeCent ?: 0 else 0 }

    /** Die Art einer Belegung; die Reihenfolge zaehlt (siehe home.ts). */
    fun occupancyKind(b: Belegungsmerkmale): TimelineKind = when {
        !b.serieId.isNullOrEmpty() -> TimelineKind.SERIE
        b.sorte == "sperrung" -> TimelineKind.GESPERRT
        b.istEigene == true || b.binDabei == true -> TimelineKind.EIGEN
        b.suchtMitspieler == true && (b.frei ?: 0) > 0 -> TimelineKind.SUCHT
        else -> TimelineKind.BELEGT
    }

    /** Wo eine Belegung auf der Zeitleiste von Oeffnung bis Schluss liegt, in Prozent. */
    fun <T> timelineSegments(
        belegungen: List<T>,
        openingMinutes: Int,
        closingMinutes: Int,
    ): List<TimelineSegment> where T : Zeitraum, T : Belegungsmerkmale {
        val spanne = closingMinutes - openingMinutes
        if (spanne <= 0) return emptyList()
        return belegungen.mapNotNull { b ->
            val von = maxOf(openingMinutes, Zeit.minutesOf(b.beginn))
            val bis = minOf(closingMinutes, Zeit.minutesOf(b.ende))
            if (bis <= von) return@mapNotNull null
            TimelineSegment(
                left = (von - openingMinutes).toDouble() / spanne * 100,
                width = (bis - von).toDouble() / spanne * 100,
                art = occupancyKind(b),
            )
        }
    }

    /** Position einer Minute auf derselben Zeitleiste, in Prozent (0 bis 100). */
    fun timelinePosition(minute: Int, openingMinutes: Int, closingMinutes: Int): Double {
        val spanne = closingMinutes - openingMinutes
        if (spanne <= 0) return 0.0
        return ((minute - openingMinutes).toDouble() / spanne * 100).coerceIn(0.0, 100.0)
    }

    // ---- Benachrichtigungen (Symbol, Ziel, Titel: Benachrichtigungen.kt) ----

    data class Gruppe<T>(val label: String, val items: List<T>)

    /**
     * Nachrichten nach Tagen gruppiert (Berlin): Heute, Gestern, Diese Woche
     * (die letzten sieben Tage), Früher. Leere Gruppen fallen weg.
     */
    fun <T : Benachrichtigungsdaten> groupNotifications(liste: List<T>, now: Instant = Instant.now()): List<Gruppe<T>> {
        val labels = listOf("Heute", "Gestern", "Diese Woche", "Früher")
        val gruppen = List(labels.size) { mutableListOf<T>() }
        for (n in liste) {
            val tage = Zeit.datum(n.angelegtAm)?.let { Zeit.tageZwischen(it, now) } ?: 0
            val i = when {
                tage <= 0 -> 0
                tage == 1 -> 1
                tage < 7 -> 2
                else -> 3
            }
            gruppen[i] += n
        }
        return labels.indices.filter { gruppen[it].isNotEmpty() }.map { Gruppe(labels[it], gruppen[it]) }
    }
}
