/*
 * Was die Verwaltung von Supabase liest und schreibt
 *
 * Wie Bildschirme/Verwaltung/Verwaltungsdaten.swift der iOS-App, Vertrag:
 * docs/native/app-api.md, Abschnitt "Verwaltung Plaetze". Nur RPCs, alle
 * ohne Kopf; jede prueft die Platzrechte selbst. Die Sperrarten kommen aus
 * belegungsarten_aktiv('sperrung'), Oeffnung und Schluss aus buchungsregeln.
 *
 * Lesen wirft den uebersetzten Satz als `Meldung`, Schreiben gibt ein
 * `PlatzErgebnis` zurueck und wirft nie (ausser beim Abbrechen).
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.app.bildschirme.verwaltung.PlatzJetzt
import de.tcmuckensturm.app.bildschirme.verwaltung.SerienEingabe
import de.tcmuckensturm.app.bildschirme.verwaltung.VerwaltungLogik
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.Zeit
import io.github.jan.supabase.SupabaseClient
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

// ---- Modelle --------------------------------------------------------------------

/** Eine Zeile aus plaetze_uebersicht, auch stillgelegte Plaetze. */
@Serializable
data class VerwalteterPlatz(
    val id: String,
    val name: String? = null,
    val kurzname: String? = null,
    val zusatz: String? = null,
    val position: Int? = null,
    @SerialName("aktiv") val aktivWert: Boolean? = null,
    @SerialName("offene_belegungen") val offeneBelegungen: Int? = null,
) {
    val aktiv: Boolean get() = aktivWert ?: true
}

/** Eine Zeile aus serien_uebersicht. Uhrzeiten als "HH:MM:SS". */
@Serializable
data class Serie(
    val id: String,
    @SerialName("platz_name") val platzName: String? = null,
    @SerialName("art_name") val artName: String? = null,
    val titel: String? = null,
    val wochentag: Int? = null,
    val beginn: String? = null,
    val ende: String? = null,
    @SerialName("gueltig_ab") val gueltigAb: String? = null,
    @SerialName("gueltig_bis") val gueltigBis: String? = null,
    val kuenftige: Int? = null,
)

/** Ein Termin aus serie_vorschau; belegung_id gesetzt heisst: da liegt etwas im Weg. */
@Serializable
data class SerienTermin(
    val beginn: String,
    val ende: String,
    @SerialName("belegung_id") val belegungId: String? = null,
    @SerialName("belegt_von") val belegtVon: String? = null,
    val sorte: String? = null,
)

/** Alles, was die Seite auf einmal laedt. */
data class VerwaltungsStand(
    val plaetze: List<VerwalteterPlatz>,
    /** Aktive Sperrarten fuer Sperren und Serien, nach position */
    val blockungsarten: List<Buchungsart>,
    val serien: List<Serie>,
    /** Was jetzt auf den Plaetzen liegt; null, wenn der Tagesplan nicht geladen werden konnte. */
    val zustand: Map<String, PlatzJetzt>?,
    /** "HH:MM" */
    val oeffnung: String,
    val schluss: String,
) {
    val aktivePlaetze: List<VerwalteterPlatz> get() = plaetze.filter { it.aktiv }
}

/** Was sperrung_anlegen, serie_anlegen und serie_aendern zurueckgeben. */
@Serializable
private data class Anzahlen(
    val angelegt: Int? = null,
    val verdraengt: Int? = null,
    val abgesagt: Int? = null,
)

// ---- Quelle -----------------------------------------------------------------------

/**
 * Alles, was der Tab Verwaltung braucht. Verwaltungsdaten spricht mit
 * Supabase; die Bildschirmfotos und Tests nehmen eine Attrappe ohne Netz.
 */
interface VerwaltungsQuelle {
    /** ich() fuer den Namen oben und den Hinweis aufs Web (admin). */
    suspend fun ich(): Ich?

    suspend fun laden(jetzt: Instant): VerwaltungsStand

    suspend fun sperre(
        platzIds: List<String>,
        tag: String,
        von: String,
        bis: String,
        artCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis

    /** Reine Leseoperation, aendert nichts - auch nicht bei Konflikten. Fehler als Meldung. */
    suspend fun vorschau(f: SerienEingabe): Result<List<SerienTermin>>

    suspend fun legeSerieAn(f: SerienEingabe, verdraengen: Boolean): PlatzErgebnis

    suspend fun aendereSerie(
        id: String,
        startTime: String,
        endTime: String,
        titel: String,
        validTo: String,
        verdraengen: Boolean,
    ): PlatzErgebnis

    suspend fun beendeSerie(id: String): PlatzErgebnis
}

// ---- Laden und Schreiben --------------------------------------------------------

class Verwaltungsdaten(private val client: SupabaseClient) : VerwaltungsQuelle {
    private val start = Startdaten(client)
    private val platzdaten = Platzdaten(client)
    private val rpcs = Rpc(client)

    private suspend fun rpc(name: String, parameter: JsonObject = JsonObject(emptyMap())) = rpcs.aufruf(name, parameter)

    override suspend fun ich(): Ich? = Zugangsdaten(client).ich()

    /**
     * Plaetze, Arten, Serien, Einstellungen und der Tagesplan von heute.
     * Die Plaetze tragen die Seite; faellt nur der Tagesplan aus, ist ihr
     * Zustand unbekannt.
     */
    override suspend fun laden(jetzt: Instant): VerwaltungsStand = coroutineScope {
        val plaetze = async { plaetze() }
        val arten = async { platzdaten.blockungsarten() }
        val serien = async { serien() }
        val plan = async {
            try {
                start.tagesplan(Zeit.berlinDay(jetzt))
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
        }
        val einstellungen = async { start.buchungsregeln() }

        val p = plaetze.await()
        val e = einstellungen.await()
        VerwaltungsStand(
            plaetze = p,
            blockungsarten = arten.await(),
            serien = serien.await(),
            zustand = plan.await()?.let { VerwaltungLogik.zustandJetzt(it, jetzt) },
            oeffnung = VerwaltungLogik.uhrzeit(e?.oeffnung, ersatz = "08:00"),
            schluss = VerwaltungLogik.uhrzeit(e?.schluss, ersatz = "21:00"),
        )
    }

    private suspend fun plaetze(): List<VerwalteterPlatz> = try {
        rpc("plaetze_uebersicht").decodeList()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        throw Meldung("Die Plätze konnten nicht geladen werden. (${Meldung.aus(e).text})")
    }

    private suspend fun serien(): List<Serie> = try {
        rpc("serien_uebersicht").decodeList()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        throw Meldung.aus(e)
    }

    // ---- Sperren --------------------------------------------------------------------

    /**
     * Einen Zeitraum auf mehreren Plaetzen sperren. Zweistufig: ohne
     * `verdraengen` lehnt die Datenbank ab, sobald Buchungen im Weg liegen,
     * und nennt ihre Zahl (`kollisionen`). Erst der zweite Aufruf raeumt sie weg.
     */
    override suspend fun sperre(
        platzIds: List<String>,
        tag: String,
        von: String,
        bis: String,
        artCode: String,
        grund: String,
        verdraengen: Boolean,
    ): PlatzErgebnis {
        val zeiten = VerwaltungLogik.pruefeSperre(tag, von, bis)
            .getOrElse { return PlatzErgebnis(ok = false, meldung = it.message ?: VerwaltungLogik.KEINE_ZEIT) }
        return try {
            val zeilen = rpcs.liste<Anzahlen>(
                "sperrung_anlegen",
                buildJsonObject {
                    putJsonArray("p_plaetze") { platzIds.forEach { add(it) } }
                    put("p_von", Zeit.iso(zeiten.von))
                    put("p_bis", Zeit.iso(zeiten.bis))
                    put("p_art", artCode)
                    grund.trim().takeIf { it.isNotEmpty() }?.let { put("p_titel", it) }
                    put("p_verdraengen", verdraengen)
                },
            )
            PlatzErgebnis(
                ok = true,
                meldung = VerwaltungLogik.gesperrtMeldung(
                    angelegt = zeilen.firstOrNull()?.angelegt ?: 0,
                    verdraengt = zeilen.firstOrNull()?.verdraengt ?: 0,
                ),
            )
        } catch (e: Meldung) {
            PlatzErgebnis(ok = false, meldung = e.text, kollisionen = PlaetzeLogik.kollisionen(e.text), ohneAntwort = e.ohneAntwort)
        }
    }

    // ---- Serien ---------------------------------------------------------------------

    override suspend fun vorschau(f: SerienEingabe): Result<List<SerienTermin>> {
        val w = VerwaltungLogik.pruefeSerie(f).getOrElse { return Result.failure(it) }
        return try {
            Result.success(
                rpc(
                    "serie_vorschau",
                    buildJsonObject {
                        put("p_platz", w.courtId)
                        put("p_wochentag", w.weekday)
                        put("p_beginn", w.startTime)
                        put("p_ende", w.endTime)
                        put("p_gueltig_ab", w.validFrom)
                        put("p_gueltig_bis", w.validTo)
                    },
                ).decodeList(),
            )
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(Meldung.aus(e))
        }
    }

    /** Ohne `verdraengen` bricht die Datenbank bei einer Kollision ab. */
    override suspend fun legeSerieAn(f: SerienEingabe, verdraengen: Boolean): PlatzErgebnis {
        val w = VerwaltungLogik.pruefeSerie(f)
            .getOrElse { return PlatzErgebnis(ok = false, meldung = it.message ?: "Die Angaben stimmen nicht.") }
        return try {
            val zeilen = rpcs.liste<Anzahlen>(
                "serie_anlegen",
                buildJsonObject {
                    put("p_platz", w.courtId)
                    put("p_art", w.bookingTypeCode)
                    put("p_wochentag", w.weekday)
                    put("p_beginn", w.startTime)
                    put("p_ende", w.endTime)
                    put("p_gueltig_ab", w.validFrom)
                    put("p_gueltig_bis", w.validTo)
                    put("p_titel", w.title)
                    put("p_verdraengen", verdraengen)
                },
            )
            PlatzErgebnis(
                ok = true,
                meldung = VerwaltungLogik.serieAngelegtMeldung(
                    angelegt = zeilen.firstOrNull()?.angelegt ?: 0,
                    verdraengt = zeilen.firstOrNull()?.verdraengt ?: 0,
                ),
            )
        } catch (e: Meldung) {
            PlatzErgebnis(ok = false, meldung = e.text, ohneAntwort = e.ohneAntwort)
        }
    }

    /**
     * Uhrzeit, Titel oder Enddatum aendern. Zweistufig wie das Sperren: ohne
     * `verdraengen` nennt die Datenbank die Zahl der Kollisionen. Ein leeres
     * Enddatum faellt weg: dann bleibt es, wie es ist.
     */
    override suspend fun aendereSerie(
        id: String,
        startTime: String,
        endTime: String,
        titel: String,
        validTo: String,
        verdraengen: Boolean,
    ): PlatzErgebnis {
        val von = VerwaltungLogik.normZeit(startTime)
        val bis = VerwaltungLogik.normZeit(endTime)
        if (von == null || bis == null) return PlatzErgebnis(ok = false, meldung = VerwaltungLogik.KEINE_ZEIT)
        var ende: String? = null
        if (validTo.isNotBlank()) {
            ende = VerwaltungLogik.deutschZuIso(validTo) ?: return PlatzErgebnis(ok = false, meldung = VerwaltungLogik.KEIN_DATUM)
        }
        return try {
            val zeilen = rpcs.liste<Anzahlen>(
                "serie_aendern",
                buildJsonObject {
                    put("p_id", id)
                    put("p_beginn", von)
                    put("p_ende", bis)
                    put("p_titel", titel)
                    ende?.let { put("p_gueltig_bis", it) }
                    put("p_verdraengen", verdraengen)
                },
            )
            PlatzErgebnis(
                ok = true,
                meldung = VerwaltungLogik.serieGeaendertMeldung(
                    neu = zeilen.firstOrNull()?.angelegt ?: 0,
                    verdraengt = zeilen.firstOrNull()?.verdraengt ?: 0,
                ),
            )
        } catch (e: Meldung) {
            PlatzErgebnis(ok = false, meldung = e.text, kollisionen = VerwaltungLogik.terminKollisionen(e.text), ohneAntwort = e.ohneAntwort)
        }
    }

    /** Beenden statt Loeschen: vergangene Termine bleiben als Beleg stehen. */
    override suspend fun beendeSerie(id: String): PlatzErgebnis = try {
        val weg = rpcs.wert<Int>("serie_beenden", buildJsonObject { put("p_id", id) })
        PlatzErgebnis(ok = true, meldung = VerwaltungLogik.serieBeendetMeldung(weg))
    } catch (e: Meldung) {
        PlatzErgebnis(ok = false, meldung = e.text, ohneAntwort = e.ohneAntwort)
    }
}
