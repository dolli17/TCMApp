/*
 * Was Home zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/home.tsx und HomeLogik.swift
 * der iOS-App, ohne Compose - damit sich jeder Satz ohne Geraet und ohne Netz
 * pruefen laesst (HomeLogikTest). Die Bildschirme setzen nur noch zusammen.
 */

package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.KreisTermin
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TerminPerson
import de.tcmuckensturm.kern.TimelineSegment
import de.tcmuckensturm.kern.Veranstaltungen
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
    /** Kennung der angemeldeten Person (ich().person.id); ohne null. */
    val selbstId: String? = null,
    /** Die Termine der vertretenen Personen (art = vertretung), je mit ihrem Kopf abgefragt. */
    val vertreten: List<VertreteneTermine> = emptyList(),
    /**
     * Ob die angemeldete Person Mitglied ist (ich().mitglied). Ohne
     * Mitgliedschaft fragt Home die RPCs fuer Mitglieder nicht und zeigt
     * statt Buchen, Jetzt frei und Offene Spiele einen ruhigen Hinweis
     * (TCM-97, wie apps/web/src/app/page.tsx). Ohne Antwort von ich() true.
     */
    val mitglied: Boolean = true,
)

/**
 * Was eine vertretene Person (ein Kind) vorhat: ihre Buchungen und die
 * Veranstaltungen, fuer die sie angemeldet ist. Entscheidung von Lucas
 * (10.12.2026), wie VertreteneTermine in HomeLogik.swift: die Startseite
 * zeigt sie mit dem Namen am Termin; ein Tipp wechselt den Umschalter auf
 * diese Person. Zahler erscheinen nicht. Schlaegt eine Abfrage fehl, sind
 * die Listen dieser Person leer; die eigenen Termine bleiben.
 */
data class VertreteneTermine(
    val person: IchPerson,
    val buchungen: List<MeineBuchung> = emptyList(),
    val events: List<MitgliedEvent> = emptyList(),
)

/** Eine Veranstaltung, zu der Vertretene angemeldet sind (oder warten), mit ihrem Stand je Person. */
data class KreisEvent(
    val event: MitgliedEvent,
    /** Person und ihr mein_stand ("angemeldet", "wartend"), in der Reihenfolge der Personen. */
    val fuer: List<Pair<IchPerson, String?>>,
)

data class FreiKarte(
    val id: String,
    val name: String,
    val bis: String,
    val segmente: List<TimelineSegment>,
    /** Marke fuer jetzt, in Prozent */
    val jetzt: Double,
)

object HomeLogik {
    /** Feste Zeit fuer die Vorschau ohne Sitzung: Montag, 28.09.2026, 14:00 in Berlin. */
    val VORSCHAU_JETZT: Instant = Instant.parse("2026-09-28T12:00:00Z")

    // ---- Termine im Kreis (Teil 22, N-h) -------------------------------------

    /**
     * Die kommenden Buchungen der angemeldeten Person und aller Vertretenen,
     * zusammengefuehrt nach termineImKreis (Golden File): ein geteilter Termin
     * steht einmal da, bei der ersten Person (die eigene zuerst), die anderen
     * in `auch`. Der Schluessel ist die Belegung.
     */
    fun kreisTermine(
        eigene: List<MeineBuchung>,
        selbst: TerminPerson,
        vertreten: List<VertreteneTermine>,
        jetzt: Instant,
    ): List<KreisTermin<MeineBuchung>> = Startseite.termineImKreis(
        listOf(selbst to eigene) + vertreten.map { terminPerson(it.person) to it.buchungen },
        { it.belegungId },
        jetzt,
    )

    /** Die eigene Person im Kreis; ohne Kennung eine, die mit keinem Kind zusammenfaellt. */
    fun selbst(selbstId: String?, name: MeinName?): TerminPerson = TerminPerson(selbstId ?: "", name?.vorname ?: "", selbst = true)

    fun terminPerson(p: IchPerson): TerminPerson = TerminPerson(p.id, p.vorname, selbst = false)

    /** Kennung in Listen: Person und Termin, damit Geschwister im selben Termin nicht zusammenfallen. */
    fun kennung(t: KreisTermin<MeineBuchung>): String = t.kennung { it.belegungId }

    /** Der Name am Termin (terminNamen): "Kai", "Kai, Lina"; beim eigenen null. */
    fun fuerText(t: KreisTermin<*>): String? = Startseite.terminNamen(t)

    /** Der Avatar am Termin: die Initialen der Person, aus deren Liste er kommt. */
    fun kreisInitialen(t: KreisTermin<*>, name: MeinName?, vertreten: List<VertreteneTermine>): String {
        if (t.person.selbst) return initialen(name)
        val p = vertreten.firstOrNull { it.person.id == t.person.id }?.person
        return initialen("${p?.vorname ?: t.person.vorname} ${p?.nachname ?: ""}".trim())
    }

    /** Wer gebucht hat, aus Sicht der Person, aus deren Liste der Termin kommt (bin_bucher gilt fuer sie). */
    fun gebuchtText(t: KreisTermin<*>): String = if (t.person.selbst) "Du hast gebucht" else "${t.person.vorname} hat gebucht"

    /** Unten auf der Karte: "mit A, B", "Du hast gebucht"/"Kai hat gebucht" oder "von X". */
    fun mitText(t: KreisTermin<MeineBuchung>): String {
        val b = t.termin
        val mit = mitNamen(b)
        if (mit.isNotEmpty()) return "mit ${mit.joinToString(", ")}"
        if (b.binBucher == true) return gebuchtText(t)
        return "von ${b.bucherName ?: ""}"
    }

    /** Fuer den Screenreader: "Termin von Kai: Morgen, 17:00 – 18:00, Platz 2 · Einzel". */
    fun kreisLabel(t: KreisTermin<MeineBuchung>, jetzt: Instant): String {
        val namen = fuerText(t) ?: return terminLabel(t.termin, jetzt)
        return "Termin von $namen: ${Startseite.bookingKicker(t.termin.beginn, t.termin.ende, jetzt)}, " +
            "${zeitSpanne(t.termin)}, ${terminArt(t.termin)}"
    }

    /**
     * Wohin ein Tipp den Umschalter stellt: auf die Person des Termins, wenn
     * nicht schon fuer sie gehandelt wird; sonst bleibt er (null).
     */
    fun wechselZiel(person: TerminPerson, handelnd: String?): String? = person.id.takeIf { it.isNotEmpty() && it != handelnd }

    /**
     * Unter der grossen Karte: die weiteren Termine der Vertretenen als eigene
     * Zeilen, je Person hoechstens einer, ihr naechster (Teil 23, Z-i), und
     * hoechstens drei Zeilen. Massgeblich ist die erste Person des Termins
     * (`person`, nicht `auch`). Der Rest steht als "und N weitere Termine".
     */
    fun aufteilen(kreis: List<KreisTermin<MeineBuchung>>): Triple<KreisTermin<MeineBuchung>?, List<KreisTermin<MeineBuchung>>, Int> {
        val erster = kreis.firstOrNull() ?: return Triple(null, emptyList(), 0)
        val rest = kreis.drop(1)
        val zeilen = rest.filter { fuerText(it) != null }.distinctBy { it.person.id }.take(3)
        return Triple(erster, zeilen, rest.size - zeilen.size)
    }

    /**
     * Veranstaltungen, fuer die Vertretene angemeldet sind oder warten, nicht
     * abgesagt und nicht vorbei; eine Veranstaltung mehrerer Geschwister steht
     * einmal da. Die naechsten `n`, nach Beginn.
     */
    fun vertreteneEvents(vertreten: List<VertreteneTermine>, jetzt: Instant, n: Int = 3): List<KreisEvent> {
        val nachId = LinkedHashMap<String, KreisEvent>()
        for (v in vertreten) {
            for (e in v.events) {
                if (!Veranstaltungen.eventIchDabei(e) || e.stand == "abgesagt" || Veranstaltungen.eventVorbei(e, jetzt)) continue
                val schon = nachId[e.id]
                nachId[e.id] = if (schon == null) {
                    KreisEvent(e, listOf(v.person to e.meinStand))
                } else if (schon.fuer.none { it.first.id == v.person.id }) {
                    schon.copy(fuer = schon.fuer + (v.person to e.meinStand))
                } else {
                    schon
                }
            }
        }
        return nachId.values.sortedBy { Zeit.datum(it.event.beginn) ?: Instant.MAX }.take(n)
    }

    /**
     * "Kai", "Kai (Warteliste), Lina": wer, und wer nur auf der Warteliste steht,
     * in der Reihenfolge der Personen. Die Regel liegt im Kern
     * (Startseite.eventFuerText, gegen packages/core/golden/eventFuerText.json).
     */
    fun eventFuerText(k: KreisEvent): String = Startseite.eventFuerText(k.fuer.map { (p, stand) -> p.vorname to stand })

    fun eventKreisLabel(k: KreisEvent): String {
        val (datum, titel) = eventStreifen(k.event)
        return "Veranstaltung von ${eventFuerText(k)}: $datum, $titel"
    }

    fun titel(vorname: String?): String = if (!vorname.isNullOrEmpty()) "Hallo, $vorname" else "Hallo"

    /** "17:00 – 18:00" in Berliner Zeit */
    fun zeitSpanne(t: Zeitraum): String =
        "${Zeit.minutesToTime(Zeit.minutesOf(t.beginn))} – ${Zeit.minutesToTime(Zeit.minutesOf(t.ende))}"

    /** Zeile unten auf der Terminkarte: "mit A, B", "Du hast gebucht" oder "von X". */
    fun mitText(t: MeineBuchung): String {
        val mit = t.spieler.orEmpty().filterNotNull().filter { it.isNotEmpty() && it != t.bucherName }
        if (mit.isNotEmpty()) return "mit ${mit.joinToString(", ")}"
        if (t.binBucher == true) return "Du hast gebucht"
        return "von ${t.bucherName ?: ""}"
    }

    /** Unter dem Titel: "Mittwoch, 18. November · TC Muckensturm" (Berliner Zeit). */
    fun datumszeile(jetzt: Instant): String = "${Zeit.heuteLang(jetzt)} · TC Muckensturm"

    /** Kopf und Marker des naechsten Termins: aus "Heute · in 4 Stunden" wird ("Heute", "in 4 Stunden"). */
    fun terminKicker(t: MeineBuchung, jetzt: Instant): Pair<String, String?> {
        val teile = Startseite.bookingKicker(t.beginn, t.ende, jetzt).split(" · ")
        return teile.first() to teile.drop(1).joinToString(" · ").ifEmpty { null }
    }

    /** "Platz 3 · mit Jonas Weber" */
    fun terminOrt(t: MeineBuchung): String = "${t.platzName ?: ""} · ${mitText(t)}"

    fun terminLabel(t: MeineBuchung, jetzt: Instant): String =
        "Dein Termin: ${Startseite.bookingKicker(t.beginn, t.ende, jetzt)}, ${zeitSpanne(t)}, ${terminOrt(t)}"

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
                name = d.plaetze.firstOrNull { it.id == f.courtId }?.name ?: "",
                bis = Zeit.minutesToTime(f.untilMinute),
                segmente = Startseite.timelineSegments(d.belegung.filter { it.platzId == f.courtId }, auf, zu),
                jetzt = marke,
            )
        }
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

    /** "Alle als gelesen" erscheint nur, solange etwas hervorgehoben ist. */
    fun zeigeAlleGelesen(liste: List<Benachrichtigung>?, alleGesehen: Boolean): Boolean =
        !alleGesehen && liste.orEmpty().any { it.gelesenAm == null }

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

    /** Die Mitspieler ohne den, der gebucht hat - dieselben wie in mitText. */
    fun mitNamen(t: MeineBuchung): List<String> =
        t.spieler.orEmpty().filterNotNull().filter { it.isNotEmpty() && it != t.bucherName }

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
