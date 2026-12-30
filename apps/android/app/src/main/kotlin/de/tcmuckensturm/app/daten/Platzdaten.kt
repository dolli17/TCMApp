/*
 * Was der Tab Plaetze von Supabase liest und schreibt
 *
 * Wie Daten/Platzdaten.swift der iOS-App, Vertrag: docs/native/app-api.md,
 * Abschnitte Plaetze, Verwaltung Plaetze und Realtime. Nur RPCs. Lesende
 * Aufrufe werfen den uebersetzten Satz als `Meldung`; schreibende geben ein
 * `PlatzErgebnis` zurueck, dessen Meldung im Blatt oder als Snackbar erscheint.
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
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.realtime.HasOldRecord
import io.github.jan.supabase.realtime.HasRecord
import io.github.jan.supabase.realtime.PostgresAction
import io.github.jan.supabase.realtime.channel
import io.github.jan.supabase.realtime.postgresChangeFlow
import io.github.jan.supabase.realtime.realtime
import java.time.Instant
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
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
    val angelegt: Int,
    val verdraengt: Int,
)

/**
 * Ausgang einer schreibenden Aktion. Bei einer Sperrung, der Buchungen im
 * Weg liegen, steht deren Zahl in `kollisionen` - dann fragt das Blatt nach.
 * `ohneAntwort`: Ob es trotzdem geklappt hat, ist offen. Zeigt sich danach,
 * dass es so ist, oder nach einem Nein, dass es schon so war, steht die
 * Meldung dazu in `erfolg`. `zeigen`: Die Meldung sagt mehr als der Haken.
 */
data class PlatzErgebnis(
    val ok: Boolean,
    val meldung: String,
    val kollisionen: Int? = null,
    val ohneAntwort: Boolean = false,
    val erfolg: String? = null,
    val zeigen: Boolean = false,
)

/** Der Text von tstzrange: ["2026-10-29 15:00:00+00","2026-10-29 16:00:00+00") */
private val ZEITRAUM = Regex("""[\[(]"?([^",]+)"?,"?([^",)\]]+)"?[)\]]""")

/**
 * Was der Kanal ueber eine geaenderte Zeile in belegungen sagt. Wem sie gehoert, steht nicht darin (TCM-120), und nach
 * einem DELETE nur die Kennung.
 */
data class Planmeldung(
    val art: Art,
    val id: String?,
    val beginn: Instant? = null,
    val ende: Instant? = null,
    val sperrung: Boolean = false,
) {
    /** WEG: geloescht oder storniert. */
    enum class Art { NEU, GEAENDERT, WEG }

    /** null: Die Meldung nennt keine lesbare Zeit. */
    fun liegtAn(tag: String): Boolean? =
        if (beginn == null || ende == null) null
        else beginn < Zeit.berlinTime(PlaetzeLogik.verschiebe(tag, 1), 0) && ende > Zeit.berlinTime(tag, 0)

    /**
     * Ob `plan` fuer diesen Tag nicht mehr stimmt; im Zweifel ja. Bei einer Aenderung zaehlt auch die Kennung: Eine
     * verlegte Buchung nennt nur ihren neuen Tag. Was schon drin steht oder schon fehlt, ist erledigt. null: Der Plan
     * laedt noch.
     */
    fun aendert(tag: String, plan: List<TagesBelegung>?): Boolean {
        if (id == null) return true
        if (plan == null) return art != Art.NEU || liegtAn(tag) != false
        val drin = plan.any { it.belegungId == id }
        return when {
            art == Art.WEG -> drin
            drin -> art == Art.GEAENDERT
            else -> liegtAn(tag) != false
        }
    }

    companion object {
        fun aus(aktion: PostgresAction): Planmeldung {
            val zeile = (aktion as? HasRecord)?.record ?: (aktion as? HasOldRecord)?.oldRecord
            fun feld(name: String) = (zeile?.get(name) as? JsonPrimitive)?.contentOrNull
            val zeit = feld("zeit")?.let(ZEITRAUM::matchEntire)?.groupValues
            return Planmeldung(
                art = when {
                    aktion is PostgresAction.Delete || feld("storniert_am") != null -> Art.WEG
                    aktion is PostgresAction.Insert -> Art.NEU
                    else -> Art.GEAENDERT
                },
                id = feld("id"),
                beginn = zeit?.get(1)?.let(Zeit::datum),
                ende = zeit?.get(2)?.let(Zeit::datum),
                sperrung = feld("sorte") == "sperrung",
            )
        }
    }
}

// ---- Quelle -----------------------------------------------------------------------

/**
 * Alles, was der Tab Plaetze braucht. Platzdaten spricht mit Supabase; die
 * Bildschirmfotos nehmen eine Attrappe mit Beispieldaten, ohne Netz.
 */
interface PlatzQuelle {
    suspend fun plaetze(): List<AktiverPlatz>

    /** Belegungen eines Berliner Tages ("2026-10-29"). */
    suspend fun tagesplan(tag: String): List<TagesBelegung>

    suspend fun kontingent(): Kontingent

    suspend fun buchungsregeln(): Buchungsregeln?

    suspend fun buchungsarten(): List<Buchungsart>

    suspend fun blockungsarten(): List<Buchungsart>

    suspend fun verzeichnis(): List<Mitglied>

    suspend fun ich(): Ich

    /** Jede Aenderung an belegungen, egal an welchem Tag, solange gesammelt wird. */
    fun aenderungen(): Flow<Planmeldung>

    suspend fun bucheplatz(
        platzId: String,
        beginn: Instant,
        typ: String,
        mitspieler: List<String>,
        gaeste: List<String>,
        sucheMitspieler: Boolean,
        filter: Suchfilter,
    ): PlatzErgebnis

    suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>): PlatzErgebnis

    suspend fun storniereBuchung(belegungId: String, grund: String?): PlatzErgebnis

    suspend fun sageSerienterminAb(belegungId: String, grund: String?): PlatzErgebnis

    suspend fun hebeSperreAuf(belegungId: String): PlatzErgebnis

    suspend fun spieleMit(belegungId: String): PlatzErgebnis

    /** Als Mitspieler austragen - das storniert die ganze Buchung, die Datenbank benachrichtigt alle. */
    suspend fun verlasseBuchung(belegungId: String): PlatzErgebnis

    /** Suche an/aus; bei an gilt `filter` (auch zum Aendern eines bestehenden Filters). */
    suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean): PlatzErgebnis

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

class Platzdaten(private val client: SupabaseClient, private val start: Startdaten = Startdaten(client)) : PlatzQuelle {
    private val rpc = Rpc(client)

    /** Fuehrt eine schreibende RPC ohne Rueckgabe aus; jeder Fehler wird zur Meldung im PlatzErgebnis. */
    private suspend fun schreibe(erfolg: String, name: String, parameter: JsonObject): PlatzErgebnis =
        ergebnis(erfolg, rpc.schreibenGeprueft(name, parameter))

    private fun ergebnis(erfolg: String, e: Schreibergebnis<*>): PlatzErgebnis = when (e) {
        is Schreibergebnis.Ok -> PlatzErgebnis(ok = true, meldung = erfolg)
        is Schreibergebnis.Fehler -> PlatzErgebnis(false, e.meldung, ohneAntwort = e.ohneAntwort, erfolg = erfolg)
    }

    override suspend fun plaetze(): List<AktiverPlatz> = start.plaetze()

    override suspend fun tagesplan(tag: String): List<TagesBelegung> = start.tagesplan(tag)

    /** Ohne Zeile gilt {0, 0}, also unbegrenzt. */
    override suspend fun kontingent(): Kontingent = rpc.ersteZeile("mein_kontingent") ?: Kontingent.LEER

    override suspend fun buchungsregeln(): Buchungsregeln? = start.buchungsregeln()

    override suspend fun buchungsarten(): List<Buchungsart> = start.buchungsarten()

    /** Die Kategorien einer Sperrung, die erste ist die Vorgabe. */
    override suspend fun blockungsarten(): List<Buchungsart> =
        rpc.liste("belegungsarten_aktiv", buildJsonObject { put("p_sorte", "sperrung") })

    /** Alle Personen fuer die Mitspielersuche - gesucht wird in der App. */
    override suspend fun verzeichnis(): List<Mitglied> = rpc.liste("verzeichnis")

    /** Person und Platzrechte aus ich(). */
    override suspend fun ich(): Ich = start.ich()

    /**
     * Ein Kanal auf belegungen fuer alle Tage (app-api.md, Realtime), RLS
     * bestimmt, was ankommt. Gelingt das Abo nicht, kommt einfach nichts -
     * dann bleibt das Nachladen von Hand und beim Zurueckkehren. Endet das
     * Sammeln, wird der Kanal entfernt. Jedes Abo hat seinen eigenen Namen:
     * Sonst naehme der alte Kanal beim Abmelden den neuen mit. Was waehrend
     * einer Unterbrechung geschah, meldet niemand nach. Ab dem zweiten
     * Verbinden kommt deshalb eine Meldung ohne id: Alles kann sich geaendert haben.
     */
    override fun aenderungen(): Flow<Planmeldung> = channelFlow {
        val kanal = client.channel("plan-${UUID.randomUUID()}")
        val aenderungen = kanal.postgresChangeFlow<PostgresAction>(schema = "public") { table = "belegungen" }
        // Ohne eigenen Puffer verwirft supabase-kt still, was ueber 64 wartende Meldungen hinausgeht.
        launch { aenderungen.buffer(Channel.UNLIMITED).collect { send(Planmeldung.aus(it)) } }
        // Erst mit dieser Meldung des Servers kommen Aenderungen an, SUBSCRIBED steht schon etwas frueher da.
        launch {
            kanal.systemFlow().filter { it.extension == "postgres_changes" && it.status == "ok" }.drop(1)
                .collect { send(Planmeldung(Planmeldung.Art.GEAENDERT, id = null)) }
        }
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
    ): PlatzErgebnis {
        val parameter = buchungsParameter(platzId, beginn, typ, mitspieler, gaeste, sucheMitspieler, filter)
        return ergebnis("Platz gebucht.", rpc.schreibenMitKennung("buchung_anlegen", parameter))
    }

    /** Tauscht die Mitspieler komplett aus; leere Gastnamen fallen weg. */
    override suspend fun aendereMitspieler(belegungId: String, mitglieder: List<String>, gaeste: List<String>): PlatzErgebnis {
        val namen = gaeste.map { it.trim() }.filter { it.isNotEmpty() }
        return schreibe(
            "Mitspieler aktualisiert.",
            "buchung_mitspieler_setzen",
            buildJsonObject {
                put("p_id", belegungId)
                putJsonArray("p_mitspieler") { mitglieder.forEach { add(it) } }
                putJsonArray("p_gaeste") { namen.forEach { add(it) } }
            },
        )
    }

    /** Ohne Grund faellt p_grund weg: dann nimmt die Funktion ihren Standardwert. */
    private fun mitGrund(belegungId: String, grund: String?) = buildJsonObject {
        put("p_id", belegungId)
        Platzplan.nichtLeer(grund)?.let { put("p_grund", it) }
    }

    override suspend fun storniereBuchung(belegungId: String, grund: String?) =
        schreibe("Buchung storniert.", "buchung_stornieren", mitGrund(belegungId, grund))

    override suspend fun verlasseBuchung(belegungId: String) =
        schreibe("Du bist ausgetragen, die Buchung ist storniert.", "buchung_austragen", mitGrund(belegungId, null))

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
    override suspend fun spieleMit(belegungId: String): PlatzErgebnis {
        val r = schreibe("Du bist eingetragen. Viel Spaß!", "buchung_mitspielen", mitGrund(belegungId, null))
        return if (r.meldung == DbFehler.codeTexte["23514"]) r.copy(meldung = PlaetzeLogik.SUCHE_PASST_NICHT_TEXT) else r
    }

    override suspend fun sucheMitspieler(belegungId: String, gesucht: Boolean, filter: Suchfilter, nurFilter: Boolean) =
        schreibe(
            PlaetzeLogik.ausschreibText(gesucht, nurFilter),
            "buchung_suche_setzen",
            ausschreibParameter(belegungId, gesucht, filter),
        )

    // ---- Platzrechte ----------------------------------------------------------------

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
        gesperrt("sperrung_anlegen", sperrParameter(null, listOf(platzId), von, bis, typCode, grund, verdraengen))
        PlatzErgebnis(ok = true, meldung = "Gesperrt.")
    } catch (e: Meldung) {
        sperrFehler(e).copy(erfolg = "Gesperrt.")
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
        val e = gesperrt("sperrung_aendern", sperrParameter(belegungId, platzIds, von, bis, typCode, grund, verdraengen))
        PlatzErgebnis(ok = true, meldung = PlaetzeLogik.sperreGeaendert(e.verdraengt), zeigen = e.verdraengt > 0)
    } catch (e: Meldung) {
        sperrFehler(e)
    }

    /** Beide Sperr-RPCs antworten mit genau einer Zeile. Alles andere bestaetigt nichts. */
    private suspend fun gesperrt(name: String, parameter: JsonObject): SperrErgebnis =
        rpc.liste<SperrErgebnis>(name, parameter).let { zeilen -> rpc.dekodiert(name) { zeilen.single() } }

    private fun sperrFehler(e: Meldung) = PlatzErgebnis(false, e.text, PlaetzeLogik.kollisionen(e.text), e.ohneAntwort)
}
