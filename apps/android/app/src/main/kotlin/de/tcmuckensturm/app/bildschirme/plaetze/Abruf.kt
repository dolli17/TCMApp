package de.tcmuckensturm.app.bildschirme.plaetze

import java.time.Duration
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * Eine Frage an den Server und ihre letzte Antwort, nur im Arbeitsspeicher. Weiss, ob die Antwort noch gilt, und fragt
 * nicht doppelt.
 *
 * @param bereich gehoert dem Modell: Ein Tageswechsel bricht nichts ab, mit dem Konto endet alles.
 * @param fertig nach jeder Antwort, auch einem Fehler.
 */
internal class Abruf<T : Any>(
    private val bereich: () -> CoroutineScope,
    private val uhr: () -> Instant,
    private val frage: suspend () -> T,
    private val fertig: () -> Unit,
) {
    /** Die letzte Antwort, auch wenn sie nicht mehr gilt. */
    var stand: T? = null
        private set

    /** Woran die letzte Frage scheiterte. Was aeltere Fragen ergeben, aendert daran nichts. */
    var fehler: Exception? = null
        private set

    /** Die Nummer der Frage, zu der `stand` gehoert. */
    var beantwortet = 0
        private set

    /** Die Nummer der letzten Frage. */
    var gefragt = 0
        private set

    /** Antworten auf Fragen davor reichen nicht mehr. */
    private var gueltigAb = 1
    private var gefragtUm: Instant? = null
    private var unterwegs: Job? = null

    val gilt: Boolean get() = beantwortet >= gueltigAb

    val laeuft: Boolean get() = unterwegs?.isActive == true

    /** Seither kann sich etwas geaendert haben: Auch was gerade unterwegs ist, reicht nicht. */
    fun veraltet() {
        gueltigAb = gefragt + 1
    }

    /** Gilt laengstens so lange. Eine Antwort, die noch unterwegs ist, reicht. */
    fun altern(hoechstens: Duration) {
        val seit = gefragtUm ?: return
        if (!laeuft && Duration.between(seit, uhr()) !in Duration.ZERO..hoechstens) veraltet()
    }

    fun neuerVersuch() {
        fehler = null
    }

    /** Fragt, wenn nichts Gueltiges da oder unterwegs ist. null: Es ist nichts zu tun. */
    fun holen(): Job? {
        if (gilt) return null
        unterwegs?.let { if (it.isActive && gefragt >= gueltigAb) return it }
        val nr = ++gefragt
        gefragtUm = uhr()
        return bereich().launch {
            try {
                val neu = frage()
                // Eine aeltere Antwort, die spaeter kommt, zeigt nicht wieder den alten Stand.
                if (nr > beantwortet) {
                    beantwortet = nr
                    stand = neu
                }
                if (nr == gefragt) fehler = null
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (nr == gefragt) fehler = e
            }
            fertig()
        }.also { unterwegs = it }
    }

    suspend fun abwarten() {
        unterwegs?.join()
    }
}
