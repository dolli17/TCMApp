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
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.job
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

    private suspend fun neueMarkeHolen(q: Markenquelle): String? =
        versuchen { withTimeoutOrNull(FRIST) { q.marke() }?.takeIf { it.isNotBlank() } }

    /** Was scheitern darf, ohne etwas aufzuhalten: FCM ohne Netz, ein voller Speicher. */
    private suspend fun <T> versuchen(arbeit: suspend () -> T): T? = try {
        arbeit()
    } catch (e: Exception) {
        // Nur das eigene Ende bricht ab: Google beendet seine Auftraege auch von sich aus.
        currentCoroutineContext().ensureActive()
        null
    }

    // ---- An- und Abmelden ---------------------------------------------------

    /**
     * Einer nach dem anderen, wie in iOS: Zugleich unterwegs gaelte, was zuletzt beim Server ankommt, nicht was
     * zuletzt gewollt war. Wer nur fragt oder beim Auffrischen auf FCM wartet, stellt sich nicht an.
     */
    private class Reihe {
        val sperre = Mutex()

        /** Was laeuft oder wartet; Fertiges faellt beim naechsten Schritt heraus. */
        val schritte: MutableSet<Job> = ConcurrentHashMap.newKeySet()
    }

    @Volatile private var reihe = Reihe()

    /** Geht gerade eine Anmeldung zum Server? */
    private val unterwegs = MutableStateFlow(false)

    private suspend fun <T> nacheinander(schritt: suspend () -> T): T = coroutineScope {
        val meine = reihe
        meine.schritte.removeAll { it.isCompleted }
        meine.schritte += coroutineContext.job
        meine.sperre.withLock { schritt() }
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
        return senden(marke, konto, vorher)
    }

    /** Nach einer Absage gilt, was `vorher` gemerkt war. */
    private suspend fun senden(marke: String, konto: Pushkonto, vorher: Preferences): Ergebnis = try {
        unterwegs.value = true
        konto.anmelden(marke, geraet).also {
            if (!it.ok && !it.ohneAntwort) merken(vorher[schluessel], vorher[besitzer], vorher[offene])
        }
    } finally {
        unterwegs.value = false
    }

    suspend fun abmelden(konto: Pushkonto): Ergebnis = nacheinander { abmeldenJetzt(konto) }

    /**
     * Fuer Sitzung.abmelden: erst das Geraet, laengstens [FRIST], dann die Sitzung. Was davor kam, bricht sofort ab.
     * Nur eine Anmeldung, die schon unterwegs ist, darf kurz ausreden: Sie ueberholte sonst das Abmelden. Was danach
     * kommt, wartet in einer neuen Reihe. So haelt auch ein Schritt, der sich nicht abbrechen laesst, niemanden auf.
     */
    suspend fun abmelden(konto: Pushkonto, sitzungBeenden: suspend () -> Unit) {
        val vorher = reihe
        val meine = Reihe().also { reihe = it }
        meine.sperre.withLock {
            versuchen {
                withTimeoutOrNull(FRIST) {
                    withTimeoutOrNull(AUSREDEN) { unterwegs.first { !it } }
                    vorher.schritte.forEach { it.cancel() }
                    abmeldenJetzt(konto)
                }
            }
            sitzungBeenden()
            // Was inzwischen wartet, traefe sonst das naechste Konto.
            meine.schritte.forEach { it.cancel() }
        }
    }

    /**
     * Bleibt die Marke stehen, bekommt das Geraet weiter die Nachrichten des Vorbesitzers. Sie wird
     * auch bei FCM verworfen: kennt die Datenbank sie noch (kein Netz), meldet FCM sie beim naechsten
     * Versand als tot, und die Function legt sie still.
     */
    private suspend fun abmeldenJetzt(konto: Pushkonto): Ergebnis {
        val marken = gemerkteMarken().ifEmpty { return Ergebnis.erfolg("") }
        // Zugleich: Haengt eine, geht die andere trotzdem hinaus.
        val antworten = coroutineScope { marken.map { async { konto.abmelden(it) } }.awaitAll() }
        val r = antworten.firstOrNull { !it.ok } ?: antworten.first()
        // Vergessen erst, wenn wirklich nichts mehr ankommt. Dafuer reicht eins von beidem.
        versuchen { if (r.ok) merken(null) else speicher.edit { it[besitzer] = NIEMAND } }
        versuchen { if (withTimeoutOrNull(FRIST) { quelle?.verwerfen() } != null) merken(null) }
        return r
    }

    /** Ist auf diesem Geraet gerade ein Empfang angemeldet - und erlaubt das Geraet ihn noch? `sonst` ohne Antwort. */
    suspend fun istAngemeldet(konto: Pushkonto, sonst: Boolean = false): Boolean {
        if (quelle == null || !erlaubt()) return false
        val marken = gemerkteMarken()
        val stand = marken.any { konto.aktiv(it) ?: sonst }
        // Kam waehrend der Frage eine andere Marke, sagt die Antwort nichts mehr.
        return if (marken == gemerkteMarken()) stand else istAngemeldet(konto, sonst)
    }

    /** War Push an und hat FCM inzwischen eine andere Marke vergeben, wird die neue angemeldet. */
    suspend fun auffrischen(konto: Pushkonto) {
        if (quelle == null || !erlaubt()) return
        val vorher = gemerkteMarken().ifEmpty { return }
        val neu = neueMarkeHolen(quelle) ?: return
        // Hat inzwischen jemand umgeschaltet, ist diese Marke ueberholt.
        nacheinander { if (vorher == gemerkteMarken()) ersetzen(neu, konto) }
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
        if (konto.nutzer == nutzer && senden(neu, konto, vorher).ok) {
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

        /** So lange wartet das Abmelden der Person auf eine Anmeldung des Geraets, die schon unterwegs ist. */
        private val AUSREDEN = 3.seconds
        private const val NIEMAND = ""
        const val MARKE_SCHLUESSEL = "tcm-push-marke"

        const val OHNE_ERLAUBNIS = "Ohne Erlaubnis des Geräts geht es nicht."
        const val NICHT_EINGERICHTET = "In dieser Version der App sind Mitteilungen noch nicht eingerichtet."
    }
}
