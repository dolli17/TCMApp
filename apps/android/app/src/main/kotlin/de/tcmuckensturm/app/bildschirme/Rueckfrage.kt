/*
 * Rueckfrage und Rueckmeldung im iOS-Stil
 *
 * docs/design/ios-stil.md, Abschnitt 2: Eine Rueckfrage ist ein Aktionsblatt von
 * unten (confirmationDialog in iOS) mit der Aktion - zerstoerend in Rot - und
 * "Abbrechen" darunter, keine Material-AlertDialog mit Textknoepfen. Eine
 * Rueckmeldung nach einer Handlung ist eine Kapsel unten ueber dem Inhalt
 * (bestaetigung in Gruppenliste.swift): Grund surf mit Schatten, Symbol und
 * Text in greenInk bzw. redInk, kein volles Farbfeld, kein Schliessen-Kreuz.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SnackbarData
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarVisuals
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Schrift

// ---- Rueckfrage -------------------------------------------------------------------

/**
 * Die Rueckfrage als Aktionsblatt von unten. `gefahr` setzt die Aktion in Rot
 * (Abmelden, Austreten, Fortfahren mit anderem Konto); sonst steht sie in
 * blueInk. Daneben tippen oder die Zurueck-Geste bricht ab wie "Abbrechen".
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Rueckfrage(
    titel: String,
    aktion: String,
    bestaetigen: () -> Unit,
    abbrechen: () -> Unit,
    nachricht: String? = null,
    gefahr: Boolean = true,
    abbrechenText: String = "Abbrechen",
) {
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = abbrechen,
        sheetState = zustand,
        containerColor = androidx.compose.ui.graphics.Color.Transparent,
        dragHandle = null,
    ) {
        RueckfrageInhalt(titel, aktion, bestaetigen, abbrechen, nachricht, gefahr, abbrechenText)
    }
}

/** Der Inhalt des Aktionsblatts ohne das Sheet drumherum (auch fuer die Tests). */
@Composable
fun RueckfrageInhalt(
    titel: String,
    aktion: String,
    bestaetigen: () -> Unit,
    abbrechen: () -> Unit,
    nachricht: String? = null,
    gefahr: Boolean = true,
    abbrechenText: String = "Abbrechen",
) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = Abstand.gruppenRand, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.fillMaxWidth().clip(form).background(f.surf)) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    titel,
                    style = TcmSchrift.text(Schrift.gewichtHalbfett, 13.sp),
                    color = f.muted,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.semantics { heading() },
                )
                if (nachricht != null) {
                    Text(nachricht, style = TcmSchrift.text(Schrift.gewichtNormal, 13.sp), color = f.muted, textAlign = TextAlign.Center)
                }
            }
            HorizontalDivider(color = f.line2)
            Aktionszeile(aktion, if (gefahr) f.redInk else f.blueInk, halbfett = false, aktion = bestaetigen)
        }
        Column(Modifier.fillMaxWidth().clip(form).background(f.surf)) {
            Aktionszeile(abbrechenText, f.blueInk, halbfett = true, aktion = abbrechen)
        }
    }
}

@Composable
private fun Aktionszeile(text: String, farbe: androidx.compose.ui.graphics.Color, halbfett: Boolean, aktion: () -> Unit) {
    Text(
        text,
        style = TcmSchrift.text(if (halbfett) Schrift.gewichtHalbfett else Schrift.gewichtNormal, 17.sp),
        color = farbe,
        textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clickable(role = Role.Button, onClick = aktion)
            .padding(horizontal = 16.dp, vertical = 17.dp),
    )
}

// ---- Rueckmeldung -----------------------------------------------------------------

/**
 * Die Rueckmeldung als Kapsel: Grund surf mit Schatten, Symbol und Text in
 * greenInk (Erfolg) bzw. redInk (Fehler). Antippen schliesst sie; TalkBack
 * liest sie vor.
 */
@Composable
fun Rueckmeldung(text: String, ok: Boolean, modifier: Modifier = Modifier, textModifier: Modifier = Modifier, schliessen: () -> Unit = {}) {
    val f = TcmTheme.farben
    // Einzeilig eine Kapsel. Mehr Zeilen behalten etwa diese Rundung, sonst schnitten die Ecken in den Text.
    val form = RoundedCornerShape(with(LocalDensity.current) { 12.dp + 15.sp.toDp() })
    val schatten = TcmTheme.schatten.schwebend
    val tinte = if (ok) f.greenInk else f.redInk
    Row(
        modifier
            .shadow(schatten.elevation, form, ambientColor = schatten.farbe, spotColor = schatten.farbe)
            .background(f.surf, form)
            .clip(form)
            .clickable(onClickLabel = "Meldung schließen", onClick = schliessen)
            .padding(horizontal = 16.dp, vertical = 12.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (ok) {
            ZeichnenderHaken(tinte, 18.dp, dauer = 180, verzug = 0)
        } else {
            Icon(Icons.Filled.Warning, contentDescription = null, tint = tinte, modifier = Modifier.size(18.dp))
        }
        Text(text, textModifier, style = TcmSchrift.text(Schrift.gewichtHalbfett, 15.sp), color = tinte)
    }
}

/**
 * Inhalt eines SnackbarHost als Rueckmeldung. Material-Snackbars gelten als
 * Erfolg, ausser die Visuals sagen ueber [RueckmeldungVisuals] etwas anderes.
 * Passt der Text nicht ins Fenster (grosse Schrift, Tastatur), scrollt er.
 */
@Composable
fun RueckmeldungAusSnackbar(daten: SnackbarData) {
    val ok = (daten.visuals as? RueckmeldungVisuals)?.ok ?: true
    Rueckmeldung(daten.visuals.message, ok, textModifier = Modifier.verticalScroll(rememberScrollState())) { daten.dismiss() }
}

/** Snackbar-Daten mit der Angabe, ob es ein Erfolg oder ein Fehler ist. */
class RueckmeldungVisuals(override val message: String, val ok: Boolean) : SnackbarVisuals {
    override val actionLabel: String? = null
    override val withDismissAction = false
    override val duration = if (ok) SnackbarDuration.Short else SnackbarDuration.Long
}
