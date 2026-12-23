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
 * Antwort auf ein Speichern aus dem Blatt mit der Kennung `blatt`: `fehler`
 * null heisst, es hat geklappt. `oben` ist die Meldung, die ersatzweise oben
 * auf der Seite steht, weil das Blatt bei der Antwort nicht zu sehen war.
 */
class BlattAntwort(val blatt: String, val fehler: String?, val oben: Hinweis?)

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

    /** Wie in der Suche: Nur die Antwort auf das juengste Laden zaehlt. */
    private var ladeNummer = 0

    suspend fun laden(nachladen: Boolean = false) {
        val nr = ++ladeNummer
        if (nachladen) aktualisiert = true
        try {
            val neu = holen()
            if (nr != ladeNummer) return
            stand = neu
            fehler = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nr != ladeNummer) return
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

    /** Ein Speichern aus einem Blatt laeuft: Das Blatt ist gesperrt, auch nach einer Drehung. */
    var blattLaeuft by mutableStateOf(false)
        private set

    /** Die Antwort auf das letzte Speichern, bis das Blatt mit ihrer Kennung sie abholt. */
    var blattAntwort by mutableStateOf<BlattAntwort?>(null)
        private set

    /** Die Kennungen der Blaetter, die gerade zu sehen sind (rememberBlattSpeichern). */
    private val sichtbar = mutableSetOf<String>()

    internal fun blattZeigt(blatt: String) {
        sichtbar += blatt
    }

    internal fun blattWeg(blatt: String) {
        sichtbar -= blatt
    }

    /**
     * Das Speichern eines Blatts, im Modell statt im Blatt: Es uebersteht eine
     * Drehung, und das wiederhergestellte Blatt (gleiche Kennung, per
     * rememberSaveable) sieht `blattLaeuft` und holt die Antwort ab - auch wenn
     * sie genau zwischen Abbau und Wiederaufbau kam. Ist das Blatt bei der
     * Antwort nicht zu sehen, steht eine Ablehnung zusaetzlich oben auf der
     * Seite: Kommt das Blatt nicht wieder (Seite verlassen), geht sie so nicht
     * verloren; kommt es wieder, nimmt es sie von dort zu sich. Ein Erfolg
     * steht ohnehin oben (schreibe).
     */
    fun blattSpeichern(blatt: String, aufruf: suspend () -> String?) {
        if (blattLaeuft) return
        blattLaeuft = true
        scope.launch {
            val f = try {
                aufruf()
            } finally {
                blattLaeuft = false
            }
            val oben = if (f != null && blatt !in sichtbar) Hinweis(false, f).also { meldung = it } else null
            blattAntwort = BlattAntwort(blatt, f, oben)
        }
    }

    fun blattAntwortAbgeholt(a: BlattAntwort) {
        if (blattAntwort === a) blattAntwort = null
        if (a.oben != null && meldung === a.oben) meldung = null
    }

    /** Beim Erscheinen der Seite: das erste Mal mit Ladekreis, danach still. */
    fun erscheinen() {
        scope.launch { laden() }
    }

    fun vonHand() {
        scope.launch { laden(nachladen = true) }
    }

    /**
     * Ein Schreiben aus einem Blatt: Klappt es, steht `erfolg` oben; sonst kommt
     * der Satz der Datenbank zurueck und das Blatt bleibt offen. Die Seite laedt
     * in beiden Faellen neu: Eine Ablehnung kommt meist, weil sich inzwischen
     * etwas geaendert hat (23514), und ohne Rechte (42501) nimmt das Neuladen
     * die Seite weg.
     */
    protected suspend fun schreibe(erfolg: String, aufruf: suspend () -> Schreibergebnis<Unit>): String? {
        val e = aufruf()
        if (e is Schreibergebnis.Ok) meldung = Hinweis(true, erfolg)
        scope.launch { laden() }
        return (e as? Schreibergebnis.Fehler)?.meldung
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

    suspend fun ausgeben(mitgliedschaftId: String, ohneForderung: Boolean): String? {
        if (veraltet(mitgliedschaftId)) return MitgliederLogik.MITGLIEDSCHAFT_NEU
        return schreibe("Schlüssel ausgegeben.") { quelle.schluesselSetzen(mitgliedschaftId, schluessel = true, ohneForderung = ohneForderung) }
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
    suspend fun bilden(mitgliedschaftId: String, partner: PersonZeile, beitragsartId: String, korrektur: Boolean): String? {
        if (veraltet(mitgliedschaftId)) return MitgliederLogik.MITGLIEDSCHAFT_NEU
        val b = try {
            quelle.akte(partner.id).mitgliedschaften.firstOrNull()?.id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Wie nach einem Schreiben: neu laden, ohne Rechte (42501) nimmt das die Akte weg.
            scope.launch { laden() }
            return Meldung.aus(e).text
        } ?: return "${partner.name} hat keine Mitgliedschaft."
        return schreibe("Beitragsgemeinschaft gebildet.") { quelle.gemeinschaftBilden(mitgliedschaftId, b, beitragsartId, korrektur) }
    }

    /** Die Gemeinschaft, die beim Oeffnen der Rueckfrage dastand. */
    fun aufloesen(gemeinschaftId: String) = aktion("Beitragsgemeinschaft aufgelöst.") { quelle.gemeinschaftAufloesen(gemeinschaftId) }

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
     * Nimmt genau die Zahlung zurueck, die beim Oeffnen des Blatts zu sehen war
     * (`zahlungId` aus ruecknehmbare_zahlung_id, `standBeimOeffnen` fuer die
     * Meldung). Lehnt die Datenbank ab, etwa weil es inzwischen eine andere
     * Buchung gibt, steht ihr Satz im Blatt und die Seite laedt den neuen Stand;
     * ein zweiter Versuch nimmt trotzdem nicht die neue, ungesehene Buchung.
     */
    suspend fun zuruecknehmen(grund: String, zahlungId: String?, standBeimOeffnen: String): String? =
        schreibe(MitgliederLogik.zurueckgenommenMeldung(standBeimOeffnen)) {
            quelle.zahlungZuruecknehmen(forderungId, zahlungId, grund)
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
    suspend fun aendern(id: String, fassung: Int?, titel: String, text: String): String? =
        schreibe("Text gespeichert.") { quelle.rechtstextAendern(id, fassung, titel, text) }
}
