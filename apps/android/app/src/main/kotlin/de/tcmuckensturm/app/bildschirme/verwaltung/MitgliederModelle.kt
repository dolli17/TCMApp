/*
 * Verwaltung Mitglieder & Verein (TCM-134): die Modelle der Seiten
 *
 * Jede Seite laedt einmal und beim Wiedererscheinen still nach (etwa nach
 * dem Detail einer Forderung). Klappt ein Schreiben, steht die Meldung oben
 * auf der Seite und sie laedt neu; scheitert es im Blatt, bleibt das Blatt
 * offen und zeigt den Satz der Datenbank (translateDbError). Aktionen nach
 * einer Rueckfrage zeigen auch den Fehler oben auf der Seite.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.MitgliedStand
import de.tcmuckensturm.app.daten.MitgliederQuelle
import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.app.daten.PfandHinweis
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.kern.AkteMitgliedschaft
import de.tcmuckensturm.kern.ForderungAkte
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.RechtstextGruppe
import de.tcmuckensturm.kern.SchluesselStand
import de.tcmuckensturm.kern.Verwaltung
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Eine Seite, die etwas laedt und nach jedem Schreiben neu laedt.
 * @param bereich wo Laden und Aktionen laufen; ohne Angabe der viewModelScope.
 */
abstract class SeitenModell<T>(private val bereich: CoroutineScope?) : ViewModel() {
    protected val scope: CoroutineScope get() = bereich ?: viewModelScope

    var stand by mutableStateOf<T?>(null)
        private set
    var laedt by mutableStateOf(true)
        private set

    /** Ziehen zum Aktualisieren oder "Noch einmal" laeuft. */
    var aktualisiert by mutableStateOf(false)
        private set
    var fehler by mutableStateOf<String?>(null)
        private set

    /** Ergebnis der letzten Aktion, oben auf der Seite. */
    var meldung by mutableStateOf<Hinweis?>(null)

    /** Eine Aktion nach Rueckfrage laeuft. */
    var arbeitet by mutableStateOf(false)
        private set

    protected abstract suspend fun holen(): T

    suspend fun laden(nachladen: Boolean = false) {
        if (nachladen) aktualisiert = true
        try {
            stand = holen()
            fehler = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            fehler = Meldung.aus(e).text
        }
        laedt = false
        aktualisiert = false
    }

    /**
     * Das Speichern eines Blatts, im Modell statt im Blatt: Es uebersteht eine
     * Drehung oder das Verlassen der Seite. Ist das Blatt bei der Antwort nicht
     * mehr da (`offen`), steht eine Ablehnung oben auf der Seite, statt verloren
     * zu gehen; ein Erfolg steht dort ohnehin (schreibe).
     */
    fun blattSpeichern(offen: () -> Boolean, aufruf: suspend () -> String?, fertig: (String?) -> Unit) {
        scope.launch {
            val f = aufruf()
            if (offen()) fertig(f) else if (f != null) meldung = Hinweis(false, f)
        }
    }

    /** Beim Erscheinen der Seite: das erste Mal mit Ladekreis, danach still. */
    fun erscheinen() {
        scope.launch { laden() }
    }

    fun vonHand() {
        scope.launch { laden(nachladen = true) }
    }

    /**
     * Ein Schreiben aus einem Blatt: Klappt es, steht `erfolg` oben und die
     * Seite laedt neu (im Modell, das Blatt geht ja zu); sonst kommt der Satz
     * der Datenbank zurueck und das Blatt bleibt offen.
     */
    protected suspend fun schreibe(erfolg: String, aufruf: suspend () -> Schreibergebnis<Unit>): String? =
        when (val e = aufruf()) {
            is Schreibergebnis.Ok -> {
                meldung = Hinweis(true, erfolg)
                scope.launch { laden() }
                null
            }
            is Schreibergebnis.Fehler -> e.meldung
        }

    /**
     * Eine Aktion nach einer Rueckfrage: Erfolg und Fehler stehen oben auf der
     * Seite, und sie laedt neu - auch nach einer Ablehnung, denn die kommt
     * meist, weil sich inzwischen etwas geaendert hat (23514).
     */
    protected fun aktion(erfolg: String, aufruf: suspend () -> Schreibergebnis<Unit>) {
        if (arbeitet) return
        arbeitet = true
        scope.launch {
            try {
                when (val e = aufruf()) {
                    is Schreibergebnis.Ok -> {
                        meldung = Hinweis(true, erfolg)
                        laden()
                    }
                    is Schreibergebnis.Fehler -> {
                        meldung = Hinweis(false, e.meldung)
                        laden()
                    }
                }
            } finally {
                arbeitet = false
            }
        }
    }
}

// ---- Einstieg: Zu erledigen -------------------------------------------------------

/** Das Segment "Mitglieder": die offenen Hinweise zum Schluesselpfand. */
class MitgliederStartModell(
    val quelle: MitgliederQuelle,
    bereich: CoroutineScope? = null,
) : SeitenModell<List<PfandHinweis>>(bereich) {
    override suspend fun holen() = quelle.hinweise()

    fun abhaken(h: PfandHinweis) = aktion("Hinweis abgehakt.") { quelle.pfandErledigen(h.mitgliedschaftId, h.art) }
}

// ---- Alle Mitglieder --------------------------------------------------------------

/**
 * Suche ueber personen_uebersicht: verzoegert, und nur die Antwort auf die
 * neueste Eingabe zaehlt. Ohne Suchtext nur Mitglieder, mit Suchtext alle,
 * denn Hinweise betreffen auch Ausgetretene.
 */
class MitgliederSucheModell(
    val quelle: MitgliederQuelle,
    private val bereich: CoroutineScope? = null,
    private val warten: Long = 300,
) : ViewModel() {
    private val scope: CoroutineScope get() = bereich ?: viewModelScope

    var suche by mutableStateOf("")
        private set
    var personen by mutableStateOf<List<PersonZeile>?>(null)
        private set
    var fehler by mutableStateOf<String?>(null)
        private set
    var sucht by mutableStateOf(false)
        private set

    private var lauf: Job? = null
    private var nummer = 0

    fun erscheinen() = starten(sofort = true)

    fun suchen(text: String) {
        if (text == suche) return
        suche = text
        starten(sofort = false)
    }

    fun vonHand() = starten(sofort = true)

    private fun starten(sofort: Boolean) {
        lauf?.cancel()
        val nr = ++nummer
        val text = suche
        sucht = true
        lauf = scope.launch {
            if (!sofort) delay(warten)
            try {
                val r = quelle.personen(text, auchAusgetretene = true)
                if (nr == nummer) {
                    personen = r
                    fehler = null
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (nr == nummer) fehler = Meldung.aus(e).text
            }
            if (nr == nummer) sucht = false
        }
    }
}

// ---- Ein Mitglied -----------------------------------------------------------------

class MitgliedModell(
    val quelle: MitgliederQuelle,
    val personId: String,
    private val uhr: () -> Instant = Instant::now,
    bereich: CoroutineScope? = null,
) : SeitenModell<MitgliedStand>(bereich) {
    override suspend fun holen() = quelle.mitglied(personId)

    /** Der Berliner Tag von heute, "2026-12-22". */
    val heute: String get() = Zeit.berlinDay(uhr())

    /** Die juengste Mitgliedschaft (mitgliedschaften[0]). */
    val mitgliedschaft: AkteMitgliedschaft? get() = stand?.akte?.mitgliedschaften?.firstOrNull()

    val schluessel: SchluesselStand? get() = mitgliedschaft?.let { Verwaltung.schluesselStand(it, heute) }

    /**
     * Fruehere Mitgliedschaften, an denen noch ein Hinweis zum Pfand haengt:
     * Sie bekommen eine eigene Karte, sonst fuehrte der Eintrag aus der
     * Pfandliste ins Leere.
     */
    val fruehereMitHinweis: List<Pair<AkteMitgliedschaft, SchluesselStand>>
        get() = stand?.akte?.mitgliedschaften.orEmpty().drop(1)
            .map { it to Verwaltung.schluesselStand(it, heute) }
            .filter { it.second.hinweis != null }

    private fun mid() = mitgliedschaft?.id ?: ""

    suspend fun ausgeben(ohneForderung: Boolean): String? =
        schreibe("Schlüssel ausgegeben.") { quelle.schluesselSetzen(mid(), schluessel = true, ohneForderung = ohneForderung) }

    fun zuruecknehmen() = aktion("Schlüssel zurückgenommen.") { quelle.schluesselSetzen(mid(), schluessel = false, ohneForderung = false) }

    /** Den gezeigten Hinweis abhaken (`art` ist hinweisArt aus schluesselStand); ohne Angabe die juengste Mitgliedschaft. */
    fun abhaken(art: String?, mitgliedschaftId: String = mid()) =
        aktion("Hinweis abgehakt.") { quelle.pfandErledigen(mitgliedschaftId, art) }

    /** Die Partnerwahl: nur Mitglieder, ohne die Person selbst. */
    suspend fun partnerSuchen(text: String): List<PersonZeile> =
        quelle.personen(text, auchAusgetretene = false).filter { it.id != personId }

    /** Beitragsarten fuer die Gemeinschaft (aktiv, fuer Paare). */
    suspend fun paarArten(): List<Beitragsart> = MitgliederLogik.paarArten(quelle.beitragsarten(heute.take(4).toInt()))

    /**
     * Gemeinschaft mit der juengsten Mitgliedschaft des Partners aus dessen
     * person_akte. Ohne `korrektur` wechselt der Beitrag zum naechsten 01.01.
     */
    suspend fun bilden(partner: PersonZeile, beitragsartId: String, korrektur: Boolean): String? {
        val b = try {
            quelle.akte(partner.id).mitgliedschaften.firstOrNull()?.id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return Meldung.aus(e).text
        } ?: return "${partner.name} hat keine Mitgliedschaft."
        val f = schreibe("Beitragsgemeinschaft gebildet.") { quelle.gemeinschaftBilden(mid(), b, beitragsartId, korrektur) }
        // Abgelehnt, etwa weil sich inzwischen etwas geaendert hat: die Seite hinter dem Blatt auffrischen.
        if (f != null) scope.launch { laden() }
        return f
    }

    fun aufloesen() {
        val id = mitgliedschaft?.beitragsgemeinschaftId ?: return
        aktion("Beitragsgemeinschaft aufgelöst.") { quelle.gemeinschaftAufloesen(id) }
    }

    fun entsperren(mandatId: String) = aktion("Sperre aufgehoben.") { quelle.mandatEntsperren(mandatId) }
}

// ---- Eine Forderung ---------------------------------------------------------------

class ForderungModell(
    val quelle: MitgliederQuelle,
    val forderungId: String,
    bereich: CoroutineScope? = null,
) : SeitenModell<ForderungAkte>(bereich) {
    override suspend fun holen() = quelle.forderung(forderungId)

    /**
     * Nimmt genau die Zahlung zurueck, die auf der Seite stand
     * (ruecknehmbare_zahlung_id). Lehnt die Datenbank ab, etwa weil es
     * inzwischen eine andere Buchung gibt, steht ihr Satz im Blatt und die
     * Seite laedt den neuen Stand.
     */
    suspend fun zuruecknehmen(grund: String): String? {
        val akte = stand
        val f = schreibe(MitgliederLogik.zurueckgenommenMeldung(akte?.zeile?.stand ?: "")) {
            quelle.zahlungZuruecknehmen(forderungId, akte?.ruecknehmbareZahlungId, grund)
        }
        if (f != null) scope.launch { laden() }
        return f
    }
}

// ---- Beitragsarten ----------------------------------------------------------------

class BeitragsartenModell(
    val quelle: MitgliederQuelle,
    private val uhr: () -> Instant = Instant::now,
    bereich: CoroutineScope? = null,
) : SeitenModell<List<Beitragsart>>(bereich) {
    /** Die aktiven Arten mit dem Preis dieses Jahres. */
    override suspend fun holen() = quelle.beitragsarten(Zeit.jahr(uhr())).filter { it.aktiv == true }

    /** Erst staffelFehler, dann die Datenbank. */
    suspend fun staffelSpeichern(art: Beitragsart, eingaben: List<StaffelEingabe>): String? {
        MitgliederLogik.staffelPruefen(eingaben)?.let { return it }
        return schreibe("Anteil im Eintrittsjahr gespeichert.") { quelle.staffelSetzen(art.id, MitgliederLogik.staffel(eingaben)) }
    }
}

// ---- Rechtstexte ------------------------------------------------------------------

class RechtstexteModell(
    val quelle: MitgliederQuelle,
    bereich: CoroutineScope? = null,
) : SeitenModell<List<RechtstextGruppe>>(bereich) {
    override suspend fun holen() = Verwaltung.rechtstextGruppen(quelle.rechtstexte())

    /** Eine Fassung, wo auch immer sie steht (zum Lesen). */
    fun fassung(id: String): RechtstextFassung? =
        stand.orEmpty().flatMap { listOfNotNull(it.aktiv) + it.fruehere }.firstOrNull { it.id == id }

    suspend fun anlegen(code: String, titel: String, text: String, giltFuer: String): String? =
        schreibe("Die neue Fassung gilt jetzt.") { quelle.rechtstextAnlegen(code, titel, text, giltFuer) }

    /**
     * `fassung` ist die Nummer beim Oeffnen des Blatts. Lehnt die Datenbank ab
     * (etwa 23514, inzwischen geaendert), bleibt das Blatt mit den Eingaben
     * offen und die Liste dahinter laedt neu.
     */
    suspend fun aendern(id: String, fassung: Int?, titel: String, text: String): String? {
        val f = schreibe("Text gespeichert.") { quelle.rechtstextAendern(id, fassung, titel, text) }
        if (f != null) scope.launch { laden() }
        return f
    }
}
