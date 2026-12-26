/*
 * Getraenke (apps/mobile/app/(tabs)/verein/(reiter)/getraenke.tsx), ein Reiter von "Verein"
 *
 * Wie Bildschirme/Verein/GetraenkeAnsicht.swift der iOS-App: oben "Dein
 * Monat" als blaue Karte mit der Summe, darunter je Kategorie eine graue
 * Leiste und die Artikel mit Symbolkreis und Mengen-Kapsel. Man sammelt,
 * was man genommen hat, und traegt es ueber die Leiste unten auf einmal ein.
 * Gebucht wird dabei je Artikel (record_drink_purchase), es gibt keinen
 * Sammelauftrag. Schlaegt einer fehl, sagt die Meldung welcher, und er bleibt
 * zum erneuten Versuch gewaehlt. Waehrend des Sendens ist die Karte gesperrt.
 * Klappt alles, bietet eine Leiste acht Sekunden lang "Rückgängig" fuer genau
 * die Entnahmen an, die record_drink_purchase eben angelegt hat.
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

import androidx.compose.runtime.collectAsState
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RueckgaengigLeiste
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.schluckeTipps
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.tween
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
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
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.LifecycleEventEffect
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
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

data class GetraenkeInhalt(
    val karte: List<Getraenk>,
    /** null bis zur erneuten Abfrage einer unbestätigten Entnahme. */
    val buchungen: List<EigenesGetraenk>?,
)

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

/** Was "Rückgängig" zuruecknimmt: genau die eben angelegten Entnahmen. */
data class Rueckgaengig(val text: String, val ids: List<String>, val nummer: Long = System.nanoTime())

data class GetraenkeStand(
    val inhalt: GetraenkeInhalt? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    val laeuft: Boolean = false,
    val meldung: Meldungstext? = null,
    val markiert: Hervorhebung? = null,
    val fehlgeschlagen: Set<String> = emptySet(),
    /** Nach dem Eintragen: acht Sekunden "Rückgängig" fuer genau diese Buchungen. */
    val rueckgaengig: Rueckgaengig? = null,
)

/** Wie geladen wird: das erste Mal mit Ladekreis, per Ziehen mit Anzeige, sonst still. */
enum class Ladeart { ERSTES, NACHLADEN, STILL }

class GetraenkeModell(private val daten: Vereinsdaten, private val zustand: VereinZustand) : ViewModel() {
    var stand by mutableStateOf(GetraenkeStand())
        private set

    private var meldungAus: Job? = null
    private var markeAus: Job? = null
    private var rueckgaengigAus: Job? = null
    private var anfrage = 0

    init {
        laden(Ladeart.ERSTES)
    }

    fun laden(art: Ladeart) {
        viewModelScope.launch { ladenUndWarten(art) }
    }

    private suspend fun ladenUndWarten(art: Ladeart) {
        val nummer = ++anfrage
        if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
        try {
            val neu = coroutineScope {
                val karte = async { daten.getraenkekarte() }
                val buchungen = async { daten.eigeneGetraenke() }
                launch { ladeName(daten, zustand) }
                GetraenkeInhalt(karte.await(), buchungen.await())
            }
            if (nummer != anfrage) return
            zustand.karte = neu.karte
            stand = stand.copy(inhalt = neu, fehler = null)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (nummer != anfrage) return
            stand = stand.copy(fehler = Meldung.aus(e).text)
        }
        stand = stand.copy(laedt = false, aktualisiert = false)
    }

    fun aendern(id: String, um: Int) {
        // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu.
        if (stand.laeuft) return
        stand = stand.copy(meldung = null, fehlgeschlagen = stand.fehlgeschlagen - id)
        zustand.korb = Getraenke.changeBasket(zustand.korb, id, um)
    }

    fun eintragen() {
        if (stand.laeuft) return
        val vorher = stand.inhalt?.buchungen.orEmpty().map { it.id }.toSet()
        val gewaehlt = Getraenke.basketSummary(zustand.karte, zustand.korb).lines
        if (gewaehlt.isEmpty()) return
        stand = stand.copy(laeuft = true)
        viewModelScope.launch {
            val ergebnisse = mutableListOf<EintragErgebnis>()
            val neue = mutableListOf<String>()
            var unklar = ""
            // Nacheinander, nicht parallel: die Meldung folgt der Reihenfolge der
            // Karte, und die Datenbank sieht keine gleichzeitigen Buchungen.
            for (a in gewaehlt) {
                val menge = zustand.korb[a.id] ?: 0
                val name = a.name ?: "Getränk"
                if (unklar.isNotEmpty()) {
                    ergebnisse += EintragErgebnis(a.id, name, menge, false, "Nicht gesendet")
                    continue
                }
                val r = daten.bucheGetraenk(a.id, menge)
                if (r == null) {
                    unklar = "Eintrag für ${menge}× $name nicht bestätigt. Prüfe deine Entnahmen im laufenden Monat."
                    continue
                }
                r.id?.let { neue += it }
                ergebnisse += EintragErgebnis(a.id, name, menge, r.ok, if (r.ok) null else r.meldung)
            }
            val bericht = Getraenke.drinkBatchReport(ergebnisse)
            rueckgaengigAus?.cancel()
            if (neue.isNotEmpty() || unklar.isNotEmpty()) markiere(Hervorhebung.Neu(vorher))
            // Nur abgelehnte und noch nicht gesendete Positionen bleiben im Korb.
            zustand.korb = Getraenke.basketAfterBatch(ergebnisse)
            stand = stand.copy(
                laeuft = false,
                rueckgaengig = null,
                fehlgeschlagen = zustand.korb.keys,
                inhalt = if (unklar.isEmpty()) stand.inhalt else stand.inhalt?.copy(buchungen = null),
            )
            // „Rückgängig“ gilt nur für die bestätigten IDs dieser Bestellung.
            if (unklar.isEmpty() && bericht.ok && neue.isNotEmpty() && neue.size == ergebnisse.size) {
                meldungAus?.cancel()
                val r = Rueckgaengig(bericht.text, neue.toList())
                stand = stand.copy(meldung = null, rueckgaengig = r)
                rueckgaengigAus = viewModelScope.launch {
                    delay(8_000)
                    if (stand.rueckgaengig == r) stand = stand.copy(rueckgaengig = null)
                }
            } else {
                val text = if (ergebnisse.isEmpty()) unklar else "$unklar ${bericht.text}".trim()
                zeige(Meldungstext(unklar.isEmpty() && bericht.ok, text))
            }
            // Nach dem Nachladen kann bereits eine neue Rückmeldung sichtbar sein.
            ladenUndWarten(Ladeart.STILL)
        }
    }

    /** "Rückgängig": nimmt die eben eingetragenen Buchungen zurueck, eine nach der anderen. */
    fun rueckgaengig() {
        val r = stand.rueckgaengig ?: return
        if (stand.laeuft) return
        rueckgaengigAus?.cancel()
        stand = stand.copy(laeuft = true)
        viewModelScope.launch {
            var fehler: String? = null
            for (id in r.ids) {
                val e = daten.storniereGetraenk(id)
                if (!e.ok) {
                    fehler = e.meldung
                    break
                }
            }
            stand = stand.copy(laeuft = false, rueckgaengig = null)
            zeige(Meldungstext(fehler == null, fehler ?: "Zurückgenommen."))
            ladenUndWarten(Ladeart.STILL)
        }
    }

    fun zuruecknehmen(id: String) {
        if (stand.laeuft) return
        stand = stand.copy(laeuft = true)
        viewModelScope.launch {
            val r = daten.storniereGetraenk(id)
            stand = stand.copy(laeuft = false)
            zeige(Meldungstext(r.ok, r.meldung))
            if (r.ok) {
                markiere(Hervorhebung.Eine(id))
                ladenUndWarten(Ladeart.STILL)
            }
        }
    }

    /** Erfolg verschwindet nach ein paar Sekunden, ein Fehler bleibt, bis man ihn schliesst. */
    private fun zeige(m: Meldungstext) {
        meldungAus?.cancel()
        stand = stand.copy(meldung = m)
        if (m.ok) {
            meldungAus = viewModelScope.launch {
                delay(8_000)
                if (stand.meldung == m) stand = stand.copy(meldung = null)
            }
        }
    }

    fun meldungSchliessen() {
        meldungAus?.cancel()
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
    val eintragen: () -> Unit = {},
    val zuruecknehmen: (String) -> Unit = {},
    val meldungSchliessen: () -> Unit = {},
    /** Die eben eingetragenen Entnahmen zuruecknehmen. */
    val rueckgaengig: () -> Unit = {},
    /** "Dein Monat" fuehrt zu den Entnahmen ("Zuletzt"). */
    val zuletzt: () -> Unit = {},
)

/** Taktgeber fuer das Stornofenster: alle 30 Sekunden, und neu nach jedem Laden. */
@Composable
private fun takt(modell: GetraenkeModell): Instant {
    var jetzt by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(modell.stand.inhalt) {
        jetzt = Instant.now()
        while (true) {
            delay(30_000)
            jetzt = Instant.now()
        }
    }
    return jetzt
}

private fun aktionen(modell: GetraenkeModell, zuletzt: () -> Unit) = GetraenkeAktionen(
    nachladen = { modell.laden(Ladeart.NACHLADEN) },
    aendern = modell::aendern,
    eintragen = modell::eintragen,
    zuruecknehmen = modell::zuruecknehmen,
    meldungSchliessen = modell::meldungSchliessen,
    rueckgaengig = modell::rueckgaengig,
    zuletzt = zuletzt,
)

/** Das Modell der Getraenke; "Zuletzt" holt es sich vom Eintrag des Reiters (VereinGraph). */
@Composable
fun getraenkeModell(owner: ViewModelStoreOwner? = null): GetraenkeModell {
    val sitzung = LocalSitzung.current
    val zustand = LocalVereinZustand.current
    val init: () -> GetraenkeModell = { GetraenkeModell(Vereinsdaten(sitzung.client), zustand) }
    return if (owner == null) viewModel { init() } else viewModel(owner) { init() }
}

@Composable
fun GetraenkeAnsicht(kopf: @Composable () -> Unit, zuletzt: () -> Unit) {
    val zustand = LocalVereinZustand.current
    val modell = getraenkeModell()
    // Zurueck auf den Reiter oder Tab: still nachladen, ohne Ladekreis.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (modell.stand.inhalt != null) modell.laden(Ladeart.STILL)
    }
    val ich by LocalSitzung.current.ich.collectAsState()
    GetraenkeSeite(
        stand = modell.stand,
        korb = zustand.korb,
        jetzt = takt(modell),
        kopf = kopf,
        aktionen = aktionen(modell, zuletzt),
        mitglied = ich?.mitglied,
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

/** "Zuletzt" als eigene Seite hinter "Dein Monat" (ZuletztSeite in iOS). */
@Composable
fun ZuletztAnsicht(modell: GetraenkeModell, zurueck: () -> Unit) {
    ZuletztSeite(stand = modell.stand, jetzt = takt(modell), zurueck = zurueck, aktionen = aktionen(modell) {})
}

@Composable
fun GetraenkeSeite(
    stand: GetraenkeStand,
    korb: Getraenkekorb,
    jetzt: Instant,
    kopf: @Composable () -> Unit,
    aktionen: GetraenkeAktionen,
    /** false: kein Mitglied, statt der Karte der Weg zum Antrag. */
    mitglied: Boolean? = null,
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    val inhalt = stand.inhalt
    val summe = Getraenke.basketSummary(inhalt?.karte.orEmpty(), korb)

    LaunchedEffect(stand.rueckgaengig) {
        if (stand.rueckgaengig != null) haptik.performHapticFeedback(HapticFeedbackType.Confirm)
    }
    LaunchedEffect(stand.meldung) {
        val m = stand.meldung ?: return@LaunchedEffect
        haptik.performHapticFeedback(if (m.ok) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
    }

    Box(Modifier.fillMaxSize().background(f.bg)) {
        TennisAktualisieren(stand.aktualisiert, aktionen.nachladen) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .statusBarsPadding()
                    .padding(horizontal = Entwurf.rand)
                    // Platz fuer die Leiste unten, damit die letzte Zeile frei bleibt.
                    .padding(bottom = if (summe.count > 0 || stand.rueckgaengig != null) 96.dp else 28.dp),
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

        Column(
            Modifier.align(Alignment.BottomCenter).padding(horizontal = Abstand.m).padding(bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AnimatedVisibility(stand.meldung != null, enter = fadeIn(), exit = fadeOut()) {
                stand.meldung?.let { Meldungsleiste(it, aktionen.meldungSchliessen) }
            }
            AnimatedVisibility(stand.rueckgaengig != null, enter = slideInVertically { it } + fadeIn(), exit = fadeOut()) {
                stand.rueckgaengig?.let { r ->
                    key(r.nummer) { RueckgaengigLeiste(r.text, stand.laeuft, rueckgaengig = aktionen.rueckgaengig) }
                }
            }
            val dauer = if (ruhig()) 0 else 220
            AnimatedContent(
                targetState = summe.takeIf { it.count > 0 },
                contentKey = { it != null },
                transitionSpec = { (fadeIn(tween(dauer)) togetherWith fadeOut(tween(dauer))).using(null) },
                label = "Auswahl",
            ) { auswahl ->
                if (auswahl != null) {
                    // Beim Ausblenden bleibt die alte Summe sichtbar, die Aktion endet sofort.
                    val eintragen = aktionen.eintragen.takeIf { summe.count > 0 }
                    Korbleiste(auswahl.count, auswahl.lines.size, auswahl.totalCents, stand.laeuft, eintragen)
                }
            }
        }
    }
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
fun ZuletztSeite(stand: GetraenkeStand, jetzt: Instant, zurueck: () -> Unit, aktionen: GetraenkeAktionen) {
    val f = TcmTheme.farben
    val inhalt = stand.inhalt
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
                        if (stand.laedt) Ladekreis()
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
                                        Entnahme(b, jetzt, stand.laeuft, stand.markiert?.trifft(b.id) == true, aktionen.zuruecknehmen)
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
        AnimatedVisibility(
            stand.meldung != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter).padding(horizontal = Abstand.m).padding(bottom = 8.dp),
        ) {
            stand.meldung?.let { Meldungsleiste(it, aktionen.meldungSchliessen) }
        }
    }
}

@Composable
private fun Entnahme(
    b: EigenesGetraenk,
    jetzt: Instant,
    laeuft: Boolean,
    markiert: Boolean,
    zuruecknehmen: (String) -> Unit,
) {
    val f = TcmTheme.farben
    val zurueck = b.storniertAm != null
    // Bis wann die eigene Entnahme zuruecknehmbar ist, sagt die Datenbank (stornierbar_bis).
    val stornierbar = Getraenke.canVoidSelf(b.storniertAm, b.stornierbarBis, jetzt)
    val grund by animateColorAsState(if (markiert) f.blueSoft else Color.Transparent, label = "markiert")
    val strich = if (zurueck) TextDecoration.LineThrough else null
    val farbe = if (zurueck) f.muted else f.ink
    Row(
        Modifier
            .fillMaxWidth()
            .background(grund)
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
        if (stornierbar) {
            Text(
                "Zurücknehmen",
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                color = f.blueInk,
                modifier = Modifier
                    .knopf(CircleShape, f.blueSoft, klein = true, gesperrt = laeuft) { zuruecknehmen(b.id) }
                    .semantics { contentDescription = "${b.getraenkName ?: ""} zurücknehmen" }
                    .heightIn(min = 32.dp)
                    .padding(horizontal = 12.dp, vertical = 6.dp),
            )
        }
        Text(
            Geld.formatCents(b.summeCent ?: 0),
            style = Entwurf.schrift(18.sp, FontWeight.Bold).copy(textDecoration = strich, fontFeatureSettings = "tnum"),
            color = farbe,
        )
    }
}

// ---- Eintragen-Leiste ------------------------------------------------------------

/** Die eine Hauptaktion des Screens als blaue Leiste: Anzahl, "Jetzt eintragen", Summe, Pfeil. */
@Composable
private fun Korbleiste(stueck: Int, sorten: Int, betrag: Int, laeuft: Boolean, eintragen: (() -> Unit)?) {
    val f = TcmTheme.farben
    val schrift = Entwurf.headline.copy(fontFeatureSettings = "tnum")
    val druck = rememberKnopfdruck(laeuft)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 60.dp)
            .then(if (eintragen == null) Modifier.schluckeTipps() else Modifier.druckbar(druck, eintragen))
            .eintauchen(druck, CircleShape, f.blue, schwebt = 12.dp)
            .clearAndSetSemantics {
                if (eintragen != null) {
                    val stand = if (laeuft) "Wird eingetragen …" else "Noch nicht eingetragen. Jetzt eintragen"
                    contentDescription = "${VereinLogik.korbZeile(stueck, sorten, betrag)}. $stand"
                }
            }
            .padding(start = 12.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f).padding(start = 8.dp)) {
            Text(if (laeuft) "Wird eingetragen …" else "Jetzt eintragen", style = schrift, color = f.onBrand)
            Text(VereinLogik.korbMenge(stueck, sorten), style = Entwurf.schrift(13.sp, FontWeight.Medium), color = f.onBrand)
        }
        Text(Geld.formatCents(betrag), style = schrift, color = f.onBrand)
        Box(Modifier.size(40.dp).background(if (laeuft) Color.Transparent else f.onBrand, CircleShape), contentAlignment = Alignment.Center) {
            if (laeuft) {
                CircularProgressIndicator(color = f.onBrand, strokeWidth = 2.dp, modifier = Modifier.size(20.dp))
            } else {
                Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = null, tint = f.blue, modifier = Modifier.size(20.dp))
            }
        }
    }
}
