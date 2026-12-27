/*
 * Verwaltung Mitglieder & Verein (TCM-134): die Modelle der Seiten
 *
 * Jede Seite laedt einmal und beim Wiedererscheinen still nach (etwa nach
 * dem Detail einer Forderung). Wie ein Schreiben aus einem Blatt ausging, zeigt
 * dessen Knopf; hat das niemand gesehen, steht der Erfolg oben auf der Seite.
 * Aktionen nach einer Rueckfrage melden Erfolg und Fehler dort.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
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
import java.io.Serializable
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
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

    /** Seit diesem Stand hat ein Blatt etwas geaendert, und der neue ist noch nicht da. */
    var veraltet by mutableStateOf(false)
        private set

    /** Wie in der Suche: Nur die Antwort auf das juengste Laden zaehlt. */
    private var ladeNummer = 0
    private val geladen = MutableStateFlow(0)

    /** Wahr, wenn danach der Stand von eben da steht. */
    suspend fun laden(nachladen: Boolean = false): Boolean {
        val nr = ++ladeNummer
        if (nachladen) aktualisiert = true
        try {
            val neu = holen()
            if (nr != ladeNummer) return false
            stand = neu
            veraltet = false
            fehler = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nr != ladeNummer) return false
            val m = Meldung.aus(e)
            fehler = m.text
            // Abgelehnt (keine Rechte mehr): Die geladene Akte bleibt nicht stehen,
            // und eine alte Meldung steht nicht ueber der Ablehnung.
            if (m.code == "42501") {
                stand = null
                meldung = null
            }
        }
        laedt = false
        aktualisiert = false
        geladen.value = nr
        return fehler == null
    }

    /** Laedt neu und wartet, bis dieser Stand oder ein juengerer da ist. */
    private suspend fun neuGeladen(): Boolean {
        val ab = ladeNummer + 1
        neuLaden()
        geladen.first { it >= ab }
        return fehler == null
    }

    /**
     * Die Seite hat nach dem Laden keinen Stand (abgelehnt, 42501): Ihre Blaetter
     * schliessen (blattErlaubt). Nicht waehrend des ersten Ladens, auch nicht
     * nach einem Prozessende, und nicht bei einem Netzfehler mit stehendem Stand.
     */
    val ohneStand: Boolean get() = stand == null && !laedt

    /** Erhoeht von meldungVergessen: Ein spaeter Erfolg einer Aktion kommt dann nicht mehr. */
    private var vergessen = 0

    /**
     * Wer weitergeht, findet die Meldung bei der Rueckkehr nicht mehr vor - auch
     * keinen Erfolg, dessen Antwort erst danach kommt. Eine Ablehnung steht
     * trotzdem oben, sonst verschwaende sie spurlos.
     */
    fun meldungVergessen() {
        meldung = null
        vergessen++
    }

    /** Der Erfolg aus einem Blatt. `gesehen`: Der Haken stand da, dann wird er nur noch vorgelesen. */
    fun melden(text: String, gesehen: Boolean) {
        meldung = Hinweis(true, text, still = gesehen)
    }

    /** Beim Erscheinen der Seite: das erste Mal mit Ladekreis, danach still. */
    fun erscheinen() = neuLaden()

    fun vonHand() {
        scope.launch { laden(nachladen = true) }
    }

    /**
     * Ein Schreiben aus einem Blatt: `erfolg` ist die Meldung dazu, `vielleicht` steht am Knopf, wenn die Antwort
     * fehlt. Die Seite laedt immer neu: Eine Ablehnung kommt meist, weil sich inzwischen etwas geaendert hat (23514),
     * und ohne Rechte (42501) nimmt das Neuladen die Seite weg.
     */
    protected suspend fun schreibe(erfolg: String, vielleicht: String, aufruf: suspend () -> Schreibergebnis<Unit>): Knopfstand {
        val e = aufruf()
        veraltet = true
        // Fehlt die Antwort, gilt ein zweiter Versuch dem neuen Stand: Der steht da, bevor der Knopf wieder frei ist.
        if (e is Schreibergebnis.Fehler && e.ohneAntwort) neuGeladen() else neuLaden()
        return when (e) {
            is Schreibergebnis.Ok -> Knopfstand.Geschafft(erfolg)
            is Schreibergebnis.Fehler -> abgelehnt(if (e.ohneAntwort) MitgliederLogik.ohneAntwort(vielleicht) else e.meldung, e.ohneAntwort)
        }
    }

    protected fun neuLaden() {
        scope.launch { laden() }
    }

    /** Der Grund steht am Knopf. Der Erfolg eines Versuchs davor stuende sonst weiter auf der Seite dahinter. */
    protected fun abgelehnt(grund: String, ohneAntwort: Boolean = false): Knopfstand {
        if (meldung?.ok == true) meldung = null
        return Knopfstand.Gescheitert(Knopffehler(grund, ohneAntwort = ohneAntwort))
    }

    /**
     * Eine Aktion nach einer Rueckfrage: Erfolg und Fehler stehen oben auf der
     * Seite, und sie laedt neu - auch nach einer Ablehnung, denn die kommt
     * meist, weil sich inzwischen etwas geaendert hat (23514).
     */
    protected fun aktion(erfolg: String, aufruf: suspend () -> Schreibergebnis<Unit>) {
        if (arbeitet) return
        arbeitet = true
        val nr = vergessen
        scope.launch {
            try {
                when (val e = aufruf()) {
                    is Schreibergebnis.Ok -> {
                        if (nr == vergessen) meldung = Hinweis(true, erfolg)
                        laden()
                    }
                    is Schreibergebnis.Fehler -> if (e.ohneAntwort) {
                        // Der Satz schickt auf den neuen Stand, also steht der zuerst da, und solange kein alter Erfolg.
                        meldung = null
                        val frisch = neuGeladen()
                        if (!ohneStand) meldung = Hinweis(false, if (frisch) MitgliederLogik.SEITE_OFFEN else MitgliederLogik.SEITE_ALT)
                    } else {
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

    /** Ziehen zum Aktualisieren oder "Noch einmal" laeuft. */
    var aktualisiert by mutableStateOf(false)
        private set

    private var lauf: Job? = null
    private var nummer = 0

    fun erscheinen() = starten(sofort = true)

    fun suchen(text: String) {
        if (text == suche) return
        suche = text
        starten(sofort = false)
    }

    fun vonHand() = starten(sofort = true, vonHand = true)

    private fun starten(sofort: Boolean, vonHand: Boolean = false) {
        lauf?.cancel()
        val nr = ++nummer
        val text = suche
        sucht = true
        aktualisiert = vonHand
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
                if (nr == nummer) {
                    val m = Meldung.aus(e)
                    fehler = m.text
                    // Abgelehnt (keine Rechte mehr): auch die Treffer bleiben nicht stehen.
                    if (m.code == "42501") personen = null
                }
            }
            if (nr == nummer) {
                sucht = false
                aktualisiert = false
            }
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

    /**
     * Ein Blatt gehoert zur Mitgliedschaft beim Oeffnen (`mitgliedschaftId`).
     * Ist sie nach einem Neuladen nicht mehr die juengste, passen Saetze und
     * Schalter des Blatts nicht mehr: Es schreibt nicht, sondern schliesst.
     */
    fun veraltet(mitgliedschaftId: String?): Boolean = stand != null && mitgliedschaft?.id != mitgliedschaftId

    /** Das Blatt schliesst wegen einer neueren Mitgliedschaft: ein kurzer Satz oben. */
    fun blattVeraltet() {
        meldung = Hinweis(false, MitgliederLogik.MITGLIEDSCHAFT_NEU)
    }

    suspend fun ausgeben(mitgliedschaftId: String, ohneForderung: Boolean): Knopfstand {
        if (veraltet(mitgliedschaftId)) return abgelehnt(MitgliederLogik.MITGLIEDSCHAFT_NEU)
        return schreibe("Schlüssel ausgegeben.", MitgliederLogik.AUSGEBEN_OFFEN) { quelle.schluesselSetzen(mitgliedschaftId, schluessel = true, ohneForderung = ohneForderung) }
    }

    /** Die Rueckfragen geben die Mitgliedschaft beim Oeffnen mit, nicht die nach einem Neuladen. */
    fun zuruecknehmen(mitgliedschaftId: String) =
        aktion("Schlüssel zurückgenommen.") { quelle.schluesselSetzen(mitgliedschaftId, schluessel = false, ohneForderung = false) }

    /** Den gezeigten Hinweis abhaken (`art` ist hinweisArt aus schluesselStand). */
    fun abhaken(art: String?, mitgliedschaftId: String) =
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
    suspend fun bilden(mitgliedschaftId: String, partner: PersonZeile, beitragsartId: String, korrektur: Boolean): Knopfstand {
        if (veraltet(mitgliedschaftId)) return abgelehnt(MitgliederLogik.MITGLIEDSCHAFT_NEU)
        val b = try {
            quelle.akte(partner.id).mitgliedschaften.firstOrNull()?.id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Wie nach einem Schreiben: neu laden, ohne Rechte (42501) nimmt das die Akte weg.
            neuLaden()
            return abgelehnt(Meldung.aus(e).text)
        } ?: return abgelehnt("${partner.name} hat keine Mitgliedschaft.")
        return schreibe("Beitragsgemeinschaft gebildet.", MitgliederLogik.BILDEN_OFFEN) { quelle.gemeinschaftBilden(mitgliedschaftId, b, beitragsartId, korrektur) }
    }

    /** Die Gemeinschaft, die beim Oeffnen der Rueckfrage dastand. */
    fun aufloesen(gemeinschaftId: String) = aktion("Beitragsgemeinschaft aufgelöst.") { quelle.gemeinschaftAufloesen(gemeinschaftId) }

    fun entsperren(mandatId: String) = aktion("Sperre aufgehoben.") { quelle.mandatEntsperren(mandatId) }
}

// ---- Eine Forderung ---------------------------------------------------------------

/** Die Zahlung, die jemand zuruecknehmen will (ruecknehmbare_zahlung_id), und der Stand der Forderung dazu. */
data class Ruecknahme(val zahlungId: String, val stand: String) : Serializable

class ForderungModell(
    val quelle: MitgliederQuelle,
    val forderungId: String,
    bereich: CoroutineScope? = null,
) : SeitenModell<ForderungAkte>(bereich) {
    override suspend fun holen() = quelle.forderung(forderungId)

    /**
     * Nimmt genau die Zahlung zurueck, die beim Tipp auf der Seite stand. Lehnt
     * die Datenbank ab, etwa weil es inzwischen eine andere Buchung gibt, steht
     * ihr Satz im Blatt und die Seite laedt den neuen Stand; ein zweiter Versuch
     * nimmt trotzdem nicht die neue, ungesehene Buchung.
     */
    suspend fun zuruecknehmen(grund: String, gemeint: Ruecknahme): Knopfstand =
        schreibe(MitgliederLogik.zurueckgenommenMeldung(gemeint.stand), MitgliederLogik.zuruecknehmenOffen(gemeint.stand)) {
            quelle.zahlungZuruecknehmen(forderungId, gemeint.zahlungId, grund)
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
    suspend fun staffelSpeichern(art: Beitragsart, eingaben: List<StaffelEingabe>): Knopfstand {
        MitgliederLogik.staffelPruefen(eingaben)?.let { return abgelehnt(it) }
        return schreibe("Anteil im Eintrittsjahr gespeichert.", MitgliederLogik.STAFFEL_OFFEN) { quelle.staffelSetzen(art.id, MitgliederLogik.staffel(eingaben)) }
    }
}

// ---- Rechtstexte ------------------------------------------------------------------

/**
 * Was ein Blatt veroeffentlichen oder speichern will. `vorher` ist die Fassung beim Oeffnen, `id` gibt es nur beim
 * Bearbeiten. `ersetzt`: die Fassung, die in der Rueckfrage stand.
 */
data class Fassungsentwurf(
    val code: String,
    val vorher: Int?,
    val id: String?,
    val titel: String,
    val text: String,
    val giltFuer: String,
    val ersetzt: Int?,
)

class RechtstexteModell(
    val quelle: MitgliederQuelle,
    bereich: CoroutineScope? = null,
) : SeitenModell<List<RechtstextGruppe>>(bereich) {
    override suspend fun holen() = Verwaltung.rechtstextGruppen(quelle.rechtstexte())

    /** Eine Fassung, wo auch immer sie steht (zum Lesen). */
    fun fassung(id: String): RechtstextFassung? =
        stand.orEmpty().flatMap { listOfNotNull(it.aktiv) + it.fruehere }.firstOrNull { it.id == id }

    private fun aktiv(code: String): RechtstextFassung? = stand?.firstOrNull { it.code == code }?.aktiv

    /** Ob `e` schon gilt. Null: Das Nachsehen scheiterte. Verschwinden kann ein Text nicht, dann war die Antwort keine. */
    private suspend fun gilt(e: Fassungsentwurf): Boolean? {
        if (!laden()) return null
        val aktiv = aktiv(e.code)
        if (aktiv == null && (e.vorher != null || e.ersetzt != null)) return null
        return MitgliederLogik.entwurfGilt(aktiv, e.vorher, e.id, e.titel, e.text, e.giltFuer)
    }

    private fun gespeichert(e: Fassungsentwurf) = Knopfstand.Geschafft(if (e.id == null) "Die neue Fassung gilt jetzt." else "Text gespeichert.")

    /**
     * Legt eine neue Fassung an oder aendert die geltende (`id`). Nach jedem Fehler sieht die App nach: Gilt genau
     * dieser Entwurf, hat es doch geklappt, jetzt oder beim Versuch davor. Hat inzwischen jemand anderes den Text
     * geaendert, lehnt die Datenbank ab (23514), und das Blatt bleibt mit den Eingaben offen.
     *
     * Vor einer neuen Fassung sieht sie immer nach: Sonst entstuende derselbe Text ein zweites Mal, wenn ein Versuch
     * davor ohne Antwort blieb - auch einer aus einem Blatt, das inzwischen zu war, oder vor dem Ende der App.
     * Und sie ersetzt nur die Fassung, die in der Rueckfrage stand (ganz dicht macht das erst die Datenbank, TCM-138).
     */
    suspend fun speichern(e: Fassungsentwurf): Knopfstand {
        if (e.id == null) {
            val gilt = gilt(e) ?: return abgelehnt(fehler ?: MitgliederLogik.FASSUNG_OFFEN, ohneAntwort = true)
            if (gilt) return gespeichert(e)
            val jetzt = aktiv(e.code)?.fassung
            if (jetzt != null && jetzt != e.ersetzt) return abgelehnt(MitgliederLogik.fassungNeuer(jetzt))
        }
        val r = if (e.id == null) quelle.rechtstextAnlegen(e.code, e.titel, e.text, e.giltFuer) else quelle.rechtstextAendern(e.id, e.vorher, e.titel, e.text)
        return when {
            r !is Schreibergebnis.Fehler -> gespeichert(e).also { neuLaden() }
            gilt(e) == true -> gespeichert(e)
            r.ohneAntwort -> abgelehnt(if (e.id == null) MitgliederLogik.FASSUNG_OFFEN else MitgliederLogik.TEXT_OFFEN, ohneAntwort = true)
            else -> abgelehnt(r.meldung)
        }
    }
}
