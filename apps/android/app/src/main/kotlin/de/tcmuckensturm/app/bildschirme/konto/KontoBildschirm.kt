/*
 * Konto (apps/mobile/app/(tabs)/konto.tsx, Bildschirme/Konto/KontoBildschirm.swift)
 *
 * Im iOS-Stil (docs/design/ios-stil.md, Abschnitt 4): oben die Profilzeile
 * (fuehrt zu "Persönlich" und "Einstellungen", KontoSeite.PROFIL), darunter
 * die Abrechnung als eine Zeile (fuehrt zu den Posten, KontoSeite.ABRECHNUNG),
 * der Arbeitsdienst mit Balken (fuehrt in den Reiter im Verein), Datenschutz,
 * Impressum, Abmelden und abgesetzt die Kuendigung. Meine Daten, Notfallkontakt,
 * Tennis, Einwilligungen, Mandat, Passwort und die Kuendigung oeffnen je ein Bottom
 * Sheet (KontoBlaetter.kt), statt als lange Formulare die Seite zu fuellen.
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl (etwa das Mandat), zeigt
 * nur ihr Abschnitt den Fehler, und der Rest der Seite bleibt gefuellt.
 * Gespeichert meldet eine Snackbar (in iOS ein Hinweis auf der Seite).
 *
 * Der Inhalt lebt im KontoModell (ViewModel am Eintrag des Tabs): Beim
 * Wechsel des Tabs bleibt er stehen und wird still nachgeladen (B19).
 */

package de.tcmuckensturm.app.bildschirme.konto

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
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Fehlerzeile
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrosserKopf
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.bildschirme.Hinweis
import de.tcmuckensturm.app.bildschirme.IconKachel
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.bildschirme.UnterseitenKopf
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.DienstBalken
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.Arbeitsdienst
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Forderung
import de.tcmuckensturm.app.daten.Initialen
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Mannschaftsdaten
import de.tcmuckensturm.app.daten.MeinProfil
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.ErscheinungsbildSpeicher
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Kontoloeschung
import de.tcmuckensturm.kern.Startseite
import io.github.jan.supabase.auth.auth
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Die Blaetter des Kontos. */
enum class KontoBlatt { DATEN, NOTFALL, TENNIS, EINWILLIGUNGEN, BANK, PASSWORT, LOESCHEN }

// ---- Laden ------------------------------------------------------------------

data class KontoZustand(
    val inhalt: KontoInhalt? = null,
    val laedt: Boolean = true,
    /** Ziehen zum Aktualisieren oder "Erneut versuchen" laeuft. */
    val aktualisiert: Boolean = false,
)

class KontoModell(
    private val konto: Kontodaten,
    private val start: Startdaten,
    private val mannschaft: Mannschaftsdaten,
) : ViewModel() {
    private val _zustand = MutableStateFlow(KontoZustand())
    val zustand: StateFlow<KontoZustand> = _zustand.asStateFlow()

    enum class Art { ERSTES, NACHLADEN, STILL }

    /** Beim Erscheinen: erst laden, danach still nachladen - etwa nach einem Getraenk (B19). */
    fun erscheinen() = laden(if (_zustand.value.inhalt == null) Art.ERSTES else Art.STILL)

    fun laden(art: Art) {
        if (art == Art.NACHLADEN) _zustand.update { it.copy(aktualisiert = true) }
        viewModelScope.launch {
            val neu = lade(konto, start, mannschaft)
            _zustand.update { KontoZustand(inhalt = neu, laedt = false, aktualisiert = false) }
        }
    }

    companion object {
        suspend fun lade(k: Kontodaten, s: Startdaten, m: Mannschaftsdaten): KontoInhalt = coroutineScope {
            val profil = async { Abschnitt.von { k.profil() } }
            val forderungen = async { Abschnitt.von { k.forderungen() } }
            val getraenke = async { Abschnitt.von { s.eigeneGetraenke() } }
            val dienst = async { Abschnitt.von { s.arbeitsdienst() } }
            val mandat = async { Abschnitt.von { k.mandat() } }
            val merkmale = async { Abschnitt.von { k.merkmale() } }
            val tennis = async { Abschnitt.von { k.tennis() } }
            val mannschaft = async { Abschnitt.von { m.meineMannschaft() } }
            val einladungen = async { Abschnitt.von { m.einladungen() } }
            KontoInhalt(
                profil = profil.await(),
                forderungen = forderungen.await(),
                getraenke = getraenke.await(),
                dienst = dienst.await(),
                mandat = mandat.await(),
                merkmale = merkmale.await(),
                tennis = tennis.await(),
                mannschaft = mannschaft.await(),
                einladungen = einladungen.await(),
            )
        }
    }
}

// ---- Bildschirm -------------------------------------------------------------

/**
 * Welche Seite des Kontos gezeigt wird. Alle drei teilen sich das KontoModell
 * am Eintrag KontoStart (KontoGraph); Blaetter und Meldungen gehoeren der
 * Seite, auf der sie aufgehen.
 */
enum class KontoSeite { START, PROFIL, ABRECHNUNG }

/** Die Spruenge zwischen den Seiten des Kontos. */
class KontoWege(
    val zuMannschaft: () -> Unit = {},
    val zuProfil: () -> Unit = {},
    val zuAbrechnung: () -> Unit = {},
    val zuArbeitsdienst: () -> Unit = {},
    val zurueck: () -> Unit = {},
)

@Composable
fun KontoBildschirm(
    seite: KontoSeite = KontoSeite.START,
    wege: KontoWege = KontoWege(),
    /** Wo das Modell haengt; die Unterseiten nehmen das von KontoStart. */
    modellOwner: ViewModelStoreOwner? = null,
) {
    val sitzung = LocalSitzung.current
    val context = LocalContext.current
    val links = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    val kontodaten = remember(sitzung) { Kontodaten(sitzung.client) }
    val mannschaftsdaten = remember(sitzung) { Mannschaftsdaten(sitzung.client) }
    val init: () -> KontoModell = { KontoModell(kontodaten, Startdaten(sitzung.client), mannschaftsdaten) }
    val modell = if (modellOwner == null) viewModel { init() } else viewModel(modellOwner) { init() }
    val zustand by modell.zustand.collectAsStateWithLifecycle()
    val speicher = remember { ErscheinungsbildSpeicher.fuer(context) }
    val erscheinungsbild by speicher.wahl.collectAsStateWithLifecycle(Erscheinungsbild.SYSTEM)
    val snackbar = remember { SnackbarHostState() }
    var blatt by rememberSaveable { mutableStateOf<KontoBlatt?>(null) }
    var abmeldenFragen by rememberSaveable { mutableStateOf(false) }
    val aktionen = remember(sitzung) { SitzungsAktionen(kontodaten, sitzung, mannschaftsdaten) }

    // Zurueck auf den Tab, etwa nach einem Getraenk: die Forderungen stimmen sonst nicht mehr (B19).
    // Auf jeder Seite, auch den Unterseiten: wer auf "Abrechnung" steht, den Tab wechselt und
    // zurueckkommt, sieht frische Posten (B19). Mit Inhalt laedt das still nach.
    LaunchedEffect(Unit) { modell.erscheinen() }

    Box(Modifier.fillMaxSize()) {
        PullToRefreshBox(
            isRefreshing = zustand.aktualisiert,
            onRefresh = { modell.laden(KontoModell.Art.NACHLADEN) },
            modifier = Modifier.fillMaxSize(),
        ) {
            KontoAnsicht(
                zustand = zustand,
                erscheinungsbild = erscheinungsbild,
                datenschutz = sitzung.umgebung.webLink("/datenschutz"),
                impressum = sitzung.umgebung.webLink("/impressum"),
                oeffnen = { blatt = it },
                erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
                erscheinungsbildWaehlen = { neu -> scope.launch { speicher.setzen(neu) } },
                link = { links.openUri(it) },
                abmelden = { abmeldenFragen = true },
                glocke = { Glocke() },
                push = { PushSchalter(symbol = true) },
                seite = seite,
                wege = wege,
            )
        }
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(Abstand.rand))
    }

    blatt?.let { art ->
        KontoBlattFenster(
            art = art,
            inhalt = zustand.inhalt,
            email = sitzung.client.auth.currentUserOrNull()?.email,
            aktionen = aktionen,
            zu = { blatt = null },
            gespeichert = { text ->
                blatt = null
                scope.launch { snackbar.showSnackbar(text) }
                modell.laden(KontoModell.Art.STILL)
            },
            geaendert = { modell.laden(KontoModell.Art.STILL) },
            erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
        )
    }

    // Ein Fehltipp am Ende der Liste meldete sofort ab (U28).
    if (abmeldenFragen) {
        AlertDialog(
            onDismissRequest = { abmeldenFragen = false },
            title = { Text("Wirklich abmelden?") },
            dismissButton = { TextButton(onClick = { abmeldenFragen = false }) { Text("Abbrechen") } },
            confirmButton = {
                TextButton(onClick = {
                    abmeldenFragen = false
                    // Sitzung.abmelden ist die eine Stelle (dort auch das Abmelden fuer Push).
                    scope.launch { sitzung.abmelden() }
                }) { Text("Abmelden", color = TcmTheme.farben.redInk) }
            },
        )
    }
}

/** Die Seite ohne Sitzung und Netz - so zeichnen sie auch die Screenshot-Tests. */
@Composable
fun KontoAnsicht(
    zustand: KontoZustand,
    erscheinungsbild: Erscheinungsbild,
    datenschutz: String?,
    impressum: String?,
    oeffnen: (KontoBlatt) -> Unit,
    erneut: () -> Unit,
    erscheinungsbildWaehlen: (Erscheinungsbild) -> Unit,
    link: (String) -> Unit,
    abmelden: () -> Unit,
    /** Rechts oben; im Betrieb die Glocke, in den Screenshot-Tests GlockeKnopf ohne Netz. */
    glocke: @Composable () -> Unit = {},
    /** "Mitteilungen aufs Handy"; im Betrieb PushSchalter, in den Screenshot-Tests ohne Geraet. */
    push: @Composable () -> Unit = { PushSchalterAnsicht(an = false, symbol = true) },
    jetzt: Instant = Instant.now(),
    seite: KontoSeite = KontoSeite.START,
    wege: KontoWege = KontoWege(),
) {
    val f = TcmTheme.farben
    val d = zustand.inhalt
    Column(
        Modifier
            .fillMaxSize()
            .background(f.gruppenGrund)
            .verticalScroll(rememberScrollState())
            .statusBarsPadding()
            .padding(bottom = Abstand.abschnitt * 2),
    ) {
        when (seite) {
            KontoSeite.START -> Box(Modifier.padding(horizontal = Abstand.gruppenRand)) { GrosserKopf("Konto", glocke = glocke) }
            KontoSeite.PROFIL -> UnterseitenKopf(KontoLogik.profilTitel(d?.profil?.wert), wege.zurueck)
            KontoSeite.ABRECHNUNG -> UnterseitenKopf("Abrechnung", wege.zurueck)
        }
        Column(Modifier.padding(horizontal = Abstand.gruppenRand)) {
            if (d == null) {
                Ladekreis()
                return@Column
            }
            val nochmal = Erneut(zustand.aktualisiert, erneut)
            when (seite) {
                KontoSeite.START -> {
                    Profilzeile(d.profil, nochmal, wege.zuProfil)
                    AbrechnungKurz(d.forderungen, d.getraenke, nochmal, wege.zuAbrechnung)
                    ArbeitsdienstZeile(d.dienst, nochmal, wege.zuArbeitsdienst)
                    // Datenschutz und Impressum liegen im Web; ohne Basisadresse (lokal) fehlen die Zeilen.
                    if (datenschutz != null && impressum != null) {
                        Gruppe(Modifier.padding(top = Abstand.gruppe)) {
                            RechtZeile("Datenschutz", Icons.Outlined.Lock, erste = true) { link(datenschutz) }
                            RechtZeile("Impressum", Icons.Outlined.Info, erste = false) { link(impressum) }
                        }
                    }
                    Gruppe(Modifier.padding(top = Abstand.gruppe)) {
                        GruppenZeile("Abmelden", titelFarbe = f.redInk, erste = true, pfeil = false, aktion = abmelden)
                    }
                    // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                    Gruppe(Modifier.padding(top = Abstand.abschnitt + Abstand.gruppe)) {
                        GruppenZeile(Kontoloeschung.TITEL, titelFarbe = f.redInk, erste = true, pfeil = false) { oeffnen(KontoBlatt.LOESCHEN) }
                    }
                }
                KontoSeite.PROFIL -> {
                    Persoenlich(d, oeffnen, wege.zuMannschaft)
                    Einstellungen(d, erscheinungsbild, oeffnen, erscheinungsbildWaehlen, push)
                }
                KontoSeite.ABRECHNUNG -> Abrechnung(d.forderungen, d.getraenke, nochmal, jetzt)
            }
        }
    }
}

// ---- Profilzeile ------------------------------------------------------------

/** Wer man ist, wie die Apple-ID-Zeile oben in den Einstellungen; ein Tippen oeffnet Persoenliches und Einstellungen. */
@Composable
private fun Profilzeile(profil: Abschnitt<MeinProfil?>, erneut: Erneut, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val p = profil.wert
    val vorname = p?.firstName ?: ""
    val nachname = p?.lastName ?: ""
    val marken = KontoLogik.markenZeile(p)
    Gruppe(Modifier.padding(top = Abstand.s)) {
        Row(
            Modifier
                .fillMaxWidth()
                .tippbar(listOfNotNull("$vorname $nachname", marken, "Öffnet Persönliches und Einstellungen").joinToString(", "), aktion = aktion)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(
                Modifier
                    .size(60.dp)
                    .background(Brush.verticalGradient(listOf(f.blue.copy(alpha = 0.75f), f.blue)), CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                GedeckelteSchrift {
                    Text(
                        Initialen.von(vorname, nachname),
                        style = TcmSchrift.rolle(Schrift.Rolle.summe).copy(fontWeight = Schrift.gewichtHalbfett),
                        color = f.onBrand,
                    )
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(
                    "$vorname $nachname",
                    style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontSize = 20.sp),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                if (marken != null) Text(marken, style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.muted)
            }
            ZeilenPfeil()
        }
        profil.fehler?.let {
            GruppenTrenner()
            Box(Modifier.padding(Abstand.s)) { Fehlerzeile(it, erneut.laeuft, erneut.aktion) }
        }
    }
}

// ---- Abrechnung -------------------------------------------------------------

/** Im Konto nur der Stand: was zusammen offen ist; ein Tippen zeigt die Posten (KontoSeite.ABRECHNUNG). */
@Composable
private fun AbrechnungKurz(
    forderungen: Abschnitt<List<Forderung>>,
    getraenke: Abschnitt<List<EigenesGetraenk>>,
    erneut: Erneut,
    aktion: () -> Unit,
) {
    val f = TcmTheme.farben
    val fehler = forderungen.fehler ?: getraenke.fehler
    val offen = KontoLogik.offen(forderungen.wert.orEmpty())
    val zurueck = offen.count { it.status == "returned" }
    val laufend = Startseite.sumOpenDrinks(getraenke.wert.orEmpty())
    val summe = KontoLogik.summe(offen, laufend)
    val posten = KontoLogik.posten(offen, laufend)
    GruppenKopf("Abrechnung")
    if (fehler != null) FehlerGruppe(fehler, erneut.laeuft, erneut.aktion)
    KontoLogik.zurueckText(zurueck)?.let { Box(Modifier.padding(top = Abstand.s)) { Hinweis(it) } }
    // Nach einem Ladefehler waere "Nichts offen" falsch beruhigend.
    if (fehler != null && posten == 0) return
    val (titel, unter) = KontoLogik.abrechnungKurz(posten)
    Gruppe(if (fehler != null || zurueck > 0) Modifier.padding(top = Abstand.s) else Modifier) {
        GruppenZeile(
            titel,
            aktionLabel = "Zeigt die einzelnen Posten",
            unterzeile = unter,
            symbol = EuroSymbol,
            symbolFarbe = if (zurueck > 0) f.red else f.blue,
            erste = true,
            rechts = {
                Text(Geld.formatCents(summe), style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"), color = f.ink)
            },
            aktion = aktion,
        )
    }
}

/**
 * Die Posten im Einzelnen. "Abrechnung" statt "Offene Forderungen" wie im
 * Web: der laufende Getraenkemonat steht hier als Normalfall ("läuft noch")
 * und ist keine Schuld (U76).
 */
@Composable
private fun Abrechnung(
    forderungen: Abschnitt<List<Forderung>>,
    getraenke: Abschnitt<List<EigenesGetraenk>>,
    erneut: Erneut,
    jetzt: Instant,
) {
    val f = TcmTheme.farben
    val fehler = forderungen.fehler ?: getraenke.fehler
    val offen = KontoLogik.offen(forderungen.wert.orEmpty())
    val zurueck = offen.count { it.status == "returned" }
    // Die Getraenke des laufenden Monats sind noch keine Forderung - sie stehen trotzdem da.
    val laufend = Startseite.sumOpenDrinks(getraenke.wert.orEmpty())
    val summe = KontoLogik.summe(offen, laufend)

    GruppenKopf("Abrechnung")
    if (fehler != null) FehlerGruppe(fehler, erneut.laeuft, erneut.aktion)
    KontoLogik.zurueckText(zurueck)?.let { Box(Modifier.padding(top = Abstand.s)) { Hinweis(it) } }
    // Nach einem Ladefehler waere "Nichts offen" falsch beruhigend.
    if (fehler != null && offen.isEmpty() && laufend == 0) return
    Gruppe(if (fehler != null || zurueck > 0) Modifier.padding(top = Abstand.s) else Modifier) {
        offen.forEachIndexed { i, forderung ->
            AbrechnungsZeile(
                titel = KontoLogik.forderungTitel(forderung),
                beschreibung = forderung.description,
                marke = KontoLogik.statusmarke(forderung.status ?: "", forderung.dueDate),
                betrag = forderung.amountCents ?: 0,
                erste = i == 0,
            )
        }
        if (laufend > 0) {
            AbrechnungsZeile(
                titel = KontoLogik.getraenkeTitel(jetzt),
                beschreibung = null,
                marke = KontoLogik.statusmarke("laufend", null),
                betrag = laufend,
                erste = offen.isEmpty(),
            )
        }
        if (offen.isEmpty() && laufend == 0) {
            GruppenZeile("Nichts offen.", titelFarbe = f.muted, erste = true)
        } else {
            GruppenTrenner()
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = Groesse.zeile)
                    .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp)
                    .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Zusammen", style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile), color = f.ink, modifier = Modifier.weight(1f))
                Text(Geld.formatCents(summe), style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"), color = f.ink)
            }
        }
    }
}

@Composable
private fun AbrechnungsZeile(titel: String, beschreibung: String?, marke: Statusmarke, betrag: Int, erste: Boolean) {
    val f = TcmTheme.farben
    Column(Modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner()
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = Groesse.zeile)
                .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp)
                .semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(titel, style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink, maxLines = 1)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StatusmarkeAnsicht(marke)
                    if (!beschreibung.isNullOrEmpty()) {
                        Text(beschreibung, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted, maxLines = 1)
                    }
                }
            }
            Text(Geld.formatCents(betrag), style = TcmSchrift.rolle(Schrift.Rolle.zeile).copy(fontFeatureSettings = "tnum"), color = f.ink)
        }
    }
}

// ---- Arbeitsdienst ----------------------------------------------------------

/** Der Stand mit Balken; ein Tipp fuehrt in den Reiter Arbeitsdienst im Verein. */
@Composable
private fun ArbeitsdienstZeile(dienst: Abschnitt<Arbeitsdienst?>, erneut: Erneut, aktion: () -> Unit) {
    val f = TcmTheme.farben
    dienst.fehler?.let {
        GruppenKopf("Arbeitsdienst")
        FehlerGruppe(it, erneut.laeuft, erneut.aktion)
        return
    }
    val d = dienst.wert ?: return
    val soll = d.requiredHours ?: 0.0
    GruppenKopf("Arbeitsdienst")
    Gruppe {
        Column(
            Modifier
                .fillMaxWidth()
                .tippbar(listOf(KontoLogik.dienstZeile(d), KontoLogik.dienstBedienText(d)).joinToString(", "), aktion = aktion)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 10.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(Modifier.heightIn(min = 24.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(KontoLogik.dienstZeile(d), style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink, modifier = Modifier.weight(1f))
                Text(KontoLogik.dienstWert(d), style = TcmSchrift.rolle(Schrift.Rolle.zeile).copy(fontFeatureSettings = "tnum"), color = f.muted)
                ZeilenPfeil()
            }
            if (soll > 0) Box(Modifier.padding(end = 8.dp)) { DienstBalken(d) }
        }
    }
    GruppenFuss(KontoLogik.dienstText(d))
}

// ---- Rechtliches ------------------------------------------------------------

/** Ein Verweis ins Web: Kachel in muted, rechts der Pfeil schraeg nach oben. */
@Composable
private fun RechtZeile(titel: String, symbol: ImageVector, erste: Boolean, aktion: () -> Unit) {
    GruppenZeile(
        titel,
        symbol = symbol,
        symbolFarbe = TcmTheme.farben.muted,
        erste = erste,
        pfeil = false,
        rechts = {
            Icon(
                Icons.AutoMirrored.Outlined.ArrowForward,
                contentDescription = null,
                tint = TcmTheme.farben.line2,
                modifier = Modifier
                    .padding(end = 4.dp)
                    .size(18.dp)
                    .rotate(-45f),
            )
        },
        aktion = aktion,
    )
}

// ---- Persoenlich und Einstellungen ------------------------------------------

@Composable
private fun Persoenlich(d: KontoInhalt, oeffnen: (KontoBlatt) -> Unit, zuMannschaft: () -> Unit) {
    GruppenKopf("Persönlich")
    Gruppe {
        GruppenZeile("Meine Daten", symbol = Icons.Outlined.Person, erste = true) { oeffnen(KontoBlatt.DATEN) }
        GruppenZeile("Notfallkontakt", symbol = Icons.Outlined.Phone) { oeffnen(KontoBlatt.NOTFALL) }
        // Der Stand in einer Zeile; nach einem Ladefehler keiner, das Blatt nennt den Fehler.
        val tennis = d.tennis
        GruppenZeile(
            "Tennis",
            symbol = TennisSymbol,
            unterzeile = if (tennis.fehler == null) KontoLogik.tennisUebersicht(tennis.wert) else null,
        ) { oeffnen(KontoBlatt.TENNIS) }
        // Nur mit Mannschaft oder offener Einladung; ein Ladefehler blendet den Eintrag aus.
        val mannschaft = d.mannschaft.wert
        val einladungen = d.einladungen.wert
        if (MannschaftLogik.zeigeEintrag(mannschaft, einladungen)) {
            GruppenZeile(
                MannschaftLogik.TITEL,
                symbol = MannschaftSymbol,
                unterzeile = MannschaftLogik.eintragUntertitel(mannschaft, einladungen),
                aktion = zuMannschaft,
            )
        }
        GruppenZeile("Bankverbindung & Mandat", symbol = BankSymbol) { oeffnen(KontoBlatt.BANK) }
    }
}

@Composable
private fun Einstellungen(
    d: KontoInhalt,
    erscheinungsbild: Erscheinungsbild,
    oeffnen: (KontoBlatt) -> Unit,
    erscheinungsbildWaehlen: (Erscheinungsbild) -> Unit,
    push: @Composable () -> Unit,
) {
    GruppenKopf("Einstellungen")
    Gruppe {
        push()
        if (KontoLogik.zeigeEinwilligungen(d.merkmale.wert)) {
            GruppenZeile("Einwilligungen", symbol = Icons.Outlined.CheckCircle) { oeffnen(KontoBlatt.EINWILLIGUNGEN) }
        }
        GruppenZeile("Passwort ändern", symbol = Icons.Outlined.Lock) { oeffnen(KontoBlatt.PASSWORT) }
        GruppenTrenner(Abstand.gruppenRand + 29.dp + Abstand.m)
        Column(
            Modifier.padding(start = Abstand.gruppenRand, end = Abstand.gruppenRand, top = 10.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Abstand.m)) {
                IconKachel(Icons.Outlined.Settings)
                Text("Erscheinungsbild", style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = TcmTheme.farben.ink)
            }
            Segment(
                optionen = Erscheinungsbild.entries.map { it to it.titel },
                gewaehlt = erscheinungsbild,
                beschriftung = "Erscheinungsbild",
                rolle = Role.RadioButton,
                wahl = erscheinungsbildWaehlen,
            )
        }
    }
}

/** Das Euro-Zeichen fuer die Kachel der Abrechnung (Material hat in core keins). */
private val EuroSymbol: ImageVector by lazy {
    ImageVector.Builder("Euro", 24.dp, 24.dp, 24f, 24f).path(fill = SolidColor(Color.Black)) {
        // Material "euro" (Apache 2.0)
        moveTo(15f, 18.5f)
        curveToRelative(-2.51f, 0f, -4.68f, -1.42f, -5.76f, -3.5f)
        horizontalLineTo(15f)
        lineToRelative(1f, -2f)
        horizontalLineTo(8.58f)
        curveToRelative(-0.05f, -0.33f, -0.08f, -0.66f, -0.08f, -1f)
        reflectiveCurveToRelative(0.03f, -0.67f, 0.08f, -1f)
        horizontalLineTo(15f)
        lineToRelative(1f, -2f)
        horizontalLineTo(9.24f)
        curveTo(10.32f, 6.92f, 12.5f, 5.5f, 15f, 5.5f)
        curveToRelative(1.61f, 0f, 3.09f, 0.59f, 4.23f, 1.57f)
        lineTo(21f, 5.3f)
        curveTo(19.41f, 3.87f, 17.3f, 3f, 15f, 3f)
        curveToRelative(-3.92f, 0f, -7.24f, 2.51f, -8.48f, 6f)
        horizontalLineTo(3f)
        lineToRelative(-1f, 2f)
        horizontalLineToRelative(4.06f)
        curveToRelative(-0.04f, 0.33f, -0.06f, 0.66f, -0.06f, 1f)
        reflectiveCurveToRelative(0.02f, 0.67f, 0.06f, 1f)
        horizontalLineTo(3f)
        lineToRelative(-1f, 2f)
        horizontalLineToRelative(4.52f)
        curveToRelative(1.24f, 3.49f, 4.56f, 6f, 8.48f, 6f)
        curveToRelative(2.31f, 0f, 4.41f, -0.87f, 6f, -2.3f)
        lineToRelative(-1.78f, -1.77f)
        curveToRelative(-1.13f, 0.98f, -2.6f, 1.57f, -4.22f, 1.57f)
        close()
    }.build()
}
