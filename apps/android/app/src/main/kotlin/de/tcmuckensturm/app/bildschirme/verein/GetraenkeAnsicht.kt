/*
 * Getraenke (apps/mobile/app/(tabs)/verein/(reiter)/getraenke.tsx), ein Reiter von "Verein"
 *
 * Wie Bildschirme/Verein/GetraenkeAnsicht.swift der iOS-App: oben "Dein
 * Monat" als eine Zeile mit der Summe, darunter je Kategorie eine Gruppe mit
 * Mengen-Steppern. Man sammelt,
 * was man genommen hat, und traegt es ueber die Leiste unten auf einmal ein.
 * Gebucht wird dabei je Artikel (record_drink_purchase), es gibt keinen
 * Sammelauftrag. Schlaegt einer fehl, sagt die Meldung welcher, und er bleibt
 * zum erneuten Versuch gewaehlt. Waehrend des Sendens ist die Karte gesperrt.
 *
 * "Zuletzt" (hinter "Dein Monat", eigenes Ziel im Graph) zeigt die eigenen Entnahmen des Monats; zuruecknehmen geht nur im
 * Stornofenster (drink_void_window_minutes). Ein Takt alle 30 Sekunden blendet
 * den Knopf rechtzeitig aus - sonst tippt jemand nach zwanzig Minuten auf
 * etwas, das die Datenbank abweist.
 *
 * GetraenkeModell laedt und schreibt, GetraenkeSeite zeichnet nur - so
 * entstehen die Bildschirmfotos ohne Netz.
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.bildschirme.IconKachel
import de.tcmuckensturm.app.bildschirme.Knopf
import de.tcmuckensturm.app.bildschirme.Knopfstufe
import de.tcmuckensturm.app.bildschirme.UnterseitenKopf
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.karte
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Vereinsdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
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
    val buchungen: List<EigenesGetraenk>,
    val stornoFenster: Int,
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

data class GetraenkeStand(
    val inhalt: GetraenkeInhalt? = null,
    val fehler: String? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    val laeuft: Boolean = false,
    val meldung: Meldungstext? = null,
    val markiert: Hervorhebung? = null,
)

/** Wie geladen wird: das erste Mal mit Ladekreis, per Ziehen mit Anzeige, sonst still. */
enum class Ladeart { ERSTES, NACHLADEN, STILL }

class GetraenkeModell(private val daten: Vereinsdaten, private val zustand: VereinZustand) : ViewModel() {
    var stand by mutableStateOf(GetraenkeStand())
        private set

    private var meldungAus: Job? = null
    private var markeAus: Job? = null

    init {
        laden(Ladeart.ERSTES)
    }

    fun laden(art: Ladeart) {
        viewModelScope.launch { ladenUndWarten(art) }
    }

    private suspend fun ladenUndWarten(art: Ladeart) {
        if (art == Ladeart.NACHLADEN) stand = stand.copy(aktualisiert = true)
        try {
            val neu = coroutineScope {
                val karte = async { daten.getraenkekarte() }
                val buchungen = async { daten.eigeneGetraenke() }
                val fenster = async { daten.stornoFenster() }
                launch { ladeName(daten, zustand) }
                GetraenkeInhalt(karte.await(), buchungen.await(), fenster.await())
            }
            zustand.karte = neu.karte
            stand = stand.copy(inhalt = neu, fehler = null)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Still nachgeladen bleibt der alte Stand stehen; der Fehler steht oben.
            stand = stand.copy(fehler = Meldung.aus(e).text)
        }
        stand = stand.copy(laedt = false, aktualisiert = false)
    }

    fun aendern(id: String, um: Int) {
        // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu.
        if (stand.laeuft) return
        stand = stand.copy(meldung = null)
        zustand.korb = Getraenke.changeBasket(zustand.korb, id, um)
    }

    fun eintragen() {
        if (stand.laeuft) return
        val vorher = stand.inhalt?.buchungen.orEmpty().map { it.id }.toSet()
        val gewaehlt = Getraenke.basketSummary(zustand.karte, zustand.korb).lines
        stand = stand.copy(laeuft = true)
        viewModelScope.launch {
            val ergebnisse = mutableListOf<EintragErgebnis>()
            // Nacheinander, nicht parallel: die Meldung folgt der Reihenfolge der
            // Karte, und die Datenbank sieht keine gleichzeitigen Buchungen.
            for (a in gewaehlt) {
                val menge = zustand.korb[a.id] ?: 0
                val r = daten.bucheGetraenk(a.id, menge)
                ergebnisse += EintragErgebnis(a.id, a.name ?: "", menge, r.ok, if (r.ok) null else r.meldung)
            }
            val bericht = Getraenke.drinkBatchReport(ergebnisse)
            stand = stand.copy(laeuft = false)
            zeige(Meldungstext(bericht.ok, bericht.text))
            if (ergebnisse.any { it.ok }) markiere(Hervorhebung.Neu(vorher))
            // Was geklappt hat, verlaesst den Korb; was nicht, bleibt zum erneuten Versuch.
            zustand.korb = Getraenke.basketAfterBatch(ergebnisse)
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
    zuletzt = zuletzt,
)

/** Das Modell der Getraenke; "Zuletzt" holt es sich vom Eintrag des Reiters (VereinGraph). */
@Composable
fun getraenkeModell(owner: ViewModelStoreOwner? = null): GetraenkeModell {
    val client = LocalSitzung.current.client
    val zustand = LocalVereinZustand.current
    val init: () -> GetraenkeModell = { GetraenkeModell(Vereinsdaten(client), zustand) }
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
    GetraenkeSeite(
        stand = modell.stand,
        korb = zustand.korb,
        jetzt = takt(modell),
        kopf = kopf,
        aktionen = aktionen(modell, zuletzt),
    )
}

/** "Zuletzt" als eigene Seite hinter "Dein Monat" (ZuletztSeite in iOS). */
@Composable
fun ZuletztAnsicht(modell: GetraenkeModell, zurueck: () -> Unit) {
    ZuletztSeite(stand = modell.stand, jetzt = takt(modell), zurueck = zurueck, aktionen = aktionen(modell) {})
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GetraenkeSeite(
    stand: GetraenkeStand,
    korb: Getraenkekorb,
    jetzt: Instant,
    kopf: @Composable () -> Unit,
    aktionen: GetraenkeAktionen,
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    val inhalt = stand.inhalt
    val summe = Getraenke.basketSummary(inhalt?.karte.orEmpty(), korb)

    LaunchedEffect(stand.meldung) {
        val m = stand.meldung ?: return@LaunchedEffect
        haptik.performHapticFeedback(if (m.ok) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
    }

    Box(Modifier.fillMaxSize().background(f.gruppenGrund)) {
        PullToRefreshBox(isRefreshing = stand.aktualisiert, onRefresh = aktionen.nachladen) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .statusBarsPadding()
                    .padding(horizontal = Abstand.gruppenRand)
                    // Platz fuer Leiste und Meldung unten
                    .padding(bottom = Abstand.abschnitt * 2 + if (summe.count > 0) 84.dp else 0.dp),
            ) {
                kopf()
                stand.fehler?.let {
                    Box(Modifier.padding(top = Abstand.gruppe)) { FehlerGruppe(it, stand.aktualisiert, aktionen.nachladen) }
                }
                if (stand.laedt && inhalt == null) {
                    Ladekreis()
                } else if (inhalt != null) {
                    GruppenKopf("Dein Monat")
                    Gruppe { Monatszeile(inhalt.buchungen, jetzt, aktionen.zuletzt) }
                    GruppenFuss("Wird mit der Monatsabrechnung eingezogen.")

                    val gruppen = VereinLogik.kartengruppen(inhalt.karte)
                    gruppen.forEachIndexed { i, g ->
                        GruppenKopf(g.titel)
                        Gruppe {
                            g.artikel.forEachIndexed { j, a ->
                                Artikelzeile(a, korb[a.id] ?: 0, stand.laeuft, erste = j == 0) { um ->
                                    if (um > 0) haptik.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                    aktionen.aendern(a.id, um)
                                }
                            }
                        }
                        if (i == gruppen.lastIndex) GruppenFuss("Mit + sammelst du. Gebucht ist erst, was du unten einträgst.")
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
            AnimatedVisibility(
                summe.count > 0,
                enter = slideInVertically { it } + fadeIn(),
                exit = slideOutVertically { it } + fadeOut(),
            ) {
                Korbleiste(summe.count, summe.totalCents, stand.laeuft, aktionen.eintragen)
            }
        }
    }
}

// ---- Der laufende Monat ----------------------------------------------------------

/** Eine Zeile wie die Abrechnung im Konto: Summe gross, Entnahmen klein; fuehrt zu "Zuletzt". */
@Composable
private fun Monatszeile(buchungen: List<EigenesGetraenk>, jetzt: Instant, zuletzt: () -> Unit) {
    val f = TcmTheme.farben
    val summe = Geld.formatCents(Startseite.sumOpenDrinks(buchungen))
    val aktive = buchungen.count { it.voidedAt == null }
    Row(
        Modifier
            .fillMaxWidth()
            .tippbar("Summe diesen Monat: $summe, ${VereinLogik.entnahmenText(aktive)}", aktion = zuletzt)
            .heightIn(min = Groesse.zeile)
            .padding(start = Abstand.gruppenRand, end = 8.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Abstand.m),
    ) {
        IconKachel(Icons.Filled.ShoppingCart)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(VereinLogik.monatKicker(jetzt), style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink)
            Text(VereinLogik.entnahmenKurz(aktive), style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.muted)
        }
        Text(summe, style = TcmSchrift.rolle(Schrift.Rolle.summe).copy(fontFeatureSettings = "tnum"), color = f.ink)
        ZeilenPfeil()
    }
}

// ---- Die Karte -------------------------------------------------------------------

/** Ein Artikel als Zeile: Name und Preis links, rechts der Mengen-Stepper. */
@Composable
private fun Artikelzeile(a: Getraenk, menge: Int, laeuft: Boolean, erste: Boolean, aendern: (Int) -> Unit) {
    val f = TcmTheme.farben
    val name = a.name ?: ""
    Column(Modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner()
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = Groesse.zeile)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 6.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Abstand.m),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    name,
                    style = TcmSchrift.rolle(if (menge > 0) Schrift.Rolle.wichtigeZeile else Schrift.Rolle.zeile),
                    color = f.ink,
                )
                Text(
                    VereinLogik.artikelZeile(a),
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontFeatureSettings = "tnum"),
                    color = f.muted,
                )
            }
            MengenStepper(name, menge, laeuft, Getraenke.MAX_MENGE, aendern)
        }
    }
}

// ---- Zuletzt ---------------------------------------------------------------------

/** Die Entnahmen des Monats; zuruecknehmen geht nur im Stornofenster. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ZuletztSeite(stand: GetraenkeStand, jetzt: Instant, zurueck: () -> Unit, aktionen: GetraenkeAktionen) {
    val f = TcmTheme.farben
    val inhalt = stand.inhalt
    Box(Modifier.fillMaxSize().background(f.gruppenGrund)) {
        PullToRefreshBox(isRefreshing = stand.aktualisiert, onRefresh = aktionen.nachladen) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .statusBarsPadding()
                    .padding(bottom = Abstand.abschnitt * 2),
            ) {
                UnterseitenKopf(Zeit.monatLang(jetzt), zurueck)
                Column(Modifier.padding(horizontal = Abstand.gruppenRand)) {
                    // Auch hier: scheitert das Laden, steht der Fehler mit "Erneut versuchen" da.
                    stand.fehler?.let {
                        Box(Modifier.padding(top = Abstand.s)) { FehlerGruppe(it, stand.aktualisiert, aktionen.nachladen) }
                    }
                    if (inhalt == null) {
                        if (stand.laedt) Ladekreis()
                    } else {
                        GruppenKopf("Zuletzt")
                        Gruppe {
                            if (inhalt.buchungen.isEmpty()) GruppenZeile("Noch nichts entnommen.", titelFarbe = f.muted, erste = true)
                            inhalt.buchungen.forEachIndexed { i, b ->
                                Entnahme(b, inhalt.stornoFenster, jetzt, stand.laeuft, stand.markiert?.trifft(b.id) == true, i == 0, aktionen.zuruecknehmen)
                            }
                        }
                        GruppenFuss(VereinLogik.stornoHinweis(inhalt.stornoFenster))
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
    fenster: Int,
    jetzt: Instant,
    laeuft: Boolean,
    markiert: Boolean,
    erste: Boolean,
    zuruecknehmen: (String) -> Unit,
) {
    val f = TcmTheme.farben
    val zurueck = b.voidedAt != null
    val stornierbar = Getraenke.canVoidSelf(b.createdAt, b.voidedAt, fenster, jetzt)
    val grund by animateColorAsState(if (markiert) f.blueSoft else Color.Transparent, label = "markiert")
    val strich = if (zurueck) TextDecoration.LineThrough else null
    Column(Modifier.fillMaxWidth().background(grund)) {
        if (!erste) GruppenTrenner()
        Row(
            Modifier
                .fillMaxWidth()
                .alpha(if (zurueck) 0.55f else 1f)
                .heightIn(min = Groesse.zeile)
                .padding(start = Abstand.gruppenRand, end = Abstand.gruppenRand, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Abstand.m),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    VereinLogik.entnahmeTitel(b),
                    style = TcmSchrift.rolle(Schrift.Rolle.zeile).copy(textDecoration = strich),
                    color = f.ink,
                )
                Text(VereinLogik.entnahmeZeile(b), style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
            }
            if (stornierbar) {
                TextButton(
                    onClick = { zuruecknehmen(b.id) },
                    enabled = !laeuft,
                    modifier = Modifier.heightIn(min = 44.dp).semantics { contentDescription = "${b.itemName ?: ""} zurücknehmen" },
                ) {
                    Text(
                        "Zurücknehmen",
                        style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontWeight = Schrift.gewichtHalbfett),
                        color = f.blueInk.copy(alpha = if (laeuft) 0.5f else 1f),
                    )
                }
            }
            Text(
                Geld.formatCents(b.totalCents ?: 0),
                style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(textDecoration = strich, fontFeatureSettings = "tnum"),
                color = f.ink,
            )
        }
    }
}

// ---- Eintragen-Leiste ------------------------------------------------------------

/** Unten ueber dem Inhalt als Kapsel: was im Korb liegt und "Eintragen" - die eine Hauptaktion des Screens. */
@Composable
private fun Korbleiste(stueck: Int, betrag: Int, laeuft: Boolean, eintragen: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(34.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 68.dp)
            .shadow(12.dp, form, ambientColor = Color.Black.copy(alpha = 0.14f), spotColor = Color.Black.copy(alpha = 0.14f))
            .background(f.surf, form)
            .border(0.5.dp, f.line2, form)
            .padding(start = 22.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                VereinLogik.korbZeile(stueck, betrag),
                style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
            )
            Text("Noch nicht eingetragen", style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
        }
        Knopf(
            if (laeuft) "Wird eingetragen …" else "Eintragen",
            stufe = Knopfstufe.HAUPT,
            breit = false,
            gesperrt = laeuft,
            aktion = eintragen,
        )
    }
}
