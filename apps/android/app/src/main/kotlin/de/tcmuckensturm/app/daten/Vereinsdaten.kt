/*
 * Was der Tab Verein von Supabase liest und schreibt
 *
 * Wie Daten/Vereinsdaten.swift der iOS-App, Vertrag: docs/native/app-api.md,
 * Abschnitte Getraenke und Veranstaltungen. Nur RPCs: das Stornofenster
 * kommt als stornierbar_bis je Entnahme aus meine_entnahmen, die eigene
 * Forderung zur Veranstaltung aus veranstaltungen_fuer_mich
 * (meine_forderung_*). Den Kopf x-tcm-person setzt Rpc.
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`, schreibende
 * geben ein `Ergebnis` zurueck, dessen Meldung als Snackbar oder Hinweis erscheint.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Korbartikel
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.ZahlOderText
import io.github.jan.supabase.SupabaseClient
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// ---- Modelle -----------------------------------------------------------------

/** Eine Zeile aus getraenkekarte. */
@Serializable
data class Getraenk(
    override val id: String,
    val name: String? = null,
    val kategorie: String? = null,
    val beschreibung: String? = null,
    @SerialName("preis_cent") override val preisCent: Int? = null,
    val position: Int? = null,
    /** So lange laesst sich eine Entnahme selbst zuruecknehmen (Teil 21, S9); fuer den Hinweis. */
    @SerialName("storno_minuten") val stornoMinuten: Int? = null,
) : Korbartikel

/** Eine Zeile aus meine_arbeitsstunden: geleistete Stunden eines Jahres. */
@Serializable
data class ArbeitsdienstEintrag(
    val id: String,
    @Serializable(ZahlOderText::class) val stunden: Double? = null,
    val tag: String? = null,
    val beschreibung: String? = null,
    @SerialName("veranstaltung_id") val veranstaltungId: String? = null,
)

/** Eine Veranstaltung im Detail mit dem eigenen Platz auf der Warteliste. */
data class VeranstaltungDetail(
    val event: MitgliedEvent,
    /** Eigener Platz auf der Warteliste, sonst null */
    val wartePlatz: Int?,
)

// ---- Laden und Schreiben -----------------------------------------------------

class Vereinsdaten(val client: SupabaseClient, private val handeln: Handeln = Handeln.OHNE) {
    /**
     * Was ein schreibender Aufruf zurueckgibt: der Satz fuer die Anzeige und ob es geklappt hat.
     * `id`: was die Datenbank angelegt hat (entnahme_buchen), sonst null.
     * `warteliste`: veranstaltung_anmelden hat "wartend" geantwortet.
     */
    data class Ergebnis(val ok: Boolean, val meldung: String, val id: String? = null, val warteliste: Boolean = false)

    private val rpc = Rpc(client, handeln)
    private val start = Startdaten(client, handeln)

    private suspend fun schreiben(aufruf: suspend () -> String): Ergebnis = try {
        Ergebnis(true, aufruf())
    } catch (e: Meldung) {
        Ergebnis(false, e.text)
    }

    // ---- Getraenke ----

    suspend fun getraenkekarte(): List<Getraenk> = rpc.liste("getraenkekarte")

    /** meine_entnahmen, wie auf Home (Startdaten); je Zeile stornierbar_bis. */
    suspend fun eigeneGetraenke(): List<EigenesGetraenk> = start.eigeneGetraenke()

    /** Bucht ein Getraenk mit Menge (1 bis 50) und liefert die ID der neuen Entnahme - "Rückgängig" nimmt genau diese zurueck. */
    suspend fun bucheGetraenk(getraenkId: String, menge: Int): Ergebnis {
        var id: String? = null
        val r = schreiben {
            id = rpc.wert<String>(
                "entnahme_buchen",
                buildJsonObject {
                    put("p_getraenk", getraenkId)
                    put("p_menge", menge)
                },
            )
            "Gebucht."
        }
        return r.copy(id = id)
    }

    suspend fun storniereGetraenk(entnahmeId: String): Ergebnis = schreiben {
        rpc.aufruf(
            "entnahme_stornieren",
            buildJsonObject {
                put("p_id", entnahmeId)
                put("p_grund", "Fehlbuchung")
            },
        )
        "Zurückgenommen."
    }

    // ---- Arbeitsdienst ----

    /** Die eigenen Eintraege eines Jahres, die neuesten zuerst. */
    suspend fun arbeitsdienstEintraege(jahr: Int): List<ArbeitsdienstEintrag> =
        rpc.liste("meine_arbeitsstunden", buildJsonObject { put("p_jahr", jahr) })

    /** mein_arbeitsdienst, wie im Konto (Startdaten). */
    suspend fun arbeitsdienst(): ArbeitsdienstZeile? = start.arbeitsdienst()

    // ---- Veranstaltungen ----

    suspend fun veranstaltungen(): List<MitgliedEvent> = start.veranstaltungen()

    /** Ohne Treffer null. Der Platz auf der Warteliste ist Beiwerk: schlaegt er fehl, gibt es keinen. */
    suspend fun veranstaltung(id: String): VeranstaltungDetail? = coroutineScope {
        val platz = async {
            try {
                rpc.json("mein_wartelistenplatz", buildJsonObject { put("p_veranstaltung", id) })
                    .let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content?.toIntOrNull() }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
        }
        val event = start.veranstaltungen().firstOrNull { it.id == id }
        if (event == null) {
            platz.cancel()
            return@coroutineScope null
        }
        VeranstaltungDetail(event, platz.await())
    }

    /** Ohne Bemerkung faellt p_bemerkung weg. */
    private fun anmeldung(id: String, begleitpersonen: Int, bemerkung: String) = buildJsonObject {
        put("p_veranstaltung", id)
        put("p_begleitpersonen", begleitpersonen)
        bemerkung.trim().takeIf { it.isNotEmpty() }?.let { put("p_bemerkung", it) }
    }

    /** Ob angemeldet oder auf der Warteliste, sagt die Antwort der Datenbank (`warteliste`). */
    suspend fun meldeAn(id: String, begleitpersonen: Int, bemerkung: String): Ergebnis {
        var warteliste = false
        val r = schreiben {
            val stand = rpc.wert<String>("veranstaltung_anmelden", anmeldung(id, begleitpersonen, bemerkung))
            warteliste = stand == "wartend"
            val kind = handeln.fuerAndere != null
            if (warteliste) {
                if (kind) "Ausgebucht – auf der Warteliste." else "Ausgebucht – du stehst auf der Warteliste."
            } else {
                if (kind) "Angemeldet." else "Du bist angemeldet."
            }
        }
        return r.copy(warteliste = warteliste)
    }

    suspend fun aendereAnmeldung(id: String, begleitpersonen: Int, bemerkung: String): Ergebnis = schreiben {
        val stand = rpc.wert<String>("anmeldung_aendern", anmeldung(id, begleitpersonen, bemerkung))
        val kind = handeln.fuerAndere != null
        if (stand == "wartend") {
            if (kind) "Geändert – weiter auf der Warteliste." else "Geändert – du stehst weiter auf der Warteliste."
        } else {
            if (kind) "Die Anmeldung ist geändert." else "Deine Anmeldung ist geändert."
        }
    }

    suspend fun meldeAb(id: String): Ergebnis = schreiben {
        rpc.aufruf("veranstaltung_abmelden", buildJsonObject { put("p_veranstaltung", id) })
        if (handeln.fuerAndere != null) "Abgemeldet." else "Du bist abgemeldet."
    }

    /** Fuer den Avatar im Kopf, wie auf Home (Startdaten). */
    suspend fun meinName(): MeinName? = start.meinName()
}
