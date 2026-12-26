/*
 * Ideen (TCM-103), aus dem Konto unter "App"
 *
 * Entwurf B (tcm-99-entwuerfe/1-liste-entwurf-b.html): "‹ Konto", gross
 * "Ideen" mit der Unterzeile, rechts die Glocke; darunter das Segment
 * "Beliebt | Neu" (ReiterWahl wie auf Plaetze und Verein) und je Idee eine
 * Karte wie unter "Offene Spiele": Titel, die ganze Beschreibung, in der
 * Fusszeile links das Datum oder die gelbe Marke "Deine Idee", rechts die
 * Herz-Kapsel. Unten fest "Idee vorschlagen".
 *
 * Die Herz-Kapsel ist blau, nicht rot (Entscheidung mit Lucas): ohne Stimme
 * Flaeche chip, Herz als Umriss, Zahl in ink; mit Stimme Flaeche blueSoft,
 * Herz gefuellt in blue, Zahl in blueInk. Beim Geben springt das Herz kurz
 * (Feder, 1 -> 1,3 -> 1) mit leichter Haptik, beim Zuruecknehmen schrumpft es
 * leicht; ohne Animationen des Systems (ruhig()) steht es still.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.BuildConfig
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Fehlerzustand
import de.tcmuckensturm.app.bildschirme.FussLeiste
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.RueckmeldungVisuals
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.Idee
import de.tcmuckensturm.app.daten.IdeenSortierung
import de.tcmuckensturm.app.daten.Ideendaten
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.launch

/** Der Bildschirm im Betrieb: Modell, Glocke, Blatt und Rueckmeldungen. */
@Composable
fun IdeenBildschirm(zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val modell = viewModel { IdeenModell(Ideendaten(sitzung.client, BuildConfig.VERSION_NAME)) }
    val zustand by modell.zustand.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var blatt by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(Unit) { modell.erscheinen() }
    HinweisZeigen(zustand.meldung, snackbar, modell::gemeldet)

    Box(Modifier.fillMaxSize().background(TcmTheme.farben.bg)) {
        IdeenAnsicht(
            zustand = zustand,
            zurueck = zurueck,
            sortieren = modell::sortieren,
            stimme = modell::stimme,
            vorschlagen = { blatt = true },
            erneut = modell::vonHand,
            glocke = { Glocke() },
        )
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(Entwurf.rand).padding(bottom = 80.dp)) { RueckmeldungAusSnackbar(it) }
    }

    if (blatt) {
        EinreichenBlatt(
            art = RueckmeldungsArt.IDEE,
            senden = modell::einreichen,
            // Der Dank sagt mehr als der Haken und steht immer da.
            melden = { text, _ -> modell.melden(Hinweis(ok = true, text)) },
            weg = { blatt = false },
        )
    }
}

/**
 * Zeigt die Rueckmeldung des Modells als Kapsel. Wie [MeldungZeigen] im Konto:
 * abgehakt wird vor dem Zeigen, gezeigt im eigenen Scope. Sonst kaeme die
 * Meldung noch einmal, wenn die Seite geht, solange die Kapsel steht (Glocke,
 * Hell/Dunkel), denn der Effekt braeche vor dem Abhaken ab.
 */
@Composable
internal fun HinweisZeigen(meldung: Hinweis?, snackbar: SnackbarHostState, gemeldet: (Hinweis) -> Unit) {
    val scope = rememberCoroutineScope()
    LaunchedEffect(meldung) {
        val h = meldung ?: return@LaunchedEffect
        gemeldet(h)
        scope.launch { snackbar.showSnackbar(RueckmeldungVisuals(h.text, h.ok)) }
    }
}

/** Die Seite ohne Sitzung und Netz - so zeichnen sie auch die Bildschirmfotos. */
@Composable
fun IdeenAnsicht(
    zustand: IdeenZustand,
    zurueck: () -> Unit,
    sortieren: (IdeenSortierung) -> Unit,
    stimme: (String) -> Unit,
    vorschlagen: () -> Unit,
    erneut: () -> Unit,
    /** Rechts oben; im Betrieb die Glocke, in den Bildschirmfotos GlockeKnopf ohne Netz. */
    glocke: @Composable () -> Unit = {},
) {
    val f = TcmTheme.farben
    val ideen = zustand.ideen
    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding()) {
        TennisAktualisieren(
            laeuft = zustand.aktualisiert,
            aktualisieren = erneut,
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = Entwurf.rand)
                    .padding(top = 8.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ZurueckZeile(zurueck)
                    SeitenKopf(IdeenLogik.TITEL, unterzeile = IdeenLogik.UNTERZEILE, rechts = { glocke() })
                }
                ReiterWahl(
                    IdeenSortierung.entries.map { it to it.label },
                    zustand.sortierung,
                    Modifier.padding(top = 6.dp, bottom = 2.dp),
                    beschriftung = "Sortierung",
                    wahl = sortieren,
                )
                when {
                    ideen == null && zustand.fehler != null -> Fehlerzustand(zustand.fehler, zustand.aktualisiert, erneut = erneut)
                    ideen == null -> Ladekreis()
                    else -> {
                        zustand.fehler?.let { FehlerKarte(it, zustand.aktualisiert, erneut) }
                        if (ideen.isEmpty()) {
                            LeerKarte(Symbol.gluehbirne, IdeenLogik.LEER, knopf = IdeenLogik.VORSCHLAGEN, aktion = vorschlagen)
                        }
                        for (i in ideen) IdeeKarte(i, i.id in zustand.unterwegs) { stimme(i.id) }
                    }
                }
            }
        }
        // Wie das Anmeldeblatt: unten fest der grosse Knopf.
        FussLeiste { GrossKnopf(IdeenLogik.VORSCHLAGEN, aktion = vorschlagen) }
    }
}

/** Eine Idee als Karte wie unter "Offene Spiele": Titel, ganze Beschreibung, Fusszeile mit Datum oder Marke und Herz. */
@Composable
private fun IdeeKarte(idee: Idee, unterwegs: Boolean, stimme: () -> Unit) {
    val f = TcmTheme.farben
    // Unten und rechts knapper: die Tippflaeche der Kapsel (48 dp) bringt ihren Rand mit.
    Karte {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                idee.titel.orEmpty(),
                style = Entwurf.schrift(17.sp, FontWeight.Bold).mitTrennung(),
                color = f.ink,
                modifier = Modifier.semantics { heading() },
            )
            idee.beschreibung?.trim()?.takeIf { it.isNotEmpty() }?.let {
                Text(it, style = Entwurf.subheadline.mitTrennung(), color = f.ink2)
            }
        }
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 11.dp, top = 6.dp, bottom = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.weight(1f)) {
                if (idee.istEigene == true) {
                    DeinMarker(IdeenLogik.DEINE_IDEE)
                } else {
                    Text(KontoLogik.tagDatum(idee.angelegtAm), style = Entwurf.footnote, color = f.ink2)
                }
            }
            HerzKapsel(an = idee.meineStimme == true, stimmen = idee.stimmen ?: 0, unterwegs = unterwegs, umschalten = stimme)
        }
    }
}

/**
 * Kapsel mit Herz und Zahl, mindestens 48 dp Tippflaeche. Fuer TalkBack
 * umschaltbar mit einer Beschreibung, die Zustand und Zahl nennt.
 */
@Composable
fun HerzKapsel(an: Boolean, stimmen: Int, unterwegs: Boolean = false, umschalten: () -> Unit) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    val still = ruhig()
    val skala = remember { Animatable(1f) }
    // Nur ein Tipp laesst das Herz springen, nicht das Laden oder eine Ruecknahme der Datenbank.
    var tipp by remember { mutableIntStateOf(0) }
    var gegeben by remember { mutableStateOf(false) }
    LaunchedEffect(tipp) {
        if (tipp == 0 || still) return@LaunchedEffect
        if (gegeben) {
            skala.snapTo(1f)
            skala.animateTo(1.3f, tween(110))
            skala.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium))
        } else {
            skala.snapTo(1f)
            skala.animateTo(0.88f, tween(90))
            skala.animateTo(1f, spring(stiffness = Spring.StiffnessMedium))
        }
    }
    val beschreibung = IdeenLogik.herzBeschreibung(an, stimmen)
    // Tippflaeche 48 dp, die Welle aber nur auf der sichtbaren Kapsel (38 dp):
    // im Emulator stand sie sonst oben und unten ueber die Kapsel hinaus.
    val quelle = remember { MutableInteractionSource() }
    Box(
        Modifier
            .heightIn(min = 48.dp)
            .toggleable(value = an, interactionSource = quelle, indication = null, enabled = !unterwegs, role = Role.Checkbox) {
                gegeben = it
                if (it) haptik.performHapticFeedback(HapticFeedbackType.ToggleOn)
                tipp++
                umschalten()
            }
            .clearAndSetSemantics {
                // Zustand und Zahl in einem Satz; den Schaltzustand meldet toggleable selbst.
                contentDescription = beschreibung
            },
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier
                .heightIn(min = 38.dp)
                .clip(CircleShape)
                .background(if (an) f.blueSoft else f.chip)
                .indication(quelle, LocalIndication.current)
                .padding(start = 12.dp, end = 15.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            Icon(
                if (an) Symbol.herzVoll else Symbol.herz,
                contentDescription = null,
                tint = if (an) f.blue else f.ink2,
                modifier = Modifier.size(20.dp).scale(skala.value),
            )
            Text(
                stimmen.toString(),
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"),
                color = if (an) f.blueInk else f.ink,
            )
        }
    }
}
