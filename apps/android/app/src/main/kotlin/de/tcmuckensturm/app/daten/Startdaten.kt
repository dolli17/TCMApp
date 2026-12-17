/*
 * Was Home, Glocke und Neuigkeiten von Supabase lesen
 *
 * Wie Daten/Startdaten.swift der iOS-App, Vertrag: docs/native/app-api.md.
 * Felder heissen wie in der Datenbank. Den Kopf x-tcm-person setzt Rpc. Jede Rueckgabespalte ist optional, die nicht
 * offensichtlich Pflicht ist (Kennungen, Zeitpunkte). Jeder Fehler geht durch
 * translateDbError (DbFehler); lesende Aufrufe werfen den uebersetzten Satz
 * als `Meldung`.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.ArbeitsdienstStand
import de.tcmuckensturm.kern.Benachrichtigungen
import de.tcmuckensturm.kern.Benachrichtigungsdaten
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.BuchungsSlot
import de.tcmuckensturm.kern.Getraenkekauf
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.PlanSlot
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.ZahlOderText
import de.tcmuckensturm.kern.Zeitraum
import io.github.jan.supabase.SupabaseClient
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// ---- Modelle ------------------------------------------------------------------

/** Eine Zeile aus meine_buchungen. */
@Serializable
data class MeineBuchung(
    @SerialName("belegung_id") val belegungId: String,
    override val beginn: String,
    override val ende: String,
    @SerialName("platz_name") val platzName: String? = null,
    val sorte: String? = null,
    @SerialName("art_schluessel") val artSchluessel: String? = null,
    @SerialName("art_name") val artName: String? = null,
    val titel: String? = null,
    @SerialName("bucher_name") val bucherName: String? = null,
    @SerialName("bin_bucher") val binBucher: Boolean? = null,
    val spieler: List<String?>? = null,
    /** Termin eines Kindes (Handeln ohne Umschalter): seine Kennung; null heisst man selbst. */
    @Transient val fuerId: String? = null,
    /** Sein Vorname, statt "Du". */
    @Transient val fuerName: String? = null,
) : Zeitraum

/** Eine Zeile aus offene_spiele. */
@Serializable
data class OffenesSpiel(
    @SerialName("belegung_id") val belegungId: String,
    override val beginn: String,
    override val ende: String,
    @SerialName("platz_name") val platzName: String? = null,
    @SerialName("art_schluessel") val artSchluessel: String? = null,
    @SerialName("art_name") val artName: String? = null,
    @SerialName("bucher_id") val bucherId: String? = null,
    @SerialName("bucher_name") val bucherName: String? = null,
    val spieler: List<String?>? = null,
    val frei: Int? = null,
    @SerialName("bin_dabei") val binDabei: Boolean? = null,
    @SerialName("ist_eigene") val istEigene: Boolean? = null,
    @Serializable(ZahlOderText::class) @SerialName("lk_von") val lkVon: Double? = null,
    @Serializable(ZahlOderText::class) @SerialName("lk_bis") val lkBis: Double? = null,
    val fuer: String? = null,
    /** Nur ein Kind ist dabei oder hat gebucht, man selbst nicht: sein Vorname statt "Du". */
    @Transient val kindName: String? = null,
) : Zeitraum {
    /** Fuer wen die Suche gilt; ohne die Spalten keine Einschraenkung. */
    val suchfilter: Suchfilter get() = Suchfilter.aus(lkVon, lkBis, fuer)
}

/** Eine Belegung aus tagesplan (Home und Plaetze). */
@Serializable
data class TagesBelegung(
    @SerialName("belegung_id") override val belegungId: String,
    @SerialName("platz_id") override val platzId: String,
    override val beginn: String,
    override val ende: String,
    override val sorte: String? = null,
    @SerialName("serie_id") override val serieId: String? = null,
    @SerialName("art_schluessel") val artSchluessel: String? = null,
    @SerialName("art_name") override val artName: String? = null,
    override val titel: String? = null,
    @SerialName("bucher_id") override val bucherId: String? = null,
    @SerialName("bucher_name") override val bucherName: String? = null,
    @SerialName("ist_eigene") override val istEigene: Boolean? = null,
    @SerialName("bin_dabei") override val binDabei: Boolean? = null,
    @SerialName("sucht_mitspieler") override val suchtMitspieler: Boolean? = null,
    override val frei: Int? = null,
    val spieler: List<String?>? = null,
    @SerialName("spieler_ids") val spielerIds: List<String?>? = null,
    val gaeste: List<String?>? = null,
    @Serializable(ZahlOderText::class) @SerialName("suche_lk_von") val sucheLkVon: Double? = null,
    @Serializable(ZahlOderText::class) @SerialName("suche_lk_bis") val sucheLkBis: Double? = null,
    @SerialName("suche_fuer") val sucheFuer: String? = null,
) : PlanSlot, BuchungsSlot {
    /** Der aktuelle Filter der Mitspielersuche; ohne die Spalten keine Einschraenkung. */
    val suchfilter: Suchfilter get() = Suchfilter.aus(sucheLkVon, sucheLkBis, sucheFuer)
}

/** Die eine Zeile aus buchungsregeln. Uhrzeiten als "08:00:00". */
@Serializable
data class Buchungsregeln(
    val oeffnung: String? = null,
    val schluss: String? = null,
    @SerialName("raster_minuten") val rasterMinuten: Int? = null,
    @SerialName("vorlauf_tage") val vorlaufTage: Int? = null,
    @SerialName("max_offen") val maxOffen: Int? = null,
    @SerialName("anzeige_minuten") val anzeigeMinuten: Int? = null,
    @SerialName("gastgebuehr_cent") val gastgebuehrCent: Int? = null,
)

/** Eine aktive Buchungs- oder Sperrart aus belegungsarten_aktiv(p_sorte). */
@Serializable
data class Buchungsart(
    val schluessel: String,
    val name: String? = null,
    @SerialName("dauer_minuten") val dauerMinuten: Int? = null,
    @SerialName("mitspieler_pflicht") val mitspielerPflicht: Boolean? = null,
    @SerialName("min_spieler") val minSpieler: Int? = null,
    @SerialName("max_spieler") val maxSpieler: Int? = null,
    val position: Int? = null,
)

/** Ein aktiver Platz aus plaetze_aktiv. */
@Serializable
data class AktiverPlatz(
    val id: String,
    val name: String? = null,
    val kurzname: String? = null,
    val position: Int? = null,
    val zusatz: String? = null,
)

/** Eine Zeile aus meine_benachrichtigungen. */
@Serializable
data class Benachrichtigung(
    val id: String,
    val art: String? = null,
    val gruppe: String? = null,
    val titel: String? = null,
    val text: String? = null,
    @SerialName("angelegt_am") override val angelegtAm: String,
    @SerialName("gelesen_am") override val gelesenAm: String? = null,
    @SerialName("betrifft_id") val betrifftId: String? = null,
    @SerialName("betrifft_name") val betrifftName: String? = null,
    @SerialName("betrifft_vorname") val betrifftVorname: String? = null,
    @SerialName("veranstaltung_id") val veranstaltungId: String? = null,
    @SerialName("belegung_id") val belegungId: String? = null,
) : Benachrichtigungsdaten {
    /** Mit dem Vornamen der vertretenen Person davor (benachrichtigungTitel). */
    val anzeigeTitel: String get() = Benachrichtigungen.benachrichtigungTitel(titel ?: "", betrifftName, betrifftVorname)
}

/** Eine Zeile aus meine_entnahmen. */
@Serializable
data class EigenesGetraenk(
    val id: String,
    @SerialName("getraenk_name") val getraenkName: String? = null,
    val menge: Int? = null,
    @SerialName("einzelpreis_cent") val einzelpreisCent: Int? = null,
    @SerialName("summe_cent") override val summeCent: Int? = null,
    @SerialName("angelegt_am") val angelegtAm: String? = null,
    @SerialName("storniert_am") override val storniertAm: String? = null,
    @SerialName("stornierbar_bis") val stornierbarBis: String? = null,
    @SerialName("forderung_id") val forderungId: String? = null,
    val quelle: String? = null,
) : Getraenkekauf

/** Eine Zeile aus mein_arbeitsdienst. Stunden sind numeric, also Zahl oder Text. */
@Serializable
data class ArbeitsdienstZeile(
    val jahr: Int? = null,
    @Serializable(ZahlOderText::class) val soll: Double? = null,
    @Serializable(ZahlOderText::class) val ist: Double? = null,
    @Serializable(ZahlOderText::class) val fehlend: Double? = null,
    @SerialName("betrag_cent") val betragCent: Int? = null,
    val abgerechnet: Boolean? = null,
    @SerialName("forderung_id") val forderungId: String? = null,
) {
    /** Fuer arbeitsdienstText (kern/Arbeitsdienst.kt). */
    val stand: ArbeitsdienstStand
        get() = ArbeitsdienstStand(
            jahr = jahr ?: 0, soll = soll ?: 0.0, ist = ist ?: 0.0, fehlend = fehlend ?: 0.0,
            betragCent = betragCent ?: 0, abgerechnet = abgerechnet == true,
        )
}

/** Vor- und Nachname aus ich(). */
data class MeinName(val vorname: String, val nachname: String)

/** Ohne Person (Thekengeraet) kein Name. */
val Ich.name: MeinName?
    get() = person?.let { MeinName(it.vorname, it.nachname) }

/**
 * Initialen fuer Avatar und Mitspieler-Chips, an einer Stelle fuer alle Tabs
 * (HomeLogik/KontoLogik/PlaetzeLogik.initialen in iOS). Ohne Buchstaben leer;
 * der Chip zeigt dann "?".
 */
object Initialen {
    /** "max", "Muster" -> "MM" */
    fun von(vor: String?, nach: String?): String = ((vor ?: "").take(1) + (nach ?: "").take(1)).uppercase()

    fun von(name: MeinName?): String = von(name?.vorname, name?.nachname)

    /** Aus einem ganzen Namen: erstes und letztes Wort ("Eva Maria Muster" -> "EM"). */
    fun ausName(name: String?): String {
        val teile = (name ?: "").split(" ").filter { it.isNotEmpty() }
        return von(teile.firstOrNull(), if (teile.size > 1) teile.last() else null)
    }
}

// ---- Laden --------------------------------------------------------------------

class Startdaten(client: SupabaseClient, handeln: Handeln = Handeln.OHNE) {
    private val rpc = Rpc(client, handeln)
    private val client = client

    /** Name der angemeldeten Person aus ich(), ohne Person null. */
    suspend fun meinName(): MeinName? = Zugangsdaten(client).ich().name

    /** ich(), immer ohne Kopf. */
    suspend fun ich(): Ich = Zugangsdaten(client).ich()

    /** Dieselben Abfragen mit dem Kopf einer vertretenen Person (Startseite, Teil 22). */
    suspend fun fuer(ich: Ich, person: IchPerson): Startdaten = Startdaten(client, Handeln.fest(ich, person.id))

    suspend fun meineBuchungen(): List<MeineBuchung> = rpc.liste("meine_buchungen")

    suspend fun offeneSpiele(): List<OffenesSpiel> = rpc.liste("offene_spiele")

    /** Belegungen eines Berliner Tages ("2026-10-29"). */
    suspend fun tagesplan(tag: String): List<TagesBelegung> =
        rpc.liste("tagesplan", buildJsonObject { put("p_tag", tag) })

    /** Ohne Zeile null. */
    suspend fun buchungsregeln(): Buchungsregeln? = rpc.ersteZeile("buchungsregeln")

    suspend fun buchungsarten(): List<Buchungsart> =
        rpc.liste("belegungsarten_aktiv", buildJsonObject { put("p_sorte", "buchung") })

    suspend fun plaetze(): List<AktiverPlatz> = rpc.liste("plaetze_aktiv")

    suspend fun eigeneGetraenke(): List<EigenesGetraenk> = rpc.liste("meine_entnahmen")

    /** Das laufende Jahr; ohne Zeile null. */
    suspend fun arbeitsdienst(): ArbeitsdienstZeile? = rpc.ersteZeile("mein_arbeitsdienst")

    /** Fuer "Demnächst im Verein"; Liste und Detail stehen in Vereinsdaten. */
    suspend fun veranstaltungen(): List<MitgliedEvent> = rpc.liste("veranstaltungen_fuer_mich")

    /** Ungelesen zuerst, dann die neuesten. */
    suspend fun benachrichtigungen(limit: Int = 30): List<Benachrichtigung> =
        rpc.liste("meine_benachrichtigungen", buildJsonObject { put("p_limit", limit) })

    /** Ohne p_ids: alle. Gibt die Zahl der markierten zurueck. */
    suspend fun markiereGelesen(): Int = rpc.wert("benachrichtigungen_gelesen")

    /** Ein Fehler zaehlt als 0 - die Glocke bleibt dann einfach leer. */
    suspend fun ungelesen(): Int = try {
        rpc.wert("meine_ungelesenen")
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        0
    }
}
