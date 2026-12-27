/*
 * Verwaltung Mitglieder & Verein (TCM-134): Texte und kleine Rechnungen der Anzeige
 *
 * Was moeglich ist, entscheidet die Datenbank (schluesselStand im Kern,
 * zahlung_zuruecknehmbar in forderung_akte). Hier stehen nur Worte, Datumsform
 * und welche Zeile gerade gilt - ohne Compose, damit die Tests sie pruefen.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Beitragszuordnung
import de.tcmuckensturm.app.daten.PfandHinweis
import de.tcmuckensturm.kern.AkteMitgliedschaft
import de.tcmuckensturm.kern.ForderungVerlaufEintrag
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.SchluesselStand
import de.tcmuckensturm.kern.StaffelZeile
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Verwaltung
import de.tcmuckensturm.kern.Zeit

/** Ton einer Marke oder Verlaufszeile. */
enum class Ton { GRUEN, ROT, BLAU, GELB, GRAU }

/** Ein Absatz eines Rechtstexts: Ueberschrift, Aufzaehlung oder Text. */
sealed interface MdBlock {
    data class Ueberschrift(val ebene: Int, val text: String) : MdBlock

    data class Liste(val punkte: List<String>) : MdBlock

    data class Absatz(val zeilen: List<String>) : MdBlock
}

/** Eine Zeile der Staffel, wie sie im Formular steht: Monate 1 bis 12, der Anteil als Text. */
data class StaffelEingabe(val von: Int, val bis: Int, val anteil: String)

object MitgliederLogik {
    const val ZU_ERLEDIGEN = "Zu erledigen"

    // ---- Keine Antwort --------------------------------------------------------------

    /** Ein zweiter Versuch koennte doppelt wirken: erst nachsehen. */
    fun ohneAntwort(vielleicht: String) = "Keine Antwort erhalten. $vielleicht Schließe das Blatt, lade neu und sieh zuerst nach."

    /** Nach einer Rueckfrage auf der Seite selbst: Sie ist dann schon frisch geladen. */
    const val SEITE_OFFEN = "Keine Antwort erhalten. Sieh hier nach, ob es trotzdem geklappt hat."

    /** Dort liess sich auch das Neuladen nicht abschliessen: Der alte Stand beantwortet die Frage nicht. */
    const val SEITE_ALT = "Keine Antwort erhalten. Lade neu und sieh dann nach, ob es trotzdem geklappt hat."

    const val AUSGEBEN_OFFEN = "Der Schlüssel ist vielleicht schon ausgegeben."
    const val BILDEN_OFFEN = "Die Beitragsgemeinschaft besteht vielleicht schon."
    const val STAFFEL_OFFEN = "Der Anteil ist vielleicht schon gespeichert."

    fun zuruecknehmenOffen(stand: String): String =
        if (stand == "erlassen") "Der Erlass ist vielleicht schon zurückgenommen." else "Die Zahlung ist vielleicht schon zurückgenommen."

    const val FASSUNG_OFFEN =
        "Keine Antwort erhalten. Die neue Fassung gilt vielleicht schon. Die App sieht nach, bevor sie noch einmal veröffentlicht."

    /** Seit der Rueckfrage hat jemand anderes veroeffentlicht. Die naechste nennt dann diese Fassung. */
    fun fassungNeuer(fassung: Int?) = "Inzwischen gilt Fassung $fassung. Sieh sie dir an, bevor du sie ersetzt."
    const val TEXT_OFFEN = "Keine Antwort erhalten. Der Text ist vielleicht schon gespeichert. Ein zweiter Versuch legt ihn nicht doppelt an."

    // ---- Datum --------------------------------------------------------------------

    /** "2026-12-20" (auch mit Uhrzeit) -> "20.12.2026"; leer bleibt leer. */
    fun datum(iso: String?): String {
        if (iso == null || iso.length < 10) return iso ?: ""
        val (j, m, t) = iso.take(10).split("-").takeIf { it.size == 3 } ?: return iso
        return "$t.$m.$j"
    }

    /**
     * Ein Zeitstempel ("2026-03-10T23:10:00+00:00") als Berliner Tag: "11.03.2026".
     * Ein reines Datum bleibt, wie es ist.
     */
    fun tag(zeit: String?): String {
        if (zeit == null || zeit.length <= 10) return datum(zeit)
        return Zeit.datum(zeit)?.let { datum(Zeit.berlinDay(it)) } ?: datum(zeit)
    }

    /** Der naechste 01.01. nach dem Berliner Tag `heute`: "01.01.2027". */
    fun naechsterErster(heute: String): String = "01.01.${(heute.take(4).toIntOrNull() ?: 0) + 1}"

    /** Die Mitgliedschaft ist vorbei (wie in schluesselStand und beitragsgemeinschaft_bilden). */
    fun beendet(m: AkteMitgliedschaft, heute: String): Boolean = m.ende.let { it != null && it < heute }

    // ---- Zu erledigen und Schluessel ---------------------------------------------

    /** Was zu tun ist: "Pfand zurückzahlen" oder "Schlüssel zurückfordern". */
    fun hinweisTitel(h: PfandHinweis): String = Verwaltung.pfandHinweisText(h.art ?: "", h.schluessel)

    /** Unterzeile einer Zeile von "Zu erledigen": "Pfand zurückzahlen · 50,00 €" */
    fun hinweisZeile(h: PfandHinweis): String =
        if (h.art == "zurueckzahlen") "${hinweisTitel(h)} · ${Geld.formatCents(h.betragCent ?: 0)}" else hinweisTitel(h)

    fun seit(iso: String?): String = "seit ${datum(iso)}"

    /** Marke in "Alle Mitglieder" (wie AntragsAkte im Web); laufende Mitglieder ohne Marke. */
    fun personStand(stand: String?): Pair<String, Ton>? = when (stand) {
        "kuenftig" -> "Eintritt folgt" to Ton.BLAU
        "ausgetreten" -> "ausgetreten" to Ton.GRAU
        "ohne_mitgliedschaft" -> "ohne Mitgliedschaft" to Ton.GRAU
        else -> null
    }

    /** "Mitgliedschaft bis 31.12.2018": Kopf und Rueckfrage einer frueheren Mitgliedschaft (SchluesselKarte im Web). */
    fun bisText(ms: AkteMitgliedschaft): String = "Mitgliedschaft bis ${datum(ms.ende)}"

    /**
     * Die Rueckfrage vor dem Abhaken, auf der Seite wie in der Liste "Zu
     * erledigen"; dort mit der Person davor, wie PfandAbhakenFrage im Web.
     */
    fun abhakenText(hinweis: String, name: String? = null): String =
        "${name?.let { "$it, " } ?: ""}$hinweis: Bitte erst abhaken, wenn das erledigt ist."

    /** Der Satz im Blatt "Schlüssel ausgeben". */
    fun pfandSatz(stand: SchluesselStand, pfandCent: Int, ohneForderung: Boolean): String = when {
        stand.keinNeuesPfand != null -> stand.keinNeuesPfand!!
        pfandCent <= 0 -> "Zurzeit verlangt der Verein kein Pfand."
        ohneForderung -> "Es entsteht keine Forderung."
        else -> "Der Verein fordert ${Geld.formatCents(pfandCent)} Schlüsselpfand, fällig heute."
    }

    /** Nur wenn wirklich eine Forderung entstuende, gibt es den Schalter "Pfand schon vor der App bezahlt". */
    fun pfandSchalter(stand: SchluesselStand, pfandCent: Int): Boolean = stand.keinNeuesPfand == null && pfandCent > 0

    // ---- Beitrag ------------------------------------------------------------------

    /** Unter den ersten 8 Treffern der Partnersuche, wenn es mehr gibt. */
    const val MEHR_TREFFER = "Mehr als 8 Treffer. Bitte genauer suchen."

    /** Ein Blatt schliesst, weil es inzwischen eine neuere Mitgliedschaft gibt (MitgliedModell.veraltet). */
    const val MITGLIEDSCHAFT_NEU = "Inzwischen gibt es eine neuere Mitgliedschaft. Bitte öffne das Formular noch einmal."

    /** Ohne heute gueltige Zuordnung, wie Web und iOS. */
    fun ohneZuordnung(zuordnungen: List<Beitragszuordnung>): String =
        if (zuordnungen.isEmpty()) "Noch keine Beitragsart" else "Heute gilt keine Beitragsart"

    /** Nur die Zuordnung, die heute gilt (wie Web und iOS); eine kuenftige oder abgelaufene nicht. */
    fun aktuelleZuordnung(zuordnungen: List<Beitragszuordnung>, heute: String): Beitragszuordnung? =
        zuordnungen.lastOrNull { z -> (z.gueltigAb ?: "") <= heute && z.gueltigBis.let { it == null || it >= heute } }

    /**
     * "120,00 € im Jahr 2026" bzw. mit Anteil "60,00 € im Jahr 2026 (50 %)".
     * Ohne Preis faellt der Betrag weg wie im Web: nur noch der Anteil oder nichts.
     */
    fun beitragText(z: Beitragszuordnung): String? {
        val anteil = z.anteilProzent?.takeIf { it in 0..99 }
        val cent = z.betragCent ?: z.preisCent ?: return anteil?.let { "$it % im Eintrittsjahr" }
        return "${Geld.formatCents(cent)} im Jahr ${z.jahr ?: ""}${anteil?.let { " ($it %)" } ?: ""}".trim()
    }

    /** Fuer die Beitragsgemeinschaft nur aktive Arten fuer Paare. */
    fun paarArten(arten: List<Beitragsart>): List<Beitragsart> = arten.filter { it.aktiv == true && it.gemeinschaft == "paar" }

    fun gemeinschaftSatz(korrektur: Boolean, heute: String): String = if (korrektur) {
        "Die Beitragsart gilt für beide schon in diesem Jahr. Beide brauchen dafür schon eine Beitragsart. " +
            "Ein offener Beitrag wird neu berechnet. Ist er bezahlt, erlassen oder bei der Bank, bleibt er stehen, " +
            "und du gleichst den Unterschied von Hand aus."
    } else {
        "Der Beitrag wechselt für beide zum ${naechsterErster(heute)}. " +
            "Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft."
    }

    const val AUFLOESEN_TEXT = "Ab dem nächsten 01.01. zahlen beide wieder einzeln. Beide bekommen eine Nachricht."

    // ---- Forderungen --------------------------------------------------------------

    fun standText(stand: String): String = Veranstaltungen.forderungsstand[stand] ?: stand

    /** FORDERUNGSSTAND: die Farbe der Marke. */
    fun standTon(stand: String): Ton = when (stand) {
        "offen" -> Ton.GELB
        "angekuendigt", "im_einzug" -> Ton.BLAU
        "bezahlt" -> Ton.GRUEN
        "ruecklaeufer", "zur_klaerung" -> Ton.ROT
        else -> Ton.GRAU
    }

    /** Der Knopf im Detail - nur bei zahlung_zuruecknehmbar. */
    fun zuruecknehmenKnopf(stand: String): String = if (stand == "erlassen") "Erlass zurücknehmen" else "Zahlung zurücknehmen"

    /**
     * Der Satz im Blatt; ein Schluesselpfand storniert die Datenbank, wenn der
     * Schluessel schon zurueck oder die Mitgliedschaft beendet ist, ausser es war schon ausgezahlt.
     */
    fun zuruecknehmenSatz(art: String?): String = if (art == "schluesselpfand") {
        "Danach ist die Forderung wieder offen. Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, " +
            "wird sie storniert, außer das Pfand war schon ausgezahlt."
    } else {
        "Danach ist die Forderung wieder offen."
    }

    fun zurueckgenommenMeldung(stand: String): String = if (stand == "erlassen") "Erlass zurückgenommen." else "Zahlung zurückgenommen."

    const val GRUND_HOECHSTENS = 500

    private val lastschriftstand = mapOf(
        "geplant" to ("Angekündigt" to Ton.GELB), "eingereicht" to ("Eingereicht" to Ton.BLAU),
        "eingezogen" to ("Eingezogen" to Ton.GRUEN), "zurueckgegeben" to ("Zurückgegeben" to Ton.ROT),
        "verworfen" to ("Entfallen" to Ton.GRAU),
    )
    private val zahlungsweg = mapOf("lastschrift" to "Lastschrift", "ueberweisung" to "Überweisung", "bar" to "Bar", "erlass" to "Erlass")
    private val rueckgabefolge = mapOf(
        "erneut" to "Erneut einziehen", "bezahlt" to "Anders bezahlt", "storniert" to "Storniert", "melden" to "Zur Klärung",
    )

    /** Ein Eintrag aus forderung_akte als Zeile im Verlauf (wie verlaufZeile im Web). */
    fun verlaufZeile(v: ForderungVerlaufEintrag): Triple<String, String, Ton> {
        val wann = v.datum?.let { datum(it) } ?: tag(v.zeit)
        fun teile(vararg t: String?) = t.filterNot { it.isNullOrBlank() }.joinToString(" · ")
        return when (v.art) {
            "angelegt" -> Triple("Angelegt", tag(v.zeit), Ton.GRUEN)
            "lastschrift" -> {
                val (wort, ton) = lastschriftstand[v.stand] ?: ((v.stand ?: "") to Ton.GRAU)
                Triple(
                    "Lastschrift · $wort",
                    teile(v.einzugstag?.let { "Abbuchung ${datum(it)}" }, if (v.gilt == false) "nicht mehr dabei" else null),
                    if (ton == Ton.GRUEN || ton == Ton.ROT) ton else Ton.GRAU,
                )
            }
            "zahlung" -> {
                val zurueck = (v.betragCent ?: 0) < 0
                if (v.weg == "erlass") {
                    Triple(if (zurueck) "Erlass zurückgenommen" else "Erlassen", teile(wann, v.notiz), Ton.GRAU)
                } else {
                    Triple(
                        if (zurueck) "Zahlung zurückgenommen" else "Bezahlt",
                        teile("${zahlungsweg[v.weg] ?: v.weg ?: ""}, $wann", v.notiz, v.gebuchtVon?.let { "von $it" }),
                        if (zurueck) Ton.ROT else Ton.GRUEN,
                    )
                }
            }
            "rueckgabe" -> Triple(
                "Zurückgegeben",
                teile(
                    wann, v.grund,
                    v.folge?.let { "Folge: ${rueckgabefolge[it] ?: it}" },
                    v.aufloesung?.let { "geklärt: ${rueckgabefolge[it] ?: it}" },
                    v.bankgebuehrCent?.takeIf { it != 0 }?.let { "Bankgebühr ${Geld.formatCents(it)}" },
                ),
                Ton.ROT,
            )
            "storniert" -> Triple("Storniert", teile(tag(v.zeit), v.grund), Ton.GRAU)
            else -> Triple(v.art, tag(v.zeit), Ton.GRAU)
        }
    }

    // ---- Mandat -------------------------------------------------------------------

    fun mandatTon(stand: String): Ton = when (stand) {
        "aktiv" -> Ton.GRUEN
        "gesperrt" -> Ton.ROT
        else -> Ton.GRAU
    }

    // ---- Beitragsarten und Staffel ------------------------------------------------

    /** "120,00 € im Jahr"; ohne Preis fuer dieses Jahr ein Strich wie im Web. */
    fun jahrespreis(a: Beitragsart): String = a.preisCent?.let { "${Geld.formatCents(it)} im Jahr" } ?: "—"

    const val STAFFEL_SATZ = "Wer im Laufe des Jahres eintritt, zahlt im ersten Jahr nur diesen Anteil, gerundet auf volle Euro. " +
        "Monate ohne Zeile zahlen den vollen Beitrag."

    fun staffelEingaben(zeilen: List<StaffelZeile>): List<StaffelEingabe> =
        zeilen.map { StaffelEingabe(it.monatVon, it.monatBis, zahl(it.anteilProzent)) }

    private fun zahl(x: Double): String = if (x == Math.floor(x)) x.toLong().toString() else x.toString().replace('.', ',')

    /** Die Eingaben als Staffel; ein Anteil, der keine Zahl ist, wird zu -1 und faellt in staffelFehler auf. */
    fun staffel(eingaben: List<StaffelEingabe>): List<StaffelZeile> = eingaben.map {
        StaffelZeile(it.von, it.bis, it.anteil.trim().replace(',', '.').toDoubleOrNull() ?: -1.0)
    }

    /** staffelFehler aus dem Kern, vor dem Speichern. */
    fun staffelPruefen(eingaben: List<StaffelEingabe>): String? = Verwaltung.staffelFehler(staffel(eingaben))

    /** Erste freie Monatsfolge. Ohne Staffel bleibt das zweite Halbjahr der Vorschlag. */
    fun neueZeile(eingaben: List<StaffelEingabe>): StaffelEingabe? {
        val frei = (1..12).filter { monat -> eingaben.none { monat in it.von..it.bis } }
        val von = if (eingaben.isEmpty()) 7 else frei.firstOrNull() ?: return null
        val bis = (von..12).takeWhile { it in frei }.last()
        return StaffelEingabe(von, bis, "")
    }

    // ---- Rechtstexte --------------------------------------------------------------

    /** "Fassung 2 · gültig ab 01.10.2026" */
    fun fassungText(f: RechtstextFassung): String =
        listOfNotNull("Fassung ${f.fassung}", f.gueltigAb?.let { "gültig ab ${datum(it)}" }).joinToString(" · ")

    const val FASSUNG_SATZ = "Der neue Text gilt sofort. Zustimmen muss ihm, wer das Onboarding noch vor sich hat. " +
        "Wer es abgeschlossen hat, wird nicht neu gefragt."

    /**
     * Ob jetzt genau dieser Entwurf gilt, obwohl die Antwort auf das Speichern verloren ging: die geltende Fassung
     * nach `vorher` mit demselben Titel (den trimmt die Datenbank) und Text. "Text bearbeiten" behaelt die Zeile
     * (`id`), eine neue Fassung muss auch fuer denselben Kreis gelten.
     */
    fun entwurfGilt(aktiv: RechtstextFassung?, vorher: Int?, id: String?, titel: String, text: String, giltFuer: String): Boolean = when {
        aktiv == null || aktiv.fassung <= (vorher ?: 0) -> false
        aktiv.titel != titel.trim() || aktiv.textMd != text -> false
        else -> if (id != null) aktiv.id == id else aktiv.giltFuer == giltFuer
    }

    /** Die Rueckfrage vor dem Veroeffentlichen nennt die Folge, wie im Web und in iOS. */
    fun fassungFrage(aktiv: Int?): String = if (aktiv == null) "Sie ist danach sofort öffentlich lesbar." else "Sie ersetzt sofort Fassung $aktiv."

    /** Unter dem Formular "Text bearbeiten": rechtstext_aendern vergibt die naechste Nummer, die id bleibt. */
    const val BEARBEITEN_SATZ = "Der geänderte Text bekommt die nächste Fassungsnummer und gilt ab heute."

    const val MD_HILFE = "Überschriften mit ##, Aufzählungen mit -, fett mit **Sternchen**."

    const val TITEL_HOECHSTENS = 200

    /**
     * Ein schmaler Markdown-Leser wie MarkdownText im Web: Zeile fuer Zeile.
     * Eine Ueberschrift (#, ##, ###) gilt nur fuer ihre Zeile, eine Aufzaehlung
     * (- oder *) beginnt auch direkt unter einem Satz, Leerzeilen trennen Absaetze.
     */
    fun markdown(md: String, ohneTitel: Boolean = false): List<MdBlock> {
        val bloecke = mutableListOf<MdBlock>()
        var leer = true
        var anfang = true
        for (zeile in md.replace("\r\n", "\n").split("\n").map { it.trim() }) {
            val kopf = Regex("^(#{1,6})\\s+(.*)$").find(zeile)
            val punkt = Regex("^[-*]\\s+(.*)$").find(zeile)
            val letzter = if (leer) null else bloecke.lastOrNull()
            leer = zeile.isEmpty()
            // Wie im Web: Die erste #-Ueberschrift wiederholt den Titel der Seite.
            val titel = !leer && anfang && kopf?.groupValues?.get(1) == "#"
            if (!leer) anfang = false
            when {
                leer -> Unit
                titel && ohneTitel -> Unit
                kopf != null -> bloecke += MdBlock.Ueberschrift(kopf.groupValues[1].length, kopf.groupValues[2])
                punkt != null && letzter is MdBlock.Liste -> bloecke[bloecke.lastIndex] = MdBlock.Liste(letzter.punkte + punkt.groupValues[1])
                punkt != null -> bloecke += MdBlock.Liste(listOf(punkt.groupValues[1]))
                letzter is MdBlock.Absatz -> bloecke[bloecke.lastIndex] = MdBlock.Absatz(letzter.zeilen + zeile)
                else -> bloecke += MdBlock.Absatz(listOf(zeile))
            }
        }
        return bloecke
    }

    /** **fett** im Fliesstext: die Teile mit der Angabe, ob fett. */
    fun fett(text: String): List<Pair<String, Boolean>> {
        val teile = mutableListOf<Pair<String, Boolean>>()
        var rest = 0
        for (m in Regex("\\*\\*[^*]+\\*\\*").findAll(text)) {
            if (m.range.first > rest) teile += text.substring(rest, m.range.first) to false
            teile += m.value.removeSurrounding("**") to true
            rest = m.range.last + 1
        }
        if (rest < text.length) teile += text.substring(rest) to false
        return teile
    }
}
