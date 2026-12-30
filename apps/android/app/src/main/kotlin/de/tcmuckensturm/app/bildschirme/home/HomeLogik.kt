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
import de.tcmuckensturm.app.daten.LetzterStand
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TimelineSegment
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import de.tcmuckensturm.kern.Zeitraum
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException

/**
 * Ergebnis eines Abschnitts, der fuer sich laedt: ein Wert, ein Fehlertext oder noch keines von beiden.
 * Schlaegt einer fehl, steht dort der Fehler, und der Rest bleibt gefuellt.
 */
sealed interface Abschnitt<out T> {
    val wert: T?
    val fehler: String?

    data class Wert<out T>(override val wert: T) : Abschnitt<T> {
        override val fehler: String? get() = null
    }

    /** `ohneAntwort`: Das Netz oder der Server fiel aus ([Meldung.ohneAntwort]). Sonst hat die Datenbank abgelehnt. */
    data class Fehler(override val fehler: String, val ohneAntwort: Boolean = false) : Abschnitt<Nothing> {
        override val wert: Nothing? get() = null
    }

    /** Der Rest steht schon da, dieser Abschnitt wartet auf die frische Antwort. */
    data object Laedt : Abschnitt<Nothing> {
        override val wert: Nothing? get() = null
        override val fehler: String? get() = null
    }

    companion object {
        suspend fun <T> von(laden: suspend () -> T): Abschnitt<T> = try {
            Wert(laden())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Meldung.aus(e).let { Fehler(it.text, it.ohneAntwort) }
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
    /** Die Antwort von ich(), aus der `name` und `mitglied` stammen; null, wenn sie fehlt. */
    val ich: Ich? = null,
    val geladen: Instant = Instant.now(),
    /** Gesetzt, wenn etwas aus einem frueheren Laden stehen blieb, weil diesmal keine Antwort kam. */
    val veraltet: Veraltet? = null,
) {
    /** Etwas blieb ohne Antwort; was die Datenbank ablehnt, zaehlt nicht. */
    val ohneAntwort: Boolean
        get() = veraltet != null || listOf(termine, frei, offen, events).any { it is Abschnitt.Fehler && it.ohneAntwort }

    /** Die Datenbank verweigert etwas davon: Dann soll es auch der naechste Start nicht mehr zeigen. */
    val abgelehnt: Boolean get() = listOf(termine, offen, events).any { it is Abschnitt.Fehler && !it.ohneAntwort }

    /** Nur ein ganz frischer Stand wird fuer den naechsten Start gemerkt. */
    val vollstaendig: Boolean
        get() = veraltet == null && ich != null && listOf(termine, offen, events).all { it is Abschnitt.Wert }

    /**
     * Ohne Antwort bleibt stehen, was vorher da war. Eine Absage der Datenbank gilt dagegen, und "Jetzt frei" bleibt
     * nie alt stehen: Der Platz kann laengst vergeben sein.
     */
    fun ueber(vorher: HomeInhalt?): HomeInhalt {
        if (vorher == null) return this
        val gleiche = if (ich == null) copy(name = vorher.name) else this
        if (mitglied != vorher.mitglied) return gleiche
        val seit = vorher.veraltet?.seit ?: vorher.geladen
        var ausfall: String? = null
        fun <T> bleibt(neu: Abschnitt<T>, alt: Abschnitt<T>): Abschnitt<T> {
            if (neu !is Abschnitt.Fehler || !neu.ohneAntwort || alt !is Abschnitt.Wert) return neu
            ausfall = ausfall ?: neu.fehler
            return alt
        }
        val gesamt = gleiche.copy(
            termine = bleibt(termine, heutig(vorher.termine.wert?.let { kommend(it, geladen) } ?: vorher.termine, seit, geladen)),
            // Die Datenbank nennt nur Spiele, die noch beginnen. Bleibt keines uebrig, heisst das nicht "Gerade sucht niemand".
            offen = bleibt(offen, heutig(vorher.offen.wert?.let { ausstehend(it, geladen) } ?: vorher.offen, seit, geladen)),
            events = bleibt(events, heutig(vorher.events, seit, geladen)),
        )
        return gesamt.copy(veraltet = ausfall?.let { Veraltet(seit, it) })
    }

    companion object {
        /** Was zu dieser Zeit noch gilt; blieb von etwas nichts uebrig, weiss nur die frische Antwort, was jetzt da ist. */
        private fun <T> rest(alle: List<T>, vorbei: (T) -> Boolean): Abschnitt<List<T>> {
            val rest = alle.filterNot(vorbei)
            return if (rest.isEmpty() && alle.isNotEmpty()) Abschnitt.Laedt else Abschnitt.Wert(rest)
        }

        private fun ausstehend(spiele: List<OffenesSpiel>, jetzt: Instant) =
            rest(spiele) { o -> Zeit.datum(o.beginn).let { it == null || !jetzt.isBefore(it) } }

        /** Nach dem Spiel hat die Getraenkekarte noch eine Weile Vorrang (HomeLogik.nachSpiel). */
        private fun kommend(termine: List<MeineBuchung>, jetzt: Instant) = rest(termine) { t ->
            Zeit.datum(t.ende).let { it == null || !jetzt.isBefore(it) && !HomeLogik.nachSpiel(listOf(t), jetzt) }
        }

        /** "Noch nichts geplant" oder "Gerade sucht niemand" gilt nur, wenn es am selben Tag so gemeldet wurde. */
        private fun <T> heutig(alt: Abschnitt<List<T>>, seit: Instant, jetzt: Instant): Abschnitt<List<T>> =
            if (alt.wert?.isEmpty() == true && Zeit.berlinDay(seit) != Zeit.berlinDay(jetzt)) Abschnitt.Laedt else alt

        /** Was beim Start sofort dasteht. Vergangenes faellt weg; was dann offen ist, wartet auf die frische Antwort. */
        fun aus(stand: LetzterStand, jetzt: Instant): HomeInhalt {
            fun <T> heutig(rest: Abschnitt<List<T>>) = heutig(rest, stand.geladen, jetzt)
            return HomeInhalt(
                name = stand.ich.name,
                termine = heutig(kommend(stand.termine, jetzt)),
                frei = Abschnitt.Laedt,
                offen = heutig(ausstehend(stand.offen, jetzt)),
                events = heutig(rest(stand.events) { Veranstaltungen.eventVorbei(it, jetzt) }),
                mitglied = stand.mitglied,
                geladen = stand.geladen,
            )
        }

        /** Die Sitzung gilt gerade nicht, etwa ohne Netz: gar nicht erst fragen, die Datenbank kennte einen nicht. */
        fun ohneVerbindung(mitglied: Boolean): HomeInhalt {
            val fehler = Abschnitt.Fehler(DbFehler.VERBINDUNGSFEHLER_TEXT, ohneAntwort = true)
            return HomeInhalt(null, fehler, fehler, fehler, fehler, mitglied)
        }
    }
}

/** `seit`: von wann das Aelteste ist, `fehler`: woran das Laden scheiterte. */
data class Veraltet(val seit: Instant, val fehler: String)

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

    /** Hinter dem Fehler, wenn noch der fruehere Stand dasteht: "Du siehst den Stand von heute, 14:05 Uhr." */
    fun standText(seit: Instant, jetzt: Instant): String {
        val uhr = "${Zeit.minutesToTime(Zeit.localMinutes(seit))} Uhr"
        return when (Zeit.tageZwischen(seit, jetzt)) {
            0 -> "Du siehst den Stand von heute, $uhr."
            1 -> "Du siehst den Stand von gestern, $uhr."
            else -> "Du siehst den Stand vom ${Zeit.tagMonat(seit)}, $uhr."
        }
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
