/*
 * Getraenke (apps/mobile/app/(tabs)/verein/(reiter)/getraenke.tsx), ein Reiter von "Verein"
 *
 * Wie Bildschirme/Verein/GetraenkeAnsicht.swift der iOS-App: oben "Dein
 * Monat" als blaue Karte mit der Summe, darunter je Kategorie eine graue
 * Leiste und die Artikel mit Symbolkreis und Mengen-Kapsel. Man sammelt,
 * was man genommen hat, und traegt es ueber die Leiste unten auf einmal ein.
 * Gebucht wird dabei je Artikel (entnahme_buchen), es gibt keinen
 * Sammelauftrag. Den Preis legt die Datenbank fest, deshalb laedt das Eintragen
 * zuerst die Karte neu und bucht nur, wenn der Betrag am Knopf noch stimmt.
 * Schlaegt einer fehl, sagt der Grund ueber der Leiste welcher,
 * und er bleibt zum erneuten Versuch gewaehlt. Waehrend des Sendens ist die
 * Karte gesperrt. Klappt alles, bietet eine Leiste acht Sekunden lang
 * "Rückgängig" fuer genau die Entnahmen an, die eben angelegt wurden.
 *
 * Fehlt die Antwort, ist vielleicht schon gebucht, und noch einmal kostete
 * doppelt: Der Artikel bleibt nicht gewaehlt, und der Grund fuehrt zu den
 * Entnahmen. Zuruecknehmen darf man wiederholen; ob es gewirkt hat, sagt die
 * neu geladene Entnahme (storniert_am).
 *
 * "Zuletzt" (hinter "Dein Monat", eigenes Ziel im Graph) zeigt die eigenen Entnahmen des Monats; zuruecknehmen geht nur im
 * Stornofenster (stornierbar_bis aus meine_entnahmen). Ein Takt alle 30 Sekunden blendet
 * den Knopf rechtzeitig aus - sonst tippt jemand nach zwanzig Minuten auf
 * etwas, das die Datenbank abweist.
 *
 * GetraenkeModell laedt und schreibt, GetraenkeSeite zeichnet nur - so
 * entstehen die Bildschirmfotos ohne Netz.
 */

package de.tcmuckensturm.app.bildschirme.verein

import android.os.SystemClock
import androidx.compose.runtime.collectAsState
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.GrossStil
import de.tcmuckensturm.app.bildschirme.Knopfaufschrift
import de.tcmuckensturm.app.bildschirme.Knopfbild
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.konto.MeldungZeigen
import de.tcmuckensturm.app.bildschirme.ladezustand
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.bildschirme.plaetze.NACHSEHEN
import de.tcmuckensturm.app.daten.GetraenkeQuelle
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.kern.Korbsumme
import kotlinx.coroutines.withTimeoutOrNull
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RUECKGAENGIG_FRIST
import de.tcmuckensturm.app.bildschirme.RueckgaengigLeiste
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.schluckeTipps
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.togetherWith
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.tween
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.draw.clip
import androidx.compose.runtime.key
import androidx.compose.material3.Icon
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.kern.EintragErgebnis
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Getraenke
import de.tcmuckensturm.kern.Getraenkekorb
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.launch

data class GetraenkeInhalt(
    val karte: List<Getraenk>,
    /** null bis zur erneuten Abfrage einer unbestätigten Entnahme. */
    val buchungen: List<EigenesGetraenk>?,
    /** Der Monat dieser Entnahmen, "2026-12". */
    val monat: String,
) {
    /** Unter einem anderen Monat stehen sie nie. */
    fun im(jetzt: Instant): GetraenkeInhalt = if (monat == VereinLogik.monat(jetzt)) this else copy(buchungen = null)
}

/** Was unter "Zuletzt" kurz hervorgehoben ist (U16). */
sealed interface Hervorhebung {
    fun trifft(id: String): Boolean

    /** alles, was es vor dem Eintragen nicht gab */
    data class Neu(val vorher: Set<String>) : Hervorhebung {
        override fun trifft(id: String) = id !in vorher
    }

    /** die eine zurueckgenommene Zeile */
    data class Eine(val id: String) : Hervorhebung {
        override fun trifft(id: String) = id == this.id
    }
}

/**
 * Was "Rückgängig" zuruecknimmt: genau die eben angelegten Entnahmen, je Kennung der Posten ("2× Wasser").
 * `bis`: Ende der Frist (uptimeMillis); null, solange noch niemand die Leiste gesehen hat.
 * `fristen`: so lange nimmt die Datenbank sie zurueck, je Kennung; fehlt, bis das geladen ist.
 */
data class Rueckgaengig(
    val entnahmen: Map<String, String>,
    val nummer: Long = System.nanoTime(),
    val bis: Long? = null,
    val fristen: Map<String, String> = emptyMap(),
) {
    /** Zusammen gehen sie nur, solange jede noch geht. */
    val stornierbarBis: String? get() = entnahmen.keys.mapNotNull { fristen[it] }.minOrNull()
    val text: String get() = "Eingetragen: ${entnahmen.values.joinToString()}."
}

data class GetraenkeStand(
    val inhalt: GetraenkeInhalt? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    /** Eine Aktion laeuft. Die anderen Knoepfe sind so lange gesperrt, zeigen aber nichts davon. */
    val laeuft: Boolean = false,
    /** Was kein Knopf zeigt; steht, bis eine der beiden Seiten es gemeldet hat. */
    val meldung: Hinweis? = null,
    val markiert: Hervorhebung? = null,
    val fehlgeschlagen: Set<String> = emptySet(),
    /** Nach dem Eintragen: acht Sekunden "Rückgängig" fuer genau diese Buchungen. */
    val rueckgaengig: Rueckgaengig? = null,
    /** Die Entnahmen sind nach der letzten Aktion geladen. */
    val frisch: Boolean = false,
) {
    /** Was "Rückgängig" jetzt anbietet. Ist das Stornofenster vorbei, nichts mehr. */
    fun angebot(jetzt: Instant): Rueckgaengig? = rueckgaengig?.takeUnless { r ->
        // Im neuen Monat fehlt die Entnahme in der Liste, die Frist gilt trotzdem.
        val vorbei = r.stornierbarBis != null && !Getraenke.canVoidSelf(null, r.stornierbarBis, jetzt)
        vorbei || r.bis == null && inhalt?.buchungen.orEmpty().any {
            // Eben erst gebucht und noch nicht geladen, fehlt die Frist nur noch.
            it.id in r.entnahmen && (frisch || it.stornierbarBis != null) && !Getraenke.canVoidSelf(it.storniertAm, it.stornierbarBis, jetzt)
        }
    }
}

/** "Rückgängig" brach bei dieser Kennung ab. Was davon zurueckgenommen ist, kann sich danach noch aendern. */
private class Abbruch(val entnahmen: Map<String, String>, val bei: String, val fehler: Schreibergebnis.Fehler)

/** Je Knopf ein Vorgang. Im Modell, damit er Drehen und den Weg zwischen Karte und "Zuletzt" uebersteht. */
class GetraenkeVorgaenge {
    val eintragen = Knopfvorgang()
    val rueckgaengig = Knopfvorgang()

    /** "Zurücknehmen", je Entnahme */
    internal val zeilen = mutableMapOf<String, Knopfvorgang>()

    fun zeile(id: String): Knopfvorgang = zeilen.getOrPut(id) { Knopfvorgang() }

    internal val karte = listOf(eintragen, rueckgaengig)
    internal val alle: List<Knopfvorgang> get() = zeilen.values + karte

    /** Unten ueber der Karte steht ein Grund. */
    internal val grundUnten: Boolean get() = eintragen.grund != null || rueckgaengig.grund != null
}

/** Wie geladen wird: das erste Mal mit Ladekreis, per Ziehen mit Anzeige, sonst still. */
enum class Ladeart { ERSTES, NACHLADEN, STILL }

class GetraenkeModell(
    private val daten: GetraenkeQuelle,
    private val zustand: VereinZustand,
    val uhr: () -> Instant = Instant::now,
) : ViewModel() {
    var stand by mutableStateOf(GetraenkeStand())
        private set

    val vorgaenge = GetraenkeVorgaenge()

    private var markeAus: Job? = null
    private var rueckgaengigAus: Job? = null
    private var anfrage = 0
    private var kartenanfrage = 0

    /** Der Monat der juengsten Anfrage, auch wenn sie noch laeuft. */
    private var angefragt = ""

    /** Ob das eingetragen ist, blieb ohne Antwort, und noch niemand hat bei den Entnahmen nachgesehen: "2× Wasser". */
    private var offen = emptyList<String>()

    /** Ob das zurueckgenommen ist, blieb ohne Antwort, und seitdem kam keine neue Liste. */
    private val unbestaetigt = mutableSetOf<String>()

    /** Sicher zurueckgenommen, gleich ob einzeln, ueber "Rückgängig" oder laut einer neuen Liste. */
    private val zurueckgenommen = mutableSetOf<String>()

    /** Woraus der Grund an "Rückgängig" entsteht. */
    private var abbruch: Abbruch? = null

    /** Bestaetigt und schon mitgezaehlt, aber noch nicht geladen: Den Betrag legt die Datenbank fest. */
    private var vorlaeufig = false

    init {
        laden(Ladeart.ERSTES)
    }

    override fun onCleared() = vorgaenge.alle.forEach { it.beenden() }

    fun laden(art: Ladeart) {
        // Jede Aktion laedt am Ende selbst, und wonach sie entscheidet, soll keine juengere Anfrage ersetzen.
        if (stand.laeuft) {
            if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
            return
        }
        viewModelScope.launch {
            hole(art) {
                // Was eine Zeile sagte, sagt jetzt die Zeile selbst.
                vorgaenge.zeilen.values.forEach { if (it.gelesen) it.hinfaellig() }
                // Wer selbst neu laedt, hat ein Nein gelesen. Was an der Karte offen ist, bleibt bis [gesehen].
                if (art == Ladeart.NACHLADEN) vorgaenge.karte.forEach { if (it.gelesen && it.grund?.ohneAntwort != true) it.hinfaellig() }
            }
        }
    }

    /** Auch wer die Seite ueber Mitternacht offen laesst, bekommt den neuen Monat, und mit einer Anfrage. */
    fun neuerMonat() {
        if (angefragt != VereinLogik.monat(uhr())) laden(Ladeart.STILL)
    }

    /** Nach einer Aktion. Scheitert es, faellt das nur auf, wenn ohne neue Liste etwas fehlt. */
    private fun ladeNach(): Job {
        stand = stand.copy(frisch = false)
        return viewModelScope.launch { hole(Ladeart.STILL, leise = true) }
    }

    /** `gezeigt` laeuft, sobald die Entnahmen neu dastehen: Bis die Karte kommt, kann schon wieder etwas offen sein. */
    private suspend fun hole(art: Ladeart, leise: Boolean = false, gezeigt: () -> Unit = {}) {
        val nummer = ++anfrage
        val monat = VereinLogik.monat(uhr()).also { angefragt = it }
        if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
        if (!leise) viewModelScope.launch { ladeName(zustand, daten::meinName) }
        // Karte und Entnahmen gelten jede fuer sich sofort, auch wenn die andere haengt oder nicht laedt.
        val karte = viewModelScope.async { ladeKarte() }
        try {
            val buchungen = daten.eigeneGetraenke()
            if (nummer != anfrage) return
            zeige(buchungen, monat)
            gezeigt()
            karte.await()
            if (nummer == anfrage) stand = stand.copy(inhalt = GetraenkeInhalt(zustand.karte, buchungen, monat), fehler = null)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nummer == anfrage) {
                if (vorlaeufig) stand = stand.copy(inhalt = stand.inhalt?.copy(buchungen = null))
                if (!leise || stand.inhalt?.im(uhr())?.buchungen == null) stand = stand.copy(fehler = Meldung.aus(e).text)
            }
        } finally {
            if (nummer == anfrage) stand = stand.copy(laedt = false, aktualisiert = false)
        }
    }

    /** Eine aeltere Antwort, die spaeter kommt, ersetzt die juengere Karte nicht. */
    private suspend fun ladeKarte() {
        val nummer = ++kartenanfrage
        val karte = daten.getraenkekarte()
        if (nummer != kartenanfrage) return
        zustand.karte = karte
        stand = stand.copy(inhalt = stand.inhalt?.copy(karte = karte))
    }

    private fun zeige(buchungen: List<EigenesGetraenk>, monat: String) {
        val fristen = buchungen.mapNotNull { b -> b.stornierbarBis?.let { b.id to it } }
        val r = stand.rueckgaengig?.let { it.copy(fristen = it.fristen + fristen) }
        stand = stand.copy(inhalt = stand.inhalt?.copy(buchungen = buchungen, monat = monat), frisch = true, rueckgaengig = r)
        vorlaeufig = false
        val ids = buchungen.map { it.id }.toSet()
        // Was in der Liste fehlt, etwa aus dem Monat davor, bleibt offen. Eine Zeile hat es nicht mehr.
        unbestaetigt -= ids
        vorgaenge.zeilen.entries.removeIf { (id, v) -> (id !in ids && !v.laeuft).also { if (it) v.beenden() } }
        val zurueck = buchungen.filter { it.storniertAm != null }.map { it.id }.toSet()
        zurueck.forEach { vorgaenge.zeilen[it]?.hinfaellig() }
        bestaetigt(zurueck)
    }

    /** Zurueckgenommen: "Rückgängig" bietet es nicht mehr an, und sein Bericht nennt es nicht mehr als Fehlschlag. */
    private fun bestaetigt(ids: Set<String>) {
        zurueckgenommen += ids
        unbestaetigt -= ids
        if (!vorgaenge.rueckgaengig.laeuft) {
            stand = stand.copy(rueckgaengig = stand.rueckgaengig?.let { it.copy(entnahmen = it.entnahmen - ids) }?.takeIf { it.entnahmen.isNotEmpty() })
        }
        berichtigen()
    }

    /** Null, wenn von "Rückgängig" nichts mehr aussteht. */
    private fun bericht(a: Abbruch): Knopffehler? {
        val aus = a.entnahmen - zurueckgenommen
        if (aus.isEmpty()) return null
        val (offen, noch) = aus.entries.partition { it.key in unbestaetigt }
        val nein = noch.map { (id, posten) -> if (id == a.bei && !a.fehler.ohneAntwort) "$posten (${a.fehler.meldung.removeSuffix(".")})" else posten }
        val text = VereinLogik.rueckgaengigBericht(offen.map { it.value }, nein, fertig = (a.entnahmen - aus.keys).values.toList())
        return Knopffehler(text, ohneAntwort = offen.isNotEmpty(), sofort = true)
    }

    /** Der Grund an "Rückgängig" sagt immer, was gerade gilt. */
    private fun berichtigen() {
        val grund = vorgaenge.rueckgaengig.grund ?: return
        val neu = bericht(abbruch ?: return) ?: return vorgaenge.rueckgaengig.hinfaellig()
        grund.text = neu.text
        grund.ohneAntwort = neu.ohneAntwort
    }

    /** Er stand schon am Knopf, und lange genug: Eine Karte, die gerade ausblendet, liest niemand mehr. Unter "Zuletzt" sieht man ihre Gruende nicht. */
    private val Knopfvorgang.gelesen: Boolean get() = steht === grund && !ungelesen

    /** Der Grund gilt nicht mehr, auch wenn ihn noch niemand lesen konnte. */
    private fun Knopfvorgang.hinfaellig() {
        ungelesen = false
        fehlerVerwerfen()
    }

    /** "Zuletzt" ist vorn und zeigt Entnahmen, die nach allem geladen sind: Das beantwortet, was an der Karte zu lesen war. */
    fun gesehen() {
        if (vorgaenge.eintragen.gelesen) offen = emptyList()
        vorgaenge.karte.forEach { if (it.gelesen) it.hinfaellig() }
    }

    /** Auf dem Weg zu den Entnahmen. Neu geladen wird nur, wenn dort etwas nachzusehen ist. */
    fun nachsehen() {
        if (unbestaetigt.isNotEmpty() || vorgaenge.alle.any { it.grund != null }) laden(Ladeart.STILL)
    }

    fun aendern(id: String, um: Int) {
        // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu.
        if (stand.laeuft) return
        vorgaenge.eintragen.run {
            freigeben()
            // Dass vielleicht schon gebucht ist, bleibt stehen, bis jemand nachsieht.
            if (grund?.ohneAntwort != true) fehlerVerwerfen()
        }
        stand = stand.copy(fehlgeschlagen = stand.fehlgeschlagen - id)
        zustand.korb = Getraenke.changeBasket(zustand.korb, id, um)
    }

    /** Immer nur eine Aktion. Ein gelesenes Nein an einem anderen Knopf geht damit, Offenes bleibt offen. */
    private fun tun(vorgang: Knopfvorgang, arbeit: suspend () -> Knopfstand) {
        if (stand.laeuft) return
        vorgang.senden {
            stand = stand.copy(laeuft = true)
            vorgaenge.alle.forEach { if (it !== vorgang && it.steht === it.grund && it.grund?.ohneAntwort != true) it.fehlerVerwerfen() }
            try {
                arbeit()
            } finally {
                stand = stand.copy(laeuft = false)
            }
        }
    }

    /** Was bei einem Versuch davor ohne Antwort blieb, steht bei jedem Grund mit dabei, bis jemand nachsieht. */
    private fun gescheitert(f: Knopffehler) = Knopfstand.Gescheitert(
        if (offen.isEmpty()) f else Knopffehler("${VereinLogik.entnahmeOffen(offen, "eingetragen")} ${f.text}".trim(), ohneAntwort = true, sofort = true),
    )

    /** Laedt die Karte neu. Null: Was am Knopf stand, stimmt noch. */
    private suspend fun betragPruefen(korb: Getraenkekorb, amKnopf: Korbsumme<Getraenk>): Knopfstand? {
        val posten = amKnopf.lines.map { "${korb[it.id]}× ${it.name ?: "Getränk"}" }
        try {
            ladeKarte()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val m = Meldung.aus(e)
            return gescheitert(Knopffehler(VereinLogik.nichtEingetragen(posten, m.text), erneut = m.ohneAntwort, erstLesen = true))
        }
        val jetzt = Getraenke.basketSummary(zustand.karte, korb)
        val gleich = jetzt.lines.associate { it.id to it.preisCent } == amKnopf.lines.associate { it.id to it.preisCent }
        if (gleich && jetzt.count == amKnopf.count && jetzt.totalCents == amKnopf.totalCents) return null
        val text = VereinLogik.nichtEingetragen(posten, VereinLogik.karteGeaendert(amKnopf.totalCents, jetzt.totalCents))
        return gescheitert(Knopffehler(text, sofort = true, erstLesen = true))
    }

    /** `amKnopf`: was dort zu lesen war. Die geladene Karte kann schon neuer sein. */
    fun eintragen(amKnopf: Korbsumme<Getraenk> = Getraenke.basketSummary(zustand.karte, zustand.korb)) {
        val korb = zustand.korb
        if (amKnopf.count == 0) return
        tun(vorgaenge.eintragen) {
            rueckgaengigAus?.cancel()
            stand = stand.copy(rueckgaengig = null)
            betragPruefen(korb, amKnopf)?.let {
                ladeNach()
                return@tun it
            }
            val gewaehlt = Getraenke.basketSummary(zustand.karte, korb).lines
            val vorher = stand.inhalt?.buchungen?.map { it.id }?.toSet()
            val ergebnisse = mutableListOf<EintragErgebnis>()
            val neue = linkedMapOf<String, String>()
            val gebucht = mutableListOf<EigenesGetraenk>()
            var unklar = false
            // Nacheinander, nicht parallel: die Meldung folgt der Reihenfolge der
            // Karte, und die Datenbank sieht keine gleichzeitigen Buchungen.
            for (a in gewaehlt) {
                val menge = korb[a.id] ?: 0
                val name = a.name ?: "Getränk"
                if (unklar) {
                    ergebnisse += EintragErgebnis(a.id, name, menge, false, "Nicht gesendet")
                    continue
                }
                val r = daten.bucheGetraenk(a.id, menge)
                if (r is Schreibergebnis.Fehler && r.ohneAntwort) {
                    unklar = true
                    offen += "$menge× $name"
                    continue
                }
                if (r is Schreibergebnis.Ok) {
                    neue[r.wert] = "$menge× $name"
                    gebucht += EigenesGetraenk(r.wert, name, menge, (a.preisCent ?: 0) * menge, uhr().toString(), quelle = "app")
                }
                ergebnisse += EintragErgebnis(a.id, name, menge, r.ok, (r as? Schreibergebnis.Fehler)?.meldung)
            }
            val bericht = Getraenke.drinkBatchReport(ergebnisse)
            if (vorher != null && (neue.isNotEmpty() || unklar)) markiere(Hervorhebung.Neu(vorher))
            // Nur abgelehnte und noch nicht gesendete Positionen bleiben im Korb.
            zustand.korb = Getraenke.basketAfterBatch(ergebnisse)
            // Steht die Rueckfrage vom Verlassen noch da, nennt sie nur noch den Rest.
            if (zustand.erinnerung != null) zustand.erinnereAnKorb()
            // Bestaetigtes zaehlt sofort mit. Ist etwas offen, gibt es bis zum Laden keine Summe.
            val geladen = stand.inhalt?.buchungen.takeUnless { unklar }
            val buchungen = geladen?.let { liste -> gebucht.filter { g -> liste.none { it.id == g.id } } + liste }
            if (gebucht.isNotEmpty()) vorlaeufig = true
            stand = stand.copy(fehlgeschlagen = zustand.korb.keys, inhalt = stand.inhalt?.copy(buchungen = buchungen))
            ladeNach()
            when {
                offen.isNotEmpty() || !bericht.ok ->
                    gescheitert(Knopffehler(if (ergebnisse.isEmpty()) "" else bericht.text, sofort = neue.isNotEmpty()))
                // Neben einem Grund, der noch offen ist, gibt es kein zweites „Rückgängig“.
                vorgaenge.rueckgaengig.grund != null -> melde(true, bericht.text)
                else -> {
                    // „Rückgängig“ gilt nur fuer bestaetigte Entnahmen und nur, wenn alles geklappt hat.
                    stand = stand.copy(rueckgaengig = Rueckgaengig(neue))
                    // Ein Balken, der noch nicht da war, kommt nicht mehr: Die Leiste geht gerade.
                    if (vorgaenge.eintragen.mitBalken) Knopfstand.Erfolg else Knopfstand.Ruhe
                }
            }
        }
    }

    /** "Rückgängig" steht da: Erst jetzt laufen die acht Sekunden, und nach einem Neuaufbau laufen sie weiter. */
    fun gezeigt() {
        val r = stand.rueckgaengig?.takeIf { it.bis == null } ?: return
        stand = stand.copy(rueckgaengig = r.copy(bis = SystemClock.uptimeMillis() + RUECKGAENGIG_FRIST))
        rueckgaengigAus = viewModelScope.launch {
            delay(RUECKGAENGIG_FRIST)
            stand = stand.copy(rueckgaengig = null)
        }
    }

    /** "Rückgängig": nimmt die eben eingetragenen Buchungen zurueck, eine nach der anderen. */
    fun rueckgaengig() {
        val r = stand.angebot(uhr()) ?: return run { stand = stand.copy(rueckgaengig = null) }
        tun(vorgaenge.rueckgaengig) {
            rueckgaengigAus?.cancel()
            abbruch = r.entnahmen.keys.firstNotNullOfOrNull { id -> storniere(id)?.let { Abbruch(r.entnahmen, id, it) } }
            stand = stand.copy(rueckgaengig = null)
            abbruch?.let(::bericht)?.let(Knopfstand::Gescheitert) ?: melde(true, "Zurückgenommen.")
        }
    }

    fun zuruecknehmen(id: String) {
        val vorgang = vorgaenge.zeile(id)
        tun(vorgang) {
            val fehler = storniere(id)
            // Ohne Antwort ist es auch im Bericht von "Rückgängig" offen.
            berichtigen()
            if (fehler == null) {
                markiere(Hervorhebung.Eine(id))
                return@tun melde(true, "Zurückgenommen.")
            }
            val text = if (fehler.ohneAntwort) VereinLogik.ZURUECKNEHMEN_OFFEN else fehler.meldung
            // Ist die Zeile nicht mehr zu sehen, sagt es die Seite, die gerade offen ist.
            if (vorgang.imBild()) Knopfstand.Gescheitert(Knopffehler(text, ohneAntwort = fehler.ohneAntwort)) else melde(false, text)
        }
    }

    /**
     * Null: zurueckgenommen. Nach einem Fehler zaehlt, was die Entnahme jetzt sagt: Auch ohne Antwort kann es gewirkt
     * haben, und beim naechsten Versuch weist die Datenbank sie nach Ablauf des Stornofensters trotzdem ab.
     */
    private suspend fun storniere(id: String): Schreibergebnis.Fehler? {
        val fehler = daten.storniereGetraenk(id) as? Schreibergebnis.Fehler
        if (fehler != null) {
            if (fehler.ohneAntwort) unbestaetigt += id
            withTimeoutOrNull(NACHSEHEN) { ladeNach().join() }
            return when {
                stand.inhalt?.buchungen?.firstOrNull { it.id == id }?.storniertAm != null -> null
                // Ohne neue Liste sagt auch ein Nein nichts darueber, ob ein frueherer Versuch gewirkt hat.
                id in unbestaetigt -> fehler.copy(ohneAntwort = true)
                // Nachgesehen: Sie steht noch da.
                fehler.ohneAntwort -> Schreibergebnis.Fehler("Keine Antwort erhalten.")
                else -> fehler
            }
        }
        // Die Summe stimmt sofort, auch wenn das Nachladen scheitert.
        val jetzt = uhr().toString()
        val buchungen = stand.inhalt?.buchungen?.map { if (it.id == id) it.copy(storniertAm = jetzt) else it }
        stand = stand.copy(inhalt = stand.inhalt?.copy(buchungen = buchungen))
        bestaetigt(setOf(id))
        ladeNach()
        return null
    }

    private fun melde(ok: Boolean, text: String): Knopfstand {
        stand = stand.copy(meldung = Hinweis(ok, text))
        return Knopfstand.Ruhe
    }

    fun gemeldet() {
        stand = stand.copy(meldung = null)
    }

    private fun markiere(h: Hervorhebung) {
        markeAus?.cancel()
        stand = stand.copy(markiert = h)
        markeAus = viewModelScope.launch {
            delay(5_000)
            stand = stand.copy(markiert = null)
        }
    }
}

/** Was die Seite bei einer Handlung aufruft. */
class GetraenkeAktionen(
    val nachladen: () -> Unit = {},
    val aendern: (String, Int) -> Unit = { _, _ -> },
    val eintragen: (Korbsumme<Getraenk>) -> Unit = {},
    val zuruecknehmen: (String) -> Unit = {},
    val gemeldet: () -> Unit = {},
    /** "Rückgängig" ist zu sehen. */
    val gezeigt: () -> Unit = {},
    /** Die eben eingetragenen Entnahmen zuruecknehmen. */
    val rueckgaengig: () -> Unit = {},
    /** "Dein Monat" und "Entnahmen ansehen" fuehren zu den Entnahmen ("Zuletzt"). */
    val zuletzt: () -> Unit = {},
)

/** Taktgeber fuer das Stornofenster und den Monat: alle 30 Sekunden, und neu nach jedem Laden. */
@Composable
internal fun takt(modell: GetraenkeModell): Instant {
    var jetzt by remember { mutableStateOf(modell.uhr()) }
    LaunchedEffect(modell.stand.inhalt) {
        jetzt = modell.uhr()
        while (true) {
            delay(30_000)
            jetzt = modell.uhr()
        }
    }
    LaunchedEffect(VereinLogik.monat(jetzt), modell.stand.laeuft) { modell.neuerMonat() }
    return jetzt
}

/** `zuletzt`: der Weg zu den Entnahmen; null, wenn sie schon dastehen. */
internal fun aktionen(modell: GetraenkeModell, zuletzt: (() -> Unit)?) = GetraenkeAktionen(
    nachladen = { modell.laden(Ladeart.NACHLADEN) },
    aendern = modell::aendern,
    eintragen = modell::eintragen,
    zuruecknehmen = modell::zuruecknehmen,
    gemeldet = modell::gemeldet,
    gezeigt = modell::gezeigt,
    rueckgaengig = modell::rueckgaengig,
    zuletzt = {
        modell.nachsehen()
        zuletzt?.invoke()
    },
)

/** Das Modell der Getraenke, eines fuer den Reiter und "Zuletzt". Es lebt so lange wie der Korb. */
@Composable
fun getraenkeModell(): GetraenkeModell {
    val sitzung = LocalSitzung.current
    val zustand = LocalVereinZustand.current
    return viewModel(LocalVereinModelle.current) { GetraenkeModell(Vereinsdaten(sitzung.client, sitzung.startdaten), zustand) }
}

@Composable
fun GetraenkeAnsicht(kopf: @Composable () -> Unit, zuletzt: () -> Unit) {
    val zustand = LocalVereinZustand.current
    val modell = getraenkeModell()
    // Zurueck auf den Reiter oder Tab: still nachladen, ohne Ladekreis.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (!modell.stand.laedt) modell.laden(Ladeart.STILL)
    }
    val ich by LocalSitzung.current.ich.collectAsState()
    GetraenkeSeite(
        stand = modell.stand,
        korb = zustand.korb,
        jetzt = takt(modell),
        kopf = kopf,
        aktionen = aktionen(modell, zuletzt),
        vorgaenge = modell.vorgaenge,
        mitglied = ich?.mitglied,
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

/** "Zuletzt" als eigene Seite hinter "Dein Monat" (ZuletztSeite in iOS). */
@Composable
fun ZuletztAnsicht(modell: GetraenkeModell, zurueck: () -> Unit) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val jetzt = takt(modell)
    val da = modell.stand.run { frisch && inhalt?.im(jetzt)?.buchungen != null }
    LaunchedEffect(modell, da) {
        // Beim Ausblenden steht die Seite noch da, aber niemand liest sie mehr.
        if (da) lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) { modell.gesehen() }
    }
    ZuletztSeite(stand = modell.stand, jetzt = jetzt, zurueck = zurueck, aktionen = aktionen(modell, zuletzt = null), vorgaenge = modell.vorgaenge)
}

@Composable
fun GetraenkeSeite(
    stand: GetraenkeStand,
    korb: Getraenkekorb,
    jetzt: Instant,
    kopf: @Composable () -> Unit,
    aktionen: GetraenkeAktionen,
    vorgaenge: GetraenkeVorgaenge = remember { GetraenkeVorgaenge() },
    /** false: kein Mitglied, statt der Karte der Weg zum Antrag. */
    mitglied: Boolean? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    val inhalt = stand.inhalt?.im(jetzt)
    val summe = Getraenke.basketSummary(inhalt?.karte.orEmpty(), korb)
    val unten = stand.copy(rueckgaengig = stand.angebot(jetzt))

    var leiste by remember { mutableIntStateOf(0) }
    val verdeckt = with(LocalDensity.current) { leiste.toDp() }
    val scroll = rememberScrollState()
    EndeHalten(scroll, vorgaenge.grundUnten)

    Box(Modifier.fillMaxSize().background(f.bg)) {
        TennisAktualisieren(stand.aktualisiert, aktionen.nachladen) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(scroll)
                    .statusBarsPadding()
                    .padding(horizontal = Entwurf.rand)
                    // Platz fuer die Leiste unten, damit die letzte Zeile frei bleibt.
                    .padding(bottom = if (etwasUnten(unten, summe, vorgaenge)) maxOf(96.dp, verdeckt + 20.dp) else 28.dp),
            ) {
                kopf()
                Spacer(Modifier.height(18.dp))
                if (mitglied == false) {
                    nurMitglieder(NurMitglieder.GETRAENKE)
                    return@Column
                }
                stand.fehler?.let {
                    FehlerKarte(it, stand.aktualisiert, aktionen.nachladen)
                    Spacer(Modifier.height(16.dp))
                }
                if (stand.laedt && inhalt == null) {
                    Ladekreis()
                } else if (inhalt != null) {
                    if (inhalt.buchungen != null) {
                        Monatskarte(inhalt.buchungen, jetzt, aktionen.zuletzt)
                        Spacer(Modifier.height(20.dp))
                    }
                    val gruppen = VereinLogik.kartengruppen(inhalt.karte)
                    gruppen.forEachIndexed { i, g ->
                        key(g.titel) {
                            KartenLeiste(g.titel, if (i == 0) "Mit + auswählen, unten eintragen" else null)
                            Spacer(Modifier.height(4.dp))
                            g.artikel.forEachIndexed { j, a ->
                                key(a.id) {
                                    if (j > 0) Trennlinie(66.dp)
                                    Artikelzeile(a, korb[a.id] ?: 0, stand.laeuft, a.id in stand.fehlgeschlagen) { um ->
                                        if (um > 0) haptik.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                        aktionen.aendern(a.id, um)
                                    }
                                }
                            }
                            Spacer(Modifier.height(16.dp))
                        }
                    }
                }
            }
        }

        Column(Modifier.align(Alignment.BottomCenter).padding(horizontal = Abstand.m)) {
            Meldungen(stand.meldung, Modifier.padding(bottom = 8.dp), aktionen.gemeldet)
            Leiste(unten, summe, aktionen, vorgaenge, Modifier.onSizeChanged { leiste = it.height })
        }
    }
}

/** Klappt unten ein Grund auf, waehrend man am Ende der Karte ist, bleibt das Ende sichtbar. Wer weiterscrollt, geht vor. */
@Composable
private fun EndeHalten(scroll: ScrollState, grund: Boolean) {
    // Noch vor dem Aufklappen
    val amEnde = remember(grund) { Snapshot.withoutReadObservation { scroll.maxValue > 0 && scroll.value >= scroll.maxValue } }
    LaunchedEffect(grund) {
        if (!grund || !amEnde) return@LaunchedEffect
        var ende = scroll.value
        snapshotFlow { scroll.maxValue }.takeWhile { scroll.value >= minOf(ende, it) }.collect {
            scroll.scrollTo(it)
            ende = it
        }
    }
}

private fun etwasUnten(stand: GetraenkeStand, summe: Korbsumme<Getraenk>, vorgaenge: GetraenkeVorgaenge) =
    summe.count > 0 || stand.rueckgaengig != null || vorgaenge.grundUnten

/** Was unten ueber der Karte schwebt: "Rückgängig" und die Korbleiste, darueber jeweils der Grund. */
@Composable
private fun Leiste(
    stand: GetraenkeStand,
    summe: Korbsumme<Getraenk>,
    aktionen: GetraenkeAktionen,
    vorgaenge: GetraenkeVorgaenge,
    modifier: Modifier,
) {
    val haptik = LocalHapticFeedback.current
    val eintragen = vorgaenge.eintragen
    val gewaehlt = summe.count > 0
    val lebt by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    // Mit grosser Schrift passt nicht alles ins Bild. Dann scrollt die Leiste in sich, und die Karte bleibt erreichbar.
    val scroll = rememberScrollState()
    val enger = if (etwasUnten(stand, summe, vorgaenge)) Modifier.hoechstensZweiDrittel().verticalScroll(scroll).padding(top = 8.dp) else Modifier
    // "Jetzt eintragen" steht ganz unten. Kommt es dazu, ist es auch zu sehen; alles andere liest man von oben.
    LaunchedEffect(gewaehlt) {
        withFrameNanos {}
        scroll.scrollTo(if (gewaehlt) scroll.maxValue else 0)
    }
    Column(modifier.then(enger).padding(bottom = 8.dp)) {
        KnopfGruppe(vorgaenge.rueckgaengig, inLeiste = true) { bild ->
            EntnahmenAnsehen(bild.amKnopf != null && eintragen.grund?.ohneAntwort != true, bild, aktionen.zuletzt)
            AnimatedVisibility(stand.rueckgaengig != null, enter = slideInVertically { it } + fadeIn(), exit = fadeOut()) {
                stand.rueckgaengig?.let { r ->
                    key(r.nummer) {
                        val neu = remember { eintragen.angesagt != eintragen.nummer }
                        LaunchedEffect(lebt) {
                            // Auf dem Weg zu einer anderen Seite steht die Leiste noch da, aber niemand liest sie.
                            if (lebt != Lifecycle.State.RESUMED) return@LaunchedEffect
                            aktionen.gezeigt()
                            eintragen.angesagt = eintragen.nummer
                            eintragen.spueren(haptik)
                        }
                        val laeuft = vorgaenge.rueckgaengig.laeuft
                        RueckgaengigLeiste(r.text, laeuft, r.bis, gesperrt = stand.laeuft, vorlesen = neu, rueckgaengig = aktionen.rueckgaengig)
                    }
                }
            }
        }
        if (gewaehlt && (stand.rueckgaengig != null || vorgaenge.rueckgaengig.grund != null)) Spacer(Modifier.height(8.dp))
        KnopfGruppe(eintragen, inLeiste = true) { bild ->
            Column {
                EntnahmenAnsehen(bild.amKnopf?.ohneAntwort == true, bild, aktionen.zuletzt, Modifier.padding(bottom = if (gewaehlt) 8.dp else 0.dp))
                val dauer = if (ruhig()) 0 else 220
                AnimatedContent(
                    targetState = summe.takeIf { gewaehlt },
                    contentKey = { it != null },
                    transitionSpec = {
                        // Erst blendet sie an ihrem Platz aus und faengt den zweiten Tipp ab, dann sinkt, was darueber steht.
                        val hoehe = if (targetState == null) SizeTransform(clip = false) { _, _ -> tween(dauer, dauer) } else null
                        (fadeIn(tween(dauer)) togetherWith fadeOut(tween(dauer))).using(hoehe)
                    },
                    label = "Auswahl",
                ) { auswahl ->
                    if (auswahl != null) {
                        // Beim Ausblenden bleibt die alte Summe sichtbar, die Aktion endet sofort.
                        Korbleiste(auswahl.count, auswahl.lines.size, auswahl.totalCents, stand.laeuft, bild, { aktionen.eintragen(auswahl) }.takeIf { gewaehlt })
                    }
                }
            }
        }
    }
}

private fun Modifier.hoechstensZweiDrittel(): Modifier = layout { messbar, grenzen ->
    val p = messbar.measure(grenzen.copy(minHeight = 0, maxHeight = grenzen.maxHeight * 2 / 3))
    layout(p.width, p.height) { p.place(0, 0) }
}

/** Der Weg dorthin, wo steht, was wirklich gebucht ist. "Dein Monat" fehlt, bis neu geladen ist. */
@Composable
private fun EntnahmenAnsehen(zeigen: Boolean, bild: Knopfbild, aktion: () -> Unit, modifier: Modifier = Modifier) {
    AnimatedVisibility(zeigen, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
        // Steht der Knopf der Gruppe nicht da, rundet sich die Karte nach diesem.
        val hoehe = Modifier.onSizeChanged { if (bild.groesse == IntSize.Zero) bild.groesse = it }
        GrossKnopf("Entnahmen ansehen", modifier.then(hoehe), stil = GrossStil.ZWEIT, aktion = aktion)
    }
}

/** Die Meldung des Modells, einmal und auf der Seite, die gerade vorn ist. */
@Composable
private fun Meldungen(meldung: Hinweis?, modifier: Modifier, gemeldet: () -> Unit, snackbar: SnackbarHostState = remember { SnackbarHostState() }) {
    val haptik = LocalHapticFeedback.current
    val lebt by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    MeldungZeigen(meldung, aktiv = lebt == Lifecycle.State.RESUMED, snackbar = snackbar) {
        haptik.performHapticFeedback(if (meldung?.ok == true) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
        // Die neue wartet nicht, bis die vorige von selbst geht.
        snackbar.currentSnackbarData?.dismiss()
        gemeldet()
    }
    SnackbarHost(snackbar) { Box(modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { RueckmeldungAusSnackbar(it) } }
}

// ---- Der laufende Monat ----------------------------------------------------------

/** Laufender Monat als Zusammenfassung. Die Hauptaktion bleibt unten am Korb. */
@Composable
private fun Monatskarte(buchungen: List<EigenesGetraenk>, jetzt: Instant, zuletzt: () -> Unit) {
    val f = TcmTheme.farben
    val summe = Geld.formatCents(Startseite.sumOpenDrinks(buchungen))
    val aktive = buchungen.count { it.storniertAm == null }
    val form = RoundedCornerShape(22.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(f.blueSoft)
            .tippbar("Summe diesen Monat: $summe, ${VereinLogik.entnahmenText(aktive)}", aktion = zuletzt)
            .padding(horizontal = 18.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("DEIN MONAT", style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.ink2)
            Text(VereinLogik.monatKicker(jetzt), style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
        }
        Text(summe, style = Entwurf.schrift(22.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"), color = f.blueInk)
        Icon(
            Icons.AutoMirrored.Outlined.KeyboardArrowRight,
            contentDescription = null,
            tint = f.blueInk,
            modifier = Modifier.size(22.dp),
        )
    }
}

// ---- Die Karte -------------------------------------------------------------------

/** Wie im Entwurf: graue Leiste mit dem Titel, rechts der Hinweis. */
@Composable
private fun KartenLeiste(titel: String, hinweis: String?) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 40.dp)
            .background(f.chip, RoundedCornerShape(12.dp))
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            titel,
            style = Entwurf.schrift(17.sp, FontWeight.Bold),
            color = f.ink,
            maxLines = 1,
            modifier = Modifier.semantics { heading() },
        )
        Text(
            hinweis ?: "",
            style = Entwurf.subheadline,
            color = f.ink2,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.End,
            modifier = Modifier.weight(1f),
        )
    }
}

private fun symbolFuer(a: ArtikelSymbol): ImageVector = when (a) {
    ArtikelSymbol.GLAS -> Symbol.glas
    ArtikelSymbol.TASSE -> Symbol.tasse
    ArtikelSymbol.BESTECK -> Symbol.besteck
    ArtikelSymbol.FLASCHE -> Symbol.flasche
}

/** Ein Artikel: blauer Symbolkreis, Name und Preis, rechts Minus, Zahl, Plus in einer Kapsel. */
@Composable
private fun Artikelzeile(a: Getraenk, menge: Int, laeuft: Boolean, fehlgeschlagen: Boolean, aendern: (Int) -> Unit) {
    val f = TcmTheme.farben
    val name = a.name ?: ""
    Row(
        Modifier.fillMaxWidth().padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Box(Modifier.size(50.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
            Icon(symbolFuer(VereinLogik.artikelSymbol(a)), contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(name, style = Entwurf.schrift(18.sp, FontWeight.SemiBold), color = f.ink)
            Text(
                VereinLogik.artikelZeile(a),
                style = Entwurf.subheadline.copy(fontFeatureSettings = "tnum"),
                color = f.ink2,
            )
            if (fehlgeschlagen) Text("Nicht eingetragen", style = Entwurf.subheadline, color = f.redInk)
        }
        MengenKapsel(
            menge = menge,
            weniger = "$name: eins weniger",
            mehr = "$name: eins mehr",
            zahlBeschreibung = if (menge > 0) "$menge gewählt, noch nicht eingetragen" else "keins gewählt",
            minusAus = laeuft || menge == 0,
            plusAus = laeuft || menge >= Getraenke.MAX_MENGE,
            aendern = aendern,
        )
    }
}

// ---- Zuletzt ---------------------------------------------------------------------

/** Die Monatsseite wie im Entwurf: gross der Monat, die Summe auf Hellblau, die Entnahmen je Tag. */
@Composable
fun ZuletztSeite(
    stand: GetraenkeStand,
    jetzt: Instant,
    zurueck: () -> Unit,
    aktionen: GetraenkeAktionen,
    vorgaenge: GetraenkeVorgaenge = remember { GetraenkeVorgaenge() },
) {
    val f = TcmTheme.farben
    val inhalt = stand.inhalt?.im(jetzt)
    val snackbar = remember { SnackbarHostState() }
    Box(Modifier.fillMaxSize().background(f.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            ZurueckKopf(aktion = zurueck)
            TennisAktualisieren(stand.aktualisiert, aktionen.nachladen, Modifier.weight(1f)) {
                Column(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp)
                        .padding(top = 6.dp, bottom = 28.dp),
                ) {
                    Text(
                        Zeit.monatLang(jetzt),
                        style = Entwurf.schrift(34.sp, FontWeight.ExtraBold, (-0.8).sp),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                    Text(
                        "läuft noch · wird mit der Monatsabrechnung eingezogen",
                        style = Entwurf.schrift(16.sp),
                        color = f.ink2,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                    // Auch hier: scheitert das Laden, steht der Fehler mit "Noch einmal" da.
                    stand.fehler?.let {
                        Spacer(Modifier.height(16.dp))
                        FehlerKarte(it, stand.aktualisiert, aktionen.nachladen)
                    }
                    if (inhalt?.buchungen == null) {
                        // Nach einer Buchung ohne Antwort zaehlt die alte Liste nicht mehr, bis die neue da ist.
                        if (stand.laedt || stand.fehler == null) Ladekreis()
                    } else {
                        Row(
                            Modifier
                                .padding(top = 22.dp, bottom = 26.dp)
                                .fillMaxWidth()
                                .background(f.blueSoft, RoundedCornerShape(22.dp))
                                .padding(horizontal = 18.dp, vertical = 20.dp)
                                .semantics(mergeDescendants = true) {},
                            verticalAlignment = Alignment.Bottom,
                        ) {
                            Text("Bisher", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.blueInk, modifier = Modifier.padding(bottom = 6.dp))
                            Spacer(Modifier.weight(1f))
                            Text(
                                Geld.formatCents(Startseite.sumOpenDrinks(inhalt.buchungen)),
                                style = Entwurf.schrift(36.sp, FontWeight.ExtraBold, (-0.8).sp).copy(fontFeatureSettings = "tnum"),
                                color = f.blueInk,
                            )
                        }
                        if (inhalt.buchungen.isEmpty()) {
                            GrauFlaeche { Text("Noch nichts entnommen.", style = Entwurf.body, color = f.ink2) }
                        }
                        VereinLogik.nachTag(inhalt.buchungen, jetzt).forEach { (titel, buchungen) ->
                            key(titel) {
                                KleinKopf(titel, Modifier.padding(bottom = 2.dp))
                                buchungen.forEachIndexed { i, b ->
                                    key(b.id) {
                                        if (i > 0) Trennlinie(0.dp)
                                        Entnahme(b, jetzt, stand.laeuft, stand.markiert?.trifft(b.id) == true, vorgaenge.zeile(b.id), snackbar) {
                                            aktionen.zuruecknehmen(b.id)
                                        }
                                    }
                                }
                                Spacer(Modifier.height(18.dp))
                            }
                        }
                        Text(VereinLogik.stornoHinweis(VereinLogik.stornoMinuten(inhalt.karte)), style = Entwurf.footnote, color = f.ink2)
                    }
                }
            }
        }
        Box(Modifier.align(Alignment.BottomCenter)) {
            Meldungen(stand.meldung, Modifier.padding(horizontal = Abstand.m).padding(bottom = 8.dp), aktionen.gemeldet, snackbar)
        }
    }
}

@Composable
private fun Entnahme(
    b: EigenesGetraenk,
    jetzt: Instant,
    laeuft: Boolean,
    markiert: Boolean,
    vorgang: Knopfvorgang,
    meldungen: SnackbarHostState,
    zuruecknehmen: () -> Unit,
) {
    val f = TcmTheme.farben
    val zurueck = b.storniertAm != null
    // Bis wann die eigene Entnahme zuruecknehmbar ist, sagt die Datenbank (stornierbar_bis).
    val stornierbar = Getraenke.canVoidSelf(b.storniertAm, b.stornierbarBis, jetzt)
    val grund by animateColorAsState(if (markiert) f.blueSoft else Color.Transparent, label = "markiert")
    val strich = if (zurueck) TextDecoration.LineThrough else null
    val farbe = if (zurueck) f.muted else f.ink
    KnopfGruppe(vorgang, Modifier.background(grund), meldungen = meldungen, mitKarte = false) { bild ->
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = Groesse.zeile)
                .padding(vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    VereinLogik.entnahmeTitel(b),
                    style = Entwurf.schrift(18.sp, FontWeight.SemiBold).copy(textDecoration = strich),
                    color = farbe,
                )
                Text(VereinLogik.entnahmeUhrzeit(b), style = Entwurf.subheadline.copy(textDecoration = strich), color = f.muted)
            }
            // Laeuft das Fenster waehrend des Sendens ab, bleibt der Knopf bis zum Ergebnis.
            if (stornierbar || vorgang.gesperrt) {
                val druck = rememberKnopfdruck(laeuft && !vorgang.gesperrt, vorgang = vorgang)
                Box(
                    Modifier
                        .druckbar(druck, zuruecknehmen)
                        .eintauchen(druck, CircleShape, f.blueSoft, klein = true, bild = bild, getoent = f.blueInk)
                        .ladezustand(bild)
                        .semantics { contentDescription = "${b.getraenkName ?: ""} zurücknehmen" }
                        .heightIn(min = 32.dp)
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Knopfaufschrift("Zurücknehmen", f.blueInk, bild, Entwurf.schrift(15.sp, FontWeight.SemiBold))
                }
            }
            Text(
                Geld.formatCents(b.summeCent ?: 0),
                style = Entwurf.schrift(18.sp, FontWeight.Bold).copy(textDecoration = strich, fontFeatureSettings = "tnum"),
                color = farbe,
            )
        }
    }
}

// ---- Eintragen-Leiste ------------------------------------------------------------

/** Die eine Hauptaktion des Screens als blaue Leiste: Anzahl, "Jetzt eintragen", Summe, Pfeil. */
@Composable
private fun Korbleiste(stueck: Int, sorten: Int, betrag: Int, laeuft: Boolean, bild: Knopfbild, eintragen: (() -> Unit)?) {
    val f = TcmTheme.farben
    val schrift = Entwurf.headline.copy(fontFeatureSettings = "tnum")
    val druck = rememberKnopfdruck(laeuft && !bild.vorgang.gesperrt, vorgang = bild.vorgang)
    val name = if (bild.amKnopf?.erneut == true) ERNEUT_VERSUCHEN else "Jetzt eintragen"
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 60.dp)
            .then(if (eintragen == null) Modifier.schluckeTipps() else Modifier.druckbar(druck, eintragen).ladezustand(bild))
            .eintauchen(druck, CircleShape, f.blue, schwebt = 12.dp, bild = bild)
            .clearAndSetSemantics {
                if (eintragen != null) {
                    contentDescription = "${VereinLogik.korbZeile(stueck, sorten, betrag)}. Noch nicht eingetragen. $name"
                }
            }
            .padding(start = 12.dp, end = 8.dp, top = 8.dp, bottom = 8.dp)
            // Wie Knopfaufschrift: Nie ist nur ein Stueck davon zu sehen.
            .onSizeChanged { bild.schriftBreite = it.width }
            .graphicsLayer { alpha = if (bild.schriftPasst) bild.schrift.value else 0f },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f).padding(start = 8.dp)) {
            Text(name, style = schrift, color = f.onBrand)
            Text(VereinLogik.korbMenge(stueck, sorten), style = Entwurf.schrift(13.sp, FontWeight.Medium), color = f.onBrand)
        }
        Text(Geld.formatCents(betrag), style = schrift, color = f.onBrand)
        Box(Modifier.size(40.dp).background(f.onBrand, CircleShape), contentAlignment = Alignment.Center) {
            Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = null, tint = f.blue, modifier = Modifier.size(20.dp))
        }
    }
}
