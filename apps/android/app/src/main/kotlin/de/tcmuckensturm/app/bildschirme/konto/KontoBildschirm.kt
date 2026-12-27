/*
 * Konto (Bildschirme/Konto/KontoBildschirm.swift)
 *
 * Wie der Entwurf der iOS-App: oben rechts die Glocke, der Name gross mit
 * Avatar (fuehrt zu Meine Daten), darunter blau, was offen ist, mit
 * "Abrechnung ansehen" (KontoSeite.ABRECHNUNG), die Karte "Persönlich"
 * (Meine Daten, Notfallkontakt, Tennis, Bankverbindung, Einstellungen),
 * Datenschutz und Impressum, Abmelden und abgesetzt die Kuendigung (fuer
 * Mitglieder) oder "Konto löschen" (ohne Mitgliedschaft). Dazu die Gruppe
 * "App" mit "Ideen" und "Fehler melden" (TCM-103).
 *
 * Die Formulare sind eigene Seiten (KontoSeite.FORMULAR, KontoBlaetter.kt);
 * nur die Kuendigung bleibt ein Blatt.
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
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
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
import de.tcmuckensturm.app.BuildConfig
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.Ansage
import de.tcmuckensturm.app.bildschirme.BLATT_ZU
import de.tcmuckensturm.app.bildschirme.DatumKachel
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Erneut
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.RueckmeldungVisuals
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.SymbolZeile
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZeilenEnde
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.bildschirme.rememberBlatt
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Ideendaten
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.ErscheinungsbildSpeicher
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.MandatHinweis
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Zeit
import io.github.jan.supabase.auth.auth
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Die Blaetter des Kontos. */
enum class KontoBlatt { DATEN, NOTFALL, TENNIS, EINWILLIGUNGEN, BANK, MANDAT, PASSWORT, LOESCHEN }

// ---- Laden ------------------------------------------------------------------

data class KontoZustand(
    val inhalt: KontoInhalt? = null,
    val laedt: Boolean = true,
    /** Ziehen zum Aktualisieren oder "Erneut versuchen" laeuft. */
    val aktualisiert: Boolean = false,
    /** Seit diesem Stand hat ein Formular etwas geaendert oder ist gerade dabei, und der neue ist noch nicht da. */
    val veraltet: Boolean = false,
)

class KontoModell(
    private val konto: Kontodaten,
    private val start: Startdaten,
) : ViewModel() {
    private val _zustand = MutableStateFlow(KontoZustand())
    val zustand: StateFlow<KontoZustand> = _zustand.asStateFlow()

    enum class Art { ERSTES, NACHLADEN, STILL }

    private val _meldung = MutableStateFlow<Hinweis?>(null)

    /** "Gespeichert." aus einer Formularseite: zeigt die Seite darunter, wenn die Formularseite zu ist. */
    val meldung: StateFlow<Hinweis?> = _meldung.asStateFlow()

    fun melden(hinweis: Hinweis) {
        _meldung.value = hinweis
    }

    /** Beim Laden gezaehlt: Eine aeltere Antwort ueberschreibt keine juengere. */
    private var gefragt = 0
    private var gezeigt = 0
    private var gezogen = 0
    private var geaendert = 0
    private val laeufe = sortedMapOf<Int, Job>()

    /** Einwilligungen, deren Ausgang noch offen ist. */
    private var unterwegs = 0

    fun gemeldet() {
        _meldung.value = null
    }

    /**
     * Einwilligungen gelten sofort und halten niemanden auf ihrer Seite: Wer geht, waehrend eine speichert, erfaehrt
     * auf der Seite dahinter, wenn es nicht ging.
     */
    fun mitMeldungDahinter(direkt: KontoAktionen, vorgang: Knopfvorgang): KontoAktionen = object : KontoAktionen by direkt {
        override suspend fun setzeMerkmal(code: String, option: String?, text: String?) = zuEnde(vorgang) { direkt.setzeMerkmal(code, option, text) }
        override suspend fun entferneMerkmal(code: String, option: String?) = zuEnde(vorgang) { direkt.entferneMerkmal(code, option) }
    }

    /**
     * Laeuft weiter, auch wenn die Formularseite weg ist. Wer sie so lange wieder oeffnet, wartet: Auf dem alten Stand
     * naehme der naechste Tipp die Aenderung zurueck.
     */
    private suspend fun zuEnde(vorgang: Knopfvorgang, tun: suspend () -> Ergebnis): Ergebnis {
        unterwegs++
        _zustand.update { it.copy(veraltet = true) }
        val lauf = viewModelScope.async {
            val r = tun()
            // Der Grund schickt auf die Seite: Dann steht dort schon, was vielleicht doch angekommen ist.
            if (r.ohneAntwort) geaendert().join()
            unterwegs--
            // Nach einem Erfolg folgt das Laden gleich, siehe unten und auf der Seite selbst.
            if (!r.ok && unterwegs == 0 && gezeigt >= geaendert) _zustand.update { it.copy(veraltet = false) }
            r
        }
        try {
            val r = lauf.await()
            // Blendet die Seite gerade aus, laese die Absage dort niemand mehr. Kommt sie wieder (anderer Tab), steht sie dort.
            if (!r.ok) snapshotFlow { vorgang.zuSehen }.first { it }
            return r
        } catch (e: CancellationException) {
            viewModelScope.launch {
                val r = lauf.await()
                if (r.ok) geaendert() else melden(Hinweis(ok = false, if (r.ohneAntwort) KontoLogik.EINWILLIGUNG_OFFEN else r.meldung))
            }
            throw e
        }
    }

    /** Beim Erscheinen: erst laden, danach still nachladen - etwa nach einem Getraenk (B19). */
    fun erscheinen() = laden(if (_zustand.value.inhalt == null) Art.ERSTES else Art.STILL)

    /** Aus einem Formular: Bis der neue Stand da ist, beginnt auf dem alten kein weiteres. */
    fun geaendert(): Job {
        geaendert = gefragt + 1
        _zustand.update { it.copy(veraltet = true) }
        return laden(Art.STILL)
    }

    /** Der Lauf endet, sobald sein Stand oder ein juengerer da ist. */
    fun laden(art: Art): Job {
        val nr = ++gefragt
        if (art == Art.NACHLADEN) {
            gezogen = nr
            _zustand.update { it.copy(aktualisiert = true) }
        }
        return viewModelScope.launch {
            val neu = lade(konto, start)
            if (nr < gezeigt) return@launch
            gezeigt = nr
            _zustand.update {
                KontoZustand(inhalt = neu, laedt = false, aktualisiert = it.aktualisiert && nr < gezogen, veraltet = it.veraltet && (unterwegs > 0 || nr < geaendert))
            }
            // Auf einen aelteren, der noch haengt, warteten sonst Knopf und Formular weiter.
            val aeltere = laeufe.headMap(nr)
            val haengen = aeltere.values.toList()
            aeltere.clear()
            haengen.forEach { it.cancel() }
        }.also { laeufe[nr] = it }
    }

    companion object {
        suspend fun lade(k: Kontodaten, s: Startdaten): KontoInhalt = coroutineScope {
            val profil = async { Abschnitt.von { k.profil() } }
            val forderungen = async { Abschnitt.von { k.forderungen() } }
            val getraenke = async { Abschnitt.von { s.eigeneGetraenke() } }
            val dienst = async { Abschnitt.von { s.arbeitsdienst() } }
            val mandat = async { Abschnitt.von { k.mandat() } }
            val merkmale = async { Abschnitt.von { k.merkmale() } }
            val vorschau = async { Abschnitt.von<de.tcmuckensturm.kern.MandatVorschau?> { k.mandatVorschau() } }
            KontoInhalt(
                profil = profil.await(),
                forderungen = forderungen.await(),
                getraenke = getraenke.await(),
                dienst = dienst.await(),
                mandat = mandat.await(),
                merkmale = merkmale.await(),
                vorschau = vorschau.await(),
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
    val zuEinstellungen: () -> Unit = {},
    val zuAbrechnung: () -> Unit = {},
    val zuFormular: (KontoBlatt) -> Unit = {},
    val zurueck: () -> Unit = {},
    /** Das Mandat hinzufuegen oder wechseln (TCM-123). */
    val zuMandat: () -> Unit = {},
    /** Gruppe "App": die Liste der Ideen (TCM-103). */
    val zuIdeen: () -> Unit = {},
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
    val init: () -> KontoModell = {
        KontoModell(kontodaten, Startdaten(sitzung.client))
    }
    val modell = if (modellOwner == null) viewModel { init() } else viewModel(modellOwner) { init() }
    val zustand by modell.zustand.collectAsStateWithLifecycle()
    val meldung by modell.meldung.collectAsStateWithLifecycle()
    val ich by sitzung.ich.collectAsStateWithLifecycle()
    val speicher = remember { ErscheinungsbildSpeicher.fuer(context) }
    val erscheinungsbild by speicher.wahl.collectAsStateWithLifecycle(Erscheinungsbild.SYSTEM)
    val snackbar = remember { SnackbarHostState() }
    var kuendigen by rememberSaveable { mutableStateOf(false) }
    var abmeldenFragen by rememberSaveable { mutableStateOf(false) }
    var fehlerMelden by rememberSaveable { mutableStateOf(false) }
    val aktionen = remember(sitzung) { SitzungsAktionen(kontodaten, sitzung) }
    // Nie zwei Blaetter zugleich, auch nicht mit zwei Fingern: Sie teilten sich einen Vorgang (Blattmodell).
    val oeffnen: (KontoBlatt) -> Unit = { if (it != KontoBlatt.LOESCHEN) wege.zuFormular(it) else if (!fehlerMelden) kuendigen = true }

    // Zurueck auf den Tab, etwa nach einem Getraenk: die Forderungen stimmen sonst nicht mehr (B19).
    // Auf jeder Seite, auch den Unterseiten. Mit Inhalt laedt das still nach.
    LaunchedEffect(Unit) { modell.erscheinen() }
    val erfolg: (String, Boolean) -> Unit = { text, gesehen -> modell.melden(Hinweis(ok = true, text, still = gesehen)) }

    Box(Modifier.fillMaxSize().background(TcmTheme.farben.bg)) {
        if (seite == KontoSeite.FORMULAR && formular != null) {
            val blatt = rememberBlatt(melden = erfolg, weg = wege.zurueck)
            KontoBlattInhalt(
                art = formular,
                inhalt = zustand.inhalt,
                email = sitzung.client.auth.currentUserOrNull()?.email,
                aktionen = remember(aktionen, modell, blatt) { modell.mitMeldungDahinter(aktionen, blatt.vorgang) },
                blatt = blatt,
                nachladen = modell::geaendert,
                erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
                neuester = { modell.zustand.value.inhalt },
                zuMandat = wege.zuMandat,
                veraltet = zustand.veraltet,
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
                    mitglied = ich?.mitglied ?: true,
                    fehlerMelden = { if (!kuendigen) fehlerMelden = true },
                )
            }
        }
        // "Gespeichert." zeigt die Seite unter dem Formular, nicht das Formular selbst. Unter dem Mandat liegt die Bankseite.
        MeldungZeigen(meldung, aktiv = seite != KontoSeite.FORMULAR || formular == KontoBlatt.BANK, snackbar = snackbar, gemeldet = modell::gemeldet)
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(Entwurf.rand)) { RueckmeldungAusSnackbar(it) }
    }

    // Die Kuendigung bleibt ein Blatt (Entwurf).
    if (kuendigen) {
        KuendigungsBlatt(
            inhalt = zustand.inhalt,
            aktionen = aktionen,
            melden = erfolg,
            weg = { kuendigen = false },
            nachladen = modell::geaendert,
            erneut = { modell.laden(KontoModell.Art.NACHLADEN) },
            veraltet = zustand.veraltet,
            // Im Modell: Es gilt auch, wenn jemand das Blatt vorher schliesst.
            geloescht = { modell.viewModelScope.launch { sitzung.abmelden() } },
        )
    }

    // "Fehler melden" (TCM-103).
    if (fehlerMelden) {
        val ideendaten = remember(sitzung) { Ideendaten(sitzung.client, BuildConfig.VERSION_NAME) }
        EinreichenBlatt(
            art = RueckmeldungsArt.FEHLER,
            senden = ideendaten::einreichen,
            // Der Dank sagt mehr als der Haken und steht immer da.
            melden = { text, _ -> modell.melden(Hinweis(ok = true, text)) },
            weg = { fehlerMelden = false },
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
    /** Mitglied: unten "Mitgliedschaft kündigen", sonst "Konto löschen". */
    mitglied: Boolean = true,
    /** Gruppe "App": "Fehler melden" oeffnet das Blatt. */
    fehlerMelden: () -> Unit = {},
) {
    val f = TcmTheme.farben
    val d = zustand.inhalt
    val nochmal = Erneut(zustand.aktualisiert, erneut)
    val istMitglied = d?.profil?.wert?.mitglied ?: mitglied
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
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) { glocke() }
                        if (d != null) Profilkopf(d.profil, nochmal) { oeffnen(KontoBlatt.DATEN) }
                    }
                    if (d == null) {
                        Ladekreis()
                    } else {
                        AbrechnungKurz(d.forderungen, d.getraenke, nochmal, wege.zuAbrechnung, KontoLogik.ohneMandat(d), wege.zuMandat)
                        Persoenlich(d, oeffnen, wege.zuEinstellungen)
                        AppGruppe(wege.zuIdeen, fehlerMelden)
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
                        val profilFehler = d.profil.fehler
                        if (profilFehler != null) {
                            // Ohne Profil ist offen, ob eine Kuendigung laeuft. "Kündigen" saehe aus wie eine Antwort.
                            FehlerKarte(profilFehler, nochmal.laeuft, nochmal.aktion)
                        } else {
                            // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                            Text(
                                if (istMitglied) {
                                    KontoLogik.kuendigungTitel(Kuendigung.stand(d.profil.wert?.mitgliedschaft, Zeit.berlinDay(Instant.now())))
                                } else KontoLoeschen.TITEL,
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
                }
                KontoSeite.EINSTELLUNGEN -> Einstellungen(d, erscheinungsbild, oeffnen, erscheinungsbildWaehlen, push)
                KontoSeite.ABRECHNUNG -> if (d == null) Ladekreis() else Abrechnung(d.forderungen, d.getraenke, nochmal, jetzt, KontoLogik.sepaText(d.mandat), KontoLogik.abrechnungFuss(d.mandat), KontoLogik.ohneMandat(d), wege.zuMandat)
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
    val vorname = p?.vorname ?: ""
    val nachname = p?.nachname ?: ""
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

/**
 * Im Konto nur der Stand: blau, was zusammen offen ist, und "Abrechnung ansehen"; ohne Offenes eine helle Karte.
 * Rot ist die ganze Karte nur ohne Mandat (TCM-123).
 */
@Composable
private fun AbrechnungKurz(
    forderungen: Abschnitt<List<ForderungZeile>>,
    getraenke: Abschnitt<List<EigenesGetraenk>>,
    erneut: Erneut,
    aktion: () -> Unit,
    ohneMandat: MandatHinweis?,
    zuMandat: () -> Unit,
) {
    val f = TcmTheme.farben
    val fehler = forderungen.fehler ?: getraenke.fehler
    val offen = KontoLogik.offen(forderungen.wert.orEmpty())
    val zurueck = KontoLogik.zurueck(offen)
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
        if (fehler == null && posten > 0) {
            OffenKarte(
                posten, summe, anteile = Abrechnung.abrechnungsAnteile(offen, laufend),
                ohneMandat = ohneMandat,
                zuMandat = zuMandat,
                zuAbrechnung = aktion,
            )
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

/**
 * Die Karte "Offen · 2 Posten" mit der Summe: blau, oder ganz rot. Fehlt das
 * Mandat, steht statt des Einzugs der Satz dazu und, wenn die Person es selbst
 * kann, der Knopf "Mandat hinzufügen" (Mandatregeln.mandatHinweis).
 */
@Composable
private fun OffenKarte(
    posten: Int,
    summe: Int,
    anteile: List<Abrechnung.Anteil>,
    ohneMandat: MandatHinweis?,
    zuMandat: () -> Unit,
    /** null auf der Abrechnung selbst. */
    zuAbrechnung: (() -> Unit)? = null,
) {
    val f = TcmTheme.farben
    val gross = RoundedCornerShape(24.dp)
    val rot = ohneMandat != null
    val schatten = (if (rot) f.red else f.blue).copy(alpha = 0.25f)
    val grund = if (rot) f.red else f.brand
    Column(
        Modifier
            .fillMaxWidth()
            .shadow(12.dp, gross, ambientColor = schatten, spotColor = schatten)
            .clip(gross)
            .background(grund)
            .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 18.dp),
    ) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                "Gesamt offen · $posten Posten",
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                color = f.onBrand,
            )
            Text(
                Geld.formatCents(summe),
                style = Entwurf.schrift(40.sp, FontWeight.ExtraBold, (-1).sp).copy(fontFeatureSettings = "tnum"),
                color = f.onBrand,
                maxLines = 1,
            )
            for (anteil in anteile) {
                Row(Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(anteil.titel, style = Entwurf.subheadline, color = f.onBrand, modifier = Modifier.weight(1f))
                    Text(Geld.formatCents(anteil.cent), style = Entwurf.subheadline.copy(fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum"), color = f.onBrand)
                }
            }
            if (ohneMandat != null) {
                Text(ohneMandat.text, style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.onBrand)
            }
        }
        if (ohneMandat?.knopf == true) KartenKnopf(Mandatregeln.HINZUFUEGEN, voll = true, karte = grund, aktion = zuMandat)
        if (zuAbrechnung != null) KartenKnopf("Abrechnung ansehen", voll = false, karte = grund, aktion = zuAbrechnung)
    }
}

/** Knopf auf der farbigen Karte: weiss gefuellt oder nur mit Rand. */
@Composable
private fun KartenKnopf(titel: String, voll: Boolean, karte: Color, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Text(
        titel,
        style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
        color = if (voll) f.red else f.onBrand,
        modifier = Modifier
            .padding(top = if (voll) 16.dp else 18.dp)
            .heightIn(min = 40.dp)
            .knopf(CircleShape, if (voll) f.onBrand else karte, klein = true, aktion = aktion)
            .then(if (voll) Modifier else Modifier.border(1.5.dp, f.onBrand.copy(alpha = 0.85f), CircleShape))
            .padding(horizontal = 18.dp, vertical = 10.dp),
    )
}

// ---- Persoenlich ------------------------------------------------------------

@Composable
private fun Persoenlich(d: KontoInhalt, oeffnen: (KontoBlatt) -> Unit, zuEinstellungen: () -> Unit) {
    val p = d.profil.wert
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        KleinKopf("Persönlich")
        Karte {
            SymbolZeile(Symbol.person, "Meine Daten") { oeffnen(KontoBlatt.DATEN) }
            Trennlinie(52.dp)
            SymbolZeile(Icons.Outlined.Phone, "Notfallkontakt", neben = p?.notfallName?.takeIf { it.isNotEmpty() }) {
                oeffnen(KontoBlatt.NOTFALL)
            }
            Trennlinie(52.dp)
            // Der Stand in einer Zeile; nach einem Ladefehler keiner, das Formular nennt den Fehler.
            SymbolZeile(
                TennisSymbol,
                "Tennis",
                neben = if (d.profil.fehler == null) KontoLogik.tennisUebersicht(p) else null,
            ) { oeffnen(KontoBlatt.TENNIS) }
            Trennlinie(52.dp)
            SymbolZeile(BankSymbol, "Bankverbindung & Mandat") { oeffnen(KontoBlatt.BANK) }
            Trennlinie(52.dp)
            SymbolZeile(Symbol.zahnrad, "Einstellungen", aktion = zuEinstellungen)
        }
    }
}

// ---- Meldung -----------------------------------------------------------------

/**
 * Zeigt eine Meldung des Modells ("Gespeichert.", "Danke, dein Fehler …") als
 * Kapsel unten, sobald die Seite [aktiv] ist. Hat der Haken am Knopf sie schon
 * gezeigt ([Hinweis.still]), wird sie nur vorgelesen. Abgehakt wird vor dem
 * Zeigen, damit dieselbe Meldung nicht zweimal kommt. Gezeigt wird deshalb im
 * eigenen Scope: Das Abhaken leert den Schluessel des Effekts, und der Effekt
 * braeche seine eigene Snackbar sofort wieder ab (im Emulator gefunden, TCM-103).
 */
@Composable
internal fun MeldungZeigen(meldung: Hinweis?, aktiv: Boolean, snackbar: SnackbarHostState, gemeldet: () -> Unit) {
    val scope = rememberCoroutineScope()
    val jetzt = meldung?.takeIf { aktiv }
    LaunchedEffect(jetzt) {
        if (jetzt == null || jetzt.still) return@LaunchedEffect
        gemeldet()
        scope.launch { snackbar.showSnackbar(RueckmeldungVisuals(jetzt.text, jetzt.ok)) }
    }
    Ansage(jetzt?.takeIf { it.still }?.text, warten = BLATT_ZU, gesagt = gemeldet)
}

// ---- App ---------------------------------------------------------------------

/** Gruppe "App" (TCM-103): "Ideen" fuehrt zur Liste, "Fehler melden" oeffnet das Blatt mit "Fehler". */
@Composable
private fun AppGruppe(zuIdeen: () -> Unit, fehlerMelden: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        KleinKopf("App")
        Karte {
            SymbolZeile(Symbol.gluehbirne, IdeenLogik.TITEL, aktion = zuIdeen)
            Trennlinie(52.dp)
            SymbolZeile(Symbol.kaefer, IdeenLogik.FEHLER_MELDEN, aktion = fehlerMelden)
        }
    }
}

/** „‹ Konto“ oben auf einer Unterseite (Ideen). */
@Composable
internal fun ZurueckZeile(aktion: () -> Unit) {
    Text(
        "‹ Konto",
        style = Entwurf.headline,
        color = TcmTheme.farben.blueInk,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = aktion)
            .padding(vertical = 8.dp),
    )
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
        // Nicht geladen heisst nicht, dass es keine gibt: Dort steht dann der Ladefehler.
        if (d != null && (d.merkmale.fehler != null || KontoLogik.zeigeEinwilligungen(d.merkmale.wert))) {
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
 * Teilbeträge pro Einzugstermin und Status, darunter die einzelnen Posten mit
 * Datumskachel. Der laufende Getraenkemonat steht als Normalfall da ("läuft
 * noch") und ist keine Schuld (U76).
 */
@Composable
private fun Abrechnung(
    forderungen: Abschnitt<List<ForderungZeile>>,
    getraenke: Abschnitt<List<EigenesGetraenk>>,
    erneut: Erneut,
    jetzt: Instant,
    /** Die Zeile unter "SEPA-Lastschrift" (KontoLogik.sepaText); null ohne Karte. */
    sepa: String? = null,
    /** Der Satz unter den Posten (KontoLogik.abrechnungFuss). */
    fuss: String,
    ohneMandat: MandatHinweis? = null,
    zuMandat: () -> Unit = {},
) {
    val f = TcmTheme.farben
    val fehler = forderungen.fehler ?: getraenke.fehler
    val offen = KontoLogik.offen(forderungen.wert.orEmpty())
    val zurueck = KontoLogik.zurueck(offen) > 0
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
    sepa?.let { SepaKarte(it) }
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
    } else if (fehler == null && posten > 0) {
        OffenKarte(posten, summe, Abrechnung.abrechnungsAnteile(offen, laufend), ohneMandat, zuMandat)
        if (zurueck) {
            KontoLogik.zurueckText(KontoLogik.zurueck(offen))?.let {
                Text(it, style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.padding(horizontal = 4.dp))
            }
        }
        Column {
            AbschnittKopf("Posten", Modifier.padding(bottom = 4.dp), zusatz = "$posten")
            offen.forEachIndexed { i, forderung ->
                if (i > 0) Trennlinie(4.dp)
                PostenZeile(
                    datum = forderung.faelligAb,
                    titel = KontoLogik.forderungTitel(forderung),
                    marke = KontoLogik.statusmarke(forderung.stand, forderung.einzugstag),
                    betrag = forderung.betragCent,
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
            fuss,
            style = Entwurf.footnote,
            color = f.ink2,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
    }
}

/** "SEPA-Lastschrift" mit dem Stand des Mandats, wie .abr-mandat im Web. */
@Composable
private fun SepaKarte(text: String) {
    val f = TcmTheme.farben
    Karte {
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 14.dp)
                .semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Icon(BankSymbol, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(24.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("SEPA-Lastschrift", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                Text(text, style = Entwurf.subheadline, color = f.ink2)
            }
        }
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
