/*
 * Meine & offene Spiele - die zweite Sicht im Tab Plaetze
 * (SpieleBildschirm.swift der iOS-App)
 *
 * Beantwortet zwei Fragen: wann spiele ich, und wo fehlt noch jemand?
 * "Deine Termine" aus my_bookings, "Offene Spiele" aus open_matches. Beide
 * laden fuer sich: schlaegt einer fehl, steht dort der Fehler, und der andere
 * bleibt gefuellt.
 *
 * Ein eigener Termin oeffnet dieselbe Karte wie im Belegungsplan
 * (Buchungsblatt): Stornieren, Austragen und Mitspieler laufen dort.
 * "Mitspielen" ruft join_booking. Kommt man ueber "Mitspielen" oder "Alle
 * anzeigen" von Home, stehen die offenen Spiele oben (U75).
 */

package de.tcmuckensturm.app.bildschirme.plaetze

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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.FehlerGruppe
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.GruppenTrenner
import de.tcmuckensturm.app.bildschirme.GruppenZeile
import de.tcmuckensturm.app.bildschirme.Knopf
import de.tcmuckensturm.app.bildschirme.Knopfgroesse
import de.tcmuckensturm.app.bildschirme.Knopfstufe
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.tippbar
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Groesse
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Startseite
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// ---- Daten und Modell -------------------------------------------------------------------

/** Woher die Spiele kommen; in der App Startdaten und Platzdaten, in den Tests eine Attrappe. */
interface SpieleQuelle {
    suspend fun meineBuchungen(): List<MeineBuchung>

    suspend fun offeneSpiele(): List<OffenesSpiel>

    /** join_booking */
    suspend fun spieleMit(bookingId: String): PlatzErgebnis
}

data class SpieleInhalt(
    val meine: Abschnitt<List<MeineBuchung>>,
    val offen: Abschnitt<List<OffenesSpiel>>,
)

class SpieleModell(
    private val quelle: SpieleQuelle,
    val uhr: () -> Instant = Instant::now,
    private val bereich: CoroutineScope? = null,
    /** Mit Taktgeber (alle 30 Sekunden); die Bildschirmfotos zeichnen ohne. */
    val live: Boolean = true,
) : ViewModel() {
    private val scope: CoroutineScope get() = bereich ?: viewModelScope

    var inhalt by mutableStateOf<SpieleInhalt?>(null)
    var laedt by mutableStateOf(true)
    var aktualisiert by mutableStateOf(false)

    /** Eine Aktion nach der anderen. */
    var laeuft by mutableStateOf(false)

    /** Rueckmeldung nach "Mitspielen" (Snackbar des Tabs). */
    var meldung by mutableStateOf<Hinweis?>(null)

    suspend fun laden() {
        inhalt = coroutineScope {
            val meine = async { Abschnitt.von { quelle.meineBuchungen() } }
            val offen = async { Abschnitt.von { quelle.offeneSpiele() } }
            SpieleInhalt(meine.await(), offen.await())
        }
        laedt = false
    }

    /** Herunterziehen und "Erneut versuchen": mit Kreis. */
    fun vonHand() {
        scope.launch {
            aktualisiert = true
            try {
                laden()
            } finally {
                aktualisiert = false
            }
        }
    }

    fun still() {
        scope.launch { laden() }
    }

    fun mitspielen(o: OffenesSpiel) {
        if (laeuft) return
        scope.launch {
            laeuft = true
            try {
                val r = quelle.spieleMit(o.bookingId)
                meldung = Hinweis(r.ok, r.meldung)
                if (r.ok) laden()
            } finally {
                laeuft = false
            }
        }
    }
}

// ---- Ansicht ------------------------------------------------------------------------------

/**
 * Die Abschnitte der Spiele-Sicht, unter Kopf und Segment des Tabs.
 * `oeffnen` laedt den Tag des Termins und oeffnet dort die Karte.
 */
@Composable
fun SpieleAbschnitte(s: SpieleModell, offeneZuerst: Boolean, zuBelegung: () -> Unit, oeffnen: (MeineBuchung) -> Unit) {
    val f = TcmTheme.farben
    val d = s.inhalt
    if (d == null) {
        if (s.laedt) {
            Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = f.muted)
            }
        } else {
            Gruppe(Modifier.padding(top = Abstand.gruppe)) {
                GruppenZeile("Die Spiele konnten nicht geladen werden.", titelFarbe = f.muted, erste = true)
            }
        }
        return
    }
    // Taktgeber: "Mitspielen" verschwindet mit Spielbeginn, "läuft" erscheint, "Heute" wird zu "Morgen".
    var jetzt by remember(d) { mutableStateOf(s.uhr()) }
    if (s.live) {
        LaunchedEffect(Unit) {
            while (true) {
                delay(30_000)
                jetzt = s.uhr()
            }
        }
    }
    val eigene = SpieleLogik.eigene(d.meine.wert.orEmpty())
    for (a in SpieleLogik.abschnitte(offeneZuerst)) {
        when (a) {
            SpieleAbschnitt.MEINE -> DeineTermine(d.meine, jetzt, s, zuBelegung, oeffnen)
            SpieleAbschnitt.OFFEN -> OffeneSpieleListe(d.offen, eigene, jetzt, s, zuBelegung)
        }
    }
}

@Composable
private fun DeineTermine(
    termine: Abschnitt<List<MeineBuchung>>,
    jetzt: Instant,
    s: SpieleModell,
    zuBelegung: () -> Unit,
    oeffnen: (MeineBuchung) -> Unit,
) {
    val f = TcmTheme.farben
    val liste = SpieleLogik.termine(termine.wert.orEmpty(), jetzt)
    GruppenKopf("Deine Termine", zusatz = if (liste.isEmpty()) null else SpieleLogik.terminZaehler(liste.size))
    termine.fehler?.let {
        FehlerGruppe(it, s.aktualisiert, s::vonHand)
        return
    }
    Gruppe {
        if (liste.isEmpty()) {
            GruppenZeile("Für dich steht gerade nichts an.", titelFarbe = f.muted, erste = true)
            GruppenZeile("Freie Plätze ansehen", titelFarbe = f.blueInk, aktion = zuBelegung)
        }
        liste.forEachIndexed { i, b ->
            if (i > 0) GruppenTrenner()
            TerminZeile(b, jetzt) { oeffnen(b) }
        }
    }
    if (liste.isNotEmpty()) GruppenFuss("Tippe auf ein Spiel für Mitspieler, Bearbeiten oder Stornieren.")
}

/** Ein eigener Termin: gross die Zeit, rechts der gelbe Marker ("deins"); ein Tippen oeffnet die Karte. */
@Composable
private fun TerminZeile(b: MeineBuchung, jetzt: Instant, oeffnen: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .tippbar(SpieleLogik.terminLabel(b, jetzt), aktion = oeffnen)
            .padding(start = Abstand.gruppenRand, end = 8.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    HomeLogik.zeitSpanne(b),
                    style = TcmSchrift.rolle(Schrift.Rolle.summe).copy(fontSize = 20.sp, fontFeatureSettings = "tnum"),
                    color = f.ink,
                    maxLines = 1,
                    modifier = Modifier.weight(1f),
                )
                if (SpieleLogik.laeuft(b, jetzt)) {
                    Text("läuft", style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.muted)
                } else {
                    // Gelb heisst "deins": das selbst gebuchte Spiel und das, bei dem man eingetragen ist.
                    DeinMarker(if (b.binBucher == true) "Dein Spiel" else "Du bist dabei")
                }
            }
            Text(
                Startseite.dayLabel(b.startsAt, jetzt),
                style = TcmSchrift.rolle(Schrift.Rolle.nebentext).copy(fontWeight = Schrift.gewichtHalbfett),
                color = f.ink2,
            )
            Text(
                "${SpieleLogik.terminTitel(b)} · ${SpieleLogik.terminZeile(b)}",
                style = TcmSchrift.rolle(Schrift.Rolle.nebentext),
                color = f.muted,
            )
        }
        ZeilenPfeil()
    }
}

@Composable
private fun OffeneSpieleListe(
    offen: Abschnitt<List<OffenesSpiel>>,
    eigene: Set<String>,
    jetzt: Instant,
    s: SpieleModell,
    zuBelegung: () -> Unit,
) {
    val f = TcmTheme.farben
    val liste = offen.wert.orEmpty()
    GruppenKopf("Offene Spiele", zusatz = "Mitspieler gesucht")
    offen.fehler?.let {
        FehlerGruppe(it, s.aktualisiert, s::vonHand)
        return
    }
    Gruppe {
        if (liste.isEmpty()) {
            GruppenZeile(
                "Gerade sucht niemand Mitspieler. Wenn du selbst buchst, schalte „Mitspieler gesucht“ ein – dann steht dein Spiel hier.",
                titelFarbe = f.muted,
                erste = true,
            )
            GruppenZeile("Platz buchen", titelFarbe = f.blueInk, aktion = zuBelegung)
        }
        liste.forEachIndexed { i, o ->
            if (i > 0) GruppenTrenner()
            OffeneSpielZeile(o, eigene, jetzt, s.laeuft) { s.mitspielen(o) }
        }
    }
    if (liste.isNotEmpty()) GruppenFuss("Hier fehlt noch jemand. Ein Tipp genügt.")
}

/** Ein offenes Spiel: wann, Platz und Besetzung, wer sucht; rechts "Mitspielen" oder "Du bist dabei". */
@Composable
private fun OffeneSpielZeile(o: OffenesSpiel, eigene: Set<String>, jetzt: Instant, laeuft: Boolean, mitspielen: () -> Unit) {
    val f = TcmTheme.farben
    val text = SpieleLogik.offenesSpielText(o, eigene)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Groesse.zeile)
            .padding(horizontal = Abstand.gruppenRand, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(
            Modifier
                .weight(1f)
                .semantics(mergeDescendants = true) {},
            verticalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            Text(
                HomeLogik.offenesSpielWann(o, jetzt),
                style = TcmSchrift.rolle(Schrift.Rolle.wichtigeZeile).copy(fontFeatureSettings = "tnum"),
                color = f.ink,
                maxLines = 1,
                modifier = Modifier.semantics { heading() },
            )
            Text(SpieleLogik.ortUndBesetzung(o), style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.ink2)
            Text(text.kopf, style = TcmSchrift.rolle(Schrift.Rolle.nebentext), color = f.muted)
            HomeLogik.offenesSpielFilter(o)?.let {
                Text(
                    it,
                    style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein).copy(fontWeight = Schrift.gewichtHalbfett),
                    color = f.blueInk,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.clearAndSetSemantics { contentDescription = "Nur für $it" },
                )
            }
            text.dabei?.let { Text(it, style = TcmSchrift.rolle(Schrift.Rolle.nebentextKlein), color = f.muted) }
        }
        if (o.binDabei == true) {
            DeinMarker("Du bist dabei")
        } else if (SpieleLogik.darfMitspielen(o, eigene, jetzt)) {
            Knopf(
                "Mitspielen",
                stufe = Knopfstufe.ZWEIT,
                groesse = Knopfgroesse.KLEIN,
                breit = false,
                gesperrt = laeuft,
                beschreibung = SpieleLogik.mitspielenLabel(o, jetzt),
                aktion = mitspielen,
            )
        }
    }
}
