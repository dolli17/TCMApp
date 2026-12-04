/*
 * Konto -> Mannschaft
 *
 * Oben offene Einladungen an mich (Annehmen mit Telefon-Freigabe, Ablehnen),
 * darunter der Kader. Der Mannschaftsfuehrer laedt hier Spieler ein (Blatt
 * "Spieler hinzufügen" mit Suche), zieht offene Einladungen zurueck und
 * traegt Spieler aus; ein Spieler kann selbst austreten. Vertrag:
 * "Mannschaftsfuehrer laedt in seine Mannschaft ein", Texte in MannschaftLogik.
 *
 * Ein eigenes Ziel im Tab Konto (KontoMannschaft), kein Blatt: Push-Nachrichten
 * und die Glocke fuehren direkt hierher, und die Zurueck-Geste fuehrt ins Konto.
 * Rueckfragen sind Aktionsblaetter, Ergebnisse eine Rueckmeldung als Kapsel.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.bildschirme.schalterFarben
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.alpha
import androidx.compose.material3.Switch
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.filled.Phone
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.MarkeKlein
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.RueckmeldungVisuals
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Initialen
import de.tcmuckensturm.app.daten.Kandidat
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Mannschaftsdaten
import de.tcmuckensturm.app.daten.MeineEinladung
import de.tcmuckensturm.app.daten.MeineMannschaft
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Radius
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

// ---- Laden ------------------------------------------------------------------

data class MannschaftZustand(
    val mannschaft: Abschnitt<MeineMannschaft?>? = null,
    val einladungen: Abschnitt<List<MeineEinladung>>? = null,
    val laedt: Boolean = true,
    val aktualisiert: Boolean = false,
    /** Eine Handlung laeuft; die Knoepfe sind so lange gesperrt. */
    val laeuft: Boolean = false,
)

class MannschaftModell(private val daten: Mannschaftsdaten, private val konto: Kontodaten) : ViewModel() {
    private val _zustand = MutableStateFlow(MannschaftZustand())
    val zustand: StateFlow<MannschaftZustand> = _zustand.asStateFlow()

    fun laden(nachladen: Boolean = false) {
        if (nachladen) _zustand.update { it.copy(aktualisiert = true) }
        viewModelScope.launch { neuLaden() }
    }

    private suspend fun neuLaden() = coroutineScope {
        val m = async { Abschnitt.von { daten.meineMannschaft() } }
        val e = async { Abschnitt.von { daten.einladungen() } }
        val mannschaft = m.await()
        val einladungen = e.await()
        _zustand.update { it.copy(mannschaft = mannschaft, einladungen = einladungen, laedt = false, aktualisiert = false) }
    }

    /** Fuehrt aus, laedt danach neu und meldet das Ergebnis. */
    fun ausfuehren(melden: (Ergebnis) -> Unit, tun: suspend () -> Ergebnis) {
        if (_zustand.value.laeuft) return
        _zustand.update { it.copy(laeuft = true) }
        viewModelScope.launch {
            val r = tun()
            if (r.ok) neuLaden()
            _zustand.update { it.copy(laeuft = false) }
            melden(r)
        }
    }

    suspend fun kandidaten(suche: String): List<Kandidat> = daten.kandidaten(suche)

    fun einladen(k: Kandidat, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) { daten.einladen(k.memberId, MannschaftLogik.eingeladen(k)) }

    fun zurueckziehen(e: MeineMannschaft.OffeneEinladung, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) { daten.zurueckziehen(e.id, MannschaftLogik.zurueckgezogen(e)) }

    fun annehmen(e: MeineEinladung, telefon: Boolean, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) { daten.beantworten(e.id, annehmen = true, telefonSichtbar = telefon, MannschaftLogik.angenommen(e)) }

    fun ablehnen(e: MeineEinladung, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) { daten.beantworten(e.id, annehmen = false, telefonSichtbar = false, MannschaftLogik.ABGELEHNT) }

    fun austragen(s: MeineMannschaft.Spieler, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) { daten.austragen(s.memberId, MannschaftLogik.ausgetragen(s)) }

    fun austreten(m: MeineMannschaft, melden: (Ergebnis) -> Unit) =
        ausfuehren(melden) {
            val ich = try {
                konto.meineId()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            if (ich == null) Ergebnis.fehler("Das hat nicht geklappt. Bitte versuche es erneut.") else daten.austragen(ich, MannschaftLogik.ausgetreten(m))
        }
}

/** Was der Bildschirm ausloesen kann; in den Screenshot-Tests leer. */
data class MannschaftHandlungen(
    val zurueck: () -> Unit = {},
    val nachladen: () -> Unit = {},
    val annehmen: (MeineEinladung, Boolean) -> Unit = { _, _ -> },
    val ablehnen: (MeineEinladung) -> Unit = {},
    val hinzufuegen: () -> Unit = {},
    val zurueckziehen: (MeineMannschaft.OffeneEinladung) -> Unit = {},
    val austragen: (MeineMannschaft.Spieler) -> Unit = {},
    val austreten: (MeineMannschaft) -> Unit = {},
    val anrufen: (String) -> Unit = {},
)

// ---- Bildschirm -------------------------------------------------------------

@Composable
fun MannschaftBildschirm(zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val links = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    val modell = viewModel { MannschaftModell(Mannschaftsdaten(sitzung.client), Kontodaten(sitzung.client)) }
    val zustand by modell.zustand.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var suche by rememberSaveable { mutableStateOf(false) }
    val melden: (Ergebnis) -> Unit = { r -> scope.launch { snackbar.showSnackbar(RueckmeldungVisuals(r.meldung, r.ok)) } }

    LaunchedEffect(Unit) { modell.laden() }

    Box(Modifier.fillMaxSize()) {
        MannschaftAnsicht(
            zustand = zustand,
            handlungen = MannschaftHandlungen(
                zurueck = zurueck,
                nachladen = { modell.laden(nachladen = true) },
                annehmen = { e, telefon -> modell.annehmen(e, telefon, melden) },
                ablehnen = { modell.ablehnen(it, melden) },
                hinzufuegen = { suche = true },
                zurueckziehen = { modell.zurueckziehen(it, melden) },
                austragen = { modell.austragen(it, melden) },
                austreten = { modell.austreten(it, melden) },
                anrufen = { link -> runCatching { links.openUri(link) } },
            ),
        )
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(Abstand.rand)) { RueckmeldungAusSnackbar(it) }
    }

    if (suche) {
        SpielerHinzufuegenFenster(
            laden = modell::kandidaten,
            gesperrt = zustand.laeuft,
            einladen = { k -> modell.einladen(k, melden) },
            zu = { suche = false },
        )
    }
}

/** Die Seite ohne Netz - so zeichnen sie auch die Screenshot-Tests. */
@Composable
fun MannschaftAnsicht(
    zustand: MannschaftZustand,
    handlungen: MannschaftHandlungen,
    /** Fuer die Screenshot-Tests: diese Einladung steht schon im Schritt "Annehmen". */
    annehmenOffen: String? = null,
) {
    val f = TcmTheme.farben
    var frage by remember { mutableStateOf<Frage?>(null) }
    val m = zustand.mannschaft?.wert
    val einladungen = zustand.einladungen?.wert.orEmpty()

    TennisAktualisieren(
        laeuft = zustand.aktualisiert,
        aktualisieren = handlungen.nachladen,
        modifier = Modifier.fillMaxSize().background(f.bg),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(bottom = 28.dp),
        ) {
            ZurueckKopf(aktion = handlungen.zurueck)
            Text(
                m?.name ?: MannschaftLogik.TITEL,
                style = Entwurf.schrift(34.sp, FontWeight.ExtraBold, (-0.8).sp),
                color = f.ink,
                modifier = Modifier.padding(horizontal = Entwurf.rand).padding(top = 4.dp, bottom = 8.dp).semantics { heading() },
            )
            if (zustand.laedt) {
                Ladekreis()
                return@Column
            }
            val nochmal = { handlungen.nachladen() }
            zustand.einladungen?.fehler?.let {
                Abschnitt { FehlerKarte("Einladungen: $it", zustand.aktualisiert, nochmal) }
            }
            for (e in einladungen) {
                Abschnitt { EinladungAnMich(e, zustand.laeuft, anfangsOffen = e.id == annehmenOffen, handlungen) }
            }
            val fehler = zustand.mannschaft?.fehler
            when {
                fehler != null -> Abschnitt { FehlerKarte(fehler, zustand.aktualisiert, nochmal) }
                m != null -> {
                    Ueberblick(m, handlungen.hinzufuegen)
                    Kader(m, zustand.laeuft, handlungen) { frage = it }
                    if (m.ichBinMf) {
                        OffeneEinladungen(m, zustand.laeuft, handlungen)
                    } else {
                        Text(
                            MannschaftLogik.AUSTRETEN,
                            style = Entwurf.body,
                            color = if (zustand.laeuft) f.muted else f.redInk,
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .padding(top = 24.dp)
                                .fillMaxWidth()
                                .clickable(enabled = !zustand.laeuft, role = Role.Button) {
                                    frage = Frage(MannschaftLogik.austretenFrage(m), MannschaftLogik.AUSTRETEN_ERKLAERUNG, "Austreten") {
                                        handlungen.austreten(m)
                                    }
                                }
                                .padding(vertical = 14.dp),
                        )
                    }
                }
                einladungen.isEmpty() && zustand.einladungen?.fehler == null -> Leer()
            }
        }
    }

    frage?.let { q ->
        Rueckfrage(
            titel = q.titel,
            nachricht = q.text,
            aktion = q.knopf,
            abbrechen = { frage = null },
            bestaetigen = {
                frage = null
                q.ja()
            },
        )
    }
}

private data class Frage(val titel: String, val text: String, val knopf: String, val ja: () -> Unit)

/** Ein Abschnitt mit dem Rand der Seite und Luft darueber. */
@Composable
private fun Abschnitt(inhalt: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = Entwurf.rand).padding(top = 12.dp, bottom = 8.dp), content = inhalt)
}

@Composable
private fun Leer() {
    val f = TcmTheme.farben
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 32.dp).padding(top = 60.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Symbol.personen3, contentDescription = null, tint = f.muted, modifier = Modifier.size(48.dp))
        Text("Keine Mannschaft", style = Entwurf.schrift(22.sp, FontWeight.Bold), color = f.ink)
        Text(MannschaftLogik.LEER, style = Entwurf.body, color = f.ink2, textAlign = TextAlign.Center)
    }
}

// ---- Einladung an mich ------------------------------------------------------

/** Wie eine Einladung in Kalender: Mannschaft, wer einlaedt, zwei Knoepfe. */
@Composable
private fun EinladungAnMich(e: MeineEinladung, laeuft: Boolean, anfangsOffen: Boolean, h: MannschaftHandlungen) {
    val f = TcmTheme.farben
    var offen by rememberSaveable(e.id) { mutableStateOf(anfangsOffen) }
    var telefon by rememberSaveable(e.id) { mutableStateOf(false) }
    val hinweis = MannschaftLogik.einladungHinweis(e)
    Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(
            Modifier.semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(48.dp).background(Brush.verticalGradient(listOf(f.blue.copy(alpha = 0.75f), f.blue)), CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Symbol.personen3, contentDescription = null, tint = Color.White, modifier = Modifier.size(26.dp))
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Einladung", style = Entwurf.schrift(13.sp, FontWeight.SemiBold), color = f.blueInk)
                Text(e.teamName, style = Entwurf.schrift(20.sp, FontWeight.Bold), color = f.ink)
                val zeile = MannschaftLogik.einladungZeile(e)
                if (zeile.isNotEmpty()) Text(zeile, style = Entwurf.subheadline, color = f.muted)
            }
        }
        if (hinweis != null && (!e.annehmenMoeglich || offen)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(
                    if (e.annehmenMoeglich) Icons.Outlined.Info else Symbol.achtung,
                    contentDescription = null,
                    tint = if (e.annehmenMoeglich) f.ink2 else f.redInk,
                    modifier = Modifier.size(18.dp),
                )
                Text(hinweis, style = Entwurf.subheadline, color = if (e.annehmenMoeglich) f.ink2 else f.redInk)
            }
        }
        when {
            offen -> {
                Row(
                    Modifier.fillMaxWidth().toggleable(value = telefon, enabled = !laeuft, role = Role.Switch) { telefon = it },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(MannschaftLogik.TELEFON_SCHALTER, style = Entwurf.subheadline, color = f.ink)
                        Text(MannschaftLogik.TELEFON_ERKLAERUNG, style = Entwurf.footnote, color = f.muted)
                    }
                    Switch(checked = telefon, onCheckedChange = null, enabled = !laeuft, colors = schalterFarben())
                }
                ZweiKnoepfe("Abbrechen", "Einladung annehmen", laeuft = laeuft, links = { offen = false }) { h.annehmen(e, telefon) }
            }
            e.annehmenMoeglich -> ZweiKnoepfe("Ablehnen", "Annehmen", linksRot = true, laeuft = laeuft, links = { h.ablehnen(e) }) {
                telefon = false
                offen = true
            }
            else -> KapselKnopf("Ablehnen", rot = true, gesperrt = laeuft, modifier = Modifier.fillMaxWidth()) { h.ablehnen(e) }
        }
    }
}

@Composable
private fun ZweiKnoepfe(
    linksText: String,
    rechtsText: String,
    linksRot: Boolean = false,
    laeuft: Boolean,
    links: () -> Unit,
    rechts: () -> Unit,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        KapselKnopf(linksText, rot = linksRot, gesperrt = laeuft, modifier = Modifier.weight(1f), aktion = links)
        KapselKnopf(rechtsText, voll = true, laeuft = laeuft, gesperrt = laeuft, modifier = Modifier.weight(1f), aktion = rechts)
    }
}

/** Kapselknopf wie .bordered in iOS (getoent) oder .borderedProminent (blau gefuellt). */
@Composable
private fun KapselKnopf(
    text: String,
    modifier: Modifier = Modifier,
    rot: Boolean = false,
    voll: Boolean = false,
    blau: Boolean = false,
    klein: Boolean = false,
    laeuft: Boolean = false,
    gesperrt: Boolean = false,
    aktion: () -> Unit,
) {
    val f = TcmTheme.farben
    val ton = if (rot) f.red else if (voll || blau) f.blue else f.ink2
    val schrift = if (rot) f.redInk else if (voll) f.onBrand else if (blau) f.blueInk else f.ink2
    Box(
        modifier
            .heightIn(min = if (klein) 36.dp else 48.dp)
            .clip(CircleShape)
            .background(if (voll) ton else ton.copy(alpha = 0.14f))
            .clickable(enabled = !gesperrt, role = Role.Button, onClick = aktion)
            .padding(horizontal = if (klein) 14.dp else 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (laeuft && voll) {
            CircularProgressIndicator(color = f.onBrand, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
        } else {
            Text(
                text,
                style = Entwurf.schrift(if (klein) 15.sp else 17.sp, FontWeight.SemiBold),
                color = if (gesperrt && !laeuft) schrift.copy(alpha = 0.5f) else schrift,
                maxLines = 1,
            )
        }
    }
}

// ---- Mannschaft ---------------------------------------------------------------

/** Kacheln ueber dem Kader: wie viele, wer fuehrt, fuer den MF das Einladen. */
@Composable
private fun Ueberblick(m: MeineMannschaft, hinzufuegen: () -> Unit) {
    val f = TcmTheme.farben
    val mf = m.kader.firstOrNull { it.isTeamCaptain }
    val offen = m.offeneEinladungen.size
    Row(
        Modifier.fillMaxWidth().height(IntrinsicSize.Min).padding(horizontal = Entwurf.rand).padding(top = 8.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Kennzahl("${m.kader.size}", "Spieler", Modifier.weight(1f))
        if (m.ichBinMf) {
            Kennzahl("$offen", if (offen == 1) "Einladung offen" else "Einladungen offen", Modifier.weight(1f))
            Column(
                Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .heightIn(min = 64.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(f.blue)
                    .clickable(role = Role.Button, onClickLabel = null, onClick = hinzufuegen)
                    .semantics { contentDescription = "Spieler einladen" },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
            ) {
                Icon(Symbol.personPlus, contentDescription = null, tint = f.onBrand, modifier = Modifier.size(22.dp))
                Text("Einladen", style = Entwurf.schrift(13.sp, FontWeight.SemiBold), color = f.onBrand)
            }
        } else if (mf != null) {
            Kennzahl(mf.firstName ?: MannschaftLogik.name(mf.firstName, mf.lastName), "Mannschaftsführer", Modifier.weight(1f))
        }
    }
}

/** Eine Kachel mit Zahl oder Name gross und Beschriftung klein. */
@Composable
private fun Kennzahl(wert: String, titel: String, modifier: Modifier) {
    val f = TcmTheme.farben
    Column(
        modifier
            .fillMaxHeight()
            .heightIn(min = 64.dp)
            .background(f.surf, RoundedCornerShape(14.dp))
            .semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
    ) {
        Text(wert, style = Entwurf.schrift(22.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"), color = f.ink, maxLines = 1)
        Text(titel, style = Entwurf.footnote, color = f.muted, maxLines = 1)
    }
}

@Composable
private fun Kader(m: MeineMannschaft, laeuft: Boolean, h: MannschaftHandlungen, fragen: (Frage) -> Unit) {
    val fuehrer = m.kader.filter { it.isTeamCaptain }
    val spieler = m.kader.filter { !it.isTeamCaptain }
    val zeile: @Composable (MeineMannschaft.Spieler) -> Unit = { s ->
        SpielerZeile(
            s = s,
            // Der Mannschaftsfuehrer ist man selbst, wenn man es ist; andere erkennt die Liste nicht.
            du = m.ichBinMf && s.isTeamCaptain,
            anruf = if (m.ichBinMf && !s.isTeamCaptain) MannschaftLogik.telefonLink(s.telefon) else null,
            anrufen = h.anrufen,
            austragen = if (MannschaftLogik.darfAustragen(m, s)) {
                {
                    fragen(
                        Frage(MannschaftLogik.austragenFrage(s, m), MannschaftLogik.AUSTRAGEN_ERKLAERUNG, "Austragen") { h.austragen(s) },
                    )
                }
            } else {
                null
            },
            gesperrt = laeuft,
        )
    }
    if (fuehrer.isNotEmpty()) {
        GruppenKopf("Mannschaftsführer")
        fuehrer.forEachIndexed { i, s ->
            if (i > 0) Trennlinie(66.dp)
            zeile(s)
        }
    }
    GruppenKopf("Spieler", zusatz = if (spieler.isEmpty()) null else "${spieler.size}")
    if (spieler.isEmpty()) {
        Text(
            "Noch niemand im Kader.",
            style = Entwurf.body,
            color = TcmTheme.farben.muted,
            modifier = Modifier.padding(horizontal = Entwurf.rand, vertical = 12.dp),
        )
    }
    spieler.forEachIndexed { i, s ->
        if (i > 0) Trennlinie(66.dp)
        zeile(s)
    }
    if (m.ichBinMf && spieler.isNotEmpty()) GruppenFuss(AUSTRAGEN_FUSS)
}

/** Unter dem Kader fuer den MF: in iOS wischt man, auf Android haelt man die Zeile gedrueckt. */
const val AUSTRAGEN_FUSS = "Zum Austragen lange drücken. Nummern siehst du nur, wenn Spieler sie freigegeben haben."

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SpielerZeile(
    s: MeineMannschaft.Spieler,
    du: Boolean,
    anruf: String?,
    anrufen: (String) -> Unit,
    austragen: (() -> Unit)?,
    gesperrt: Boolean,
) {
    val f = TcmTheme.farben
    val name = MannschaftLogik.name(s.firstName, s.lastName)
    var menue by remember { mutableStateOf(false) }
    val lk = MannschaftLogik.lk(s.tennisLk)
    Box {
        Row(
            Modifier
                .fillMaxWidth()
                .then(
                    if (anruf != null || austragen != null) {
                        Modifier.combinedClickable(enabled = !gesperrt, onClick = {}, onLongClick = { menue = true })
                    } else {
                        Modifier
                    },
                )
                .semantics(mergeDescendants = true) {
                    contentDescription = listOfNotNull(name, "du".takeIf { du }, lk?.let { "LK $it" }).joinToString(", ")
                    if (austragen != null) customActions = listOf(CustomAccessibilityAction("$name austragen") { austragen(); true })
                }
                .heightIn(min = 56.dp)
                .padding(horizontal = Entwurf.rand, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Kuerzel(s.firstName, s.lastName)
            Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(name, style = Entwurf.body, color = f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                // Gelb heisst "deins".
                if (du) DeinMarker("du")
            }
            if (lk != null) {
                Text(
                    lk,
                    style = Entwurf.schrift(15.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"),
                    color = f.ink2,
                    modifier = Modifier.background(f.surf3, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
                )
            }
            if (anruf != null) {
                Box(
                    Modifier
                        .size(48.dp)
                        .clip(CircleShape)
                        .clickable(role = Role.Button) { anrufen(anruf) }
                        .semantics { contentDescription = "$name anrufen" },
                    contentAlignment = Alignment.Center,
                ) {
                    Box(Modifier.size(34.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Phone, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(17.dp))
                    }
                }
            }
        }
        DropdownMenu(expanded = menue, onDismissRequest = { menue = false }, containerColor = f.surf) {
            if (anruf != null) {
                DropdownMenuItem(text = { Text("Anrufen", style = Entwurf.body, color = f.ink) }, onClick = {
                    menue = false
                    anrufen(anruf)
                })
            }
            if (austragen != null) {
                DropdownMenuItem(text = { Text("Austragen", style = Entwurf.body, color = f.redInk) }, onClick = {
                    menue = false
                    austragen()
                })
            }
        }
    }
}

/** Initialen im blauen Kreis mit leichtem Verlauf, wie das eigene Bild im Konto. */
@Composable
private fun Kuerzel(vorname: String?, nachname: String?) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .size(38.dp)
            .background(Brush.verticalGradient(listOf(f.blue.copy(alpha = 0.75f), f.blue)), CircleShape)
            .clearAndSetSemantics {},
        contentAlignment = Alignment.Center,
    ) {
        GedeckelteSchrift {
            Text(KontoLogik.initialen(vorname ?: "", nachname ?: ""), style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = Color.White)
        }
    }
}

@Composable
private fun OffeneEinladungen(m: MeineMannschaft, laeuft: Boolean, h: MannschaftHandlungen) {
    val f = TcmTheme.farben
    val liste = m.offeneEinladungen
    if (liste.isNotEmpty()) {
        GruppenKopf("Eingeladen", zusatz = "${liste.size}")
        liste.forEachIndexed { i, e ->
            if (i > 0) Trennlinie(64.dp)
            val name = MannschaftLogik.name(e.firstName, e.lastName)
            Row(
                Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = Entwurf.rand, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(Modifier.size(36.dp).background(f.surf3, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Symbol.uhr, contentDescription = null, tint = f.muted, modifier = Modifier.size(18.dp))
                }
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(name, style = Entwurf.body, color = f.ink)
                    Text(MannschaftLogik.offeneEinladungZeile(e), style = Entwurf.footnote, color = f.muted)
                }
                KapselKnopf(
                    "Zurückziehen",
                    rot = true,
                    klein = true,
                    gesperrt = laeuft,
                    modifier = Modifier.semantics { contentDescription = "Einladung an $name zurückziehen" },
                ) { h.zurueckziehen(e) }
            }
        }
    }
    GruppenFuss(MannschaftLogik.MF_KANN_NICHT_AUSTRETEN)
}

// ---- Spieler hinzufuegen ------------------------------------------------------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SpielerHinzufuegenFenster(
    laden: suspend (String) -> List<Kandidat>,
    gesperrt: Boolean,
    einladen: (Kandidat) -> Unit,
    zu: () -> Unit,
) {
    val f = TcmTheme.farben
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    var suche by rememberSaveable { mutableStateOf("") }
    var liste by remember { mutableStateOf<List<Kandidat>?>(null) }
    var fehler by remember { mutableStateOf<String?>(null) }

    // Erst tippen lassen, dann suchen; ein neuer Buchstabe bricht die alte Suche ab.
    // Nach einer Einladung (gesperrt wird wieder false) laedt dieselbe Suche neu - dann ausgegraut.
    LaunchedEffect(suche, gesperrt) {
        if (gesperrt) return@LaunchedEffect
        if (liste != null) delay(300)
        try {
            liste = laden(suche)
            fehler = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            fehler = Meldung.aus(e).text
        }
    }

    ModalBottomSheet(
        onDismissRequest = zu,
        sheetState = zustand,
        containerColor = f.bg,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
        dragHandle = { BottomSheetDefaults.DragHandle(color = f.line2) },
    ) {
        SpielerSucheInhalt(
            suche = suche,
            sucheAendern = { suche = it },
            liste = liste,
            fehler = fehler,
            gesperrt = gesperrt,
            einladen = einladen,
            zu = { scope.launch { zustand.hide() }.invokeOnCompletion { zu() } },
        )
    }
}

/** Suchfeld und Treffer, ohne das Blatt drumherum (auch fuer die Screenshot-Tests). */
@Composable
fun SpielerSucheInhalt(
    suche: String,
    sucheAendern: (String) -> Unit,
    liste: List<Kandidat>?,
    fehler: String?,
    gesperrt: Boolean,
    einladen: (Kandidat) -> Unit,
    zu: () -> Unit,
) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .fillMaxWidth()
            .background(f.bg)
            .verticalScroll(rememberScrollState())
            .padding(bottom = Entwurf.rand)
            .navigationBarsPadding()
            .imePadding(),
    ) {
        // Wie in iOS: der Titel klein in der Mitte, rechts "Fertig".
        Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 8.dp), contentAlignment = Alignment.Center) {
            Text(MannschaftLogik.HINZUFUEGEN, style = Entwurf.headline, color = f.ink, modifier = Modifier.semantics { heading() })
            Text(
                "Fertig",
                style = Entwurf.schrift(17.sp, FontWeight.SemiBold),
                color = f.blueInk,
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = zu)
                    .padding(horizontal = 8.dp, vertical = 10.dp),
            )
        }
        Box(Modifier.padding(horizontal = Entwurf.rand).padding(top = 4.dp, bottom = 8.dp)) {
            SuchFeld(MannschaftLogik.SUCHE_LABEL, suche, sucheAendern)
        }
        GruppenKopf(if (suche.isEmpty()) "Vorschläge" else "Treffer")
        when {
            fehler != null -> Box(Modifier.padding(horizontal = Entwurf.rand)) { FehlerKarte(fehler) }
            liste == null -> Ladekreis()
            liste.isEmpty() -> Text(
                MannschaftLogik.KEINE_KANDIDATEN,
                style = Entwurf.body,
                color = f.muted,
                modifier = Modifier.padding(horizontal = Entwurf.rand, vertical = 12.dp),
            )
            else -> liste.forEachIndexed { i, k ->
                if (i > 0) Trennlinie(66.dp)
                KandidatZeile(k, gesperrt, einladen)
            }
        }
        GruppenFuss(MannschaftLogik.MF_ERKLAERUNG)
    }
}

@Composable
private fun KandidatZeile(k: Kandidat, gesperrt: Boolean, einladen: (Kandidat) -> Unit) {
    val f = TcmTheme.farben
    val name = MannschaftLogik.name(k.firstName, k.lastName)
    val frei = !k.eingeladen
    Row(
        Modifier
            .fillMaxWidth()
            .alpha(if (frei) 1f else 0.6f)
            .heightIn(min = 60.dp)
            .padding(horizontal = Entwurf.rand, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Kuerzel(k.firstName, k.lastName)
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                Text(name, style = Entwurf.body, color = f.ink)
                // "eingeladen" steht schon rechts.
                for (mk in MannschaftLogik.kandidatMarken(k).filter { it != "eingeladen" }) MarkeKlein(mk, blau = mk == "Interesse")
            }
            Text(MannschaftLogik.kandidatZeile(k) ?: "ohne LK", style = Entwurf.footnote, color = f.muted)
        }
        if (frei) {
            KapselKnopf(
                "Einladen",
                blau = true,
                klein = true,
                gesperrt = gesperrt,
                modifier = Modifier.semantics { contentDescription = "$name einladen" },
            ) { einladen(k) }
        } else {
            Row(
                Modifier.semantics(mergeDescendants = true) { contentDescription = "Schon eingeladen" },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Icon(Icons.Outlined.Check, contentDescription = null, tint = f.muted, modifier = Modifier.size(16.dp))
                Text("Eingeladen", style = Entwurf.subheadline, color = f.muted)
            }
        }
    }
}
