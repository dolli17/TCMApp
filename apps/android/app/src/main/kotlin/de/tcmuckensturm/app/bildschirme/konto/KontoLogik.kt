/*
 * Was das Konto zeigt, als reine Funktionen
 *
 * Wie Bildschirme/Konto/KontoLogik.swift der iOS-App und apps/web/src/app/konto:
 * Texte und Auswahl ohne Compose, geprueft in KontoLogikTest. Die Regeln
 * (was offen ist, Arbeitsdienst, Kuendigung) kommen aus dem Kern;
 * `Abschnitt` kommt aus Home (HomeLogik.kt).
 */

package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.Arbeitsdienst
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.Forderungen
import de.tcmuckensturm.kern.MandatAktion
import de.tcmuckensturm.kern.MandatHinweis
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.MeinBeitrag
import de.tcmuckensturm.kern.MeinMandat
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Merkmaltexte
import de.tcmuckensturm.kern.Profil
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zahlen
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.math.min

/** Alles, was der Konto-Tab laedt; jede Quelle fuer sich. */
data class KontoInhalt(
    val profil: Abschnitt<MeinProfil?>,
    /** meine_forderungen: die eigenen und die, fuer die man zahlt. */
    val forderungen: Abschnitt<List<ForderungZeile>>,
    val getraenke: Abschnitt<List<EigenesGetraenk>>,
    val dienst: Abschnitt<ArbeitsdienstZeile?>,
    val mandat: Abschnitt<MeinMandat?>,
    val merkmale: Abschnitt<List<MerkmalZeile>>,
    val beitrag: Abschnitt<MeinBeitrag?> = Abschnitt.Wert(null),
    /** Die angemeldete Person (ich().person.id). */
    val ichId: String = "",
    /** mandat_vorschau: ob und mit welchem Text sich ein Mandat erteilen laesst (TCM-123). */
    val vorschau: Abschnitt<MandatVorschau?> = Abschnitt.Wert(null),
)

/** Ein Merkmal mit allen seinen Werten (buendeln in MerkmaleKarte.tsx). */
data class Merkmal(
    val code: String,
    val name: String,
    val beschreibung: String,
    val art: String,
    val multiple: Boolean,
    val darfIch: Boolean,
    val optionen: List<MerkmalZeile.Option>,
    val werte: List<Wert>,
) {
    data class Wert(val option: String?, val label: String?, val text: String?, val seit: String?)

    enum class Darstellung {
        /** Nur der Verein darf es aendern. */
        NUR_LESEN,
        JA_NEIN,

        /** Eine Liste mit genau einem Wert und 2-4 Optionen: eine Wahl untereinander (U71). */
        EINZELWAHL,

        /** Mehrere Werte als Marken mit "+ Option". */
        LISTE,

        /** Text, Datum oder Zahl mit Speichern. */
        EINGABE,
    }

    val gesetzt: Boolean get() = werte.isNotEmpty()

    val darstellung: Darstellung
        get() = when {
            !darfIch -> Darstellung.NUR_LESEN
            art == "ja_nein" -> Darstellung.JA_NEIN
            art == "liste" && !multiple && optionen.size in 2..4 -> Darstellung.EINZELWAHL
            art == "liste" -> Darstellung.LISTE
            else -> Darstellung.EINGABE
        }
}

/** Die Marke unter einer Forderung (Statusmarke in konto.tsx). */
data class Statusmarke(val text: String, val ton: Ton) {
    enum class Ton { GOLD, ROT, GRAU }
}

object KontoLogik {
    // ---- Profilkopf -----------------------------------------------------------

    /** "NB" fuer den Avatar im Kopf. */
    fun initialen(vorname: String, nachname: String): String = (vorname.take(1) + nachname.take(1)).uppercase()

    /** Der frueheste Einzugstag offener Forderungen als "18.12."; nichts angekuendigt: null. */
    fun naechsterEinzug(forderungen: List<ForderungZeile>): String? {
        val tag = forderungen.filter { Abrechnung.istOffeneForderung(it.stand) }
            .mapNotNull { it.einzugstag?.takeIf(String::isNotEmpty) }.minOrNull() ?: return null
        val d = tagDatum(tag)
        return if (d.length == 10) d.take(6) else d
    }

    /** "•••• •••• •••• 0284" gross auf der Bankkarte. */
    fun ibanMaskiert(m: MeinMandat): String =
        m.mandat?.ibanEnde?.takeIf { it.isNotEmpty() }?.let { "•••• •••• •••• $it" } ?: "–"

    /** "Mitglied seit 2019" und der Stand einer Kuendigung, wie im Web. */
    fun marken(p: MeinProfil?, heute: String = Zeit.berlinDay(Instant.now())): List<String> {
        if (p == null) return emptyList()
        val liste = mutableListOf<String>()
        val beginn = p.mitgliedschaft?.beginn.orEmpty()
        if (p.mitglied && beginn.length >= 4) liste += "Mitglied seit ${beginn.take(4)}"
        de.tcmuckensturm.kern.Kuendigung.stand(p.mitgliedschaft, heute)
            ?.takeIf { it.stand != de.tcmuckensturm.kern.Kuendigung.StandArt.LAEUFT }
            ?.let { liste += it.text }
        return liste
    }

    /** Name als Titel der Seite "Persönlich und Einstellungen" (docs/begriffe.md: kein "Profil"). */
    fun profilTitel(p: MeinProfil?): String =
        listOfNotNull(p?.vorname, p?.nachname).filter { it.isNotBlank() }.joinToString(" ").ifEmpty { "Persönlich und Einstellungen" }

    /** Die Marken als eine Zeile unter dem Namen: "Mitglied seit 2019". */
    fun markenZeile(p: MeinProfil?): String? = marken(p).takeIf { it.isNotEmpty() }?.joinToString(" · ")

    // ---- Abrechnung -----------------------------------------------------------

    /** Offen ist, was noch eingezogen oder bezahlt werden muss (Abrechnung.istOffeneForderung). */
    fun offen(liste: List<ForderungZeile>): List<ForderungZeile> = liste.filter { Abrechnung.istOffeneForderung(it.stand) }

    /** Wie viele Posten die Abrechnung zeigt: offene Forderungen und der laufende Getraenkemonat. */
    fun posten(offen: List<ForderungZeile>, getraenkeLaufend: Int): Int = offen.size + if (getraenkeLaufend > 0) 1 else 0

    /** Die Zeile im Konto: "Offen" mit "3 Posten" darunter, ohne Posten "Nichts offen". */
    fun abrechnungKurz(posten: Int): Pair<String, String?> =
        if (posten == 0) "Nichts offen" to null else "Offen" to (if (posten == 1) "1 Posten" else "$posten Posten")

    fun zurueckText(anzahl: Int): String? = Abrechnung.ruecklastschriftText(anzahl)

    /** Zurueckgegebene Lastschriften unter den offenen Forderungen. */
    fun zurueck(offen: List<ForderungZeile>): Int = offen.count { Abrechnung.istZurueck(it.stand) }

    /** "Beitrag 2026": die Bezeichnung der Datenbank, sonst Art und Zeitraum. */
    fun forderungTitel(f: ForderungZeile): String {
        val art = Forderungen.chargeKindLabel(f.art) ?: f.art
        val titel = f.bezeichnung.ifEmpty { art }
        val zeitraum = f.zeitraum?.takeIf { it.isNotEmpty() && !titel.contains(it) }
        return if (zeitraum != null) "$titel $zeitraum" else titel
    }

    /** Forderungen plus die Getraenke des laufenden Monats - die ehrliche Zahl. */
    fun summe(offen: List<ForderungZeile>, getraenkeLaufend: Int): Int = offen.sumOf { it.betragCent } + getraenkeLaufend

    /** Die Marke einer Forderung: angekuendigt oder im Einzug mit Tag "Einzug am …", sonst FORDERUNGSSTAND. */
    fun statusmarke(stand: String, einzugstag: String?): Statusmarke {
        if (stand == "laufend") return Statusmarke("läuft noch", Statusmarke.Ton.GRAU)
        val ton = when (stand) {
            "ruecklaeufer", "zur_klaerung" -> Statusmarke.Ton.ROT
            "offen", "angekuendigt", "im_einzug" -> Statusmarke.Ton.GOLD
            else -> Statusmarke.Ton.GRAU
        }
        if (!einzugstag.isNullOrEmpty() && (stand == "angekuendigt" || stand == "im_einzug")) {
            return Statusmarke("Einzug am ${tagDatum(einzugstag)}", ton)
        }
        return Statusmarke(Veranstaltungen.forderungsstand[stand] ?: stand, ton)
    }

    /** "Getränke Oktober" */
    fun getraenkeTitel(jetzt: Instant): String = "Getränke ${Zeit.monatLang(jetzt)}"

    // ---- Arbeitsdienst --------------------------------------------------------

    /** "Stunden 2026" - die Zeile im Konto, sie fuehrt in den Reiter Arbeitsdienst. */
    fun dienstZeile(d: ArbeitsdienstZeile): String = "Stunden ${d.jahr ?: ""}".trim()

    /** "6 / 10 h", ohne Soll "6 h". Stunden sind ganze Zahlen (Entscheidung vom 10.12.2026). */
    fun dienstWert(d: ArbeitsdienstZeile): String {
        val ist = d.ist ?: 0.0
        val soll = d.soll ?: 0.0
        return if (soll > 0) "${Zahlen.deutsch(ist)} / ${Zahlen.deutsch(soll)} h" else "${Zahlen.deutsch(ist)} h"
    }

    /** Der Satz aus arbeitsdienstText (kern/Arbeitsdienst.kt). */
    fun dienstText(d: ArbeitsdienstZeile): String = Arbeitsdienst.arbeitsdienstText(d.stand).satz

    fun dienstAnteil(d: ArbeitsdienstZeile): Double {
        val soll = d.soll ?: 0.0
        return if (soll > 0) min(1.0, (d.ist ?: 0.0) / soll) else 0.0
    }

    /** Fuer TalkBack: "4 von 10 Stunden geleistet" */
    fun dienstBedienText(d: ArbeitsdienstZeile): String =
        "${Zahlen.deutsch(d.ist ?: 0.0)} von ${Zahlen.deutsch(d.soll ?: 0.0)} Stunden geleistet"

    // ---- Mandat ---------------------------------------------------------------

    /** Die Zeilen der Mandatsansicht; ohne Mandat leer. */
    fun mandatZeilen(m: MeinMandat): List<Pair<String, String>> {
        val x = m.mandat ?: return emptyList()
        val iban = x.ibanEnde?.takeIf { it.isNotEmpty() }?.let { "•••• $it" } ?: "–"
        return listOf(
            "Kontoinhaber" to leerStrich(x.inhaber),
            "IBAN" to iban,
            "Bank" to leerStrich(x.bank),
            "Mandatsreferenz" to x.referenz,
            "Erteilt am" to tagDatum(x.erteiltAm),
        ) + listOfNotNull(x.beendetAm?.takeIf { it.isNotEmpty() }?.let { "Beendet am" to tagDatum(it) })
    }

    /** MANDATSSTAND (forderungen.ts); ein unbekannter Stand bleibt, wie er ist (beschriftung). */
    /**
     * Die Marke des Mandats wie auf konto/bank: "Mandat aktiv", "Mandat widerrufen"
     * (Teil 23, Z-m). Die Tabelle liegt im Kern und steht unter dem Golden-Test (Teil 24, Y-b).
     */
    fun mandatMarke(stand: String): String = Abrechnung.mandatMarke(stand)

    fun mandatAktiv(stand: String?): Boolean = stand == "aktiv"

    /**
     * meine_forderungen liefert auch, was man fuer andere zahlt: gehoert ein Posten
     * nicht einem selbst, steht bei jedem, wen er betrifft (wie konto/abrechnung im Web).
     */
    fun mitPerson(offen: List<ForderungZeile>, ichId: String): Boolean =
        if (ichId.isEmpty()) offen.map { it.personId }.distinct().size > 1 else offen.any { it.personId != ichId }

    // ---- Mandat und Zahler (Teil 21, S7/W10) ---------------------------------

    /**
     * Der Hinweis auf der Karte "Offen", wenn das Mandat fehlt (TCM-123); mit
     * ihm ist die ganze Karte rot. null auch nach einem Ladefehler. Das Konto
     * kennt kein Alter (Entscheidung vom 19.12.2026); ob das Formular geht,
     * sagt mandat_vorschau.
     */
    fun ohneMandat(d: KontoInhalt): MandatHinweis? {
        if (d.forderungen.fehler != null || d.getraenke.fehler != null) return null
        val hinweis = Mandatregeln.mandatHinweis(
            ichId = d.ichId,
            minderjaehrig = false,
            andere = false,
            mandat = d.mandat.wert,
            zahler = d.beitrag.wert?.zahler,
            staende = d.forderungen.wert.orEmpty().map { it.stand },
            getraenkeLaufendCents = Startseite.sumOpenDrinks(d.getraenke.wert.orEmpty()),
        )
        // Den Knopf nur, wenn das Formular auch geht (mandat_vorschau: volljaehrig, moeglich, mit Mandatstext);
        // sonst auch keine Aufforderung im Satz.
        if (hinweis == null || mandatAktion(d).knopf != null) return hinweis
        val text = if (hinweis.text == Mandatregeln.KEIN_MANDAT) Mandatregeln.KEIN_MANDAT_OHNE_FORMULAR else hinweis.text
        return MandatHinweis(text, knopf = false)
    }

    /** Der Knopf unter "Bankverbindung & Mandat" oder der Satz, warum nicht. */
    fun mandatAktion(d: KontoInhalt): MandatAktion = Mandatregeln.mandatAktion(d.mandat.wert?.mandat?.stand, d.vorschau.wert)

    const val MANDAT_ERSETZT = "Mit dem neuen Mandat wird dein bisheriges automatisch widerrufen."

    /** Was vor dem neuen Mandat zu sagen ist, wie im Blatt im Web. */
    fun mandatHinweise(d: KontoInhalt): List<String> {
        val m = d.mandat.wert
        return listOfNotNull(
            MANDAT_ERSETZT.takeIf { mandatAktiv(m?.mandat?.stand) },
            m?.let { Mandatregeln.laufendeEinzuegeText(it, vorWechsel = true) },
            Mandatregeln.zahlerWechselText(d.beitrag.wert?.zahler),
        )
    }

    /** Wenn es nie ein Mandat gab, wie im Web (konto/bank). */
    const val MANDAT_FEHLT = Abrechnung.MANDAT_FEHLT

    /**
     * Die Zeile unter "SEPA-Lastschrift" in der Abrechnung, wie
     * konto/abrechnung im Web, aus mein_mandat. null nach einem Ladefehler.
     */
    fun sepaText(mandat: Abschnitt<MeinMandat?>): String? {
        if (mandat.fehler != null) return null
        // Ein widerrufenes oder erloschenes Mandat steht mit seiner Marke da (Teil 23, Z-m);
        // "Noch kein Mandat" nur, wenn es nie eines gab. Der Text kommt aus dem Kern
        // (Abrechnung.mandatZeile, gegen packages/core/golden/mandatZeile.json; Teil 24, Y-b).
        return Abrechnung.mandatZeile(mandat.wert?.mandat)
    }

    /**
     * Der Satz unter den Posten, wie abrechnungFuss in iOS: der Einzug ueber
     * "dein" Mandat nur mit aktivem Mandat (Teil 23, Z-n).
     */
    fun abrechnungFuss(mandat: Abschnitt<MeinMandat?>): String {
        val getraenke = "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug."
        if (!mandatAktiv(mandat.wert?.mandat?.stand)) return getraenke
        return "Der Einzug läuft über dein SEPA-Mandat. $getraenke"
    }

    /** "Zahlt auch für Lena und Tom", wenn das Mandat fuer weitere Personen gilt. */
    fun zahltFuerText(m: MeinMandat): String? =
        m.zahltFuer.map { it.vorname }.filter { it.isNotEmpty() }.takeIf { it.isNotEmpty() }
            ?.let { namen -> "Gilt auch für " + if (namen.size == 1) namen[0] else namen.dropLast(1).joinToString(", ") + " und " + namen.last() }

    private fun leerStrich(s: String?): String = if (s.isNullOrEmpty()) "–" else s

    // ---- Datum ----------------------------------------------------------------

    /**
     * "2026-11-01" -> "01.11.2026"; ein Zeitstempel wird erst in Berliner
     * Zeit zum Tag. Was sich nicht lesen laesst, bleibt, wie es ist.
     */
    fun tagDatum(wert: String): String {
        val tag = if (wert.length == 10) wert else Zeit.datum(wert)?.let(Zeit::berlinDay) ?: return wert
        val teile = tag.split("-")
        if (teile.size != 3) return wert
        return "${teile[2]}.${teile[1]}.${teile[0]}"
    }

    // ---- Merkmale -------------------------------------------------------------

    /** Aus den Zeilen der RPC wird je Merkmal ein Eintrag; nur, was das Mitglied selbst pflegen darf. */
    fun merkmale(zeilen: List<MerkmalZeile>): List<Merkmal> {
        val liste = linkedMapOf<String, Merkmal>()
        for (z in zeilen) {
            val m = liste.getOrPut(z.code) {
                Merkmal(
                    code = z.code,
                    name = z.name ?: z.code,
                    beschreibung = Merkmaltexte.merkmalBeschreibung(z.code, z.beschreibung ?: "", Merkmaltexte.Sicht.MITGLIED),
                    art = z.wertart ?: "text",
                    multiple = z.mehrfach ?: false,
                    darfIch = z.darfIch ?: false,
                    optionen = z.optionen ?: emptyList(),
                    werte = emptyList(),
                )
            }
            // Die RPC liefert auch Merkmale ohne Wert - dann bleibt die Liste leer.
            if (z.gesetztAm != null) {
                liste[z.code] = m.copy(werte = m.werte + Merkmal.Wert(z.optionWert, z.optionBezeichnung, z.textwert, z.gesetztAm))
            }
        }
        return liste.values.filter { m -> zeilen.any { it.code == m.code && it.selbstAenderbar == true } }
    }

    /** Zeigt "Einwilligungen" in den Einstellungen nur, wenn es etwas zu pflegen gibt. */
    fun zeigeEinwilligungen(zeilen: List<MerkmalZeile>?): Boolean = zeilen.orEmpty().any { it.selbstAenderbar == true }

    /** "gesetzt · nur der Verein kann das ändern" */
    fun nurLesenText(m: Merkmal): String {
        val wert = if (m.gesetzt) m.werte[0].label ?: m.werte[0].text ?: "gesetzt" else "nicht gesetzt"
        return "$wert · nur der Verein kann das ändern"
    }

    /** Die Optionen, die noch nicht gesetzt sind ("+ Option"). */
    fun freieOptionen(m: Merkmal): List<MerkmalZeile.Option> = m.optionen.filter { o -> m.werte.none { it.option == o.wert } }

    // ---- Tennis ---------------------------------------------------------------

    const val TENNIS_ERKLAERUNG = Profil.LK_WICHTIG_TEXT
    const val TENNIS_LEER = "Noch keine Angaben"
    const val NULIGA_LABEL = "nuLiga-ID"

    /** "LK14,5 · nuLiga 12345678", ohne Angaben "Noch keine Angaben". */
    fun tennisUebersicht(p: MeinProfil?): String = Profil.tennisKurzfassung(p?.lk, p?.nuligaId)
}
