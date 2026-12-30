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
 *
 * Beim Start steht zuerst der letzte Stand da (daten/LetzterStand.kt), nur
 * "Jetzt frei" wartet auf die frische Antwort. Bleibt sie aus, bleibt der Rest
 * stehen, und oben steht der Fehler mit dem Zeitpunkt des Stands.
 */

package de.tcmuckensturm.app.bildschirme.home

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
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
import de.tcmuckensturm.app.R
import de.tcmuckensturm.app.bildschirme.Vereinsbild
import de.tcmuckensturm.app.bildschirme.tagesmotiv
import de.tcmuckensturm.app.bildschirme.plaetze.Platzwunsch
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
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
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.nachrichten.GlockeKnopf
import de.tcmuckensturm.app.bildschirme.plaetze.LocalZuPlaetze
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeZiel
import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.LocalZuVerein
import de.tcmuckensturm.app.bildschirme.verein.VereinZiel
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.Sitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.widgets.WidgetBruecke
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

// ---- Zustand ------------------------------------------------------------------

data class HomeZustand(
    val inhalt: HomeInhalt? = null,
    /** Das erste Laden laeuft noch; der letzte Stand steht vielleicht schon da. */
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
)

class HomeModell(
    private val sitzung: Sitzung,
    /** Fuer die Widgets (WidgetBruecke), wie WidgetBruecke.ablegen in iOS. */
    private val ablegen: suspend (HomeInhalt) -> Unit = {},
) : ViewModel() {
    private val _zustand = MutableStateFlow(
        HomeZustand(Instant.now().let { jetzt -> sitzung.letzterStand?.takeIf { it.brauchbar(jetzt) }?.let { HomeInhalt.aus(it, jetzt) } }),
    )
    val zustand: StateFlow<HomeZustand> = _zustand.asStateFlow()

    private var auftrag: Job? = null

    init {
        laden(nachladen = false)
    }

    /** `nachladen`: von Hand (Herunterziehen, "Erneut versuchen") - mit Kreis. Sonst still. Das juengste Laden gilt. */
    fun laden(nachladen: Boolean) {
        if (nachladen) _zustand.value = _zustand.value.copy(aktualisiert = true)
        auftrag?.cancel()
        auftrag = viewModelScope.launch {
            val vorher = _zustand.value
            // Von Hand: Der Kreis bleibt, bis supabase-kt die Sitzung erneuert hat (es versucht es alle zehn Sekunden).
            val beleg = if (nachladen) {
                withTimeoutOrNull(Sitzung.FRIST) {
                    sitzung.gilt.first()
                    sitzung.beleg()
                }
            } else {
                sitzung.beleg()
            }
            val bisher = sitzung.beantwortet.value
            var neu = if (beleg == null) {
                HomeInhalt.ohneVerbindung(vorher.inhalt?.mitglied ?: true)
            } else {
                lade(sitzung.startdaten, mitglied = vorher.inhalt?.mitglied) { if (vorher.laedt) sitzung.ichVomStart() else sitzung.ladeIch() }
            }
            // Fiel ich() hier aus und kam inzwischen anderswo nach, gilt diese Antwort.
            val ich = sitzung.ich.value
            if (neu.ich == null && ich != null && sitzung.beantwortet.value != bisher) {
                neu = if (ich.mitglied == neu.mitglied) neu.copy(name = ich.name, ich = ich) else lade(sitzung.startdaten, mitglied = ich.mitglied) { ich }
            }
            _zustand.value = HomeZustand(inhalt = neu.ueber(vorher.inhalt), laedt = false, aktualisiert = false)
            if (beleg != null) viewModelScope.launch { merken(beleg, neu) }
        }
    }

    private suspend fun merken(beleg: Sitzung.Beleg, neu: HomeInhalt) {
        // Beim Ausblenden nach dem Abmelden laeuft das noch, Stand und Widgets sind da schon geleert.
        if (!sitzung.giltNoch(beleg)) return
        val ich = neu.ich
        if (neu.abgelehnt) {
            sitzung.standVergessen()
        } else if (neu.vollstaendig && ich != null) {
            sitzung.standMerken(beleg, ich, neu.termine.wert.orEmpty(), neu.offen.wert.orEmpty(), neu.events.wert.orEmpty(), neu.geladen)
        }
        ablegen(neu)
    }

    /**
     * Die Sitzung gilt wieder oder ich() kam nach: Was ohne Antwort blieb, kommt still nach. `nurIch`: Nur wenn ich() hier
     * noch fehlt - die Antwort kann die eigene sein, und fiele etwas anderes dauernd aus, finge es sonst endlos von vorn an.
     */
    fun nachholen(nurIch: Boolean) {
        val inhalt = _zustand.value.inhalt ?: return
        if (auftrag?.isActive == true) return
        if (inhalt.ich == null || (!nurIch && inhalt.ohneAntwort)) laden(nachladen = false)
    }

    /** Was nur Mitglieder fragen duerfen. */
    private class Teile(
        val termine: Abschnitt<List<MeineBuchung>>,
        val frei: Abschnitt<FreiDaten>,
        val offen: Abschnitt<List<OffenesSpiel>>,
        val events: Abschnitt<List<MitgliedEvent>>,
    )

    companion object {
        /**
         * @param mitglied ob die Person zuletzt Mitglied war: Dann wartet das Uebrige nicht auf ich(). Sagt die Antwort
         *   etwas anderes, gilt sie. null, wenn es noch niemand weiss.
         */
        suspend fun lade(
            d: Startdaten,
            jetzt: Instant = Instant.now(),
            mitglied: Boolean? = null,
            ichFragen: suspend () -> Ich = d::ich,
        ): HomeInhalt = coroutineScope {
            val heute = Zeit.berlinDay(jetzt)
            val frage = async { Abschnitt.von { ichFragen() } }
            // Ohne Mitgliedschaft (ein ausgetretenes Mitglied, das Thekengeraet)
            // lehnen die RPCs fuer Mitglieder ab; Home fragt sie dann nicht
            // (TCM-97, wie nurMitglied in apps/web/src/app/page.tsx). Ohne
            // Antwort von ich() wird gefragt wie bisher.
            val vermutet = mitglied ?: frage.await().wert?.mitglied ?: true
            val vorab = async { teile(d, heute, vermutet) }
            val antwort = frage.await()
            val ich = antwort.wert
            val ist = ich?.mitglied ?: vermutet
            val teile = if (!ist && antwort is Abschnitt.Fehler) {
                // Mehr fragt Home hier nicht: Die leeren Listen saehen sonst aus wie frisch geladen.
                Teile(antwort, antwort, antwort, antwort)
            } else if (ist == vermutet) {
                vorab.await()
            } else {
                vorab.cancel()
                teile(d, heute, ist)
            }
            HomeInhalt(
                name = ich?.name,
                termine = teile.termine,
                frei = teile.frei,
                offen = teile.offen,
                events = teile.events,
                mitglied = ist,
                ich = ich,
                geladen = jetzt,
            )
        }

        private suspend fun teile(d: Startdaten, heute: String, mitglied: Boolean): Teile = coroutineScope {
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
                listOf(p, t, e, a).firstNotNullOf { it as? Abschnitt.Fehler }
            }
            Teile(meine.await(), frei, offen.await(), events.await())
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
    val zuPlaetze = LocalZuPlaetze.current
    val zuVerein = LocalZuVerein.current
    val context = LocalContext.current.applicationContext
    val modell = viewModel { HomeModell(sitzung) { WidgetBruecke.ablegen(context, it) } }
    val zustand by modell.zustand.collectAsStateWithLifecycle()

    // Zurueck auf Home (Tab oder Neuigkeiten): still nachladen, ohne Ladekreis.
    LaunchedEffect(Unit) { if (!zustand.laedt) modell.laden(nachladen = false) }
    LaunchedEffect(modell) { merge(sitzung.gilt.map { false }, sitzung.beantwortet.map { true }).collect(modell::nachholen) }

    var jetzt by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(modell) {
        while (true) {
            delay(60_000L - jetzt.toEpochMilli() % 60_000L)
            val neu = Instant.now()
            if (Zeit.berlinDay(neu) != Zeit.berlinDay(jetzt)) modell.laden(nachladen = false)
            jetzt = neu
        }
    }
    HomeAnsicht(
        zustand = zustand,
        jetzt = jetzt,
        ziele = HomeZiele(
            zuPlaetze = zuPlaetze,
            zuGetraenken = { zuVerein(VereinZiel.Getraenke) },
            zuVeranstaltung = { zuVerein(VereinZiel.Veranstaltung(it)) },
            zuNachrichten = zuNachrichten,
            zuVeranstaltungen = { zuVerein(VereinZiel.Veranstaltungen) },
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
)

/** Blendet nur Abschnitte ein, die beim letzten Abruf noch gefehlt haben. */
@Composable
private fun HomeAbschnitt(daten: Abschnitt<*>, gemeinsam: Boolean, inhalt: @Composable (Modifier) -> Unit) {
    val da = daten.fehler == null
    val sichtbar = animateFloatAsState(
        targetValue = if (da) 1f else 0f,
        animationSpec = tween(if (da && !ruhig()) 180 else 0),
        label = "Abschnitt nachgeladen",
    )
    if (!gemeinsam || da) {
        inhalt(if (da) Modifier.graphicsLayer { alpha = sichtbar.value } else Modifier)
    }
}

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
            val erneut = Erneut(zustand.aktualisiert, nachladen)
            when {
                d == null && zustand.laedt -> HomeLaedt()
                d != null && d.mitglied -> {
                    val fehler = listOfNotNull(d.termine.fehler, d.frei.fehler, d.offen.fehler, d.events.fehler)
                    val gemeinsam = fehler.size > 1 || d.veraltet != null
                    if (d.veraltet != null) {
                        StandKarte(d.veraltet, fehler, erneut, jetzt)
                    } else if (gemeinsam) {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Vereinsbild(R.drawable.tcm_regen, Modifier.clip(RoundedCornerShape(20.dp)), format = 3.65f)
                            FehlerKarte(fehler.distinct().joinToString(" "), erneut.laeuft, erneut.aktion)
                        }
                    }
                    val nachSpiel = HomeLogik.nachSpiel(d.termine.wert.orEmpty(), jetzt)
                    HomeAbschnitt(d.termine, gemeinsam) { AlsNaechstes(d, erneut, ziele, jetzt, nachSpiel, it) }
                    Schnellaktionen(ziele, d.frei.wert, jetzt, nachSpiel)
                    HomeAbschnitt(d.frei, gemeinsam) { JetztFrei(d.frei, erneut, ziele, jetzt, it) }
                    HomeAbschnitt(d.offen, gemeinsam) {
                        OffeneSpiele(d.offen, HomeLogik.eigeneBuchungen(d.termine.wert.orEmpty()), erneut, ziele, jetzt, it)
                    }
                    HomeAbschnitt(d.events, gemeinsam) { DemnaechstImVerein(d.events, erneut, ziele, jetzt, it) }
                }
                // Ohne Mitgliedschaft (TCM-97, wie das Web): ein ruhiger Hinweis
                // statt Buchen, Jetzt frei und Offene Spiele.
                d != null -> {
                    if (d.veraltet != null) StandKarte(d.veraltet, emptyList(), erneut, jetzt)
                    nurMitglieder(NurMitglieder.HOME)
                    HomeAbschnitt(d.events, gemeinsam = false) { DemnaechstImVerein(d.events, erneut, ziele, jetzt, it) }
                }
                else -> Text("Die Startseite konnte nicht geladen werden.", style = Entwurf.body, color = f.muted)
            }
        }
    }
}

// ---- Bausteine ------------------------------------------------------------------

/** Das Laden scheiterte, darunter steht noch der fruehere Stand. */
@Composable
private fun StandKarte(veraltet: Veraltet, fehler: List<String>, erneut: Erneut, jetzt: Instant) {
    val gruende = (fehler + veraltet.fehler).distinct().joinToString(" ")
    FehlerKarte("$gruende ${HomeLogik.standText(veraltet.seit, jetzt)}", erneut.laeuft, erneut.aktion)
}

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

/** Der Rest der Startseite steht schon, nur dieser Abschnitt wartet noch. */
@Composable
private fun LaedtFlaeche(hoehe: Int, radius: Int, breite: Float = 1f) {
    Box(
        Modifier
            .fillMaxWidth(breite)
            .height(hoehe.dp)
            .background(TcmTheme.farben.chip, RoundedCornerShape(radius.dp))
            .semantics { contentDescription = "Wird geladen" },
    )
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
        Text(initialen, style = Entwurf.schrift(11.sp, FontWeight.Bold), color = if (dein) f.goldInk else f.blueInk, maxLines = 1)
    }
}

// ---- Als Naechstes ------------------------------------------------------------------

/**
 * Der naechste eigene Termin als hellblaue Karte, darunter "und N weitere
 * Termine"; ohne Termin ein Bild der Anlage. Ein Tipp führt
 * zu den Spielen.
 */
@Composable
private fun AlsNaechstes(d: HomeInhalt, erneut: Erneut, ziele: HomeZiele, jetzt: Instant, nachSpiel: Boolean, modifier: Modifier) {
    val f = TcmTheme.farben
    val termine = d.termine
    val kommende = Startseite.upcomingBookings(termine.wert.orEmpty(), jetzt)
    val erster = kommende.firstOrNull()
    val weitere = kommende.size - 1
    val zuSpielen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = false)) }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf(
            erster?.let { HomeLogik.terminKicker(it, jetzt).first } ?: "Heute",
            verweis = "Meine Spiele",
            aktion = zuSpielen,
        )
        val fehler = termine.fehler
        when {
            fehler != null -> FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
            termine is Abschnitt.Laedt -> LaedtFlaeche(150, radius = 24)
            erster != null -> {
                TerminKarte(erster, d.name, jetzt, zuSpielen)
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
            else -> KeinTermin(jetzt, nachSpiel)
        }
    }
}

@Composable
private fun TerminKarte(t: MeineBuchung, ich: MeinName?, jetzt: Instant, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val (tag, wann) = HomeLogik.terminKicker(t, jetzt)
    val (monat, tagZahl) = HomeLogik.datumKachel(t.beginn)
    val mit = HomeLogik.mitNamen(t, ich)
    val initialen = HomeLogik.initialen(ich)
    val laeuft = HomeLogik.fortschritt(t, jetzt) != null
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(24.dp))
            .background(f.blueSoft)
            .clickable(role = Role.Button, onClick = aktion)
            .clearAndSetSemantics { contentDescription = HomeLogik.terminLabel(t, ich, jetzt) }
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
                    if (t.binBucher == true) DeinMarker(HomeLogik.GEBUCHT)
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    MitZeile(Modifier.weight(1f))
                    if (mit.isEmpty()) Spacer(Modifier.weight(1f))
                    if (t.binBucher == true) DeinMarker(HomeLogik.GEBUCHT)
                }
            }
        } else {
            Text(HomeLogik.mitText(t, ich), style = Entwurf.subheadline, color = f.ink2)
        }
    }
}

@Composable
private fun KeinTermin(jetzt: Instant, nachSpiel: Boolean) {
    val f = TcmTheme.farben
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(f.surf2)) {
        Vereinsbild(tagesmotiv(jetzt), format = 3.65f)
        Text(
            if (nachSpiel) "Dein Spiel ist vorbei" else "Noch nichts geplant",
            style = Entwurf.headline, color = f.ink, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
        )
    }
}

// ---- Die zwei Aktionen ------------------------------------------------------------

/** Zwei Kacheln: "Platz buchen" und "Getränk eintragen"; bei grosser Schrift untereinander. */
@Composable
private fun Schnellaktionen(ziele: HomeZiele, frei: FreiDaten?, jetzt: Instant, nachSpiel: Boolean) {
    val zeit = remember(frei, jetzt) { frei?.let { HomeLogik.naechsteZeit(it, jetzt) } }
    val morgen = zeit == null && (frei?.einstellungen?.vorlaufTage ?: 0) > 0
    val beschriftung = when {
        zeit?.minute != null -> {
            val name = frei?.plaetze?.firstOrNull { it.id == zeit.platzId }?.name ?: "Platz"
            "$name ab ${Zeit.minutesToTime(zeit.minute)} Uhr"
        }
        morgen -> "Morgen ansehen"
        else -> "Zur Belegung"
    }
    NebeneinanderOderUntereinander(abstand = 12.dp) { m ->
        AktionsKachel("Platz buchen", Icons.Outlined.Add, m, !nachSpiel, beschriftung) {
            val sprung = zeit ?: if (morgen) Platzwunsch(PlaetzeLogik.verschiebe(Zeit.berlinDay(jetzt), 1)) else null
            ziele.zuPlaetze(if (sprung == null) PlaetzeZiel.Belegung else PlaetzeZiel.Plan(sprung))
        }
        AktionsKachel("Getränk eintragen", Symbol.glas, m, nachSpiel, if (nachSpiel) "Nach dem Spiel" else "Auf deinen Deckel", ziele.zuGetraenken)
    }
}

@Composable
private fun AktionsKachel(text: String, symbol: ImageVector, modifier: Modifier, vorrang: Boolean, hinweis: String, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Karte(modifier, flaeche = if (vorrang) f.blueSoft else f.surf, aktion = aktion) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(
                Modifier.size(40.dp).background(if (vorrang) f.blue else f.blueSoft, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(symbol, contentDescription = null, tint = if (vorrang) f.onBrand else f.blueInk, modifier = Modifier.size(22.dp))
            }
            Text(text, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            Text(hinweis, style = Entwurf.subheadline, color = f.ink2)
        }
    }
}

// ---- Jetzt frei --------------------------------------------------------------------

/** Freie Plaetze als Kapseln, quer zu wischen. */
@Composable
private fun JetztFrei(frei: Abschnitt<FreiDaten>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant, modifier: Modifier) {
    val f = TcmTheme.farben
    val karten = frei.wert?.let { HomeLogik.jetztFreiKarten(it, jetzt) }.orEmpty()
    val zuBelegung = { ziele.zuPlaetze(PlaetzeZiel.Belegung) }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf(
            "Jetzt frei",
            verweis = if (karten.isEmpty()) "Belegung" else "Alle ${karten.size} anzeigen",
            aktion = zuBelegung,
        )
        val fehler = frei.fehler
        when {
            fehler != null -> FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
            frei is Abschnitt.Laedt -> LaedtFlaeche(44, breite = 0.8f, radius = 22)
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
                            .clickable(role = Role.Button) {
                                ziele.zuPlaetze(PlaetzeZiel.Plan(Platzwunsch(Zeit.berlinDay(jetzt), k.id, k.minute)))
                            }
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
private fun OffeneSpiele(offen: Abschnitt<List<OffenesSpiel>>, eigene: Set<String>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant, modifier: Modifier) {
    val f = TcmTheme.farben
    val liste = HomeLogik.offeneSpiele(offen.wert.orEmpty())
    val zuOffenen = { ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = true)) }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        AbschnittKopf("Offene Spiele", verweis = if (liste.isEmpty()) null else "Alle anzeigen", aktion = zuOffenen)
        val fehler = offen.fehler
        if (fehler != null) {
            FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
        } else if (offen is Abschnitt.Laedt) {
            LaedtFlaeche(56, radius = 12)
        } else if (liste.isEmpty()) {
            GrauFlaeche { Text("Gerade sucht niemand Mitspieler.", style = Entwurf.subheadline, color = f.ink2) }
        }
        liste.forEachIndexed { i, o ->
            key(o.belegungId) {
                if (i > 0) Trennlinie(if (grosseSchrift()) 0.dp else 70.dp)
                SpielZeile(o, o.istEigene == true || eigene.contains(o.belegungId), jetzt) {
                    ziele.zuPlaetze(PlaetzeZiel.Spiele(offeneZuerst = true, spiel = o.belegungId))
                }
            }
        }
    }
}

@Composable
private fun SpielZeile(o: OffenesSpiel, eigenes: Boolean, jetzt: Instant, mitspielen: () -> Unit) {
    val f = TcmTheme.farben
    val wann = HomeLogik.offenesSpielWann(o, jetzt)
    val gross = grosseSchrift()
    val daten: @Composable (Modifier) -> Unit = { modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(HomeLogik.offenesSpielTitel(o), style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = if (gross) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis)
            Text(HomeLogik.offenesSpielOrt(o, eigenes), style = Entwurf.subheadline, color = f.ink2, maxLines = if (gross) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis)
            HomeLogik.offenesSpielFilter(o)?.let { zusatz ->
                Text(
                    zusatz,
                    style = Entwurf.schrift(13.sp, FontWeight.SemiBold),
                    color = f.blueInk,
                    maxLines = if (gross) Int.MAX_VALUE else 1,
                    modifier = Modifier.semantics { contentDescription = "Nur für $zusatz" },
                )
            }
        }
    }
    val aktion: @Composable () -> Unit = {
        if (eigenes || o.binDabei == true) {
            // Gelb heisst "deins".
            DeinMarker(if (eigenes) "Dein Spiel" else "Du bist dabei")
        } else {
            Box(
                Modifier
                    .heightIn(min = 44.dp)
                    .knopf(Kapsel, f.blueSoft, klein = true, aktion = mitspielen)
                    .clearAndSetSemantics { contentDescription = "Mitspielen: ${o.artName ?: ""}, $wann" }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text("Mitspielen", style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.blueInk)
            }
        }
    }
    val rahmen = Modifier.fillMaxWidth().padding(vertical = 10.dp)
    if (gross) {
        Column(rahmen, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(wann, style = Entwurf.headline, color = f.ink)
            daten(Modifier.fillMaxWidth())
            aktion()
        }
    } else {
        Row(rahmen, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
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
            daten(Modifier.weight(1f))
            aktion()
        }
    }
}

// ---- Demnaechst im Verein ----------------------------------------------------------

/** Die naechste Veranstaltung des Vereins; der Rest steht unter Verein. */
@Composable
private fun DemnaechstImVerein(events: Abschnitt<List<MitgliedEvent>>, erneut: Erneut, ziele: HomeZiele, jetzt: Instant, modifier: Modifier) {
    val f = TcmTheme.farben
    val fehler = events.fehler
    if (fehler != null) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AbschnittKopf("Demnächst im Verein")
            FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
        }
        return
    }
    val e = Veranstaltungen.eventDemnaechst(events.wert.orEmpty(), jetzt).firstOrNull() ?: return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf("Demnächst im Verein", verweis = "Alle", aktion = ziele.zuVeranstaltungen)
        val (datum, titel) = HomeLogik.eventStreifen(e)
        val (monat, tag) = HomeLogik.datumKachel(e.beginn)
        Karte(
            aktion = { ziele.zuVeranstaltung(e.id) },
            modifier = Modifier.clearAndSetSemantics { contentDescription = "Demnächst im Verein: $datum, $titel" },
        ) {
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
                ZeilenPfeil()
            }
        }
    }
}
