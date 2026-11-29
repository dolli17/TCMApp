/*
 * Zeilen des Tabs Verein im iOS-Stil (docs/design/ios-stil.md, Abschnitt 2)
 *
 * Gegenstuecke zu EventKarte.swift (EventZeile, DatumsKachel) und dem
 * Mengen-Stepper in GetraenkeAnsicht.swift der iOS-App. Eine Veranstaltung
 * ist eine Zeile in einer Gruppe: links das Datum wie das Kalender-Symbol,
 * daneben Titel, Zeit und Ort, rechts der eigene Stand oder bei
 * Arbeitsdiensten die Stunden, die es gibt.
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import java.time.Instant

/** Einzug der Trennlinie unter einer Zeile mit Datumskachel: Rand, Kachel 46, Abstand 14. */
private val KachelEinzug = Abstand.gruppenRand + 46.dp + 14.dp

/** Der Ladekreis ohne Gruppe (Leer / Fehler / Laden, Abschnitt 2). */
@Composable
fun Ladekreis() {
    Box(
        Modifier
            .fillMaxWidth()
            .padding(top = 40.dp),
        contentAlignment = Alignment.Center,
    ) {
        CircularProgressIndicator(color = TcmTheme.farben.muted)
    }
}

/** Das Datum wie das Kalender-Symbol: oben der Monat auf Blau, darunter gross der Tag (46×50, Radius 10). */
@Composable
fun DatumsKachel(startsAt: String?, leise: Boolean = false) {
    val f = TcmTheme.farben
    val k = Veranstaltungen.eventDatumKachel(startsAt ?: "")
    val form = RoundedCornerShape(Radius.datumskachel)
    // Feste Kachel: Schrift gedeckelt wie in iOS (bis xLarge).
    GedeckelteSchrift {
        Column(
            Modifier
                .size(width = 46.dp, height = 50.dp)
                .clip(form)
                .background(f.surf)
                .border(1.dp, f.line2, form)
                .clearAndSetSemantics {},
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                k.monat.uppercase(),
                style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontSize = 11.sp, fontWeight = Schrift.gewichtFett),
                color = f.onBrand,
                textAlign = TextAlign.Center,
                maxLines = 1,
                modifier = Modifier
                    .fillMaxWidth()
                    .background(if (leise) f.muted else f.blue)
                    .padding(vertical = 1.dp),
            )
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Text(
                    k.tag,
                    style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontSize = 20.sp, fontFeatureSettings = "tnum"),
                    color = if (leise) f.muted else f.ink,
                )
            }
        }
    }
}

/**
 * Eine Veranstaltung als Zeile einer Gruppe (EventZeile in iOS). `erste`
 * laesst die Trennlinie darueber weg. Gelb heisst "deins": die eigene Anmeldung.
 */
@Composable
fun EventZeile(e: MitgliedEvent, jetzt: Instant, erste: Boolean, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val vorbei = Veranstaltungen.eventVorbei(e, jetzt) || e.status == "cancelled"
    val marke = Veranstaltungen.eventMeineMarke(e, jetzt, false)
    val zeile = Veranstaltungen.eventKartenZeile(e, jetzt)
    val stunden = VereinLogik.einsatzStunden(e, vorbei)
    val beschreibung = VereinLogik.kartenBeschreibung(e, jetzt)
    Column(Modifier.fillMaxWidth()) {
        if (!erste) GruppenTrenner(KachelEinzug)
        Row(
            Modifier
                .fillMaxWidth()
                .tippbar(beschreibung, aktion = aktion)
                .heightIn(min = Groesse.zeile)
                .padding(start = Abstand.gruppenRand, end = 8.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            DatumsKachel(e.startsAt, leise = vorbei)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(e.title ?: "", style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).mitTrennung(), color = if (vorbei) f.ink2 else f.ink)
                Text(Veranstaltungen.eventKartenZeit(e), style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.ink2)
                if (zeile.isNotEmpty()) {
                    Text(zeile, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted)
                }
            }
            when {
                e.meinStatus == "registered" && marke != null -> DeinMarker(marke.text)
                marke != null -> Text(
                    marke.text,
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontWeight = Schrift.gewichtHalbfett),
                    color = f.muted,
                )
                stunden != null -> Text(
                    stunden,
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontWeight = Schrift.gewichtFett, fontFeatureSettings = "tnum"),
                    color = f.blueInk,
                    modifier = Modifier
                        .clip(Kapsel)
                        .background(f.blueSoft)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
            }
            ZeilenPfeil()
        }
    }
}

// ---- Mengen-Stepper ----------------------------------------------------------------

private val MinusSymbol: ImageVector by lazy {
    // Material hat im Grundsatz kein Minus; ein Strich in der Breite des Plus.
    ImageVector.Builder("Minus", 24.dp, 24.dp, 24f, 24f).apply {
        addPath(pathData = addPathNodes("M19,13H5v-2h14v2z"), fill = SolidColor(Color.Black))
    }.build()
}

/**
 * Der Mengen-Stepper aus iOS: ohne Menge ein gefuelltes Plus in blue, mit
 * Menge eine blueSoft-Kapsel −/Zahl/+. Die Knoepfe sind 44 × 44 (in iOS 40 × 36;
 * Android haelt die Mindestgroesse fuer Tippziele ein).
 */
@Composable
fun MengenStepper(name: String, menge: Int, gesperrt: Boolean, maximum: Int, aendern: (Int) -> Unit) {
    val f = TcmTheme.farben
    if (menge <= 0) {
        Box(
            Modifier
                .size(44.dp)
                .clip(Kapsel)
                .clickable(enabled = !gesperrt, role = Role.Button) { aendern(1) }
                .semantics { contentDescription = "$name: eins mehr" }
                .alpha(if (gesperrt) 0.4f else 1f),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.AddCircle, contentDescription = null, tint = f.blue, modifier = Modifier.size(30.dp))
        }
        return
    }
    Row(
        Modifier
            .clip(Kapsel)
            .background(f.blueSoft),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StepperKnopf(MinusSymbol, "$name: eins weniger", gesperrt) { aendern(-1) }
        Text(
            "$menge",
            style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"),
            color = f.blueInk,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .widthIn(min = 22.dp)
                .semantics { contentDescription = "$menge gewählt, noch nicht eingetragen" },
        )
        StepperKnopf(Icons.Filled.Add, "$name: eins mehr", gesperrt || menge >= maximum) { aendern(1) }
    }
}

@Composable
private fun StepperKnopf(symbol: ImageVector, beschriftung: String, aus: Boolean, aktion: () -> Unit) {
    Box(
        Modifier
            .size(44.dp)
            .clickable(enabled = !aus, role = Role.Button, onClick = aktion)
            .semantics { contentDescription = beschriftung }
            .alpha(if (aus) 0.4f else 1f),
        contentAlignment = Alignment.Center,
    ) {
        Icon(symbol, contentDescription = null, tint = TcmTheme.farben.blueInk, modifier = Modifier.size(18.dp))
    }
}
