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

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import de.tcmuckensturm.app.bildschirme.DatumKachel
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.GrauFlaeche
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KreisArt
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.NamensKreis
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Platzplan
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
            val m = meine.await()
            SpieleInhalt(m, offen.await().let { o -> o.wert?.let { Abschnitt.Wert(SpieleLogik.abgleich(it, m.wert.orEmpty())) } ?: o })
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
                val r = quelle.spieleMit(o.belegungId)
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
fun SpieleAbschnitte(
    s: SpieleModell,
    offeneZuerst: Boolean,
    zuBelegung: () -> Unit,
    spiel: String? = null,
    /** Der eigene Name, um sich unter den Mitspielern nicht selbst zu zeigen. */
    ich: MeinName? = null,
    oeffnen: (MeineBuchung) -> Unit,
) {
    val f = TcmTheme.farben
    val d = s.inhalt
    if (d == null) {
        if (s.laedt) {
            Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = f.muted)
            }
        } else {
            GrauFlaeche { Text("Die Spiele konnten nicht geladen werden.", style = Entwurf.body, color = f.ink2) }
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
    Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(28.dp)) {
        for (a in SpieleLogik.abschnitte(offeneZuerst)) {
            when (a) {
                SpieleAbschnitt.MEINE -> DeineTermine(d.meine, ich, jetzt, s, zuBelegung, oeffnen)
                SpieleAbschnitt.OFFEN -> OffeneSpieleListe(d.offen, jetzt, s, zuBelegung, spiel)
            }
        }
    }
}

@Composable
private fun DeineTermine(
    termine: Abschnitt<List<MeineBuchung>>,
    ich: MeinName?,
    jetzt: Instant,
    s: SpieleModell,
    zuBelegung: () -> Unit,
    oeffnen: (MeineBuchung) -> Unit,
) {
    val liste = SpieleLogik.termine(termine.wert.orEmpty(), jetzt)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf("Deine Termine", zusatz = if (liste.isEmpty()) null else SpieleLogik.terminZaehler(liste.size), zusatzRechts = true)
        termine.fehler?.let { FehlerKarte(it, s.aktualisiert, s::vonHand) }
        if (termine.wert != null && liste.isEmpty()) {
            LeerKarte(
                Icons.Outlined.DateRange,
                "Für dich steht gerade nichts an.",
                "Such dir einen freien Platz und buch dein nächstes Spiel.",
                knopf = "Freie Plätze ansehen",
                aktion = zuBelegung,
            )
        }
        for (b in liste) TerminZeile(b, ich, jetzt) { oeffnen(b) }
    }
}

/** Ein eigener Termin als Karte wie im Entwurf: Datumskachel, gross die Zeit, gelb der Marker, darunter die Spieler als Kreise. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TerminZeile(b: MeineBuchung, ich: MeinName?, jetzt: Instant, oeffnen: () -> Unit) {
    val f = TcmTheme.farben
    val (oben, tag) = HomeLogik.wochentagKachel(b.beginn)
    val mit = SpieleLogik.mitspieler(b, ich)
    Karte(
        Modifier.clearAndSetSemantics {
            contentDescription = SpieleLogik.terminLabel(b, ich, jetzt)
            role = Role.Button
            onClick(label = "Öffnet das Spiel") { oeffnen(); true }
        },
        innen = 14.dp,
        aktion = oeffnen,
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
            DatumKachel(oben, tag, groesse = 52.dp, grund = f.blueSoft)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                // Passt der Marker nicht daneben (grosse Schrift), steht er unter der Zeit.
                FlowRow(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalArrangement = Arrangement.spacedBy(5.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        HomeLogik.zeitSpanne(b),
                        style = Entwurf.schrift(20.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                        color = f.ink,
                        maxLines = 1,
                        modifier = Modifier.padding(end = 8.dp),
                    )
                    if (SpieleLogik.laeuft(b, jetzt)) {
                        Text("läuft", style = Entwurf.subheadline, color = f.muted)
                    } else {
                        // Gelb heisst "deins": das selbst gebuchte Spiel und das, bei dem man eingetragen ist.
                        DeinMarker(SpieleLogik.terminMarker(b))
                    }
                }
                Text(
                    "${Startseite.dayLabel(b.beginn, jetzt)} · ${SpieleLogik.terminTitel(b)}",
                    style = Entwurf.subheadline,
                    color = f.ink2,
                )
                // Passen die Namen nicht neben die Kreise, stehen sie ungekuerzt darunter.
                FlowRow(
                    Modifier.padding(top = 2.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(5.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    NamensKreis(art = KreisArt.DU, groesse = 28.dp)
                    for (n in mit.take(3)) NamensKreis(HomeLogik.initialen(n), groesse = 28.dp)
                    Text(
                        if (b.binBucher == true) {
                            if (mit.isEmpty()) "nur du" else "mit ${SpieleLogik.aufzaehlung(mit)}"
                        } else {
                            "gebucht von ${b.bucherName ?: ""}"
                        },
                        style = Entwurf.subheadline,
                        color = f.ink2,
                    )
                }
            }
        }
    }
}

@Composable
private fun OffeneSpieleListe(
    offen: Abschnitt<List<OffenesSpiel>>,
    jetzt: Instant,
    s: SpieleModell,
    zuBelegung: () -> Unit,
    spiel: String?,
) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AbschnittKopf("Offene Spiele", zusatz = "Mitspieler gesucht", zusatzRechts = true)
        offen.fehler?.let { FehlerKarte(it, s.aktualisiert, s::vonHand) }
        val liste = offen.wert
        if (liste != null && liste.isEmpty()) {
            LeerKarte(
                Symbol.personen2,
                "Gerade sucht niemand Mitspieler.",
                "Wenn du selbst buchst, schalte „Mitspieler gesucht“ ein – dann steht dein Spiel hier.",
                knopf = "Platz buchen",
                aktion = zuBelegung,
            )
        }
        if (spiel != null && liste != null && liste.none { it.belegungId == spiel } &&
            s.inhalt?.meine?.wert?.none { it.belegungId == spiel } == true
        ) {
            Text("Dieses Spiel ist nicht mehr offen.", style = Entwurf.subheadline, color = TcmTheme.farben.ink2)
        }
        for (o in liste.orEmpty().sortedBy { it.belegungId != spiel }) {
            val rahmen = if (o.belegungId == spiel) Modifier.border(2.dp, TcmTheme.farben.blue, RoundedCornerShape(20.dp)) else Modifier
            // Ist der letzte Platz belegt, rueckt das naechste Spiel nach. Es soll nicht die Bewegung des getippten Knopfs uebernehmen.
            key(o.belegungId) { Box(rahmen) { OffeneSpielZeile(o, jetzt, s.laeuft) { s.mitspielen(o) } } }
        }
    }
}

/** Ein offenes Spiel als Karte: wann, Platz und Spielform, die Spieler als Kreise mit freien Plaetzen, unten "Mitspielen". */
@Composable
private fun OffeneSpielZeile(
    o: OffenesSpiel,
    jetzt: Instant,
    laeuft: Boolean,
    mitspielen: () -> Unit,
) {
    val f = TcmTheme.farben
    val text = SpieleLogik.offenesSpielText(o)
    val marker = SpieleLogik.offenMarker(o)
    val leute = SpieleLogik.leute(o)
    val haptik = LocalHapticFeedback.current
    var warDabei by remember(o.belegungId) { mutableStateOf(o.binDabei == true) }
    LaunchedEffect(o.binDabei) {
        if (o.binDabei == true && !warDabei) haptik.performHapticFeedback(HapticFeedbackType.Confirm)
        warDabei = o.binDabei == true
    }
    Karte(innen = 16.dp) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(
                        HomeLogik.offenesSpielWann(o, jetzt),
                        style = Entwurf.schrift(19.sp, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                        color = f.ink,
                        maxLines = 1,
                        modifier = Modifier.semantics { heading() },
                    )
                    Text(
                        listOfNotNull(Platzplan.nichtLeer(o.platzName), Platzplan.nichtLeer(o.artName)).joinToString(" · "),
                        style = Entwurf.subheadline,
                        color = f.ink2,
                    )
                }
                HomeLogik.offenesSpielFilter(o)?.let {
                    Text(
                        it,
                        style = Entwurf.schrift(13.sp, FontWeight.Bold),
                        color = f.blueInk,
                        maxLines = 1,
                        modifier = Modifier
                            .background(f.blueSoft, CircleShape)
                            .heightIn(min = 26.dp)
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                            .clearAndSetSemantics { contentDescription = "Nur für $it" },
                    )
                }
            }
            Row(
                Modifier
                    .animateContentSize()
                    .clearAndSetSemantics { contentDescription = SpieleLogik.besetzung(o) + (text.dabei?.let { ", $it" } ?: "") },
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                for (n in leute) NamensKreis(HomeLogik.initialen(n), groesse = 32.dp)
                repeat(maxOf(o.frei ?: 0, 0)) { NamensKreis(art = KreisArt.FREI, groesse = 32.dp) }
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(text.kopf, style = Entwurf.subheadline, color = f.ink2, modifier = Modifier.weight(1f))
                // Zustand: Marker-Text, "" fuer den Knopf, null fuer nichts.
                AnimatedContent(
                    marker ?: if (SpieleLogik.darfMitspielen(o, jetzt)) "" else null,
                    transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.8f)) togetherWith fadeOut() },
                    label = "Mitspielen",
                ) { stand ->
                    when (stand) {
                        null -> Box(Modifier)
                        "" -> MitspielenKnopf(laeuft, SpieleLogik.mitspielenLabel(o, jetzt), mitspielen)
                        else -> DeinMarker(stand)
                    }
                }
            }
        }
    }
}

/** Der blaue Knopf "Mitspielen". */
@Composable
private fun MitspielenKnopf(laeuft: Boolean, beschreibung: String, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .heightIn(min = 42.dp)
            .knopf(CircleShape, if (laeuft) f.blue.copy(alpha = 0.5f) else f.blue, klein = true, gesperrt = laeuft, aktion = aktion)
            .clearAndSetSemantics { contentDescription = beschreibung }
            .padding(horizontal = 18.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text("Mitspielen", style = Entwurf.schrift(16.sp, FontWeight.Bold), color = f.onBrand)
    }
}
