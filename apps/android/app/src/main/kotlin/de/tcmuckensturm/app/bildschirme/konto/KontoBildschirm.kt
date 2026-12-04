/*
 * Konto (Bildschirme/Konto/KontoBildschirm.swift)
 *
 * Wie der Entwurf der iOS-App: oben rechts die Glocke, der Name gross mit
 * Avatar (fuehrt zu Meine Daten), darunter blau, was offen ist, mit
 * "Abrechnung ansehen" (KontoSeite.ABRECHNUNG), die Karte "Persönlich"
 * (Meine Daten, Notfallkontakt, Tennis, Mannschaft, Bankverbindung,
 * Einstellungen), Datenschutz und Impressum, Abmelden und abgesetzt die
 * Kuendigung. Die Formulare sind eigene Seiten (KontoSeite.FORMULAR,
 * KontoBlaetter.kt); nur die Kuendigung bleibt ein Blatt.
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl (etwa das Mandat), zeigt
 * nur ihr Abschnitt den Fehler, und der Rest der Seite bleibt gefuellt.
 * Gespeichert meldet eine Rueckmeldung als Kapsel unten.
 *
 * Der Inhalt lebt im KontoModell (ViewModel am Eintrag des Tabs): Beim
 * Wechsel des Tabs bleibt er stehen und wird still nachgeladen (B19).
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.DatumKachel
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Pille
import de.tcmuckensturm.app.bildschirme.PillenTon
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.SymbolZeile
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZeilenEnde
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Forderung
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Mannschaftsdaten
import de.tcmuckensturm.app.daten.MeinProfil
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.ErscheinungsbildSpeicher
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Kontoloeschung
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Zeit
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

    private val _meldung = MutableStateFlow<String?>(null)

    /** "Gespeichert." aus einer Formularseite: zeigt die Seite darunter, wenn die Formularseite zu ist. */
    val meldung: StateFlow<String?> = _meldung.asStateFlow()

    fun melden(text: String) {
        _meldung.value = text
    }

    fun gemeldet() {
        _meldung.value = null
    }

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
 * Welche Seite des Kontos gezeigt wird. Alle teilen sich das KontoModell am
 * Eintrag KontoStart (KontoGraph).
 */
enum class KontoSeite { START, EINSTELLUNGEN, ABRECHNUNG, FORMULAR }

/** Die Spruenge zwischen den Seiten des Kontos. */
class KontoWege(
    val zuMannschaft: () -> Unit = {},
    val zuEinstellungen: () -> Unit = {},
    val zuAbrechnung: () -> Unit = {},
    val zuFormular: (KontoBlatt) -> Unit = {},
    val zurueck: () -> Unit = {},
)

@Composable
fun KontoBildschirm(
    seite: KontoSeite = KontoSeite.START,
    wege: KontoWege = KontoWege(),
    /** Wo das Modell haengt; die Unterseiten nehmen das von KontoStart. */
    modellOwner: ViewModelStoreOwner? = null,
    /** Nur mit KontoSeite.FORMULAR: welches Formular. */
    formular: KontoBlatt? = null,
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
    val meldung by modell.meldung.collectAsStateWithLifecycle()
    val speicher = remember { ErscheinungsbildSpeicher.fuer(context) }
    val erscheinungsbild by speicher.wahl.collectAsStateWithLifecycle(Erscheinungsbild.SYSTEM)
    val snackbar = remember { SnackbarHostState() }
    var kuendigen by rememberSaveable { mutableStateOf(false) }
    var abmeldenFragen by rememberSaveable { mutableStateOf(false) }
    val aktionen = remember(sitzung) { SitzungsAktionen(kontodaten, sitzung, mannschaftsdaten) }
    val oeffnen: (KontoBlatt) -> Unit = { if (it == KontoBlatt.LOESCHEN) kuendigen = true else wege.zuFormular(it) }

    // Zurueck auf den Tab, etwa nach einem Getraenk: die Forderungen stimmen sonst nicht mehr (B19).
    // Auf jeder Seite, auch den Unterseiten. Mit Inhalt laedt das still nach.
    LaunchedEffect(Unit) { modell.erscheinen() }
    // "Gespeichert." zeigt die Seite unter dem Formular, nicht das Formular selbst.
    LaunchedEffect(meldung, seite) {
        val text = meldung ?: return@LaunchedEffect
        if (seite == KontoSeite.FORMULAR) return@LaunchedEffect
        modell.gemeldet()
        snackbar.showSnackbar(text)
    }

    Box(Modifier.fillMaxSize().background(TcmTheme.farben.bg)) {
        if (seite == KontoSeite.FORMULAR && formular != null) {
            KontoBlattInhalt(
                art = formular,
                inhalt = zustand.inhalt,
                email = sitzung.client.auth.currentUserOrNull()?.email,
                aktionen = aktionen,
                zu = wege.zurueck,
                gespeichert = { text ->
                    modell.melden(text)
                    modell.laden(KontoModell.Art.STILL)
                    wege.zurueck()
                },
                geaendert = { modell.laden(KontoModell.Art.STILL) },
                erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
                zuMannschaft = wege.zuMannschaft,
            )
        } else {
            TennisAktualisieren(
                laeuft = zustand.aktualisiert,
                aktualisieren = { modell.laden(KontoModell.Art.NACHLADEN) },
                modifier = Modifier.fillMaxSize(),
            ) {
                KontoAnsicht(
                    zustand = zustand,
                    erscheinungsbild = erscheinungsbild,
                    datenschutz = sitzung.umgebung.webLink("/datenschutz"),
                    impressum = sitzung.umgebung.webLink("/impressum"),
                    oeffnen = oeffnen,
                    erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
                    erscheinungsbildWaehlen = { neu -> scope.launch { speicher.setzen(neu) } },
                    link = { links.openUri(it) },
                    abmelden = { abmeldenFragen = true },
                    glocke = { Glocke() },
                    push = { PushSchalter(beschreibung = PUSH_BESCHREIBUNG) },
                    seite = seite,
                    wege = wege,
                )
            }
        }
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(Entwurf.rand)) { RueckmeldungAusSnackbar(it) }
    }

    // Die Kuendigung bleibt ein Blatt (Entwurf).
    if (kuendigen) {
        KontoBlattFenster(
            art = KontoBlatt.LOESCHEN,
            inhalt = zustand.inhalt,
            email = null,
            aktionen = aktionen,
            zu = { kuendigen = false },
            gespeichert = { kuendigen = false },
            geaendert = {},
            erneut = {},
        )
    }

    // Ein Fehltipp am Ende der Liste meldete sofort ab (U28).
    if (abmeldenFragen) {
        Rueckfrage(
            titel = "Wirklich abmelden?",
            aktion = "Abmelden",
            abbrechen = { abmeldenFragen = false },
            bestaetigen = {
                abmeldenFragen = false
                // Sitzung.abmelden ist die eine Stelle (dort auch das Abmelden fuer Push).
                scope.launch { sitzung.abmelden() }
            },
        )
    }
}

/** Unter "Mitteilungen aufs Handy" in den Einstellungen. */
const val PUSH_BESCHREIBUNG = "Buchungen, Einladungen und Erinnerungen."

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
    push: @Composable () -> Unit = { PushSchalterAnsicht(an = false, beschreibung = PUSH_BESCHREIBUNG) },
    jetzt: Instant = Instant.now(),
    seite: KontoSeite = KontoSeite.START,
    wege: KontoWege = KontoWege(),
) {
    val f = TcmTheme.farben
    val d = zustand.inhalt
    val nochmal = Erneut(zustand.aktualisiert, erneut)
    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding()) {
        when (seite) {
            KontoSeite.EINSTELLUNGEN -> ZurueckKopf("Einstellungen", aktion = wege.zurueck)
            KontoSeite.ABRECHNUNG -> ZurueckKopf(aktion = wege.zurueck)
            else -> {}
        }
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Entwurf.rand)
                .padding(top = if (seite == KontoSeite.START) 8.dp else 10.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(if (seite == KontoSeite.EINSTELLUNGEN) 16.dp else 22.dp),
        ) {
            when (seite) {
                KontoSeite.START -> {
                    // Die Glocke steht wie auf allen Tabs oben rechts, der Name gleich darunter.
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(Modifier.fillMaxWidth()) {
                            Spacer(Modifier.weight(1f))
                            glocke()
                        }
                        if (d != null) Profilkopf(d.profil, nochmal) { oeffnen(KontoBlatt.DATEN) }
                    }
                    if (d == null) {
                        Ladekreis()
                    } else {
                        AbrechnungKurz(d.forderungen, d.getraenke, nochmal, wege.zuAbrechnung)
                        Persoenlich(d, oeffnen, wege.zuMannschaft, wege.zuEinstellungen)
                        // Datenschutz und Impressum liegen im Web; ohne Basisadresse (lokal) fehlen die Zeilen.
                        if (datenschutz != null && impressum != null) {
                            Karte {
                                SymbolZeile(Symbol.schild, "Datenschutz", ende = ZeilenEnde.EXTERN) { link(datenschutz) }
                                Trennlinie(52.dp)
                                SymbolZeile(Icons.Outlined.Info, "Impressum", ende = ZeilenEnde.EXTERN) { link(impressum) }
                            }
                        }
                        Karte {
                            SymbolZeile(Symbol.abmelden, "Abmelden", farbe = f.redInk, ende = ZeilenEnde.KEINS, aktion = abmelden)
                        }
                        // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                        Text(
                            Kontoloeschung.TITEL,
                            style = Entwurf.subheadline,
                            color = f.redInk,
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 4.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .clickable(role = Role.Button) { oeffnen(KontoBlatt.LOESCHEN) }
                                .padding(vertical = 8.dp),
                        )
                    }
                }
                KontoSeite.EINSTELLUNGEN -> Einstellungen(d, erscheinungsbild, oeffnen, erscheinungsbildWaehlen, push)
                KontoSeite.ABRECHNUNG -> if (d == null) Ladekreis() else Abrechnung(d.forderungen, d.getraenke, nochmal, jetzt)
                KontoSeite.FORMULAR -> {}
            }
        }
    }
}

// ---- Profilkopf -------------------------------------------------------------

/** Wer man ist: der Name gross, darunter seit wann Mitglied, rechts der Avatar mit Stift (fuehrt zu Meine Daten). */
@Composable
private fun Profilkopf(profil: Abschnitt<MeinProfil?>, erneut: Erneut, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val p = profil.wert
    val vorname = p?.firstName ?: ""
    val nachname = p?.lastName ?: ""
    val marken = KontoLogik.markenZeile(p)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .tippbar(listOfNotNull("$vorname $nachname", marken, "Öffnet Meine Daten").joinToString(", "), aktion = aktion)
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    "$vorname $nachname",
                    style = Entwurf.schrift(34.sp, FontWeight.ExtraBold, (-0.8).sp).copy(lineHeight = 38.sp),
                    color = f.ink,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.semantics { heading() },
                )
                if (marken != null) Text(marken, style = Entwurf.subheadline, color = f.ink2)
            }
            Box(Modifier.size(68.dp)) {
                Box(Modifier.fillMaxSize().background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                    GedeckelteSchrift {
                        Text(KontoLogik.initialen(vorname, nachname), style = Entwurf.schrift(24.sp, FontWeight.Bold), color = f.blueInk)
                    }
                }
                Box(
                    Modifier
                        .align(Alignment.BottomEnd)
                        .offset(x = 3.dp, y = 3.dp)
                        .size(29.dp)
                        .background(f.bg, CircleShape)
                        .padding(3.dp)
                        .background(f.blue, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Symbol.stift, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(13.dp))
                }
            }
        }
        profil.fehler?.let { FehlerKarte(it, erneut.laeuft, erneut.aktion) }
    }
}

// ---- Abrechnung kurz --------------------------------------------------------

/** Im Konto nur der Stand: blau, was zusammen offen ist, und "Abrechnung ansehen"; ohne Offenes eine helle Karte. */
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
    val gross = RoundedCornerShape(24.dp)

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (fehler != null) FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
        if (zurueck > 0) {
            // Wie im Entwurf: rote Karte oben, fuehrt in die Abrechnung.
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(f.red.copy(alpha = 0.1f))
                    .clickable(role = Role.Button, onClick = aktion)
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(Modifier.size(32.dp).background(f.red, CircleShape), contentAlignment = Alignment.Center) {
                    Text("!", style = Entwurf.schrift(16.sp, FontWeight.ExtraBold), color = f.onBrand)
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(
                        if (zurueck == 1) "Eine Lastschrift kam zurück" else "$zurueck Lastschriften kamen zurück",
                        style = Entwurf.schrift(17.sp, FontWeight.Bold),
                        color = f.redInk,
                    )
                    Text("Die Beträge sind wieder offen. Bitte melde dich beim Verein.", style = Entwurf.subheadline, color = f.ink2)
                }
            }
        }
        if (posten > 0) {
            val einzug = KontoLogik.naechsterEinzug(offen)
            Column(
                Modifier
                    .fillMaxWidth()
                    .shadow(12.dp, gross, ambientColor = f.blue.copy(alpha = 0.25f), spotColor = f.blue.copy(alpha = 0.25f))
                    .clip(gross)
                    .then(if (zurueck > 0) Modifier.background(f.red) else Modifier.background(Entwurf.verlauf))
                    .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 18.dp),
            ) {
                Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        if (posten == 1) "Offen · 1 Posten" else "Offen · $posten Posten",
                        style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                        color = f.onBrand.copy(alpha = 0.9f),
                    )
                    Text(
                        Geld.formatCents(summe),
                        style = Entwurf.schrift(40.sp, FontWeight.ExtraBold, (-1).sp).copy(fontFeatureSettings = "tnum"),
                        color = f.onBrand,
                        maxLines = 1,
                    )
                    if (einzug != null) {
                        Text("Einzug am $einzug per Lastschrift", style = Entwurf.subheadline, color = f.onBrand.copy(alpha = 0.9f))
                    }
                }
                Text(
                    "Abrechnung ansehen",
                    style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                    color = f.onBrand,
                    modifier = Modifier
                        .padding(top = 18.dp)
                        .heightIn(min = 40.dp)
                        .clip(CircleShape)
                        .border(1.5.dp, f.onBrand.copy(alpha = 0.85f), CircleShape)
                        .clickable(role = Role.Button, onClick = aktion)
                        .padding(horizontal = 18.dp, vertical = 10.dp),
                )
            }
        } else if (fehler == null) {
            // Nach einem Ladefehler waere "Nichts offen" falsch beruhigend.
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(gross)
                    .background(Brush.linearGradient(listOf(f.blueSoft, f.surf)))
                    .border(1.dp, f.line, gross)
                    .clickable(role = Role.Button, onClick = aktion)
                    .padding(20.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(Modifier.size(44.dp).background(f.green.copy(alpha = 0.14f), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.Check, contentDescription = null, tint = f.greenInk, modifier = Modifier.size(22.dp))
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Nichts offen", style = Entwurf.schrift(19.sp, FontWeight.Bold), color = f.ink)
                    Text("Alles bezahlt.", style = Entwurf.subheadline, color = f.ink2)
                }
                Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null, tint = f.muted, modifier = Modifier.size(20.dp))
            }
        }
    }
}

// ---- Persoenlich ------------------------------------------------------------

@Composable
private fun Persoenlich(d: KontoInhalt, oeffnen: (KontoBlatt) -> Unit, zuMannschaft: () -> Unit, zuEinstellungen: () -> Unit) {
    val p = d.profil.wert
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        KleinKopf("Persönlich")
        Karte {
            SymbolZeile(Symbol.person, "Meine Daten") { oeffnen(KontoBlatt.DATEN) }
            Trennlinie(52.dp)
            SymbolZeile(Icons.Outlined.Phone, "Notfallkontakt", neben = p?.emergencyContactName?.takeIf { it.isNotEmpty() }) {
                oeffnen(KontoBlatt.NOTFALL)
            }
            Trennlinie(52.dp)
            // Der Stand in einer Zeile; nach einem Ladefehler keiner, das Formular nennt den Fehler.
            SymbolZeile(
                TennisSymbol,
                "Tennis",
                neben = if (d.tennis.fehler == null) KontoLogik.tennisUebersicht(d.tennis.wert) else null,
            ) { oeffnen(KontoBlatt.TENNIS) }
            // Nur mit Mannschaft oder offener Einladung; ein Ladefehler blendet den Eintrag aus.
            if (MannschaftLogik.zeigeEintrag(d.mannschaft.wert, d.einladungen.wert)) {
                Trennlinie(52.dp)
                SymbolZeile(
                    MannschaftSymbol,
                    MannschaftLogik.TITEL,
                    neben = MannschaftLogik.eintragUntertitel(d.mannschaft.wert, d.einladungen.wert),
                    aktion = zuMannschaft,
                )
            }
            Trennlinie(52.dp)
            SymbolZeile(BankSymbol, "Bankverbindung & Mandat") { oeffnen(KontoBlatt.BANK) }
            Trennlinie(52.dp)
            SymbolZeile(Symbol.zahnrad, "Einstellungen", aktion = zuEinstellungen)
        }
    }
}

// ---- Einstellungen ----------------------------------------------------------

@Composable
private fun ColumnScope.Einstellungen(
    d: KontoInhalt?,
    erscheinungsbild: Erscheinungsbild,
    oeffnen: (KontoBlatt) -> Unit,
    erscheinungsbildWaehlen: (Erscheinungsbild) -> Unit,
    push: @Composable () -> Unit,
) {
    val f = TcmTheme.farben
    Karte(innen = 16.dp) {
        Text("Erscheinungsbild", style = Entwurf.schrift(17.sp, FontWeight.Bold), color = f.ink, modifier = Modifier.semantics { heading() })
        Text("Hell, dunkel oder wie dein Handy.", style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.padding(top = 4.dp, bottom = 14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            for (e in Erscheinungsbild.entries) {
                ErscheinungsVorschau(e, erscheinungsbild == e, Modifier.weight(1f)) { erscheinungsbildWaehlen(e) }
            }
        }
    }
    Karte { push() }
    Karte {
        if (d != null && KontoLogik.zeigeEinwilligungen(d.merkmale.wert)) {
            SymbolZeile(Icons.Outlined.Check, "Einwilligungen") { oeffnen(KontoBlatt.EINWILLIGUNGEN) }
            Trennlinie(52.dp)
        }
        SymbolZeile(Icons.Outlined.Lock, "Passwort ändern") { oeffnen(KontoBlatt.PASSWORT) }
    }
}

/** Eine Vorschau fuer System, Hell oder Dunkel: gewaehlt mit blauem Rand. */
@Composable
private fun ErscheinungsVorschau(art: Erscheinungsbild, an: Boolean, modifier: Modifier, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val aussen = RoundedCornerShape(14.dp)
    val innen = RoundedCornerShape(10.dp)
    Column(
        modifier
            .clip(RoundedCornerShape(14.dp))
            .clickable(role = Role.RadioButton, onClick = aktion)
            .semantics(mergeDescendants = true) {
                contentDescription = "Erscheinungsbild ${art.titel}"
                selected = an
            },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(74.dp)
                .border(if (an) 2.5.dp else 1.dp, if (an) f.blue else f.line, aussen)
                .padding(4.dp)
                .clip(innen)
                .border(1.dp, f.line, innen),
        ) {
            Row(Modifier.fillMaxSize()) {
                when (art) {
                    Erscheinungsbild.SYSTEM -> {
                        VorschauSeite(dunkel = false)
                        VorschauSeite(dunkel = true)
                    }
                    Erscheinungsbild.HELL -> VorschauSeite(dunkel = false)
                    Erscheinungsbild.DUNKEL -> VorschauSeite(dunkel = true)
                }
            }
        }
        Text(
            art.titel,
            style = Entwurf.schrift(15.sp, if (an) FontWeight.Bold else FontWeight.Medium),
            color = if (an) f.blueInk else f.ink,
            modifier = Modifier.clearAndSetSemantics {},
        )
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.VorschauSeite(dunkel: Boolean) {
    Column(
        Modifier
            .weight(1f)
            .fillMaxHeight()
            .background(if (dunkel) Color(0xFF0F171C) else Color.White)
            .padding(horizontal = 6.dp, vertical = 7.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(Modifier.width(22.dp).height(5.dp).background(if (dunkel) Color(0xFF454545) else Color(0xFFD9D9D9), RoundedCornerShape(3.dp)))
        Box(Modifier.fillMaxWidth().height(14.dp).background(if (dunkel) Color(0xFF1C3A52) else Color(0xFFEBF2FA), RoundedCornerShape(4.dp)))
        Box(Modifier.width(30.dp).height(5.dp).background(if (dunkel) Color(0xFF333333) else Color(0xFFE6E6E6), RoundedCornerShape(3.dp)))
    }
}

// ---- Abrechnung im Einzelnen ------------------------------------------------

/**
 * Die Abrechnung wie im Entwurf: gross der Titel, eine Karte mit dem naechsten
 * Einzug und den Stufen Angekuendigt, Einzug, Bezahlt, darunter die Posten mit
 * Datumskachel. Der laufende Getraenkemonat steht als Normalfall da ("läuft
 * noch") und ist keine Schuld (U76).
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
    val zurueck = offen.any { it.status == "returned" }
    // Die Getraenke des laufenden Monats sind noch keine Forderung - sie stehen trotzdem da.
    val laufend = Startseite.sumOpenDrinks(getraenke.wert.orEmpty())
    val summe = KontoLogik.summe(offen, laufend)
    val posten = KontoLogik.posten(offen, laufend)

    Text(
        "Abrechnung",
        style = Entwurf.schrift(36.sp, FontWeight.ExtraBold, (-0.8).sp),
        color = f.ink,
        modifier = Modifier.padding(horizontal = 4.dp).semantics { heading() },
    )
    if (fehler != null) FehlerKarte(fehler, erneut.laeuft, erneut.aktion)
    if (fehler == null && posten == 0) {
        Column(
            Modifier.fillMaxWidth().padding(top = 80.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(Modifier.size(84.dp).background(f.green.copy(alpha = 0.14f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Check, contentDescription = null, tint = f.greenInk, modifier = Modifier.size(40.dp))
            }
            Text("Nichts offen.", style = Entwurf.schrift(22.sp, FontWeight.Bold), color = f.ink)
            Text(
                "Sobald ein Beitrag oder Getränke anstehen, siehst du sie hier.",
                style = Entwurf.body,
                color = f.ink2,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 260.dp),
            )
        }
    } else if (posten > 0) {
        Einzugskarte(offen, summe, zurueck)
        if (zurueck) {
            KontoLogik.zurueckText(offen.count { it.status == "returned" })?.let {
                Text(it, style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.padding(horizontal = 4.dp))
            }
        }
        Column {
            AbschnittKopf("Posten", Modifier.padding(bottom = 4.dp), zusatz = "$posten")
            offen.forEachIndexed { i, forderung ->
                if (i > 0) Trennlinie(4.dp)
                PostenZeile(
                    datum = forderung.dueDate,
                    titel = KontoLogik.forderungTitel(forderung),
                    marke = KontoLogik.statusmarke(forderung.status ?: "", forderung.dueDate),
                    betrag = forderung.amountCents ?: 0,
                )
            }
            if (laufend > 0) {
                if (offen.isNotEmpty()) Trennlinie(4.dp)
                PostenZeile(
                    datum = Zeit.berlinDay(jetzt),
                    titel = KontoLogik.getraenkeTitel(jetzt),
                    marke = KontoLogik.statusmarke("laufend", null),
                    betrag = laufend,
                )
            }
            Box(Modifier.padding(horizontal = 4.dp).padding(top = 4.dp).fillMaxWidth().height(1.dp).background(f.ink.copy(alpha = 0.12f)))
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp, vertical = 14.dp)
                    .semantics(mergeDescendants = true) {},
            ) {
                Text("Zusammen", style = Entwurf.schrift(17.sp, FontWeight.Bold), color = f.ink, modifier = Modifier.weight(1f))
                Text(Geld.formatCents(summe), style = Entwurf.schrift(17.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"), color = f.ink)
            }
        }
        Text(
            "Der Einzug läuft über dein SEPA-Mandat. Die Getränke des laufenden Monats kommen mit dem nächsten Einzug.",
            style = Entwurf.footnote,
            color = f.ink2,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
    }
}

@Composable
private fun PostenZeile(datum: String?, titel: String, marke: Statusmarke, betrag: Int) {
    val f = TcmTheme.farben
    val (monat, tag) = datum?.let { HomeLogik.datumKachel(if (it.length == 10) "${it}T12:00:00Z" else it) } ?: ("" to "")
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 4.dp, vertical = 14.dp)
            .semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        DatumKachel(monat, tag, grund = f.blueSoft)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val punkt = when (marke.ton) {
                    Statusmarke.Ton.ROT -> f.red
                    Statusmarke.Ton.GOLD -> f.blue
                    else -> f.line2
                }
                Box(Modifier.size(8.dp).background(punkt, CircleShape))
                Text(marke.text, style = Entwurf.subheadline, color = f.ink2)
            }
        }
        Text(Geld.formatCents(betrag), style = Entwurf.schrift(17.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"), color = f.ink)
    }
}

/** Karte "Nächster Einzug": Summe, Marke und die drei Stufen. */
@Composable
private fun Einzugskarte(offen: List<Forderung>, summe: Int, zurueck: Boolean) {
    val f = TcmTheme.farben
    val einzug = KontoLogik.naechsterEinzug(offen)
    val angekuendigt = offen.any { it.status == "notified" || it.status == "returned" }
    val form = RoundedCornerShape(24.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .shadow(1.dp, form)
            .clip(form)
            .background(f.surf)
            .border(1.dp, f.line, form)
            .padding(start = 18.dp, end = 18.dp, top = 18.dp, bottom = 20.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(if (zurueck) "Wieder offen" else "Nächster Einzug", style = Entwurf.subheadline, color = f.ink2)
        Text(
            Geld.formatCents(summe),
            style = Entwurf.schrift(38.sp, FontWeight.ExtraBold, (-1).sp).copy(fontFeatureSettings = "tnum"),
            color = f.ink,
        )
        if (zurueck) {
            Pille("Zurückgebucht", PillenTon.ROT)
        } else if (einzug != null) {
            Pille("Einzug am $einzug", PillenTon.BLAU)
        }
        val links = f.blue
        val rechts = if (zurueck) f.red else f.line2
        Row(
            Modifier
                .fillMaxWidth()
                .padding(top = 12.dp)
                .drawBehind {
                    // Die Linie hinter den Stufen: bis zur Mitte blau, danach grau (oder rot).
                    val y = 14.dp.toPx()
                    val rand = 46.dp.toPx()
                    val mitte = size.width / 2
                    val dicke = 2.dp.toPx()
                    drawLine(links, Offset(rand, y), Offset(mitte, y), dicke)
                    drawLine(rechts, Offset(mitte, y), Offset(size.width - rand, y), dicke)
                },
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Stufe("Angekündigt", fertig = angekuendigt, jetzt = !angekuendigt)
            Stufe("Einzug", unter = einzug, fertig = zurueck, jetzt = angekuendigt && !zurueck)
            if (zurueck) {
                Column(Modifier.width(92.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.size(28.dp).background(f.red, CircleShape), contentAlignment = Alignment.Center) {
                        Text("!", style = Entwurf.schrift(15.sp, FontWeight.ExtraBold), color = f.onBrand)
                    }
                    Text("Zurück", style = Entwurf.schrift(13.sp, FontWeight.SemiBold), color = f.redInk)
                }
            } else {
                Stufe("Bezahlt", fertig = false, jetzt = false)
            }
        }
    }
}

@Composable
private fun Stufe(titel: String, unter: String? = null, fertig: Boolean, jetzt: Boolean) {
    val f = TcmTheme.farben
    Column(
        Modifier.width(92.dp).semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(Modifier.size(28.dp), contentAlignment = Alignment.Center) {
            when {
                fertig -> {
                    Box(Modifier.fillMaxSize().background(f.blue, CircleShape))
                    Icon(Icons.Outlined.Check, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(16.dp))
                }
                jetzt -> {
                    Box(Modifier.fillMaxSize().background(f.surf, CircleShape).border(3.dp, f.blue, CircleShape))
                    Box(Modifier.size(10.dp).background(f.blue, CircleShape))
                }
                else -> Box(Modifier.fillMaxSize().background(f.surf, CircleShape).border(2.dp, f.line2, CircleShape))
            }
        }
        Text(titel, style = Entwurf.schrift(13.sp, FontWeight.SemiBold), color = if (fertig || jetzt) f.ink else f.ink2)
        if (unter != null) Text(unter, style = Entwurf.caption, color = f.ink2)
    }
}
