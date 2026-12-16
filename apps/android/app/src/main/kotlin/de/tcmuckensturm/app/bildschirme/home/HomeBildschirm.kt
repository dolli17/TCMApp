/*
 * Home - die Startseite im iOS-Stil (docs/design/ios-stil.md, Abschnitt 4;
 * HomeBildschirm.swift der iOS-App)
 *
 * Nach dem Entwurf "hell und luftig": weisser Grund, klein das Datum, gross
 * "Hallo, Vorname", rechts die Glocke. Dann der naechste eigene Termin als
 * hellblaue Karte, zwei Kacheln, Jetzt frei als Kapseln, Offene Spiele und
 * Demnaechst im Verein. Nur Lesen - gebucht und eingetragen wird auf den
 * Bildschirmen, auf die die Zeilen fuehren (Plaetze ueber LocalZuPlaetze,
 * Getraenke und Veranstaltungen ueber LocalZuVerein).
 *
 * Farben: kraeftiges Blau nur "Platz buchen", Gelb nur am eigenen Termin und
 * an "Du bist dabei".
 *
 * Alle Abschnitte laden parallel und jeder fuer sich: schlaegt einer fehl,
 * steht dort der Fehler, und der Rest bleibt gefuellt. Der Inhalt liegt in
 * einem ViewModel und ueberlebt so Tabwechsel; zurueck auf Home wird still
 * nachgeladen, ohne Ladekreis.
 */

package de.tcmuckensturm.app.bildschirme.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.DatumKachel
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.LaeuftPunkt
import de.tcmuckensturm.app.bildschirme.MarkeKlein
import de.tcmuckensturm.app.bildschirme.NebeneinanderOderUntereinander
import de.tcmuckensturm.app.bildschirme.NurFuerMitglieder
import de.tcmuckensturm.app.bildschirme.NurFuerMitgliederAnsicht
import de.tcmuckensturm.app.bildschirme.NurMitglieder
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.grosseSchrift
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.plaetze.LocalZuPlaetze
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeZiel
import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.LocalVereinZustand
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.bildschirme.verein.VereinZiel
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.widgets.WidgetBruecke
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.KreisTermin
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.TerminPerson
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// ---- Zustand ------------------------------------------------------------------

data class HomeZustand(
    val inhalt: HomeInhalt? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
)

class HomeModell(
    private val daten: Startdaten,
    /** Fuer die Widgets (WidgetBruecke), wie WidgetBruecke.ablegen in iOS. */
    private val ablegen: suspend (HomeInhalt) -> Unit = {},
) : ViewModel() {
    private val _zustand = MutableStateFlow(HomeZustand())
    val zustand: StateFlow<HomeZustand> = _zustand.asStateFlow()

    init {
        laden(nachladen = false)
    }

    /** `nachladen`: von Hand (Herunterziehen, "Erneut versuchen") - mit Kreis. Sonst still. */
    fun laden(nachladen: Boolean) {
        if (nachladen) _zustand.value = _zustand.value.copy(aktualisiert = true)
        viewModelScope.launch {
            val neu = lade(daten)
            launch { ablegen(neu) }
            _zustand.value = HomeZustand(inhalt = neu, laedt = false, aktualisiert = false)
        }
    }

    companion object {
        suspend fun lade(d: Startdaten, jetzt: Instant = Instant.now()): HomeInhalt = coroutineScope {
            val heute = Zeit.berlinDay(jetzt)
            val ich = async { Abschnitt.von { d.ich() } }
            // Die Termine der Kinder laufen neben den eigenen, sobald ich() da ist.
            val vertreten = async { ich.await().wert?.let { ladeVertretene(d, it) }.orEmpty() }
            // Ohne Mitgliedschaft (ein Elternteil, ein ausgetretenes Mitglied, das
            // Thekengeraet) lehnen die RPCs fuer Mitglieder ab; Home fragt sie dann
            // nicht (TCM-97, wie nurMitglied in apps/web/src/app/page.tsx). Ohne
            // Antwort von ich() wird gefragt wie bisher.
            val mitglied = ich.await().wert?.mitglied ?: true
            fun <T> nurMitglied(leer: T, laden: suspend () -> T) =
                async<Abschnitt<T>> { if (mitglied) Abschnitt.von { laden() } else Abschnitt.Wert(leer) }
            val meine = nurMitglied(emptyList()) { d.meineBuchungen() }
            val plaetze = nurMitglied(emptyList()) { d.plaetze() }
            val plan = nurMitglied(emptyList()) { d.tagesplan(heute) }
            val einstellungen = nurMitglied<de.tcmuckensturm.app.daten.Buchungsregeln?>(null) { d.buchungsregeln() }
            val arten = nurMitglied(emptyList()) { d.buchungsarten() }
            val offen = nurMitglied(emptyList()) { d.offeneSpiele() }
            val events = nurMitglied(emptyList()) { d.veranstaltungen() }

            val p = plaetze.await()
            val t = plan.await()
            val e = einstellungen.await()
            val a = arten.await()
            // "Jetzt frei" braucht vier Quellen; fehlt eine, fehlt der Abschnitt.
            val pw = p.wert
            val tw = t.wert
            val aw = a.wert
            val frei: Abschnitt<FreiDaten> = if (pw != null && tw != null && e is Abschnitt.Wert && aw != null) {
                Abschnitt.Wert(FreiDaten(heute, pw, tw, e.wert, aw.firstOrNull()?.dauerMinuten ?: 60))
            } else {
                Abschnitt.Fehler(p.fehler ?: t.fehler ?: e.fehler ?: a.fehler ?: "Konnte nicht geladen werden.")
            }

            val i = ich.await().wert
            HomeInhalt(
                name = i?.name,
                termine = meine.await(),
                frei = frei,
                offen = offen.await(),
                events = events.await(),
                selbstId = i?.person?.id,
                vertreten = vertreten.await(),
                mitglied = mitglied,
            )
        }

        /**
         * Je vertretene Person ihre Buchungen und Veranstaltungen, mit ihrem
         * Kopf (Teil 22, N-h; ladeVertretene in HomeBildschirm.swift).
         * Schlaegt eine Abfrage fehl, bleibt nur diese Liste leer; ein
         * abgelehnter Kopf aendert hier die Wahl im Umschalter nicht.
         * Personen ohne laufende Mitgliedschaft fragt sie nicht (Teil 23, Z-j,
         * wie apps/web/src/app/page.tsx): die RPCs lehnen sie ohnehin ab.
         */
        suspend fun ladeVertretene(d: Startdaten, ich: Ich): List<VertreteneTermine> = coroutineScope {
            IchLogik.vertretenePersonen(ich).filter { it.mitglied }.map { p ->
                async {
                    val fuer = d.fuer(ich, p)
                    val buchungen = async { Abschnitt.von { fuer.meineBuchungen() }.wert.orEmpty() }
                    val events = async { Abschnitt.von { fuer.veranstaltungen() }.wert.orEmpty() }
                    VertreteneTermine(p, buchungen.await(), events.await())
                }
            }.awaitAll()
        }
    }
}

// ---- Bildschirm ---------------------------------------------------------------

@Composable
fun HomeBildschirm(zuNachrichten: () -> Unit) {
    // Vorschau und Bildschirmfotos (etwa die Tabs) haben keine Sitzung: nur der Kopf, ohne Netz.
    if (LocalInspectionMode.current) {
        val ziele = HomeZiele({}, {}, {}, zuNachrichten)
        // Feste Uhr: die Vorschau und die Bildschirmfotos der Tabs aendern sich nicht mit jedem Tag.
        HomeAnsicht(HomeZustand(), ziele, nachladen = {}, jetzt = HomeLogik.VORSCHAU_JETZT, glocke = { GlockeKnopf(0) {} })
        return
    }
    val sitzung = LocalSitzung.current
    val client = sitzung.client
    val scope = rememberCoroutineScope()
    val zuPlaetze = LocalZuPlaetze.current
    val zuVerein = LocalZuVerein.current
    val verein = LocalVereinZustand.current
    val context = LocalContext.current.applicationContext
    val modell = viewModel { HomeModell(Startdaten(client)) { WidgetBruecke.ablegen(context, it) } }
    val zustand by modell.zustand.collectAsStateWithLifecycle()

    // Zurueck auf Home (Tab oder Neuigkeiten): still nachladen, ohne Ladekreis.
    LaunchedEffect(Unit) { if (zustand.inhalt != null) modell.laden(nachladen = false) }

    HomeAnsicht(
        zustand = zustand,
        ziele = HomeZiele(
            zuPlaetze = zuPlaetze,
            zuGetraenken = { zuVerein(VereinZiel.Getraenke) },
            zuVeranstaltung = { zuVerein(VereinZiel.Veranstaltung(it)) },
            zuNachrichten = zuNachrichten,
            zuVeranstaltungen = { zuVerein(VereinZiel.Veranstaltungen) },
            // Eine Veranstaltung eines Kindes oeffnet sich im Verein fuer das Kind
            // („Für“, VereinFuer). Einen Umschalter gibt es nicht mehr.
            wechselZu = { p ->
                scope.launch { verein.waehlenFuerTermin(p) }
            },
        ),
        nachladen = { modell.laden(nachladen = true) },
        glocke = { Glocke() },
        nurMitglieder = { NurFuerMitglieder(it) },
    )
}

/** Wohin die Zeilen und Knoepfe auf Home fuehren. */
data class HomeZiele(
    /** In den Tab Plaetze, dort in die Belegung oder die Spiele. */
    val zuPlaetze: (PlaetzeZiel) -> Unit,
    val zuGetraenken: () -> Unit,
    val zuVeranstaltung: (String) -> Unit,
    /** Der Bildschirm "Neuigkeiten" liegt weiter im Graphen (Push); Home selbst verweist nicht mehr darauf. */
    val zuNachrichten: () -> Unit,
    /** "Alle" bei "Demnächst im Verein": der Reiter Veranstaltungen. */
    val zuVeranstaltungen: () -> Unit = {},
    /** Vor dem Sprung zu einer Veranstaltung: „Für“ im Verein auf die Person des Termins stellen. */
    val wechselZu: (TerminPerson) -> Unit = {},
)

/** Ohne Sitzung und Netz - fuer die Bildschirmfotos. */
@Composable
fun HomeAnsicht(
    zustand: HomeZustand,
    ziele: HomeZiele,
    nachladen: () -> Unit,
    jetzt: Instant = Instant.now(),
    glocke: @Composable () -> Unit,
    /** Der Hinweis fuer Nichtmitglieder; im Betrieb mit "Mitglied werden", in den Bildschirmfotos ohne Sitzung. */
    nurMitglieder: @Composable (String) -> Unit = { NurFuerMitgliederAnsicht(it, null) {} },
) {
    val f = TcmTheme.farben
    val d = zustand.inhalt
    TennisAktualisieren(
        laeuft = zustand.aktualisiert,
        aktualisieren = nachladen,
        modifier = Modifier
            .fillMaxSize()
            .background(f.bg),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = Entwurf.rand)
                .padding(top = 14.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(26.dp),
        ) {
            // Eigener Kopf wie im Entwurf: klein das Datum, gross der Gruss, rechts die Glocke.
            SeitenKopf(HomeLogik.titel(d?.name?.vorname), kicker = HomeLogik.kopfDatum(jetzt)) { glocke() }
            when {
                d == null && zustand.laedt -> HomeLaedt()
                d != null && d.mitglied -> {
                    val erneut = Erneut(zustand.aktualisiert, nachladen)
                    AlsNaechstes(d, erneut, ziele, jetzt)
                    Schnellaktionen(ziele)
                    JetztFrei(d.frei, erneut, ziele, jetzt)
                    OffeneSpiele(d.offen, HomeLogik.eigeneBuchungen(d.termine.wert.orEmpty()), erneut, ziele, jetzt)
                    DemnaechstImVerein(d.events, HomeLogik.vertreteneEvents(d.vertreten, jetzt, n = Int.MAX_VALUE), erneut, ziele, jetzt)
                }
                // Ohne Mitgliedschaft (TCM-97, wie das Web): die Termine der Kinder,
                // sonst ein ruhiger Hinweis statt Buchen, Jetzt frei und Offene Spiele.
                d != null -> {
                    val erneut = Erneut(zustand.aktualisiert, nachladen)
                    if (d.vertreten.isNotEmpty()) AlsNaechstes(d, erneut, ziele, jetzt)
                    nurMitglieder(NurMitglieder.HOME)
                    DemnaechstImVerein(d.events, HomeLogik.vertreteneEvents(d.vertreten, jetzt, n = Int.MAX_VALUE), erneut, ziele, jetzt)
                }
                else -> Text("Die Startseite konnte nicht geladen werden.", style = Entwurf.body, color = f.muted)
            }
        }
    }
}

// ---- Bausteine ------------------------------------------------------------------

/** Ladezustand wie im Entwurf: graue Bloecke in der Form der Abschnitte. */
@Composable
private fun HomeLaedt() {
    @Composable
    fun Block(hoehe: Int, breite: Float = 1f, radius: Int, modifier: Modifier = Modifier) {
        Box(
            modifier
                .fillMaxWidth(breite)
                .height(hoehe.dp)
                .background(TcmTheme.farben.chip, RoundedCornerShape(radius.dp)),
        )
    }
    Column(
        Modifier.semantics(mergeDescendants = true) { contentDescription = "Wird geladen" },
        verticalArrangement = Arrangement.spacedBy(26.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Block(22, 0.3f, 8)
            Block(150, radius = 24)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Block(96, radius = 20, modifier = Modifier.weight(1f))
            Block(96, radius = 20, modifier = Modifier.weight(1f))
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Block(22, 0.36f, 8)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.width(150.dp).height(44.dp).background(TcmTheme.farben.chip, Kapsel))
                Box(Modifier.width(150.dp).height(44.dp).background(TcmTheme.farben.chip, Kapsel))
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Block(22, 0.44f, 8)
            Block(56, radius = 12)
            Block(56, radius = 12)
        }
    }
}

/** Runder Avatar mit Initialen; der eigene mit gelbem Ring ("deins"). */
@Composable
private fun KleinerAvatar(initialen: String, dein: Boolean = false) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .size(36.dp)
            .background(f.blueSoft, CircleShape)
            .padding(2.dp)
            .background(if (dein) f.goldSoft else f.surf, CircleShape)
            .border(if (dein) 2.dp else 1.dp, if (dein) f.gold else f.line2, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text(initialen, style = Entwurf.schrift(11.sp, FontWeight.Bold), color = if (dein) f.onGold else f.blueInk, maxLines = 1)
    }
}

// ---- Als Naechstes ------------------------------------------------------------------

/**
 * Der naechste Termin des Kreises als hellblaue Karte: der eigene oder der
 * eines vertretenen Kindes, dann mit seinem Namen (Teil 22, N-h). Darunter
 * die weiteren Termine der Kinder als Zeilen; ohne Termin eine leere Karte
 * mit "Platz buchen". Ein Tipp fuehrt zu den Spielen; die zeigen die des
 * Kreises ohnehin.
 */
@Composable
private fun AlsNaechstes(d: HomeInhalt, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val termine = d.termine
    val kreis = HomeLogik.kreisTermine(termine.wert.orEmpty(), HomeLogik.selbst(d.selbstId, d.name), d.vertreten, jetzt)
    val (erster, zeilen, weitere) = HomeLogik.aufteilen(kreis)
    val zuSpielen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = false)) }
    // Die Plaetze zeigen die Spiele des Kreises ohnehin; keine Wahl noetig.
    val zuTermin = { _: KreisTermin<MeineBuchung> -> zuSpielen() }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf(
            erster?.let { HomeLogik.terminKicker(it.termin, jetzt).first } ?: "Heute",
            verweis = "Meine Spiele",
            aktion = zuSpielen,
        )
        val fehler = termine.fehler
        when {
            fehler != null -> FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
            erster != null -> {
                TerminKarte(erster, HomeLogik.kreisInitialen(erster, d.name, d.vertreten), jetzt) { zuTermin(erster) }
                zeilen.forEach { t -> key(HomeLogik.kennung(t)) { VertretenZeile(t, jetzt) { zuTermin(t) } } }
                if (weitere > 0) {
                    Text(
                        "${HomeLogik.weitereTermine(weitere)} ›",
                        style = Entwurf.subheadline,
                        color = f.ink2,
                        modifier = Modifier
                            .padding(horizontal = 4.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .tippbar(aktion = zuSpielen),
                    )
                }
            }
            else -> KeinTermin { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
        }
    }
}

/** Ein weiterer Termin eines Kindes: Datumskachel, Zeit und Art, rechts der Name. */
@Composable
private fun VertretenZeile(t: KreisTermin<MeineBuchung>, jetzt: Instant, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val (monat, tag) = HomeLogik.datumKachel(t.termin.beginn)
    Karte(aktion = aktion, modifier = Modifier.clearAndSetSemantics { contentDescription = HomeLogik.kreisLabel(t, jetzt) }) {
        Row(
            Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            DatumKachel(monat, tag)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    "${HomeLogik.terminKicker(t.termin, jetzt).first} · ${HomeLogik.zeitSpanne(t.termin)}",
                    style = Entwurf.schrift(17.sp, FontWeight.SemiBold),
                    color = f.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(HomeLogik.terminArt(t.termin), style = Entwurf.subheadline, color = f.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            HomeLogik.fuerText(t)?.let { MarkeKlein(it) }
            ZeilenPfeil()
        }
    }
}

@Composable
private fun TerminKarte(k: KreisTermin<MeineBuchung>, initialen: String, jetzt: Instant, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val t = k.termin
    val fuer = HomeLogik.fuerText(k)
    val (tag, wann) = HomeLogik.terminKicker(t, jetzt)
    val (monat, tagZahl) = HomeLogik.datumKachel(t.beginn)
    val mit = HomeLogik.mitNamen(t)
    val laeuft = HomeLogik.fortschritt(t, jetzt) != null
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(24.dp))
            .background(f.blueSoft)
            .clickable(role = Role.Button, onClick = aktion)
            .clearAndSetSemantics { contentDescription = HomeLogik.kreisLabel(k, jetzt) }
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(
                Modifier
                    .size(60.dp, 64.dp)
                    .background(f.surf, RoundedCornerShape(14.dp)),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Text(monat, style = Entwurf.schrift(12.sp, FontWeight.Bold), color = f.blueInk)
                Text(tagZahl, style = Entwurf.schrift(28.sp, FontWeight.ExtraBold).copy(lineHeight = 32.sp), color = f.ink)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                // Der Termin eines Kindes traegt seinen Namen (terminNamen).
                if (fuer != null) Text(fuer, style = Entwurf.schrift(15.sp, FontWeight.Bold), color = f.blueInk, maxLines = 1)
                if (wann != null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (laeuft) {
                            Box(Modifier.background(f.green.copy(alpha = 0.2f), CircleShape).padding(3.dp)) { LaeuftPunkt() }
                        }
                        Text(wann, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (laeuft) f.greenInk else f.blueInk)
                    }
                }
                Text(HomeLogik.zeitSpanne(t), style = Entwurf.schrift(22.sp, FontWeight.ExtraBold), color = f.ink, maxLines = 1)
                Text(HomeLogik.terminArt(t), style = Entwurf.subheadline, color = f.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            ZeilenPfeil()
        }
        // Laeuft der Termin, zeigt ein gruener Balken, wie weit er ist (jede Minute neu).
        if (laeuft) {
            var nun by remember { mutableStateOf(jetzt) }
            LaunchedEffect(t.belegungId) {
                while (true) {
                    delay(60_000)
                    nun = Instant.now()
                }
            }
            val anteil = (HomeLogik.fortschritt(t, nun) ?: 1.0).toFloat()
            Box(Modifier.fillMaxWidth().height(6.dp).background(f.surf, Kapsel)) {
                Box(Modifier.fillMaxWidth(anteil).height(6.dp).background(f.green, Kapsel))
            }
        }
        // Unten: wer mitspielt, und gelb, wenn man selbst gebucht hat.
        if (mit.isNotEmpty() || t.binBucher == true) {
            val gross = grosseSchrift()
            @Composable
            fun MitZeile(modifier: Modifier) {
                if (mit.isEmpty()) return
                Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy((-6).dp)) {
                        if (initialen.isNotEmpty()) KleinerAvatar(initialen, dein = true)
                        mit.take(3).forEach { KleinerAvatar(HomeLogik.initialen(it)) }
                    }
                    Text(
                        "mit ${mit.joinToString(", ")}",
                        style = Entwurf.subheadline,
                        color = f.ink2,
                        maxLines = if (gross) 3 else 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (gross) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    MitZeile(Modifier)
                    if (t.binBucher == true) DeinMarker(HomeLogik.gebuchtText(k))
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    MitZeile(Modifier.weight(1f))
                    if (mit.isEmpty()) Spacer(Modifier.weight(1f))
                    if (t.binBucher == true) DeinMarker(HomeLogik.gebuchtText(k))
                }
            }
        } else {
            Text(HomeLogik.mitText(k), style = Entwurf.subheadline, color = f.ink2)
        }
    }
}

@Composable
private fun KeinTermin(buchen: () -> Unit) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .fillMaxWidth()
            .background(f.surf2, RoundedCornerShape(24.dp))
            .padding(horizontal = 20.dp, vertical = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(48.dp).background(f.surf, CircleShape), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.DateRange, contentDescription = null, tint = f.blue, modifier = Modifier.size(22.dp))
        }
        Text("Noch nichts geplant", style = Entwurf.headline, color = f.ink, modifier = Modifier.padding(top = 4.dp))
        Text(
            "Such dir einen Platz – heute ist noch einiges frei.",
            style = Entwurf.subheadline,
            color = f.ink2,
            textAlign = TextAlign.Center,
        )
        Box(
            Modifier
                .padding(top = 6.dp)
                .heightIn(min = 50.dp)
                .clip(Kapsel)
                .background(f.blue)
                .clickable(role = Role.Button, onClick = buchen)
                .padding(horizontal = 20.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text("Platz buchen", style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.onBrand)
        }
    }
}

// ---- Die zwei Aktionen ------------------------------------------------------------

/** Zwei Kacheln: "Platz buchen" und "Getränk eintragen"; bei grosser Schrift untereinander. */
@Composable
private fun Schnellaktionen(ziele: HomeZiele) {
    NebeneinanderOderUntereinander(abstand = 12.dp) { m ->
        AktionsKachel("Platz buchen", Icons.Outlined.Add, m) { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
        AktionsKachel("Getränk eintragen", Symbol.glas, m, ziele.zuGetraenken)
    }
}

@Composable
private fun AktionsKachel(text: String, symbol: ImageVector, modifier: Modifier, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Karte(modifier, aktion = aktion) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.size(40.dp).background(f.blueSoft, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
                Icon(symbol, contentDescription = null, tint = f.blue, modifier = Modifier.size(22.dp))
            }
            Text(text, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 2)
        }
    }
}

// ---- Jetzt frei --------------------------------------------------------------------

/** Freie Plaetze als Kapseln, quer zu wischen. */
@Composable
private fun JetztFrei(frei: Abschnitt<FreiDaten>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val karten = frei.wert?.let { HomeLogik.jetztFreiKarten(it, jetzt) }.orEmpty()
    val zuBelegung = { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf(
            "Jetzt frei",
            verweis = if (karten.isEmpty()) "Belegung" else "Alle ${karten.size} anzeigen",
            aktion = zuBelegung,
        )
        val fehler = frei.fehler
        when {
            fehler != null -> FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
            karten.isEmpty() -> GrauFlaeche { Text("Gerade ist kein Platz frei.", style = Entwurf.subheadline, color = f.ink2) }
            else -> Row(
                Modifier
                    .randlos(Entwurf.rand)
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = Entwurf.rand),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                for (k in karten) {
                    Row(
                        Modifier
                            .heightIn(min = 44.dp)
                            .clip(Kapsel)
                            .background(f.surf)
                            .border(1.dp, f.line, Kapsel)
                            .clickable(role = Role.Button, onClick = zuBelegung)
                            .clearAndSetSemantics { contentDescription = "${k.name}, frei bis ${k.bis}, buchen" }
                            .padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Box(Modifier.size(8.dp).background(f.green, CircleShape))
                        Text(k.name, style = Entwurf.schrift(15.sp, FontWeight.Bold), color = f.ink)
                        Text("bis ${k.bis}", style = Entwurf.subheadline, color = f.ink2)
                    }
                }
            }
        }
    }
}

// ---- Offene Spiele -----------------------------------------------------------------

@Composable
private fun OffeneSpiele(offen: Abschnitt<List<OffenesSpiel>>, eigene: Set<String>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val liste = HomeLogik.offeneSpiele(offen.wert.orEmpty())
    val zuOffenen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = true)) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        AbschnittKopf("Offene Spiele", verweis = if (liste.isEmpty()) null else "Alle anzeigen", aktion = zuOffenen)
        val fehler = offen.fehler
        if (fehler != null) {
            FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
        } else if (liste.isEmpty()) {
            GrauFlaeche { Text("Gerade sucht niemand Mitspieler.", style = Entwurf.subheadline, color = f.ink2) }
        }
        liste.forEachIndexed { i, o ->
            if (i > 0) Trennlinie(70.dp)
            SpielZeile(o, eigene.contains(o.belegungId), jetzt, zuOffenen)
        }
    }
}

@Composable
private fun SpielZeile(o: OffenesSpiel, eigenes: Boolean, jetzt: Instant, mitspielen: () -> Unit) {
    val f = TcmTheme.farben
    val wann = HomeLogik.offenesSpielWann(o, jetzt)
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(
            Modifier
                .width(58.dp)
                .clearAndSetSemantics { contentDescription = wann },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
            Text(HomeLogik.uhrzeit(o), style = Entwurf.headline, color = f.ink)
            Text(HomeLogik.offenesSpielTag(o, jetzt), style = Entwurf.caption, color = f.muted)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(HomeLogik.offenesSpielTitel(o), style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(HomeLogik.offenesSpielOrt(o, eigenes), style = Entwurf.subheadline, color = f.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            HomeLogik.offenesSpielFilter(o)?.let { zusatz ->
                Text(
                    zusatz,
                    style = Entwurf.schrift(13.sp, FontWeight.SemiBold),
                    color = f.blueInk,
                    maxLines = 1,
                    modifier = Modifier.semantics { contentDescription = "Nur für $zusatz" },
                )
            }
        }
        if (o.binDabei == true) {
            // Gelb heisst "deins".
            DeinMarker("Du bist dabei")
        } else {
            Box(
                Modifier
                    .heightIn(min = 36.dp)
                    .clip(Kapsel)
                    .background(f.blueSoft)
                    .clickable(role = Role.Button, onClick = mitspielen)
                    .semantics { contentDescription = "Mitspielen: ${o.artName ?: ""}, $wann" }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text("Mitspielen", style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.blueInk)
            }
        }
    }
}

// ---- Demnaechst im Verein ----------------------------------------------------------

/**
 * Die naechste Veranstaltung des Vereins; der Rest steht unter Verein. Dazu
 * jede, zu der ein vertretenes Kind angemeldet ist oder wartet, mit seinem
 * Namen; ein Tipp oeffnet sie im Verein fuer das Kind („Für“).
 */
@Composable
private fun DemnaechstImVerein(
    events: Abschnitt<List<MitgliedEvent>>,
    vertreten: List<KreisEvent>,
    erneut: Erneut,
    ziele: HomeZiele,
    jetzt: Instant,
) {
    val f = TcmTheme.farben
    val fehler = events.fehler
    if (fehler != null) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AbschnittKopf("Demnächst im Verein")
            FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
        }
        return
    }
    val e = Veranstaltungen.eventDemnaechst(events.wert.orEmpty(), jetzt).firstOrNull()
    // Die Veranstaltung des Vereins steht nicht noch einmal als Zeile eines Kindes da.
    val kinder = vertreten.filter { it.event.id != e?.id }.take(3)
    val kinderBeiErster = vertreten.firstOrNull { it.event.id == e?.id }
    if (e == null && kinder.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf("Demnächst im Verein", verweis = "Alle", aktion = ziele.zuVeranstaltungen)
        if (e != null) {
            val (datum, titel) = HomeLogik.eventStreifen(e)
            val (monat, tag) = HomeLogik.datumKachel(e.beginn)
            Karte(aktion = {
                // Ist ein Kind dabei, oeffnet der Tipp die Veranstaltung fuer das Kind (wie im Web).
                kinderBeiErster?.let { ziele.wechselZu(HomeLogik.terminPerson(it.fuer.first().first)) }
                ziele.zuVeranstaltung(e.id)
            }, modifier = Modifier.clearAndSetSemantics {
                contentDescription = "Demnächst im Verein: $datum, $titel" +
                    (kinderBeiErster?.let { ", angemeldet: ${HomeLogik.eventFuerText(it)}" } ?: "")
            }) {
                Row(
                    Modifier.padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    DatumKachel(monat, tag)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                        Text(datum, style = Entwurf.subheadline, color = f.ink2)
                    }
                    kinderBeiErster?.let { MarkeKlein(HomeLogik.eventFuerText(it)) }
                    ZeilenPfeil()
                }
            }
        }
        for (k in kinder) {
            key(k.event.id) {
                val (datum, titel) = HomeLogik.eventStreifen(k.event)
                val (monat, tag) = HomeLogik.datumKachel(k.event.beginn)
                Karte(
                    aktion = {
                        ziele.wechselZu(HomeLogik.terminPerson(k.fuer.first().first))
                        ziele.zuVeranstaltung(k.event.id)
                    },
                    modifier = Modifier.clearAndSetSemantics { contentDescription = HomeLogik.eventKreisLabel(k) },
                ) {
                    Row(
                        Modifier.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        DatumKachel(monat, tag)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 2)
                            Text(datum, style = Entwurf.subheadline, color = f.ink2)
                        }
                        MarkeKlein(HomeLogik.eventFuerText(k))
                        ZeilenPfeil()
                    }
                }
            }
        }
    }
}
