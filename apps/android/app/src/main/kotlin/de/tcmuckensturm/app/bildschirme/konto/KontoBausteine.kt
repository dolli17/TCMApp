/*
 * Bausteine des Konto-Tabs
 *
 * Wie Bildschirme/Konto/KontoBausteine.swift der iOS-App: Nachbauten der
 * Bausteine unten in konto.tsx (Gruppe, Zeile, Eintrag, Marke) und der
 * Formularteile (stil.feld, stil.hinweisFehler, Segmente). Masse wie dort,
 * Farben und Groessen aus den Tokens.
 *
 * Karte, leise Schrift und Fehlerzeile kommen aus bildschirme/Bausteine.kt.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.runtime.getValue
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.bildschirme.karte

// ---- Schrift ---------------------------------------------------------------

// ---- Gruppen und Zeilen -----------------------------------------------------

/** Eine Liste in einer Karte. */
@Composable
fun KontoGruppe(modifier: Modifier = Modifier, inhalt: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().karte(padding = 0.dp), content = inhalt)
}

// ---- Formular ---------------------------------------------------------------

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
