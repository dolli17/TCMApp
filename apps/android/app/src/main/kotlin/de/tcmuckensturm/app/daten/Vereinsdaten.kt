/*
 * Was der Tab Verein von Supabase liest und schreibt
 *
 * Wie Daten/Vereinsdaten.swift der iOS-App, Vertrag: docs/native/app-api.md,
 * Abschnitte Getraenke und Veranstaltungen. Nur RPCs: das Stornofenster
 * kommt als stornierbar_bis je Entnahme aus meine_entnahmen, die eigene
 * Forderung zur Veranstaltung aus veranstaltungen_fuer_mich
 * (meine_forderung_*).
 *
 * Lesende Aufrufe werfen den uebersetzten Satz als `Meldung`, schreibende
 * geben ein `Schreibergebnis` zurueck.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Korbartikel
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.ZahlOderText
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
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
    /** false: Seitdem hat man selbst etwas geaendert, und neu geladen ist noch nicht. */
    val belegungGilt: Boolean = true,
) {
    /** Womit man rechnet: Gilt die Belegung nicht mehr, ohne Grenze, also ohne Warteliste. */
    val angebot: MitgliedEvent get() = if (belegungGilt) event else event.copy(plaetze = null)
}

/** Was beim Anmelden (`neu`) und beim Aendern hinausgeht. Ohne Raender, wie die Datenbank es ablegt. */
data class Anmeldung(val neu: Boolean, val begleitpersonen: Int, val bemerkung: String) {
    /** Ob genau das in der Datenbank steht, gleich ob angemeldet oder auf der Warteliste. */
    fun steht(e: MitgliedEvent): Boolean = e.stand != "abgesagt" && Veranstaltungen.eventIchDabei(e) &&
        (e.meineBegleitpersonen ?: 0) == begleitpersonen && e.meineBemerkung.orEmpty().trim() == bemerkung
}

/** Eine Veranstaltung und die eigene Anmeldung; in der App [Vereinsdaten], in den Tests eine Attrappe. */
interface VeranstaltungQuelle {
    /** Ohne Treffer null. */
    suspend fun veranstaltung(id: String): VeranstaltungDetail?

    /** Meldet an oder aendert und gibt den Stand danach zurueck: "angemeldet" oder "wartend". */
    suspend fun sende(id: String, a: Anmeldung): Schreibergebnis<String>

    suspend fun meldeAb(id: String): Schreibergebnis<Unit>
}

/** Die Karte und die eigenen Entnahmen; in der App [Vereinsdaten], in den Tests eine Attrappe. */
interface GetraenkeQuelle {
    suspend fun getraenkekarte(): List<Getraenk>

    /** meine_entnahmen, wie auf Home (Startdaten); je Zeile stornierbar_bis. */
    suspend fun eigeneGetraenke(): List<EigenesGetraenk>

    /** Legt bei jedem Aufruf eine neue Entnahme an und gibt ihre Kennung zurueck. */
    suspend fun bucheGetraenk(getraenkId: String, menge: Int): Schreibergebnis<String>

    suspend fun storniereGetraenk(entnahmeId: String): Schreibergebnis<Unit>

    suspend fun meinName(): MeinName?
}

// ---- Laden und Schreiben -----------------------------------------------------

class Vereinsdaten(
    private val client: SupabaseClient,
    private val start: Startdaten = Startdaten(client),
) : VeranstaltungQuelle, GetraenkeQuelle {
    private val rpc = Rpc(client)

    // ---- Getraenke ----

    override suspend fun getraenkekarte(): List<Getraenk> = rpc.liste("getraenkekarte")

    override suspend fun eigeneGetraenke(): List<EigenesGetraenk> = start.eigeneGetraenke()

    override suspend fun bucheGetraenk(getraenkId: String, menge: Int): Schreibergebnis<String> = rpc.schreibenMitKennung(
        "entnahme_buchen",
        buildJsonObject {
            put("p_getraenk", getraenkId)
            put("p_menge", menge)
        },
    )

    override suspend fun storniereGetraenk(entnahmeId: String): Schreibergebnis<Unit> = rpc.schreibenGeprueft(
        "entnahme_stornieren",
        buildJsonObject {
            put("p_id", entnahmeId)
            put("p_grund", "Fehlbuchung")
        },
    )

    // ---- Arbeitsdienst ----

    /** Die eigenen Eintraege eines Jahres, die neuesten zuerst. */
    suspend fun arbeitsdienstEintraege(jahr: Int): List<ArbeitsdienstEintrag> =
        rpc.liste("meine_arbeitsstunden", buildJsonObject { put("p_jahr", jahr) })

    /** mein_arbeitsdienst, wie im Konto (Startdaten). */
    suspend fun arbeitsdienst(): ArbeitsdienstZeile? = start.arbeitsdienst()

    // ---- Veranstaltungen ----

    suspend fun veranstaltungen(): List<MitgliedEvent> = start.veranstaltungen()

    /** Der Platz auf der Warteliste ist Beiwerk: schlaegt er fehl, gibt es keinen. */
    override suspend fun veranstaltung(id: String): VeranstaltungDetail? = coroutineScope {
        // Beim Zurückkehren ist der Bildschirm vor der Sitzung aktiv. Sonst
        // laufen beide Anfragen kurzzeitig ohne angemeldetes Mitglied.
        client.auth.awaitInitialization()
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

    /** Ohne Bemerkung faellt p_bemerkung weg. Einen anderen Stand als die beiden meldet die Datenbank hier nie. */
    override suspend fun sende(id: String, a: Anmeldung): Schreibergebnis<String> {
        val name = if (a.neu) "veranstaltung_anmelden" else "anmeldung_aendern"
        val parameter = buildJsonObject {
            put("p_veranstaltung", id)
            put("p_begleitpersonen", a.begleitpersonen)
            if (a.bemerkung.isNotEmpty()) put("p_bemerkung", a.bemerkung)
        }
        return try {
            val stand = rpc.wert<String>(name, parameter)
            rpc.dekodiert(name) { require(stand == "angemeldet" || stand == "wartend") }
            Schreibergebnis.Ok(stand)
        } catch (e: Meldung) {
            Schreibergebnis.Fehler(e.text, e.ohneAntwort)
        }
    }

    override suspend fun meldeAb(id: String): Schreibergebnis<Unit> =
        rpc.schreibenGeprueft("veranstaltung_abmelden", buildJsonObject { put("p_veranstaltung", id) })

    /** Fuer den Avatar im Kopf, wie auf Home (Startdaten). */
    override suspend fun meinName(): MeinName? = start.meinName()
}
