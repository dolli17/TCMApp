/*
 * Home - die Startseite im iOS-Stil (docs/design/ios-stil.md, Abschnitt 4;
 * HomeBildschirm.swift der iOS-App)
 *
 * Gruppierte Listen auf dem grauen Grund: grosser Titel "Hallo, Vorname",
 * darunter Datum · TC Muckensturm. Dann Heute (der naechste eigene Termin),
 * zwei Knoepfe, Jetzt frei (hoechstens drei Zeilen), Offene Spiele und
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
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.GrosserKopf
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.bildschirme.IconKachel
import de.tcmuckensturm.app.bildschirme.Knopf
import de.tcmuckensturm.app.bildschirme.Knopfgroesse
import de.tcmuckensturm.app.bildschirme.Knopfstufe
import de.tcmuckensturm.app.bildschirme.KopfLink
import de.tcmuckensturm.app.bildschirme.NebeneinanderOderUntereinander
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.plaetze.LocalZuPlaetze
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeZiel
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.bildschirme.verein.VereinZiel
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.app.widgets.WidgetBruecke
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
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
            val name = async { Abschnitt.von { d.meinName() } }
            val meine = async { Abschnitt.von { d.meineBuchungen() } }
            val plaetze = async { Abschnitt.von { d.plaetze() } }
            val plan = async { Abschnitt.von { d.tagesplan(heute) } }
            val einstellungen = async { Abschnitt.von { d.buchungseinstellungen() } }
            val arten = async { Abschnitt.von { d.buchungsarten() } }
            val offen = async { Abschnitt.von { d.offeneSpiele() } }
            val events = async { Abschnitt.von { d.veranstaltungen() } }

            val p = plaetze.await()
            val t = plan.await()
            val e = einstellungen.await()
            val a = arten.await()
            // "Jetzt frei" braucht vier Quellen; fehlt eine, fehlt der Abschnitt.
            val pw = p.wert
            val tw = t.wert
            val aw = a.wert
            val frei: Abschnitt<FreiDaten> = if (pw != null && tw != null && e is Abschnitt.Wert && aw != null) {
                Abschnitt.Wert(FreiDaten(heute, pw, tw, e.wert, aw.firstOrNull()?.durationMinutes ?: 60))
            } else {
                Abschnitt.Fehler(p.fehler ?: t.fehler ?: e.fehler ?: a.fehler ?: "Konnte nicht geladen werden.")
            }

            HomeInhalt(
                name = name.await().wert,
                termine = meine.await(),
                frei = frei,
                offen = offen.await(),
                events = events.await(),
            )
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
    val client = LocalSitzung.current.client
    val zuPlaetze = LocalZuPlaetze.current
    val zuVerein = LocalZuVerein.current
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
        ),
        nachladen = { modell.laden(nachladen = true) },
        glocke = { Glocke() },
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
)

/** Ohne Sitzung und Netz - fuer die Bildschirmfotos. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeAnsicht(
    zustand: HomeZustand,
    ziele: HomeZiele,
    nachladen: () -> Unit,
    jetzt: Instant = Instant.now(),
    glocke: @Composable () -> Unit,
) {
    val f = TcmTheme.farben
    val d = zustand.inhalt
    PullToRefreshBox(
        isRefreshing = zustand.aktualisiert,
        onRefresh = nachladen,
        modifier = Modifier
            .fillMaxSize()
            .background(f.gruppenGrund),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(horizontal = Abstand.gruppenRand)
                .padding(bottom = Abstand.abschnitt * 2),
        ) {
            GrosserKopf(HomeLogik.titel(d?.name?.vorname), unterzeile = HomeLogik.datumszeile(jetzt), glocke = glocke)
            when {
                d == null && zustand.laedt -> Box(
                    Modifier
                        .fillMaxWidth()
                        .padding(top = 40.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(color = f.muted)
                }
                d != null -> {
                    val erneut = Erneut(zustand.aktualisiert, nachladen)
                    AlsNaechstes(d.termine, erneut, ziele, jetzt)
                    Schnellaktionen(ziele)
                    JetztFrei(d.frei, erneut, ziele, jetzt)
                    OffeneSpiele(d.offen, HomeLogik.eigeneBuchungen(d.termine.wert.orEmpty()), erneut, ziele, jetzt)
                    DemnaechstImVerein(d.events, erneut, ziele, jetzt)
                }
                else -> Gruppe(Modifier.padding(top = Abstand.gruppe)) {
                    GruppenZeile("Die Startseite konnte nicht geladen werden.", titelFarbe = f.muted, erste = true)
                }
            }
        }
    }
}

// ---- Heute ------------------------------------------------------------------------

/** Der naechste eigene Termin. Gelb heisst "deins": der Marker mit "in 2 Stunden". */
@Composable
private fun AlsNaechstes(termine: Abschnitt<List<MeineBuchung>>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val kommende = Startseite.upcomingBookings(termine.wert.orEmpty(), jetzt)
    val erster = kommende.firstOrNull()
    val zuSpielen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = false)) }
    GruppenKopf(
        erster?.let { HomeLogik.terminKicker(it, jetzt).first } ?: "Heute",
        link = if (erster != null) KopfLink("Meine Spiele", aktion = zuSpielen) else null,
    )
    termine.fehler?.let {
        FehlerGruppe(it, erneut.laeuft, erneut.aktion)
        return
    }
    Gruppe {
        if (erster == null) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = Groesse.zeile)
                    .padding(horizontal = Abstand.gruppenRand, vertical = 12.dp)
                    .semantics(mergeDescendants = true) {},
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text("Noch nichts geplant", style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile), color = f.ink)
                Text(
                    "Such dir einen Platz – heute ist noch einiges frei.",
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentext),
                    color = f.muted,
                )
            }
            return@Gruppe
        }
        val wann = HomeLogik.terminKicker(erster, jetzt).second
        Row(
            Modifier
                .fillMaxWidth()
                .tippbar(HomeLogik.terminLabel(erster, jetzt), aktion = zuSpielen)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    buildAnnotatedString {
                        append(Zeit.minutesToTime(Zeit.minutesOf(erster.startsAt)))
                        withStyle(SpanStyle(fontSize = 20.sp, fontWeight = Schrift.gewichtNormal, color = f.muted)) {
                            append(" Uhr")
                        }
                    },
                    style = TcmSchrift.rolle(Schrift.Rolle.grosseZahl).copy(fontFeatureSettings = "tnum"),
                    color = f.ink,
                    maxLines = 1,
                )
                Text(
                    HomeLogik.terminOrt(erster),
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentext),
                    color = f.ink2,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (wann != null) DeinMarker(wann)
            ZeilenPfeil()
        }
    }
    if (kommende.size > 1) GruppenFuss(HomeLogik.weitereTermine(kommende.size - 1))
}

// ---- Die zwei Knoepfe ---------------------------------------------------------------

/** "Platz buchen" ist die eine Hauptaktion (gefuellt blau), "Getränk" die zweite (getoent). */
@Composable
private fun Schnellaktionen(ziele: HomeZiele) {
    Box(Modifier.padding(top = Abstand.gruppe)) {
        // Bei grosser Schrift untereinander (U5).
        NebeneinanderOderUntereinander(abstand = 12.dp) { m ->
            Knopf(
                "Platz buchen", m, Knopfstufe.HAUPT, Knopfgroesse.NORMAL,
                breit = false, symbol = Icons.Outlined.Add, eng = true,
            ) { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
            Knopf(
                "Getränk", m, Knopfstufe.ZWEIT, Knopfgroesse.NORMAL,
                breit = false, symbol = Icons.Outlined.ShoppingCart, eng = true,
                beschreibung = "Getränk eintragen", aktion = ziele.zuGetraenken,
            )
        }
    }
}

// ---- Jetzt frei ---------------------------------------------------------------------

@Composable
private fun JetztFrei(frei: Abschnitt<FreiDaten>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val karten = frei.wert?.let { HomeLogik.jetztFreiKarten(it, jetzt) }.orEmpty()
    val zuBelegung = { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
    GruppenKopf(
        "Jetzt frei",
        link = if (karten.size > HomeLogik.FREI_ZEILEN) KopfLink("Alle ${karten.size} anzeigen", aktion = zuBelegung) else null,
        zusatz = if (karten.isEmpty()) null else HomeLogik.freiZaehler(karten.size),
    )
    frei.fehler?.let {
        FehlerGruppe(it, erneut.laeuft, erneut.aktion)
        return
    }
    Gruppe {
        if (karten.isEmpty()) {
            GruppenZeile("Gerade ist kein Platz frei.", titelFarbe = f.muted, wert = "Belegung", erste = true, aktion = zuBelegung)
        }
        // Hoechstens drei, damit die offenen Spiele im Bild bleiben; der Rest steht in der Belegung.
        karten.take(HomeLogik.FREI_ZEILEN).forEachIndexed { i, k ->
            if (i > 0) GruppenTrenner(Abstand.gruppenRand + 8.dp + 12.dp)
            Row(
                Modifier
                    .fillMaxWidth()
                    .tippbar("${k.name}, frei bis ${k.bis}, buchen", aktion = zuBelegung)
                    .heightIn(min = Groesse.zeile)
                    .padding(start = Abstand.gruppenRand, end = 8.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    Modifier
                        .size(8.dp)
                        .clip(CircleShape)
                        .background(f.blue),
                )
                Text(
                    k.name,
                    style = TcmSchrift.rolle(Schrift.Rolle.zeile),
                    color = f.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    "frei bis ${k.bis}",
                    style = TcmSchrift.rolle(Schrift.Rolle.zeile).copy(fontFeatureSettings = "tnum"),
                    color = f.muted,
                    maxLines = 1,
                )
                ZeilenPfeil()
            }
        }
    }
}

// ---- Offene Spiele --------------------------------------------------------------------

@Composable
private fun OffeneSpiele(offen: Abschnitt<List<OffenesSpiel>>, eigene: Set<String>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    val liste = HomeLogik.offeneSpiele(offen.wert.orEmpty())
    val zuOffenen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = true)) }
    GruppenKopf("Offene Spiele", link = if (liste.isEmpty()) null else KopfLink("Alle anzeigen", "Alle offenen Spiele anzeigen", zuOffenen))
    offen.fehler?.let {
        FehlerGruppe(it, erneut.laeuft, erneut.aktion)
        return
    }
    Gruppe {
        if (liste.isEmpty()) {
            GruppenZeile("Gerade sucht niemand Mitspieler.", titelFarbe = f.muted, erste = true)
        }
        liste.forEachIndexed { i, o ->
            if (i > 0) GruppenTrenner()
            val wann = HomeLogik.offenesSpielWann(o, jetzt)
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = Groesse.zeile)
                    .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(
                    Modifier
                        .weight(1f)
                        .semantics(mergeDescendants = true) {},
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Text(
                        wann,
                        style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"),
                        color = f.ink,
                        maxLines = 1,
                    )
                    Text(
                        HomeLogik.offenesSpielZeile(o, eigenes = o.bookingId in eigene),
                        style = TcmSchrift.rolle(Schrift.Rolle.nebentext),
                        color = f.ink2,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    HomeLogik.offenesSpielFilter(o)?.let {
                        Text(
                            it,
                            style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontWeight = Schrift.gewichtHalbfett),
                            color = f.blueInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.clearAndSetSemantics { contentDescription = "Nur für $it" },
                        )
                    }
                }
                if (o.binDabei == true) {
                    // Gelb heisst "deins".
                    DeinMarker("Du bist dabei")
                } else {
                    Knopf(
                        "Mitspielen",
                        stufe = Knopfstufe.ZWEIT,
                        groesse = Knopfgroesse.KLEIN,
                        breit = false,
                        beschreibung = "Mitspielen: ${o.typeName ?: ""}, $wann",
                        aktion = zuOffenen,
                    )
                }
            }
        }
    }
}

// ---- Demnaechst im Verein ----------------------------------------------------------------

/** Die naechste Veranstaltung als Zeile mit Kalender-Kachel; der Rest steht unter Verein. */
@Composable
private fun DemnaechstImVerein(events: Abschnitt<List<MitgliedEvent>>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant) {
    val f = TcmTheme.farben
    events.fehler?.let {
        GruppenKopf("Demnächst im Verein")
        FehlerGruppe(it, erneut.laeuft, erneut.aktion)
        return
    }
    val e = Veranstaltungen.eventDemnaechst(events.wert.orEmpty(), jetzt, 1).firstOrNull() ?: return
    val tag = Zeit.datum(e.startsAt)?.let(Zeit::heuteLang) ?: ""
    GruppenKopf("Demnächst im Verein")
    Gruppe {
        Row(
            Modifier
                .fillMaxWidth()
                .tippbar("Demnächst im Verein: $tag, ${e.title ?: ""}") { ziele.zuVeranstaltung(e.id) }
                .heightIn(min = Groesse.zeile)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Abstand.m),
        ) {
            IconKachel(Icons.Outlined.DateRange)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(e.title ?: "", style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink)
                Text(tag, style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.muted)
            }
            ZeilenPfeil()
        }
    }
}
