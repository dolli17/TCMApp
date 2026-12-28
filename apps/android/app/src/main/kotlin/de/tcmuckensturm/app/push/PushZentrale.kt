/*
 * Push auf Geraeteseite: Marke, Anmeldung in der Datenbank und das Tippen
 * auf eine Nachricht
 *
 * Wie App/PushAnmeldung.swift der iOS-App und apps/mobile/src/lib/push.ts.
 * Gefragt wird erst, wenn jemand den Schalter "Mitteilungen aufs Handy"
 * umlegt (Konto oder Onboarding, PushSchalter) - ein Erlaubnisdialog vor dem
 * Login erklaert sich nicht, und ohne Sitzung weist die RPC ohnehin ab. Eine
 * eigene Einwilligung in der Datenbank gibt es nicht: die Zustimmung ist die
 * Erlaubnis des Geraets plus die angemeldete Marke.
 *
 * Die Funktionen geben einen sprechenden Grund zurueck, statt zu werfen:
 * ein Fehler hier darf nichts anderes aufhalten.
 *
 * Die FCM-Marke kann sich aendern (onNewToken, Wiederherstellung). Die
 * zuletzt angemeldete steht deshalb in den Einstellungen; zum Abmelden und
 * Pruefen nimmt die App diese, und beim Start der Tabs frischt `auffrischen`
 * sie auf. Ohne Firebase-Werte im Build (`quelle` null) bleibt Push aus.
 */

package de.tcmuckensturm.app.push

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Pushkonto
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/** Woher die Marke kommt - im Betrieb Firebase Messaging (FirebaseMarken), im Test ein Ersatz. */
interface Markenquelle {
    suspend fun marke(): String?

    /** Verwirft die Marke beim Dienst; die naechste ist eine neue. */
    suspend fun verwerfen()
}

class PushZentrale(
    private val speicher: DataStore<Preferences>,
    /** null: Firebase ist in diesem Build nicht eingerichtet. */
    private val quelle: Markenquelle?,
    /** Darf die App Mitteilungen zeigen (Erlaubnis, nicht abgeschaltet)? */
    private val erlaubt: () -> Boolean,
    private val geraet: String?,
) {
    private val schluessel = stringPreferencesKey(MARKE_SCHLUESSEL)

    /** Eine neue Marke, deren Antwort noch fehlt. `schluessel` bleibt so lange die alte, damit der naechste Start es nachholt. */
    private val offene = stringPreferencesKey("$MARKE_SCHLUESSEL-offen")

    /**
     * Fuer wen eine neue Marke nachgemeldet wird; nach dem Ausschalten fuer niemanden ([NIEMAND]). Die Marke bleibt
     * gemerkt, wenn das Abmelden scheitert oder die Sitzung ohne endet. Fehlt bei Staenden frueherer Versionen,
     * dann weiss es der Server.
     */
    private val besitzer = stringPreferencesKey("$MARKE_SCHLUESSEL-nutzer")

    /** Gibt es Push in diesem Build ueberhaupt? */
    val verfuegbar: Boolean get() = quelle != null

    /** Das Ziel der zuletzt angetippten Nachricht, bis die Tabs es oeffnen. */
    private val _offenesZiel = MutableStateFlow<PushZiel?>(null)
    val offenesZiel: StateFlow<PushZiel?> = _offenesZiel.asStateFlow()

    /** Alles, was beim Server angemeldet sein kann. */
    private suspend fun gemerkteMarken(): List<String> = speicher.data.first().let { listOfNotNull(it[schluessel], it[offene]) }

    private suspend fun merken(marke: String?, nutzer: String? = null, offen: String? = null) {
        speicher.edit {
            for ((feld, wert) in listOf(schluessel to marke, besitzer to nutzer, offene to offen)) {
                if (wert == null) it.remove(feld) else it[feld] = wert
            }
        }
    }

    private suspend fun neueMarkeHolen(q: Markenquelle): String? = try {
        withTimeoutOrNull(FRIST) { q.marke() }?.takeIf { it.isNotBlank() }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    // ---- An- und Abmelden ---------------------------------------------------

    private val reihe = Mutex()

    /** Was in der Reihe laeuft oder wartet; Fertiges faellt beim naechsten Schritt heraus. */
    private val schritte = ConcurrentHashMap.newKeySet<Job>()

    /** Wie in iOS einer nach dem anderen: Zugleich unterwegs gaelte, was zuletzt beim Server ankommt, nicht was zuletzt gewollt war. */
    private suspend fun <T> nacheinander(schritt: suspend () -> T): T = coroutineScope {
        schritte.removeAll { it.isCompleted }
        schritte += coroutineContext.job
        reihe.withLock { schritt() }
    }

    /** Marke besorgen und in der Datenbank anmelden. Die Erlaubnis holt vorher der PushSchalter. */
    suspend fun anmelden(konto: Pushkonto): Ergebnis = nacheinander { anmeldenJetzt(konto) }

    private suspend fun anmeldenJetzt(konto: Pushkonto): Ergebnis {
        val q = quelle ?: return Ergebnis.fehler(NICHT_EINGERICHTET)
        if (!erlaubt()) return Ergebnis.fehler(OHNE_ERLAUBNIS)
        val marke = neueMarkeHolen(q) ?: return Ergebnis.fehler("Das Gerät hat keine Kennung geliefert.")
        // Vor dem Senden: Fehlt die Antwort, kann die Marke angemeldet sein, und `abmelden` muss sie kennen.
        val vorher = speicher.data.first()
        merken(marke, konto.nutzer)
        val r = konto.anmelden(marke, geraet)
        if (!r.ok && !r.ohneAntwort) merken(vorher[schluessel], vorher[besitzer], vorher[offene])
        return r
    }

    suspend fun abmelden(konto: Pushkonto): Ergebnis = nacheinander { abmeldenJetzt(konto) }

    /**
     * Fuer Sitzung.abmelden: erst das Geraet, laengstens [FRIST], dann die Sitzung; dazwischen kommt niemand an die
     * Reihe. Was noch laeuft, darf kurz ausreden, sonst ueberholte es das Abmelden. Haengt es, bricht es ab.
     */
    suspend fun abmelden(konto: Pushkonto, sitzungBeenden: suspend () -> Unit) {
        withTimeoutOrNull(AUSREDEN) { schritte.toList().joinAll() }
        schritte.forEach { it.cancel() }
        reihe.withLock {
            withTimeoutOrNull(FRIST - AUSREDEN) { abmeldenJetzt(konto) }
            sitzungBeenden()
            // Was inzwischen wartet, traefe sonst das naechste Konto.
            schritte.forEach { it.cancel() }
        }
    }

    /**
     * Bleibt die Marke stehen, bekommt das Geraet weiter die Nachrichten des Vorbesitzers. Sie wird
     * auch bei FCM verworfen: kennt die Datenbank sie noch (kein Netz), meldet FCM sie beim naechsten
     * Versand als tot, und die Function legt sie still.
     */
    private suspend fun abmeldenJetzt(konto: Pushkonto): Ergebnis {
        val marken = gemerkteMarken().ifEmpty { return Ergebnis.erfolg("") }
        speicher.edit { it[besitzer] = NIEMAND }
        // Zugleich: Haengt eine, geht die andere trotzdem hinaus.
        val antworten = coroutineScope { marken.map { async { konto.abmelden(it) } }.awaitAll() }
        val r = antworten.firstOrNull { !it.ok } ?: antworten.first()
        // Vergessen erst, wenn wirklich nichts mehr ankommt. Dafuer reicht eins von beidem.
        if (r.ok) merken(null)
        try {
            if (withTimeoutOrNull(FRIST) { quelle?.verwerfen() } != null) merken(null)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Ohne Netz bleibt sie bei FCM stehen.
        }
        return r
    }

    /** Ist auf diesem Geraet gerade ein Empfang angemeldet - und erlaubt das Geraet ihn noch? `sonst` ohne Antwort. */
    suspend fun istAngemeldet(konto: Pushkonto, sonst: Boolean = false): Boolean = nacheinander {
        quelle != null && erlaubt() && gemerkteMarken().any { konto.aktiv(it) ?: sonst }
    }

    /** War Push an und hat FCM inzwischen eine andere Marke vergeben, wird die neue angemeldet. */
    suspend fun auffrischen(konto: Pushkonto) = nacheinander {
        if (quelle != null && gemerkteMarken().isNotEmpty() && erlaubt()) neueMarkeHolen(quelle)?.let { ersetzen(it, konto) }
    }

    /** Aus onNewToken (PushDienst). */
    suspend fun neueMarke(neu: String, konto: Pushkonto) = nacheinander { ersetzen(neu, konto) }

    /** Nur wenn dieses Konto Push eingeschaltet hat und die Marke wirklich neu ist. */
    private suspend fun ersetzen(neu: String, konto: Pushkonto) {
        val nutzer = konto.nutzer
        val vorher = speicher.data.first()
        val alt = vorher[schluessel] ?: return
        if (neu == alt) return
        val seine = vorher[besitzer]?.let { it == nutzer } ?: (konto.aktiv(alt) == true && konto.nutzer == nutzer)
        if (!seine) return
        merken(alt, nutzer, offen = neu)
        // Bis hier kann schon das naechste Konto angemeldet sein.
        if (konto.nutzer == nutzer && konto.anmelden(neu, geraet).ok) {
            merken(neu, nutzer)
            konto.abmelden(alt)
        }
    }

    // ---- Tippen auf eine Nachricht ------------------------------------------

    /** Aus HauptActivity: `data` der angetippten Nachricht. */
    fun geoeffnet(daten: Map<String, String>) {
        _offenesZiel.value = PushZiel.aus(daten) ?: return
    }

    /** Die Tabs haben das Ziel geoeffnet; jedes nur einmal. */
    fun zielGeoeffnet(ziel: PushZiel) {
        _offenesZiel.compareAndSet(ziel, null)
    }

    companion object {
        /** Laenger wartet niemand auf die Marke von FCM. */
        val FRIST = 15.seconds

        /** So lange wartet das Abmelden der Person auf das, was noch laeuft. */
        private val AUSREDEN = 3.seconds
        private const val NIEMAND = ""
        const val MARKE_SCHLUESSEL = "tcm-push-marke"

        const val OHNE_ERLAUBNIS = "Ohne Erlaubnis des Geräts geht es nicht."
        const val NICHT_EINGERICHTET = "In dieser Version der App sind Mitteilungen noch nicht eingerichtet."
    }
}
