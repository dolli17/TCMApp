/*
 * Die Abrechnung im Konto: Forderungen und Mandat
 *
 * Portierung der Leser aus packages/core/src/abrechnung.ts, wie
 * Kern/Abrechnung.swift der iOS-App. Eine gescheiterte Abfrage ist nicht
 * "nichts offen" (B14): schlaegt eine Quelle fehl, zeigt das Konto weder
 * Anzahl noch Summe (TCM-42).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Eine Forderung, wie private.forderung_zeile sie liefert (meine_forderungen). */
data class ForderungZeile(
    val id: String,
    /** Enum forderungsart */
    val art: String,
    val zeitraum: String?,
    val bezeichnung: String,
    val betragCent: Int,
    val faelligAb: String,
    /** Enum forderungsstand */
    val stand: String,
    /** Einzugstag der laufenden Lastschrift, sonst null */
    val einzugstag: String?,
)

data class Mandat(
    val id: String,
    val referenz: String,
    val erteiltAm: String,
    /** Enum mandatsstand */
    val stand: String,
    val beendetAm: String?,
    val inhaber: String?,
    val bank: String?,
    val ibanEnde: String?,
)

/** Was schon in einer Bankdatei steckt oder bei der Bank liegt: Ein Wechsel des Mandats aendert es nicht mehr (TCM-123). */
data class LaufendeLastschrift(val einzugstag: String, val betragCent: Int, val mandatId: String, val ibanEnde: String?)

data class MeinMandat(
    /** Das laufende Mandat, sonst das juengste; null ohne Mandat. */
    val mandat: Mandat? = null,
    val laufendeLastschriften: List<LaufendeLastschrift> = emptyList(),
)

/** Stand fuer die Zeile im Konto (AbrechnungKurz). */
sealed interface AbrechnungKurz {
    data object Fehler : AbrechnungKurz

    data class Stand(val posten: Int, val summeCents: Int, val zurueck: Int) : AbrechnungKurz
}

object Abrechnung {
    private fun forderungZeileLesen(o: JsonObject) = ForderungZeile(
        id = Leser.text(o["id"]),
        art = Leser.text(o["art"]),
        zeitraum = Leser.textOderNull(o["zeitraum"]),
        bezeichnung = Leser.text(o["bezeichnung"]),
        betragCent = Leser.ganz(o["betrag_cent"]),
        faelligAb = Leser.text(o["faellig_ab"]),
        stand = Leser.text(o["stand"]),
        einzugstag = Leser.textOderNull(o["einzugstag"]),
    )

    /** Antwort von meine_forderungen(). Wirft nie. */
    fun meineForderungenLesen(json: JsonElement?): List<ForderungZeile> = Leser.objektListe(json, ::forderungZeileLesen)

    /** Antwort von mein_mandat(). Wirft nie. */
    fun meinMandatLesen(json: JsonElement?): MeinMandat {
        val o = Leser.objekt(json)
        return MeinMandat(
            mandat = Leser.objektOderNull(o["mandat"])?.let { m ->
                Mandat(
                    id = Leser.text(m["id"]),
                    referenz = Leser.text(m["referenz"]),
                    erteiltAm = Leser.text(m["erteilt_am"]),
                    stand = Leser.text(m["stand"]),
                    beendetAm = Leser.textOderNull(m["beendet_am"]),
                    inhaber = Leser.textOderNull(m["inhaber"]),
                    bank = Leser.textOderNull(m["bank"]),
                    ibanEnde = Leser.textOderNull(m["iban_ende"]),
                )
            },
            laufendeLastschriften = Leser.objektListe(o["laufende_lastschriften"]) {
                LaufendeLastschrift(
                    Leser.text(it["einzugstag"]), Leser.ganz(it["betrag_cent"]), Leser.text(it["mandat_id"]), Leser.textOderNull(it["iban_ende"]),
                )
            },
        )
    }

    /** Die Marken der Mandatsstaende (MANDATSSTAND), festgehalten von KontoGoldenTest.mandatZeile. */
    private val mandatsstand = mapOf("aktiv" to "Aktiv", "gesperrt" to "Gesperrt", "widerrufen" to "Widerrufen", "erloschen" to "Erloschen")

    /** Die Marke des Mandats wie auf konto/bank: "Mandat aktiv", "Mandat widerrufen". Ein unbekannter Stand bleibt lesbar. */
    fun mandatMarke(stand: String): String = "Mandat ${(mandatsstand[stand] ?: stand).lowercase()}"

    /** Wenn es nie ein Mandat gab, wie im Web (konto/bank). */
    const val MANDAT_FEHLT = "Noch kein Mandat"

    /**
     * Die Zeile "SEPA-Lastschrift" der eigenen Abrechnung (mandatZeile): das
     * letzte Mandat mit seiner Marke, auch widerrufen, erloschen oder gesperrt,
     * dazu das Ende der IBAN; MANDAT_FEHLT nur, wenn es nie eines gab (Teil 24, Y-b).
     */
    fun mandatZeile(m: Mandat?): String {
        if (m == null) return MANDAT_FEHLT
        val ende = m.ibanEnde?.takeIf { it.isNotEmpty() } ?: return mandatMarke(m.stand)
        return "${mandatMarke(m.stand)} · IBAN •••• $ende"
    }

    /** Offen ist, was noch zu zahlen ist (wie private.konto_loeschen_hindernisse). */
    private val offeneStaende = setOf("offen", "ruecklaeufer", "zur_klaerung", "angekuendigt", "im_einzug")

    /** Eine Lastschrift kam zurueck, und noch ist nichts erledigt. */
    private val zurueckStaende = setOf("ruecklaeufer", "zur_klaerung")

    fun istOffeneForderung(stand: String): Boolean = stand in offeneStaende

    fun istZurueck(stand: String): Boolean = stand in zurueckStaende

    /**
     * Der Stand fuer die Zeile im Konto. Die Getraenke des laufenden Monats sind
     * noch keine Forderung, zaehlen aber als ein Posten mit.
     */
    fun abrechnungKurz(fehler: Boolean, forderungen: List<ForderungZeile>, getraenkeLaufendCents: Int): AbrechnungKurz {
        if (fehler) return AbrechnungKurz.Fehler
        val offen = forderungen.filter { istOffeneForderung(it.stand) }
        return AbrechnungKurz.Stand(
            posten = offen.size + if (getraenkeLaufendCents > 0) 1 else 0,
            summeCents = offen.sumOf { it.betragCent } + getraenkeLaufendCents,
            zurueck = offen.count { istZurueck(it.stand) },
        )
    }

    data class Anteil(val titel: String, val cent: Int)

    /** Nur angekündigte oder laufende Einzüge nach Termin gruppieren. Ein Datum bei Rückläufern bleibt unberücksichtigt. */
    fun abrechnungsAnteile(forderungen: List<ForderungZeile>, laufend: Int): List<Anteil> {
        val termine = sortedMapOf<String, Int>()
        var zurueck = 0
        var undatiert = 0
        for (f in forderungen) {
            if (!istOffeneForderung(f.stand)) continue
            val tag = f.einzugstag
            when {
                istZurueck(f.stand) -> zurueck += f.betragCent
                !tag.isNullOrEmpty() && (f.stand == "angekuendigt" || f.stand == "im_einzug") ->
                    termine[tag] = (termine[tag] ?: 0) + f.betragCent
                else -> undatiert += f.betragCent
            }
        }
        return buildList {
            for ((tag, cent) in termine) add(Anteil("Einzug am ${datumDe(tag)}", cent))
            if (zurueck != 0) add(Anteil("Zurückgebucht", zurueck))
            if (undatiert != 0) add(Anteil("Ohne Einzugstermin", undatiert))
            if (laufend != 0) add(Anteil("Getränke · läuft noch", laufend))
        }
    }

    /** "2026-12-31" → "31.12.2026" */
    fun datumDe(tag: String): String {
        val teile = tag.split("-")
        if (teile.size != 3) return tag
        return "${teile[2]}.${teile[1]}.${teile[0]}"
    }

    /** Hinweis bei zurueckgegebenen Lastschriften. */
    fun ruecklastschriftText(anzahl: Int): String? {
        if (anzahl <= 0) return null
        val wer = if (anzahl == 1) "Eine Lastschrift kam zurück" else "$anzahl Lastschriften kamen zurück"
        return "$wer – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können."
    }
}
