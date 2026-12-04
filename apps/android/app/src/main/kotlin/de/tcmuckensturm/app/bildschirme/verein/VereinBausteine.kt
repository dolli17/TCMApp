/*
 * Bausteine des Tabs Verein
 *
 * Gegenstuecke zu Bausteine.swift, KontoBausteine.swift und den Bausteinen
 * in VereinBildschirm.swift der iOS-App: Kopf mit Segmenten, Karte,
 * Fehlerzeile, Leerzustand, Marke, Zaehlknoepfe, Knoepfe, Hinweis und die
 * Meldung unten (Kapsel wie in iOS). Vorerst nur hier; sobald andere Tabs
 * dieselben brauchen, ziehen sie in ein gemeinsames Paket.
 */

package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.bildschirme.RollendeZahl
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.Role
import androidx.compose.runtime.getValue
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.clickable
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Avatar
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.SeitenKopf
import de.tcmuckensturm.app.bildschirme.Rueckmeldung
import de.tcmuckensturm.app.bildschirme.Segment
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.EventTon

// ---- Kopf --------------------------------------------------------------------

/**
 * Oben in jedem Reiter wie im Entwurf: gross "Verein" mit der Glocke,
 * darunter die drei Reiter als Kapseln. `glocke` ist in der App die Glocke
 * aus `nachrichten`, in den Bildschirmfotos nur ihr Knopf.
 */
@Composable
fun VereinKopf(
    reiter: VereinReiter,
    @Suppress("UNUSED_PARAMETER") name: MeinName?,
    wechsle: (VereinReiter) -> Unit,
    glocke: @Composable () -> Unit,
) {
    Column(Modifier.padding(bottom = Abstand.xs), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        SeitenKopf("Verein") { glocke() }
        ReiterWahl(VereinReiter.entries.map { it to it.label }, reiter, beschriftung = "Bereich", wahl = wechsle)
    }
}

// ---- Texte ------------------------------------------------------------

/** Titel in einer Karte ("Anmelden", "Du bist angemeldet"); Abschnitte der Seite nehmen Kopfzeile. */
@Composable
fun Abschnitt(titel: String, modifier: Modifier = Modifier) {
    Text(
        titel,
        style = TcmSchrift.display(Schrift.gewichtHalbfett, Schrift.titel, (-0.2).sp),
        color = TcmTheme.farben.ink,
        modifier = modifier.semantics { heading() },
    )
}

/** .marke-klein in den Toenen von EVENT_KIND_TON */
@Composable
fun MarkeKlein(text: String, ton: EventTon) {
    val f = TcmTheme.farben
    val (grund, tinte) = when (ton) {
        EventTon.BLAU -> f.blueSoft to f.blueInk
        // Gelb ist "deins" vorbehalten; die Art einer Veranstaltung bleibt neutral.
        EventTon.GELB -> f.chip to f.ink2
        EventTon.GRUEN -> f.green.copy(alpha = 0.16f) to f.greenInk
        EventTon.GRAU -> f.chip to f.ink2
        EventTon.ROT -> f.red.copy(alpha = 0.14f) to f.redInk
    }
    Text(
        text,
        style = TcmSchrift.text(Schrift.gewichtHalbfett, Schrift.klein),
        color = tinte,
        modifier = Modifier.clip(CircleShape).background(grund).padding(vertical = 3.dp, horizontal = 8.dp),
    )
}

// ---- Knoepfe -------------------------------------------------------------------

internal val MinusSymbol: ImageVector by lazy {
    // Material hat im Grundsatz kein Minus; ein Strich in der Breite des Plus.
    ImageVector.Builder("Minus", 24.dp, 24.dp, 24f, 24f).apply {
        addPath(
            pathData = addPathNodes("M19,13H5v-2h14v2z"),
            fill = SolidColor(Color.Black),
        )
    }.build()
}

/**
 * Minus, Zahl, Plus in einer umrandeten Kapsel wie im Entwurf; gewaehlt
 * (Zahl ueber 0) mit blauem Rand. Getraenke und Begleitpersonen.
 */
@Composable
fun MengenKapsel(
    menge: Int,
    weniger: String,
    mehr: String,
    zahlBeschreibung: String,
    minusAus: Boolean,
    plusAus: Boolean,
    zahlFarbe: Color = if (menge > 0) TcmTheme.farben.blueInk else TcmTheme.farben.muted,
    aendern: (Int) -> Unit,
) {
    val f = TcmTheme.farben
    val gewaehlt = menge > 0
    val rand by animateColorAsState(if (gewaehlt) f.blue else f.line2, label = "rand")
    Row(
        Modifier.height(40.dp).border(if (gewaehlt) 2.dp else 1.dp, rand, CircleShape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MengenKnopf(false, weniger, minusAus) { aendern(-1) }
        RollendeZahl(
            "$menge",
            Entwurf.schrift(17.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum", textAlign = TextAlign.Center),
            zahlFarbe,
            Modifier.widthIn(min = 20.dp).semantics { contentDescription = zahlBeschreibung },
        )
        MengenKnopf(true, mehr, plusAus) { aendern(1) }
    }
}

@Composable
private fun MengenKnopf(plus: Boolean, beschriftung: String, aus: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .size(width = 38.dp, height = 40.dp)
            .clip(CircleShape)
            .clickable(enabled = !aus, role = Role.Button, onClick = aktion)
            .semantics { contentDescription = beschriftung },
        contentAlignment = Alignment.Center,
    ) {
        Icon(if (plus) Icons.Filled.Add else MinusSymbol, contentDescription = null, tint = if (aus) f.line2 else f.blueInk, modifier = Modifier.size(18.dp))
    }
}

// ---- Meldung -------------------------------------------------------------------

/** Was nach einer Handlung unten erscheint (ToastMeldung in iOS). Die Nummer macht gleiche Texte unterscheidbar. */
data class Meldungstext(val ok: Boolean, val text: String, val nummer: Long = System.nanoTime())

/**
 * Die Meldung als Kapsel unten (bestaetigung in iOS): Erfolg verschwindet von
 * selbst (GetraenkeAnsicht), ein Fehler bleibt, bis man sie antippt.
 */
@Composable
fun Meldungsleiste(meldung: Meldungstext, schliessen: () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Rueckmeldung(meldung.text, meldung.ok, schliessen = schliessen)
    }
}
