/*
 * Der Rahmen der Anmeldeseiten (AnmeldeSeite.swift, Entwurf "anmelden")
 *
 * Zwei Formen wie in iOS: mittig mit dem Vereinslogo (Anmelden) oder
 * linksbuendig mit Logo bzw. rundem Zurueck (Passwort vergessen, Passwort
 * festlegen). Darunter graue Felder, unten Datenschutz und Impressum. Dazu
 * [MittelSeite] fuer Seiten mit grossem Bild in der Mitte (Postfach, Link
 * abgelaufen, Kein Zugang, freigeschaltet).
 */

package de.tcmuckensturm.app.bildschirme.anmeldung

import de.tcmuckensturm.app.bildschirme.VereinsLogo
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.FussLeiste
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.rotate
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.offset
import androidx.compose.runtime.staticCompositionLocalOf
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
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicSecureTextField
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.TextObfuscationMode
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.AugeSymbol
import de.tcmuckensturm.app.bildschirme.AugeZuSymbol
import de.tcmuckensturm.app.bildschirme.FeldFehler
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.clip
import androidx.compose.material3.Icon
import androidx.compose.foundation.layout.size
import androidx.compose.ui.semantics.error
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.math.max

/** Datenschutz und Impressum unter den Anmeldeseiten; ohne Webadresse (lokal, Tests) null. */
data class Rechtliches(val datenschutz: String, val impressum: String)

val LocalRechtliches = staticCompositionLocalOf<Rechtliches?> { null }

enum class AnmeldeStil { MITTE, LINKS }

@Composable
fun AnmeldeSeite(
    titel: String,
    unterzeile: String? = null,
    stil: AnmeldeStil = AnmeldeStil.MITTE,
    zurueck: (() -> Unit)? = null,
    /** Unten fest, etwa der eine Knopf ("Link anfordern"). */
    fuss: (@Composable ColumnScope.() -> Unit)? = null,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    val links = LocalUriHandler.current
    val rechtliches = LocalRechtliches.current
    Column(Modifier.fillMaxSize().background(f.bg).imePadding()) {
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState()),
        ) {
            Column(
                Modifier
                    .align(Alignment.CenterHorizontally)
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .then(if (fuss == null) Modifier.navigationBarsPadding() else Modifier)
                    .padding(start = 20.dp, end = 20.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                horizontalAlignment = if (stil == AnmeldeStil.MITTE) Alignment.CenterHorizontally else Alignment.Start,
            ) {
                if (stil == AnmeldeStil.MITTE) KopfMitte(titel, unterzeile) else KopfLinks(titel, unterzeile, zurueck)
                Column(Modifier.fillMaxWidth().padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(12.dp), content = inhalt)
                if (rechtliches != null) {
                    Row(
                        Modifier.fillMaxWidth().padding(top = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RechtsVerweis("Datenschutz") { links.openUri(rechtliches.datenschutz) }
                        Text("·", style = Entwurf.footnote, color = f.muted, modifier = Modifier.clearAndSetSemantics {})
                        RechtsVerweis("Impressum") { links.openUri(rechtliches.impressum) }
                    }
                }
            }
        }
        if (fuss != null) FussLeiste(inhalt = fuss)
    }
}

@Composable
private fun RechtsVerweis(text: String, aktion: () -> Unit) {
    Box(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = aktion), contentAlignment = Alignment.Center) {
        Text(text, style = Entwurf.footnote, color = TcmTheme.farben.muted)
    }
}

@Composable
private fun KopfMitte(titel: String, unterzeile: String?) {
    val f = TcmTheme.farben
    Column(
        Modifier.fillMaxWidth().padding(top = 70.dp, bottom = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        VereinsLogo(Modifier.width(200.dp).padding(bottom = 18.dp))
        Text(
            titel,
            style = Entwurf.schrift(28.sp, FontWeight.ExtraBold).copy(lineHeight = 33.sp),
            color = f.ink,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        if (unterzeile != null) Text(unterzeile, style = Entwurf.schrift(16.sp), color = f.ink2, textAlign = TextAlign.Center)
    }
}

@Composable
private fun KopfLinks(titel: String, unterzeile: String?, zurueck: (() -> Unit)?) {
    val f = TcmTheme.farben
    Column(Modifier.fillMaxWidth().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (zurueck != null) {
            Box(Modifier.offset(x = (-6).dp).padding(bottom = 10.dp)) {
                RunderKnopf(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, "Zurück", groesse = 36.dp, aktion = zurueck)
            }
        } else {
            VereinsLogo(Modifier.width(130.dp).padding(bottom = 18.dp))
        }
        Text(
            titel,
            style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).copy(lineHeight = 35.sp),
            color = f.ink,
            modifier = Modifier.semantics { heading() },
        )
        if (unterzeile != null) Text(unterzeile, style = Entwurf.schrift(16.sp), color = f.ink2)
    }
}

/**
 * Anmeldefeld wie AnmeldeFeld in iOS: graues Feld, die Beschriftung als
 * Platzhalter; mit `etikett` steht sie klein darueber, sobald etwas
 * eingetragen ist. Mit `passwort` verdeckt es die Eingabe und traegt rechts
 * das Auge. `inhaltsTyp` sagt dem Autofill-Dienst, was hier hingehoert.
 * Ein Fehler steht rot unter dem Feld.
 */
@Composable
fun AnmeldeFeld(
    beschriftung: String,
    zustand: TextFieldState,
    inhaltsTyp: ContentType,
    modifier: Modifier = Modifier,
    /** Fuer TalkBack, wenn die Beschriftung allein nicht reicht ("Noch einmal"). */
    bedienName: String = beschriftung,
    passwort: Boolean = false,
    tastatur: KeyboardType = if (passwort) KeyboardType.Password else KeyboardType.Text,
    absenden: ImeAction = ImeAction.Next,
    beimAbsenden: (() -> Unit)? = null,
    etikett: Boolean = false,
    @Suppress("UNUSED_PARAMETER") erste: Boolean = false,
    fehler: String? = null,
) {
    val f = TcmTheme.farben
    var sichtbar by rememberSaveable { mutableStateOf(false) }
    val stil = Entwurf.body.copy(color = f.ink)
    val feldModifier = Modifier
        .heightIn(min = 24.dp)
        .semantics {
            contentType = inhaltsTyp
            contentDescription = bedienName
            if (fehler != null) error(fehler)
        }
    val tasten = KeyboardOptions(
        capitalization = KeyboardCapitalization.None,
        autoCorrectEnabled = false,
        keyboardType = tastatur,
        imeAction = absenden,
    )
    val platzhalter: @Composable (@Composable () -> Unit) -> Unit = { feld ->
        Box(contentAlignment = Alignment.CenterStart) {
            if (zustand.text.isEmpty()) Text(beschriftung, style = stil, color = f.muted, maxLines = 1)
            feld()
        }
    }

    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .background(f.chip, RoundedCornerShape(14.dp))
                .padding(start = 16.dp, end = if (passwort) 4.dp else 16.dp, top = 6.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                if (etikett && zustand.text.isNotEmpty()) {
                    Text(beschriftung, style = Entwurf.caption, color = f.ink2, modifier = Modifier.clearAndSetSemantics {})
                }
                if (passwort) {
                    BasicSecureTextField(
                        state = zustand,
                        modifier = Modifier.fillMaxWidth().then(feldModifier),
                        textStyle = stil,
                        cursorBrush = SolidColor(f.blue),
                        textObfuscationMode = if (sichtbar) TextObfuscationMode.Visible else TextObfuscationMode.RevealLastTyped,
                        keyboardOptions = tasten,
                        onKeyboardAction = beimAbsenden?.let { aktion -> { aktion() } },
                        decorator = { feld -> platzhalter(feld) },
                    )
                } else {
                    BasicTextField(
                        state = zustand,
                        modifier = Modifier.fillMaxWidth().then(feldModifier),
                        textStyle = stil,
                        cursorBrush = SolidColor(f.blue),
                        lineLimits = TextFieldLineLimits.SingleLine,
                        keyboardOptions = tasten,
                        onKeyboardAction = beimAbsenden?.let { aktion -> { aktion() } },
                        decorator = { feld -> platzhalter(feld) },
                    )
                }
            }
            if (passwort) PasswortSchalter(sichtbar, { sichtbar = !sichtbar })
        }
        if (fehler != null) FeldFehler(fehler, Modifier.padding(horizontal = 4.dp))
    }
}

/** Das Auge am Passwortfeld (U31), in muted. Die Beschriftung sagt, was ein Tippen tut. */
@Composable
private fun PasswortSchalter(sichtbar: Boolean, umschalten: () -> Unit, modifier: Modifier = Modifier) {
    Box(
        modifier
            .size(48.dp)
            .clip(CircleShape)
            .clickable(role = Role.Switch, onClick = umschalten)
            .semantics {
                contentDescription = "Passwort anzeigen"
                stateDescription = if (sichtbar) "Ein" else "Aus"
            },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            if (sichtbar) AugeZuSymbol else AugeSymbol,
            contentDescription = null,
            tint = TcmTheme.farben.muted,
            modifier = Modifier.size(22.dp),
        )
    }
}

/** Leiser Verweis in Blau, etwa "Passwort vergessen?" */
@Composable
fun LeiserVerweis(text: String, rechts: Boolean = false, aktion: () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = if (rechts) Alignment.CenterEnd else Alignment.Center) {
        Box(
            Modifier
                .heightIn(min = 48.dp)
                .clickable(role = Role.Button, onClick = aktion)
                .padding(horizontal = 4.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(text, style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = TcmTheme.farben.blueInk)
        }
    }
}

/** Hinweis: Fehler in redInk auf roter Toenung, Erfolg in greenInk, mit Symbol. */
@Composable
fun AnmeldeHinweis(text: String, ok: Boolean = false) {
    val f = TcmTheme.farben
    val tinte = if (ok) f.greenInk else f.redInk
    Row(
        Modifier
            .fillMaxWidth()
            .background((if (ok) f.green else f.red).copy(alpha = 0.1f), RoundedCornerShape(14.dp))
            .padding(14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(if (ok) Icons.Filled.CheckCircle else Icons.Filled.Warning, contentDescription = null, tint = tinte, modifier = Modifier.size(18.dp))
        Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = tinte)
    }
}

/** "Noch kein Mitglied? Antrag stellen" - Text in muted, der Verweis in Blau, oeffnet den Browser. */
@Composable
fun AnmeldeFusszeile(text: String, verweis: String, ziel: String, modifier: Modifier = Modifier) {
    val f = TcmTheme.farben
    val links = LocalUriHandler.current
    Row(
        modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, style = Entwurf.subheadline, color = f.muted)
        Box(
            Modifier
                .heightIn(min = 48.dp)
                .clickable(role = Role.Button) { links.openUri(ziel) },
            contentAlignment = Alignment.Center,
        ) {
            Text(verweis, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.blueInk)
        }
    }
}

// ---- Mittelseite ------------------------------------------------------------------

/**
 * Seite mit grossem Bild in der Mitte (MittelSeite in iOS): oben optional
 * Zurueck, mittig Bild, Titel und Text, unten fest die Knoepfe.
 */
@Composable
fun MittelSeite(
    titel: String,
    text: AnnotatedString,
    zurueck: (() -> Unit)? = null,
    bild: @Composable () -> Unit,
    mitte: @Composable ColumnScope.() -> Unit = {},
    unten: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .fillMaxSize()
            .background(f.bg)
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        if (zurueck != null) {
            Box(Modifier.padding(horizontal = 12.dp).padding(top = 4.dp)) {
                RunderKnopf(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, "Zurück", aktion = zurueck)
            }
        }
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
        ) {
            Box(Modifier.padding(bottom = 16.dp).clearAndSetSemantics {}) { bild() }
            Text(
                titel,
                style = Entwurf.schrift(28.sp, FontWeight.ExtraBold, (-0.4).sp).copy(lineHeight = 33.sp),
                color = f.ink,
                textAlign = TextAlign.Center,
                modifier = Modifier.semantics { heading() },
            )
            Text(text, style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp), color = f.ink2, textAlign = TextAlign.Center)
            mitte()
        }
        Column(
            Modifier.widthIn(max = 520.dp).fillMaxWidth().align(Alignment.CenterHorizontally).padding(horizontal = 20.dp).padding(bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            content = unten,
        )
    }
}

/** Die Bilder der Mittelseiten, aus den eigenen Symbolen zusammengesetzt. */
object MittelBild {
    @Composable
    fun Postfach() {
        val f = TcmTheme.farben
        Box(Modifier.size(200.dp, 160.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(144.dp).background(f.blueSoft, CircleShape))
            Icon(Symbol.brief, null, tint = f.blue, modifier = Modifier.size(80.dp))
            Icon(Symbol.papierflieger, null, tint = f.blueInk, modifier = Modifier.offset((-58).dp, (-52).dp).size(34.dp))
            Box(Modifier.offset(62.dp, (-48).dp)) { Ball() }
        }
    }

    @Composable
    fun Abgelaufen() {
        val f = TcmTheme.farben
        Box(Modifier.size(200.dp, 160.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(144.dp).background(f.red.copy(alpha = 0.1f), CircleShape))
            Icon(Symbol.brief, null, tint = f.line2, modifier = Modifier.size(80.dp))
            Box(Modifier.offset(50.dp, (-42).dp).size(44.dp).background(f.bg, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Symbol.uhr, null, tint = f.red, modifier = Modifier.size(30.dp))
            }
        }
    }

    @Composable
    fun KeinZugang() {
        val f = TcmTheme.farben
        Box(Modifier.size(200.dp, 160.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(144.dp).background(f.chip, CircleShape))
            Icon(Symbol.person, null, tint = f.line2, modifier = Modifier.size(76.dp))
            Box(Modifier.offset(46.dp, 40.dp).size(44.dp).background(f.red, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Close, null, tint = Color.White, modifier = Modifier.size(22.dp))
            }
        }
    }

    @Composable
    fun Freigeschaltet() {
        val f = TcmTheme.farben
        Box(Modifier.size(220.dp, 170.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(140.dp).background(f.blueSoft, CircleShape))
            Box(Modifier.size(92.dp).background(f.blue, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(44.dp))
            }
            Box(Modifier.offset(74.dp, (-56).dp)) { Ball() }
            Icon(Icons.Filled.Add, null, tint = f.blue, modifier = Modifier.offset((-94).dp, (-8).dp).size(18.dp))
            Icon(Icons.Filled.Add, null, tint = f.gold, modifier = Modifier.offset(96.dp, (-12).dp).size(18.dp))
            Box(Modifier.offset((-74).dp, 36.dp).size(9.dp).background(f.blueInk, CircleShape))
            Box(Modifier.offset(40.dp, (-82).dp).size(7.dp).background(f.blueInk, CircleShape))
            Box(Modifier.offset((-76).dp, (-60).dp).rotate(20f).size(9.dp).background(f.gold, RoundedCornerShape(2.dp)))
            Box(Modifier.offset(84.dp, 30.dp).rotate(20f).size(9.dp).background(f.blue, RoundedCornerShape(2.dp)))
        }
    }

    @Composable
    private fun Ball() {
        val f = TcmTheme.farben
        Box(Modifier.size(34.dp).background(f.gold, CircleShape), contentAlignment = Alignment.Center) {
            Icon(Symbol.tennisball, null, tint = f.onGold, modifier = Modifier.size(20.dp))
        }
    }
}
