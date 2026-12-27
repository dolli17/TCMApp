/*
 * Zustand des Tabs Verwaltung (VerwaltungModell in VerwaltungBildschirm.swift)
 *
 * Laedt Plaetze, Serien, Arten und den Zustand von jetzt auf einmal, merkt
 * sich Segment und offenes Blatt. Klappt eine Aktion im Blatt, laedt die Seite
 * neu, das Blatt schliesst nach dem Haken und die Meldung mit den Zahlen steht
 * unter dem gelben Knopf. Ein ViewModel je Tab-Eintrag: Beim Wechsel zwischen
 * den Tabs bleibt alles stehen.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.VerwaltungsQuelle
import de.tcmuckensturm.app.daten.VerwaltungsStand
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

enum class VerwaltungAnsicht(val label: String) {
    PLAETZE("Plätze"),
    SERIEN("Serien"),

    /** Nur mit vollen Rechten (TCM-134). */
    MITGLIEDER("Mitglieder"),
    ;

    companion object {
        /** Die Segmente, die jemand sieht: "Mitglieder" nur mit vollen Rechten. */
        fun fuer(volleRechte: Boolean): List<VerwaltungAnsicht> = if (volleRechte) entries else listOf(PLAETZE, SERIEN)
    }
}

sealed interface VerwaltungBlatt {
    data object Sperren : VerwaltungBlatt

    data object SerieAnlegen : VerwaltungBlatt

    data class SerieAendern(val serie: Serie) : VerwaltungBlatt
}

/**
 * @param uhr die Zeit fuer den Zustand "jetzt" und den Tag von heute.
 * @param bereich wo das Nachladen laeuft; ohne Angabe der viewModelScope.
 */
class VerwaltungModell(
    val quelle: VerwaltungsQuelle,
    private val uhr: () -> Instant = Instant::now,
    private val bereich: CoroutineScope? = null,
) : ViewModel() {
    private val scope: CoroutineScope get() = bereich ?: viewModelScope

    var ansicht by mutableStateOf(VerwaltungAnsicht.PLAETZE)
        private set
    var stand by mutableStateOf<VerwaltungsStand?>(null)
        private set
    var laedt by mutableStateOf(true)
        private set

    /** Ziehen zum Aktualisieren oder "Erneut versuchen" laeuft. */
    var aktualisiert by mutableStateOf(false)
        private set
    var fehler by mutableStateOf<String?>(null)
        private set
    var blatt by mutableStateOf<VerwaltungBlatt?>(null)

    /** Ergebnis der letzten Aktion, steht unter dem gelben Knopf. */
    var meldung by mutableStateOf<PlatzErgebnis?>(null)
        private set

    /** null, solange ich() nicht geantwortet hat - dann fehlen Avatar und Web-Hinweis. */
    var ich by mutableStateOf<Ich?>(null)
        private set

    val jetzt: Instant get() = uhr()

    /** Ein anderes Segment nimmt die alte Meldung mit. */
    fun waehle(neu: VerwaltungAnsicht) {
        if (neu != ansicht) meldung = null
        ansicht = neu
    }

    /** Seit diesem Stand hat ein Blatt etwas geaendert, und der neue ist noch nicht da. */
    var veraltet by mutableStateOf(false)
        private set

    /** Nur die Antwort auf das juengste Laden zaehlt: Nach einer Aktion ist noch ein aelteres unterwegs. */
    private var ladeNummer = 0
    private val geladen = MutableStateFlow(0)

    suspend fun laden(nachladen: Boolean = false) {
        val nr = ++ladeNummer
        if (nachladen) aktualisiert = true
        try {
            val neu = quelle.laden(uhr())
            if (nr != ladeNummer) return
            stand = neu
            veraltet = false
            fehler = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nr != ladeNummer) return
            fehler = Meldung.aus(e).text
        }
        laedt = false
        aktualisiert = false
        geladen.value = nr
    }

    /** Laedt neu und wartet, bis dieser Stand oder ein juengerer da ist. Null, wenn das nicht ging. */
    private suspend fun neuerStand(): VerwaltungsStand? {
        val ab = ladeNummer + 1
        scope.launch { laden() }
        geladen.first { it >= ab }
        return stand.takeIf { fehler == null }
    }

    /**
     * Darf ein frueheres Ende der Serie zurueckkommen? Nur, solange eines aus `eigene` gilt: Sonst hat sie inzwischen
     * jemand anderes beendet, und ihre abgesagten Termine entstuenden neu. Null heisst ja. `offen`: Einem Versuch davor
     * fehlt noch die Antwort.
     */
    suspend fun fremdesEnde(id: String, eigene: Set<String>, offen: Boolean): PlatzErgebnis? {
        val jetzt = neuerStand() ?: return PlatzErgebnis(ok = false, meldung = fehler.orEmpty(), ohneAntwort = offen)
        val ende = VerwaltungLogik.isoZuDeutsch(jetzt.serien.firstOrNull { it.id == id }?.gueltigBis)
        return if (ende in eigene) null else PlatzErgebnis(ok = false, meldung = VerwaltungLogik.SERIE_ANDERES_ENDE)
    }

    /**
     * Fragt ich() neu. Ein Fehler laesst das bekannte ich stehen (sonst
     * verschwaende das Segment "Mitglieder" bei jedem Funkloch); nur eine
     * Ablehnung (42501) nimmt es weg.
     */
    suspend fun ladeIch() {
        try {
            ich = quelle.ich()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (Meldung.aus(e).code == "42501") ich = null
        }
        // Ohne volle Rechte gibt es das Segment nicht mehr.
        if (ansicht == VerwaltungAnsicht.MITGLIEDER && ich?.volleRechte != true) ansicht = VerwaltungAnsicht.PLAETZE
    }

    /** Nur die Rechte neu fragen (Ziehen im Segment "Mitglieder"). */
    fun ichNeu() {
        scope.launch { ladeIch() }
    }

    /** Ziehen oder "Erneut versuchen": auch die Rechte neu fragen. */
    fun vonHand() {
        scope.launch { ladeIch() }
        scope.launch { laden(nachladen = true) }
    }

    /** Still, etwa beim Zurueckkehren aus dem Hintergrund; auch die Rechte neu fragen. */
    fun still() {
        scope.launch { ladeIch() }
        scope.launch { laden() }
    }

    /**
     * Wie eine Aktion aus einem Blatt am Knopf ausgeht. `vielleicht` steht dort, wenn die Antwort fehlt; liegen noch
     * Buchungen im Weg, fragt das Blatt (`kollision`). Geladen wird gleich, nicht erst nach dem Haken.
     */
    fun ausgang(e: PlatzErgebnis, vielleicht: String, kollision: (Int) -> Unit = {}): Knopfstand {
        // Was vom Versuch davor noch dasteht, gilt diesem nicht.
        meldung = null
        if (e.ok || e.ohneAntwort) {
            veraltet = true
            still()
        }
        return when {
            e.ok -> Knopfstand.Geschafft(e.meldung)
            e.ohneAntwort -> Knopfstand.Gescheitert(Knopffehler(MitgliederLogik.ohneAntwort(vielleicht), ohneAntwort = true))
            e.kollisionen != null -> {
                kollision(e.kollisionen)
                Knopfstand.Ruhe
            }
            else -> Knopfstand.Gescheitert(Knopffehler(e.meldung))
        }
    }

    /** Der Erfolg aus einem Blatt. Er sagt mehr als der Haken (wie viele Plaetze, wer verdraengt ist) und steht deshalb immer da. */
    fun melden(text: String) {
        meldung = PlatzErgebnis(ok = true, meldung = text)
    }
}
