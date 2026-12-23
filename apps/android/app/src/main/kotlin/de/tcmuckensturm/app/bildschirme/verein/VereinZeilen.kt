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

import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Vereinsbild
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.veranstaltungsbild
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import java.time.Instant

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

/** Das Datum wie im Entwurf ohne Flaeche: klein blau der Monat, gross der Tag (DatumsKachel in iOS). */
@Composable
fun DatumsKachel(startsAt: String?, leise: Boolean = false) {
    val f = TcmTheme.farben
    val k = Veranstaltungen.eventDatumKachel(startsAt ?: "")
    // Feste Breite: Schrift gedeckelt wie in iOS (bis xLarge).
    GedeckelteSchrift {
        Column(Modifier.width(44.dp).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
            Text(k.monat.uppercase(), style = Entwurf.schrift(13.sp, FontWeight.Bold), color = if (leise) f.muted else f.blueInk, maxLines = 1)
            Text(
                k.tag,
                style = Entwurf.schrift(26.sp, FontWeight.ExtraBold).copy(fontFeatureSettings = "tnum"),
                color = if (leise) f.muted else f.ink,
            )
        }
    }
}

/** "+3 h": die Stunden, die ein Einsatz bringt. */
@Composable
fun StundenMarke(text: String) {
    val f = TcmTheme.farben
    Box(
        Modifier.heightIn(min = 26.dp).clip(Kapsel).background(f.blueSoft).padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Entwurf.schrift(14.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"), color = f.blueInk, maxLines = 1)
    }
}

/**
 * Eine Veranstaltung als Listenzeile (EventZeile in iOS): links das Datum,
 * daneben Titel, Zeit und Ort, darunter Plaetze oder Frist. Rechts der eigene
 * Stand - gelb heisst "deins" - oder bei Arbeitsdiensten die Stunden.
 * Im Reiter Arbeitsdienst: Pfeil rechts und die Stunden unter der Zeit.
 */
@Composable
fun EventZeile(e: MitgliedEvent, jetzt: Instant, arbeitsdienst: Boolean = false, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val vorbei = Veranstaltungen.eventVorbei(e, jetzt) || e.stand == "abgesagt"
    val marke = Veranstaltungen.eventMeineMarke(e, jetzt, false)
    val stunden = VereinLogik.einsatzStunden(e, vorbei)
    val zeile = if (arbeitsdienst && stunden != null) {
        if (e.mitAnmeldung == true) Veranstaltungen.eventBelegungText(e) else ""
    } else Veranstaltungen.eventKartenZeile(e, jetzt)
    Row(
        Modifier
            .fillMaxWidth()
            .tippbar(VereinLogik.kartenBeschreibung(e, jetzt), aktion = aktion)
            .padding(vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            DatumsKachel(e.beginn, leise = vorbei)
            if (!vorbei && !arbeitsdienst) {
                Vereinsbild(veranstaltungsbild(e), Modifier.width(60.dp).clip(RoundedCornerShape(8.dp)), format = 1.65f)
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(e.titel ?: "", style = Entwurf.schrift(18.sp, FontWeight.SemiBold).mitTrennung(), color = if (vorbei) f.ink2 else f.ink)
            Text(Veranstaltungen.eventKartenZeit(e), style = Entwurf.schrift(16.sp), color = f.ink2)
            if (arbeitsdienst && stunden != null) {
                Row(Modifier.padding(top = 3.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StundenMarke(stunden)
                    if (zeile.isNotEmpty()) Text(zeile, style = Entwurf.subheadline, color = f.ink2)
                }
            } else if (zeile.isNotEmpty()) {
                Text(zeile, style = Entwurf.subheadline, color = f.ink2)
            }
            if (marke != null) {
                val meins = e.meinStand == "angemeldet" && !vorbei
                val tinte = if (meins) f.goldInk else f.ink2
                Row(
                    Modifier.padding(top = 3.dp).clip(Kapsel).background(if (meins) f.goldSoft else f.chip)
                        .padding(horizontal = 11.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (meins || (e.meinStand == "wartend" && !vorbei)) {
                        Icon(if (meins) Icons.Filled.Check else Symbol.sanduhr, contentDescription = null, modifier = Modifier.size(15.dp), tint = tinte)
                    }
                    Text(marke.text, style = Entwurf.schrift(14.sp, FontWeight.SemiBold), color = tinte)
                }
            } else if (!arbeitsdienst && stunden != null) {
                StundenMarke(stunden)
            }
        }
        if (arbeitsdienst) ZeilenPfeil()
    }
}
