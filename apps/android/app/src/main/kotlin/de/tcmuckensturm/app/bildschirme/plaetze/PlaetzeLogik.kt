/*
 * Ansichtslogik des Tabs Plaetze als reine Funktionen
 *
 * Texte und Entscheidungen aus apps/mobile/app/(tabs)/plaetze/index.tsx und
 * src/components/BuchungsFenster.tsx, wie PlaetzeLogik.swift der iOS-App:
 * welche Tage waehlbar sind, wie sie heissen, was im Blatt angeboten wird und
 * was zum Buchen noch fehlt. Die Regeln selbst stehen im Kern (Platzplan,
 * Belegung); hier wird nur zusammengesetzt, was die Ansicht zeigt. Getestet in
 * PlaetzeLogikTest.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.Belegungsmerkmale
import de.tcmuckensturm.kern.BookingTypeInfo
import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.PostgresFehler
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.SuchFuer
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.TimelineKind
import de.tcmuckensturm.kern.Zeit
import de.tcmuckensturm.kern.formatiert
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import kotlin.math.floor

/** Die Datums-Kachel: "MO" und 28, heute "HEUTE". */
data class Kachel(val wochentag: String, val tag: Int)

/** Wer nach einem Wechsel der Spielform noch mitspielt. */
data class Besetzung(val mitglieder: List<String>, val gaeste: List<String>)

object PlaetzeLogik {
    // ---- Tage -------------------------------------------------------------------

    private fun tag(datum: String): LocalDate? = runCatching { LocalDate.parse(datum) }.getOrNull()

    /** "2026-10-29" plus n Tage, als Kalendertag gerechnet. */
    fun verschiebe(datum: String, tage: Int): String = tag(datum)?.plusDays(tage.toLong())?.toString() ?: datum

    /**
     * Die buchbaren Tage: heute und lead_days weitere - dieselbe Zahl, gegen
     * die create_booking prueft. Ein Kalender wuerde Tage anbieten, die die
     * Datenbank ohnehin abweist.
     */
    fun tage(heute: String, vorlauf: Int): List<String> = (0..maxOf(vorlauf, 0)).map { verschiebe(heute, it) }

    /** Wochentag des Kalendertags (0 = Sonntag), unabhaengig von der Zeitzone. */
    private fun wochentag(datum: String): Int = (tag(datum)?.dayOfWeek?.value ?: 0) % 7

    private fun tagMonat(datum: String): String = tag(datum)?.let { "%02d.%02d.".formatiert(it.dayOfMonth, it.monthValue) } ?: ""

    /** Fuer die Tageszeile: "Heute, 13.10.", "Morgen, 14.10." oder "Do., 15.10." */
    fun tageszeile(datum: String, heute: String): String {
        val kurz = tagMonat(datum)
        if (datum == heute) return "Heute, $kurz"
        if (datum == verschiebe(heute, 1)) return "Morgen, $kurz"
        return "${Zeit.wochentageKurz[wochentag(datum)]}., $kurz"
    }

    /** Fuer TalkBack: "Donnerstag, 05. November" */
    fun lesbar(datum: String): String {
        val t = tag(datum) ?: return datum
        return "${Zeit.wochentageLang[wochentag(datum)]}, ${"%02d".formatiert(t.dayOfMonth)}. ${Zeit.monateLang[t.monthValue - 1]}"
    }

    /** Unterzeile unter dem Titel: "8 Plätze · 08 bis 21 Uhr"; ohne Plaetze null. */
    fun kopfzeile(plaetze: Int, oeffnung: Int, schluss: Int): String? {
        if (plaetze <= 0) return null
        fun uhr(m: Int) = if (m % 60 == 0) "%02d".formatiert(m / 60) else Zeit.minutesToTime(m)
        return "$plaetze ${if (plaetze == 1) "Platz" else "Plätze"} · ${uhr(oeffnung)} bis ${uhr(schluss)} Uhr"
    }

    /** "Donnerstag" fuer einen Tag "2026-11-19". */
    fun wochentagLang(datum: String): String = if (tag(datum) == null) "" else Zeit.wochentageLang[wochentag(datum)]

    /** "Donnerstag, 19. November" (ohne fuehrende Null wie im Entwurf). */
    fun tagLang(datum: String): String? {
        val t = tag(datum) ?: return null
        return "${Zeit.wochentageLang[wochentag(datum)]}, ${t.dayOfMonth}. ${Zeit.monateLang[t.monthValue - 1]}"
    }

    /** Unterzeile im Blatt: "Platz 5 · Donnerstag, 19. November" */
    fun blattUnterzeile(platz: String?, datum: String): String =
        listOfNotNull(platz?.takeIf { it.isNotBlank() }, tagLang(datum)).joinToString(" · ")

    /** Verweis zum Gast im Entwurf: "Gast mitbringen · 10,00 €" */
    fun gastMitbringen(gebuehrCents: Int): String =
        if (gebuehrCents > 0) "Gast mitbringen · ${Geld.formatCents(gebuehrCents)}" else "Gast mitbringen"

    /** Kapseln unter "Gesucht": "Herren", "LK 10–15"; ohne Einschraenkung "Alle". */
    fun gesuchtKapseln(f: Suchfilter): List<String> {
        val lk = f.zusatz?.split(" · ")?.firstOrNull { "LK" in it }
        val teile = listOfNotNull(f.fuer.takeIf { it != SuchFuer.ALLE }?.label, lk)
        return teile.ifEmpty { listOf("Alle") }
    }

    /** Hauptknopf: "Platz 5 buchen", mit Suche "Platz 5 buchen · 2 gesucht" */
    fun buchenKnopf(platz: String, sucht: Boolean, frei: Int, fuer: String? = null): String {
        val wer = if (fuer == null) platz else "$platz für $fuer"
        return if (sucht && frei > 0) "$wer buchen · $frei gesucht" else "$wer buchen"
    }

    /** Unter "Buchen fuer", wenn die gewaehlte Person nicht mehr buchen kann. */
    fun kontingentVonText(fuerText: String): String =
        if (fuerText == "Ich") "Dein Kontingent ist ausgeschöpft." else "Das Kontingent von $fuerText ist ausgeschöpft."

    /** Kicker im Blatt: "Montag, 28.09." */
    fun tagText(datum: String): String = "${Zeit.wochentageLang[wochentag(datum)]}, ${tagMonat(datum)}"

    fun kachel(datum: String, heute: String? = null): Kachel = Kachel(
        wochentag = if (datum == heute) "HEUTE" else Zeit.wochentageKurz[wochentag(datum)].uppercase(),
        tag = tag(datum)?.dayOfMonth ?: 0,
    )

    // ---- Kontingent -------------------------------------------------------------

    /** 0 erlaubt heisst unbegrenzt - die Regel bleibt in der Datenbank, nur abgeschaltet. */
    fun unbegrenzt(k: Kontingent): Boolean = k.erlaubt <= 0

    fun kontingentAus(k: Kontingent): Boolean = !unbegrenzt(k) && k.belegt >= k.erlaubt

    /** [von]: Vorname, wenn das Kontingent einer anderen Person gezeigt wird (man ist selbst kein Mitglied). */
    fun kontingentText(k: Kontingent, von: String? = null): String? =
        if (unbegrenzt(k)) {
            null
        } else if (von == null) {
            "Kontingent: ${k.belegt} von ${k.erlaubt} offenen Buchungen. Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit."
        } else {
            "Kontingent von $von: ${k.belegt} von ${k.erlaubt} offenen Buchungen. Buchungen, bei denen $von als Mitspieler eingetragen ist, zählen mit."
        }

    const val KONTINGENT_AUS_TEXT = "Dein Kontingent ist ausgeschöpft."

    fun kontingentAusText(von: String? = null): String =
        if (von == null) KONTINGENT_AUS_TEXT else "Das Kontingent von $von ist ausgeschöpft."

    // ---- Plan -------------------------------------------------------------------

    /** Sperrungen lassen sich nur mit Platzrechten oeffnen, alles andere zum Ansehen oder Mitspielen. */
    fun oeffnebar(b: Belegungsmerkmale, darfPlaetze: Boolean): Boolean =
        if (Startseite.occupancyKind(b) == TimelineKind.GESPERRT) darfPlaetze else true

    /**
     * Bis zu welcher Minute der Tag im Raster vorbei ist (wie vorbeiBis im Web):
     * an frueheren Tagen ganz, heute bis jetzt, an spaeteren gar nicht.
     * Die Flaeche bis dahin ist abgedunkelt, damit sie nicht wie freie Zeit aussieht.
     */
    fun vorbeiBis(tag: String, heute: String, jetztMin: Int, oeffnung: Int, schluss: Int): Int = when {
        tag < heute -> schluss
        tag == heute -> jetztMin.coerceIn(oeffnung, schluss)
        else -> oeffnung
    }

    /** Die Startzeiten im Anzeigeblock (bei 60 Minuten 17:00-18:00), die canStartAt bestehen. */
    fun startzeiten(
        tag: String,
        courtId: String,
        stunde: Int,
        anzeige: Int,
        raster: Int,
        dauer: Int,
        schluss: Int,
        belegung: List<TagesBelegung>,
        vorlauf: Int,
        jetzt: Instant,
    ): List<Int> = (stunde until stunde + anzeige step maxOf(raster, 1)).filter {
        Belegung.canStartAt(tag, courtId, it, dauer, schluss, belegung, vorlauf, jetzt)
    }

    /** Der Anzeigeblock, in dem eine Minute liegt: bei 60 Minuten Anzeige und 08:00 Oeffnung 17:30 -> 17:00. */
    fun stunde(minute: Int, oeffnung: Int, anzeige: Int): Int =
        oeffnung + floor((minute - oeffnung).toDouble() / maxOf(anzeige, 1)).toInt() * anzeige

    /** "Platz 3" -> "3"; andere Namen bleiben bei der Kurzform. */
    fun platzNummer(name: String?, kurz: String?): String {
        val n = name ?: ""
        if (n.lowercase().startsWith("platz ")) {
            val rest = n.drop(6).trim()
            if (rest.isNotEmpty()) return rest
        }
        return kurz ?: n
    }

    /** Hoechstens ein Nachladen je Sekunde: wie lange noch warten? Null heisst sofort. */
    fun drosselWartezeit(jetzt: Instant, letzte: Instant?, abstand: Duration = Duration.ofSeconds(1)): Duration {
        if (letzte == null) return Duration.ZERO
        val rest = abstand - Duration.between(letzte, jetzt)
        return if (rest.isNegative) Duration.ZERO else rest
    }

    // ---- Freie Zeiten -----------------------------------------------------------

    /** "n frei", "voll" */
    fun freiText(n: Int): String = if (n == 0) "voll" else "$n frei"

    fun freiLabel(n: Int): String = when (n) {
        0 -> "kein Platz frei"
        1 -> "1 Platz frei"
        else -> "$n Plätze frei"
    }

    // ---- Buchungsblatt ----------------------------------------------------------

    const val TREFFER_MAX = 6

    /** Mitspieler durch Tippen finden: Vor- oder Nachname zuerst, ohne die schon Gewaehlten. */
    fun treffer(suche: String, verzeichnis: List<Mitglied>, ohne: List<String>): List<Mitglied> {
        val q = suche.trim().lowercase()
        if (q.isEmpty()) return emptyList()
        return verzeichnis
            .asSequence()
            .filter { it.id !in ohne }
            .filter { m ->
                "${m.vorname ?: ""} ${m.nachname ?: ""}".lowercase().contains(q) ||
                    "${m.nachname ?: ""} ${m.vorname ?: ""}".lowercase().contains(q)
            }
            .take(TREFFER_MAX)
            .toList()
    }

    /**
     * Was zum Buchen noch fehlt - als naechster Schritt formuliert, nicht als
     * Regelverstoss. null heisst: buchbar.
     */
    fun buchenHinweis(art: BookingTypeInfo?, mitglieder: Int, gaeste: Int, sucht: Boolean): String? {
        if (art == null) return null
        val maxWeitere = maxOf(art.maxPlayers - 1, 0)
        val nochPlatz = mitglieder + gaeste < maxWeitere
        val suchtWirklich = sucht && nochPlatz
        val fehlen = if (suchtWirklich) 0 else Platzplan.missingPlayers(art, mitglieder, gaeste)
        if (fehlen > 0) {
            return "Noch $fehlen Mitspieler wählen${if (nochPlatz) " – oder „Mitspieler gesucht“ einschalten" else ""}."
        }
        return Platzplan.checkPlayers(art, mitglieder, gaeste, suchtWirklich)
    }

    /** Wer von Doppel auf Einzel wechselt, hat womoeglich zu viele eingetragen: die ueberzaehligen fallen hinten weg. */
    fun kuerze(mitglieder: List<String>, gaeste: List<String>, maxPlayers: Int): Besetzung {
        val max = maxOf(maxPlayers - 1, 0)
        val m = mitglieder.take(max)
        return Besetzung(m, gaeste.take(maxOf(0, max - m.size)))
    }

    fun gastText(gebuehrCents: Int): String = if (gebuehrCents > 0) "Gast · ${Geld.formatCents(gebuehrCents)}" else "Gast"

    fun gastHinweis(gebuehrCents: Int): String =
        "Für jeden Gast werden ${Geld.formatCents(gebuehrCents)} berechnet und mit der nächsten Lastschrift eingezogen."

    /** "3 Buchungen liegen in diesem Zeitraum ..." - die Zahl fuer die Rueckfrage. */
    fun kollisionen(meldung: String): Int? =
        Regex("""^(\d+) Buchungen liegen""").find(meldung)?.groupValues?.get(1)?.toIntOrNull()

    fun sperreGeaendert(verdraengt: Int): String =
        if (verdraengt > 0) {
            "Sperrung geändert, $verdraengt ${if (verdraengt == 1) "Buchung" else "Buchungen"} verdrängt."
        } else {
            "Sperrung geändert."
        }

    fun verdraengenText(n: Int): String = "$n ${if (n == 1) "Buchung" else "Buchungen"} verdrängen"

    fun imWegText(n: Int): String =
        if (n == 1) {
            "1 Buchung liegt im Weg. Sie wird abgesagt, die Mitglieder bekommen Bescheid."
        } else {
            "$n Buchungen liegen im Weg. Sie werden abgesagt, die Mitglieder bekommen Bescheid."
        }

    // ---- Mitspielersuche mit Filter ----------------------------------------------

    /** Was join_booking sagt, wenn man nicht zur Suche passt (lk-vertrag, check_violation). */
    const val SUCHE_PASST_NICHT_TEXT = "Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren)."

    /**
     * Der Fehler beim Mitspielen. Den deutschen Satz der Datenbank zeigt
     * translateDbError unveraendert; kaeme check_violation ohne ihn, stuende
     * dort nur "Die Eingabe verletzt eine Regel." - dann lieber, worum es geht.
     */
    fun beitretenFehler(fehler: PostgresFehler): String {
        val text = DbFehler.translateDbError(fehler)
        return if (fehler.code == "23514" && text == DbFehler.codeTexte["23514"]) SUCHE_PASST_NICHT_TEXT else text
    }

    fun ausschreibText(gesucht: Boolean, nurFilter: Boolean): String = when {
        gesucht && nurFilter -> "Die Suche ist geändert."
        gesucht -> "Die Buchung steht jetzt bei den offenen Spielen."
        else -> "Die Buchung ist nicht mehr ausgeschrieben."
    }

    /** Der Hinweis fuer alle, die eine eingeschraenkte Suche sehen: "Nur für LK 10–16 · Herren." */
    fun nurFuerText(filter: Suchfilter): String? = filter.zusatz?.let { "Nur für $it." }
}

/**
 * Was das Blatt an einer bestehenden Belegung anbietet (VerwaltenInhalt).
 *
 * Drei Rollen an demselben Blatt: der Bucher verwaltet, wer Platzrechte hat,
 * verwaltet fremd, und wer nur eingeladen ist, kann ausschliesslich
 * mitspielen. Ab Spielbeginn bleibt nur, wer Platzrechte hat - so eng wie
 * die RPCs (bookingActions).
 */
class Verwalten(
    b: TagesBelegung,
    darfPlaetze: Boolean,
    jetzt: Instant = Instant.now(),
    /** Das Spiel eines Kindes (PlaetzeModell.fuerJe): sein Vorname statt "dir". */
    fuerName: String? = null,
) {
    /** Eine Sperrung (auch ein Serientermin): nur aufheben bzw. absagen. */
    val nurStorno: Boolean = b.sorte == "sperrung"

    /** Training einer Serie: faellt ueber cancel_series_occurrence aus. */
    val serientermin: Boolean = !b.serieId.isNullOrEmpty()

    val laeuftSchon: Boolean = (Zeit.datum(b.beginn) ?: Instant.MIN) <= jetzt

    /** Stornieren und Mitspieler aendern */
    val darfVerwalten: Boolean
    val kannMitspielen: Boolean
    val kannUmsetzen: Boolean
    val kannSperreAendern: Boolean

    /** Nur beim Storno einer fremden Buchung ist ein Grund Pflicht. */
    val grundNoetig: Boolean

    /**
     * tagesplan verbirgt Bucher und Spieler (TCM-120, Einstellung "Namen in
     * der Belegung"): kein Name, keine Spielerliste.
     */
    val namenVerborgen: Boolean = Platzplan.namenVerborgen(b)

    /**
     * Die Zeile unter dem Titel: "Doppel · gebucht von dir", "Gesperrt · Platzpflege",
     * "Training · Serientermin"; ohne Namen "Einzel · gebucht".
     */
    val untertitel: String

    init {
        val ende = Zeit.datum(b.ende) ?: Instant.MIN
        val darf = Platzplan.bookingActions(
            startsAt = b.beginn,
            own = b.istEigene == true,
            joined = b.binDabei == true,
            partnerWanted = b.suchtMitspieler == true,
            free = b.frei,
            managesCourts = darfPlaetze,
            now = jetzt,
        )
        darfVerwalten = darf.cancel
        kannMitspielen = darf.join
        kannUmsetzen = darfPlaetze && b.sorte == "buchung" && !serientermin && ende > jetzt
        kannSperreAendern = darfPlaetze && nurStorno && !serientermin
        grundNoetig = darfPlaetze && b.istEigene != true && b.sorte == "buchung"
        untertitel = when {
            serientermin -> "${Platzplan.nichtLeer(b.titel) ?: b.artName ?: ""} · Serientermin"
            nurStorno -> "Gesperrt · ${Platzplan.blockingLabel(b.titel, b.artName).kategorie}"
            namenVerborgen && b.istEigene != true -> "${b.artName ?: "Spiel"} · gebucht"
            else -> "${b.artName ?: ""} · gebucht von ${
                when {
                    b.istEigene == true && fuerName != null -> fuerName
                    b.istEigene == true -> "dir"
                    else -> b.bucherName ?: "unbekannt"
                }
            }"
        }
    }

    /** Der rote Knopf, je nach Schritt: erst fragen, dann bestaetigen. */
    fun stornoText(bestaetigen: Boolean): String = when {
        bestaetigen && serientermin -> "Termin wirklich absagen"
        bestaetigen && nurStorno -> "Wirklich aufheben"
        bestaetigen -> "Wirklich stornieren"
        serientermin -> "Fällt diese Woche aus"
        nurStorno -> "Sperrung aufheben"
        else -> "Buchung stornieren"
    }

    /** Ein Grundfeld gibt es beim Absagen eines Serientermins und beim Stornieren einer Buchung. */
    val grundFeld: Boolean get() = serientermin || !nurStorno

    companion object {
        /** "Hier wird noch ein Mitspieler gesucht." bzw. "… werden noch 2 Mitspieler …" */
        fun suchtText(b: TagesBelegung): String? {
            val frei = b.frei ?: return null
            if (b.suchtMitspieler != true || frei <= 0) return null
            return "Hier ${if (frei == 1) "wird noch ein Mitspieler" else "werden noch $frei Mitspieler"} gesucht."
        }
    }
}
