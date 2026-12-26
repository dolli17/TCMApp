/*
 * Zustand und Aktionen des Tabs Plaetze (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Wie PlaetzeModell.swift der iOS-App: laedt den Tag, haelt ihn ueber
 * Realtime aktuell und fuehrt aus, was im Blatt angestossen wird. Klappt eine
 * Aktion, schliesst das Blatt, die Meldung kommt als Snackbar und die
 * betroffene Belegung ist kurz hervorgehoben (U16). Scheitert sie, bleibt das
 * Blatt offen und der Grund der Datenbank steht ueber dem Knopf.
 *
 * Ein ViewModel je Tab-Eintrag: Beim Wechsel zwischen den Tabs bleiben Tag,
 * Ansicht und Plan stehen.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Buchungsart
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.PlatzQuelle
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.Belegung
import de.tcmuckensturm.kern.FreeGap
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TimelineKind
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

const val NICHT_FREI = "Diese Zeit ist nicht mehr frei. Bitte wähle eine andere."

/** Was im Blatt gerade bearbeitet wird. */
sealed interface Fenster {
    val tag: String
    val platzName: String

    /** stunde ist der Anzeigeblock (bei 60 Minuten 17:00-18:00), start die vorgewaehlte Zeit. */
    data class Buchen(
        val platzId: String,
        override val platzName: String,
        override val tag: String,
        val stunde: Int,
        val start: Int,
    ) : Fenster

    data class Bestehend(val belegung: TagesBelegung, override val platzName: String, override val tag: String) : Fenster
}

/** Die ausgewaehlte freie Stelle im Raster: Platz, Beginn und wie lange er frei ist. */
data class Auswahl(val platzId: String, val minute: Int, val bis: Int)

/** Wohin nach einer Aktion der Blick soll: eine bestehende Buchung oder Platz und Beginn einer neuen. */
sealed interface Markierung {
    fun trifft(b: TagesBelegung): Boolean

    data class Buchung(val id: String) : Markierung {
        override fun trifft(b: TagesBelegung) = b.belegungId == id
    }

    data class Stelle(val platzId: String, val beginn: Instant) : Markierung {
        override fun trifft(b: TagesBelegung) = b.platzId == platzId && Zeit.datum(b.beginn) == beginn
    }
}

/**
 * Rueckmeldung nach einer Aktion; `nr` macht zwei gleiche Meldungen hintereinander unterscheidbar. `still`: Der Haken
 * am Knopf hat es schon gezeigt, sie wird nur noch vorgelesen.
 */
data class Hinweis(
    val ok: Boolean,
    val text: String,
    val nr: Long = System.nanoTime(),
    val buchung: Buchungsinfo? = null,
    val still: Boolean = false,
)

data class Buchungsinfo(val titel: String, val zeile: String)

/**
 * @param uhr die Zeit fuer Plan und Blatt; die Bildschirmfotos halten sie fest.
 * @param live Realtime, Minutentakt und Nachladen im Vordergrund - aus in den Bildschirmfotos.
 * @param bereich wo die Aktionen laufen; ohne Angabe der viewModelScope.
 */
class PlaetzeModell(
    val quelle: PlatzQuelle,
    val uhr: () -> Instant = Instant::now,
    val live: Boolean = true,
    private val bereich: CoroutineScope? = null,
) : ViewModel() {
    private val scope: CoroutineScope get() = bereich ?: viewModelScope

    var datum by mutableStateOf(Zeit.berlinDay(uhr()))
        private set
    var auswahl by mutableStateOf<Auswahl?>(null)
    var nurFrei by mutableStateOf(false)

    var plaetze by mutableStateOf<List<AktiverPlatz>>(emptyList())
        private set
    var belegung by mutableStateOf<List<TagesBelegung>>(emptyList())
        private set
    var arten by mutableStateOf<List<Buchungsart>>(emptyList())
        private set
    var blockungsarten by mutableStateOf<List<Buchungsart>>(emptyList())
        private set
    var verzeichnis by mutableStateOf<List<Mitglied>>(emptyList())
        private set
    var kontingent by mutableStateOf(Kontingent.LEER)
        private set
    var einstellungen by mutableStateOf<Buchungsregeln?>(null)
        private set
    var darfPlaetze by mutableStateOf(false)
        private set
    /** Die eigene Person ("Du"). */
    var meineId by mutableStateOf<String?>(null)
        private set

    var fenster by mutableStateOf<Fenster?>(null)
        private set
    var fensterFehler by mutableStateOf<String?>(null)
        private set
    var laedt by mutableStateOf(true)
        private set

    /** Fuer welchen Tag die Daten gerade stehen. */
    var geladenFuer by mutableStateOf<String?>(null)
        private set
    var aktualisiert by mutableStateOf(false)
        private set
    var laeuft by mutableStateOf(false)
        private set
    var meldung by mutableStateOf<Hinweis?>(null)

    /** Plan nicht ladbar: steht oben mit "Erneut versuchen" statt als Snackbar (U3). */
    var ladeFehler by mutableStateOf<String?>(null)
        private set
    var markiert by mutableStateOf<Markierung?>(null)

    private var letztesNachladen: Instant? = null
    private var nachladenWartet = false

    // ---- Einstellungen ----------------------------------------------------------

    val oeffnung get() = Zeit.timeToMinutes(einstellungen?.oeffnung ?: "08:00")
    val schluss get() = Zeit.timeToMinutes(einstellungen?.schluss ?: "21:00")
    val raster get() = einstellungen?.rasterMinuten ?: 30
    val anzeige get() = einstellungen?.anzeigeMinuten ?: 60
    val dauer get() = arten.firstOrNull()?.dauerMinuten ?: 60
    val vorlauf get() = einstellungen?.vorlaufTage ?: 7
    val gastgebuehr get() = einstellungen?.gastgebuehrCent ?: 0
    val heute: String get() = Zeit.berlinDay(uhr())
    val tage: List<String> get() = PlaetzeLogik.tage(heute, vorlauf)

    // ---- Laden ------------------------------------------------------------------

    /**
     * still: ohne Ladekreis nachladen. Das Nachladen durch Realtime oder durch
     * Herunterziehen darf den Inhalt nicht gegen einen Ladekreis tauschen.
     */
    suspend fun laden(tag: String = datum, still: Boolean = false) {
        if (!still) laedt = true
        try {
            coroutineScope {
                val i = async { quelle.ich() }
                val p = async { quelle.plaetze() }
                val e = async { quelle.buchungsregeln() }
                val a = async { quelle.buchungsarten() }
                val ba = async { quelle.blockungsarten() }
                val v = async { quelle.verzeichnis() }
                val b = async { quelle.tagesplan(tag) }
                val k = async { quelle.kontingent() }
                val werte = listOf(p, b, e, a, ba, v, k, i).map { it.await() }
                // Inzwischen auf einen anderen Tag gewechselt: diese Antwort gilt nicht mehr.
                if (tag != datum) return@coroutineScope
                val ich = werte[7] as Ich
                @Suppress("UNCHECKED_CAST")
                run {
                    plaetze = werte[0] as List<AktiverPlatz>
                    belegung = werte[1] as List<TagesBelegung>
                    einstellungen = werte[2] as Buchungsregeln?
                    arten = werte[3] as List<Buchungsart>
                    blockungsarten = werte[4] as List<Buchungsart>
                    verzeichnis = werte[5] as List<Mitglied>
                    kontingent = werte[6] as Kontingent
                }
                darfPlaetze = ich.platzRechte
                meineId = ich.person?.id
                geladenFuer = tag
                ladeFehler = null
                val aktiv = auswahl
                if (aktiv != null && fenster == null && !laeuft && !verfuegbar(aktiv.platzId, aktiv.minute)) {
                    auswahl = null
                    meldung = Hinweis(false, NICHT_FREI)
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (tag == datum) ladeFehler = Meldung.aus(e).text
        }
        if (tag == datum) laedt = false
    }

    /** Herunterziehen laedt nach, ohne den Plan gegen einen Ladekreis zu tauschen. */
    fun vonHand() {
        scope.launch {
            aktualisiert = true
            try {
                laden(still = true)
            } finally {
                aktualisiert = false
            }
        }
    }

    /** Zurueck im Vordergrund: was waehrend des Schlafs passiert ist, hat der Kanal nicht gesehen. */
    fun imVordergrund() {
        scope.launch { laden(still = true) }
    }

    /**
     * Der Plan haelt sich selbst aktuell: Kanal plan-<datum> auf bookings.
     * Eine Serienanlage mit sechzig Terminen loest sechzig Ereignisse in
     * Sekunden aus - hoechstens ein Nachladen pro Sekunde. Endet, wenn der
     * Aufrufer abbricht (Tageswechsel, Bildschirm weg).
     */
    suspend fun beobachte(tag: String) {
        quelle.aenderungen(tag).collect { auffrischen() }
    }

    private fun auffrischen() {
        val warten = PlaetzeLogik.drosselWartezeit(Instant.now(), letztesNachladen)
        if (warten.isZero) {
            letztesNachladen = Instant.now()
            scope.launch { laden(still = true) }
            return
        }
        if (nachladenWartet) return
        nachladenWartet = true
        scope.launch {
            delay(warten.toMillis())
            nachladenWartet = false
            letztesNachladen = Instant.now()
            laden(still = true)
        }
    }

    // ---- Tag ---------------------------------------------------------------------

    fun waehleTag(t: String) {
        if (t == datum) return
        datum = t
        auswahl = null
        laedt = true
    }

    // ---- Blatt oeffnen ----------------------------------------------------------

    fun platz(id: String): AktiverPlatz? = plaetze.firstOrNull { it.id == id }

    fun oeffnebar(b: TagesBelegung): Boolean = PlaetzeLogik.oeffnebar(b, darfPlaetze)

    val kontingentAus: Boolean get() = PlaetzeLogik.kontingentAus(kontingent)

    private fun verfuegbar(id: String, minute: Int): Boolean =
        geladenFuer == datum && platz(id) != null && minute >= oeffnung && (minute - oeffnung) % maxOf(raster, 1) == 0 &&
            Belegung.canStartAt(datum, id, minute, dauer, schluss, belegung, vorlauf, uhr())

    fun wunschOeffnen(wunsch: Platzwunsch) {
        auswahl = null
        nurFrei = false
        if (ladeFehler != null) return
        wunsch.sperreId?.let { id ->
            val b = belegung.firstOrNull { it.belegungId == id }
            if (wunsch.tag != datum || b == null || Startseite.occupancyKind(b) != TimelineKind.GESPERRT ||
                !oeffnebar(b) || platz(b.platzId) == null) {
                meldung = Hinweis(false, "Diese Sperre ist nicht mehr verfügbar.")
                return
            }
            meldung = null
            oeffne(b)
            return
        }
        val id = wunsch.platzId ?: return
        val minute = wunsch.minute ?: return
        val p = platz(id)
        if (wunsch.tag != datum || p == null || !verfuegbar(id, minute)) {
            nurFrei = true
            meldung = Hinweis(false, NICHT_FREI)
            return
        }
        meldung = null
        buchenAuf(p, minute)
    }

    fun freieZeiten(jetzt: Instant): Map<Int, List<FreeGap>> {
        if (kontingentAus) return emptyMap()
        val luecken = plaetze.flatMap { p ->
            Platzplan.freeGaps(datum, p.id, oeffnung, schluss, raster, dauer, belegung, vorlauf, jetzt)
        }
        return (oeffnung until schluss step maxOf(1, raster)).associateWith { minute ->
            luecken.filter { it.from <= minute && minute + dauer <= it.until }
        }.filterValues { it.isNotEmpty() }
    }

    fun startzeiten(blatt: Fenster.Buchen, dauer: Int, jetzt: Instant) = PlaetzeLogik.startzeiten(
        blatt.tag, blatt.platzId, blatt.stunde, anzeige, raster, dauer, schluss, belegung, vorlauf, jetzt,
    )

    fun buchenAuf(platz: AktiverPlatz, minute: Int) {
        if (kontingentAus) {
            meldung = Hinweis(ok = false, text = PlaetzeLogik.KONTINGENT_AUS_TEXT)
            return
        }
        if (!verfuegbar(platz.id, minute)) {
            auswahl = null
            meldung = Hinweis(false, NICHT_FREI)
            return
        }
        val stunde = PlaetzeLogik.stunde(minute, oeffnung, anzeige)
        fensterFehler = null
        fenster = Fenster.Buchen(
            platzId = platz.id,
            platzName = platz.name ?: "",
            tag = datum,
            stunde = stunde,
            start = minute,
        )
    }

    fun oeffne(b: TagesBelegung) {
        if (!oeffnebar(b)) return
        val platz = platz(b.platzId) ?: return
        fensterFehler = null
        fenster = Fenster.Bestehend(b, platz.name ?: "", datum)
    }

    /**
     * Aus "Deine Termine": laedt den Tag des Spiels und oeffnet darauf die
     * Buchung als Karte (oeffneKarte in SpieleBildschirm.swift).
     */
    fun oeffneBuchung(bookingId: String, startsAt: String) {
        val beginn = Zeit.datum(startsAt) ?: return
        scope.launch {
            waehleTag(Zeit.berlinDay(beginn))
            laden()
            val b = belegung.firstOrNull { it.belegungId == bookingId }
            if (b != null && oeffnebar(b)) {
                oeffne(b)
            } else {
                meldung = Hinweis(ok = false, text = ladeFehler ?: "Das Spiel konnte nicht geöffnet werden.")
            }
        }
    }

    fun schliesseFenster() {
        fenster = null
        fensterFehler = null
    }

    // ---- Aktionen -----------------------------------------------------------------

    /** Fuehrt eine schreibende Aktion aus; danach Snackbar und Markierung oder der Fehler im Blatt. */
    private fun aktion(ziel: Markierung? = null, buchung: Buchungsinfo? = null, arbeit: suspend () -> PlatzErgebnis) {
        if (laeuft) return
        scope.launch { ergebnis(mitLauf(arbeit), ziel, buchung) }
    }

    private suspend fun mitLauf(arbeit: suspend () -> PlatzErgebnis): PlatzErgebnis {
        laeuft = true
        try {
            return arbeit()
        } finally {
            laeuft = false
        }
    }

    private suspend fun ergebnis(r: PlatzErgebnis, ziel: Markierung? = null, buchung: Buchungsinfo? = null) {
        if (r.ok) {
            if (buchung != null) nurFrei = false
            meldung = Hinweis(ok = true, text = r.meldung, buchung = buchung)
            markiert = ziel
            fenster = null
            auswahl = null
            fensterFehler = null
            laden(still = true)
        } else {
            fensterFehler = r.meldung
        }
    }

    /** Der Zeitpunkt wird in Europe/Berlin gebildet, nicht in der Zeitzone des Telefons. */
    fun buchen(
        courtId: String,
        tag: String,
        start: Int,
        typ: String,
        mitglieder: List<String>,
        gaeste: List<String>,
        sucht: Boolean,
        filter: Suchfilter = Suchfilter.OFFEN,
    ) {
        val beginn = Zeit.berlinTime(tag, start)
        val dauer = arten.firstOrNull { it.schluessel == typ }?.dauerMinuten ?: 60
        val name = platz(courtId)?.name?.trim()?.ifEmpty { null } ?: "Der Platz"
        val info = Buchungsinfo(
            "$name ist gebucht",
            "${PlaetzeLogik.tagText(tag)} · ${Zeit.minutesToTime(start)} – ${Zeit.minutesToTime(start + dauer)}",
        )
        aktion(Markierung.Stelle(courtId, beginn), info) {
            quelle.bucheplatz(courtId, beginn, typ, mitglieder, gaeste, sucht, filter)
        }
    }

    fun speichern(id: String, mitglieder: List<String>, gaeste: List<String>) =
        aktion(Markierung.Buchung(id)) { quelle.aendereMitspieler(id, mitglieder, gaeste) }

    fun stornieren(id: String, grund: String) = aktion { quelle.storniereBuchung(id, grund) }

    /** Als Mitspieler austragen - das storniert die ganze Buchung. */
    fun austragen(id: String) = aktion { quelle.verlasseBuchung(id) }

    fun terminAbsagen(id: String, grund: String) = aktion { quelle.sageSerienterminAb(id, grund) }

    fun sperreAufheben(id: String) = aktion { quelle.hebeSperreAuf(id) }

    /** Suche an/aus oder - mit nurFilter - nur den Filter einer laufenden Suche aendern. */
    fun ausschreiben(id: String, gesucht: Boolean, filter: Suchfilter = Suchfilter.OFFEN, nurFilter: Boolean = false) =
        aktion(Markierung.Buchung(id)) { quelle.sucheMitspieler(id, gesucht, filter, nurFilter) }

    fun beitreten(id: String) = aktion(Markierung.Buchung(id)) { quelle.spieleMit(id) }

    fun umsetzen(id: String, courtId: String, tag: String, minute: Int, grund: String) =
        aktion(Markierung.Buchung(id)) { quelle.setzeUm(id, courtId, tag, minute, grund) }

    /**
     * Sperren. Liegen Buchungen im Weg, kommt deren Zahl ueber `kollision`
     * zurueck und das Blatt fragt selbst nach ("1 Buchung verdraengen") - sonst null.
     */
    fun sperren(
        courtId: String,
        tag: String,
        von: Int,
        bis: Int,
        typ: String,
        grund: String,
        verdraengen: Boolean,
        kollision: (Int?) -> Unit,
    ) {
        if (laeuft) return
        val beginn = Zeit.berlinTime(tag, von)
        scope.launch {
            val r = mitLauf {
                quelle.sperre(courtId, beginn, Zeit.berlinTime(tag, bis), typ, grund, verdraengen)
            }
            kollision(kollisionOderErgebnis(r, Markierung.Stelle(courtId, beginn)))
        }
    }

    fun sperreAendern(
        id: String,
        platzIds: List<String>,
        tag: String,
        von: Int,
        bis: Int,
        typ: String,
        grund: String,
        verdraengen: Boolean,
        kollision: (Int?) -> Unit,
    ) {
        if (laeuft) return
        scope.launch {
            val r = mitLauf {
                quelle.aendereSperre(
                    id, platzIds, Zeit.berlinTime(tag, von), Zeit.berlinTime(tag, bis), typ, grund, verdraengen,
                )
            }
            kollision(kollisionOderErgebnis(r, Markierung.Buchung(id)))
        }
    }

    private suspend fun kollisionOderErgebnis(r: PlatzErgebnis, ziel: Markierung): Int? {
        val n = r.kollisionen
        if (n != null && !r.ok) {
            fensterFehler = null
            return n
        }
        ergebnis(r, ziel)
        return null
    }

    /** Belegung eines anderen Tages, fuer das Umsetzen dorthin. */
    suspend fun tagesplan(tag: String): List<TagesBelegung> = quelle.tagesplan(tag)
}
