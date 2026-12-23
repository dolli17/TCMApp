/*
 * Verwaltung Mitglieder & Verein (TCM-134): Bausteine der Unterseiten
 *
 * Aufbau wie die Ideen-Seite und die Verwaltung selbst: "‹ Zurueck" in blau,
 * grosser Seitenkopf, darunter Karten mit feiner Linie und kleine Koepfe in
 * Grossbuchstaben. Blaetter wie "Plaetze sperren" (FormBlatt: ✕ links, ein
 * Knopf unten fest), mit Schutz vor dem Verlust ungespeicherter Eingaben
 * beim Wischen und mit der Zurueck-Taste (wie das Blatt "Idee vorschlagen").
 * Rot nur fuer Fehler und Zerstoerendes.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Pille
import de.tcmuckensturm.app.bildschirme.PillenTon
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.TennisAktualisieren
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Radius
import kotlinx.coroutines.launch

/**
 * Die Wege aus der Verwaltung in ihre Unterseiten (Ziele in VerwaltungGraph).
 * Ohne Angabe tun sie nichts - so zeichnen die Bildschirmfotos die Seiten.
 */
data class VerwaltungWege(
    val zuMitgliedern: () -> Unit = {},
    val zuMitglied: (String) -> Unit = {},
    val zuForderung: (String) -> Unit = {},
    val zuBeitragsarten: () -> Unit = {},
    val zuRechtstexten: () -> Unit = {},
    val zuRechtstext: (String) -> Unit = {},
    val zurueck: () -> Unit = {},
)

/** "‹ Verwaltung" ueber dem Seitenkopf einer Unterseite. */
@Composable
fun ZurueckVerweis(text: String, aktion: () -> Unit) {
    Text(
        "‹ $text",
        style = Entwurf.headline,
        color = TcmTheme.farben.blueInk,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClickLabel = "Zurück", onClick = aktion)
            .padding(vertical = 8.dp),
    )
}

/**
 * Eine Unterseite der Verwaltung: Zurueck, Kopf, Meldung der letzten Aktion,
 * Ladefehler oder Ladekreis, dann der Inhalt. Ziehen laedt neu.
 */
@Composable
fun <T> VerwaltungUnterseite(
    m: SeitenModell<T>,
    zurueckText: String,
    zurueck: () -> Unit,
    titel: String,
    unterzeile: String? = null,
    glocke: @Composable () -> Unit = {},
    kopf: (@Composable ColumnScope.() -> Unit)? = null,
    /** Aus auf einer Leseseite: Die Meldung eines Blatts ("Text gespeichert.") gehoert zur Liste dahinter. */
    mitMeldung: Boolean = true,
    inhalt: @Composable ColumnScope.(T) -> Unit,
) {
    val f = TcmTheme.farben
    val s = m.stand
    Column(Modifier.fillMaxSize().background(f.bg).statusBarsPadding()) {
        TennisAktualisieren(laeuft = m.aktualisiert, aktualisieren = m::vonHand, modifier = Modifier.weight(1f).fillMaxWidth()) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = Entwurf.rand)
                    .padding(top = 8.dp, bottom = 28.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ZurueckVerweis(zurueckText, zurueck)
                    SeitenKopf(titel, unterzeile = unterzeile, rechts = { glocke() })
                }
                kopf?.invoke(this)
                if (mitMeldung) m.meldung?.let { MeldungZeile(it) }
                m.fehler?.let { FehlerKarte(it, laeuft = m.aktualisiert, erneut = m::vonHand) }
                when {
                    s != null -> inhalt(s)
                    m.laedt -> Ladekreis()
                }
            }
        }
    }
}

/** Ergebnis der letzten Aktion: gruen mit Haken, rot mit Warnzeichen. */
@Composable
fun MeldungZeile(h: Hinweis) {
    val f = TcmTheme.farben
    Row(
        Modifier.padding(vertical = 2.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(
            if (h.ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
            contentDescription = null,
            tint = if (h.ok) f.greenInk else f.redInk,
            modifier = Modifier.size(20.dp),
        )
        Text(h.text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (h.ok) f.greenInk else f.redInk)
    }
}

/** Ton -> Pille */
@Composable
fun Marke(text: String, ton: Ton) = Pille(
    text,
    when (ton) {
        Ton.GRUEN -> PillenTon.GRUEN
        Ton.ROT -> PillenTon.ROT
        Ton.BLAU -> PillenTon.BLAU
        Ton.GELB -> PillenTon.GOLD
        Ton.GRAU -> PillenTon.GRAU
    },
)

enum class KnopfArt { BLAU, ROT }

/** Kleiner Kapselknopf in einer Karte ("Abhaken", "Schlüssel ausgeben"); rot nur fuer Zerstoerendes. */
@Composable
fun KartenKnopf(
    text: String,
    art: KnopfArt = KnopfArt.BLAU,
    gesperrt: Boolean = false,
    /** Fuer TalkBack, wenn der Text allein nicht sagt, worum es geht ("Satzung: Neue Fassung"). */
    bedienName: String? = null,
    aktion: () -> Unit,
) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .heightIn(min = 40.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(if (art == KnopfArt.ROT) f.red.copy(alpha = 0.1f) else f.blueSoft)
            .clickable(enabled = !gesperrt, role = Role.Button, onClick = aktion)
            .semantics { if (bedienName != null) contentDescription = bedienName }
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        // Bei grosser Schrift bricht ein langer Text um, statt abgeschnitten zu werden.
        Text(
            text,
            style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
            color = if (gesperrt) f.muted else if (art == KnopfArt.ROT) f.redInk else f.blueInk,
            textAlign = TextAlign.Center,
        )
    }
}

/**
 * Zeile in einer Karte: Titel, darunter grau eine oder zwei Zeilen, rechts eine
 * Marke oder ein Wert. Mit `aktion` tippbar und mit Chevron.
 */
@Composable
fun KartenZeile(
    titel: String,
    unterzeile: String? = null,
    zweite: String? = null,
    wert: String? = null,
    marke: Pair<String, Ton>? = null,
    aktionLabel: String? = null,
    aktion: (() -> Unit)? = null,
) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Groesse.zeile)
            .then(
                if (aktion != null) {
                    Modifier.clickable(role = Role.Button, onClickLabel = aktionLabel, onClick = aktion)
                } else {
                    Modifier.semantics(mergeDescendants = true) {}
                },
            )
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (!unterzeile.isNullOrEmpty()) Text(unterzeile, style = Entwurf.schrift(14.sp), color = f.ink2)
            if (!zweite.isNullOrEmpty()) Text(zweite, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
        if (wert != null) {
            Text(wert, style = Entwurf.schrift(15.sp, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"), color = f.ink, maxLines = 1)
        }
        marke?.let { Marke(it.first, it.second) }
        if (aktion != null) ZeilenPfeil()
    }
}

/** Text in einer Karte mit Rand (Satz, Hinweis, Knoepfe darunter). */
@Composable
fun KartenText(text: String, farbe: androidx.compose.ui.graphics.Color = TcmTheme.farben.ink) {
    Text(text, style = Entwurf.subheadline, color = farbe, modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp))
}

/**
 * Ob eine Seite ihr Blatt zeigen darf. Hat sie nach dem Laden keinen Stand
 * mehr (SeitenModell.ohneStand, abgelehnt mit 42501), ist das Blatt zu, und
 * `vergessen` setzt zurueck, welches offen war: Sonst ginge es nach "Noch
 * einmal" von selbst wieder auf. Die Ablehnung steht als FehlerKarte auf der
 * Seite.
 */
@Composable
internal fun blattErlaubt(m: SeitenModell<*>, vergessen: () -> Unit): Boolean {
    val ohne = m.ohneStand
    val zuruecksetzen by rememberUpdatedState(vergessen)
    LaunchedEffect(ohne) { if (ohne) zuruecksetzen() }
    return !ohne
}

/**
 * Das Blatt als Bottom Sheet, ganz aufgezogen. Mit Eingaben (oder waehrend
 * des Speicherns) springt es beim Wischen zurueck; die Zurueck-Taste faengt
 * FormBlatt mit `schutz` ab. `inhalt` bekommt den Schutz und das Schliessen.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun VerwaltungFormFenster(schliessen: () -> Unit, inhalt: @Composable (schutz: (Boolean) -> Unit, zu: () -> Unit) -> Unit) {
    val f = TcmTheme.farben
    var sperre by remember { mutableStateOf(false) }
    val sperrt by rememberUpdatedState(sperre)
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden || !sperrt })
    val scope = rememberCoroutineScope()
    // Erst zuschieben, dann entfernen - sonst springt das Blatt weg.
    val zu: () -> Unit = {
        sperre = false
        scope.launch { zustand.hide() }.invokeOnCompletion { schliessen() }
    }
    ModalBottomSheet(
        onDismissRequest = schliessen,
        sheetState = zustand,
        containerColor = f.bg,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
        dragHandle = { BottomSheetDefaults.DragHandle(color = f.line2) },
    ) {
        inhalt({ sperre = it }, zu)
    }
}
