/*
 * Ideen & Fehler (TCM-103): das Blatt zum Einreichen
 *
 * Aufbau wie das Blatt zum Anmelden fuer eine Veranstaltung
 * (AnmeldeBlattInhalt, docs/verein-anmeldeblatt-hell.png): blauer Kicker,
 * grosser Titel, rundes ✕, Felder als graue Kaesten, unten fest der grosse
 * Knopf. Oben das Segment "Idee | Fehler"; Titel und Knopf folgen ihm
 * ("Idee vorschlagen"/"Idee senden", "Fehler melden"/"Fehler senden").
 *
 * Die App prueft nur, dass der Titel nicht leer ist. Lehnt die Datenbank ab
 * (zu kurz, zu lang, 5 Meldungen in 24 Stunden …), bleibt das Blatt offen und
 * zeigt ihren Satz. Klappt es, schliesst das Blatt und `fertig` meldet die Art;
 * die Bestaetigung zeigt der Bildschirm darunter.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Warning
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import kotlinx.coroutines.launch

/** Was das Blatt zum Senden aufruft: Art, Titel, Beschreibung (leer heisst keine). */
typealias Einreichen = suspend (RueckmeldungsArt, String, String?) -> Schreibergebnis<String>

/**
 * Das Blatt als ModalBottomSheet. Mit Eingaben und waehrend des Sendens
 * springt es beim Wischen zurueck; die Zurueck-Taste zeigt mit Eingaben die
 * Rueckfrage wie das ✕ und tut waehrend des Sendens nichts.
 * Material 3 (1.4) fragt bei der Zurueck-Taste `confirmValueChange` nicht;
 * die faengt deshalb der BackHandler in [EinreichenBlattInhalt] ab.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EinreichenBlatt(
    art: RueckmeldungsArt,
    senden: Einreichen,
    fertig: (RueckmeldungsArt) -> Unit,
    schliessen: () -> Unit,
) {
    val f = TcmTheme.farben
    var sperre by remember { mutableStateOf(false) }
    val sperrt by rememberUpdatedState(sperre)
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden || !sperrt })
    ModalBottomSheet(
        onDismissRequest = schliessen,
        sheetState = zustand,
        containerColor = f.bg,
        contentColor = f.ink,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
    ) {
        EinreichenBlattInhalt(art, senden, fertig, schliessen, gesperrt = { sperre = it })
    }
}

/** Der Inhalt des Blatts, ohne das Blatt selbst - so zeichnen ihn auch die Bildschirmfotos. */
@Composable
fun EinreichenBlattInhalt(
    start: RueckmeldungsArt,
    senden: Einreichen,
    fertig: (RueckmeldungsArt) -> Unit,
    schliessen: () -> Unit,
    gesperrt: (Boolean) -> Unit = {},
) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    var art by rememberSaveable { mutableStateOf(start) }
    var titel by rememberSaveable { mutableStateOf("") }
    var beschreibung by rememberSaveable { mutableStateOf("") }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    var verwerfen by remember { mutableStateOf(false) }
    val geaendert = titel.isNotEmpty() || beschreibung.isNotEmpty()
    // Mit Eingaben schliesst Wischen das Blatt nicht; erst die Rueckfrage.
    LaunchedEffect(geaendert, laeuft) { gesperrt(geaendert || laeuft) }
    // Dasselbe fuer die Zurueck-Taste: mit Eingaben die Rueckfrage, beim Senden nichts.
    BackHandler(enabled = geaendert || laeuft) { if (!laeuft) verwerfen = true }

    Column(Modifier.fillMaxWidth().imePadding()) {
        Column(
            Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(top = 12.dp, bottom = 20.dp),
        ) {
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("NEU", style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.blueInk)
                    Text(
                        IdeenLogik.blattTitel(art),
                        style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).mitTrennung(),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                }
                RunderKnopf(Icons.Filled.Close, "Schließen", groesse = 36.dp, farbe = f.ink2) {
                    // Waehrend des Sendens nicht: Schliessen braeche die Anfrage ab, ohne Bestaetigung.
                    when {
                        laeuft -> Unit
                        geaendert -> verwerfen = true
                        else -> schliessen()
                    }
                }
            }
            Spacer(Modifier.height(20.dp))
            ReiterWahl(RueckmeldungsArt.entries.map { it to it.label }, art, beschriftung = "Art") {
                art = it
                fehler = null
            }
            Spacer(Modifier.height(16.dp))

            fehler?.let {
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(f.red.copy(alpha = 0.1f), RoundedCornerShape(16.dp))
                        .padding(14.dp)
                        .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Assertive },
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
                    Text(it, style = Entwurf.subheadline, color = f.redInk)
                }
                Spacer(Modifier.height(12.dp))
            }

            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Kasten("Titel", titel, IdeenLogik.platzhalterTitel(art), einzeilig = true) {
                    titel = it
                    fehler = null
                }
                Kasten("Beschreibung (freiwillig)", beschreibung, IdeenLogik.platzhalterBeschreibung(art), einzeilig = false, hoehe = 118.dp, vorlesen = "Beschreibung") {
                    beschreibung = it
                    fehler = null
                }
            }
            Text(
                IdeenLogik.HINWEIS,
                style = Entwurf.footnote,
                color = f.ink2,
                modifier = Modifier.padding(top = 12.dp, start = 2.dp, end = 2.dp),
            )
        }
        Column(Modifier.fillMaxWidth()) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(f.line))
            GrossKnopf(
                IdeenLogik.knopf(art),
                Modifier.navigationBarsPadding().padding(horizontal = 20.dp).padding(top = 12.dp, bottom = 8.dp),
                laeuft = laeuft,
                gesperrt = !IdeenLogik.kannSenden(titel),
            ) {
                if (laeuft || !IdeenLogik.kannSenden(titel)) return@GrossKnopf
                laeuft = true
                fehler = null
                val gesendet = art
                scope.launch {
                    val r = senden(gesendet, titel.trim(), beschreibung.trim().ifEmpty { null })
                    laeuft = false
                    when (r) {
                        is Schreibergebnis.Ok -> {
                            fertig(gesendet)
                            schliessen()
                        }
                        is Schreibergebnis.Fehler -> fehler = r.meldung
                    }
                }
            }
        }
    }

    if (verwerfen) {
        Rueckfrage(
            titel = "Eingaben verwerfen?",
            aktion = "Verwerfen",
            abbrechenText = "Weiter bearbeiten",
            abbrechen = { verwerfen = false },
            bestaetigen = {
                verwerfen = false
                schliessen()
            },
        )
    }
}

/**
 * Ein Feld als grauer Kasten: das Etikett klein oben, darunter der Platzhalter
 * oder der Text. [vorlesen] ist der Name fuer den Vorleser (ohne "(freiwillig)",
 * wie "Bemerkung" im Anmeldeblatt).
 */
@Composable
private fun Kasten(
    etikett: String,
    wert: String,
    platzhalter: String,
    einzeilig: Boolean,
    hoehe: Dp = 56.dp,
    vorlesen: String = etikett,
    aendern: (String) -> Unit,
) {
    val f = TcmTheme.farben
    BasicTextField(
        value = wert,
        onValueChange = aendern,
        singleLine = einzeilig,
        minLines = if (einzeilig) 1 else 3,
        textStyle = Entwurf.body.copy(color = f.ink),
        cursorBrush = SolidColor(f.blue),
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = hoehe)
            .background(f.chip, RoundedCornerShape(16.dp))
            .semantics { contentDescription = vorlesen },
        decorationBox = { feld ->
            Column(Modifier.padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(etikett, style = Entwurf.caption, color = f.ink2)
                Box {
                    if (wert.isEmpty()) Text(platzhalter, style = Entwurf.body, color = f.muted)
                    feld()
                }
            }
        },
    )
}
