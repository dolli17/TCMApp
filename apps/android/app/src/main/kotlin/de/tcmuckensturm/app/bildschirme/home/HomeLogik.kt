/*
 * Was Home zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/home.tsx und HomeLogik.swift
 * der iOS-App, ohne Compose - damit sich jeder Satz ohne Geraet und ohne Netz
 * pruefen laesst (HomeLogikTest). Die Bildschirme setzen nur noch zusammen.
 */

package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.bildschirme.plaetze.Platzwunsch
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TimelineSegment
import de.tcmuckensturm.kern.Zeit
import de.tcmuckensturm.kern.Zeitraum
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException

/**
 * Ergebnis eines Abschnitts, der fuer sich laedt: ein Wert oder ein Fehlertext.
 * Schlaegt einer fehl, steht dort der Fehler, und der Rest bleibt gefuellt.
 */
sealed interface Abschnitt<out T> {
    val wert: T?
    val fehler: String?

    data class Wert<out T>(override val wert: T) : Abschnitt<T> {
        override val fehler: String? get() = null
    }

    data class Fehler(override val fehler: String) : Abschnitt<Nothing> {
        override val wert: Nothing? get() = null
    }

    companion object {
        suspend fun <T> von(laden: suspend () -> T): Abschnitt<T> = try {
            Wert(laden())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Fehler(Meldung.aus(e).text)
        }
    }
}

/** Was "Jetzt frei" braucht - vier Quellen; fehlt eine, fehlt der Abschnitt. */
data class FreiDaten(
    val heute: String,
    val plaetze: List<AktiverPlatz>,
    val belegung: List<TagesBelegung>,
    val einstellungen: Buchungsregeln?,
    val dauer: Int,
)

data class HomeInhalt(
    val name: MeinName?,
    val termine: Abschnitt<List<MeineBuchung>>,
    val frei: Abschnitt<FreiDaten>,
    val offen: Abschnitt<List<OffenesSpiel>>,
    val events: Abschnitt<List<MitgliedEvent>>,
    /**
     * Ob die angemeldete Person Mitglied ist (ich().mitglied). Ohne
     * Mitgliedschaft fragt Home die RPCs fuer Mitglieder nicht und zeigt
     * statt Buchen, Jetzt frei und Offene Spiele einen ruhigen Hinweis
     * (TCM-97, wie apps/web/src/app/page.tsx). Ohne Antwort von ich() true.
     */
    val mitglied: Boolean = true,
)

data class FreiKarte(
    val id: String,
    val name: String,
    val minute: Int,
    val bis: String,
    val segmente: List<TimelineSegment>,
    /** Marke fuer jetzt, in Prozent */
    val jetzt: Double,
)

object HomeLogik {
    /** Feste Zeit fuer die Vorschau ohne Sitzung: Montag, 28.09.2026, 14:00 in Berlin. */
    val VORSCHAU_JETZT: Instant = Instant.parse("2026-09-28T12:00:00Z")

    fun titel(vorname: String?): String = if (!vorname.isNullOrEmpty()) "Hallo, $vorname" else "Hallo"

    /** "17:00 – 18:00" in Berliner Zeit */
    fun zeitSpanne(t: Zeitraum): String =
        "${Zeit.minutesToTime(Zeit.minutesOf(t.beginn))} – ${Zeit.minutesToTime(Zeit.minutesOf(t.ende))}"

    /** Der gelbe Marker am Termin, den man selbst gebucht hat. */
    const val GEBUCHT = "Du hast gebucht"

    /** Zeile unten auf der Terminkarte: "mit A, B", ohne Namen "Du hast gebucht" oder "Du spielst mit". */
    fun mitText(t: MeineBuchung, ich: MeinName?): String {
        val mit = mitNamen(t, ich)
        if (mit.isNotEmpty()) return "mit ${mit.joinToString(", ")}"
        return if (t.binBucher == true) GEBUCHT else "Du spielst mit"
    }

    /** Unter dem Titel: "Mittwoch, 18. November · TC Muckensturm" (Berliner Zeit). */
    fun datumszeile(jetzt: Instant): String = "${Zeit.heuteLang(jetzt)} · TC Muckensturm"

    /** Kopf und Marker des naechsten Termins: aus "Heute · in 4 Stunden" wird ("Heute", "in 4 Stunden"). */
    fun terminKicker(t: MeineBuchung, jetzt: Instant): Pair<String, String?> {
        val teile = Startseite.bookingKicker(t.beginn, t.ende, jetzt).split(" · ")
        return teile.first() to teile.drop(1).joinToString(" · ").ifEmpty { null }
    }

    /** "Platz 3 · mit Jonas Weber" */
    fun terminOrt(t: MeineBuchung, ich: MeinName?): String = "${t.platzName ?: ""} · ${mitText(t, ich)}"

    fun terminLabel(t: MeineBuchung, ich: MeinName?, jetzt: Instant): String =
        "Dein Termin: ${Startseite.bookingKicker(t.beginn, t.ende, jetzt)}, ${zeitSpanne(t)}, ${terminOrt(t, ich)}"

    fun jetztFreiKarten(d: FreiDaten, jetzt: Instant): List<FreiKarte> {
        val auf = Zeit.timeToMinutes(d.einstellungen?.oeffnung ?: "08:00")
        val zu = Zeit.timeToMinutes(d.einstellungen?.schluss ?: "21:00")
        val marke = Startseite.timelinePosition(Zeit.localMinutes(jetzt), auf, zu)
        return Belegung.freeCourtsNow(
            day = d.heute,
            courtIds = d.plaetze.map { it.id },
            openingMinutes = auf,
            closingMinutes = zu,
            slotMinutes = d.einstellungen?.rasterMinuten ?: 30,
            durationMinutes = d.dauer,
            occupied = d.belegung,
            leadDays = d.einstellungen?.vorlaufTage,
            now = jetzt,
        ).map { f ->
            FreiKarte(
                id = f.courtId,
                minute = f.fromMinute,
                name = d.plaetze.firstOrNull { it.id == f.courtId }?.name ?: "",
                bis = Zeit.minutesToTime(f.untilMinute),
                segmente = Startseite.timelineSegments(d.belegung.filter { it.platzId == f.courtId }, auf, zu),
                jetzt = marke,
            )
        }
    }

    /** Erstes Angebot der Startseite, bei belegten Plätzen auch später am selben Tag. */
    fun naechsteZeit(d: FreiDaten, jetzt: Instant): Platzwunsch? {
        val auf = Zeit.timeToMinutes(d.einstellungen?.oeffnung ?: "08:00")
        val zu = Zeit.timeToMinutes(d.einstellungen?.schluss ?: "21:00")
        return d.plaetze.mapNotNull { p ->
            Platzplan.freeGaps(
                d.heute, p.id, auf, zu, d.einstellungen?.rasterMinuten ?: 30, d.dauer,
                d.belegung, d.einstellungen?.vorlaufTage, jetzt,
            ).firstOrNull()
        }.minWithOrNull(compareBy<de.tcmuckensturm.kern.FreeGap> { it.from }.thenByDescending { it.until })
            ?.let { Platzwunsch(d.heute, it.courtId, it.from) }
    }

    /** 90 Minuten nach dem Spiel hat die Getränkekarte Vorrang. */
    fun nachSpiel(termine: List<MeineBuchung>, jetzt: Instant): Boolean =
        termine.none { fortschritt(it, jetzt) != null } && termine.any { t ->
            val ende = Zeit.datum(t.ende) ?: return@any false
            !jetzt.isBefore(ende) && jetzt.isBefore(ende.plusSeconds(90 * 60L))
        }

    /** Unter dem naechsten Termin: "und 1 weiterer Termin", "und 2 weitere Termine". */
    fun weitereTermine(n: Int): String = "und $n ${if (n == 1) "weiterer Termin" else "weitere Termine"}"

    /** Zaehler neben "Jetzt frei": "1 Platz", "3 Plätze" */
    fun freiZaehler(n: Int): String = "$n ${if (n == 1) "Platz" else "Plätze"}"

    /** Hoechstens drei Zeilen unter "Jetzt frei"; der Rest steht in der Belegung. */
    const val FREI_ZEILEN = 3

    /** "Heute, 17:00", "Morgen, 10:00", "Mi, 18:30" */
    fun offenesSpielWann(o: OffenesSpiel, jetzt: Instant): String {
        val tag = Startseite.dayTag(o.beginn, jetzt)
        return "${tag.take(1)}${tag.drop(1).lowercase()}, ${Zeit.minutesToTime(Zeit.minutesOf(o.beginn))}"
    }

    /** Hoechstens drei offene Spiele. */
    fun offeneSpiele(liste: List<OffenesSpiel>): List<OffenesSpiel> = liste.take(3)

    /** "Doppel · Platz 2 · Erika Muster"; beim eigenen Spiel "… · dein Spiel". */
    fun offenesSpielZeile(o: OffenesSpiel, eigenes: Boolean = false): String {
        val name = o.bucherName.orEmpty().trim()
        val wer = if (eigenes) "dein Spiel" else name.ifEmpty { "Jemand" }
        return listOfNotNull(o.artName?.takeIf { it.isNotEmpty() }, "${o.platzName ?: ""} · $wer").joinToString(" · ")
    }

    /** Die Buchungen, die man selbst angelegt hat (fuer "dein Spiel"). */
    fun eigeneBuchungen(termine: List<MeineBuchung>): Set<String> =
        termine.filter { it.binBucher == true }.map { it.belegungId }.toSet()

    /** An wen sich die Suche richtet: "LK 10–16 · Herren", "bis LK 16", "Damen"; ohne Einschraenkung null. */
    fun offenesSpielFilter(o: OffenesSpiel): String? = o.suchfilter.zusatz

    // ---- Nachrichten und Glocke ---------------------------------------------

    /** Fuer den Screenreader: "Neu: Titel. Text. vor 5 Min." */
    fun nachrichtLabel(n: Benachrichtigung, neu: Boolean, jetzt: Instant): String =
        "${if (neu) "Neu: " else ""}${n.anzeigeTitel}. ${n.text ?: ""}. ${Startseite.relativeTimeLabel(n.angelegtAm, jetzt)}"

    /** Die Zahl an der Glocke: ab zehn "9+". */
    fun glockenZahl(ungelesen: Int): String = if (ungelesen > 9) "9+" else ungelesen.toString()

    fun glockenLabel(ungelesen: Int): String =
        if (ungelesen > 0) "Benachrichtigungen, $ungelesen ungelesen" else "Benachrichtigungen"

    // ---- Entwurf "hell und luftig" (wie HomeLogik.swift) ---------------------

    private val berlin = java.time.ZoneId.of("Europe/Berlin")
    private val monateKurz = listOf("JAN", "FEB", "MÄRZ", "APR", "MAI", "JUNI", "JULI", "AUG", "SEPT", "OKT", "NOV", "DEZ")

    /** Klein ueber dem Gruss: "Mittwoch, 18. November" (Berliner Zeit); der Kopf setzt es in Grossbuchstaben. */
    fun kopfDatum(jetzt: Instant): String = Zeit.heuteLang(jetzt)

    /** Die Datumskachel: ("NOV", "18") in Berliner Zeit. */
    fun datumKachel(startsAt: String): Pair<String, String> {
        val d = Zeit.datum(startsAt)?.atZone(berlin) ?: return "" to ""
        return monateKurz[d.monthValue - 1] to "%02d".format(d.dayOfMonth)
    }

    /** Wochentag und Tag ("DO", "19") in Berliner Zeit, fuer die Kacheln der Spiele und Veranstaltungen. */
    fun wochentagKachel(startsAt: String): Pair<String, String> {
        val d = Zeit.datum(startsAt) ?: return "" to ""
        return Zeit.kurzerWochentag(d).uppercase() to datumKachel(startsAt).second
    }

    /** Wie weit ein laufender Termin ist, 0 bis 1; null, wenn er nicht gerade laeuft. */
    fun fortschritt(t: Zeitraum, jetzt: Instant): Double? {
        val beginn = Zeit.datum(t.beginn) ?: return null
        val ende = Zeit.datum(t.ende) ?: return null
        if (!ende.isAfter(beginn) || beginn.isAfter(jetzt) || !jetzt.isBefore(ende)) return null
        return (jetzt.toEpochMilli() - beginn.toEpochMilli()).toDouble() / (ende.toEpochMilli() - beginn.toEpochMilli())
    }

    /** Zweite Zeile der Terminkarte: "Platz 3 · Einzel"; ohne Art nur der Platz. */
    fun terminArt(t: MeineBuchung): String =
        listOf(t.platzName, t.artName ?: t.titel).mapNotNull { it?.trim() }.filter { it.isNotEmpty() }.joinToString(" · ")

    /**
     * Mit wem man spielt, ohne einen selbst (wie mitspielerNamen im Web, lib/termin.ts).
     *
     * meine_buchungen nennt in `spieler` alle Mitspieler, auch einen selbst; wer
     * gebucht hat, steht nur in `bucher_name`. Ohne eigenen Namen laesst sich der
     * eigene Eintrag nicht finden, dann bleibt nur der Bucher.
     */
    fun mitNamen(t: MeineBuchung, ich: MeinName?): List<String> {
        val spieler = t.spieler.orEmpty().mapNotNull { Platzplan.nichtLeer(it) }
        if (t.binBucher == true) return spieler
        val bucher = listOfNotNull(Platzplan.nichtLeer(t.bucherName))
        // `minus` entfernt nur einen Eintrag: im Doppel kann noch jemand genauso heissen.
        return if (ich == null) bucher else bucher + (spieler - ich.ganz)
    }

    /** Initialen aus einem ganzen Namen: "Jonas Weber" -> "JW", "Cher" -> "C". */
    fun initialen(name: String): String {
        val teile = name.split(" ").filter { it.isNotEmpty() }
        val erste = teile.firstOrNull()?.take(1) ?: ""
        val letzte = if (teile.size > 1) teile.last().take(1) else ""
        return (erste + letzte).uppercase()
    }

    /** Initialen fuer den eigenen Avatar: "MM" */
    fun initialen(name: MeinName?): String =
        if (name == null) "" else (name.vorname.take(1) + name.nachname.take(1)).uppercase()

    /** Uhrzeit links in der Zeile eines offenen Spiels: "18:30" */
    fun uhrzeit(t: Zeitraum): String = Zeit.minutesToTime(Zeit.minutesOf(t.beginn))

    /** Klein unter der Uhrzeit: "heute", "morgen" oder der Wochentag ("Do"). */
    fun offenesSpielTag(o: OffenesSpiel, jetzt: Instant): String {
        val tag = Startseite.dayTag(o.beginn, jetzt)
        return if (tag == "HEUTE" || tag == "MORGEN") tag.lowercase() else tag.take(1) + tag.drop(1).lowercase()
    }

    /** Titel eines offenen Spiels: "Doppel · 1 gesucht"; ohne Zahl nur die Art. */
    fun offenesSpielTitel(o: OffenesSpiel): String {
        val art = o.artName ?: "Spiel"
        val frei = o.frei ?: 0
        return if (frei > 0) "$art · $frei gesucht" else art
    }

    /** "Platz 4 · Martin Keller"; beim eigenen Spiel "Platz 4 · dein Spiel" (ohne die Art, die steht im Titel). */
    fun offenesSpielOrt(o: OffenesSpiel, eigenes: Boolean = false): String {
        val name = o.bucherName.orEmpty().trim()
        return "${o.platzName ?: ""} · ${if (eigenes) "dein Spiel" else name.ifEmpty { "Jemand" }}"
    }

    /** Der Streifen zur naechsten Veranstaltung: "Samstag, 21. November" und der Titel. */
    fun eventStreifen(e: MitgliedEvent): Pair<String, String> =
        (Zeit.datum(e.beginn)?.let { Zeit.heuteLang(it) } ?: "") to (e.titel ?: "")
}
