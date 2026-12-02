/*
 * Bausteine des Konto-Tabs
 *
 * Wie Bildschirme/Konto/KontoBausteine.swift der iOS-App: Nachbauten der
 * Bausteine unten in konto.tsx (Gruppe, Zeile, Eintrag, Verweis, Marke,
 * Statusmarke) und der Formularteile (stil.feld, stil.hinweisFehler,
 * Segmente, BlattKopf). Masse wie dort, Farben und Groessen aus den Tokens.
 *
 * Karte, leise Schrift und Fehlerzeile kommen aus bildschirme/Bausteine.kt.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.karte
import de.tcmuckensturm.app.bildschirme.leise
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Schrift

// ---- Schrift ---------------------------------------------------------------

// ---- Gruppen und Zeilen -----------------------------------------------------

/** Abschnittskopf "Abrechnung", "Einstellungen" (stil.abschnitt) */
@Composable
fun KontoAbschnitt(titel: String) {
    Text(
        titel,
        style = TcmSchrift.display(Schrift.gewichtHalbfett, Schrift.titel, (-0.2).sp),
        color = TcmTheme.farben.ink,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = Abstand.abschnitt - Abstand.m)
            .semantics { heading() },
    )
}

/** Eine Liste in einer Karte; die Zeilen trennt je eine KontoLinie. */
@Composable
fun KontoGruppe(modifier: Modifier = Modifier, inhalt: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().karte(padding = 0.dp), content = inhalt)
}

/** Die Trennlinie zwischen zwei Zeilen einer Gruppe. */
@Composable
fun KontoLinie() {
    Box(Modifier.fillMaxWidth().height(1.dp).background(TcmTheme.farben.line))
}

@Composable
private fun Pfeil() {
    Icon(
        Icons.AutoMirrored.Outlined.KeyboardArrowRight,
        contentDescription = null,
        tint = TcmTheme.farben.muted,
        modifier = Modifier.size(20.dp),
    )
}

/** Ein Verweis ins Web oder eine Handlung ("Abmelden" in rot). */
@Composable
fun KontoVerweis(titel: String, rot: Boolean = false, pfeil: Boolean = false, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = if (pfeil) 56.dp else 52.dp)
            .clickable(role = Role.Button, onClick = aktion)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            titel,
            style = TcmSchrift.text(if (rot) Schrift.gewichtFett else Schrift.gewichtHalbfett, 15.5.sp),
            color = if (rot) f.redInk else f.ink,
            modifier = Modifier.weight(1f),
        )
        if (pfeil) Pfeil()
    }
}

/** Der Stand einer Forderung - zurueckgebucht in rot, denn da muss das Mitglied etwas tun. */
@Composable
fun StatusmarkeAnsicht(marke: Statusmarke) {
    val f = TcmTheme.farben
    val (grund, schrift) = when (marke.ton) {
        // Ein Stand, kein "deins": hellblau statt gelb.
        Statusmarke.Ton.GOLD -> f.blueSoft to f.blueInk
        Statusmarke.Ton.ROT -> f.red.copy(alpha = 0.14f) to f.redInk
        Statusmarke.Ton.GRAU -> f.surf2 to f.ink2
    }
    Box(
        Modifier
            .padding(top = 5.dp)
            .heightIn(min = 22.dp)
            .background(grund, CircleShape)
            .padding(horizontal = 8.dp, vertical = 2.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(marke.text, style = TcmSchrift.display(Schrift.gewichtHalbfett, Schrift.klein), color = schrift)
    }
}

// ---- Formular ---------------------------------------------------------------

/**
 * Auswahl nebeneinander als Segment-Schalter von iOS oder, mit `untereinander`,
 * als Gruppe mit einer Zeile je Wert und blauem Haken an der gewaehlten.
 * Fuer TalkBack eine Gruppe von Optionsfeldern.
 */
@Composable
fun <W> KontoSegmente(
    optionen: List<Pair<W, String>>,
    gewaehlt: W?,
    modifier: Modifier = Modifier,
    /** Wofuer die Wahl ist ("Erscheinungsbild", "Geschlecht"); TalkBack nennt es zur Gruppe. */
    beschriftung: String? = null,
    untereinander: Boolean = false,
    gesperrt: Boolean = false,
    wahl: (W) -> Unit,
) {
    if (!untereinander) {
        Segment(optionen, gewaehlt, modifier, beschriftung, gesperrt, Role.RadioButton, wahl = wahl)
        return
    }
    Gruppe(
        modifier
            .semantics { if (beschriftung != null) contentDescription = beschriftung }
            .selectableGroup(),
    ) {
        optionen.forEachIndexed { i, (wert, label) ->
            HakenZeile(label, wert == gewaehlt, { wahl(wert) }, erste = i == 0, aus = gesperrt)
        }
    }
}

/** Titel und Schliessen oben in einem Blatt (BlattKopf in Blatt.tsx). */
@Composable
fun BlattKopf(titel: String, zu: () -> Unit) {
    val f = TcmTheme.farben
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            titel,
            style = TcmSchrift.display(Schrift.gewichtFett, 30.sp, (-0.6).sp).copy(lineHeight = 34.sp),
            color = f.ink,
            modifier = Modifier.weight(1f).semantics { heading() },
        )
        Spacer(Modifier.width(Abstand.s))
        Box(
            Modifier
                .size(44.dp)
                .background(f.surf2, CircleShape)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = zu)
                .semantics { contentDescription = "Schließen" },
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Outlined.Close, contentDescription = null, tint = f.ink, modifier = Modifier.size(20.dp))
        }
    }
}

/** Ein Saeulenbau fuer "Bankverbindung & Mandat" - im Grundsatz der Symbole fehlt er (account_balance). */
val BankSymbol: ImageVector by lazy {
    ImageVector.Builder("Bank", 24.dp, 24.dp, 24f, 24f).path(fill = SolidColor(Color.Black)) {
        moveTo(4f, 10f); verticalLineToRelative(7f); horizontalLineToRelative(3f); verticalLineToRelative(-7f); close()
        moveTo(10f, 10f); verticalLineToRelative(7f); horizontalLineToRelative(3f); verticalLineToRelative(-7f); close()
        moveTo(16f, 10f); verticalLineToRelative(7f); horizontalLineToRelative(3f); verticalLineToRelative(-7f); close()
        moveTo(2f, 22f); horizontalLineToRelative(19f); verticalLineToRelative(-3f); horizontalLineTo(2f); close()
        moveTo(11.5f, 1f); lineTo(2f, 6f); verticalLineToRelative(2f); horizontalLineToRelative(19f); verticalLineTo(6f); close()
    }.build()
}

/** Ein Tennisball fuer "Tennis" - im Grundsatz der Symbole fehlt er (sports_tennis). */
val TennisSymbol: ImageVector by lazy {
    ImageVector.Builder("Tennis", 24.dp, 24.dp, 24f, 24f)
        .path(stroke = SolidColor(Color.Black), strokeLineWidth = 2f) {
            // Der Ball
            moveTo(12f, 3f); arcToRelative(9f, 9f, 0f, true, true, 0f, 18f); arcToRelative(9f, 9f, 0f, true, true, 0f, -18f); close()
            // Die beiden Naehte
            moveTo(5.6f, 5.6f); curveTo(9.2f, 9.2f, 9.2f, 14.8f, 5.6f, 18.4f)
            moveTo(18.4f, 5.6f); curveTo(14.8f, 9.2f, 14.8f, 14.8f, 18.4f, 18.4f)
        }.build()
}

/** Zwei Koepfe fuer "Mannschaft" - im Grundsatz der Symbole fehlt er (groups). */
val MannschaftSymbol: ImageVector by lazy {
    ImageVector.Builder("Mannschaft", 24.dp, 24.dp, 24f, 24f)
        .path(stroke = SolidColor(Color.Black), strokeLineWidth = 2f) {
            // Vorne: Kopf und Schultern
            moveTo(9f, 4f); arcToRelative(3.5f, 3.5f, 0f, true, true, 0f, 7f); arcToRelative(3.5f, 3.5f, 0f, true, true, 0f, -7f); close()
            moveTo(2.5f, 20f); curveTo(2.5f, 16.2f, 5.4f, 14f, 9f, 14f); curveTo(12.6f, 14f, 15.5f, 16.2f, 15.5f, 20f)
            // Dahinter: der zweite Spieler
            moveTo(15.5f, 4.3f); arcToRelative(3.2f, 3.2f, 0f, false, true, 0f, 6.4f)
            moveTo(17.5f, 14.2f); curveTo(19.9f, 14.8f, 21.5f, 16.8f, 21.5f, 20f)
        }.build()
}
