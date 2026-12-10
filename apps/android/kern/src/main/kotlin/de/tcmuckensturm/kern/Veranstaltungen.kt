/*
 * Veranstaltungen fuer Mitglieder
 *
 * Portierung aus packages/core/src/veranstaltungen-mitglieder.ts und
 * veranstaltungen.ts, wie Kern/Veranstaltungen.swift der iOS-App: die
 * naechsten zwei fuer "Demnächst im Verein", die Liste nach Monat, die Texte
 * der Karte (Datumskachel, Zeit und Ort, fette Zeile, eigener Stand) und das
 * Detail (Eckdaten, Belegung, Knoepfe, Hinweise). Ob eine Anmeldung klappt,
 * entscheiden die RPCs; hier steht nur, was die Oberflaeche anbietet und wie
 * sie es sagt. Gepruefte Faelle: packages/core/golden/event*.json
 * (VereinGoldenTest).
 */

package de.tcmuckensturm.kern

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Eine Zeile aus veranstaltungen_fuer_mich(). Optional ist, was nicht offensichtlich Pflicht ist (app-api.md). */
@Serializable
data class MitgliedEvent(
    val id: String,
    /** Enum veranstaltungsart: fest, termin, arbeitseinsatz */
    val art: String? = null,
    /** Enum veranstaltungsstand: entwurf, veroeffentlicht, abgesagt */
    val stand: String? = null,
    val titel: String? = null,
    val beschreibung: String? = null,
    val ort: String? = null,
    val beginn: String,
    val ende: String? = null,
    @SerialName("mit_anmeldung") val mitAnmeldung: Boolean? = null,
    val anmeldeschluss: String? = null,
    val plaetze: Int? = null,
    @SerialName("begleitpersonen_erlaubt") val begleitpersonenErlaubt: Boolean? = null,
    @SerialName("gebuehr_cent") val gebuehrCent: Int? = null,
    /** numeric kommt als Zahl, manche Wege liefern Text */
    @Serializable(with = ZahlOderText::class)
    val stunden: Double? = null,
    val personen: Int? = null,
    val warteliste: Int? = null,
    /** Enum anmeldestand: angemeldet, wartend, abgemeldet */
    @SerialName("mein_stand") val meinStand: String? = null,
    @SerialName("meine_begleitpersonen") val meineBegleitpersonen: Int? = null,
    @SerialName("meine_bemerkung") val meineBemerkung: String? = null,
    @Serializable(with = ZahlOderText::class)
    @SerialName("meine_stunden") val meineStunden: Double? = null,
    /** Die Gebuehr der eigenen Anmeldung; die Forderung entsteht erst nach dem Anmeldeschluss. */
    @SerialName("meine_gebuehr_cent") val meineGebuehrCent: Int? = null,
    @SerialName("meine_forderung_id") val meineForderungId: String? = null,
    /** Enum forderungsstand der eigenen Forderung, solange es eine gibt */
    @SerialName("meine_forderung_stand") val meineForderungStand: String? = null,
)

enum class EventTon { GELB, GRUEN, BLAU, GRAU, ROT;

    /** Der Name wie in @tcm/core ("gelb", "gruen" ...). */
    val wert: String get() = name.lowercase()
}

data class MeineMarke(val text: String, val ton: EventTon)

/** Kommende bzw. vergangene Veranstaltungen eines Monats. */
data class EventMonat(
    /** "2026-11" */
    val schluessel: String,
    /** "November 2026" */
    val titel: String,
    val events: List<MitgliedEvent>,
)

/** Datumskachel der Karte: ("06", "Nov"). */
data class DatumKachel(val tag: String, val monat: String)

object Veranstaltungen {
    /** EVENT_KIND_LABEL, Reihenfolge wie im Enum veranstaltungsart */
    val artLabel = mapOf("fest" to "Fest", "termin" to "Termin", "arbeitseinsatz" to "Arbeitseinsatz")
    val artTon = mapOf("fest" to EventTon.GELB, "termin" to EventTon.BLAU, "arbeitseinsatz" to EventTon.GRAU)

    /** FORDERUNGSSTAND (forderungen.ts): Stand einer Forderung in Worten */
    val forderungsstand = mapOf(
        "offen" to "Offen", "angekuendigt" to "Angekündigt", "im_einzug" to "Im Einzug", "bezahlt" to "Bezahlt",
        "erlassen" to "Erlassen", "storniert" to "Storniert", "ruecklaeufer" to "Rückläufer", "zur_klaerung" to "Zur Klärung",
    )

    private fun zeit(e: MitgliedEvent): Instant = Zeit.datum(e.beginn) ?: Instant.MAX

    /** Vorbei ist eine Veranstaltung mit ihrem Ende, ohne Ende mit dem Beginn. */
    fun eventVorbei(e: MitgliedEvent, now: Instant): Boolean {
        val ende = Zeit.datum(e.ende ?: e.beginn) ?: return false
        return ende < now
    }

    /** Ab wann die Anmeldung feststeht: Anmeldeschluss, sonst Beginn. */
    fun eventSchluss(e: MitgliedEvent): String = e.anmeldeschluss ?: e.beginn

    fun eventSchlussVorbei(e: MitgliedEvent, now: Instant): Boolean {
        val schluss = Zeit.datum(eventSchluss(e)) ?: return false
        return schluss <= now
    }

    fun eventBegonnen(e: MitgliedEvent, now: Instant): Boolean {
        val beginn = Zeit.datum(e.beginn) ?: return false
        return beginn <= now
    }

    fun eventIchDabei(e: MitgliedEvent): Boolean = e.meinStand == "angemeldet" || e.meinStand == "wartend"

    fun eventAnmeldbar(e: MitgliedEvent, now: Instant): Boolean =
        e.stand == "veroeffentlicht" && e.mitAnmeldung == true && !eventSchlussVorbei(e, now) && !eventIchDabei(e)

    /** Die naechsten n veroeffentlichten Veranstaltungen fuer die Startseite. */
    fun eventDemnaechst(liste: List<MitgliedEvent>, now: Instant, n: Int = 2): List<MitgliedEvent> =
        liste.filter { it.stand == "veroeffentlicht" && !eventVorbei(it, now) }
            // sortedBy ist stabil: gleiche Zeiten bleiben in der Reihenfolge der Liste
            .sortedBy(::zeit)
            .take(n)

    /** "19:00" -> "19", "23:30" bleibt (Intl mit zweistelliger Stunde, also "09"). */
    fun uhr(d: Instant): String {
        val z = d.atZone(Zeit.berlinZone)
        val h = "%02d".formatiert(z.hour)
        return if (z.minute == 0) h else "$h:${"%02d".formatiert(z.minute)}"
    }

    fun uhrSpanne(beginn: String, ende: String?): String {
        val a = Zeit.datum(beginn) ?: return ""
        val b = ende?.let(Zeit::datum) ?: return "${uhr(a)} Uhr"
        if (Zeit.berlinDay(a) != Zeit.berlinDay(b)) return "ab ${uhr(a)} Uhr"
        return "${uhr(a)}–${uhr(b)} Uhr"
    }

    /** "Fr 19 Uhr · Clubhaus", "Sa 09–13 Uhr · Anlage" */
    fun eventKartenZeit(e: MitgliedEvent): String {
        val a = Zeit.datum(e.beginn) ?: return ""
        val zeit = "${Zeit.kurzerWochentag(a)} ${uhrSpanne(e.beginn, e.ende)}"
        val ort = e.ort
        return if (!ort.isNullOrEmpty()) "$zeit · $ort" else zeit
    }

    /** Datumskachel: Tag zweistellig und Monat kurz ("06", "Nov") */
    fun eventDatumKachel(beginn: String): DatumKachel {
        val d = Zeit.datum(beginn) ?: return DatumKachel("", "")
        val z = d.atZone(Zeit.berlinZone)
        return DatumKachel("%02d".formatiert(z.dayOfMonth), Zeit.monateKurz[z.monthValue - 1])
    }

    /** Stunden deutsch: 3 -> "3", 2.5 -> "2,5". */
    fun stundenText(h: Double): String {
        val gerundet = Math.round(h * 100) / 100.0
        if (gerundet == Math.rint(gerundet)) return gerundet.toLong().toString()
        return gerundet.toString().replace('.', ',')
    }

    /** Freie Plaetze, ohne Grenze null. */
    fun eventFrei(e: MitgliedEvent): Int? {
        val max = e.plaetze ?: return null
        return maxOf(0, max - (e.personen ?: 0))
    }

    private fun plaetzeFreiText(frei: Int): String {
        if (frei == 0) return "ausgebucht · Warteliste"
        return "noch $frei ${if (frei == 1) "Platz" else "Plätze"} frei"
    }

    /** Die fette Zeile der Karte ("18,00 € p. P. · noch 18 Plätze frei", "Ohne Anmeldung" ...). */
    fun eventKartenZeile(e: MitgliedEvent, now: Instant): String {
        if (e.stand == "abgesagt") return "Abgesagt"
        val vorbei = eventVorbei(e, now)
        val personen = e.personen ?: 0

        val h = e.stunden
        if (e.art == "arbeitseinsatz" && h != null && h != 0.0) {
            val stunden = "${stundenText(h)} Std. Arbeitsdienst"
            if (e.mitAnmeldung != true) return stunden
            val belegt = e.plaetze?.let { "$personen von $it Plätzen" } ?: "$personen angemeldet"
            return "$stunden · $belegt"
        }

        if (e.mitAnmeldung != true) return "Ohne Anmeldung"
        val teile = mutableListOf<String>()
        val fee = e.gebuehrCent
        if (fee != null && fee != 0) teile += "${Geld.formatCents(fee)} p. P."
        val frei = eventFrei(e)
        val schluss = e.anmeldeschluss?.let(Zeit::datum)
        teile += when {
            vorbei -> if (personen == 1) "1 Person war dabei" else "$personen Personen waren dabei"
            eventSchlussVorbei(e, now) -> "Anmeldung geschlossen"
            frei != null -> plaetzeFreiText(frei)
            schluss != null -> "Anmeldung bis ${Zeit.tagMonat(schluss)}"
            else -> "Anmeldung offen"
        }
        return teile.joinToString(" · ")
    }

    /** Der eigene Stand als Marke; mit aufforderung (Startseite) auch "Anmelden". */
    fun eventMeineMarke(e: MitgliedEvent, now: Instant, aufforderung: Boolean = false): MeineMarke? {
        if (e.stand == "abgesagt") return null
        if (e.meinStand == "angemeldet") {
            val b = e.meineBegleitpersonen ?: 0
            return MeineMarke(if (b > 0) "Angemeldet · ${1 + b}" else "Angemeldet", EventTon.GRUEN)
        }
        if (e.meinStand == "wartend") return MeineMarke("Warteliste", EventTon.GELB)
        if (aufforderung && eventAnmeldbar(e, now)) return MeineMarke("Anmelden", EventTon.GELB)
        return null
    }

    // ---- Liste --------------------------------------------------------------

    /**
     * Kommende (bzw. mit vergangen: vergangene) Veranstaltungen nach Monat.
     * Kommendes der Reihe nach, Vergangenes neueste zuerst. Gleiche Zeiten
     * bleiben in der Reihenfolge der Liste (Array.sort in JavaScript ist stabil).
     */
    fun eventMonatsGruppen(liste: List<MitgliedEvent>, now: Instant, vergangen: Boolean = false): List<EventMonat> {
        val gefiltert = liste.filter { it.stand != "entwurf" && eventVorbei(it, now) == vergangen }
        val auswahl = if (vergangen) gefiltert.sortedByDescending(::zeit) else gefiltert.sortedBy(::zeit)
        val gruppen = mutableListOf<EventMonat>()
        for (e in auswahl) {
            val d = Zeit.datum(e.beginn) ?: continue
            val schluessel = Zeit.berlinDay(d).take(7)
            val letzte = gruppen.lastOrNull()
            if (letzte?.schluessel == schluessel) {
                gruppen[gruppen.lastIndex] = letzte.copy(events = letzte.events + e)
            } else {
                gruppen += EventMonat(schluessel, "${Zeit.monatLang(d)} ${Zeit.jahr(d)}", listOf(e))
            }
        }
        return gruppen
    }

    // ---- Detail -------------------------------------------------------------

    /** "06.11." */
    fun eventTagKurz(iso: String): String = Zeit.datum(iso)?.let(Zeit::tagMonat) ?: ""

    /** "Freitag, 6. November · 19–23:30 Uhr" */
    fun eventLangeZeit(beginn: String, ende: String?): String {
        val a = Zeit.datum(beginn) ?: return ""
        return "${Zeit.heuteLang(a)} · ${uhrSpanne(beginn, ende)}"
    }

    /** "Fr 06.11.2026" */
    private fun tagMitJahr(d: Instant): String {
        val z = d.atZone(Zeit.berlinZone)
        return "${Zeit.kurzerWochentag(d)} ${"%02d.%02d.%04d".formatiert(z.dayOfMonth, z.monthValue, z.year)}"
    }

    /** "Fr 06.11.2026 · 19–23:30 Uhr", mehrtaegig "Fr 06.11.2026, 19 Uhr – Sa 07.11.2026, 02 Uhr". */
    fun eventZeitText(beginn: String, ende: String?): String {
        val a = Zeit.datum(beginn) ?: return ""
        val tagA = tagMitJahr(a)
        val b = ende?.let(Zeit::datum) ?: return "$tagA · ${uhr(a)} Uhr"
        if (Zeit.berlinDay(a) == Zeit.berlinDay(b)) return "$tagA · ${uhr(a)}–${uhr(b)} Uhr"
        return "$tagA, ${uhr(a)} Uhr – ${tagMitJahr(b)}, ${uhr(b)} Uhr"
    }

    /** Die Statusmarke: "Anmeldung offen", "Abgeschlossen", "Abgesagt" ... */
    fun eventStatusMarke(e: MitgliedEvent, now: Instant): MeineMarke = when {
        e.stand == "entwurf" -> MeineMarke("Entwurf", EventTon.GRAU)
        e.stand == "abgesagt" -> MeineMarke("Abgesagt", EventTon.ROT)
        eventVorbei(e, now) -> MeineMarke("Abgeschlossen", EventTon.GRUEN)
        eventBegonnen(e, now) -> MeineMarke("Läuft", EventTon.GELB)
        e.mitAnmeldung != true -> MeineMarke("Veröffentlicht", EventTon.GRAU)
        eventSchlussVorbei(e, now) -> MeineMarke("Anmeldung geschlossen", EventTon.GELB)
        else -> MeineMarke("Anmeldung offen", EventTon.BLAU)
    }

    /** Begleitpersonen und Bemerkung aendern geht bis zum Anmeldeschluss. */
    fun eventAenderbar(e: MitgliedEvent, now: Instant): Boolean =
        e.stand == "veroeffentlicht" && eventIchDabei(e) && !eventSchlussVorbei(e, now)

    /** Abmelden geht bis zum Beginn - nach dem Anmeldeschluss kostet es trotzdem. */
    fun eventAbmeldbar(e: MitgliedEvent, now: Instant): Boolean =
        e.stand == "veroeffentlicht" && eventIchDabei(e) && !eventBegonnen(e, now)

    /** Was eine Anmeldung kostet: Preis pro Person, Begleitpersonen eingerechnet. */
    fun eventGebuehrCents(feeCents: Int?, begleitpersonen: Int): Int =
        (feeCents ?: 0) * (1 + maxOf(0, begleitpersonen))

    /** Wuerde diese Gruppe nur noch auf die Warteliste passen? */
    fun eventNurWarteliste(e: MitgliedEvent, begleitpersonen: Int): Boolean {
        val max = e.plaetze ?: return false
        return (e.personen ?: 0) + 1 + maxOf(0, begleitpersonen) > max
    }

    /** "62 angemeldet · noch 18 frei", ohne Grenze "62 angemeldet". Nur Zahlen, keine Namen. */
    fun eventBelegungText(e: MitgliedEvent): String {
        val teile = mutableListOf("${e.personen ?: 0} angemeldet")
        eventFrei(e)?.let { frei -> teile += if (frei > 0) "noch $frei frei" else "ausgebucht" }
        val w = e.warteliste
        if (w != null && w > 0) teile += "$w auf der Warteliste"
        return teile.joinToString(" · ")
    }

    /** Fuellstand fuer den Balken (0..1), ohne Grenze null. */
    fun eventBelegungAnteil(e: MitgliedEvent): Double? {
        val max = e.plaetze?.takeIf { it != 0 } ?: return null
        return minOf(1.0, (e.personen ?: 0).toDouble() / max)
    }

    /** "Du allein", "Du + 1 Begleitperson", "Du + 2 Begleitpersonen". */
    fun eventPersonenText(begleitpersonen: Int): String {
        if (begleitpersonen <= 0) return "Du allein"
        return "Du + $begleitpersonen ${if (begleitpersonen == 1) "Begleitperson" else "Begleitpersonen"}"
    }

    /** Beschriftung des Anmeldeknopfs: "Verbindlich anmelden · 36,00 €", "Auf die Warteliste". */
    fun eventAnmeldenKnopf(e: MitgliedEvent, begleitpersonen: Int): String {
        if (eventNurWarteliste(e, begleitpersonen)) return "Auf die Warteliste"
        val fee = e.gebuehrCent?.takeIf { it != 0 } ?: return "Anmelden"
        return "Verbindlich anmelden · ${Geld.formatCents(eventGebuehrCents(fee, begleitpersonen))}"
    }

    /** "Abmelden (bis 30.10. kostenlos)", nach dem Schluss "Abmelden (Gebühr bleibt)". */
    fun eventAbmeldenKnopf(e: MitgliedEvent, now: Instant): String {
        if ((e.gebuehrCent ?: 0) == 0 || e.meinStand == "wartend") return "Abmelden"
        return if (eventSchlussVorbei(e, now)) {
            "Abmelden (Gebühr bleibt)"
        } else {
            "Abmelden (bis ${eventTagKurz(eventSchluss(e))} kostenlos)"
        }
    }

    /**
     * Der Hinweis zur Gebuehr vor dem Anmelden. Die Gebuehr wird nach dem
     * Anmeldeschluss faellig; bis dahin ist Abmelden kostenlos, danach bleibt sie.
     */
    fun eventGebuehrHinweis(e: MitgliedEvent): String? {
        val fee = e.gebuehrCent?.takeIf { it != 0 } ?: return null
        val begleit = if (e.begleitpersonenErlaubt == true) " – auch für jede Begleitperson" else ""
        return "${Geld.formatCents(fee)} pro Person$begleit. Die Gebühr wird nach dem Anmeldeschluss am " +
            "${eventTagKurz(eventSchluss(e))} fällig und per Lastschrift eingezogen. " +
            "Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr."
    }

    /** Der Stand auf der Warteliste: "Platz 2 von 3 auf der Warteliste. ..." */
    fun eventWartelisteText(platz: Int?, laenge: Int): String {
        val wo = platz?.let { "Platz $it von ${maxOf(it, laenge)}" } ?: "Du stehst"
        return "$wo auf der Warteliste. Wird ein Platz frei, rückst du bis zum Anmeldeschluss automatisch nach."
    }

    /**
     * Die eigene Gebuehr nach der Anmeldung: vor dem Lauf Betrag und Faelligkeit,
     * danach der Stand der Forderung. Ohne Gebuehr null.
     */
    fun eventMeineGebuehrText(e: MitgliedEvent): String? {
        val betrag = e.meineGebuehrCent?.takeIf { it != 0 }?.let(Geld::formatCents) ?: return null
        val stand = e.meineForderungStand
        if (stand.isNullOrEmpty()) return "$betrag · wird nach dem Anmeldeschluss am ${eventTagKurz(eventSchluss(e))} fällig"
        return "$betrag · ${forderungsstand[stand] ?: stand}"
    }
}
