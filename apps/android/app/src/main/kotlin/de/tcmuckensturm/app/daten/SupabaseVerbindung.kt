/*
 * Der Supabase-Client
 *
 * Die Sitzung liegt verschluesselt im Sitzungsspeicher, damit spaeter das
 * Widget sie lesen kann. Wie in der Expo-App und der iOS-App mit dem
 * impliziten Ablauf: Mit PKCE haengt "Passwort vergessen" den Link an einen
 * Schluessel auf diesem Geraet - wer die Mail am Rechner oeffnet, kaeme nicht
 * weiter. Der token_hash aus den Vorlagen braucht keinen.
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.start.Umgebung
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.annotations.SupabaseInternal
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.auth.SessionManager
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.functions.Functions
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.realtime.Realtime
import io.github.jan.supabase.serializer.KotlinXSerializer
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.HttpResponseValidator
import io.ktor.client.statement.request
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import java.io.IOException
import kotlinx.serialization.json.Json
import okhttp3.Dispatcher
import okhttp3.HttpUrl
import okhttp3.RequestBody
import okio.BufferedSink

object SupabaseVerbindung {
    /**
     * Antworten der RPCs: unbekannte Felder ignorieren (neue Spalten brechen
     * alte Apps nicht), fehlende optionale Felder sind null.
     */
    val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        coerceInputValues = true
    }

    /**
     * @param autoRefresh im Widget aus - es lebt nur Sekunden.
     * @param engine womit der Client ins Netz geht; die Tests reichen eine Attrappe mit
     *   nachgebauten Serverantworten herein (daten/Serverattrappe.kt), sonst OkHttp.
     */
    // httpConfig ist der vorgesehene Weg zu Ktor, gilt der Bibliothek aber als intern. SitzungTest faellt auf, wenn es wegfaellt.
    @OptIn(SupabaseInternal::class)
    fun client(
        umgebung: Umgebung,
        sitzungen: SessionManager,
        autoRefresh: Boolean = true,
        engine: HttpClientEngine = netz(),
    ): SupabaseClient =
        createSupabaseClient(umgebung.supabaseUrl, umgebung.supabaseKey) {
            defaultSerializer = KotlinXSerializer(json)
            httpEngine = engine
            // Ein Erfolg kommt nur von Auth selbst (JSON oder 204), nicht als Seite von dem, was davor steht. Beim
            // Passwortlink liest supabase-kt die Antwort nicht. Seiten mit einem Fehlerstatus ordnet authFehlerForm zu.
            httpConfig {
                HttpResponseValidator {
                    validateResponse { antwort ->
                        val erfolg = "/auth/v1/" in antwort.request.url.encodedPath &&
                            antwort.status.isSuccess() && antwort.status != HttpStatusCode.NoContent
                        if (erfolg && antwort.contentType()?.match(ContentType.Application.Json) != true) {
                            throw IOException("Eine Seite statt einer Antwort von Auth")
                        }
                    }
                }
            }
            install(Auth) {
                sessionManager = sitzungen
                flowType = FlowType.IMPLICIT
                alwaysAutoRefresh = autoRefresh
                // Die App oeffnet keine Links fuer OAuth; Passwort-Links wertet Sitzung selbst aus.
                scheme = umgebung.urlSchema
                host = "login"
            }
            install(Postgrest)
            install(Realtime)
            install(Functions)
        }

    /**
     * OkHttp sendet nach einem Abbruch von selbst noch einmal, auch wenn der Server die Anfrage schon hat: ein Tipp,
     * mehrere Buchungen. Einen einmaligen Rumpf wiederholt es nur, solange noch nichts gesendet ist. Der Schalter
     * retryOnConnectionFailure(false) reicht nicht, er laesst die Wiederholung nach einem 503 zu.
     */
    internal fun netz(): HttpClientEngine = OkHttp.create {
        config { dispatcher(Dispatcher().apply { maxRequestsPerHost = ANFRAGEN_ZUGLEICH }) }
        addInterceptor { kette ->
            val anfrage = kette.request()
            val rumpf = anfrage.body
            if (rumpf == null || darfZweimal(anfrage.url)) {
                kette.proceed(anfrage)
            } else {
                kette.proceed(anfrage.newBuilder().method(anfrage.method, EinmaligerRumpf(rumpf)).build())
            }
        }
    }

    /**
     * OkHttp laesst je Server nur fuenf Anfragen zugleich hinaus, die sechste wartet eine ganze Runde. Ein Bildschirm
     * braucht bis zu neun; 32 reicht auch, wenn jemand schnell durch die Tabs geht. Ueber HTTP/2 teilen sie sich eine
     * Verbindung, Supabase erlaubt darauf 256.
     */
    private const val ANFRAGEN_ZUGLEICH = 32

    /** Nur was nachweislich nichts doppelt anlegt. Alles Unbekannte geht hoechstens einmal hinaus. */
    private fun darfZweimal(url: HttpUrl): Boolean =
        url.encodedPath.substringAfterLast("/rest/v1/rpc/", "") in LESENDE_RPCS ||
            // Auth erkennt das schon benutzte Token wieder und gibt dieselbe Folge heraus.
            url.encodedPath.endsWith("/auth/v1/token") && url.queryParameter("grant_type") == "refresh_token"
}

/**
 * Eine RPC ist immer ein POST, der Anfrage sieht man das Lesen nicht an. Diese hier sind in der Datenbank `stable`,
 * PostgREST fuehrt sie nur lesend aus. packages/core/src/app-api.test.ts vergleicht die Liste mit den Migrationen.
 */
private val LESENDE_RPCS = setOf(
    "beitragsarten_uebersicht",
    "beitragszuordnungen",
    "belegungsarten_aktiv",
    "buchungsregeln",
    "forderung_akte",
    "forderungen_uebersicht",
    "getraenkekarte",
    "ich",
    "ideen",
    "konto_loeschen_pruefen",
    "mandat_vorschau",
    "mein_arbeitsdienst",
    "mein_kontingent",
    "mein_mandat",
    "mein_onboarding",
    "mein_profil",
    "mein_wartelistenplatz",
    "meine_arbeitsstunden",
    "meine_benachrichtigungen",
    "meine_buchungen",
    "meine_entnahmen",
    "meine_forderungen",
    "meine_merkmale",
    "meine_ungelesenen",
    "meine_zustimmungen",
    "offene_spiele",
    "person_akte",
    "person_finanzen",
    "personen_uebersicht",
    "pfand_hinweise",
    "plaetze_aktiv",
    "plaetze_uebersicht",
    "push_geraet_aktiv",
    "rechtstexte_uebersicht",
    "serie_vorschau",
    "serien_uebersicht",
    "tagesplan",
    "veranstaltungen_fuer_mich",
    "verzeichnis",
)

private class EinmaligerRumpf(private val rumpf: RequestBody) : RequestBody() {
    override fun isOneShot() = true
    override fun contentType() = rumpf.contentType()
    override fun contentLength() = rumpf.contentLength()
    override fun writeTo(sink: BufferedSink) = rumpf.writeTo(sink)
}
