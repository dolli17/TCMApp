/*
 * Die Abrechnung im Konto: Forderungen, Lastschriften, Mandat und Beitrag
 *
 * Portierung der Leser aus packages/core/src/abrechnung.ts, wie
 * Kern/Abrechnung.swift der iOS-App. mein_beitrag und meine_forderungen
 * nehmen den Kopf aus IchLogik.abrechnungKopf, alle anderen handelnKopf bzw.
 * keinen. Eine gescheiterte Abfrage ist nicht "nichts offen" (B14): schlaegt
 * eine Quelle fehl, zeigt das Konto weder Anzahl noch Summe (TCM-42).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Eine Forderung, wie private.forderung_zeile sie liefert (meine_forderungen). */
data class ForderungZeile(
    val id: String,
    val personId: String,
    /** Vorname der Person */
    val person: String,
    /** Enum forderungsart */
    val art: String,
    val zeitraum: String?,
    val bezeichnung: String,
    val betragCent: Int,
    val faelligAb: String,
    /** Enum forderungsstand */
    val stand: String,
    val stornoGrund: String?,
    /** Einzugstag der laufenden Lastschrift, sonst null */
    val einzugstag: String?,
    /** Name des Zahlers, wenn nicht die Person selbst zahlt */
    val zahlt: String?,
)

data class LastschriftPosten(val bezeichnung: String, val betragCent: Int, val vorname: String)

data class MeineLastschrift(
    val id: String,
    val einzugstag: String,
    val betragCent: Int,
    /** Enum lastschriftstand */
    val stand: String,
    val mandatsreferenz: String,
    val rueckgabeDatum: String?,
    val posten: List<LastschriftPosten>,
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

data class ZahltFuer(val id: String, val vorname: String, val nachname: String)

/** Was schon in einer Bankdatei steckt oder bei der Bank liegt: Ein Wechsel des Mandats aendert es nicht mehr (TCM-123). */
data class LaufendeLastschrift(val einzugstag: String, val betragCent: Int, val mandatId: String, val ibanEnde: String?)

data class MeinMandat(
    /** Das laufende Mandat, sonst das juengste; null ohne Mandat. */
    val mandat: Mandat? = null,
    val brauchtMandat: Boolean = false,
    val zahltFuer: List<ZahltFuer> = emptyList(),
    val laufendeLastschriften: List<LaufendeLastschrift> = emptyList(),
)

data class Beitragsart(
    val id: String,
    val name: String,
    val gueltigAb: String,
    val gueltigBis: String?,
    val jahr: Int,
    val betragCent: Int?,
    val anteilProzent: Double?,
)

data class NaechsteBeitragsart(val id: String, val name: String, val ab: String, val betragCent: Int?)

/**
 * Wer den Beitrag zahlt, mit dem Stand des Mandats (Teil 21, S7). Ohne
 * Bankdaten; BeitragsZahler in abrechnung.ts.
 */
data class BeitragsZahler(
    val personId: String,
    val vorname: String,
    val nachname: String,
    /** Die Person zahlt selbst. */
    val selbst: Boolean,
    /** Der Zahler hat heute ein gueltiges Mandat. */
    val hatMandat: Boolean,
)

data class MeinBeitrag(
    val personId: String = "",
    val mitgliedschaftId: String? = null,
    val beitragsart: Beitragsart? = null,
    val naechste: NaechsteBeitragsart? = null,
    val partner: String? = null,
    /** null, wenn die Datenbank keinen Zahler kennt. */
    val zahler: BeitragsZahler? = null,
)

/** Stand fuer die Zeile im Konto (AbrechnungKurz). */
sealed interface AbrechnungKurz {
    data object Fehler : AbrechnungKurz

    data class Stand(val posten: Int, val summeCents: Int, val zurueck: Int) : AbrechnungKurz
}

/** Die Forderungen einer Person, fuer die Abrechnung des Zahlers. */
data class ForderungenEinerPerson(val personId: String, val person: String, val forderungen: List<ForderungZeile>)

object Abrechnung {
    fun forderungZeileLesen(o: JsonObject) = ForderungZeile(
        id = Leser.text(o["id"]),
        personId = Leser.text(o["person_id"]),
        person = Leser.text(o["person"]),
        art = Leser.text(o["art"]),
        zeitraum = Leser.textOderNull(o["zeitraum"]),
        bezeichnung = Leser.text(o["bezeichnung"]),
        betragCent = Leser.ganz(o["betrag_cent"]),
        faelligAb = Leser.text(o["faellig_ab"]),
        stand = Leser.text(o["stand"]),
        stornoGrund = Leser.textOderNull(o["storno_grund"]),
        einzugstag = Leser.textOderNull(o["einzugstag"]),
        zahlt = Leser.textOderNull(o["zahlt"]),
    )

    /** Antwort von meine_forderungen(). Wirft nie. */
    fun meineForderungenLesen(json: JsonElement?): List<ForderungZeile> = Leser.objektListe(json, ::forderungZeileLesen)

    /** Antwort von meine_lastschriften(). Wirft nie. */
    fun meineLastschriftenLesen(json: JsonElement?): List<MeineLastschrift> = Leser.objektListe(json) { o ->
        MeineLastschrift(
            id = Leser.text(o["id"]),
            einzugstag = Leser.text(o["einzugstag"]),
            betragCent = Leser.ganz(o["betrag_cent"]),
            stand = Leser.text(o["stand"]),
            mandatsreferenz = Leser.text(o["mandatsreferenz"]),
            rueckgabeDatum = Leser.textOderNull(o["rueckgabe_datum"]),
            posten = Leser.objektListe(o["posten"]) { p ->
                LastschriftPosten(Leser.text(p["bezeichnung"]), Leser.ganz(p["betrag_cent"]), Leser.text(p["vorname"]))
            },
        )
    }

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
            brauchtMandat = Leser.wahr(o["braucht_mandat"]),
            zahltFuer = Leser.objektListe(o["zahlt_fuer"]) {
                ZahltFuer(Leser.text(it["id"]), Leser.text(it["vorname"]), Leser.text(it["nachname"]))
            },
            laufendeLastschriften = Leser.objektListe(o["laufende_lastschriften"]) {
                LaufendeLastschrift(
                    Leser.text(it["einzugstag"]), Leser.ganz(it["betrag_cent"]), Leser.text(it["mandat_id"]), Leser.textOderNull(it["iban_ende"]),
                )
            },
        )
    }

    /** Antwort von mein_beitrag(). Wirft nie. */
    fun meinBeitragLesen(json: JsonElement?): MeinBeitrag {
        val o = Leser.objekt(json)
        return MeinBeitrag(
            personId = Leser.text(o["person_id"]),
            mitgliedschaftId = Leser.textOderNull(o["mitgliedschaft_id"]),
            beitragsart = Leser.objektOderNull(o["beitragsart"])?.let { b ->
                Beitragsart(
                    id = Leser.text(b["id"]),
                    name = Leser.text(b["name"]),
                    gueltigAb = Leser.text(b["gueltig_ab"]),
                    gueltigBis = Leser.textOderNull(b["gueltig_bis"]),
                    jahr = Leser.ganz(b["jahr"]),
                    betragCent = Leser.ganzOderNull(b["betrag_cent"]),
                    anteilProzent = Leser.zahlOderNull(b["anteil_prozent"]),
                )
            },
            naechste = Leser.objektOderNull(o["naechste"])?.let { n ->
                NaechsteBeitragsart(
                    Leser.text(n["id"]), Leser.text(n["name"]), Leser.text(n["ab"]), Leser.ganzOderNull(n["betrag_cent"]),
                )
            },
            partner = Leser.objektOderNull(o["partner"])?.let { Leser.text(it["name"]) },
            zahler = Leser.objektOderNull(o["zahler"])?.let { z ->
                BeitragsZahler(
                    personId = Leser.text(z["person_id"]),
                    vorname = Leser.text(z["vorname"]),
                    nachname = Leser.text(z["nachname"]),
                    selbst = Leser.wahr(z["selbst"]),
                    hatMandat = Leser.wahr(z["hat_mandat"]),
                )
            },
        )
    }

    /** Die Marken der Mandatsstaende (MANDATSSTAND), festgehalten von KontoGoldenTest.mandatZeile. */
    val mandatsstand = mapOf("aktiv" to "Aktiv", "gesperrt" to "Gesperrt", "widerrufen" to "Widerrufen", "erloschen" to "Erloschen")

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

    /** Hinweis bei zurueckgegebenen Lastschriften. */
    fun ruecklastschriftText(anzahl: Int): String? {
        if (anzahl <= 0) return null
        val wer = if (anzahl == 1) "Eine Lastschrift kam zurück" else "$anzahl Lastschriften kamen zurück"
        return "$wer – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können."
    }

    /** Nach Person gruppiert, die eigene zuerst (forderungenNachPerson). */
    fun forderungenNachPerson(liste: List<ForderungZeile>, eigenePersonId: String? = null): List<ForderungenEinerPerson> {
        val gruppen = linkedMapOf<String, ForderungenEinerPerson>()
        for (f in liste) {
            val g = gruppen[f.personId] ?: ForderungenEinerPerson(f.personId, f.person, emptyList())
            gruppen[f.personId] = g.copy(forderungen = g.forderungen + f)
        }
        val alle = gruppen.values.toList()
        fun istEigene(g: ForderungenEinerPerson) =
            if (!eigenePersonId.isNullOrEmpty()) g.personId == eigenePersonId else g.forderungen.all { it.zahlt == null }
        return alle.filter(::istEigene) + alle.filterNot(::istEigene)
    }
}
