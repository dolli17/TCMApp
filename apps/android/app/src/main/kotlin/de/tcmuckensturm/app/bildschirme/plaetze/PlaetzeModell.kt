/*
 * Zustand und Aktionen des Tabs Plaetze (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Wie PlaetzeModell.swift der iOS-App: laedt den Tag, haelt ihn ueber
 * Realtime aktuell und fuehrt aus, was im Blatt angestossen wird. Klappt eine
 * Aktion, zeigt der Knopf den Haken, das Blatt schliesst, und die betroffene
 * Belegung ist kurz hervorgehoben (U16). Scheitert sie, bleibt das Blatt offen
 * und der Grund der Datenbank steht am Knopf. Fehlt die Antwort, zaehlt, was im
 * neu geladenen Plan steht.
 *
 * Ein ViewModel je Tab-Eintrag: Beim Wechsel zwischen den Tabs bleiben Tag,
 * Ansicht und Plan stehen.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.verwaltung.MitgliederLogik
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
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

const val NICHT_FREI = "Diese Zeit ist nicht mehr frei. Bitte wähle eine andere."

/** So lange darf es dauern, ohne Antwort im Plan nachzusehen, ob es geklappt hat. In Millisekunden. */
internal const val NACHSEHEN = 5_000L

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
    var laedt by mutableStateOf(true)
        private set

    /** Fuer welchen Tag die Daten gerade stehen. */
    var geladenFuer by mutableStateOf<String?>(null)
        private set
    var aktualisiert by mutableStateOf(false)
        private set
    var meldung by mutableStateOf<Hinweis?>(null)

    /** Plan nicht ladbar: steht oben mit "Erneut versuchen" statt als Snackbar (U3). */
    var ladeFehler by mutableStateOf<String?>(null)
        private set
    var markiert by mutableStateOf<Markierung?>(null)

    /** Zaehlt, was hier vielleicht etwas geaendert hat: Die Spiele laden danach auch neu. */
    var geschrieben by mutableIntStateOf(0)
        private set

    /** Welches Laden gerade zu sehen ist: Eine aeltere Antwort, die spaeter kommt, zeigt nicht wieder den alten Stand. */
    private var angefragt = 0
    private var gezeigt = 0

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
        val nr = ++angefragt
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
                if (tag != datum || nr < gezeigt) return@coroutineScope
                gezeigt = nr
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
                if (aktiv != null && fenster == null && !verfuegbar(aktiv.platzId, aktiv.minute)) {
                    auswahl = null
                    meldung = Hinweis(false, NICHT_FREI)
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (tag == datum && nr > gezeigt) ladeFehler = Meldung.aus(e).text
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
        fenster = Fenster.Bestehend(b, platz.name ?: "", datum)
    }

    private var oeffnet: Job? = null

    /**
     * Aus "Deine Termine": laedt den Tag des Spiels und oeffnet darauf die
     * Buchung als Karte (oeffneKarte in SpieleBildschirm.swift). Es gilt der letzte Tipp: Ein spaeterer Treffer
     * naehme dem offenen Blatt seinen Vorgang.
     */
    fun oeffneBuchung(bookingId: String, startsAt: String) {
        val beginn = Zeit.datum(startsAt) ?: return
        oeffnet?.cancel()
        oeffnet = scope.launch {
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
    }

    // ---- Aktionen -----------------------------------------------------------------

    /** Der Erfolg aus dem Blatt. Hat man den Haken gesehen, wird er nur noch vorgelesen. */
    fun melden(text: String, gesehen: Boolean) {
        meldung = Hinweis(ok = true, text = text, still = gesehen)
    }

    /** Gleich nach dem Schreiben, nicht erst nach dem Haken. */
    private fun nachladen() {
        geschrieben++
        scope.launch { laden(still = true) }
    }

    private fun geschafft(text: String, ziel: Markierung?, zeigen: Boolean = false): Knopfstand {
        nachladen()
        return Knopfstand.Geschafft(text, danach = {
            if (zeigen) melden(text, gesehen = false)
            markiert = ziel
            auswahl = null
        })
    }

    /** Ob `steht` auf den frisch geladenen Plan zutrifft. Laedt er nicht, ist nichts bewiesen. */
    private suspend fun imPlan(tag: String, steht: (List<TagesBelegung>) -> Boolean): Boolean = try {
        withTimeoutOrNull(NACHSEHEN) { quelle.tagesplan(tag) }?.let(steht) == true
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        false
    }

    /**
     * Was aus einer Aktion im Blatt wird. `steht` sagt, woran man im Plan sieht, dass sie doch geklappt hat, auch nach
     * einem Nein: Vielleicht gilt es nur, weil der Versuch davor ohne Antwort ankam. Sonst nennt `vielleicht`, was
     * zuerst zu pruefen ist.
     */
    private suspend fun ausgang(
        r: PlatzErgebnis,
        vielleicht: String,
        ziel: Markierung? = null,
        tag: String = fenster?.tag ?: datum,
        kollision: (Int) -> Unit = {},
        steht: ((List<TagesBelegung>) -> Boolean)? = null,
    ): Knopfstand = when {
        r.ok -> geschafft(r.meldung, ziel, r.zeigen)
        steht != null && imPlan(tag, steht) -> geschafft(r.erfolg ?: r.meldung, ziel)
        r.ohneAntwort -> offen(vielleicht)
        r.kollisionen != null -> {
            kollision(r.kollisionen)
            Knopfstand.Umbenannt
        }
        else -> Knopfstand.Gescheitert(Knopffehler(r.meldung))
    }

    private fun offen(vielleicht: String): Knopfstand {
        // Sonst hiesse es nach dem Schliessen "nicht mehr frei", obwohl dort vielleicht die eigene Buchung steht.
        auswahl = null
        nachladen()
        return Knopfstand.Gescheitert(Knopffehler(MitgliederLogik.ohneAntwort(vielleicht), ohneAntwort = true))
    }

    /** Zweimal gespeichert gilt derselbe Stand: Ohne Antwort laedt der Knopf zum Wiederholen ein. */
    private fun gespeichert(r: PlatzErgebnis, id: String): Knopfstand {
        if (r.ok) return geschafft(r.meldung, Markierung.Buchung(id))
        if (r.ohneAntwort) nachladen()
        return Knopfstand.Gescheitert(Knopffehler(r.meldung, erneut = r.ohneAntwort, ohneAntwort = r.ohneAntwort))
    }

    /**
     * Der Zeitpunkt wird in Europe/Berlin gebildet, nicht in der Zeitzone des Telefons. Gebucht hat eine eigene
     * Bestaetigung mit Platz und Zeit; sie kommt sofort und ohne Haken.
     */
    suspend fun buchen(
        courtId: String,
        tag: String,
        start: Int,
        typ: String,
        mitglieder: List<String>,
        gaeste: List<String>,
        sucht: Boolean,
        filter: Suchfilter = Suchfilter.OFFEN,
    ): Knopfstand {
        val beginn = Zeit.berlinTime(tag, start)
        val stelle = Markierung.Stelle(courtId, beginn)
        val dauer = arten.firstOrNull { it.schluessel == typ }?.dauerMinuten ?: 60
        val name = platz(courtId)?.name?.trim()?.ifEmpty { null } ?: "Der Platz"
        val r = quelle.bucheplatz(courtId, beginn, typ, mitglieder, gaeste, sucht, filter)
        // Auch nach einem Nein: "bereits belegt" heisst vielleicht, dass der Versuch davor ohne Antwort geklappt hat.
        // Aber nur, wenn dort steht, was das Blatt zeigt, nicht noch die Mitspieler von davor.
        if (!r.ok && !imPlan(tag) { plan ->
                plan.any {
                    stelle.trifft(it) && it.istEigene == true && it.artSchluessel == typ &&
                        it.spielerIds.orEmpty().toSet() == mitglieder.toSet() && it.gaeste.orEmpty().size == gaeste.size &&
                        (it.suchtMitspieler == true) == sucht && it.suchfilter == filter
                }
            }
        ) {
            return if (r.ohneAntwort) offen("Der Platz ist vielleicht schon gebucht.") else Knopfstand.Gescheitert(Knopffehler(r.meldung))
        }
        nurFrei = false
        meldung = Hinweis(
            ok = true,
            text = "Platz gebucht.",
            buchung = Buchungsinfo(
                "$name ist gebucht",
                "${PlaetzeLogik.tagText(tag)} · ${Zeit.minutesToTime(start)} – ${Zeit.minutesToTime(start + dauer)}",
            ),
        )
        markiert = stelle
        auswahl = null
        nachladen()
        return Knopfstand.Erfolg
    }

    suspend fun speichern(id: String, mitglieder: List<String>, gaeste: List<String>): Knopfstand =
        gespeichert(quelle.aendereMitspieler(id, mitglieder, gaeste), id)

    /** Die Suche starten oder - mit nurFilter - nur den Filter einer laufenden Suche aendern. */
    suspend fun sucheSpeichern(id: String, filter: Suchfilter, nurFilter: Boolean): Knopfstand =
        gespeichert(quelle.sucheMitspieler(id, true, filter, nurFilter), id)

    /** Ein Schalter, kein Knopf: Ohne Haken schliesst das Blatt gleich, und die Leiste sagt es. */
    suspend fun sucheBeenden(id: String): Knopfstand {
        val ausgang = gespeichert(quelle.sucheMitspieler(id, false, Suchfilter.OFFEN, false), id)
        if (ausgang !is Knopfstand.Geschafft) return ausgang
        melden(ausgang.text, gesehen = false)
        ausgang.danach()
        return Knopfstand.Erfolg
    }

    suspend fun beitreten(id: String): Knopfstand =
        ausgang(quelle.spieleMit(id), "Du bist vielleicht schon eingetragen.", Markierung.Buchung(id)) { plan ->
            plan.any { it.belegungId == id && it.binDabei == true }
        }

    // Beim Absagen beweist der Plan nichts: Fehlt die Buchung dort, liegt sie vielleicht nur an einem anderen Tag.

    suspend fun stornieren(id: String, grund: String): Knopfstand =
        ausgang(quelle.storniereBuchung(id, grund), "Die Buchung ist vielleicht schon storniert.")

    /** Als Mitspieler austragen - das storniert die ganze Buchung. */
    suspend fun austragen(id: String): Knopfstand =
        ausgang(quelle.verlasseBuchung(id), "Die Buchung ist vielleicht schon storniert.")

    suspend fun terminAbsagen(id: String, grund: String): Knopfstand =
        ausgang(quelle.sageSerienterminAb(id, grund), "Der Termin ist vielleicht schon abgesagt.")

    suspend fun sperreAufheben(id: String): Knopfstand =
        ausgang(quelle.hebeSperreAuf(id), "Die Sperrung ist vielleicht schon aufgehoben.")

    suspend fun umsetzen(id: String, courtId: String, tag: String, minute: Int, grund: String): Knopfstand {
        val dort = Markierung.Stelle(courtId, Zeit.berlinTime(tag, minute))
        return ausgang(
            quelle.setzeUm(id, courtId, tag, minute, grund), "Die Buchung ist vielleicht schon umgesetzt.", Markierung.Buchung(id), tag,
        ) { plan -> plan.any { it.belegungId == id && dort.trifft(it) } }
    }

    /**
     * Sperren. Liegen Buchungen im Weg, kommt deren Zahl ueber `kollision`
     * zurueck, und der Knopf fragt nach ("1 Buchung verdraengen"). So heisst er dann, bis man zurueckgeht.
     */
    suspend fun sperren(
        courtId: String,
        tag: String,
        von: Int,
        bis: Int,
        typ: String,
        grund: String,
        verdraengen: Boolean,
        kollision: (Int) -> Unit,
    ): Knopfstand {
        val stelle = Markierung.Stelle(courtId, Zeit.berlinTime(tag, von))
        val ende = Zeit.berlinTime(tag, bis)
        val r = quelle.sperre(courtId, stelle.beginn, ende, typ, grund, verdraengen)
        return ausgang(r, "Der Platz ist vielleicht schon gesperrt.", stelle, tag, kollision) { plan ->
            plan.any {
                stelle.trifft(it) && it.sorte == "sperrung" && Zeit.datum(it.ende) == ende && it.artSchluessel == typ &&
                    it.titel == Platzplan.nichtLeer(grund)
            }
        }
    }

    suspend fun sperreAendern(
        id: String,
        platzIds: List<String>,
        tag: String,
        von: Int,
        bis: Int,
        typ: String,
        grund: String,
        verdraengen: Boolean,
        kollision: (Int) -> Unit,
    ): Knopfstand {
        val r = quelle.aendereSperre(id, platzIds, Zeit.berlinTime(tag, von), Zeit.berlinTime(tag, bis), typ, grund, verdraengen)
        return ausgang(r, "Die Änderung ist vielleicht schon gespeichert.", Markierung.Buchung(id), tag, kollision)
    }

    /** Belegung eines anderen Tages, fuer das Umsetzen dorthin. */
    suspend fun tagesplan(tag: String): List<TagesBelegung> = quelle.tagesplan(tag)
}
