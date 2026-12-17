/*
 * Konto (Bildschirme/Konto/KontoBildschirm.swift)
 *
 * Wie der Entwurf der iOS-App: oben rechts die Glocke, der Name gross mit
 * Avatar (fuehrt zu Meine Daten), darunter blau, was offen ist, mit
 * "Abrechnung ansehen" (KontoSeite.ABRECHNUNG), die Karte "Persönlich"
 * (Meine Daten, Notfallkontakt, Tennis, Bankverbindung, Einstellungen),
 * Datenschutz und Impressum, Abmelden und abgesetzt die Kuendigung (fuer
 * Mitglieder) oder "Konto löschen" (ohne Mitgliedschaft). Im eigenen Konto
 * dazu die Gruppe "App" mit "Ideen" und "Fehler melden" (TCM-103).
 *
 * Ganz oben der Umschalter (Entscheidung von Lucas, 10.12.2026): wer fuer
 * Kinder oder andere handeln oder zahlen darf, waehlt hier die Person. Das
 * Konto zeigt dann deren Daten, die Abrechnung die des Zahlers
 * (abrechnungKopf), und darunter steht "Du handelst für …". Die Formulare sind eigene Seiten (KontoSeite.FORMULAR,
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
import androidx.compose.material3.CircularProgressIndicator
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
import de.tcmuckensturm.app.BuildConfig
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
import de.tcmuckensturm.app.bildschirme.SchalterZeile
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
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Ideendaten
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.ErscheinungsbildSpeicher
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.MandatHinweis
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.MeinProfil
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
enum class KontoBlatt { DATEN, NOTFALL, TENNIS, EINWILLIGUNGEN, BANK, MANDAT, PASSWORT, LOESCHEN }

// ---- Laden ------------------------------------------------------------------

data class KontoZustand(
    val inhalt: KontoInhalt? = null,
    val laedt: Boolean = true,
    /** Ziehen zum Aktualisieren oder "Erneut versuchen" laeuft. */
    val aktualisiert: Boolean = false,
    /** "Zugang pausieren" laeuft: der Schalter zeigt schon den neuen Stand. */
    val pausierenZiel: Boolean? = null,
)

class KontoModell(
    private val konto: Kontodaten,
    private val start: Startdaten,
    private val handeln: Handeln = Handeln.OHNE,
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
            val neu = ladeFuerHandeln()
            _zustand.update { KontoZustand(inhalt = neu, laedt = false, aktualisiert = false) }
        }
    }

    /** Laedt fuer die Person, die gerade gewaehlt ist. */
    private suspend fun ladeFuerHandeln(): KontoInhalt {
        val eigene = handeln.ich.value?.person?.id
        val abrechnung = handeln.abrechnungsPerson?.id
        return lade(
            konto,
            start,
            mitGetraenken = abrechnung == handeln.handelndePerson?.id,
            abrechnungAndere = eigene != null && abrechnung != null && abrechnung != eigene,
            kind = KontoLogik.kindFuerZugang(handeln.ich.value, handeln.handelndePerson),
            ich = handeln.ich.value,
        )
    }

    /**
     * Schalter "Zugang pausieren" (Teil 21, S2/W2): nur fuer das gewaehlte
     * vertretene Kind, nie fuer die eigene Person. Die Meldung zeigt die
     * Seite; danach wird still nachgeladen, der Stand kommt aus mein_profil.
     */
    fun zugangPausieren(pausiert: Boolean) {
        val kind = _zustand.value.inhalt?.kind
        if (kind == null || kind.id == handeln.ich.value?.person?.id) {
            melden(KontoLogik.NUR_VERTRETENES_KIND)
            return
        }
        if (_zustand.value.pausierenZiel != null) return
        _zustand.update { it.copy(pausierenZiel = pausiert) }
        viewModelScope.launch {
            val e = konto.zugangPausieren(kind.id, pausiert, KontoLogik.pausierenMeldung(kind.vorname, pausiert))
            melden(e.meldung)
            val neu = ladeFuerHandeln()
            _zustand.update { KontoZustand(inhalt = neu, laedt = false, aktualisiert = false) }
        }
    }

    companion object {
        /**
         * @param mitGetraenken Die Getraenke liest meine_entnahmen nur fuer die
         * handelnde Person. Ist die Abrechnung einer Person gewaehlt, fuer die
         * man nur zahlt, fehlen sie (wie im Web).
         */
        suspend fun lade(
            k: Kontodaten,
            s: Startdaten,
            mitGetraenken: Boolean = true,
            abrechnungAndere: Boolean = false,
            kind: de.tcmuckensturm.kern.IchPerson? = null,
            ich: de.tcmuckensturm.kern.Ich? = null,
        ): KontoInhalt = coroutineScope {
            val profil = async { Abschnitt.von { k.profil() } }
            val forderungen = async { Abschnitt.von { k.forderungen() } }
            val getraenke = async { Abschnitt.von { if (mitGetraenken) s.eigeneGetraenke() else emptyList() } }
            val dienst = async { Abschnitt.von { s.arbeitsdienst() } }
            val mandat = async { Abschnitt.von { k.mandat() } }
            val merkmale = async { Abschnitt.von { k.merkmale() } }
            val beitrag = async { Abschnitt.von<de.tcmuckensturm.kern.MeinBeitrag?> { k.beitrag() } }
            val vorschau = async { Abschnitt.von<de.tcmuckensturm.kern.MandatVorschau?> { k.mandatVorschau() } }
            KontoInhalt(
                profil = profil.await(),
                forderungen = forderungen.await(),
                getraenke = getraenke.await(),
                dienst = dienst.await(),
                mandat = mandat.await(),
                merkmale = merkmale.await(),
                beitrag = beitrag.await(),
                abrechnungAndere = abrechnungAndere,
                kind = kind,
                ichId = ich?.person?.id ?: "",
                ichMinderjaehrig = ich?.personen.orEmpty().any { it.art == "selbst" && it.minderjaehrig },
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
    /** Das eigene Mandat hinzufuegen oder wechseln, auch aus dem Konto eines Kindes (TCM-123). */
    val zuMandat: () -> Unit = {},
    /** Konto „Familie“: das Konto einer anderen Person oeffnen. */
    val zuFamilie: (FamilienEintrag) -> Unit = {},
    /** Gruppe "App": die Liste der Ideen (TCM-103). */
    val zuIdeen: () -> Unit = {},
)

/** Die Wahl einer Seite unter Konto „Familie“: fest fuer die Person, ohne Speicher. */
class FamilienWahl(val handeln: Handeln) : androidx.lifecycle.ViewModel()

@Composable
fun KontoBildschirm(
    seite: KontoSeite = KontoSeite.START,
    wege: KontoWege = KontoWege(),
    /** Wo das Modell haengt; die Unterseiten nehmen das von KontoStart. */
    modellOwner: ViewModelStoreOwner? = null,
    /** Nur mit KontoSeite.FORMULAR: welches Formular. */
    formular: KontoBlatt? = null,
    /** Konto „Familie“: die Kennung der Person, deren Konto gezeigt wird; null fuer das eigene. */
    familie: String? = null,
) {
    val sitzung = LocalSitzung.current
    // Konto „Familie“: erst mit ich(), und nur fuer eine Person, die dort steht.
    // Sonst zurueck aufs eigene Konto, nie still die eigenen Daten unter
    // „Konto von Kai“ (wie lib/person.ts familienPerson im Web).
    if (familie != null) {
        val ichJetzt by sitzung.handeln.ich.collectAsStateWithLifecycle()
        val i = ichJetzt
        val erlaubt = i != null && FamilienLogik.eintraege(i).any { it.id == familie }
        LaunchedEffect(i, erlaubt) { if (i != null && !erlaubt) wege.zurueck() }
        if (!erlaubt) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                if (i == null) CircularProgressIndicator(color = TcmTheme.farben.muted)
            }
            return
        }
    }
    // Das eigene Konto handelt ohne Kopf (sitzung.handeln hat keine Wahl mehr),
    // eine Seite der Familie fest fuer ihre Person (Handeln.fest).
    val handeln: Handeln = if (familie == null) {
        sitzung.handeln
    } else {
        // ich() einmal beim Anlegen des Modells, nicht in der Komposition.
        val init: () -> FamilienWahl = {
            val ich = sitzung.handeln.ich.value
            FamilienWahl(if (ich == null) Handeln() else kotlinx.coroutines.runBlocking { Handeln.fest(ich, familie) })
        }
        (if (modellOwner == null) viewModel(key = "familie-$familie") { init() } else viewModel(modellOwner, key = "familie-$familie") { init() }).handeln
    }
    if (familie != null) {
        // Lehnt die Datenbank den Kopf ab (Vertretung beendet), faellt die Wahl
        // auf einen selbst zurueck: dann zurueck, statt die eigenen Daten zu zeigen.
        val gewaehlt by handeln.gewaehlt.collectAsStateWithLifecycle()
        LaunchedEffect(gewaehlt) { if (gewaehlt != familie) wege.zurueck() }
    }
    val context = LocalContext.current
    val links = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    val kontodaten = remember(sitzung, handeln) { Kontodaten(sitzung.client, handeln) }
    val init: () -> KontoModell = { KontoModell(kontodaten, Startdaten(sitzung.client, handeln), handeln) }
    val modell = if (modellOwner == null) viewModel { init() } else viewModel(modellOwner) { init() }
    val zustand by modell.zustand.collectAsStateWithLifecycle()
    val meldung by modell.meldung.collectAsStateWithLifecycle()
    val speicher = remember { ErscheinungsbildSpeicher.fuer(context) }
    val erscheinungsbild by speicher.wahl.collectAsStateWithLifecycle(Erscheinungsbild.SYSTEM)
    val snackbar = remember { SnackbarHostState() }
    var kuendigen by rememberSaveable { mutableStateOf(false) }
    var abmeldenFragen by rememberSaveable { mutableStateOf(false) }
    var fehlerMelden by rememberSaveable { mutableStateOf(false) }
    val aktionen = remember(sitzung) { SitzungsAktionen(kontodaten, sitzung) }
    val oeffnen: (KontoBlatt) -> Unit = { if (it == KontoBlatt.LOESCHEN) kuendigen = true else wege.zuFormular(it) }

    // Zurueck auf den Tab, etwa nach einem Getraenk: die Forderungen stimmen sonst nicht mehr (B19).
    // Auf jeder Seite, auch den Unterseiten. Mit Inhalt laedt das still nach.
    LaunchedEffect(Unit) { modell.erscheinen() }
    // "Gespeichert." zeigt die Seite unter dem Formular, nicht das Formular selbst. Unter dem Mandat liegt die Bankseite.
    MeldungZeigen(meldung, aktiv = seite != KontoSeite.FORMULAR || formular == KontoBlatt.BANK, snackbar = snackbar, gemeldet = modell::gemeldet)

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
                zuMandat = if (familie == null) wege.zuMandat else null,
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
                    kopf = { if (familie != null) ZurueckZeile("Mein Konto", wege.zurueck) },
                    familie = if (familie == null) FamilienLogik.eintraege(sitzung.handeln.ich.collectAsStateWithLifecycle().value) else emptyList(),
                    eigenes = familie == null,
                    abrechnungTitel = FamilienLogik.abrechnungTitel(
                        familie?.let { id -> FamilienLogik.eintraege(sitzung.handeln.ich.collectAsStateWithLifecycle().value).firstOrNull { it.id == id } },
                    ),
                    mitglied = handeln.handelndePerson?.mitglied ?: true,
                    zugangPausieren = modell::zugangPausieren,
                    fehlerMelden = { fehlerMelden = true },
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

    // "Fehler melden" (TCM-103): immer als die angemeldete Person, ohne Kopf (Ideendaten).
    if (fehlerMelden) {
        val ideendaten = remember(sitzung) { Ideendaten(sitzung.client, BuildConfig.VERSION_NAME) }
        EinreichenBlatt(
            art = RueckmeldungsArt.FEHLER,
            senden = ideendaten::einreichen,
            fertig = { modell.melden(IdeenLogik.danke(it)) },
            schliessen = { fehlerMelden = false },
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
    /** Links neben der Glocke: auf dem Konto einer anderen Person der Weg zurueck. */
    kopf: @Composable () -> Unit = {},
    /** Konto „Familie“: die anderen Personen, je eine Zeile (wege.zuFamilie). */
    familie: List<FamilienEintrag> = emptyList(),
    /** Das eigene Konto: nur hier „Abmelden“. */
    eigenes: Boolean = true,
    /** Der grosse Titel der Abrechnung (FamilienLogik.abrechnungTitel). */
    abrechnungTitel: String = "Abrechnung",
    /** Mitglied: unten "Mitgliedschaft kündigen", sonst "Konto löschen". */
    mitglied: Boolean = true,
    /** Schalter "Zugang pausieren" fuer das gewaehlte Kind. */
    zugangPausieren: (Boolean) -> Unit = {},
    /** Gruppe "App": "Fehler melden" oeffnet das Blatt (nur im eigenen Konto). */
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
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.weight(1f)) { kopf() }
                            glocke()
                        }
                        if (d != null) Profilkopf(d.profil, nochmal) { oeffnen(KontoBlatt.DATEN) }
                    }
                    if (d == null) {
                        Ladekreis()
                    } else {
                        AbrechnungKurz(d.forderungen, d.getraenke, nochmal, wege.zuAbrechnung, KontoLogik.ohneMandat(d), wege.zuMandat)
                        Persoenlich(d, oeffnen, wege.zuEinstellungen)
                        ZugangKind(d, zustand.pausierenZiel, zugangPausieren)
                        if (familie.isNotEmpty()) Familie(familie, wege.zuFamilie)
                        // Ideen und Fehler gelten fuer die angemeldete Person, nie im Konto von Kai.
                        if (eigenes) AppGruppe(wege.zuIdeen, fehlerMelden)
                        // Datenschutz und Impressum liegen im Web; ohne Basisadresse (lokal) fehlen die Zeilen.
                        if (datenschutz != null && impressum != null) {
                            Karte {
                                SymbolZeile(Symbol.schild, "Datenschutz", ende = ZeilenEnde.EXTERN) { link(datenschutz) }
                                Trennlinie(52.dp)
                                SymbolZeile(Icons.Outlined.Info, "Impressum", ende = ZeilenEnde.EXTERN) { link(impressum) }
                            }
                        }
                        if (eigenes) {
                            Karte {
                                SymbolZeile(Symbol.abmelden, "Abmelden", farbe = f.redInk, ende = ZeilenEnde.KEINS, aktion = abmelden)
                            }
                        }
                        // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                        Text(
                            if (istMitglied) Kuendigung.TITEL else KontoLoeschen.TITEL,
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
                KontoSeite.ABRECHNUNG -> if (d == null) Ladekreis() else Abrechnung(d.forderungen, d.getraenke, nochmal, jetzt, KontoLogik.sepaText(d.abrechnungAndere, d.mandat, d.beitrag), KontoLogik.abrechnungFuss(d.abrechnungAndere, d.mandat), abrechnungTitel, KontoLogik.ohneMandat(d), wege.zuMandat)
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
 * Rot, wenn eine Lastschrift zurueckkam oder das Mandat fehlt (TCM-123).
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
        if (posten > 0) {
            OffenKarte(
                posten,
                summe,
                rot = zurueck > 0 || ohneMandat != null,
                unterzeile = KontoLogik.naechsterEinzug(offen)?.let { "Einzug am $it per Lastschrift" },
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
    rot: Boolean,
    unterzeile: String?,
    ohneMandat: MandatHinweis?,
    zuMandat: () -> Unit,
    /** null auf der Abrechnung selbst. */
    zuAbrechnung: (() -> Unit)? = null,
) {
    val f = TcmTheme.farben
    val gross = RoundedCornerShape(24.dp)
    val schatten = (if (rot) f.red else f.blue).copy(alpha = 0.25f)
    Column(
        Modifier
            .fillMaxWidth()
            .shadow(12.dp, gross, ambientColor = schatten, spotColor = schatten)
            .clip(gross)
            .then(if (rot) Modifier.background(f.red) else Modifier.background(Entwurf.verlauf))
            .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 18.dp),
    ) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                if (posten == 1) "Offen · 1 Posten" else "Offen · $posten Posten",
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                color = f.onBrand.copy(alpha = if (rot) 1f else 0.9f),
            )
            Text(
                Geld.formatCents(summe),
                style = Entwurf.schrift(40.sp, FontWeight.ExtraBold, (-1).sp).copy(fontFeatureSettings = "tnum"),
                color = f.onBrand,
                maxLines = 1,
            )
            if (ohneMandat != null) {
                Text(ohneMandat.text, style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.onBrand)
            } else if (unterzeile != null) {
                Text(unterzeile, style = Entwurf.subheadline, color = f.onBrand.copy(alpha = 0.9f))
            }
        }
        if (ohneMandat?.knopf == true) KartenKnopf(Mandatregeln.HINZUFUEGEN, voll = true, aktion = zuMandat)
        if (zuAbrechnung != null) KartenKnopf("Abrechnung ansehen", voll = false, aktion = zuAbrechnung)
    }
}

/** Knopf auf der farbigen Karte: weiss gefuellt oder nur mit Rand. */
@Composable
private fun KartenKnopf(titel: String, voll: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Text(
        titel,
        style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
        color = if (voll) f.red else f.onBrand,
        modifier = Modifier
            .padding(top = if (voll) 16.dp else 18.dp)
            .heightIn(min = 40.dp)
            .clip(CircleShape)
            .then(if (voll) Modifier.background(f.onBrand) else Modifier.border(1.5.dp, f.onBrand.copy(alpha = 0.85f), CircleShape))
            .clickable(role = Role.Button, onClick = aktion)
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

// ---- Familie ------------------------------------------------------------------

/** Konto „Familie“: je Person eine Zeile, sie fuehrt zu ihrem Konto. */
@Composable
private fun Familie(eintraege: List<FamilienEintrag>, zu: (FamilienEintrag) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        KleinKopf("Familie")
        Karte {
            eintraege.forEachIndexed { i, e ->
                if (i > 0) Trennlinie(52.dp)
                SymbolZeile(Symbol.person, e.name, neben = if (e.nurAbrechnung) "Nur Abrechnung" else null) { zu(e) }
            }
        }
    }
}

// ---- Meldung -----------------------------------------------------------------

/**
 * Zeigt eine Meldung des Modells ("Gespeichert.", "Danke, dein Fehler …") als
 * Kapsel unten, sobald die Seite [aktiv] ist. Abgehakt wird vor dem Zeigen,
 * damit dieselbe Meldung nicht zweimal kommt. Gezeigt wird deshalb im eigenen
 * Scope: Das Abhaken leert den Schluessel des Effekts, und der Effekt braeche
 * seine eigene Snackbar sofort wieder ab (im Emulator gefunden, TCM-103).
 */
@Composable
internal fun MeldungZeigen(meldung: String?, aktiv: Boolean, snackbar: SnackbarHostState, gemeldet: () -> Unit) {
    val scope = rememberCoroutineScope()
    LaunchedEffect(meldung, aktiv) {
        val text = meldung ?: return@LaunchedEffect
        if (!aktiv) return@LaunchedEffect
        gemeldet()
        scope.launch { snackbar.showSnackbar(text) }
    }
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

/** „‹ Mein Konto“ oben auf dem Konto einer anderen Person. */
@Composable
internal fun ZurueckZeile(text: String, aktion: () -> Unit) {
    Text(
        "‹ $text",
        style = Entwurf.headline,
        color = TcmTheme.farben.blueInk,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = aktion)
            .padding(vertical = 8.dp),
    )
}

// ---- Zugang des Kindes ------------------------------------------------------

/**
 * Ist ein vertretenes Kind gewaehlt, das einen eigenen Zugang hat: der
 * Schalter "Zugang pausieren" (Teil 21, W2), wie ZugangPausieren.tsx im Web.
 * Der Stand kommt aus mein_profil.zugang_pausiert_am.
 */
@Composable
private fun ZugangKind(d: KontoInhalt, ziel: Boolean?, umschalten: (Boolean) -> Unit) {
    val kind = d.kind ?: return
    val p = d.profil.wert ?: return
    if (!p.hatZugang) return
    val pausiert = ziel ?: (p.zugangPausiertAm != null)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        KleinKopf(KontoLogik.zugangTitel(kind.vorname))
        Karte {
            SchalterZeile(
                KontoLogik.ZUGANG_PAUSIEREN,
                pausiert,
                umschalten,
                erste = true,
                beschreibung = KontoLogik.pausierenBeschreibung(kind.vorname, pausiert),
                laeuft = ziel != null,
            )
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
    forderungen: Abschnitt<List<ForderungZeile>>,
    getraenke: Abschnitt<List<EigenesGetraenk>>,
    erneut: Erneut,
    jetzt: Instant,
    /** Die Zeile unter "SEPA-Lastschrift" (KontoLogik.sepaText); null ohne Karte. */
    sepa: String? = null,
    /** Der Satz unter den Posten (KontoLogik.abrechnungFuss). */
    fuss: String,
    titel: String = "Abrechnung",
    ohneMandat: MandatHinweis? = null,
    zuMandat: () -> Unit = {},
) {
    val f = TcmTheme.farben
    val fehler = forderungen.fehler ?: getraenke.fehler
    val offen = KontoLogik.offen(forderungen.wert.orEmpty())
    val zurueck = KontoLogik.zurueck(offen) > 0
    // Zahlt man fuer andere, steht bei jedem Posten, wen er betrifft.
    val mitPerson = offen.map { it.personId }.distinct().size > 1
    // Die Getraenke des laufenden Monats sind noch keine Forderung - sie stehen trotzdem da.
    val laufend = Startseite.sumOpenDrinks(getraenke.wert.orEmpty())
    val summe = KontoLogik.summe(offen, laufend)
    val posten = KontoLogik.posten(offen, laufend)

    Text(
        titel,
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
    } else if (posten > 0) {
        if (ohneMandat != null) {
            OffenKarte(posten, summe, rot = true, unterzeile = null, ohneMandat = ohneMandat, zuMandat = zuMandat)
        } else {
            Einzugskarte(offen, summe, zurueck)
        }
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
                    titel = KontoLogik.forderungTitel(forderung) + if (mitPerson) " · ${forderung.person}" else "",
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

/** "SEPA-Lastschrift" mit dem Stand des Mandats, wie .abr-mandat im Web; ohne Weg zu fremden Bankdaten. */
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

/** Karte "Nächster Einzug": Summe, Marke und die drei Stufen. */
@Composable
private fun Einzugskarte(offen: List<ForderungZeile>, summe: Int, zurueck: Boolean) {
    val f = TcmTheme.farben
    val einzug = KontoLogik.naechsterEinzug(offen)
    val angekuendigt = offen.any { it.stand in setOf("angekuendigt", "im_einzug", "ruecklaeufer", "zur_klaerung") }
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
