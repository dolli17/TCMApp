/*
 * Die Benachrichtigungen (NachrichtenListe.tsx)
 *
 * Wie NachrichtenListe.swift der iOS-App: nach Tagen gruppiert
 * (groupNotifications), je Art ein rundes Symbol (notificationSymbol),
 * relative Zeit. Nach dem Entwurf "hell und luftig": Ungelesenes auf
 * Hellblau, Gelesenes auf Weiss, durchgehende Zeilen.
 *
 * Gelesen markiert wird beim Oeffnen. Die Hervorhebung bleibt aber stehen,
 * bis "Alle als gelesen" sie wegnimmt - sonst saehe niemand, was neu war.
 */

package de.tcmuckensturm.app.bildschirme.nachrichten

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.grosseSchrift
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.konto.LocalZuMannschaft
import de.tcmuckensturm.app.bildschirme.konto.MannschaftLogik
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.NotificationSymbol
import de.tcmuckensturm.kern.Startseite
import java.time.Instant

/** Symbol je Art der Nachricht */
fun symbolBild(symbol: NotificationSymbol): ImageVector = when (symbol) {
    NotificationSymbol.PLATZ -> Symbol.tennisball
    NotificationSymbol.STORNO -> Icons.Outlined.Close
    NotificationSymbol.GELD -> Symbol.euro
    NotificationSymbol.PERSON -> Symbol.person
    NotificationSymbol.GLOCKE -> Symbol.glocke
}

/**
 * @param zuVeranstaltung Nennt eine Nachricht eine Veranstaltung, fuehrt ein Tippen dorthin.
 */
@Composable
fun NachrichtenListe(
    liste: List<Benachrichtigung>,
    alleGesehen: Boolean,
    jetzt: Instant = Instant.now(),
    zuVeranstaltung: (String) -> Unit,
) {
    val f = TcmTheme.farben
    if (liste.isEmpty()) {
        // Derselbe Satz wie auf Start und im Web (U76).
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 40.dp)
                .padding(top = 140.dp, bottom = 80.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(Modifier.size(64.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Symbol.glocke, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(28.dp))
            }
            Text(
                "Keine Neuigkeiten.",
                style = Entwurf.schrift(19.sp, FontWeight.Bold),
                color = f.ink,
                modifier = Modifier.padding(top = 4.dp),
            )
            Text(
                "Hier erscheint, wenn jemand mitspielt, eine Buchung sich ändert oder im Verein etwas ansteht.",
                style = Entwurf.subheadline,
                color = f.ink2,
                textAlign = TextAlign.Center,
            )
        }
        return
    }
    // Reihenfolge der Ungelesenen: "Alle als gelesen" wischt sie nacheinander weiss.
    val ungelesen = liste.filter { it.readAt == null }.map { it.id }
    Column(Modifier.fillMaxWidth()) {
        for (gruppe in Startseite.groupNotifications(liste, jetzt)) {
            Text(
                gruppe.label.uppercase(),
                style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp),
                color = f.ink2,
                modifier = Modifier
                    .padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 6.dp)
                    .semantics { heading() },
            )
            gruppe.items.forEachIndexed { i, n ->
                val neu = n.readAt == null && !alleGesehen
                if (i > 0) {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .background(if (neu) f.blueSoft else f.bg)
                            .padding(start = 72.dp)
                            .height(1.dp)
                            .background(if (neu) f.bg else f.line),
                    )
                }
                val rang = ungelesen.indexOf(n.id)
                NachrichtZeile(
                    n = n,
                    neu = n.readAt == null && !alleGesehen,
                    jetzt = jetzt,
                    hervorheben = true,
                    wisch = if (rang >= 0) rang to alleGesehen else null,
                    zuVeranstaltung = zuVeranstaltung,
                )
            }
        }
    }
}

/** Je Art Symbolfarbe und Grund: Plaetze blau, Absage rot, Geld gruen, Personen und Allgemeines hellblau. */
@Composable
private fun symbolFarben(s: NotificationSymbol): Pair<Color, Color> {
    val f = TcmTheme.farben
    return when (s) {
        NotificationSymbol.PLATZ -> f.blue to f.blueSoft
        NotificationSymbol.STORNO -> f.redInk to f.red.copy(alpha = 0.12f)
        NotificationSymbol.GELD -> f.greenInk to f.green.copy(alpha = 0.14f)
        NotificationSymbol.PERSON, NotificationSymbol.GLOCKE -> f.blueInk to f.blueSoft
    }
}

/**
 * Eine Nachricht: rundes Symbol, Titel und Zeit, darunter der Text, ggf. "Zur Veranstaltung ›".
 *
 * @param hervorheben Auf der Liste liegt Neues auf Hellblau; ohne nur das Symbol.
 * @param wisch Ungelesen: Platz in der Reihe und ob "Alle als gelesen" getippt ist.
 */
@Composable
fun NachrichtZeile(
    n: Benachrichtigung,
    neu: Boolean,
    jetzt: Instant,
    hervorheben: Boolean = true,
    zeilen: Int? = null,
    wisch: Pair<Int, Boolean>? = null,
    zuVeranstaltung: (String) -> Unit,
) {
    val f = TcmTheme.farben
    val ziel = Startseite.notificationZiel(n.eventId)
    // Ohne Veranstaltung: Hinweise zur Mannschaft fuehren auf den Bildschirm Mannschaft.
    val zuMannschaft = LocalZuMannschaft.current.takeIf { ziel == null && MannschaftLogik.istMannschaftsNachricht(n.kind) }
    val tippen: (() -> Unit)? = when {
        ziel != null -> { { zuVeranstaltung(ziel.eventId) } }
        zuMannschaft != null -> zuMannschaft
        else -> null
    }
    val wohin = if (ziel != null) "Öffnet die Veranstaltung" else "Öffnet die Mannschaft"
    val label = HomeLogik.nachrichtLabel(n, neu, jetzt)
    val symbol = Startseite.notificationSymbol(n.kind ?: "")
    val (farbe, grund) = symbolFarben(symbol)
    // Hellblau, ueber das von links Weiss wischt - je Zeile etwas spaeter, wie ein Stapel.
    val still = ruhig()
    val weiss by animateFloatAsState(
        if (wisch?.second == true || (wisch == null && !neu)) 1f else 0f,
        if (still) snap() else tween(350, delayMillis = (minOf(wisch?.first ?: 0, 12)) * 150),
        label = "Wisch",
    )
    val hellblau = f.blueSoft
    val weissFarbe = f.bg
    Row(
        Modifier
            .fillMaxWidth()
            .drawBehind {
                if (hervorheben) {
                    drawRect(hellblau)
                    drawRect(weissFarbe, size = size.copy(width = size.width * weiss))
                }
            }
            .then(if (tippen != null) Modifier.clickable(role = Role.Button, onClick = tippen) else Modifier)
            .clearAndSetSemantics {
                contentDescription = if (tippen != null) "$label. $wohin" else label
                if (tippen != null) {
                    role = Role.Button
                    onClick { tippen(); true }
                }
            }
            .padding(vertical = 14.dp, horizontal = Entwurf.rand),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Box(
            Modifier
                .size(42.dp)
                .clip(CircleShape)
                // Auf Hellblau traegt eine hellblaue Kachel nicht: dort weiss.
                .background(if (neu && grund == f.blueSoft) f.surf else grund),
            contentAlignment = Alignment.Center,
        ) {
            Icon(symbolBild(symbol), contentDescription = null, tint = farbe, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            val titel = @Composable { breite: Modifier ->
                Text(
                    n.title ?: "",
                    style = Entwurf.schrift(17.sp, if (neu) FontWeight.Bold else FontWeight.SemiBold).mitTrennung(),
                    color = f.ink,
                    maxLines = if (zeilen != null) 2 else Int.MAX_VALUE,
                    overflow = TextOverflow.Ellipsis,
                    modifier = breite,
                )
            }
            val zeit = @Composable {
                Text(
                    Startseite.relativeTimeLabel(n.createdAt, jetzt),
                    style = Entwurf.schrift(13.sp, if (neu) FontWeight.SemiBold else FontWeight.Normal),
                    color = if (neu) f.blueInk else f.muted,
                    maxLines = 1,
                )
            }
            // Bei grosser Schrift steht die Zeit unter dem Titel, sonst bricht er mitten im Wort.
            if (grosseSchrift()) {
                titel(Modifier)
                zeit()
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                    titel(Modifier.weight(1f))
                    Box(Modifier.padding(top = 3.dp)) { zeit() }
                }
            }
            Text(
                n.body ?: "",
                style = Entwurf.subheadline,
                color = f.ink2,
                maxLines = zeilen ?: Int.MAX_VALUE,
                overflow = TextOverflow.Ellipsis,
            )
            if (tippen != null) {
                Text(
                    if (ziel != null) "Zur Veranstaltung ›" else "Zur Mannschaft ›",
                    style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                    color = f.blueInk,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
        }
    }
}
