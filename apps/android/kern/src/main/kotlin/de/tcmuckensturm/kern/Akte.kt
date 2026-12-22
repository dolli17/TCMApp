/*
 * Akte einer Person, ihre Finanzen und eine Forderung im Einzelnen
 *
 * Portierung der Leser personAkteLesen (antrag.ts), personFinanzenLesen und
 * forderungAkteLesen (admin.ts) fuer die Verwaltung (TCM-134). Wie alle Leser:
 * Sie werfen nie, ein fehlendes Feld bekommt die Vorgabe (Leser.kt). Gegen die
 * echten Antworten in packages/core/src/beispiele geprueft (LeserTest).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

data class AktePerson(
    val id: String,
    val vorname: String,
    val nachname: String,
    val email: String?,
    val geburtsdatum: String?,
    val gesperrtAm: String?,
    val geloeschtAm: String?,
) {
    val name: String get() = "$vorname $nachname".trim()
}

/** Die andere Person der Beitragsgemeinschaft. */
data class AktePartner(val personId: String, val mitgliedschaftId: String, val name: String)

data class AkteMitgliedschaft(
    val id: String = "",
    val nummer: String? = null,
    val beginn: String = "",
    val ende: String? = null,
    val gekuendigtAm: String? = null,
    /** Enum spielrecht */
    val spielrecht: String = "",
    val schluessel: Boolean = false,
    /** Das Pfand ist schon vor der App bezahlt, es gibt keine Forderung dazu. */
    val pfandVorApp: Boolean = false,
    /** Seit wann der Hinweis zum Pfand besteht; offen, solange pfandErledigtAm leer ist. */
    val pfandRueckgabeAm: String? = null,
    val pfandErledigtAm: String? = null,
    /** Stand der letzten nicht stornierten Pfandforderung, sonst null. */
    val pfandStand: String? = null,
    val beitragsgemeinschaftId: String? = null,
    val partner: AktePartner? = null,
    val notizen: String? = null,
)

data class AkteRolle(val rolle: String, val erteiltAm: String?)

data class PersonAkte(
    val person: AktePerson,
    val mitglied: Boolean,
    /** So viel Pfand fordert die Verwaltung beim Ausgeben eines Schluessels. */
    val pfandCent: Int,
    /** Die juengste zuerst. */
    val mitgliedschaften: List<AkteMitgliedschaft>,
    val rollen: List<AkteRolle>,
)

data class Bankverbindung(
    val id: String,
    val ibanEnde: String?,
    val inhaber: String?,
    val bankName: String?,
    val aktiv: Boolean,
)

data class VerwaltetesMandat(
    val id: String,
    val referenz: String,
    /** Enum mandatsstand */
    val stand: String,
    val erteiltAm: String,
    /** Online erteilt; sonst vom Vorstand auf Papier erfasst. */
    val online: Boolean,
    val beendetAm: String?,
    val sperrgrund: String?,
    val bankverbindungId: String,
)

data class PersonFinanzen(
    val bankverbindungen: List<Bankverbindung>,
    val mandate: List<VerwaltetesMandat>,
    val brauchtMandat: Boolean,
)

/**
 * Ein Eintrag im Verlauf einer Forderung. `art` sagt, welche Felder gesetzt
 * sind: angelegt (nur zeit), zahlung, lastschrift, rueckgabe, storniert.
 */
data class ForderungVerlaufEintrag(
    val art: String,
    val zeit: String,
    val betragCent: Int? = null,
    val datum: String? = null,
    val weg: String? = null,
    val quelle: String? = null,
    val notiz: String? = null,
    val gebuchtVon: String? = null,
    val einzugstag: String? = null,
    val stand: String? = null,
    val gilt: Boolean? = null,
    val folge: String? = null,
    val aufloesung: String? = null,
    val bankgebuehrCent: Int? = null,
    val grund: String? = null,
)

data class ForderungAkte(
    val zeile: ForderungZeile,
    /** Name der Person */
    val person: String,
    val stornoGrund: String?,
    val mitgliedschaftId: String?,
    /** zahlung_zuruecknehmen geht: bezahlt oder erlassen, und das von Hand. */
    val zahlungZuruecknehmbar: Boolean,
    /** Diese Zahlung nimmt zahlung_zuruecknehmen zurueck (p_zahlung), damit keine inzwischen neuere erwischt wird. */
    val ruecknehmbareZahlungId: String? = null,
    val storniertAm: String?,
    val verlauf: List<ForderungVerlaufEintrag>,
)

object Akte {
    private val leerePerson = aktePerson(JsonObject(emptyMap()))

    private fun aktePerson(o: JsonObject) = AktePerson(
        id = Leser.text(o["id"]),
        vorname = Leser.text(o["vorname"]),
        nachname = Leser.text(o["nachname"]),
        email = Leser.textOderNull(o["email"]),
        geburtsdatum = Leser.textOderNull(o["geburtsdatum"]),
        gesperrtAm = Leser.textOderNull(o["gesperrt_am"]),
        geloeschtAm = Leser.textOderNull(o["geloescht_am"]),
    )

    /** Eine Mitgliedschaft aus person_akte (auch fuer die Golden Files von schluesselStand). */
    fun mitgliedschaftLesen(o: JsonObject) = AkteMitgliedschaft(
        id = Leser.text(o["id"]),
        nummer = Leser.textOderNull(o["nummer"]),
        beginn = Leser.text(o["beginn"]),
        ende = Leser.textOderNull(o["ende"]),
        gekuendigtAm = Leser.textOderNull(o["gekuendigt_am"]),
        spielrecht = Leser.text(o["spielrecht"]),
        schluessel = Leser.wahr(o["schluessel"]),
        pfandVorApp = Leser.wahr(o["pfand_vor_app"]),
        pfandRueckgabeAm = Leser.textOderNull(o["pfand_rueckgabe_am"]),
        pfandErledigtAm = Leser.textOderNull(o["pfand_erledigt_am"]),
        pfandStand = Leser.textOderNull(o["pfand_stand"]),
        beitragsgemeinschaftId = Leser.textOderNull(o["beitragsgemeinschaft_id"]),
        partner = Leser.objektOderNull(o["partner"])?.let {
            AktePartner(Leser.text(it["person_id"]), Leser.text(it["mitgliedschaft_id"]), Leser.text(it["name"]))
        },
        notizen = Leser.textOderNull(o["notizen"]),
    )

    /** Antwort von person_akte(p_person_id). Wirft nie. */
    fun personAkteLesen(json: JsonElement?): PersonAkte {
        val o = Leser.objekt(json)
        return PersonAkte(
            person = Leser.objektOderNull(o["person"])?.let(::aktePerson) ?: leerePerson,
            mitglied = Leser.wahr(o["mitglied"]),
            pfandCent = Leser.ganz(o["pfand_cent"]),
            mitgliedschaften = Leser.objektListe(o["mitgliedschaften"], ::mitgliedschaftLesen),
            rollen = Leser.objektListe(o["rollen"]) { AkteRolle(Leser.text(it["rolle"]), Leser.textOderNull(it["erteilt_am"])) },
        )
    }

    /** Antwort von person_finanzen(p_person). Wirft nie. */
    fun personFinanzenLesen(json: JsonElement?): PersonFinanzen {
        val o = Leser.objekt(json)
        return PersonFinanzen(
            bankverbindungen = Leser.objektListe(o["bankverbindungen"]) {
                Bankverbindung(
                    id = Leser.text(it["id"]),
                    ibanEnde = Leser.textOderNull(it["iban_ende"]),
                    inhaber = Leser.textOderNull(it["inhaber"]),
                    bankName = Leser.textOderNull(it["bank_name"]),
                    aktiv = Leser.wahr(it["aktiv"]),
                )
            },
            mandate = Leser.objektListe(o["mandate"]) {
                VerwaltetesMandat(
                    id = Leser.text(it["id"]),
                    referenz = Leser.text(it["referenz"]),
                    stand = Leser.text(it["stand"]),
                    erteiltAm = Leser.text(it["erteilt_am"]),
                    online = Leser.wahr(it["online"]),
                    beendetAm = Leser.textOderNull(it["beendet_am"]),
                    sperrgrund = Leser.textOderNull(it["sperrgrund"]),
                    bankverbindungId = Leser.text(it["bankverbindung_id"]),
                )
            },
            brauchtMandat = Leser.wahr(o["braucht_mandat"]),
        )
    }

    private fun ganzOderNull(wert: JsonElement?): Int? = Leser.zahlOderNull(wert)?.toInt()

    private fun verlaufLesen(v: JsonObject) = ForderungVerlaufEintrag(
        art = Leser.text(v["art"]),
        zeit = Leser.text(v["zeit"]),
        betragCent = ganzOderNull(v["betrag_cent"]),
        datum = Leser.textOderNull(v["datum"]),
        weg = Leser.textOderNull(v["weg"]),
        quelle = Leser.textOderNull(v["quelle"]),
        notiz = Leser.textOderNull(v["notiz"]),
        gebuchtVon = Leser.textOderNull(v["gebucht_von"]),
        einzugstag = Leser.textOderNull(v["einzugstag"]),
        stand = Leser.textOderNull(v["stand"]),
        gilt = (v["gilt"] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull,
        folge = Leser.textOderNull(v["folge"]),
        aufloesung = Leser.textOderNull(v["aufloesung"]),
        bankgebuehrCent = ganzOderNull(v["bankgebuehr_cent"]),
        grund = Leser.textOderNull(v["grund"]),
    )

    /** Antwort von forderung_akte(p_forderung). Wirft nie. */
    fun forderungAkteLesen(json: JsonElement?): ForderungAkte {
        val o = Leser.objekt(json)
        return ForderungAkte(
            zeile = Abrechnung.forderungZeileLesen(o),
            person = Leser.text(o["person"]),
            stornoGrund = Leser.textOderNull(o["storno_grund"]),
            mitgliedschaftId = Leser.textOderNull(o["mitgliedschaft_id"]),
            zahlungZuruecknehmbar = Leser.wahr(o["zahlung_zuruecknehmbar"]),
            ruecknehmbareZahlungId = Leser.textOderNull(o["ruecknehmbare_zahlung_id"]),
            storniertAm = Leser.textOderNull(o["storniert_am"]),
            verlauf = Leser.objektListe(o["verlauf"], ::verlaufLesen),
        )
    }

    /** Antwort von forderungen_uebersicht(p_filter). Wirft nie. */
    fun forderungenLesen(json: JsonElement?): List<ForderungZeile> = Leser.objektListe(json, Abrechnung::forderungZeileLesen)
}
