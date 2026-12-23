/*
 * Verwaltung: Rechtstexte, Schluessel und Beitragsstaffel (TCM-134)
 *
 * Portierung aus packages/core/src/verwaltung.ts. Was moeglich ist,
 * entscheidet die Datenbank; hier steht nur, wie die Apps es zeigen, damit
 * Web, iOS und Android dieselben Worte und Knoepfe haben. Geprueft gegen die
 * Golden Files des Bereichs verwaltung (VerwaltungGoldenTest).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement

// ---- Rechtstexte ----------------------------------------------------------------

/** Eine Zeile von rechtstexte_uebersicht(). */
data class RechtstextFassung(
    val id: String,
    val code: String,
    val fassung: Int,
    val titel: String,
    /** Enum rechtstext_kreis: mitglieder, alle */
    val giltFuer: String,
    val aktiv: Boolean,
    val textMd: String = "",
    /** "2026-10-01" */
    val gueltigAb: String? = null,
    val angelegtAm: String? = null,
    val zustimmungen: Int = 0,
    /** rechtstext_aendern geht noch: niemand hat zugestimmt. */
    val aenderbar: Boolean = false,
)

data class RechtstextGruppe(
    val code: String,
    val name: String,
    /** Vorgabe fuer die naechste Fassung: wie bisher, sonst nach der Art. */
    val giltFuer: String,
    val aktiv: RechtstextFassung?,
    /** Alle anderen Fassungen, die neueste zuerst. */
    val fruehere: List<RechtstextFassung>,
)

data class RechtstextArt(val code: String, val name: String, val giltFuer: String)

object Verwaltung {
    /** Die Texte, die es im Verein gibt, in der Reihenfolge der Seite (RECHTSTEXT_ARTEN). */
    val rechtstextArten = listOf(
        RechtstextArt("satzung", "Satzung", "mitglieder"),
        RechtstextArt("beitragsordnung", "Beitragsordnung", "mitglieder"),
        RechtstextArt("datenschutz", "Datenschutz", "alle"),
    )

    /** RECHTSTEXT_KREIS_TEXT */
    val kreisText = mapOf("mitglieder" to "Mitglieder", "alle" to "Alle mit Zugang")

    /** Antwort von rechtstexte_uebersicht(). Wirft nie. */
    fun rechtstexteLesen(json: JsonElement?): List<RechtstextFassung> = Leser.objektListe(json) { o ->
        RechtstextFassung(
            id = Leser.text(o["id"]),
            code = Leser.text(o["code"]),
            fassung = Leser.ganz(o["fassung"]),
            titel = Leser.text(o["titel"]),
            giltFuer = Leser.text(o["gilt_fuer"]).ifEmpty { "mitglieder" },
            aktiv = Leser.wahr(o["aktiv"]),
            textMd = Leser.text(o["text_md"]),
            gueltigAb = Leser.textOderNull(o["gueltig_ab"]),
            angelegtAm = Leser.textOderNull(o["angelegt_am"]),
            zustimmungen = Leser.ganz(o["zustimmungen"]),
            aenderbar = Leser.wahr(o["aenderbar"]),
        )
    }

    /**
     * Je Text eine Gruppe: Satzung, Beitragsordnung und Datenschutz immer, auch
     * ohne Text. Weitere Codes aus der Datenbank folgen nach Code, mit dem Titel
     * ihrer neuesten Fassung als Namen.
     */
    fun rechtstextGruppen(zeilen: List<RechtstextFassung>): List<RechtstextGruppe> {
        val bekannt = rechtstextArten.map { it.code }
        val weitere = zeilen.map { it.code }.distinct().filter { it !in bekannt }.sorted()
        return (bekannt + weitere).map { code ->
            val eigene = zeilen.filter { it.code == code }.sortedByDescending { it.fassung }
            val art = rechtstextArten.firstOrNull { it.code == code }
            val aktiv = eigene.firstOrNull { it.aktiv }
            RechtstextGruppe(
                code = code,
                name = art?.name ?: eigene.first().titel,
                giltFuer = eigene.firstOrNull()?.giltFuer ?: art?.giltFuer ?: "mitglieder",
                aktiv = aktiv,
                fruehere = eigene.filter { it !== aktiv },
            )
        }
    }

    /** "Niemand hat zugestimmt", "1 Person hat zugestimmt", "12 Personen haben zugestimmt" */
    fun zustimmungenText(anzahl: Int): String = when {
        anzahl <= 0 -> "Niemand hat zugestimmt"
        anzahl == 1 -> "1 Person hat zugestimmt"
        else -> "$anzahl Personen haben zugestimmt"
    }

    // ---- Schluessel und Pfand -------------------------------------------------------

    /**
     * Was ein offener Hinweis zum Pfand verlangt, fuer die Liste
     * (pfand_hinweise) und die Karte am Mitglied. Ist der Schluessel noch
     * draussen, steht das zuerst: Abhaken setzt ihn auf "zurueck".
     */
    fun pfandHinweisText(art: String, schluessel: Boolean): String = when {
        art != "zurueckzahlen" -> "Schlüssel zurückfordern"
        schluessel -> "Schlüssel zurückfordern und Pfand zurückzahlen"
        else -> "Pfand zurückzahlen"
    }

    /**
     * Stand des Schluessels einer Mitgliedschaft aus person_akte. `heute` ist
     * der Berliner Tag ("2026-12-22"). Die Bedingungen sind die von
     * schluessel_setzen, pfand_erledigen und pfand_hinweise.
     */
    fun schluesselStand(m: AkteMitgliedschaft, heute: String): SchluesselStand {
        // Nur was bezahlt wurde, gibt es zurueck; erlassenes Pfand nicht.
        val zurueckzuzahlen = m.pfandVorApp || m.pfandStand == "bezahlt"
        val rueckgabeOffen = m.pfandRueckgabeAm != null && m.pfandErledigtAm == null
        // Schluessel zurueck und nichts auszuzahlen (Zahlung zurueckgenommen, Einzug laeuft noch): nichts zu tun.
        val hinweisArt = when {
            !rueckgabeOffen -> null
            zurueckzuzahlen -> "zurueckzahlen"
            m.schluessel -> "zurueckfordern"
            else -> null
        }
        val forderungOffen = m.pfandStand != null && m.pfandStand != "bezahlt" && m.pfandStand != "erlassen"
        val beendet = m.ende != null && m.ende < heute

        val pfand = when {
            m.pfandVorApp -> "Pfand schon vor der App bezahlt"
            m.pfandStand == null -> "ohne Pfand"
            m.pfandStand == "bezahlt" -> "Pfand bezahlt"
            m.pfandStand == "erlassen" -> "Pfand erlassen"
            else -> "Pfand noch offen"
        }

        val aktionen = buildList {
            if (hinweisArt != null) add(SchluesselAktion.ABHAKEN)
            if (!beendet) add(if (m.schluessel) SchluesselAktion.ZURUECKNEHMEN else SchluesselAktion.AUSGEBEN)
        }

        return SchluesselStand(
            text = when {
                m.schluessel -> "Schlüssel ausgegeben, $pfand"
                forderungOffen -> "Kein Schlüssel ausgegeben, Pfandforderung noch offen"
                else -> "Kein Schlüssel ausgegeben"
            },
            hinweis = hinweisArt?.let { pfandHinweisText(it, m.schluessel) },
            hinweisArt = hinweisArt,
            keinNeuesPfand = when {
                m.schluessel -> null
                m.pfandStand == "bezahlt" || (m.pfandVorApp && rueckgabeOffen) ->
                    "Das Pfand liegt noch beim Verein und gilt weiter. Es entsteht keine neue Forderung."
                forderungOffen -> "Die Pfandforderung von zuvor gilt weiter. Es entsteht keine neue."
                else -> null
            },
            folge = when {
                !m.schluessel -> null
                zurueckzuzahlen -> "Danach steht hier der Hinweis, das Pfand zurückzuzahlen."
                m.pfandStand == null || m.pfandStand == "erlassen" -> "Es gibt kein Pfand zurückzuzahlen."
                // Was schon bei der Bank liegt, storniert forderung_stornieren nicht.
                m.pfandStand == "im_einzug" ->
                    "Das Pfand wird gerade eingezogen. Sobald es bezahlt ist, steht hier der Hinweis, es zurückzuzahlen."
                m.pfandStand == "angekuendigt" ->
                    "Das offene Pfand wird storniert. Steht es schon in einer Bankdatei, wird es noch eingezogen, " +
                        "und danach steht hier der Hinweis, es zurückzuzahlen."
                else -> "Das offene Pfand wird storniert."
            },
            aktionen = aktionen,
        )
    }

    // ---- Anteil im Eintrittsjahr (Beitragsstaffel) ---------------------------------

    /** MONATSNAMEN */
    val monatsnamen = listOf(
        "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember",
    )

    /** beitragsarten_uebersicht().staffel, nach Monat sortiert. Wirft nie. */
    fun staffelLesen(json: JsonElement?): List<StaffelZeile> = Leser.objektListe(json) { o ->
        StaffelZeile(
            monatVon = (Leser.zahlOderNull(o["monat_von"]) ?: 0.0).toInt(),
            monatBis = (Leser.zahlOderNull(o["monat_bis"]) ?: 0.0).toInt(),
            anteilProzent = Leser.zahlOderNull(o["anteil_prozent"]) ?: 0.0,
        )
    }
        .filter { it.monatVon >= 1 && it.monatBis <= 12 && it.monatVon <= it.monatBis }
        .sortedBy { it.monatVon }

    /** 50.0 -> "50", 12.5 -> "12.5", wie JavaScript eine Zahl schreibt. */
    private fun zahlText(x: Double): String = if (x == Math.floor(x) && !x.isInfinite()) x.toLong().toString() else x.toString()

    /**
     * "Eintritt Juli bis September: 50 %, Oktober bis Dezember: 25 %". Ohne
     * Staffel "Voller Beitrag, egal in welchem Monat". Monate ohne Zeile zahlen
     * den vollen Beitrag.
     */
    fun staffelText(staffel: List<StaffelZeile>): String {
        if (staffel.isEmpty()) return "Voller Beitrag, egal in welchem Monat"
        val teile = staffel.sortedBy { it.monatVon }.map { z ->
            val von = monatsnamen.getOrNull(z.monatVon - 1) ?: ""
            val bis = monatsnamen.getOrNull(z.monatBis - 1) ?: ""
            "${if (z.monatVon == z.monatBis) von else "$von bis $bis"}: ${zahlText(z.anteilProzent)} %"
        }
        return "Eintritt ${teile.joinToString(", ")}"
    }

    /**
     * Was an einer eingegebenen Staffel nicht stimmt, sonst null. Dieselben
     * Regeln wie beitragsstaffel_setzen, damit der Satz schon im Formular steht.
     */
    fun staffelFehler(staffel: List<StaffelZeile>): String? {
        for (z in staffel) {
            if (z.monatVon > z.monatBis) return "Der erste Monat darf nicht nach dem letzten liegen."
            val a = z.anteilProzent
            if (a != Math.floor(a) || a.isInfinite() || a < 0 || a > 100) {
                return "Der Anteil ist eine ganze Zahl zwischen 0 und 100."
            }
        }
        val sortiert = staffel.sortedBy { it.monatVon }
        for (i in 1 until sortiert.size) {
            if (sortiert[i].monatVon <= sortiert[i - 1].monatBis) return "Jeder Monat darf nur einmal vorkommen."
        }
        return null
    }
}

enum class SchluesselAktion(val wert: String) {
    AUSGEBEN("ausgeben"),
    ZURUECKNEHMEN("zuruecknehmen"),
    ABHAKEN("abhaken"),
}

data class SchluesselStand(
    /** Ein Satzteil ohne Punkt, z. B. "Schluessel ausgegeben, Pfand noch offen" */
    val text: String,
    /** Der offene Hinweis: was noch zu tun ist, bevor man ihn abhakt. */
    val hinweis: String?,
    /** Was pfand_erledigen als p_art bekommt ("zurueckzahlen", "zurueckfordern"); hat sich der Hinweis inzwischen geaendert, lehnt sie ab. */
    val hinweisArt: String?,
    /** Warum beim Ausgeben kein neues Pfand entsteht, fuer das Blatt. null: Der Verein fordert Pfand wie immer. */
    val keinNeuesPfand: String?,
    /** Was beim Zuruecknehmen mit dem Pfand geschieht, fuer die Rueckfrage. Ohne Schluessel null. */
    val folge: String?,
    /** Was die Datenbank jetzt annimmt, in der Reihenfolge der Knoepfe. */
    val aktionen: List<SchluesselAktion>,
)

/** Eine Zeile der Staffel, wie beitragsstaffel_setzen sie nimmt. */
data class StaffelZeile(val monatVon: Int, val monatBis: Int, val anteilProzent: Double)
