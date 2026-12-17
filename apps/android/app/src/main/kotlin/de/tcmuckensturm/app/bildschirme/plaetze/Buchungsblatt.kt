/*
 * Das Buchungsblatt (apps/mobile/src/components/BuchungsFenster.tsx)
 *
 * Wie Buchungsblatt.swift der iOS-App, als Bottom Sheet: dasselbe Blatt fuer
 * Buchen, Bearbeiten, Mitspielen, Stornieren und - abgesetzt unten - fuer
 * Sperren und Umsetzen mit Platzrechten. Nur Darstellung: ob gebucht werden
 * darf, entscheidet create_booking; die Startzeiten, die hier waehlbar sind,
 * kommen aus canStartAt, die Knoepfe aus bookingActions. Texte wortgleich mit
 * der Expo-App.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.NamensKreis
import de.tcmuckensturm.app.bildschirme.KreisArt
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Switch
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.filled.Search
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Hauptknopf
import de.tcmuckensturm.app.bildschirme.AuswahlZeile
import de.tcmuckensturm.app.bildschirme.FeldZeile
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.Leise
import de.tcmuckensturm.app.bildschirme.MarkeKlein
import de.tcmuckensturm.app.bildschirme.NebeneinanderOderUntereinander
import de.tcmuckensturm.app.bildschirme.Zweitknopf
import de.tcmuckensturm.app.daten.Initialen
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.name
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.daten.info
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/**
 * Gaeste haben keinen Namen - es geht um die Gebuehr und den belegten Platz.
 * Die Datenbank verlangt einen nicht leeren guest_name, also traegt jeder
 * Gastplatz genau dieses Wort.
 */
private const val GAST = "Gast"

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Buchungsblatt(m: PlaetzeModell, fenster: Fenster) {
    val f = TcmTheme.farben
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    val schliessen: () -> Unit = {
        scope.launch { zustand.hide() }.invokeOnCompletion { m.schliesseFenster() }
    }
    ModalBottomSheet(
        onDismissRequest = m::schliesseFenster,
        sheetState = zustand,
        containerColor = f.surf,
        contentColor = f.ink,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
    ) {
        key(fenster) { BuchungsblattInhalt(m, fenster, schliessen) }
    }
}

/** Der Inhalt des Blatts, ohne das Blatt selbst - so zeichnen ihn auch die Bildschirmfotos. */
@Composable
fun BuchungsblattInhalt(m: PlaetzeModell, fenster: Fenster, schliessen: () -> Unit) {
    val kicker = "${fenster.platzName} · ${PlaetzeLogik.tagText(fenster.tag)}"
    Column(Modifier.fillMaxWidth().imePadding().navigationBarsPadding()) {
        when (fenster) {
            is Fenster.Buchen -> BuchenInhalt(m, fenster, kicker, schliessen)
            is Fenster.Bestehend -> VerwaltenInhalt(m, fenster.belegung, fenster.tag, kicker, schliessen)
        }
    }
}

private val BlattRand = 24.dp

/**
 * Der Aufbau jedes Blatts (docs/design/stitch, "blatt-*"): oben rollt der
 * Inhalt, unten steht - durch eine Linie abgesetzt - der Fuss mit der einen
 * Hauptaktion und der Fussnote.
 */
@Composable
private fun ColumnScope.Geruest(fuss: (@Composable ColumnScope.() -> Unit)? = null, inhalt: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier
            .weight(1f, fill = false)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = BlattRand)
            .padding(top = 4.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
        content = inhalt,
    )
    if (fuss != null) {
        Trenner()
        Column(
            Modifier.padding(horizontal = BlattRand).padding(top = 16.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            content = fuss,
        )
    }
}

@Composable
private fun Trenner() {
    Box(Modifier.fillMaxWidth().height(1.dp).background(TcmTheme.farben.line))
}

// ---- Kopf ---------------------------------------------------------------------------------

/**
 * Gross der Titel - die Uhrzeit, bei Umsetzen und Sperrung ein Wort -, daneben
 * die Marke ("Dein Spiel" gelb, "sucht 1" hellblau), darunter Platz und Tag,
 * rechts der runde Schliessen-Knopf.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlatzBlattKopf(
    kicker: String,
    titel: String,
    schliessen: () -> Unit,
    marke: (@Composable () -> Unit)? = null,
) {
    val f = TcmTheme.farben
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    titel,
                    style = TcmSchrift.display(Schrift.gewichtFett, 34.sp, (-0.8).sp).copy(fontFeatureSettings = "tnum"),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                marke?.invoke()
            }
            Text(kicker, style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp), color = f.muted)
        }
        Rundknopf("Schließen", groesse = 44.dp, aktion = schliessen) {
            Icon(Icons.Filled.Close, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
        }
    }
}

/** Ein Hinweis vor dem Bestaetigen: was im Weg liegt. Rot, weil gleich etwas verdraengt wird. */
@Composable
fun Warnkasten(text: String) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(20.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .background(f.red.copy(alpha = if (TcmTheme.dunkel) 0.16f else 0.07f), form)
            .border(1.dp, f.red.copy(alpha = 0.35f), form)
            .padding(horizontal = 16.dp, vertical = 14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(Icons.Outlined.Info, contentDescription = null, tint = f.redInk, modifier = Modifier.size(20.dp))
        Text(text, style = TcmSchrift.text(Schrift.gewichtMittel, 14.5.sp), color = f.redInk)
    }
}

// ---- Wer spielt mit? ------------------------------------------------------------------------

/** Der erste Chip: der Bucher (oder du). */
private data class Kopfchip(val kuerzel: String, val name: String, val gelb: Boolean)

/**
 * Mitspieler durch Tippen finden - rund 300 Mitglieder sind als Auswahlliste
 * am Telefon unbenutzbar. Das Suchfeld steht immer da; Gaeste kommen ueber
 * einen eigenen Verweis: sie kosten Geld, und das soll eine bewusste
 * Handlung sein.
 *
 * @param umfang wie viele mitspielen, aus der Buchungsart: "1 weitere Person"
 * @param zeilen beim bestehenden Spiel je Person eine Zeile, beim Buchen Chips
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Mitspieler(
    kopf: Kopfchip,
    verzeichnis: List<Mitglied>,
    mitglieder: List<String>,
    gaeste: List<String>,
    maxWeitere: Int,
    umfang: String,
    gastgebuehrCents: Int,
    zeilen: Boolean,
    /** Zaehlt hoch, wenn der gesperrte Buchen-Knopf zur Suche schickt. */
    fokusAnfrage: Int = 0,
    /** Beim Buchen wie im Entwurf: alle Plaetze als Kreise nebeneinander, freie gestrichelt mit +. */
    kreise: Boolean = false,
    aendern: (mitglieder: List<String>, gaeste: List<String>) -> Unit,
) {
    val f = TcmTheme.farben
    var suche by remember { mutableStateOf("") }
    val fokus = remember { FocusRequester() }
    val voll = mitglieder.size + gaeste.size >= maxWeitere
    val frei = maxOf(maxWeitere - mitglieder.size - gaeste.size, 0)

    Column {
        if (kreise) {
            AbschnittKopf(
                "Spieler",
                zusatz = when (frei) {
                    0 -> null
                    1 -> "noch 1 frei"
                    else -> "noch $frei frei"
                },
                zusatzRechts = true,
                modifier = Modifier.padding(bottom = 12.dp),
            )
            Row(
                Modifier.randlos(BlattRand).horizontalScroll(rememberScrollState()).padding(horizontal = BlattRand, vertical = 2.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                // Gelb wie "Du"; bucht man fuer ein Kind, mit seinen Initialen.
                SpielerKreis(KreisArt.DU, if (kopf.name == "Du") "" else kopf.kuerzel, name = "bucht")
                for (id in mitglieder) {
                    val mg = verzeichnis.firstOrNull { it.id == id } ?: continue
                    SpielerKreis(
                        KreisArt.ANDERE, Initialen.von(mg.vorname, mg.nachname), mg.vorname ?: mg.name,
                        label = "${mg.name} entfernen",
                    ) { aendern(mitglieder - id, gaeste) }
                }
                gaeste.forEachIndexed { i, _ ->
                    SpielerKreis(KreisArt.ANDERE, "G", "Gast", label = "Gast ${i + 1} entfernen") {
                        aendern(mitglieder, gaeste.filterIndexed { j, _ -> j != i })
                    }
                }
                repeat(frei) {
                    SpielerKreis(KreisArt.FREI, name = "frei", label = "Freier Platz, Mitspieler suchen") {
                        runCatching { fokus.requestFocus() }
                    }
                }
            }
        } else {
            AbschnittKopf("Spieler", zusatz = umfang.ifEmpty { null }, zusatzRechts = true, modifier = Modifier.padding(bottom = 8.dp))
        }
        if (kreise) {
            // Die Kreise oben zeigen schon alle.
        } else if (zeilen) {
            Column {
                Spielerzeile(kopf.kuerzel, kopf.name, du = kopf.gelb)
                for (id in mitglieder) {
                    val mg = verzeichnis.firstOrNull { it.id == id } ?: continue
                    Spielerzeile(
                        Initialen.von(mg.vorname, mg.nachname), mg.name,
                        weg = { aendern(mitglieder - id, gaeste) }, wegLabel = "${mg.name} entfernen",
                    )
                }
                gaeste.forEachIndexed { i, g ->
                    Spielerzeile(
                        "G", g, gast = true,
                        weg = { aendern(mitglieder, gaeste.filterIndexed { j, _ -> j != i }) }, wegLabel = "Gast ${i + 1} entfernen",
                    )
                }
            }
        } else {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip(kopf.kuerzel, kopf.name, gelb = kopf.gelb)
                for (id in mitglieder) {
                    val mg = verzeichnis.firstOrNull { it.id == id } ?: continue
                    Chip(
                        Initialen.von(mg.vorname, mg.nachname), mg.name,
                        weg = { aendern(mitglieder - id, gaeste) }, wegLabel = "${mg.name} entfernen",
                    )
                }
                gaeste.forEachIndexed { i, g ->
                    Chip(
                        "G", g, istGast = true,
                        weg = { aendern(mitglieder, gaeste.filterIndexed { j, _ -> j != i }) }, wegLabel = "Gast ${i + 1} entfernen",
                    )
                }
            }
        }

        if (voll) {
            Leise("Für diese Spielform sind alle Plätze besetzt.", Modifier.padding(top = 10.dp))
        } else {
            if (kreise) {
                GrauesSuchfeld(suche, { suche = it }, Modifier.padding(top = 14.dp).focusRequester(fokus))
            } else {
                SuchFeld(
                    "Namen tippen …", suche, { suche = it },
                    Modifier.padding(top = 10.dp).focusRequester(fokus),
                    bedienName = "Mitspieler suchen",
                )
            }
            LaunchedEffect(fokusAnfrage) { if (fokusAnfrage > 0) runCatching { fokus.requestFocus() } }
            if (suche.isNotBlank()) {
                val treffer = PlaetzeLogik.treffer(suche, verzeichnis, mitglieder)
                Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (treffer.isEmpty()) {
                        Leise("Niemand gefunden.")
                    } else {
                        for (t in treffer) {
                            Box(
                                Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 48.dp)
                                    .clip(RoundedCornerShape(Radius.feld))
                                    .background(f.surf2)
                                    .clickable(role = Role.Button) {
                                        aendern(mitglieder + t.id, gaeste)
                                        suche = ""
                                    }
                                    .padding(horizontal = 20.dp),
                                contentAlignment = Alignment.CenterStart,
                            ) {
                                Text(
                                    "${t.nachname ?: ""}, ${t.vorname ?: ""}",
                                    style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp),
                                    color = f.ink,
                                )
                            }
                        }
                    }
                }
            }
            // Der Gast als Verweis unter dem Suchfeld.
            Row(
                Modifier
                    .padding(top = 4.dp)
                    .heightIn(min = 44.dp)
                    .clip(Kapsel)
                    .clickable(role = Role.Button) { aendern(mitglieder, gaeste + GAST) }
                    .semantics {
                        contentDescription = if (gastgebuehrCents > 0) {
                            "Gast hinzufügen, ${Geld.formatCents(gastgebuehrCents)}"
                        } else {
                            "Gast hinzufügen"
                        }
                    }
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(Icons.Filled.Add, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(18.dp))
                if (kreise) {
                    Text(PlaetzeLogik.gastMitbringen(gastgebuehrCents), style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.blueInk)
                } else {
                    Text(PlaetzeLogik.gastText(gastgebuehrCents), style = TcmSchrift.display(Schrift.gewichtHalbfett, 15.sp), color = f.blueInk)
                }
            }
        }

        if (gaeste.isNotEmpty() && gastgebuehrCents > 0) {
            Leise(PlaetzeLogik.gastHinweis(gastgebuehrCents), Modifier.padding(top = 6.dp))
        }
    }
}

/** Eine Person als Zeile wie im Entwurf: Namenskreis (du gelb), Name, rechts das X zum Entfernen; Linie darunter. */
@Composable
private fun Spielerzeile(
    kuerzel: String,
    name: String,
    du: Boolean = false,
    gast: Boolean = false,
    weg: (() -> Unit)? = null,
    wegLabel: String? = null,
) {
    val f = TcmTheme.farben
    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .padding(end = if (weg == null) 0.dp else 0.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            NamensKreis(if (du && name == "Du") "" else kuerzel.ifEmpty { "?" }, if (du) KreisArt.DU else KreisArt.ANDERE, groesse = 38.dp)
            Text(
                name,
                style = Entwurf.body,
                color = if (gast) f.ink2 else f.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (du) Text("hat gebucht", style = Entwurf.subheadline, color = f.ink2)
            if (weg != null) {
                Box(
                    Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .clickable(role = Role.Button, onClick = weg)
                        .semantics { contentDescription = wegLabel ?: "Entfernen" },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Filled.Close, contentDescription = null, tint = f.muted, modifier = Modifier.size(18.dp))
                }
            }
        }
        Box(Modifier.fillMaxWidth().padding(start = 50.dp).height(1.dp).background(f.line))
    }
}

/** Ein freier Platz im offenen Spiel: gestrichelt, "frei". */
@Composable
private fun FreiZeile() {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 60.dp)
            .gestrichelt(f.line2, 20.dp)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(40.dp).gestrichelt(f.line2, 20.dp), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Person, contentDescription = null, tint = f.muted, modifier = Modifier.size(18.dp))
        }
        Text("frei", style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp).copy(fontStyle = FontStyle.Italic), color = f.muted)
    }
}

// ---- Buchen -------------------------------------------------------------------------------

@Composable
private fun ColumnScope.BuchenInhalt(m: PlaetzeModell, b: Fenster.Buchen, kicker: String, schliessen: () -> Unit) {
    var start by remember { mutableIntStateOf(if (b.start in b.startzeiten) b.start else (b.startzeiten.firstOrNull() ?: b.stunde)) }
    var art by remember { mutableStateOf(m.arten.firstOrNull()?.schluessel ?: "einzel") }
    var mitglieder by remember { mutableStateOf(listOf<String>()) }
    var gaeste by remember { mutableStateOf(listOf<String>()) }
    var sucht by remember { mutableStateOf(false) }
    var filter by remember { mutableStateOf(Suchfilter.OFFEN) }
    var fokusAnfrage by remember { mutableIntStateOf(0) }
    var sperrOffen by remember { mutableStateOf(false) }
    // "Buchen fuer": vorbelegt mit der eigenen Person (buchbarePersonen beginnt mit ihr).
    var fuer by remember { mutableStateOf(m.personen.firstOrNull()?.id) }

    if (sperrOffen) {
        SperrAnsicht(m, b.platzId, b.platzName, b.tag, b.stunde, kicker, schliessen) { sperrOffen = false }
        return
    }

    val gewaehlt = m.arten.firstOrNull { it.schluessel == art }
    val info = gewaehlt?.info
    val dauer = gewaehlt?.dauerMinuten ?: 60
    val maxWeitere = maxOf((gewaehlt?.maxSpieler ?: 2) - 1, 0)
    val nochPlatz = mitglieder.size + gaeste.size < maxWeitere
    val hinweis = PlaetzeLogik.buchenHinweis(info, mitglieder.size, gaeste.size, sucht)
    val haelften = (b.stunde until b.stunde + m.anzeige step maxOf(m.raster, 1)).toList()
    // Der Kopfchip zeigt, fuer wen gebucht wird: die Person unter "Buchen fuer".
    val fuerPerson = m.personen.firstOrNull { it.id == fuer }
    val fuerSelbst = fuerPerson == null || fuerPerson.id == m.meineId
    val ich = if (fuerSelbst) {
        m.ich?.let { i -> i.personen.firstOrNull { it.id == m.meineId }?.let { MeinName(it.vorname, it.nachname) } ?: i.name }
    } else {
        MeinName(fuerPerson!!.vorname, fuerPerson.nachname)
    }
    val fuerName = if (fuerSelbst) null else fuerPerson?.vorname

    val frei = maxWeitere - mitglieder.size - gaeste.size
    Geruest(
        fuss = {
            FehlerText(m.fensterFehler)
            if (hinweis != null && !m.laeuft) Besetzungshinweis(hinweis)
            // Die eine Hauptaktion fest unten: "Platz 5 buchen", darunter die Regel zum Stornieren.
            GrossKnopf(
                if (m.laeuft) "Wird gebucht …" else PlaetzeLogik.buchenKnopf(b.platzName, sucht, frei, fuerName),
                laeuft = m.laeuft,
                gesperrt = hinweis != null,
                beschreibung = if (m.laeuft) null else PlaetzeLogik.buchenKnopf(b.platzName, false, 0, fuerName) + (hinweis?.let { ". $it" } ?: ""),
                beiGesperrt = if (maxWeitere == 0) null else { { fokusAnfrage++ } },
            ) {
                m.buchen(
                    b.platzId, b.tag, start, art, mitglieder, gaeste, sucht,
                    if (sucht && nochPlatz) filter else Suchfilter.OFFEN,
                    fuer = fuerPerson?.id,
                )
            }
            Fussnote("Stornieren geht bis Spielbeginn")
        },
    ) {
        // Kopf wie im Entwurf: blauer Kicker, die Zeit gross, darunter Platz und Tag; rechts rund ✕.
        EntwurfKopf(
            kicker = "Neue Buchung",
            titel = "${Zeit.minutesToTime(start)} – ${Zeit.minutesToTime(start + dauer)}",
            unterzeile = PlaetzeLogik.blattUnterzeile(b.platzName, b.tag),
            schliessen = schliessen,
        )

        // Nur wer fuer mehr als sich selbst buchen kann, sieht die Wahl.
        if (m.personen.size > 1) {
            FuerWahl("Buchen für", m, fuer) { neu ->
                fuer = neu
                // Wer bucht, spielt ohnehin mit; als Mitspieler weist ihn die Datenbank ab.
                mitglieder = mitglieder - neu
            }
        }

        Column {
            AbschnittKopf("Beginn", modifier = Modifier.padding(bottom = 12.dp))
            Segmente("Beginn", haelften.map { Segment(it, Zeit.minutesToTime(it), it !in b.startzeiten) }, start, { start = it })
        }
        Column {
            AbschnittKopf("Spielform", modifier = Modifier.padding(bottom = 12.dp))
            val wechsle: (String) -> Unit = { neu ->
                art = neu
                val k = PlaetzeLogik.kuerze(mitglieder, gaeste, m.arten.firstOrNull { it.schluessel == neu }?.maxSpieler ?: 2)
                mitglieder = k.mitglieder
                gaeste = k.gaeste
            }
            if (m.arten.size <= 3) {
                // Je Spielform eine Karte mit so vielen Personen, wie mitspielen duerfen.
                Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    for (a in m.arten) {
                        SpielformKarte(a.name ?: a.schluessel, a.maxSpieler ?: 2, a.schluessel == art, Modifier.weight(1f)) { wechsle(a.schluessel) }
                    }
                }
            } else {
                Segmente("Spielform", m.arten.map { Segment(it.schluessel, it.name ?: it.schluessel) }, art, wechsle)
            }
        }

        // Sich selbst mitzunehmen weist die Datenbank ab - der Bucher zaehlt ohnehin mit.
        Mitspieler(
            kopf = Kopfchip(Initialen.von(ich), fuerName ?: "Du", gelb = true),
            verzeichnis = m.verzeichnis.filter { it.id != (fuerPerson?.id ?: m.meineId) },
            mitglieder = mitglieder,
            gaeste = gaeste,
            maxWeitere = maxWeitere,
            umfang = info?.let(Platzplan::otherPlayersLabel) ?: "",
            gastgebuehrCents = m.gastgebuehr,
            zeilen = false,
            fokusAnfrage = fokusAnfrage,
            kreise = true,
            aendern = { neueMitglieder, neueGaeste ->
                mitglieder = neueMitglieder
                gaeste = neueGaeste
            },
        )

        if (nochPlatz) {
            SuchKarte(sucht, deaktiviert = m.laeuft) { sucht = it }
            if (sucht) SuchfilterKarte(filter, deaktiviert = m.laeuft) { filter = it }
        }

        // Sperren ist die Ausnahme, nicht der Regelfall: am Ende unter "Platzwart".
        if (m.darfPlaetze) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                AbschnittKopf("Platzwart")
                SperrenKarte { sperrOffen = true }
            }
        }
    }
}

/**
 * "Buchen fuer" und "Mitspielen fuer": eine Kapsel je Person, die eigene als
 * "Ich" zuerst (Entscheidung 13.12.2026). Ist das Kontingent der gewaehlten
 * Person ausgeschoepft, steht es darunter; die Datenbank weist ohnehin ab.
 */
@Composable
private fun FuerWahl(titel: String, m: PlaetzeModell, wert: String?, wahl: (String) -> Unit) {
    Column {
        AbschnittKopf(titel, modifier = Modifier.padding(bottom = 12.dp))
        Segmente(titel, m.personen.map { Segment(it.id, m.fuerText(it)) }, wert ?: "", wahl)
        val gewaehlt = m.personen.firstOrNull { it.id == wert }
        val k = gewaehlt?.let { m.kontingente[it.id] }
        if (gewaehlt != null && k != null && PlaetzeLogik.kontingentAus(k)) {
            Box(Modifier.padding(top = 8.dp)) { Fussnote(PlaetzeLogik.kontingentVonText(m.fuerText(gewaehlt))) }
        }
    }
}

// ---- Bausteine des Entwurfs ---------------------------------------------------------------

/** Kopf eines Blatts wie im Entwurf: blauer Kicker, gross der Titel, darunter grau die Unterzeile, rechts rund ✕. */
@Composable
private fun EntwurfKopf(kicker: String?, titel: String, unterzeile: String, schliessen: () -> Unit, marke: (@Composable () -> Unit)? = null) {
    val f = TcmTheme.farben
    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            marke?.invoke()
            if (kicker != null) {
                Text(kicker.uppercase(), style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.blueInk)
            }
            Text(
                titel,
                style = Entwurf.schrift(40.sp, FontWeight.ExtraBold, (-0.8).sp).copy(fontFeatureSettings = "tnum", lineHeight = 46.sp),
                color = f.ink,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.semantics { heading() },
            )
            Text(unterzeile, style = Entwurf.schrift(17.sp), color = f.ink2)
        }
        RunderKnopf(Icons.Filled.Close, "Abbrechen", groesse = 34.dp, aktion = schliessen)
    }
}

/** Eine Spielform als Karte: Personen-Symbole, Name, "2 Spieler"; gewaehlt hellblau mit blauem Rand. */
@Composable
private fun SpielformKarte(name: String, spieler: Int, gewaehlt: Boolean, modifier: Modifier, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(18.dp)
    val farbe = if (gewaehlt) f.blueInk else f.ink2
    Column(
        modifier
            .clip(form)
            .background(if (gewaehlt) f.blueSoft else f.bg)
            .border(if (gewaehlt) 2.dp else 1.dp, if (gewaehlt) f.blue else f.line2, form)
            .selectable(selected = gewaehlt, role = Role.RadioButton, onClick = aktion)
            .semantics(mergeDescendants = true) { contentDescription = "$name, $spieler Spieler" }
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            repeat(spieler.coerceIn(1, 4)) { Icon(Symbol.person, contentDescription = null, tint = farbe, modifier = Modifier.size(15.dp)) }
        }
        Text(name, style = Entwurf.headline, color = if (gewaehlt) f.blueInk else f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text("$spieler Spieler", style = Entwurf.subheadline, color = farbe)
    }
}

/** Ein Platz im Spiel als Kreis mit Namen darunter; "frei" gestrichelt mit +, antippbar zum Suchen. */
@Composable
private fun SpielerKreis(art: KreisArt, text: String = "", name: String, label: String? = null, aktion: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .widthIn(min = 50.dp)
            .then(
                if (aktion != null) {
                    Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .clickable(role = Role.Button, onClick = aktion)
                        .clearAndSetSemantics { contentDescription = label ?: name; role = Role.Button }
                } else {
                    Modifier.semantics(mergeDescendants = true) {}
                },
            ),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (art == KreisArt.FREI) {
            Box(Modifier.size(46.dp).gestrichelt(f.blue.mal(0.7f), 23.dp), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Add, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
            }
        } else {
            NamensKreis(text, art, groesse = 46.dp)
        }
        Text(
            name,
            style = Entwurf.schrift(13.sp, if (art == KreisArt.FREI) FontWeight.SemiBold else FontWeight.Normal),
            color = if (art == KreisArt.FREI) f.blueInk else f.ink2,
            maxLines = 1,
        )
    }
}

/** Graues Suchfeld wie im Entwurf: Lupe, "Name suchen …". */
@Composable
private fun GrauesSuchfeld(wert: String, aendern: (String) -> Unit, modifier: Modifier = Modifier) {
    val f = TcmTheme.farben
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .background(f.chip, RoundedCornerShape(14.dp))
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Search, contentDescription = null, tint = f.muted, modifier = Modifier.size(20.dp))
        Box(Modifier.weight(1f)) {
            if (wert.isEmpty()) Text("Name suchen …", style = Entwurf.body, color = f.muted)
            BasicTextField(
                wert,
                aendern,
                singleLine = true,
                textStyle = Entwurf.body.copy(color = f.ink),
                cursorBrush = SolidColor(f.blue),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, autoCorrectEnabled = false),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Mitspieler suchen" },
            )
        }
    }
}

/** "Mitspieler gesucht" als Karte mit Schalter; eingeschaltet hellblau mit blauem Rand. */
@Composable
private fun SuchKarte(an: Boolean, deaktiviert: Boolean, wechsel: (Boolean) -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(Entwurf.karte)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(if (an) f.blueSoft else f.surf)
            .border(if (an) 2.dp else 1.dp, if (an) f.blue else f.line, form)
            .toggleable(an, enabled = !deaktiviert, role = Role.Switch, onValueChange = wechsel)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text("Mitspieler gesucht", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            Text(
                "Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.",
                style = Entwurf.schrift(14.sp),
                color = f.ink2,
            )
        }
        Switch(
            checked = an,
            onCheckedChange = null,
            enabled = !deaktiviert,
            colors = SwitchDefaults.colors(checkedTrackColor = f.blue, checkedThumbColor = f.onBrand),
        )
    }
}

/** "Stattdessen sperren" als Karte unter "Platzwart": Schloss im grauen Kreis, rechts der Pfeil. */
@Composable
private fun SperrenKarte(aktion: () -> Unit) {
    val f = TcmTheme.farben
    Karte(innen = 14.dp, aktion = aktion) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.size(36.dp).background(f.chip, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Lock, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Stattdessen sperren", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                Text("Nur mit Platzrechten", style = Entwurf.schrift(14.sp), color = f.ink2)
            }
            ZeilenPfeil()
        }
    }
}

/**
 * Den Block sperren statt buchen - eine eigene Ansicht des Blatts
 * (Entwurf "blatt-plaetze-sperren"). Gesperrt wird der ganze Anzeigeblock.
 * Zweistufig: liegen Buchungen im Weg, nennt der erste Versuch ihre Zahl,
 * erst der zweite verdraengt sie.
 */
@Composable
private fun ColumnScope.SperrAnsicht(
    m: PlaetzeModell,
    courtId: String,
    platzName: String,
    tag: String,
    stunde: Int,
    kicker: String,
    schliessen: () -> Unit,
    zurueck: () -> Unit,
) {
    // Vorgabe bleibt die Platzpflege; sonst die erste Kategorie.
    var art by remember {
        mutableStateOf(
            m.blockungsarten.firstOrNull { it.schluessel == "platzpflege" }?.schluessel ?: m.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege",
        )
    }
    var grund by remember { mutableStateOf("") }
    var kollisionen by remember { mutableStateOf<Int?>(null) }
    val bis = stunde + m.anzeige
    val n = kollisionen
    val sperren = { m.sperren(courtId, tag, stunde, bis, art, grund, verdraengen = n != null) { kollisionen = it } }

    Geruest(
        fuss = {
            FehlerText(m.fensterFehler)
            NebeneinanderOderUntereinander { breite ->
                // Verdraengen ist die rote Bestaetigung neben dem neutralen "Doch nicht".
                if (n != null) {
                    Hauptknopf(PlaetzeLogik.verdraengenText(n), breite, rot = true, gesperrt = m.laeuft, aktion = sperren)
                } else {
                    Hauptknopf("Sperren", breite, gesperrt = m.laeuft, aktion = sperren)
                }
                Nebenknopf("Doch nicht", breite, aktion = zurueck)
            }
        },
    ) {
        PlatzBlattKopf(kicker, "${Zeit.minutesToTime(stunde)} – ${Zeit.minutesToTime(bis)}", schliessen)
        Gruppe(flaeche = TcmTheme.farben.chip) {
            AuswahlZeile("Kategorie", m.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, art, {
                art = it
                kollisionen = null
            }, erste = true)
            FeldZeile("Grund", grund, { grund = it }, platzhalter = "Freiwillig", bedienName = "Grund der Sperrung, freiwillig")
        }
        Leise("Gesperrt wird ${Zeit.minutesToTime(stunde)}–${Zeit.minutesToTime(bis)} Uhr auf $platzName.")
        if (n != null) Warnkasten(PlaetzeLogik.imWegText(n))
    }
}

// ---- Bearbeiten, Mitspielen, Stornieren ----------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.VerwaltenInhalt(m: PlaetzeModell, b: TagesBelegung, tag: String, kicker: String, schliessen: () -> Unit) {
    val f = TcmTheme.farben
    val vorher = remember(b) { b.spielerIds.orEmpty().filterNotNull() }
    val vorherGaeste = remember(b) { b.gaeste.orEmpty().filterNotNull() }
    var mitglieder by remember { mutableStateOf(vorher) }
    var gaeste by remember { mutableStateOf(vorherGaeste) }
    var stornoOffen by remember { mutableStateOf(false) }
    var umsetzOffen by remember { mutableStateOf(false) }
    var bearbeitenOffen by remember { mutableStateOf(false) }
    var grund by remember { mutableStateOf("") }
    // Einmal beim Oeffnen: die Uhr soll nicht unter dem Finger Knoepfe wegnehmen.
    val jetzt = remember { m.uhr() }

    // Das Spiel eines Kindes: sein Name statt "Du", Aktionen mit seinem Kopf (PlaetzeModell.fuerVon).
    val kind = m.fuerJe[b.belegungId]
    val v = Verwalten(b, m.darfPlaetze, jetzt, fuerName = kind?.vorname)
    // "Mitspielen fuer": wer noch nicht dabei ist; vorbelegt mit der eigenen Person.
    var mitFuer by remember { mutableStateOf(m.personen.firstOrNull()?.id) }
    val art = m.arten.firstOrNull { it.schluessel == b.artSchluessel }
    val maxWeitere = maxOf((art?.maxSpieler ?: 4) - 1, 0)
    val geaendert = mitglieder.sorted() != vorher.sorted() || gaeste.sorted() != vorherGaeste.sorted()
    val bucher = Kopfchip(
        Initialen.ausName(b.bucherName),
        when {
            b.istEigene == true && kind != null -> kind.vorname
            b.istEigene == true -> "Du"
            else -> b.bucherName ?: "Bucher"
        },
        gelb = b.istEigene == true,
    )

    val zeit = "${Zeit.minutesToTime(Zeit.minutesOf(b.beginn))} – ${Zeit.minutesToTime(Zeit.minutesOf(b.ende))}"

    // Umsetzen und Sperrung bearbeiten sind eigene Ansichten des Blatts.
    if (umsetzOffen && v.kannUmsetzen) {
        UmsetzAnsicht(m, b, tag, jetzt, "$kicker · $zeit", schliessen) { umsetzOffen = false }
        return
    }
    if (bearbeitenOffen && v.kannSperreAendern) {
        SperreBearbeiten(m, b, tag, "$kicker · $zeit", schliessen) { bearbeitenOffen = false }
        return
    }

    val speichernOffen = !v.nurStorno && v.darfVerwalten && geaendert
    val fussnote = b.istEigene == true && !v.nurStorno && !v.laeuftSchon
    val hatFuss = m.fensterFehler != null || v.kannSperreAendern || v.kannMitspielen || speichernOffen || v.darfVerwalten

    Geruest(
        fuss = if (!hatFuss) {
            null
        } else {
            {
                FehlerText(m.fensterFehler)
                if (v.kannSperreAendern && !stornoOffen) {
                    GrossKnopf("Sperrung bearbeiten", gesperrt = m.laeuft) { bearbeitenOffen = true }
                }
                if (v.kannMitspielen) {
                    val mitPerson = m.personen.firstOrNull { it.id == mitFuer }
                    val text = if (mitPerson == null || mitPerson.id == m.meineId) "Mitspielen" else "${mitPerson.vorname} spielt mit"
                    GrossKnopf(if (m.laeuft) "Wird eingetragen …" else text, gesperrt = m.laeuft) { m.beitreten(b.belegungId, mitPerson?.id) }
                    Fussnote("Hier fehlt noch jemand. Ein Tipp genügt.")
                }
                if (speichernOffen && !stornoOffen) {
                    GrossKnopf(if (m.laeuft) "Wird gespeichert …" else "Mitspieler speichern", gesperrt = m.laeuft) {
                        m.speichern(b.belegungId, mitglieder, gaeste)
                    }
                }
                if (v.darfVerwalten) {
                    if (!stornoOffen) {
                        // Erster Schritt: roter Text, noch keine rote Flaeche.
                        Gefahrverweis(v.stornoText(bestaetigen = false), gesperrt = m.laeuft) { stornoOffen = true }
                    } else {
                        // Zweiter Schritt: rot gefuellt als Bestaetigung, daneben der neutrale Weg zurueck (U76).
                        NebeneinanderOderUntereinander { breite ->
                            Hauptknopf(
                                v.stornoText(bestaetigen = true),
                                breite,
                                rot = true,
                                gesperrt = m.laeuft || (v.grundNoetig && grund.isBlank()),
                            ) {
                                when {
                                    v.serientermin -> m.terminAbsagen(b.belegungId, grund)
                                    v.nurStorno -> m.sperreAufheben(b.belegungId)
                                    else -> m.stornieren(b.belegungId, grund)
                                }
                            }
                            Nebenknopf("Abbrechen", breite, gesperrt = m.laeuft) {
                                stornoOffen = false
                                grund = ""
                            }
                        }
                    }
                }
                if (fussnote) Fussnote("Stornieren geht bis Spielbeginn")
            }
        },
    ) {
        // Wie im Entwurf: die Marke ueber der Zeit, die Zeit gross, darunter Platz und Tag.
        val marke: (@Composable () -> Unit)? = when {
            // Gelb heisst "deins"; hellblau: hier wird noch jemand gesucht.
            b.istEigene == true && !v.nurStorno -> { { DeinMarker(kind?.let { "Spiel von ${it.vorname}" } ?: "Dein Spiel") } }
            b.binDabei == true -> { { DeinMarker(kind?.let { "${it.vorname} ist dabei" } ?: "Du bist dabei") } }
            Verwalten.suchtText(b) != null -> { { MarkeKlein("Mitspieler gesucht") } }
            else -> null
        }
        EntwurfKopf(null, zeit, PlaetzeLogik.blattUnterzeile(kicker.substringBefore(" · "), tag), schliessen, marke)

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Infozeile(v.untertitel)
            Verwalten.suchtText(b)?.let { MarkeKlein(it) }
            if (v.nurStorno && !v.serientermin) Platzplan.blockingLabel(b.titel, b.artName).grund?.let { Leise(it) }
            if (m.darfPlaetze && b.istEigene != true && !v.nurStorno) Leise("Du bearbeitest eine fremde Buchung mit Platzrechten.")
            if (v.laeuftSchon) Leise("Die Spielzeit läuft bereits – Änderungen nur mit Platzrechten.")
        }

        if (v.kannMitspielen && m.personen.size > 1) {
            FuerWahl("Mitspielen für", m, mitFuer) { mitFuer = it }
        }

        if (!v.nurStorno && v.darfVerwalten) {
            Mitspieler(
                kopf = bucher,
                verzeichnis = m.verzeichnis.filter { it.id != b.bucherId },
                mitglieder = mitglieder,
                gaeste = gaeste,
                maxWeitere = maxWeitere,
                umfang = art?.let { Platzplan.otherPlayersLabel(it.info) } ?: "",
                gastgebuehrCents = m.gastgebuehr,
                zeilen = true,
                aendern = { neueMitglieder, neueGaeste ->
                    mitglieder = neueMitglieder
                    gaeste = neueGaeste
                },
            )
        }

        // Ohne Namen (TCM-120) keine Spielerliste: leere Felder heissen nicht, dass niemand spielt.
        if (!v.nurStorno && !v.darfVerwalten && !v.namenVerborgen) {
            // Fremdes Spiel wie im Entwurf: alle als Kreise nebeneinander, freie gestrichelt.
            val leute = (listOf(b.bucherName ?: "") + b.spieler.orEmpty().filterNotNull()).filter { it.isNotEmpty() }.distinct()
            Column {
                AbschnittKopf(
                    "Spieler",
                    zusatz = SpieleLogik.besetzungKurz(leute.size, b.frei ?: 0),
                    zusatzRechts = true,
                    modifier = Modifier.padding(bottom = 12.dp),
                )
                Row(
                    Modifier.randlos(BlattRand).horizontalScroll(rememberScrollState()).padding(horizontal = BlattRand, vertical = 2.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    for (n in leute) {
                        // Gelb: man selbst ("Du") oder das Kind, fuer das man hier handelt (seine Initialen).
                        val du = b.istEigene == true && (if (kind == null) n == bucher.name else n == b.bucherName)
                        SpielerKreis(if (du) KreisArt.DU else KreisArt.ANDERE, if (du && kind == null) "" else Initialen.ausName(n), n.substringBefore(" "))
                    }
                    repeat(maxOf(b.frei ?: 0, 0)) { SpielerKreis(KreisArt.FREI, name = "frei") }
                }
            }
            // Wer nur mitspielen kann, sieht, an wen sich die Suche richtet.
            if (b.suchtMitspieler == true) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    AbschnittKopf("Gesucht")
                    FlowRow(
                        Modifier.semantics(mergeDescendants = true) {
                            contentDescription = PlaetzeLogik.nurFuerText(b.suchfilter) ?: "Gesucht: alle"
                        },
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        for (t in PlaetzeLogik.gesuchtKapseln(b.suchfilter)) {
                            Text(
                                t,
                                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                                color = f.blueInk,
                                modifier = Modifier
                                    .background(f.blueSoft, CircleShape)
                                    .heightIn(min = 34.dp)
                                    .padding(horizontal = 14.dp, vertical = 7.dp),
                            )
                        }
                    }
                }
            }
        }

        if (!v.nurStorno && v.darfVerwalten && ((b.frei ?: 0) > 0 || b.suchtMitspieler == true)) {
            Trenner()
            Ausschreiben(m, b)
        }

        // Umsetzen ist die Ausnahme, wenn ein Platz ausfaellt: eine Zeile, die in die eigene Ansicht fuehrt.
        if (v.kannUmsetzen && !stornoOffen) Verweiszeile("Umsetzen") { umsetzOffen = true }

        if (v.darfVerwalten && stornoOffen && v.grundFeld) {
            Gruppe(flaeche = TcmTheme.farben.chip) {
                FeldZeile(
                    "Grund",
                    grund,
                    { grund = it },
                    erste = true,
                    platzhalter = when {
                        v.serientermin -> "z. B. Ferien"
                        v.grundNoetig -> "Erforderlich"
                        else -> "Freiwillig"
                    },
                )
            }
            if (!v.serientermin) GruppenFuss("Der Grund steht in der Nachricht an die Betroffenen.")
        }
    }
}

/** Was fuer ein Spiel das ist ("Doppel · gebucht von …"), mit Schlaeger davor, wie im Entwurf unter dem Kopf. */
@Composable
private fun Infozeile(text: String) {
    val f = TcmTheme.farben
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Symbol.tennisball, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
        Text(text, style = Entwurf.schrift(15.sp, FontWeight.Medium), color = f.ink2)
    }
}

/** Eine Zeile, die weiterfuehrt: Symbol im hellblauen Kreis, Titel, Pfeil. */
@Composable
private fun Verweiszeile(titel: String, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(16.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(form)
            .background(f.blueSoft)
            .clickable(role = Role.Button, onClick = aktion)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(Symbol.tauschen, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
        Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.blueInk, modifier = Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
    }
}

/** Der erste Schritt zum Stornieren: rot getoent wie im Entwurf - die Gefahr sieht man, bevor man liest. */
@Composable
private fun Gefahrverweis(text: String, gesperrt: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 50.dp)
            .alpha(if (gesperrt) 0.5f else 1f)
            .clip(Kapsel)
            .background(f.red.copy(alpha = 0.1f))
            .clickable(enabled = !gesperrt, role = Role.Button, onClick = aktion),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Entwurf.headline, color = f.redInk)
    }
}

/**
 * "Mitspieler gesucht" einer bestehenden Buchung mit "Nur für …".
 * Abschalten geht sofort. Beim Einschalten klappt erst der Filter auf, und
 * "Suche starten" schreibt aus - das Blatt schliesst nach jeder gelungenen
 * Aktion, der Filter waere sonst nicht mehr einstellbar. Bei laufender Suche
 * steht der gespeicherte Filter da; geaendert wird er mit "Suche ändern".
 */
@Composable
private fun Ausschreiben(m: PlaetzeModell, b: TagesBelegung) {
    val gesucht = b.suchtMitspieler == true
    val gespeichert = remember(b) { b.suchfilter }
    var an by remember(b) { mutableStateOf(gesucht) }
    var filter by remember(b) { mutableStateOf(gespeichert) }

    GesuchtKarte(an, deaktiviert = m.laeuft) { neu ->
        if (!neu && gesucht) m.ausschreiben(b.belegungId, false) else an = neu
    }
    if (an) {
        SuchfilterKarte(filter, deaktiviert = m.laeuft) { filter = it }
        if (!gesucht) {
            Zweitknopf(if (m.laeuft) "Wird ausgeschrieben …" else "Suche starten", gesperrt = m.laeuft) {
                m.ausschreiben(b.belegungId, true, filter)
            }
        } else if (filter != gespeichert) {
            Zweitknopf(if (m.laeuft) "Wird gespeichert …" else "Suche ändern", gesperrt = m.laeuft) {
                m.ausschreiben(b.belegungId, true, filter, nurFilter = true)
            }
        }
    }
}

// ---- Sperrung bearbeiten ----------------------------------------------------------------

/**
 * Zeit, Plaetze, Kategorie und Grund einer Sperrung - wie beim Sperren
 * zweistufig. Der Tag bleibt der des Plans.
 */
@Composable
private fun ColumnScope.SperreBearbeiten(
    m: PlaetzeModell,
    sperre: TagesBelegung,
    tag: String,
    kicker: String,
    schliessen: () -> Unit,
    zurueck: () -> Unit,
) {
    val zeit = remember(sperre) { Platzplan.sperrZeit(sperre) }
    var plaetze by remember { mutableStateOf(listOf(sperre.platzId)) }
    var von by remember { mutableIntStateOf(zeit.von) }
    var bis by remember { mutableIntStateOf(zeit.bis) }
    // Eine abgeschaltete Kategorie bleibt waehlbar, solange die Sperrung sie traegt.
    var art by remember { mutableStateOf(sperre.artSchluessel ?: m.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege") }
    var grund by remember { mutableStateOf(Platzplan.nichtLeer(sperre.titel) ?: "") }
    var kollisionen by remember { mutableStateOf<Int?>(null) }

    val schritt = maxOf(m.raster, 1)
    val arten = buildList {
        val code = sperre.artSchluessel
        if (code != null && m.blockungsarten.none { it.schluessel == code }) add(code to (sperre.artName ?: code))
        addAll(m.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) })
    }
    val speichern = { verdraengen: Boolean ->
        m.sperreAendern(sperre.belegungId, plaetze, tag, von, bis, art, grund, verdraengen) { kollisionen = it }
    }
    val n = kollisionen

    Geruest(
        fuss = {
            FehlerText(m.fensterFehler)
            NebeneinanderOderUntereinander { breite ->
                if (n != null) {
                    Hauptknopf(PlaetzeLogik.verdraengenText(n), breite, rot = true, gesperrt = m.laeuft) { speichern(true) }
                } else {
                    Hauptknopf(
                        if (m.laeuft) "Wird gespeichert …" else "Änderungen speichern",
                        breite,
                        gesperrt = m.laeuft || plaetze.isEmpty(),
                    ) { speichern(false) }
                }
                Nebenknopf("Doch nicht", breite, aktion = zurueck)
            }
        },
    ) {
        PlatzBlattKopf(kicker, "Sperrung bearbeiten", schliessen)
        Column {
            GruppenKopf("Plätze")
            Gruppe(flaeche = TcmTheme.farben.chip) {
                m.plaetze.forEachIndexed { i, p ->
                    HakenZeile(p.name ?: p.kurzname ?: "", p.id in plaetze, {
                        plaetze = if (p.id in plaetze) plaetze - p.id else plaetze + p.id
                        kollisionen = null
                    }, erste = i == 0, mehrfach = true)
                }
            }
        }
        Column {
            Feldname("Zeit")
            NebeneinanderOderUntereinander(abstand = 12.dp) { breite ->
                Zeitschritt("Von", von, schritt, min = 0, max = bis - schritt, modifier = breite) {
                    von = it
                    kollisionen = null
                }
                Zeitschritt("Bis", bis, schritt, min = von + schritt, max = 24 * 60, modifier = breite) {
                    bis = it
                    kollisionen = null
                }
            }
        }
        Gruppe(flaeche = TcmTheme.farben.chip) {
            AuswahlZeile("Kategorie", arten, art, {
                art = it
                kollisionen = null
            }, erste = true)
            FeldZeile("Grund", grund, { grund = it }, platzhalter = "Freiwillig", bedienName = "Grund der Sperrung, freiwillig")
        }
        if (n != null) Warnkasten(PlaetzeLogik.imWegText(n))
    }
}

/** Eine Uhrzeit mit Minus und Plus, im Raster des Plans. */
@Composable
private fun Zeitschritt(name: String, minute: Int, schritt: Int, min: Int, max: Int, modifier: Modifier = Modifier, wert: (Int) -> Unit) {
    Schrittfeld(
        name = name,
        wert = Zeit.minutesToTime(minute),
        wertLabel = "$name ${Zeit.minutesToTime(minute)} Uhr",
        wenigerLabel = "$name $schritt Minuten früher",
        mehrLabel = "$name $schritt Minuten später",
        wenigerAus = minute - schritt < min,
        mehrAus = minute + schritt > max,
        weniger = { wert(minute - schritt) },
        mehr = { wert(minute + schritt) },
        modifier = modifier,
    )
}

// ---- Umsetzen -----------------------------------------------------------------------------

/**
 * Wohin mit der Buchung? Eine eigene Ansicht des Blatts (Entwurf "blatt-umsetzen"): Tag, Platz und Beginn. Was waehlbar ist, rechnet
 * umsetzZiele aus der Belegung des Zieltags; fuer einen anderen Tag wird
 * day_schedule nachgeladen. Eine laufende Buchung wechselt nur den Platz.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.UmsetzAnsicht(
    m: PlaetzeModell,
    b: TagesBelegung,
    planTag: String,
    jetzt: Instant,
    kicker: String,
    schliessen: () -> Unit,
    zurueck: () -> Unit,
) {
    val f = TcmTheme.farben
    var tag by remember { mutableStateOf(planTag) }
    var andererTag by remember { mutableStateOf<Pair<String, List<TagesBelegung>>?>(null) }
    var ladeFehler by remember { mutableStateOf<String?>(null) }
    var platzWahl by remember { mutableStateOf<String?>(null) }
    var minuteWahl by remember { mutableStateOf<Int?>(null) }
    var grund by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()

    /** Nur die letzte Anfrage zaehlt, wenn schnell durch die Tage getippt wird. */
    fun waehle(neu: String) {
        tag = neu
        ladeFehler = null
        if (neu == planTag) return
        scope.launch {
            try {
                val belegung = m.tagesplan(neu)
                if (tag == neu) andererTag = neu to belegung
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (tag == neu) ladeFehler = Meldung.aus(e).text
            }
        }
    }

    val laeuftSchon = (Zeit.datum(b.beginn) ?: Instant.MIN) <= jetzt
    val belegung = when {
        tag == planTag -> m.belegung
        andererTag?.first == tag -> andererTag?.second
        else -> null
    }
    val ziele = belegung?.let {
        Platzplan.umsetzZiele(b, tag, m.plaetze.map { p -> p.id }, m.oeffnung, m.schluss, m.raster, it, jetzt)
    }.orEmpty()
    // Die Wahl bleibt, solange sie noch ein Ziel ist; vorgewaehlt wird ein anderer Platz zur selben Zeit.
    val mitZiel = m.plaetze.filter { p -> ziele.any { it.courtId == p.id } }
    val platz = mitZiel.firstOrNull { it.id == platzWahl } ?: mitZiel.firstOrNull { it.id != b.platzId } ?: mitZiel.firstOrNull()
    val zeiten = ziele.filter { it.courtId == platz?.id }.map { it.minute }
    val eigeneMinute = Zeit.minutesOf(b.beginn)
    val minute = minuteWahl?.takeIf { it in zeiten } ?: (if (eigeneMinute in zeiten) eigeneMinute else zeiten.firstOrNull())
    val dauer = Zeit.minutesOf(b.ende) - eigeneMinute
    val grundNoetig = b.istEigene != true
    val bereit = platz != null && minute != null && !(grundNoetig && grund.isBlank())
    // Der Tag der Buchung steht immer zur Wahl.
    val tage = (listOf(planTag) + m.tage).toSet().filter { it >= Zeit.berlinDay(jetzt) }.sorted()

    Geruest(
        fuss = {
            FehlerText(m.fensterFehler)
            NebeneinanderOderUntereinander { breite ->
                Hauptknopf(if (m.laeuft) "Wird umgesetzt …" else "Hierhin umsetzen", breite, gesperrt = m.laeuft || !bereit) {
                    if (platz != null && minute != null) m.umsetzen(b.belegungId, platz.id, tag, minute, grund)
                }
                Nebenknopf("Doch nicht", breite, aktion = zurueck)
            }
        },
    ) {
        PlatzBlattKopf(kicker, "Umsetzen", schliessen)

        if (laeuftSchon) {
            Leise("Die Buchung läuft schon – sie kann nur noch den Platz wechseln.")
        } else {
            Column {
                Feldname("Tag")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(tage) { t -> TagKachel(t, aktiv = t == tag) { waehle(t) } }
                }
            }
        }

        when {
            ladeFehler != null -> Text(ladeFehler!!, style = TcmSchrift.text(Schrift.gewichtMittel, 14.sp), color = f.redInk)
            belegung == null -> Leise("Belegung wird geladen …")
            ziele.isEmpty() -> Leise("An diesem Tag ist kein Platz frei, auf den die Buchung passt.")
            else -> {
                Column {
                    GruppenKopf("Platz")
                    Gruppe(flaeche = TcmTheme.farben.chip) {
                        m.plaetze.forEachIndexed { i, p ->
                            HakenZeile(
                                p.name ?: p.kurzname ?: "",
                                p.id == platz?.id,
                                { platzWahl = p.id },
                                erste = i == 0,
                                aus = p !in mitZiel,
                            )
                        }
                    }
                }
                Gruppe(flaeche = TcmTheme.farben.chip) {
                    AuswahlZeile("Beginn", zeiten.map { it to Zeit.minutesToTime(it) }, minute, { minuteWahl = it }, erste = true)
                }
            }
        }

        Gruppe(flaeche = TcmTheme.farben.chip) {
            FeldZeile(
                "Grund",
                grund,
                { grund = it },
                erste = true,
                platzhalter = if (grundNoetig) "z. B. Platz 3 steht unter Wasser" else "Freiwillig",
                bedienName = "Grund fürs Umsetzen",
            )
        }

        // Was nach dem Umsetzen gilt, als Karte ueber dem Fuss.
        if (platz != null && minute != null) {
            val form = RoundedCornerShape(Radius.karte)
            Row(
                Modifier.fillMaxWidth().background(f.surf2, form).border(1.dp, f.line, form).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(Modifier.size(44.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.Refresh, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
                }
                Text(
                    "Neu: ${platz.name ?: ""} · ${PlaetzeLogik.tagText(tag)} · ${Zeit.minutesToTime(minute)}–" +
                        "${Zeit.minutesToTime(minute + dauer)} Uhr. Bucher und Mitspieler werden benachrichtigt.",
                    style = TcmSchrift.text(Schrift.gewichtMittel, 14.5.sp),
                    color = f.ink,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}
