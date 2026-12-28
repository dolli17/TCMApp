/*
 * Was der Tab Verein zeigt, als reine Funktionen
 *
 * Wie Bildschirme/Verein/VereinLogik.swift der iOS-App, Texte wie
 * apps/mobile/app/(tabs)/verein/ (getraenke.tsx, veranstaltung/[id].tsx),
 * ohne Compose - damit sich jeder Satz ohne Geraet pruefen laesst
 * (VereinLogikTest). Die Regeln selbst stehen im Kern (Getraenke,
 * Veranstaltungen); hier nur, was die Bildschirme daraus zusammensetzen.
 */

package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.daten.ArbeitsdienstEintrag
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.Anmeldung
import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.kern.EventTon
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Getraenke
import de.tcmuckensturm.kern.MeineMarke
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import de.tcmuckensturm.kern.formatiert
import java.time.Instant

enum class VereinReiter(val wert: String, val label: String) {
    GETRAENKE("getraenke", "Getränke"),
    VERANSTALTUNGEN("veranstaltungen", "Veranstaltungen"),
    ARBEITSDIENST("arbeitsdienst", "Arbeitsdienst"),
    ;

    companion object {
        /** Unbekanntes oder nichts gemerkt: die Getraenke. */
        fun aus(wert: String?): VereinReiter = entries.firstOrNull { it.wert == wert } ?: GETRAENKE
    }
}

object VereinLogik {
    // ---- Getraenke ----

    private val quelle = mapOf("theke" to "Theke", "verwaltung" to "Verwaltung", "app" to "App")

    /** Woher eine Entnahme kommt; Unbekanntes gilt als App. */
    fun quelleText(source: String?): String = quelle[source ?: ""] ?: "App"

    /** "Do., 29.10., 18:05" wie Intl.DateTimeFormat("de-DE", {weekday: "short", day, month, hour, minute}) */
    fun zeitpunkt(iso: String?): String {
        val d = iso?.let(Zeit::datum) ?: return ""
        val z = d.atZone(Zeit.berlinZone)
        return "${Zeit.kurzerWochentag(d)}., " +
            "%02d.%02d., %02d:%02d".formatiert(z.dayOfMonth, z.monthValue, z.hour, z.minute)
    }

    /** Die Unterzeile in "Zuletzt": "Do., 29.10., 18:05 · App · zurückgenommen" */
    fun entnahmeZeile(g: EigenesGetraenk): String {
        val zurueck = if (g.storniertAm != null) " · zurückgenommen" else ""
        return "${zeitpunkt(g.angelegtAm)} · ${quelleText(g.quelle)}$zurueck"
    }

    /** "2× Bier", eins ohne Zahl */
    fun entnahmeTitel(g: EigenesGetraenk): String {
        val menge = g.menge ?: 1
        return "${if (menge > 1) "$menge× " else ""}${g.getraenkName ?: ""}"
    }

    /** Kicker der Monatskarte: "Oktober · läuft noch" */
    fun monatKicker(jetzt: Instant): String = "${Zeit.monatLang(jetzt)} · läuft noch"

    /** "3 Entnahmen · wird mit der Monatsabrechnung eingezogen" */
    fun entnahmenText(anzahl: Int): String =
        "$anzahl ${if (anzahl == 1) "Entnahme" else "Entnahmen"} · wird mit der Monatsabrechnung eingezogen"

    /** Unterzeile einer Kachel: "2,50 € · 0,5 l" */
    fun artikelZeile(a: Getraenk): String {
        val preis = Geld.formatCents(a.preisCent ?: 0)
        val d = a.beschreibung
        return if (d.isNullOrEmpty()) preis else "$preis · $d"
    }

    /** Die Eintragen-Leiste: "3 Getränke · 7,50 €" */
    fun korbMenge(stueck: Int, sorten: Int): String =
        "$stueck ${if (stueck == 1) "Getränk" else "Getränke"} · $sorten ${if (sorten == 1) "Sorte" else "Sorten"}"

    fun korbZeile(stueck: Int, sorten: Int, betrag: Int): String =
        "${korbMenge(stueck, sorten)} · ${Geld.formatCents(betrag)}"

    /** Nichts davon ging hinaus. */
    fun nichtEingetragen(posten: List<String>, grund: String): String = "Nicht eingetragen: ${posten.joinToString()}. $grund"

    /** Ein neuer Preis, oder ein Artikel fehlt jetzt. Der Betrag kann dabei gleich bleiben. */
    fun karteGeaendert(vorher: Int, jetzt: Int): String =
        "Die Getränkekarte hat sich geändert" + if (jetzt == vorher) "." else ": jetzt ${Geld.formatCents(jetzt)} statt ${Geld.formatCents(vorher)}."

    /** Ohne Antwort, ob `posten` "eingetragen" oder "zurückgenommen" ist. Neu eingetragen, kostete er vielleicht doppelt. */
    fun entnahmeOffen(posten: List<String>, was: String): String =
        "Keine Antwort erhalten. ${posten.joinToString()} ${if (posten.size == 1) "ist" else "sind"} vielleicht schon $was. " +
            "Prüfe zuerst deine Entnahmen im laufenden Monat."

    const val ZURUECKNEHMEN_OFFEN =
        "Keine Antwort erhalten. Die Entnahme ist vielleicht schon zurückgenommen. Lade neu und sieh zuerst nach."

    /** "Rückgängig" brach ab. `offen` ist vielleicht trotzdem zurueckgenommen, `noch` sicher nicht. */
    fun rueckgaengigBericht(offen: List<String>, noch: List<String>, fertig: List<String>): String = listOfNotNull(
        if (offen.isEmpty()) null else entnahmeOffen(offen, "zurückgenommen"),
        if (noch.isEmpty()) null else "Nicht zurückgenommen: ${noch.joinToString()}.",
        if (fertig.isEmpty()) null else "Zurückgenommen: ${fertig.joinToString()}.",
    ).joinToString(" ")

    /** Die Rueckfrage beim Verlassen mit vollem Korb. */
    fun erinnerung(stueck: Int, betrag: Int): String =
        "${Getraenke.basketReminder(stueck, betrag)} Gebucht wird erst mit „Eintragen“ – die Auswahl bleibt gemerkt."

    /** "1 Entnahme", "3 Entnahmen" - die Unterzeile von "Dein Monat". */
    fun entnahmenKurz(anzahl: Int): String = if (anzahl == 1) "1 Entnahme" else "$anzahl Entnahmen"

    /** Die Kategorien der Karte (Enum getraenkekategorie) auf Deutsch. */
    private val kategorie = mapOf("getraenk" to "Getränke", "speise" to "Essen & Snacks", "sonstiges" to "Weiteres")

    /** Eine Gruppe der Karte: Titel und Artikel in der Reihenfolge der Karte. */
    data class Kartengruppe(val titel: String, val artikel: List<Getraenk>)

    /**
     * Die Karte nach Kategorie, in der Reihenfolge der Karte (wie iOS
     * GetraenkeAnsicht.abschnitte). Ohne Kategorien oder mit nur einer: eine
     * Gruppe "Getränkekarte".
     */
    fun kartengruppen(karte: List<Getraenk>): List<Kartengruppe> {
        val gruppen = linkedMapOf<String, MutableList<Getraenk>>()
        for (a in karte) {
            val titel = kategorie[a.kategorie ?: ""] ?: a.kategorie?.trim()?.takeIf { it.isNotEmpty() } ?: "Weiteres"
            gruppen.getOrPut(titel) { mutableListOf() } += a
        }
        if (gruppen.size <= 1) return if (karte.isEmpty()) emptyList() else listOf(Kartengruppe("Getränkekarte", karte))
        return gruppen.map { (titel, artikel) -> Kartengruppe(titel, artikel) }
    }

    /**
     * Unter "Zuletzt": wie lange sich eine Entnahme selbst zuruecknehmen laesst,
     * mit den Minuten aus getraenkekarte.storno_minuten (Teil 21, S9). Ob eine
     * Entnahme noch geht, sagt die Datenbank je Zeile (stornierbar_bis). Ohne
     * Wert ohne Zahl, bei 0 nimmt der Vorstand zurueck (Teil 24, Y-a). Die Regel
     * liegt im Kern (Getraenke.entnahmeStornoHinweis, gegen die Golden Files).
     */
    fun stornoHinweis(minuten: Int?): String = Getraenke.entnahmeStornoHinweis(minuten)

    /** Die Minuten der Karte: alle Zeilen tragen denselben Wert der Einstellung. */
    fun stornoMinuten(karte: List<Getraenk>): Int? = karte.firstNotNullOfOrNull { it.stornoMinuten }

    // ---- Veranstaltungen und Arbeitsdienst ----

    /** Arbeitsdienste haben ihren eigenen Reiter; unter "Veranstaltungen" steht der Rest. */
    fun ohneArbeitsdienst(events: List<MitgliedEvent>): List<MitgliedEvent> = events.filter { it.art != "arbeitseinsatz" }

    /** Die Einsaetze im Reiter Arbeitsdienst. */
    fun einsaetze(events: List<MitgliedEvent>): List<MitgliedEvent> = events.filter { it.art == "arbeitseinsatz" }

    /** Der laufende Monat in Berliner Zeit, "2026-12". */
    fun monat(jetzt: Instant): String = Zeit.berlinDay(jetzt).take(7)

    /** Das laufende Jahr in Berliner Zeit. */
    fun jahr(jetzt: Instant): Int = Zeit.berlinDay(jetzt).take(4).toIntOrNull() ?: 0

    /** Ohne Mitgliedschaft: Gibt es in diesem Jahr Stunden oder ein Soll zu zeigen? Ein Ladefehler bleibt sichtbar. */
    fun hatStand(stand: Abschnitt<ArbeitsdienstZeile?>, eintraege: Abschnitt<List<ArbeitsdienstEintrag>>): Boolean {
        if (stand.fehler != null || eintraege.fehler != null) return true
        val dienst = stand.wert
        return !eintraege.wert.isNullOrEmpty() || (dienst?.soll ?: 0.0) > 0 || dienst?.abgerechnet == true
    }

    fun geplanteStunden(termine: List<MitgliedEvent>, jahr: Int, jetzt: Instant): Double =
        termine.sumOf { e ->
            val beginn = Zeit.datum(e.beginn)
            if (e.art == "arbeitseinsatz" && e.stand == "veroeffentlicht" && e.meinStand == "angemeldet" &&
                beginn != null && beginn > jetzt && VereinLogik.jahr(beginn) == jahr
            ) e.stunden ?: 0.0 else 0.0
        }

    /** Kopf einer Monatsgruppe der Einsaetze: die erste sagt, was sie zeigt. */
    fun einsatzKopf(index: Int, vergangen: Boolean, monat: String): String = when {
        index > 0 -> monat
        vergangen -> "Vergangene Einsätze · $monat"
        else -> "Kommende Einsätze · $monat"
    }

    /** "15.03." - meine_arbeitsstunden kennt nur, was eingetragen ist; ohne Tag leer. */
    fun eintragZeile(e: ArbeitsdienstEintrag): String {
        val tag = e.tag ?: return ""
        val teile = tag.take(10).split("-")
        return if (teile.size == 3) "${teile[2]}.${teile[1]}." else tag
    }

    /** Titel eines Eintrags; ohne Beschreibung "Arbeitsdienst". */
    fun eintragTitel(e: ArbeitsdienstEintrag): String = e.beschreibung?.trim()?.takeIf { it.isNotEmpty() } ?: "Arbeitsdienst"

    /** "4 h" - Stunden sind ganze Zahlen (Entscheidung vom 10.12.2026). */
    fun eintragStunden(e: ArbeitsdienstEintrag): String = "${Veranstaltungen.stundenText(e.stunden ?: 0.0)} h"

    /** Rechts an einem kommenden Einsatz: "+4 h"; ohne Stunden oder vorbei nichts. */
    fun einsatzStunden(e: MitgliedEvent, vorbei: Boolean): String? {
        val h = e.stunden ?: return null
        if (e.art != "arbeitseinsatz" || h <= 0 || vorbei) return null
        return "+${Veranstaltungen.stundenText(h)} h"
    }

    // ---- Veranstaltung im Detail ----

    /** Abgesagt ist abgesagt: dann zaehlt die Anmeldung nicht mehr, es gibt nur den Hinweis. */
    fun dabei(e: MitgliedEvent): Boolean = e.stand != "abgesagt" && Veranstaltungen.eventIchDabei(e)

    /** Bis zum Anmeldeschluss gibt es nur die Vorschau. Danach gilt der gelieferte Forderungsstand. */
    fun meineGebuehr(e: MitgliedEvent): String? {
        val cent = e.meineGebuehrCent?.takeIf { it > 0 && e.meinStand == "angemeldet" } ?: return null
        val betrag = Geld.formatCents(cent)
        e.meineForderungStand?.let { return "$betrag · ${Veranstaltungen.forderungsstand[it] ?: it}" }
        val tag = Veranstaltungen.eventTagKurz(Veranstaltungen.eventSchluss(e))
        return "$betrag · wird nach dem Anmeldeschluss am $tag fällig"
    }

    fun preisHinweis(e: MitgliedEvent, now: Instant): String? {
        if (e.stand != "veroeffentlicht" || Veranstaltungen.eventSchlussVorbei(e, now)) return null
        if (Veranstaltungen.eventPreisNurBeiZusage(e)) return "Du zahlst nur, wenn du nachrückst. Die Gebühr wird nach dem Anmeldeschluss fällig."
        return (if (e.begleitpersonenErlaubt == true) "Auch für Begleitpersonen. " else "") +
            "Die Gebühr wird nach dem Anmeldeschluss fällig und per Lastschrift eingezogen."
    }

    /** Der eigene Stand in einem Satz. Nie angemeldet: null. */
    fun standSatz(e: MitgliedEvent): String? = when {
        e.stand == "abgesagt" -> "Diese Veranstaltung ist abgesagt."
        e.meinStand == "wartend" -> "Du stehst auf der Warteliste."
        e.meinStand == "angemeldet" -> "Du bist angemeldet."
        e.meinStand == "abgemeldet" -> ABGEMELDET
        else -> null
    }

    /** Was aus dem Anmelden oder Aendern wurde. `erwartet` ist der Stand, den das Blatt angekuendigt hat. */
    fun anmeldeSatz(a: Anmeldung, stand: String, erwartet: String?): String = when {
        !a.neu && stand == "wartend" -> "Geändert – du stehst weiter auf der Warteliste."
        !a.neu && stand != erwartet -> "Geändert – du bist jetzt angemeldet."
        !a.neu -> "Deine Anmeldung ist geändert."
        stand == "wartend" && stand != erwartet ->
            "Für ${if (a.begleitpersonen > 0) "euch alle" else "dich"} war kein Platz mehr frei. Du stehst auf der Warteliste."
        stand == "wartend" -> "Du stehst auf der Warteliste."
        stand != erwartet -> "Es war doch noch Platz: Du bist angemeldet."
        else -> "Du bist angemeldet."
    }

    const val ABGEMELDET = "Du bist abgemeldet."

    // Ohne Antwort, und auch in der Datenbank steht noch nichts davon.
    const val ANMELDEN_OFFEN = "Keine Antwort erhalten. Du bist vielleicht schon angemeldet. Ein zweiter Versuch meldet dich nicht doppelt an."
    const val AENDERN_OFFEN = "Keine Antwort erhalten. Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht."
    const val ABMELDEN_OFFEN = "Keine Antwort erhalten. Du bist vielleicht schon abgemeldet. Lade neu und sieh zuerst nach."

    /** Die Rueckfrage vor dem Abmelden. */
    fun abmeldenFrage(e: MitgliedEvent, now: Instant): String {
        if (e.meinStand != "wartend" && (e.gebuehrCent ?: 0) != 0 && Veranstaltungen.eventSchlussVorbei(e, now)) {
            return "Der Anmeldeschluss ist vorbei – die Gebühr bleibt trotzdem fällig. Wirklich abmelden?"
        }
        return "Wirklich abmelden?"
    }

    /** Der Knopf im Aenderungsformular, angemeldet mit Gebuehr mit dem neuen Betrag. */
    fun aenderungKnopf(e: MitgliedEvent, begleitpersonen: Int): String {
        val fee = e.gebuehrCent
        if (fee == null || fee == 0 || e.meinStand != "angemeldet") return "Änderung sichern"
        return "Änderung sichern · ${Geld.formatCents(Veranstaltungen.eventGebuehrCents(fee, begleitpersonen))}"
    }

    /** Unter "Begleitpersonen": der Preis je Person oder wer gemeint ist. */
    fun begleitHinweis(e: MitgliedEvent): String {
        val fee = e.gebuehrCent?.takeIf { it != 0 } ?: return "Familie, Freunde"
        return "je ${Geld.formatCents(fee)}"
    }

    /** Passt die Gruppe nicht mehr, sagt das Formular es vor dem Absenden. */
    fun wartelisteVorab(begleitpersonen: Int): String =
        "Für ${if (begleitpersonen > 0) "euch alle" else "dich"} ist gerade kein Platz frei – du kommst auf die Warteliste " +
            "und rückst automatisch nach, wenn etwas frei wird."

    /** Wenn es nichts zu tun gibt: warum nicht. */
    fun nichtsZuTun(e: MitgliedEvent, now: Instant): String = when {
        e.stand == "abgesagt" -> "Diese Veranstaltung ist abgesagt."
        Veranstaltungen.eventVorbei(e, now) -> "Diese Veranstaltung ist vorbei."
        e.mitAnmeldung != true -> "Ohne Anmeldung – komm einfach vorbei."
        Veranstaltungen.eventBegonnen(e, now) -> "Die Veranstaltung läuft schon."
        else -> "Der Anmeldeschluss ist vorbei."
    }

    /** Die Marken unter dem Kopf: Art und - abgesagt oder vorbei - der Stand. */
    fun marken(e: MitgliedEvent, now: Instant): List<MeineMarke> {
        val art = e.art ?: ""
        val liste = mutableListOf(
            MeineMarke(Veranstaltungen.artLabel[art] ?: art, Veranstaltungen.artTon[art] ?: EventTon.GRAU),
        )
        if (e.stand == "abgesagt" || Veranstaltungen.eventVorbei(e, now)) {
            liste += Veranstaltungen.eventStatusMarke(e, now)
        }
        return liste
    }

    /** Was der Screenreader zu einer Karte der Liste sagt: "Titel, Fr 19 Uhr · Clubhaus, Angemeldet". */
    fun kartenBeschreibung(e: MitgliedEvent, now: Instant, aufforderung: Boolean = false): String {
        val marke = Veranstaltungen.eventMeineMarke(e, now, aufforderung)?.let { ", ${it.text}" } ?: ""
        return "${e.titel ?: ""}, ${Veranstaltungen.eventKartenZeit(e)}$marke"
    }

    // ---- Entwurf (wie VereinLogik.swift) ----

    /** Das Symbol einer Zeile der Karte: Glas fuer Bier und Wein, Tasse fuer Heisses, Besteck fuer Essen, sonst die Flasche. */
    fun artikelSymbol(a: Getraenk): ArtikelSymbol {
        if (a.kategorie == "speise") return ArtikelSymbol.BESTECK
        val n = (a.name ?: "").lowercase()
        if (listOf("bier", "radler", "weizen", "pils", "wein", "sekt", "spritz").any { n.contains(it) } && !n.contains("wasser spritzig")) {
            return ArtikelSymbol.GLAS
        }
        if (listOf("kaffee", "tee", "espresso", "cappuccino", "kakao").any { n.contains(it) }) return ArtikelSymbol.TASSE
        return ArtikelSymbol.FLASCHE
    }

    /** "18:05 · App" unter einer Entnahme; der Tag steht darueber. */
    fun entnahmeUhrzeit(g: EigenesGetraenk): String {
        val d = g.angelegtAm?.let(Zeit::datum) ?: return quelleText(g.quelle)
        val z = d.atZone(Zeit.berlinZone)
        return "%02d:%02d · %s".format(z.hour, z.minute, quelleText(g.quelle))
    }

    /** Die Entnahmen je Tag, in der Reihenfolge der Liste: "Heute", "Gestern", sonst "Do, 26. November". */
    fun nachTag(liste: List<EigenesGetraenk>, jetzt: Instant): List<Pair<String, List<EigenesGetraenk>>> {
        val heute = Zeit.berlinDay(jetzt)
        val gestern = Zeit.berlinDay(jetzt.minusSeconds(86_400))
        val ergebnis = LinkedHashMap<String, MutableList<EigenesGetraenk>>()
        for (g in liste) {
            val d = g.angelegtAm?.let(Zeit::datum)
            val tag = d?.let(Zeit::berlinDay) ?: ""
            val titel = when {
                tag == heute -> "Heute"
                tag == gestern -> "Gestern"
                d != null -> "${Zeit.kurzerWochentag(d)}, ${d.atZone(Zeit.berlinZone).dayOfMonth}. ${Zeit.monatLang(d)}"
                else -> ""
            }
            ergebnis.getOrPut(titel) { mutableListOf() } += g
        }
        return ergebnis.map { it.key to it.value.toList() }
    }

    /** Die erste Eckdaten-Zeile: "Dienstag, 8. Dezember" und darunter "19–23:30 Uhr". */
    fun tagUndUhr(e: MitgliedEvent): Pair<String, String> {
        val lang = Veranstaltungen.eventLangeZeit(e.beginn, e.ende)
        val i = lang.indexOf(" · ")
        return if (i < 0) lang to "" else lang.substring(0, i) to lang.substring(i + 3)
    }

    /** "1. Dezember" fuer den Anmeldeschluss. */
    fun tagLang(iso: String): String {
        val d = Zeit.datum(iso) ?: return Veranstaltungen.eventTagKurz(iso)
        return "${d.atZone(Zeit.berlinZone).dayOfMonth}. ${Zeit.monatLang(d)}"
    }

    /** "Noch 9 Plätze frei"; ohne Obergrenze die Belegung. */
    fun platzText(e: MitgliedEvent): String {
        val frei = Veranstaltungen.eventFrei(e) ?: return Veranstaltungen.eventBelegungText(e)
        return when {
            frei <= 0 -> "Ausgebucht"
            frei == 1 -> "Noch 1 Platz frei"
            else -> "Noch $frei Plätze frei"
        }
    }

    /** Was "Teilen" verschickt: Titel, Zeit, Ort und der Verein, je eine Zeile. */
    fun teilenText(e: MitgliedEvent): String =
        listOfNotNull(e.titel, Veranstaltungen.eventZeitText(e.beginn, e.ende), e.ort?.trim()?.takeIf { it.isNotEmpty() }, "TC Muckensturm")
            .joinToString("\n")

    /** Links in der Fussleiste: "12,50 € p. P.", "+3 h Arbeitsdienst" oder "Kostenlos". */
    fun fussTitel(e: MitgliedEvent): String {
        val fee = e.gebuehrCent
        if (fee != null && fee != 0) return "${Geld.formatCents(fee)} p. P."
        val h = e.stunden
        if (e.art == "arbeitseinsatz" && h != null && h > 0) return "+${Veranstaltungen.stundenText(h)} h Arbeitsdienst"
        return "Kostenlos"
    }
}

/** Welches Symbol eine Zeile der Getraenkekarte zeigt (Symbol.glas, tasse, besteck, flasche). */
enum class ArtikelSymbol { GLAS, TASSE, BESTECK, FLASCHE }
