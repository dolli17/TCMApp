/*
 * Formularzeilen im iOS-Stil (docs/design/ios-stil.md, Abschnitt 2)
 *
 * Nachbauten von FormFeld, AnmeldeFeld, DatePicker (kompakt), Picker(.menu),
 * Toggle und der Suchzeile der iOS-App. Jede Zeile steht in einer [Gruppe];
 * `erste` laesst die Trennlinie darueber weg, wie bei [GruppenZeile].
 * Ein Feldfehler steht als roter Fusstext in der Zeile, ohne roten Rand.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.foundation.border
import androidx.compose.ui.semantics.role
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
import android.content.res.Configuration
import java.time.LocalDate
import java.util.Locale

/** Mindestbreite des Etiketts links in einer Feldzeile (96 wie in iOS). */
private val EtikettBreite = 96.dp

/** Das Geruest jeder Formularzeile: Trennlinie, Innenabstand, darunter optional der Feldfehler. */
@Composable
private fun FormZeile(
    erste: Boolean,
    fehler: String?,
    modifier: Modifier = Modifier,
    /** Macht die ganze Zeile antippbar (Datum, Uhrzeit), nicht nur die Kapsel. */
    oeffnen: (() -> Unit)? = null,
    gesperrt: Boolean = false,
    inhalt: @Composable () -> Unit,
) {
    Column(modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner()
        Column(
            Modifier
                .fillMaxWidth()
                .then(
                    if (oeffnen != null) {
                        Modifier.clickable(enabled = !gesperrt, role = Role.Button, onClickLabel = "Auswahl öffnen", onClick = oeffnen)
                    } else {
                        Modifier
                    },
                )
                .heightIn(min = Groesse.zeile)
                .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        ) {
            inhalt()
            if (fehler != null) FeldFehler(fehler)
        }
    }
}

/** Ein Feldfehler: roter Fusstext (footnote, redInk) unter der Eingabe. Kein roter Rand. */
@Composable
fun FeldFehler(text: String, modifier: Modifier = Modifier) {
    Text(text, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = TcmTheme.farben.redInk, modifier = modifier)
}

/** Das Etikett links in einer Zeile. TalkBack liest den Namen am Feld, nicht hier noch einmal. */
@Composable
private fun Etikett(text: String, gesperrt: Boolean = false, modifier: Modifier = Modifier) {
    Text(
        text,
        style = TcmSchrift.rolle(Schrift.Rolle.zeile),
        color = if (gesperrt) TcmTheme.farben.muted else TcmTheme.farben.ink,
        modifier = modifier.widthIn(min = EtikettBreite).clearAndSetSemantics {},
    )
}

/**
 * Etikett links, Inhalt rechts. Bei grosser Schrift steht das Etikett ueber dem
 * Inhalt, wie FormFeld in iOS ab .xxLarge.
 */
@Composable
private fun EtikettUndInhalt(etikett: String, gesperrt: Boolean = false, inhalt: @Composable (Modifier) -> Unit) {
    if (grosseSchrift(1.3f)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Etikett(etikett, gesperrt)
            inhalt(Modifier.fillMaxWidth())
        }
    } else {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Etikett(etikett, gesperrt)
            inhalt(Modifier.weight(1f))
        }
    }
}

/**
 * Feldzeile wie FormFeld in iOS: Etikett links, die Eingabe rechts ohne eigene
 * Flaeche und ohne Rand, Platzhalter in muted. `mehrzeilig` waechst mit dem Text.
 * `inhaltsTyp` sagt dem Autofill-Dienst, was hier hingehoert.
 */
@Composable
fun FeldZeile(
    label: String,
    wert: String,
    aendern: (String) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    platzhalter: String? = null,
    fehler: String? = null,
    inhaltsTyp: ContentType? = null,
    tastatur: KeyboardType = KeyboardType.Text,
    gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    mehrzeilig: Boolean = false,
    gesperrt: Boolean = false,
    /** Was TalkBack als Namen des Felds liest, wenn er vom Etikett abweicht. */
    bedienName: String = label,
) {
    FormZeile(erste, fehler, modifier) {
        EtikettUndInhalt(label, gesperrt) { breite ->
            Eingabefeld(
                wert, aendern, breite,
                platzhalter = platzhalter ?: label,
                bedienName = bedienName,
                fehler = fehler,
                inhaltsTyp = inhaltsTyp,
                tastatur = tastatur,
                gross = gross,
                mehrzeilig = mehrzeilig,
                gesperrt = gesperrt,
            )
        }
    }
}

/** Mehrzeiliges Feld ohne Etikett (TextField axis: .vertical): nur Platzhalter, waechst mit dem Text. */
@Composable
fun TextZeile(
    platzhalter: String,
    wert: String,
    aendern: (String) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    bedienName: String = platzhalter,
    fehler: String? = null,
    mehrzeilig: Boolean = true,
    tastatur: KeyboardType = KeyboardType.Text,
    gesperrt: Boolean = false,
) {
    FormZeile(erste, fehler, modifier) {
        Eingabefeld(
            wert, aendern, Modifier.fillMaxWidth(),
            platzhalter = platzhalter,
            bedienName = bedienName,
            fehler = fehler,
            tastatur = tastatur,
            mehrzeilig = mehrzeilig,
            gesperrt = gesperrt,
        )
    }
}

/** Das reine Textfeld einer Zeile: Systemschrift 17 in ink, Platzhalter in muted, Cursor in blue. */
@Composable
private fun Eingabefeld(
    wert: String,
    aendern: (String) -> Unit,
    modifier: Modifier,
    platzhalter: String,
    bedienName: String,
    fehler: String? = null,
    inhaltsTyp: ContentType? = null,
    tastatur: KeyboardType = KeyboardType.Text,
    gross: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    mehrzeilig: Boolean = false,
    gesperrt: Boolean = false,
) {
    val f = TcmTheme.farben
    val stil = TcmSchrift.rolle(Schrift.Rolle.zeile)
    BasicTextField(
        value = wert,
        onValueChange = aendern,
        enabled = !gesperrt,
        singleLine = !mehrzeilig,
        minLines = 1,
        textStyle = stil.copy(color = if (gesperrt) f.muted else f.ink),
        cursorBrush = SolidColor(f.blue),
        keyboardOptions = KeyboardOptions(capitalization = gross, keyboardType = tastatur),
        modifier = modifier
            .heightIn(min = 24.dp)
            .semantics {
                contentDescription = bedienName
                if (inhaltsTyp != null) contentType = inhaltsTyp
                if (fehler != null) error(fehler)
            },
        decorationBox = { feld ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (wert.isEmpty()) Text(platzhalter, style = stil, color = f.muted, maxLines = if (mehrzeilig) 3 else 1)
                feld()
            }
        },
    )
}

/**
 * Suchfeld (.searchable in iOS): graue Flaeche surf2 ohne Rand, Lupe davor.
 * Mit `inGruppe` eine Zeile der Gruppe ohne eigene Flaeche (Suchzeile im Buchungsblatt).
 */
@Composable
fun SuchFeld(
    platzhalter: String,
    wert: String,
    aendern: (String) -> Unit,
    modifier: Modifier = Modifier,
    bedienName: String = platzhalter,
    inGruppe: Boolean = false,
    erste: Boolean = true,
    gesperrt: Boolean = false,
) {
    val f = TcmTheme.farben
    val zeile: @Composable (Modifier) -> Unit = { m ->
        Row(m, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.Search, contentDescription = null, tint = f.muted, modifier = Modifier.size(20.dp))
            Eingabefeld(wert, aendern, Modifier.weight(1f), platzhalter = platzhalter, bedienName = bedienName, gesperrt = gesperrt)
        }
    }
    if (inGruppe) {
        FormZeile(erste, null, modifier) { zeile(Modifier.fillMaxWidth()) }
    } else {
        zeile(
            modifier
                .fillMaxWidth()
                .heightIn(min = 40.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(f.surf2)
                .padding(horizontal = 10.dp, vertical = 8.dp),
        )
    }
}

// ---- Datum und Uhrzeit ----------------------------------------------------------

/** Was TalkBack an einer Datums- oder Zeitzeile liest: Name, Wert und ein Fehler. */
private fun Modifier.ansage(label: String, wert: String, fehler: String?): Modifier = semantics(mergeDescendants = true) {
    contentDescription = label
    stateDescription = wert
    if (fehler != null) error(fehler)
}

/** Die graue Kapsel rechts in einer Datums- oder Zeitzeile (DatePicker kompakt). */
@Composable
private fun WertKapsel(text: String, leer: Boolean, gesperrt: Boolean) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .heightIn(min = 34.dp)
            .clip(Kapsel)
            .background(f.surf2)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text,
            style = TcmSchrift.rolle(Schrift.Rolle.zeile).copy(fontFeatureSettings = "tnum"),
            color = if (gesperrt || leer) f.muted else f.ink,
            maxLines = 1,
        )
    }
}

/** Monate und Wochentage auf Deutsch, auch wenn das Telefon anders eingestellt ist. */
@Composable
private fun AufDeutsch(inhalt: @Composable () -> Unit) {
    val konfiguration = LocalConfiguration.current
    val deutsch = remember(konfiguration) { Configuration(konfiguration).apply { setLocale(Locale.GERMANY) } }
    CompositionLocalProvider(LocalConfiguration provides deutsch) { inhalt() }
}

/**
 * Datumszeile: Etikett links, rechts eine graue Kapsel mit dem Tag ("18.11.2026").
 * Antippen oeffnet den Kalender. Der Wert bleibt Text in deutscher Schreibweise.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DatumZeile(
    label: String,
    wert: String,
    setzen: (String) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    fehler: String? = null,
    leerText: String = "Datum wählen",
    /** Ohne Wert beginnt der Kalender an diesem Tag. */
    vorschlag: LocalDate? = null,
    von: LocalDate? = null,
    bis: LocalDate? = null,
    gesperrt: Boolean = false,
) {
    var offen by remember { mutableStateOf(false) }
    val tag = FormularLogik.datum(wert)
    val wertText = tag?.let(FormularLogik::datumText)
    FormZeile(erste, fehler, modifier.ansage(label, wertText ?: leerText, fehler), oeffnen = { offen = true }, gesperrt = gesperrt) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Etikett(label, gesperrt, Modifier.weight(1f))
            WertKapsel(text = wertText ?: leerText, leer = tag == null, gesperrt = gesperrt)
        }
    }
    if (offen) DatumDialog(label, tag, vorschlag, von, bis, setzen) { offen = false }
}

/** Zeitzeile: Etikett links, rechts eine graue Kapsel mit der Uhrzeit ("18:30"). Antippen oeffnet die Uhr. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ZeitZeile(
    label: String,
    wert: String,
    setzen: (String) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    fehler: String? = null,
    gesperrt: Boolean = false,
) {
    var offen by remember { mutableStateOf(false) }
    val zeit = FormularLogik.zeit(wert)
    val wertText = zeit?.let { FormularLogik.zeitText(it.first, it.second) }
    FormZeile(erste, fehler, modifier.ansage(label, wertText?.let { "$it Uhr" } ?: "keine Uhrzeit", fehler), oeffnen = { offen = true }, gesperrt = gesperrt) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Etikett(label, gesperrt, Modifier.weight(1f))
            WertKapsel(text = wertText ?: "Uhrzeit wählen", leer = zeit == null, gesperrt = gesperrt)
        }
    }
    if (offen) ZeitDialog(label, wert, setzen) { offen = false }
}

/** Der Kalender als Dialog; der Wert kommt deutsch geschrieben zurueck. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DatumDialog(
    label: String,
    tag: LocalDate?,
    vorschlag: LocalDate?,
    von: LocalDate?,
    bis: LocalDate?,
    setzen: (String) -> Unit,
    zu: () -> Unit,
) {
    val vonMillis = von?.let(FormularLogik::millis)
    val bisMillis = bis?.let(FormularLogik::millis)
    val zustand = rememberDatePickerState(
        initialSelectedDateMillis = (tag ?: vorschlag)?.let(FormularLogik::millis),
        yearRange = (von?.year ?: 1900)..(bis?.year ?: 2100),
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) =
                (vonMillis == null || utcTimeMillis >= vonMillis) && (bisMillis == null || utcTimeMillis <= bisMillis)
        },
    )
    DatePickerDialog(
        onDismissRequest = { zu() },
        confirmButton = {
            TextButton(onClick = {
                zustand.selectedDateMillis?.let { setzen(FormularLogik.datumText(FormularLogik.tag(it))) }
                zu()
            }) { Text("Übernehmen") }
        },
        dismissButton = { TextButton(onClick = { zu() }) { Text("Abbrechen") } },
    ) {
        AufDeutsch {
            DatePicker(
                state = zustand,
                title = { Text(label, Modifier.padding(start = 24.dp, top = 16.dp)) },
                dateFormatter = remember { DatePickerDefaults.dateFormatter(selectedDateSkeleton = "dd.MM.yyyy") },
            )
        }
    }
}

/** Die Uhr als Dialog, 24 Stunden. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ZeitDialog(label: String, wert: String, setzen: (String) -> Unit, zu: () -> Unit) {
    val zeit = FormularLogik.zeit(wert)
    val zustand = rememberTimePickerState(
        initialHour = (zeit?.first ?: 18) % 24,
        initialMinute = zeit?.second ?: 0,
        is24Hour = true,
    )
    AlertDialog(
        onDismissRequest = { zu() },
        confirmButton = {
            TextButton(onClick = {
                setzen(FormularLogik.gewaehlteZeit(wert, zustand.hour, zustand.minute))
                zu()
            }) { Text("Übernehmen") }
        },
        dismissButton = { TextButton(onClick = { zu() }) { Text("Abbrechen") } },
        title = { Text(label) },
        text = { AufDeutsch { TimePicker(state = zustand) } },
    )
}

/**
 * Graues Feld wie im Entwurf: klein das Etikett, darunter die Uhrzeit.
 * Antippen oeffnet die Uhr (ZeitFeld in iOS).
 */
@Composable
fun ZeitFeld(label: String, wert: String, setzen: (String) -> Unit, modifier: Modifier = Modifier) {
    var offen by remember { mutableStateOf(false) }
    val zeit = FormularLogik.zeit(wert)
    val text = zeit?.let { FormularLogik.zeitText(it.first, it.second) }
    GrauesFeld(label, text ?: "–", text?.let { "$it Uhr" } ?: "keine Uhrzeit", modifier) { offen = true }
    if (offen) ZeitDialog(label, wert, setzen) { offen = false }
}

/**
 * Feld mit dem Tag; `anzeige` schreibt ihn lang ("Freitag, 4. Dezember").
 * Antippen oeffnet den Kalender. Grau wie in der Verwaltung oder mit
 * `rahmen` weiss mit Linie wie die Formularfelder (Geburtsdatum).
 */
@Composable
fun DatumFeld(
    label: String,
    wert: String,
    setzen: (String) -> Unit,
    modifier: Modifier = Modifier,
    anzeige: (String) -> String = { it },
    rahmen: Boolean = false,
    fehler: String? = null,
    vorschlag: LocalDate? = null,
    von: LocalDate? = null,
    bis: LocalDate? = null,
) {
    var offen by remember { mutableStateOf(false) }
    val tag = FormularLogik.datum(wert)
    val text = if (tag != null) anzeige(FormularLogik.datumText(tag)) else "Datum wählen"
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        GrauesFeld(label, text, text, Modifier, rahmen = rahmen, leer = tag == null, fehler = fehler) { offen = true }
        if (fehler != null) Text(fehler, style = Entwurf.footnote, color = TcmTheme.farben.redInk)
    }
    if (offen) DatumDialog(label, tag, vorschlag, von, bis, setzen) { offen = false }
}

@Composable
private fun GrauesFeld(
    label: String,
    text: String,
    ansage: String,
    modifier: Modifier,
    rahmen: Boolean = false,
    leer: Boolean = false,
    fehler: String? = null,
    oeffnen: () -> Unit,
) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Column(
        modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clip(form)
            .background(if (rahmen) f.surf else f.chip)
            .then(if (rahmen) Modifier.border(1.dp, if (fehler != null) f.red else f.line2, form) else Modifier)
            .clickable(role = Role.Button, onClick = oeffnen)
            .clearAndSetSemantics {
                contentDescription = "$label, $ansage"
                role = Role.Button
                if (fehler != null) error(fehler)
            }
            .padding(horizontal = if (rahmen) 12.dp else 14.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
    ) {
        Text(label, style = Entwurf.caption, color = if (fehler != null) f.redInk else f.ink2)
        Text(text, style = Entwurf.body.copy(fontFeatureSettings = "tnum"), color = if (leer) f.muted else f.ink)
    }
}

// ---- Auswahl --------------------------------------------------------------------

/**
 * Auswahl als Menuezeile (Picker .menu in iOS): Etikett links, rechts der Wert in
 * muted und das Doppel-Chevron. Antippen oeffnet ein Menue. Fuer zwei bis drei
 * Werte lieber [Segment].
 */
@Composable
fun <W> AuswahlZeile(
    label: String,
    optionen: List<Pair<W, String>>,
    gewaehlt: W?,
    wahl: (W) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    fehler: String? = null,
    leerText: String = "Wählen",
    gesperrt: Boolean = false,
) {
    val f = TcmTheme.farben
    var offen by remember { mutableStateOf(false) }
    val wertText = optionen.firstOrNull { it.first == gewaehlt }?.second
    Column(modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner()
        Box {
            Column(
                Modifier
                    .fillMaxWidth()
                    .clickable(enabled = !gesperrt, role = Role.DropdownList, onClickLabel = "Auswahl öffnen") { offen = true }
                    .semantics {
                        contentDescription = label
                        stateDescription = wertText ?: leerText
                        if (fehler != null) error(fehler)
                    }
                    .heightIn(min = Groesse.zeile)
                    .padding(start = Abstand.gruppenRand, end = 12.dp, top = 10.dp, bottom = 10.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Etikett(label, gesperrt, Modifier.weight(1f))
                    Text(
                        wertText ?: leerText,
                        style = TcmSchrift.rolle(Schrift.Rolle.zeile),
                        color = f.muted,
                        maxLines = 1,
                        modifier = Modifier.clearAndSetSemantics {},
                    )
                    Icon(AuswahlSymbol, contentDescription = null, tint = f.muted, modifier = Modifier.size(18.dp))
                }
                if (fehler != null) FeldFehler(fehler)
            }
            DropdownMenu(
                expanded = offen,
                onDismissRequest = { offen = false },
                modifier = Modifier.background(f.surf),
            ) {
                for ((wert, text) in optionen) {
                    DropdownMenuItem(
                        text = { Text(text, style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink) },
                        trailingIcon = if (wert == gewaehlt) {
                            { Icon(Icons.Filled.Check, contentDescription = "gewählt", tint = f.blue) }
                        } else {
                            null
                        },
                        onClick = {
                            offen = false
                            wahl(wert)
                        },
                    )
                }
            }
        }
    }
}

/**
 * Einfach- oder Mehrfachauswahl in einer Liste: eine Zeile je Wert, die gewaehlten
 * mit blauem Haken rechts (wie in den iOS-Einstellungen). `aus` graut eine Zeile aus.
 */
@Composable
fun HakenZeile(
    titel: String,
    gewaehlt: Boolean,
    aktion: () -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    unterzeile: String? = null,
    mehrfach: Boolean = false,
    aus: Boolean = false,
) {
    val f = TcmTheme.farben
    Column(modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner()
        Row(
            Modifier
                .fillMaxWidth()
                .then(
                    if (mehrfach) {
                        // Mehrfachwahl: TalkBack sagt "aktiviert" wie bei einem Kaestchen.
                        Modifier.toggleable(value = gewaehlt, enabled = !aus, role = Role.Checkbox) { aktion() }
                    } else {
                        Modifier.selectable(selected = gewaehlt, enabled = !aus, role = Role.RadioButton, onClick = aktion)
                    },
                )
                .alpha(if (aus) 0.4f else 1f)
                .heightIn(min = Groesse.zeile)
                .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Abstand.m),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(titel, style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink)
                if (unterzeile != null) Text(unterzeile, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
            }
            Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) {
                if (gewaehlt) Icon(Icons.Filled.Check, contentDescription = null, tint = f.blue, modifier = Modifier.size(22.dp))
            }
        }
    }
}

// ---- Ja/Nein --------------------------------------------------------------------

/** Schalter wie Toggle in iOS: an in blue, aus neutral. */
@Composable
fun schalterFarben() = TcmTheme.farben.let { f ->
    SwitchDefaults.colors(
        checkedTrackColor = f.blue,
        checkedThumbColor = f.onBrand,
        checkedBorderColor = f.blue,
        uncheckedTrackColor = f.surf3,
        uncheckedThumbColor = f.surf,
        uncheckedBorderColor = f.surf3,
        disabledCheckedTrackColor = f.blue.copy(alpha = 0.4f),
        disabledCheckedThumbColor = f.onBrand,
        disabledCheckedBorderColor = f.blue.copy(alpha = 0.0f),
    )
}

/**
 * Schalterzeile (Toggle in einer Gruppe): Titel links, optional eine Erklaerung
 * darunter in muted, der Schalter rechts. Die ganze Zeile schaltet.
 */
@Composable
fun SchalterZeile(
    titel: String,
    an: Boolean,
    umschalten: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    erste: Boolean = false,
    beschreibung: String? = null,
    gesperrt: Boolean = false,
    laeuft: Boolean = false,
    symbol: ImageVector? = null,
) {
    val f = TcmTheme.farben
    Column(modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner(if (symbol != null) Abstand.gruppenRand + 29.dp + Abstand.m else Abstand.gruppenRand)
        Row(
            Modifier
                .fillMaxWidth()
                .toggleable(value = an, enabled = !gesperrt && !laeuft, role = Role.Switch, onValueChange = umschalten)
                .heightIn(min = Groesse.zeile)
                .padding(horizontal = Abstand.gruppenRand, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Abstand.m),
        ) {
            if (symbol != null) IconKachel(symbol)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(titel, style = TcmSchrift.rolle(Schrift.Rolle.zeile), color = f.ink)
                if (!beschreibung.isNullOrEmpty()) {
                    Text(
                        beschreibung,
                        style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(lineHeight = 18.sp),
                        color = f.muted,
                    )
                }
            }
            Switch(
                checked = an,
                // Das Tippen nimmt die ganze Zeile (toggleable).
                onCheckedChange = null,
                enabled = !gesperrt && !laeuft,
                colors = schalterFarben(),
                modifier = Modifier.alpha(if (laeuft) 0.6f else 1f),
            )
        }
    }
}

// ---- Symbole --------------------------------------------------------------------

/** Das Doppel-Chevron einer Menuezeile (chevron.up.chevron.down) - im Grundsatz der Symbole fehlt es. */
val AuswahlSymbol: ImageVector by lazy {
    ImageVector.Builder("Auswahl", 24.dp, 24.dp, 24f, 24f)
        .path(stroke = SolidColor(Color.Black), strokeLineWidth = 2f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round) {
            moveTo(8f, 9f); lineTo(12f, 5f); lineTo(16f, 9f)
            moveTo(8f, 15f); lineTo(12f, 19f); lineTo(16f, 15f)
        }.build()
}

/** Ein Auge (eye) zum Anzeigen des Passworts - im Grundsatz der Symbole fehlt es. */
val AugeSymbol: ImageVector by lazy {
    ImageVector.Builder("Auge", 24.dp, 24.dp, 24f, 24f)
        .path(stroke = SolidColor(Color.Black), strokeLineWidth = 1.8f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round) {
            moveTo(2f, 12f); curveTo(4.5f, 7f, 8f, 5f, 12f, 5f); curveTo(16f, 5f, 19.5f, 7f, 22f, 12f)
            curveTo(19.5f, 17f, 16f, 19f, 12f, 19f); curveTo(8f, 19f, 4.5f, 17f, 2f, 12f); close()
            moveTo(12f, 9f); arcToRelative(3f, 3f, 0f, true, true, 0f, 6f); arcToRelative(3f, 3f, 0f, true, true, 0f, -6f); close()
        }.build()
}

/** Ein durchgestrichenes Auge (eye.slash): das Passwort ist sichtbar, Tippen verbirgt es. */
val AugeZuSymbol: ImageVector by lazy {
    ImageVector.Builder("AugeZu", 24.dp, 24.dp, 24f, 24f)
        .path(stroke = SolidColor(Color.Black), strokeLineWidth = 1.8f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round) {
            moveTo(2f, 12f); curveTo(4.5f, 7f, 8f, 5f, 12f, 5f); curveTo(16f, 5f, 19.5f, 7f, 22f, 12f)
            curveTo(19.5f, 17f, 16f, 19f, 12f, 19f); curveTo(8f, 19f, 4.5f, 17f, 2f, 12f); close()
            moveTo(12f, 9f); arcToRelative(3f, 3f, 0f, true, true, 0f, 6f); arcToRelative(3f, 3f, 0f, true, true, 0f, -6f); close()
            moveTo(4f, 3f); lineTo(20f, 21f)
        }.build()
}
