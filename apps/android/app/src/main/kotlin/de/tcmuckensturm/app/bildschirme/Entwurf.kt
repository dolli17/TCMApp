/*
 * Bausteine des Entwurfs "hell und luftig" (Claude-Design-Artefakt)
 *
 * Nachbau von EntwurfBausteine.swift der iOS-App. Die Bildschirme stehen auf
 * Weiss (bg), der Kopf gehoert zum Inhalt: gross der Titel, rechts runde
 * Knoepfe. Gruppen sind weisse Karten mit duennem Rand, Eingaben Felder mit
 * dem Etikett oben, die Hauptaktion ein grosser runder Knopf unten.
 * Masse in dp wie die Punkte in iOS.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.animateFloatAsState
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
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme

object Entwurf {
    /** Seitenrand der Bildschirme (16 wie im Entwurf). */
    val rand = 16.dp

    /** Radius der Karten. */
    val karte = 20.dp

    /** Der blaue Verlauf der Geldkarten: #2879AD -> #4D9BD0 -> #8CC4E8. */
    val verlauf: Brush = Brush.linearGradient(
        listOf(Color(0xFF2879AD), Color(0xFF4D9BD0), Color(0xFF8CC4E8)),
        start = Offset(0f, 0f),
        end = Offset(Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY),
    )

    /** Systemschrift in Groesse und Gewicht wie `.system(size:weight:)` in iOS. */
    fun schrift(groesse: TextUnit, gewicht: FontWeight = FontWeight.Normal, laufweite: TextUnit = TextUnit.Unspecified): TextStyle =
        TcmSchrift.text(gewicht, groesse, laufweite)

    // Die Textstile von iOS (Dynamic Type, Groesse "Large") in sp.
    val body get() = schrift(17.sp)
    val subheadline get() = schrift(15.sp)
    val footnote get() = schrift(13.sp)
    val caption get() = schrift(12.sp)
    val headline get() = schrift(17.sp, FontWeight.SemiBold)
}

// ---- Kopf ---------------------------------------------------------------------

/** Grosser Seitenkopf: klein darueber eine Zeile (Kicker), gross der Titel, darunter grau eine Unterzeile, rechts Knoepfe. */
@Composable
fun SeitenKopf(
    titel: String,
    modifier: Modifier = Modifier,
    kicker: String? = null,
    unterzeile: String? = null,
    rechts: @Composable RowScope.() -> Unit = {},
) {
    val f = TcmTheme.farben
    Row(
        modifier.fillMaxWidth().padding(horizontal = 4.dp),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (kicker != null) {
                Text(
                    kicker.uppercase(),
                    style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.8.sp),
                    color = f.ink2,
                )
            }
            Text(
                titel,
                style = Entwurf.schrift(34.sp, FontWeight.ExtraBold, (-0.8).sp).copy(lineHeight = 38.sp),
                color = f.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.semantics { heading() },
            )
            if (unterzeile != null) {
                Text(unterzeile, style = Entwurf.subheadline, color = f.ink2)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = rechts)
    }
}

/** Runder grauer Knopf (Zurueck, Schliessen, Kalender, Teilen). */
@Composable
fun RunderKnopf(
    symbol: ImageVector,
    label: String,
    groesse: Dp = 40.dp,
    farbe: Color = TcmTheme.farben.ink,
    gesperrt: Boolean = false,
    aktion: () -> Unit,
) {
    val druck = rememberKnopfdruck(gesperrt, haptik = false)
    Box(
        Modifier
            .size(maxOf(groesse, 48.dp))
            .druckbar(druck, aktion)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.size(groesse).eintauchen(druck, CircleShape, TcmTheme.farben.chip, klein = true),
            contentAlignment = Alignment.Center,
        ) {
            Icon(symbol, contentDescription = null, tint = farbe, modifier = Modifier.size(groesse * 0.5f))
        }
    }
}

/** Kopf einer Unterseite: links rund "Zurueck", mittig der Titel, rechts Platz fuer eine Aktion. */
@Composable
fun ZurueckKopf(
    titel: String = "",
    symbol: ImageVector = Icons.AutoMirrored.Outlined.KeyboardArrowLeft,
    label: String = "Zurück",
    gesperrt: Boolean = false,
    aktion: () -> Unit,
    /** Lange Titel (etwa in Blaettern) duerfen umbrechen. */
    zeilen: Int = 1,
    rechts: @Composable RowScope.() -> Unit = {},
) {
    Box(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .padding(horizontal = Entwurf.rand - 4.dp)
            .padding(top = 8.dp, bottom = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            titel,
            style = Entwurf.headline,
            color = TcmTheme.farben.ink,
            maxLines = zeilen,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(horizontal = 96.dp).semantics { heading() },
        )
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            RunderKnopf(symbol, label, gesperrt = gesperrt, aktion = aktion)
            Spacer(Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = rechts)
        }
    }
}

/** Kopf eines Abschnitts: 21 fett, daneben grau ein Zusatz, rechts blau ein Verweis. */
@Composable
fun AbschnittKopf(
    titel: String,
    modifier: Modifier = Modifier,
    zusatz: String? = null,
    verweis: String? = null,
    zusatzRechts: Boolean = false,
    aktion: (() -> Unit)? = null,
) {
    val f = TcmTheme.farben
    Row(
        modifier.fillMaxWidth().padding(horizontal = 4.dp),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            titel,
            style = Entwurf.schrift(21.sp, FontWeight.Bold, (-0.3).sp),
            color = f.ink,
            // Dem Verweis die Breite für vollständige Wörter lassen.
            modifier = (if (verweis != null) Modifier.weight(1f) else Modifier).semantics { heading() },
        )
        if (zusatz != null && !zusatzRechts) {
            Text(zusatz, style = Entwurf.schrift(15.sp, FontWeight.Medium), color = f.ink2, modifier = Modifier.padding(bottom = 2.dp))
        }
        if (verweis == null) Spacer(Modifier.weight(1f))
        if (zusatz != null && zusatzRechts) {
            Text(zusatz, style = Entwurf.schrift(15.sp), color = f.ink2, maxLines = 1, modifier = Modifier.padding(bottom = 2.dp))
        }
        if (verweis != null && aktion != null) {
            Verweis(verweis, aktion = aktion)
        }
    }
}

/** Blauer Verweis rechts in einem Kopf ("Alle anzeigen"). */
@Composable
fun Verweis(text: String, bedienName: String? = null, aktion: () -> Unit) {
    Text(
        text,
        style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
        color = TcmTheme.farben.blueInk,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = aktion)
            .semantics { if (bedienName != null) contentDescription = bedienName }
            .padding(horizontal = 4.dp, vertical = 2.dp),
    )
}

/** Kleiner Kopf: 13 fett in Grossbuchstaben, daneben "· Zusatz". */
@Composable
fun KleinKopf(titel: String, modifier: Modifier = Modifier, zusatz: String? = null, rechts: String? = null, aktion: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Row(
        modifier.fillMaxWidth().padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            titel.uppercase(),
            style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp),
            color = f.ink2,
            modifier = Modifier.semantics { heading() },
        )
        if (zusatz != null) Text("· $zusatz", style = Entwurf.footnote, color = f.ink2)
        Spacer(Modifier.weight(1f))
        if (rechts != null && aktion != null) Verweis(rechts, aktion = aktion)
    }
}

// ---- Flaechen -----------------------------------------------------------------

/** Weisse Karte mit duennem Rand. */
@Composable
fun Karte(
    modifier: Modifier = Modifier,
    innen: Dp = 0.dp,
    radius: Dp = Entwurf.karte,
    flaeche: Color = TcmTheme.farben.surf,
    aktion: (() -> Unit)? = null,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val form = RoundedCornerShape(radius)
    Column(
        modifier
            .fillMaxWidth()
            .clip(form)
            .background(flaeche)
            .border(1.dp, TcmTheme.farben.line, form)
            .then(if (aktion != null) Modifier.clickable(role = Role.Button, onClick = aktion) else Modifier)
            .padding(innen),
        content = inhalt,
    )
}

/** Graue Flaeche (Hinweise, leere Zustaende). */
@Composable
fun GrauFlaeche(modifier: Modifier = Modifier, radius: Dp = 18.dp, inhalt: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier
            .fillMaxWidth()
            .background(TcmTheme.farben.chip, RoundedCornerShape(radius))
            .padding(16.dp),
        content = inhalt,
    )
}

/** Linie zwischen Zeilen, links eingerueckt. */
@Composable
fun Trennlinie(einzug: Dp = 16.dp) {
    Box(
        Modifier
            .padding(start = einzug)
            .fillMaxWidth()
            .height(1.dp)
            .background(TcmTheme.farben.line),
    )
}

enum class ZeilenEnde { PFEIL, EXTERN, KEINS }

/** Zeile einer Karte: Symbol, Titel, grau rechts ein Wert, dann Pfeil oder Extern-Symbol. */
@Composable
fun SymbolZeile(
    symbol: ImageVector,
    titel: String,
    neben: String? = null,
    farbe: Color = TcmTheme.farben.ink,
    ende: ZeilenEnde = ZeilenEnde.PFEIL,
    beschreibung: String? = null,
    aktion: (() -> Unit)? = null,
) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (aktion != null) Modifier.clickable(role = Role.Button, onClick = aktion) else Modifier)
            .then(if (beschreibung != null) Modifier.semantics(mergeDescendants = true) { contentDescription = beschreibung } else Modifier)
            .heightIn(min = 52.dp)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(symbol, contentDescription = null, tint = farbe, modifier = Modifier.size(22.dp))
        Text(titel, style = Entwurf.body, color = farbe, modifier = Modifier.weight(1f))
        if (neben != null) {
            Text(
                neben,
                style = Entwurf.subheadline,
                color = f.ink2,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 170.dp),
            )
        }
        when (ende) {
            ZeilenEnde.PFEIL -> Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = f.muted, modifier = Modifier.size(20.dp))
            ZeilenEnde.EXTERN -> Icon(Symbol.extern, null, tint = f.muted, modifier = Modifier.size(18.dp))
            ZeilenEnde.KEINS -> {}
        }
    }
}

// ---- Pillen ---------------------------------------------------------------------

enum class PillenTon { GRUEN, ROT, BLAU, GRAU, GOLD }

/** Kleine runde Marke: frei gruen, rot, blau, grau, gold. */
@Composable
fun Pille(text: String, ton: PillenTon = PillenTon.GRAU, punkt: Boolean = false, modifier: Modifier = Modifier) {
    val f = TcmTheme.farben
    val vorne = when (ton) {
        PillenTon.GRUEN -> f.greenInk
        PillenTon.ROT -> f.redInk
        PillenTon.BLAU -> f.blueInk
        PillenTon.GRAU -> f.ink2
        PillenTon.GOLD -> f.onGold
    }
    val hinten = when (ton) {
        PillenTon.GRUEN -> f.green.copy(alpha = 0.14f)
        PillenTon.ROT -> f.red.copy(alpha = 0.12f)
        PillenTon.BLAU -> f.blueSoft
        PillenTon.GRAU -> f.chip
        PillenTon.GOLD -> f.gold
    }
    Row(
        modifier
            .heightIn(min = 26.dp)
            .background(hinten, Kapsel)
            .padding(horizontal = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        if (punkt) Box(Modifier.size(6.dp).background(vorne, CircleShape))
        Text(text, style = Entwurf.schrift(13.sp, FontWeight.Bold), color = vorne, maxLines = 1)
    }
}

// ---- Eingaben -------------------------------------------------------------------

enum class FeldStil { RAHMEN, GRAU }

/**
 * Eingabefeld: weiss mit Rand (Formulare) oder grau ohne Rand. Der Name steht
 * im leeren Feld gross und gleitet beim Antippen klein nach oben ([FeldKasten]).
 * Gesperrt grau mit Schloss.
 */
@Composable
fun RahmenFeld(
    label: String,
    wert: String,
    aendern: (String) -> Unit,
    modifier: Modifier = Modifier,
    /** Beispiel, Format oder "Freiwillig"; steht dauerhaft unter dem Feld. */
    hinweis: String? = null,
    stil: FeldStil = FeldStil.RAHMEN,
    geheim: Boolean = false,
    gesperrt: Boolean = false,
    fehler: String? = null,
    tastatur: KeyboardOptions = KeyboardOptions.Default,
    /** Was TalkBack als Namen liest, wenn er vom Etikett abweicht. */
    bedienName: String = label,
    /** Fuer Autofill (Name, Telefon, neues Passwort). */
    inhaltsTyp: ContentType? = null,
    /** So viele Zeilen ist das Feld mindestens und hoechstens hoch; danach scrollt es. */
    zeilen: IntRange = 1..1,
) {
    val f = TcmTheme.farben
    val grau = stil == FeldStil.GRAU
    var zeigen by rememberSaveable { mutableStateOf(false) }
    FeldKasten(
        name = label,
        leer = wert.isEmpty(),
        modifier = modifier,
        bedienName = bedienName,
        inhaltsTyp = inhaltsTyp,
        flaeche = if (gesperrt || grau) f.chip else f.surf,
        rand = if (gesperrt || grau) null else f.rahmen,
        hoehe = if (grau) 56.dp else 58.dp,
        einzug = if (grau) 16.dp else 14.dp,
        gesperrt = gesperrt,
        hinweis = hinweis,
        fehler = fehler,
        rechts = when {
            gesperrt -> {
                { Icon(Icons.Outlined.Lock, contentDescription = null, tint = f.muted, modifier = Modifier.padding(horizontal = 8.dp).size(16.dp)) }
            }
            geheim -> {
                {
                    Box(
                        Modifier
                            .padding(end = 4.dp)
                            .size(48.dp)
                            .clip(CircleShape)
                            .clickable(role = Role.Button) { zeigen = !zeigen }
                            .semantics { contentDescription = if (zeigen) "Passwort verbergen" else "Passwort anzeigen" },
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(if (zeigen) AugeZuSymbol else AugeSymbol, contentDescription = null, tint = f.ink2, modifier = Modifier.size(20.dp))
                    }
                }
            }
            else -> null
        },
    ) { feld, dekoration ->
        val (stand, tippen) = rememberFeldstand(wert, aendern)
        BasicTextField(
            value = stand,
            onValueChange = tippen,
            modifier = feld,
            enabled = !gesperrt,
            singleLine = zeilen.last == 1,
            minLines = zeilen.first,
            maxLines = zeilen.last,
            textStyle = Entwurf.body.copy(color = if (gesperrt) f.ink2 else f.ink),
            visualTransformation = if (geheim && !zeigen) PasswordVisualTransformation() else VisualTransformation.None,
            keyboardOptions = if (geheim) tastatur.copy(keyboardType = KeyboardType.Password) else tastatur,
            cursorBrush = SolidColor(f.blue),
            decorationBox = dekoration,
        )
    }
}

/**
 * Text und Schreibmarke eines Felds. BasicTextField kann das auch selbst, merkt sich dabei aber eine Eingabe, die
 * `aendern` nicht angenommen hat ([Knopfvorgang.eingabe]), und verschluckt sie beim naechsten Mal.
 */
@Composable
internal fun rememberFeldstand(wert: String, aendern: (String) -> Unit): Pair<TextFieldValue, (TextFieldValue) -> Unit> {
    var stand by remember { mutableStateOf(TextFieldValue(wert)) }
    val zuletzt = remember { arrayOf(wert) }
    val jetzt = stand.copy(text = wert)
    SideEffect {
        zuletzt[0] = wert
        if (jetzt != stand) stand = jetzt
    }
    return jetzt to {
        stand = it
        // Gegen die letzte Eingabe, nicht gegen `wert`: Zwei schnelle kommen vor dem naechsten Bild.
        val anders = zuletzt[0] != it.text
        zuletzt[0] = it.text
        if (anders) aendern(it.text)
    }
}

/**
 * Felder nebeneinander, bei grosser Schrift untereinander: Eine Telefonnummer
 * passt dann nicht mehr in die halbe Breite. `breite` gibt jedem Feld seinen
 * Teil der Reihe, mit einem Wert fest (PLZ). Gehoert in eine Spalte.
 */
@Composable
fun FeldReihe(inhalt: @Composable (breite: (Dp?) -> Modifier) -> Unit) {
    if (grosseSchrift()) {
        inhalt { Modifier }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            inhalt { fest -> if (fest != null) Modifier.width(fest) else Modifier.weight(1f) }
        }
    }
}

/** Auswahl als gleich breite Felder (weiblich / maennlich / divers): gewaehlt hellblau mit blauem Rand. */
@Composable
fun <W> WahlFelder(
    optionen: List<Pair<W, String>>,
    auswahl: W?,
    waehlen: (W) -> Unit,
    modifier: Modifier = Modifier,
    gesperrt: Boolean = false,
) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for ((wert, text) in optionen) {
            val an = wert == auswahl
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 46.dp)
                    .clip(form)
                    .background(if (an) f.blueSoft else f.surf)
                    .border(if (an) 2.dp else 1.dp, if (an) f.blue else f.line2, form)
                    .clickable(enabled = !gesperrt, role = Role.RadioButton) { waehlen(wert) }
                    .semantics { selected = an },
                contentAlignment = Alignment.Center,
            ) {
                Text(text, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = if (an) f.blueInk else f.ink, maxLines = 1)
            }
        }
    }
}

/** Auswahl als runde Kapseln (Kategorie, Art): gewaehlt hellblau mit blauem Rand. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun <W> WahlKapseln(optionen: List<Pair<W, String>>, auswahl: W?, waehlen: (W) -> Unit, modifier: Modifier = Modifier) {
    val f = TcmTheme.farben
    FlowRow(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for ((wert, text) in optionen) {
            val an = wert == auswahl
            Box(
                Modifier
                    .heightIn(min = 40.dp)
                    .clip(Kapsel)
                    .background(if (an) f.blueSoft else f.surf)
                    .border(if (an) 2.dp else 1.dp, if (an) f.blue else f.line2, Kapsel)
                    .clickable(role = Role.RadioButton) { waehlen(wert) }
                    .semantics { selected = an }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (an) f.blueInk else f.ink)
            }
        }
    }
}

// ---- Knoepfe --------------------------------------------------------------------

enum class GrossStil { HAUPT, ZWEIT, TEXT, ROT }

/**
 * Grosser runder Knopf, 54 hoch: blau (haupt), hellblau (zweit), nur Text, rot.
 * Nach der Aktion Haken und Text. In einer [KnopfGruppe] kommt mit `bild` der
 * Vorgang dazu; dann zeigt der Knopf Laden und Fehler selbst.
 */
@Composable
fun GrossKnopf(
    titel: String,
    modifier: Modifier = Modifier,
    stil: GrossStil = GrossStil.HAUPT,
    laeuft: Boolean = false,
    gesperrt: Boolean = false,
    erledigt: Erledigt? = null,
    beschreibung: String? = null,
    /** Gesperrt antippbar: etwa zur Suche, wenn noch ein Mitspieler fehlt. */
    beiGesperrt: (() -> Unit)? = null,
    bild: Knopfbild? = null,
    aktion: () -> Unit,
) {
    val f = TcmTheme.farben
    val vorne = when (stil) {
        GrossStil.HAUPT, GrossStil.ROT -> f.onBrand
        GrossStil.ZWEIT, GrossStil.TEXT -> f.blueInk
    }
    val hinten = when (stil) {
        GrossStil.HAUPT -> f.blue
        GrossStil.ZWEIT -> f.blueSoft
        GrossStil.TEXT -> Color.Transparent
        GrossStil.ROT -> f.red
    }
    // Laeuft der eigene Vorgang oder steht sein Haken, behaelt der Knopf seine Farbe.
    val grau = gesperrt && !laeuft && bild?.vorgang?.gesperrt != true
    val besetzt = laeuft || erledigt != null
    val druck = rememberKnopfdruck(
        besetzt || (gesperrt && beiGesperrt == null),
        ruht = besetzt || gesperrt,
        haptik = stil != GrossStil.TEXT,
        vorgang = bild?.vorgang,
    )
    Box(
        modifier
            .fillMaxWidth()
            .heightIn(min = 54.dp)
            .druckbar(druck) {
                if (gesperrt) beiGesperrt?.invoke() else aktion()
            }
            .nachgeben(erledigt)
            .eintauchen(druck, Kapsel, erledigt?.hinten() ?: if (grau) f.chip else hinten, bild = bild, getoent = vorne.takeIf { stil == GrossStil.ZWEIT })
            .then(if (bild != null) Modifier.ladezustand(bild) else Modifier)
            .then(if (gesperrt) Modifier.semantics { disabled() } else Modifier)
            .then(if (beschreibung != null) Modifier.semantics { contentDescription = beschreibung } else Modifier)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (erledigt != null) {
            ErledigtInhalt(erledigt)
        } else if (bild != null) {
            Knopfaufschrift(titel, if (grau) f.muted else vorne, bild)
        } else {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (laeuft) CircularProgressIndicator(color = vorne, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                Text(titel, style = Entwurf.schrift(17.sp, FontWeight.Bold), color = if (grau) f.muted else vorne, textAlign = TextAlign.Center)
            }
        }
    }
}

/** Unten fest eine weisse Leiste mit Linie oben, darin die Hauptaktion. */
@Composable
fun FussLeiste(modifier: Modifier = Modifier, inhalt: @Composable ColumnScope.() -> Unit) {
    val f = TcmTheme.farben
    Column(
        modifier
            .fillMaxWidth()
            .background(f.bg)
            .drawBehind { drawLine(f.line, Offset(0f, 0f), Offset(size.width, 0f), 1.dp.toPx()) }
            .navigationBarsPadding()
            .padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        content = inhalt,
    )
}

enum class KreisArt { DU, ANDERE, FREI }

/** Runder Namenskreis: "Du" gelb mit Rand, andere hellblau, freie Plaetze gestrichelt. */
@Composable
fun NamensKreis(text: String = "", art: KreisArt = KreisArt.ANDERE, groesse: Dp = 30.dp) {
    val f = TcmTheme.farben
    val schrift = Entwurf.schrift((groesse.value * 0.4f).sp, FontWeight.Bold)
    when (art) {
        KreisArt.DU -> Box(
            Modifier.size(groesse).background(f.goldSoft, CircleShape).border(2.dp, f.gold, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Text(text.ifEmpty { "Du" }, style = schrift, color = f.goldInk, maxLines = 1) }
        KreisArt.ANDERE -> Box(
            Modifier.size(groesse).background(f.blueSoft, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Text(text, style = schrift, color = f.blueInk, maxLines = 1) }
        KreisArt.FREI -> {
            val strich = f.blue.copy(alpha = 0.7f)
            Box(
                Modifier.size(groesse).drawBehind {
                    val b = 1.5.dp.toPx()
                    drawCircle(
                        strich,
                        radius = size.minDimension / 2 - b / 2,
                        style = Stroke(width = b, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))),
                    )
                },
            )
        }
    }
}

/** Leerer Zustand als Karte: Symbol im hellblauen Kreis, fetter Satz, grauer Text, hellblauer Knopf. */
@Composable
fun LeerKarte(symbol: ImageVector, titel: String, text: String? = null, knopf: String? = null, aktion: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Karte {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 22.dp, vertical = 26.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(Modifier.padding(bottom = 4.dp).size(48.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                Icon(symbol, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
            }
            Text(titel, style = Entwurf.schrift(18.sp, FontWeight.Bold), color = f.ink, textAlign = TextAlign.Center)
            if (text != null) Text(text, style = Entwurf.schrift(15.sp), color = f.ink2, textAlign = TextAlign.Center)
            if (knopf != null && aktion != null) {
                Box(
                    Modifier
                        .padding(top = 6.dp)
                        .heightIn(min = 40.dp)
                        .knopf(Kapsel, f.blueSoft, klein = true, aktion = aktion)
                        .padding(horizontal = 18.dp),
                    contentAlignment = Alignment.Center,
                ) { Text(knopf, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.blueInk) }
            }
        }
    }
}

/** Datumskachel: oben klein Monat oder Wochentag ("DEZ", "DO"), darunter gross der Tag. */
@Composable
fun DatumKachel(oben: String, tag: String, groesse: Dp = 50.dp, grund: Color = TcmTheme.farben.blueSoft, leise: Boolean = false) {
    val f = TcmTheme.farben
    val gross = groesse >= 64.dp
    Column(
        Modifier
            .widthIn(min = groesse)
            .heightIn(min = groesse + 2.dp)
            .background(grund, RoundedCornerShape(12.dp))
            .padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(oben, style = Entwurf.schrift(if (gross) 13.sp else 11.sp, FontWeight.Bold), color = if (leise) f.muted else f.blueInk, maxLines = 1)
        Text(
            tag,
            style = Entwurf.schrift(if (gross) 34.sp else 20.sp, FontWeight.ExtraBold).copy(lineHeight = if (gross) 38.sp else 24.sp),
            color = if (leise) f.muted else f.ink,
            maxLines = 1,
        )
    }
}

/** Ein Ladefehler als Zeile wie im Entwurf: rot getoente Flaeche, rotes "!", rechts blau "Noch einmal". */
@Composable
fun FehlerKarte(text: String, laeuft: Boolean = false, erneut: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .background(f.red.copy(alpha = 0.1f), RoundedCornerShape(18.dp))
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(28.dp).background(f.red, CircleShape), contentAlignment = Alignment.Center) {
            Text("!", style = Entwurf.schrift(16.sp, FontWeight.Black), color = f.onBrand)
        }
        Text(text, style = Entwurf.subheadline, color = f.ink, modifier = Modifier.weight(1f))
        if (erneut != null) {
            Text(
                if (laeuft) "Lädt …" else "Noch einmal",
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                color = f.blueInk,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(enabled = !laeuft, role = Role.Button, onClick = erneut)
                    .padding(4.dp),
            )
        }
    }
}

/**
 * Reiter als Kapseln wie im Entwurf (ReiterWahl in iOS): graue Kapsel, die
 * Wahl als weisse Kapsel mit leichtem Schatten, die beim Wechsel hinueber
 * gleitet. Alle Reiter sind gleich breit, solange jeder Text genug Luft hat
 * (reiterBreiten). Fuer TalkBack eine Gruppe von Reitern.
 */
@Composable
fun <W> ReiterWahl(
    optionen: List<Pair<W, String>>,
    auswahl: W,
    modifier: Modifier = Modifier,
    beschriftung: String? = null,
    wahl: (W) -> Unit,
) {
    if (optionen.isEmpty()) return
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    val index = optionen.indexOfFirst { it.first == auswahl }.coerceAtLeast(0)
    val still = ruhig()
    val lage by animateFloatAsState(index.toFloat(), if (still) snap() else spring(dampingRatio = 0.85f, stiffness = 600f), label = "Reiter")
    val schatten = f.ink.copy(alpha = 0.12f)
    GedeckelteSchrift {
        BoxWithConstraints(
            modifier
                .fillMaxWidth()
                .background(f.chip, CircleShape)
                .padding(4.dp),
        ) {
            val schrift = Entwurf.schrift(15.sp, FontWeight.SemiBold)
            val messer = rememberTextMeasurer()
            val dichte = LocalDensity.current
            val texte = optionen.map { (_, text) -> with(dichte) { messer.measure(text, schrift, maxLines = 1).size.width.toDp() } }
            val breiten = reiterBreiten(texte, maxWidth)
            val von = lage.toInt().coerceIn(0, breiten.lastIndex)
            val nach = (von + 1).coerceAtMost(breiten.lastIndex)
            val anteil = (lage - von).coerceIn(0f, 1f)
            Box(
                Modifier
                    .offset(x = breiten.take(von).summe() + if (nach > von) breiten[von] * anteil else 0.dp)
                    .width(lerp(breiten[von], breiten[nach], anteil))
                    .height(40.dp)
                    .shadow(3.dp, CircleShape, ambientColor = schatten, spotColor = schatten)
                    .background(f.surf, CircleShape),
            )
            Row(
                Modifier
                    .selectableGroup()
                    .semantics { if (beschriftung != null) contentDescription = beschriftung },
            ) {
                optionen.forEachIndexed { i, (wert, text) ->
                    val an = wert == auswahl
                    Box(
                        Modifier
                            .width(breiten[i])
                            .heightIn(min = 40.dp)
                            .clip(CircleShape)
                            .selectable(selected = an, role = Role.Tab) {
                                if (!an) haptik.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                wahl(wert)
                            },
                        // Ohne Innenabstand: Die Luft steckt schon in der Breite, sonst fehlt sie dem Text, wenn es eng wird.
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text,
                            style = schrift,
                            color = f.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                        )
                    }
                }
            }
        }
    }
}

/** Gleich breite Reiter. Wird es einem Text dabei zu eng, bekommt jeder seine Textbreite und gleich viel Luft dazu (ReiterBreiten in iOS). */
internal fun reiterBreiten(texte: List<Dp>, gesamt: Dp, luft: Dp = 12.dp): List<Dp> {
    if (texte.isEmpty()) return emptyList()
    val gleich = gesamt / texte.size
    if (texte.all { it + luft * 2 <= gleich }) return texte.map { gleich }
    val rest = (gesamt - texte.summe()) / texte.size
    return texte.map { (it + rest).coerceAtLeast(0.dp) }
}

private fun List<Dp>.summe(): Dp = fold(0.dp) { a, b -> a + b }
