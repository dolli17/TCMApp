/*
 * Was der Tab Plaetze von Supabase liest und schreibt
 *
 * Wie Daten/Platzdaten.swift der iOS-App, Vertrag: docs/native/app-api.md,
 * Abschnitte Plaetze, Verwaltung Plaetze und Realtime. Nur RPCs; den Kopf
 * x-tcm-person setzt Rpc (die Platzrechte laufen ohne).
 *
 * Ohne Umschalter (Entscheidung 13.12.2026, "Buchen fuer"): jeder Aufruf,
 * der fuer eine Person handelt, nennt sie mit `fuer`. Ohne Angabe gilt die
 * eigene Person. Den Kopf rechnet IchLogik.kopfFuer; eine Person, fuer die
 * man nicht handeln darf, bekommt keinen Aufruf, sondern NICHT_ERLAUBT. Lesende Aufrufe werfen
 * den uebersetzten Satz als `Meldung`; schreibende geben ein `PlatzErgebnis`
 * zurueck, dessen Meldung im Blatt oder als Snackbar erscheint.
 *
 * Die Modelle des Tagesplans (TagesBelegung, Buchungsregeln,
 * Buchungsart, AktiverPlatz) und die lesenden Aufrufe dazu teilt sich der Tab
 * mit Home (Startdaten.kt).
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.kern.BookingTypeInfo
import de.tcmuckensturm.kern.DbFehler
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.realtime.PostgresAction
import io.github.jan.supabase.realtime.channel
import io.github.jan.supabase.realtime.postgresChangeFlow
import io.github.jan.supabase.realtime.realtime
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.add
import kotlinx.serialization.json.putJsonArray

// ---- Modelle --------------------------------------------------------------------

/** Die Spielform fuer die Besetzungsregeln (bookingTypeInfo). */
val Buchungsart.info: BookingTypeInfo
    get() = BookingTypeInfo(
        code = schluessel,
        name = name ?: schluessel,
        durationMinutes = dauerMinuten ?: 60,
        minPlayers = minSpieler ?: 2,
        maxPlayers = maxSpieler ?: 2,
        requiresPartner = mitspielerPflicht ?: true,
    )

/** Die eine Zeile aus mein_kontingent. erlaubt 0 heisst: unbegrenzt. */
@Serializable
data class Kontingent(val belegt: Int = 0, val erlaubt: Int = 0) {
    companion object {
        val LEER = Kontingent(0, 0)
    }
}

/** Eine Zeile aus verzeichnis. */
@Serializable
data class Mitglied(
    val id: String,
    val vorname: String? = null,
    val nachname: String? = null,
) {
    val name: String get() = "${vorname ?: ""} ${nachname ?: ""}".trim()
}

/** Was sperrung_anlegen und sperrung_aendern zurueckgeben. */
@Serializable
private data class SperrErgebnis(
    val angelegt: Int? = null,
    val verdraengt: Int? = null,
)

/**
 * Ausgang einer schreibenden Aktion. Bei einer Sperrung, der Buchungen im
 * Weg liegen, steht deren Zahl in `kollisionen` - dann fragt das Blatt nach.
 */
data class PlatzErgebnis(val ok: Boolean, val meldung: String, val kollisionen: Int? = null)

// ---- Quelle -----------------------------------------------------------------------

/**
 * Alles, was der Tab Plaetze braucht. Platzdaten spricht mit Supabase; die
 * Bildschirmfotos nehmen eine Attrappe mit Beispieldaten, ohne Netz.
 */
interface PlatzQuelle {
    /**
     * Plaetze, Regeln, Arten und Verzeichnis gesehen von `fuer` (ohne Angabe: man
     * selbst). Die Datenbank prueft dort die Mitgliedschaft; ein Elternteil ohne
     * eigene liest sie mit dem Kopf seines Kindes.
     */
    suspend fun plaetze(fuer: String? = null): List<AktiverPlatz>

    /** Belegungen eines Berliner Tages ("2026-10-29"), gesehen von `fuer` (ohne Angabe: man selbst). */
    suspend fun tagesplan(tag: String, fuer: String? = null): List<TagesBelegung>

    suspend fun kontingent(fuer: String? = null): Kontingent

    suspend fun buchungsregeln(fuer: String? = null): Buchungsregeln?

    suspend fun buchungsarten(fuer: String? = null): List<Buchungsart>

    suspend fun blockungsarten(fuer: String? = null): List<Buchungsart>

    suspend fun verzeichnis(fuer: String? = null): List<Mitglied>

    suspend fun ich(): Ich?

    /** Ein Signal je Aenderung an belegungen (Kanal plan-<tag>), solange gesammelt wird. */
    fun aenderungen(tag: String): Flow<Unit>

    suspend fun bucheplatz(
        platzId: String,
        beginn: Instant,
        typ: String,
        mitspieler: List<String>,
        gaeste: List<String>,
        sucheMitspieler: Boolean,
        filter: Suchfilter,
        fuer: String? = null,
    ): PlatzErgebnis

    suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>, fuer: String? = null): PlatzErgebnis

    suspend fun storniereBuchung(belegungId: String, grund: String?, fuer: String? = null): PlatzErgebnis

    suspend fun sageSerienterminAb(belegungId: String, grund: String?): PlatzErgebnis

    suspend fun hebeSperreAuf(belegungId: String): PlatzErgebnis

    suspend fun spieleMit(belegungId: String, fuer: String? = null): PlatzErgebnis

    /** Suche an/aus; bei an gilt `filter` (auch zum Aendern eines bestehenden Filters). */
    suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean, fuer: String? = null): PlatzErgebnis

    suspend fun setzeUm(belegungId: String, platzId: String, tag: String, minute: Int, grund: String?): PlatzErgebnis

    suspend fun sperre(
        platzId: String,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis

    suspend fun aendereSperre(
        belegungId: String,
        platzIds: List<String>,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis
}

// ---- Parameter ----------------------------------------------------------------------

/**
 * Die Filter der Mitspielersuche gehen nur mit, wenn sie etwas einschraenken;
 * ein fehlender Parameter ist null, also keine Grenze (app-api.md, optionale
 * Parameter weglassen).
 */
private fun JsonObjectBuilder.filter(filter: Suchfilter) {
    filter.lkVon?.let { put("p_lk_von", it) }
    filter.lkBis?.let { put("p_lk_bis", it) }
    filter.fuer.code?.let { put("p_fuer", it) }
}

/** Die Parameter von buchung_anlegen; ohne Suche kein Filter. */
fun buchungsParameter(
    platzId: String,
    beginn: Instant,
    typ: String,
    mitspieler: List<String>,
    gaeste: List<String>,
    sucheMitspieler: Boolean,
    filter: Suchfilter,
): JsonObject = buildJsonObject {
    put("p_platz", platzId)
    put("p_beginn", Zeit.iso(beginn))
    put("p_art", typ)
    putJsonArray("p_mitspieler") { mitspieler.forEach { add(it) } }
    putJsonArray("p_gaeste") { gaeste.forEach { add(it) } }
    put("p_sucht", sucheMitspieler)
    if (sucheMitspieler) filter(filter)
}

/** Die Parameter von buchung_suche_setzen; fehlende Filter setzt die Datenbank auf null. */
fun ausschreibParameter(belegungId: String, gesucht: Boolean, filter: Suchfilter): JsonObject = buildJsonObject {
    put("p_id", belegungId)
    put("p_sucht", gesucht)
    if (gesucht) filter(filter)
}

// ---- Laden und Schreiben --------------------------------------------------------

/** Die Antwort, wenn eine Aktion fuer eine Person laufen soll, fuer die man nicht handeln darf. */
const val NICHT_ERLAUBT = "Für diese Person darfst du nicht handeln."

/**
 * @param sitzung nur noch, um ich() nicht doppelt zu laden; der Umschalter
 *   der Sitzung wirkt auf die Plaetze nicht mehr.
 */
class Platzdaten(private val client: SupabaseClient, private val sitzung: Handeln = Handeln.OHNE) : PlatzQuelle {
    private val start = Startdaten(client)
    private val rpc = Rpc(client)

    /** Das zuletzt geladene ich(); daraus rechnet kopfFuer. */
    @Volatile private var letztesIch: Ich? = null

    private suspend fun ichFuerKopf(): Ich? = letztesIch ?: sitzung.ich.value ?: ich()

    /**
     * Wie ein Aufruf fuer `fuer` handelt: ohne Kopf fuer die eigene Person (und
     * ohne Angabe), mit Kopf fuer eine vertretene, null fuer jede andere.
     */
    private suspend fun handelnFuer(fuer: String?): Handeln? {
        if (fuer == null) return Handeln.OHNE
        val ich = ichFuerKopf() ?: return null
        val kopf = IchLogik.kopfFuer(ich, fuer) ?: return null
        return if (kopf.isEmpty()) Handeln.OHNE else Handeln.fest(ich, fuer)
    }

    private suspend fun rpcFuer(fuer: String?): Rpc? = if (fuer == null) rpc else handelnFuer(fuer)?.let { Rpc(client, it) }

    /** Fuehrt eine schreibende RPC aus; jeder Fehler wird zur Meldung im PlatzErgebnis. */
    private suspend fun schreibe(erfolg: String, name: String, parameter: JsonObject, fuer: String? = null): PlatzErgebnis {
        val r = rpcFuer(fuer) ?: return PlatzErgebnis(ok = false, meldung = NICHT_ERLAUBT)
        return when (val e = r.schreiben(name, parameter)) {
            is Schreibergebnis.Ok -> PlatzErgebnis(ok = true, meldung = erfolg)
            is Schreibergebnis.Fehler -> PlatzErgebnis(ok = false, meldung = e.meldung)
        }
    }

    /** Startdaten fuer `fuer`; eine Person, fuer die man nicht handeln darf, bekommt keinen Aufruf. */
    private suspend fun startFuer(fuer: String?): Startdaten =
        if (fuer == null) start else Startdaten(client, handelnFuer(fuer) ?: throw Meldung(NICHT_ERLAUBT))

    override suspend fun plaetze(fuer: String?): List<AktiverPlatz> = startFuer(fuer).plaetze()

    override suspend fun tagesplan(tag: String, fuer: String?): List<TagesBelegung> = startFuer(fuer).tagesplan(tag)

    /** Ohne Zeile gilt {0, 0}, also unbegrenzt. */
    override suspend fun kontingent(fuer: String?): Kontingent {
        val r = rpcFuer(fuer) ?: throw Meldung(NICHT_ERLAUBT)
        return r.ersteZeile("mein_kontingent") ?: Kontingent.LEER
    }

    override suspend fun buchungsregeln(fuer: String?): Buchungsregeln? = startFuer(fuer).buchungsregeln()

    override suspend fun buchungsarten(fuer: String?): List<Buchungsart> = startFuer(fuer).buchungsarten()

    /** Die Kategorien einer Sperrung, die erste ist die Vorgabe. */
    override suspend fun blockungsarten(fuer: String?): List<Buchungsart> =
        (rpcFuer(fuer) ?: throw Meldung(NICHT_ERLAUBT)).liste("belegungsarten_aktiv", buildJsonObject { put("p_sorte", "sperrung") })

    /** Alle Personen fuer die Mitspielersuche - gesucht wird in der App. */
    override suspend fun verzeichnis(fuer: String?): List<Mitglied> =
        (rpcFuer(fuer) ?: throw Meldung(NICHT_ERLAUBT)).liste("verzeichnis")

    /** Person und Platzrechte aus ich(). */
    override suspend fun ich(): Ich? = Zugangsdaten(client).ich().also { if (it != null) letztesIch = it }

    /**
     * Der Kanal plan-<tag> auf belegungen (app-api.md, Realtime). Er filtert
     * nicht nach Tag, RLS bestimmt, was ankommt. Gelingt das Abo nicht, kommt
     * einfach nichts - dann bleibt das Nachladen von Hand und beim
     * Zurueckkehren. Endet das Sammeln, wird der Kanal entfernt.
     */
    override fun aenderungen(tag: String): Flow<Unit> = channelFlow {
        val kanal = client.channel("plan-$tag")
        val aenderungen = kanal.postgresChangeFlow<PostgresAction>(schema = "public") { table = "belegungen" }
        launch { aenderungen.collect { send(Unit) } }
        try {
            kanal.subscribe()
            awaitCancellation()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Ohne Kanal bleibt das Nachladen von Hand und beim Zurueckkehren.
            awaitCancellation()
        } finally {
            withContext(NonCancellable) { runCatching { client.realtime.removeChannel(kanal) } }
        }
    }

    // ---- Buchen ---------------------------------------------------------------------

    /** Beginn als Zeitpunkt aus berlinTime - nie in der Zeitzone des Geraets. */
    override suspend fun bucheplatz(
        platzId: String,
        beginn: Instant,
        typ: String,
        mitspieler: List<String>,
        gaeste: List<String>,
        sucheMitspieler: Boolean,
        filter: Suchfilter,
        fuer: String?,
    ) = schreibe(
        "Platz gebucht.",
        "buchung_anlegen",
        buchungsParameter(platzId, beginn, typ, mitspieler, gaeste, sucheMitspieler, filter),
        fuer,
    )

    /** Tauscht die Mitspieler komplett aus; leere Gastnamen fallen weg. */
    override suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>, fuer: String?): PlatzErgebnis {
        val namen = gaeste.map { it.trim() }.filter { it.isNotEmpty() }
        return schreibe(
            "Mitspieler aktualisiert.",
            "buchung_mitspieler_setzen",
            buildJsonObject {
                put("p_id", belegungId)
                putJsonArray("p_mitspieler") { mitglieder.forEach { add(it) } }
                putJsonArray("p_gaeste") { namen.forEach { add(it) } }
            },
            fuer,
        )
    }

    /** Ohne Grund faellt p_grund weg: dann nimmt die Funktion ihren Standardwert. */
    private fun mitGrund(belegungId: String, grund: String?) = buildJsonObject {
        put("p_id", belegungId)
        Platzplan.nichtLeer(grund)?.let { put("p_grund", it) }
    }

    override suspend fun storniereBuchung(belegungId: String, grund: String?, fuer: String?) =
        schreibe("Buchung storniert.", "buchung_stornieren", mitGrund(belegungId, grund), fuer)

    /** Ein Serientermin faellt aus, die Serie bleibt. */
    override suspend fun sageSerienterminAb(belegungId: String, grund: String?) =
        schreibe("Der Termin ist abgesagt.", "serientermin_absagen", mitGrund(belegungId, grund))

    /** Eine Sperrung aufheben (sperrung_aufheben); Buchungen storniert buchung_stornieren. */
    override suspend fun hebeSperreAuf(belegungId: String) =
        schreibe("Die Sperrung ist aufgehoben.", "sperrung_aufheben", mitGrund(belegungId, null))

    /**
     * Passt man nicht zur Suche (LK, Damen/Herren), kommt der Satz der
     * Datenbank; eine check_violation ohne lesbaren Satz sagt, worum es geht
     * (PlaetzeLogik.beitretenFehler).
     */
    override suspend fun spieleMit(belegungId: String, fuer: String?): PlatzErgebnis = try {
        val r = rpcFuer(fuer) ?: throw Meldung(NICHT_ERLAUBT)
        r.aufruf("buchung_mitspielen", buildJsonObject { put("p_id", belegungId) })
        PlatzErgebnis(ok = true, meldung = if (fuer == null) "Du bist eingetragen. Viel Spaß!" else "Eingetragen. Viel Spaß!")
    } catch (e: Meldung) {
        val text = if (e.text == DbFehler.codeTexte["23514"]) PlaetzeLogik.SUCHE_PASST_NICHT_TEXT else e.text
        PlatzErgebnis(ok = false, meldung = text)
    }

    override suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean, fuer: String?) =
        schreibe(
            PlaetzeLogik.ausschreibText(gesucht, nurFilter),
            "buchung_suche_setzen",
            ausschreibParameter(belegungId, gesucht, filter),
            fuer,
        )

    // ---- Platzrechte ----------------------------------------------------------------

    /** Auf einen anderen Platz, Tag oder Beginn (buchung_umsetzen), nur mit Platzrechten. */
    override suspend fun setzeUm(belegungId: String, platzId: String, tag: String, minute: Int, grund: String?) =
        schreibe(
            "Die Buchung ist umgesetzt.",
            "buchung_umsetzen",
            buildJsonObject {
                put("p_id", belegungId)
                put("p_platz", platzId)
                put("p_beginn", Zeit.iso(Zeit.berlinTime(tag, minute)))
                Platzplan.nichtLeer(grund)?.let { put("p_grund", it) }
            },
        )

    private fun sperrParameter(
        belegungId: String?,
        platzIds: List<String>,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ) = buildJsonObject {
        belegungId?.let { put("p_id", it) }
        putJsonArray("p_plaetze") { platzIds.forEach { add(it) } }
        put("p_von", Zeit.iso(von))
        put("p_bis", Zeit.iso(bis))
        put("p_art", typCode)
        Platzplan.nichtLeer(grund)?.let { put("p_titel", it) }
        put("p_verdraengen", verdraengen)
    }

    /**
     * Sperren (sperrung_anlegen). Zweistufig: liegen Buchungen im Weg, weist
     * die Datenbank ab und nennt ihre Zahl - die steht dann in `kollisionen`,
     * und erst mit verdraengen=true werden sie abgesagt.
     */
    override suspend fun sperre(
        platzId: String,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis = try {
        rpc.liste<SperrErgebnis>("sperrung_anlegen", sperrParameter(null, listOf(platzId), von, bis, typCode, grund, verdraengen))
        PlatzErgebnis(ok = true, meldung = "Gesperrt.")
    } catch (e: Meldung) {
        sperrFehler(e)
    }

    /** Eine Sperrung aendern (sperrung_aendern), zweistufig wie sperre. */
    override suspend fun aendereSperre(
        belegungId: String,
        platzIds: List<String>,
        von: Instant,
        bis: Instant,
        typCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis = try {
        val zeilen = rpc.liste<SperrErgebnis>(
            "sperrung_aendern",
            sperrParameter(belegungId, platzIds, von, bis, typCode, grund, verdraengen),
        )
        PlatzErgebnis(ok = true, meldung = PlaetzeLogik.sperreGeaendert(zeilen.firstOrNull()?.verdraengt ?: 0))
    } catch (e: Meldung) {
        sperrFehler(e)
    }

    private fun sperrFehler(fehler: Meldung): PlatzErgebnis =
        PlatzErgebnis(ok = false, meldung = fehler.text, kollisionen = PlaetzeLogik.kollisionen(fehler.text))
}
