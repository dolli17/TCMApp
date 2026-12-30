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
 *
 * Gesehene Tage bleiben im Arbeitsspeicher und stehen beim Wechsel sofort da,
 * dahinter laedt der Tagesplan neu (Abruf.kt). Alles andere haengt nicht am Tag
 * und laedt seltener. Mit dem Modell ist beim Abmelden alles weg.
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
import de.tcmuckensturm.app.bildschirme.zuerstNachsehen
import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Buchungsart
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.Planmeldung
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
import java.time.Duration
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

const val NICHT_FREI = "Diese Zeit ist nicht mehr frei. Bitte wähle eine andere."

internal const val BELEGUNG_NEU = "Die Belegung hat sich inzwischen geändert. Schließe das Blatt und öffne es noch einmal."

/** So lange darf es dauern, ohne Antwort im Plan nachzusehen, ob es geklappt hat. In Millisekunden. */
internal const val NACHSEHEN = 5_000L

/** So lange gilt ein gehaltener Plan beim Tageswechsel als frisch. Beitritte zu einem Spiel meldet der Kanal nicht. */
private val PLAN_FRISCH = Duration.ofSeconds(10)

/** So lange gelten Plaetze, Regeln, Arten, Verzeichnis, die eigenen Rechte und das Kontingent. */
private val STAMMDATEN_FRISCH = Duration.ofMinutes(5)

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

/** Was ohne Antwort blieb. Die Karte aus "Deine Termine" und die Belegung teilen es sich. */
class Unbeantwortet {
    /** Je Aktion und Inhalt, woran man ihn im Plan erkennt. */
    val versuche = mutableMapOf<List<Any?>, (List<TagesBelegung>?) -> Boolean>()

    /** Je Buchung die Besetzungen, die hinausgingen. */
    val besetzungen = mutableMapOf<String, Set<Any>>()
}

/** Was fuer jeden Tag gleich ist. */
private class Stammdaten(
    val ich: Ich,
    val plaetze: List<AktiverPlatz>,
    val regeln: Buchungsregeln?,
    val arten: List<Buchungsart>,
    val blockungsarten: List<Buchungsart>,
    val verzeichnis: List<Mitglied>,
)

/**
 * @param uhr die Zeit fuer Plan und Blatt; die Bildschirmfotos halten sie fest.
 * @param live Realtime, Minutentakt, Vorladen und Nachladen im Vordergrund - aus in den Bildschirmfotos.
 * @param bereich wo die Aktionen laufen; ohne Angabe der viewModelScope.
 */
class PlaetzeModell(
    val quelle: PlatzQuelle,
    val uhr: () -> Instant = Instant::now,
    val live: Boolean = true,
    private val bereich: CoroutineScope? = null,
    val unbeantwortet: Unbeantwortet = Unbeantwortet(),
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

    private val plaene = mutableMapOf<String, Abruf<List<TagesBelegung>>>()

    private val stammdaten = Abruf(::scope, uhr, ::frageStammdaten, ::zeige)

    private val meinKontingent = Abruf(::scope, uhr, quelle::kontingent, ::zeige)

    /** Die letzte Frage nach dem gezeigten Tag, bevor man ihn waehlte. */
    private var beiWahl = 0

    /**
     * Der gezeigte Plan gilt und wurde gelesen, seit der Tag gewaehlt ist. Ein gehaltener oder vorgeladener taugt nicht
     * als Vergleich: Was darin fehlt, ist nicht unbedingt neu.
     */
    private val bestaetigt: Boolean get() = plan(datum).let { it.gilt && it.beantwortet > beiWahl }

    /** Wie viele Aktionen gerade auf ihre Antwort warten. */
    private val schreibt = MutableStateFlow(0)

    private var letztesNachladen: Instant? = null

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

    private suspend fun frageStammdaten() = coroutineScope {
        val ich = async { quelle.ich() }
        val plaetze = async { quelle.plaetze() }
        val regeln = async { quelle.buchungsregeln() }
        val arten = async { quelle.buchungsarten() }
        val blockungsarten = async { quelle.blockungsarten() }
        val verzeichnis = async { quelle.verzeichnis() }
        Stammdaten(ich.await(), plaetze.await(), regeln.await(), arten.await(), blockungsarten.await(), verzeichnis.await())
    }

    private fun plan(tag: String): Abruf<List<TagesBelegung>> = plaene.getOrPut(tag) {
        // Inzwischen auf einen anderen Tag gewechselt: Diese Antwort wird nur gehalten.
        Abruf(::scope, uhr, { quelle.tagesplan(tag) }) { if (tag == datum) zeige() }
    }

    /** Zeigt, was fuer den gewaehlten Tag da ist, und woran es sonst fehlt. */
    private fun zeige() {
        stammdaten.stand?.let {
            plaetze = it.plaetze
            einstellungen = it.regeln
            arten = it.arten
            blockungsarten = it.blockungsarten
            verzeichnis = it.verzeichnis
            darfPlaetze = it.ich.platzRechte
            meineId = it.ich.person?.id
        }
        meinKontingent.stand?.let { kontingent = it }
        val plan = plan(datum)
        val stand = plan.stand
        if (stand != null && stammdaten.stand != null && meinKontingent.stand != null) {
            belegung = stand
            geladenFuer = datum
        }
        ladeFehler = (plan.fehler ?: stammdaten.fehler ?: meinKontingent.fehler)?.let { Meldung.aus(it).text }
        laedt = geladenFuer != datum && ladeFehler == null
        val aktiv = auswahl
        if (geladenFuer == datum && aktiv != null && fenster == null && !verfuegbar(aktiv.platzId, aktiv.minute)) {
            auswahl = null
            meldung = Hinweis(false, NICHT_FREI)
        }
    }

    /** Fragt, was fehlt oder nicht mehr gilt. Was schon da ist, bleibt dabei stehen. */
    private fun fragen(): List<Job> {
        stammdaten.altern(STAMMDATEN_FRISCH)
        meinKontingent.altern(STAMMDATEN_FRISCH)
        return listOfNotNull(plan(datum).holen(), stammdaten.holen(), meinKontingent.holen())
    }

    /** Fragt und wartet auf die Antworten. */
    suspend fun holen() = fragen().joinAll()

    /** Plaene und Kontingent koennen sich geaendert haben. Sie bleiben stehen und laden beim naechsten Anlass neu. */
    fun veraltet() {
        plaene.values.forEach { it.veraltet() }
        meinKontingent.veraltet()
    }

    /** Dasselbe auch fuer Rechte und Regeln. */
    fun allesVeraltet() {
        veraltet()
        stammdaten.veraltet()
    }

    /** Alles neu, auch Rechte und Regeln. */
    suspend fun laden() {
        allesVeraltet()
        holen()
    }

    /** Beim Erscheinen und nach jedem Tageswechsel. Danach liegen auch die Tage daneben bereit. */
    suspend fun tagLaden() {
        holen()
        if (!live || ladeFehler != null) return
        val tage = tage
        val i = tage.indexOf(datum)
        if (i >= 0) listOfNotNull(tage.getOrNull(i + 1), tage.getOrNull(i - 1)).forEach { plan(it).holen() }
    }

    /** Herunterziehen laedt nach, ohne den Plan gegen einen Ladekreis zu tauschen. */
    fun vonHand() {
        scope.launch {
            aktualisiert = true
            try {
                laden()
            } finally {
                aktualisiert = false
            }
        }
    }

    /** Zurueck im Vordergrund: was waehrend des Schlafs passiert ist, hat der Kanal nicht gesehen. */
    fun imVordergrund() {
        scope.launch { laden() }
    }

    /** Der Plan haelt sich selbst aktuell, ein Kanal fuer alle Tage. Endet, wenn der Aufrufer abbricht (Bildschirm weg). */
    suspend fun beobachte() = coroutineScope {
        val meldungen = mutableListOf<Planmeldung>()
        var abgleich: Job? = null
        quelle.aenderungen().collect {
            // Wessen Buchung es ist, sagt die Meldung nicht, und ein gehaltener Plan weiss nicht, ob man inzwischen
            // mitspielt. Eine Frage, die erst danach hinausgeht, kennt die Aenderung.
            if (!it.sperrung && (meinKontingent.laeuft || meinKontingent.stand?.erlaubt != 0)) meinKontingent.veraltet()
            // Als Vergleich taugt der Plan ab sofort nicht mehr, auch wenn das Laden noch wartet. Ist er gerade unterwegs,
            // entscheidet sich das, sobald er da ist.
            plaene.forEach { (t, plan) ->
                launch(start = CoroutineStart.UNDISPATCHED) {
                    plan.abwarten()
                    if (it.aendert(t, plan.stand)) plan.veraltet()
                }
            }
            meldungen += it
            if (abgleich?.isActive != true) abgleich = launch { abgleichen(meldungen) }
        }
    }

    /**
     * Eine Serienanlage mit sechzig Terminen loest sechzig Ereignisse in Sekunden aus - hoechstens ein Nachladen pro
     * Sekunde, und den Plan nur, wenn der gezeigte Tag betroffen ist. Andere Tage laden erst, wenn man sie ansieht.
     */
    private suspend fun abgleichen(meldungen: MutableList<Planmeldung>) {
        while (meldungen.isNotEmpty()) {
            delay(PlaetzeLogik.drosselWartezeit(uhr(), letztesNachladen).toMillis())
            // Nach der eigenen Aktion laedt der Plan ohnehin, und was unterwegs ist, enthaelt die Aenderung vielleicht schon.
            while (schreibt.value > 0 || plan(datum).laeuft || meinKontingent.laeuft) {
                schreibt.first { it == 0 }
                plan(datum).abwarten()
                meinKontingent.abwarten()
            }
            val neu = meldungen.toList()
            meldungen.clear()
            val tag = datum
            plaene.forEach { (t, plan) ->
                val stand = plan.stand.takeUnless { plan.laeuft }
                if (neu.any { it.aendert(t, stand) }) plan.veraltet()
            }
            if (plan(tag).gilt && meinKontingent.gilt) continue
            letztesNachladen = uhr()
            holen()
        }
    }

    // ---- Tag ---------------------------------------------------------------------

    fun waehleTag(t: String) {
        if (t == datum) return
        datum = t
        auswahl = null
        val plan = plan(t)
        plan.altern(PLAN_FRISCH)
        beiWahl = plan.gefragt
        // Mit dem Ende eines Spiels wird das Kontingent frei, ohne dass es jemand meldet.
        if (kontingentAus) meinKontingent.altern(PLAN_FRISCH)
        // Ein Fehler von vorhin steht dem neuen Versuch nicht im Weg.
        listOf(plan, stammdaten, meinKontingent).forEach { it.neuerVersuch() }
        zeige()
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
        geklaert()
        fenster = Fenster.Buchen(
            platzId = platz.id,
            platzName = platz.name ?: "",
            tag = datum,
            stunde = stunde,
            start = minute,
        )
        bestaetigen()
    }

    fun oeffne(b: TagesBelegung) {
        if (!oeffnebar(b)) return
        val platz = platz(b.platzId) ?: return
        geklaert()
        fenster = Fenster.Bestehend(b, platz.name ?: "", datum)
        bestaetigen()
    }

    /**
     * Hinter dem Blatt laedt der Plan neu, wenn er gehalten oder nicht mehr frisch ist, damit er bis zum Senden zum
     * Vergleich taugt. Was davor ohne Antwort blieb, laesst sich dann nicht klaeren und zaehlt nicht mehr: Inzwischen
     * steht vielleicht dasselbe von jemand anderem da.
     */
    private fun bestaetigen() {
        val plan = plan(datum)
        plan.altern(PLAN_FRISCH)
        if (!bestaetigt) unbeantwortet.versuche.clear()
        if (plan.gefragt <= beiWahl) plan.veraltet()
        fragen()
    }

    /**
     * Was der Plan beim Oeffnen schon zeigt, ist geklaert. Sonst zaehlte derselbe Eintrag von jemand anderem spaeter als
     * der eigene. Hinter dem offenen Blatt gilt das nicht: Dort trifft der zweite Tipp auf die eigene Buchung.
     */
    private fun geklaert() {
        unbeantwortet.versuche.values.removeAll { it(belegung) }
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
            plan(datum).veraltet()
            holen()
            // Laedt der Tag nicht, steht hier noch der alte Plan, vielleicht mit einer Uhrzeit, die nicht mehr gilt.
            val geladen = ladeFehler == null && geladenFuer == datum
            val b = belegung.takeIf { geladen }?.firstOrNull { it.belegungId == bookingId }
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

    /** Solange eine Aktion laeuft, warten die Meldungen des Kanals: Danach laedt der Plan ohnehin. */
    private suspend fun vorgang(tun: suspend () -> Knopfstand): Knopfstand {
        schreibt.value++
        try {
            return tun()
        } finally {
            schreibt.value--
        }
    }

    /** Gleich nach dem Schreiben, nicht erst nach dem Haken. */
    private fun nachladen() {
        geschrieben++
        veraltet()
        fragen()
    }

    private fun geschafft(text: String, ziel: Markierung?, zeigen: Boolean = false): Knopfstand {
        nachladen()
        return Knopfstand.Geschafft(text, danach = {
            if (zeigen) melden(text, gesehen = false)
            markiert = ziel
            auswahl = null
        })
    }

    /** Der Plan, wie er jetzt ist. Null: Er laesst sich nicht laden, also ist nichts bewiesen. */
    private suspend fun nachsehen(tag: String): List<TagesBelegung>? = try {
        withTimeoutOrNull(NACHSEHEN) { quelle.tagesplan(tag) }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    /**
     * Sendet, und ohne Antwort zaehlt, was im Plan steht. Nach einem Nein nur, wenn davor derselbe Versuch ohne Antwort
     * blieb: Vielleicht gilt es nur, weil der schon ankam. `steht` bekommt jeden Eintrag und ob er seit dem ersten
     * Versuch neu ist. Braucht es das (`nurNeu`), beweist ein Versuch ohne Vergleich nie etwas.
     */
    private suspend fun versuche(
        was: List<Any?>,
        tag: String,
        nurNeu: Boolean,
        senden: suspend () -> PlatzErgebnis,
        steht: (TagesBelegung, neu: Boolean) -> Boolean,
    ): PlatzErgebnis {
        val davor = belegung.takeIf { bestaetigt && geladenFuer == tag }?.map { it.belegungId }?.toSet()
        val nochOffen = unbeantwortet.versuche[was]
        val erkannt = nochOffen ?: { plan -> plan?.any { steht(it, davor != null && it.belegungId !in davor) } == true }
        val r = senden()
        if (nochOffen == null && davor == null && nurNeu) return r
        val doch = !r.ok && (r.ohneAntwort || nochOffen != null) && erkannt(nachsehen(tag))
        if (r.ok || doch) unbeantwortet.versuche -= was else if (r.ohneAntwort) unbeantwortet.versuche[was] = erkannt
        return if (doch) PlatzErgebnis(true, r.erfolg ?: r.meldung) else r
    }

    /** Was aus einer Aktion im Blatt wird. Fehlt die Antwort, nennt `vielleicht`, was zuerst zu pruefen ist. */
    private fun ausgang(r: PlatzErgebnis, vielleicht: String, ziel: Markierung? = null, kollision: (Int) -> Unit = {}): Knopfstand = when {
        r.ok -> geschafft(r.meldung, ziel, r.zeigen)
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
        return Knopfstand.Gescheitert(zuerstNachsehen(vielleicht))
    }

    private suspend fun imPlan(id: String): TagesBelegung? = nachsehen(fenster?.tag ?: datum)?.firstOrNull { it.belegungId == id }

    /** Ohne Antwort die Buchung, wie sie jetzt im Plan steht. */
    private suspend fun dochNoch(r: PlatzErgebnis, id: String): TagesBelegung? = if (r.ohneAntwort) imPlan(id) else null

    /**
     * Zweimal gespeichert gilt derselbe Stand: Zeigt der Plan ihn ohne Antwort noch nicht (`doch`), laedt der Knopf zum
     * Wiederholen ein.
     */
    private fun gespeichert(r: PlatzErgebnis, id: String, doch: Boolean): Knopfstand {
        if (r.ok || doch) return geschafft(r.erfolg.takeIf { doch } ?: r.meldung, Markierung.Buchung(id))
        if (r.ohneAntwort) nachladen()
        return Knopfstand.Gescheitert(Knopffehler(r.meldung, erneut = r.ohneAntwort, ohneAntwort = r.ohneAntwort))
    }

    /** Wer ausser dem Bucher mitspielt. */
    private fun besetzung(mitglieder: List<String?>?, gaeste: List<String?>?) =
        mitglieder.orEmpty().filterNotNull().toSet() to gaeste.orEmpty().filterNotNull().sorted()

    private val TagesBelegung.besetzung get() = besetzung(spielerIds, gaeste)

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
    ): Knopfstand = vorgang {
        val beginn = Zeit.berlinTime(tag, start)
        val stelle = Markierung.Stelle(courtId, beginn)
        val dauer = arten.firstOrNull { it.schluessel == typ }?.dauerMinuten ?: 60
        val name = platz(courtId)?.name?.trim()?.ifEmpty { null } ?: "Der Platz"
        val ende = Zeit.berlinTime(tag, start + dauer)
        val r = versuche(
            listOf("buchen", stelle, ende, typ, besetzung(mitglieder, gaeste), sucht, filter), tag, nurNeu = true,
            { quelle.bucheplatz(courtId, beginn, typ, mitglieder, gaeste, sucht, filter) },
        ) { b, neu ->
            // Bestaetigt wird nur, was das Blatt zeigt, nicht noch die Mitspieler von davor oder eine andere Dauer.
            neu && stelle.trifft(b) && Zeit.datum(b.ende) == ende && b.istEigene == true && b.artSchluessel == typ &&
                b.besetzung == besetzung(mitglieder, gaeste) && (b.suchtMitspieler == true) == sucht && b.suchfilter == filter
        }
        if (!r.ok) return@vorgang ausgang(r, "Der Platz ist vielleicht schon gebucht.")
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
        Knopfstand.Erfolg
    }

    /**
     * Vor dem Ueberschreiben: Stimmt noch, was das Blatt zeigt? Es kam vielleicht aus einem gehaltenen Plan. null: ja.
     * Steht die Belegung nicht mehr da, ist sie abgesagt oder an einen anderen Tag verlegt.
     */
    private suspend fun blattAlt(id: String, stimmt: (TagesBelegung) -> Boolean): Knopfstand? {
        val tag = (fenster as? Fenster.Bestehend)?.tag ?: return null
        val plan = (if (bestaetigt && geladenFuer == tag) belegung else nachsehen(tag))
            ?: return Knopfstand.Gescheitert(Knopffehler("Keine Verbindung zum Server.", erneut = true))
        if (plan.firstOrNull { it.belegungId == id }?.let(stimmt) == true) return null
        nachladen()
        return Knopfstand.Gescheitert(Knopffehler(BELEGUNG_NEU))
    }

    /**
     * Gespeichert wird immer die ganze Besetzung. Fehlte schon eine Antwort oder kam das Blatt aus einem gehaltenen
     * Plan, zaehlt deshalb zuerst der frische: Steht dort etwas Drittes, truege die Liste jemanden ungefragt ein oder
     * aus. Dann geht nichts hinaus.
     */
    suspend fun speichern(id: String, mitglieder: List<String>, gaeste: List<String>): Knopfstand = vorgang {
        val neu = besetzung(mitglieder, gaeste)
        val offen = unbeantwortet.besetzungen[id].orEmpty()
        val bekannt = offen + setOfNotNull((fenster as? Fenster.Bestehend)?.belegung?.besetzung, neu)
        if (offen.isEmpty()) blattAlt(id) { it.besetzung in bekannt }?.let { return@vorgang it }
        val davor = if (offen.isEmpty()) neu else imPlan(id)?.besetzung
        if (davor == null || davor !in bekannt) return@vorgang besetzungOffen(davor)
        val r = quelle.aendereMitspieler(id, mitglieder, gaeste)
        if (r.ohneAntwort) unbeantwortet.besetzungen[id] = offen + neu
        // Nach einem Nein gilt der Plan nur, wenn genau diese Liste schon einmal ohne Antwort blieb.
        val jetzt = if (r.ohneAntwort || !r.ok && neu in offen) imPlan(id)?.besetzung else null
        if (r.ohneAntwort && (jetzt == null || jetzt !in bekannt)) return@vorgang besetzungOffen(jetzt)
        if (r.ok || jetzt == neu) unbeantwortet.besetzungen -= id
        gespeichert(r, id, doch = jetzt == neu)
    }

    private fun besetzungOffen(jetzt: Any?): Knopfstand =
        offen(if (jetzt == null) "Die Mitspieler sind vielleicht schon gespeichert." else "Die Besetzung hat sich inzwischen geändert.")

    /** Die Suche starten oder - mit nurFilter - nur den Filter einer laufenden Suche aendern. */
    suspend fun sucheSpeichern(id: String, filter: Suchfilter, nurFilter: Boolean): Knopfstand = vorgang {
        val r = quelle.sucheMitspieler(id, true, filter, nurFilter)
        gespeichert(r, id, dochNoch(r, id)?.let { it.suchtMitspieler == true && it.suchfilter == filter } == true)
    }

    /** Ein Schalter, kein Knopf: Ohne Haken schliesst das Blatt gleich, und die Leiste sagt es. */
    suspend fun sucheBeenden(id: String): Knopfstand = vorgang {
        val r = quelle.sucheMitspieler(id, false, Suchfilter.OFFEN, false)
        val ausgang = gespeichert(r, id, dochNoch(r, id)?.let { it.suchtMitspieler != true } == true)
        if (ausgang !is Knopfstand.Geschafft) return@vorgang ausgang
        melden(ausgang.text, gesehen = false)
        ausgang.danach()
        Knopfstand.Erfolg
    }

    suspend fun beitreten(id: String): Knopfstand = vorgang {
        ausgang(
            versuche(listOf("mitspielen", id), fenster?.tag ?: datum, nurNeu = false, { quelle.spieleMit(id) }) { b, _ -> b.belegungId == id && b.binDabei == true },
            "Du bist vielleicht schon eingetragen.",
            Markierung.Buchung(id),
        )
    }

    // Beim Absagen beweist der Plan nichts: Fehlt die Buchung dort, liegt sie vielleicht nur an einem anderen Tag.

    suspend fun stornieren(id: String, grund: String): Knopfstand = vorgang {
        ausgang(quelle.storniereBuchung(id, grund), "Die Buchung ist vielleicht schon storniert.")
    }

    /** Als Mitspieler austragen - das storniert die ganze Buchung. */
    suspend fun austragen(id: String): Knopfstand = vorgang {
        ausgang(quelle.verlasseBuchung(id), "Die Buchung ist vielleicht schon storniert.")
    }

    suspend fun terminAbsagen(id: String, grund: String): Knopfstand = vorgang {
        ausgang(quelle.sageSerienterminAb(id, grund), "Der Termin ist vielleicht schon abgesagt.")
    }

    suspend fun sperreAufheben(id: String): Knopfstand = vorgang {
        ausgang(quelle.hebeSperreAuf(id), "Die Sperrung ist vielleicht schon aufgehoben.")
    }

    /**
     * Sperren. Liegen Buchungen im Weg, kommt deren Zahl ueber `kollision`
     * zurueck, und der Knopf fragt nach ("1 Buchung verdraengen"). Das Ja gilt fuer den naechsten Versuch.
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
    ): Knopfstand = vorgang {
        val stelle = Markierung.Stelle(courtId, Zeit.berlinTime(tag, von))
        val ende = Zeit.berlinTime(tag, bis)
        val titel = Platzplan.nichtLeer(grund)
        val r = versuche(
            listOf("sperren", stelle, ende, typ, titel), tag, nurNeu = true, { quelle.sperre(courtId, stelle.beginn, ende, typ, grund, verdraengen) },
        ) { b, neu ->
            neu && stelle.trifft(b) && b.sorte == "sperrung" && Zeit.datum(b.ende) == ende && b.artSchluessel == typ && b.titel == titel
        }
        ausgang(r, "Der Platz ist vielleicht schon gesperrt.", stelle, kollision)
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
    ): Knopfstand = vorgang {
        val imBlatt = (fenster as? Fenster.Bestehend)?.belegung
        blattAlt(id) { it == imBlatt }?.let { return@vorgang it }
        val r = quelle.aendereSperre(id, platzIds, Zeit.berlinTime(tag, von), Zeit.berlinTime(tag, bis), typ, grund, verdraengen)
        ausgang(r, "Die Änderung ist vielleicht schon gespeichert.", Markierung.Buchung(id), kollision)
    }
}
