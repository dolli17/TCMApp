/*
 * Das Buchungsblatt (apps/mobile/src/components/BuchungsFenster.tsx)
 *
 * Wie Buchungsblatt.swift der iOS-App, als Bottom Sheet: dasselbe Blatt fuer
 * Buchen, Bearbeiten, Mitspielen, Stornieren und - abgesetzt unten - fuer
 * Sperren und Umsetzen mit Platzrechten. Nur Darstellung: ob gebucht werden
 * darf, entscheidet create_booking; die Startzeiten, die hier waehlbar sind,
 * kommen aus canStartAt, die Knoepfe aus bookingActions. Texte wortgleich mit
 * der Expo-App.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.randlos
import de.tcmuckensturm.app.bildschirme.ruhig
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.NamensKreis
import de.tcmuckensturm.app.bildschirme.ZeichnenderHaken
import de.tcmuckensturm.app.bildschirme.KreisArt
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.AbschnittKopf
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Switch
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.filled.Search
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import de.tcmuckensturm.app.R
import de.tcmuckensturm.app.bildschirme.Vereinsbild
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.BlattSchutz
import de.tcmuckensturm.app.bildschirme.DeinMarker
import de.tcmuckensturm.app.bildschirme.Hauptknopf
import de.tcmuckensturm.app.bildschirme.AuswahlZeile
import de.tcmuckensturm.app.bildschirme.FeldZeile
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.bildschirme.Platzhalter
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.feldRand
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.Leise
import de.tcmuckensturm.app.bildschirme.MarkeKlein
import de.tcmuckensturm.app.bildschirme.NebeneinanderOderUntereinander
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.Zweitknopf
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.knopf
import de.tcmuckensturm.app.daten.Initialen
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.daten.info
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay

/**
 * Gaeste haben keinen Namen - es geht um die Gebuehr und den belegten Platz.
 * Die Datenbank verlangt einen nicht leeren guest_name, also traegt jeder
 * Gastplatz genau dieses Wort.
 */
private const val GAST = "Gast"

@Composable
fun Buchungsblatt(m: PlaetzeModell, fenster: Fenster) = BlattFenster(
    melden = m::melden,
    weg = m::schliesseFenster,
    schuetzt = false,
    griff = MaterialTheme.colorScheme.onSurfaceVariant,
    grund = TcmTheme.farben.surf,
) { blatt -> BuchungsblattInhalt(m, fenster, blatt) }

/** Der Inhalt des Blatts, ohne das Blatt selbst - so zeichnen ihn auch die Bildschirmfotos. */
@Composable
fun BuchungsblattInhalt(m: PlaetzeModell, fenster: Fenster, blatt: Blatt) {
    val kicker = "${fenster.platzName} · ${PlaetzeLogik.tagText(fenster.tag)}"
    val k = remember(blatt) { Knoepfe(blatt, m.uhr) }
    val haptik = LocalHapticFeedback.current
    BlattSchutz(blatt, ungesichert = false)
    // Ohne Haken: Nach dem Buchen kommt die eigene Bestaetigung, nach dem Schalter der Suche die Leiste.
    LaunchedEffect(k.vorgang.stand) {
        if (k.vorgang.stand != Knopfstand.Erfolg) return@LaunchedEffect
        if (fenster is Fenster.Buchen) k.vorgang.spueren(haptik)
        blatt.weg()
    }
    Column(Modifier.fillMaxWidth().imePadding().navigationBarsPadding()) {
        when (fenster) {
            is Fenster.Buchen -> BuchenInhalt(m, fenster, kicker, k)
            is Fenster.Bestehend -> VerwaltenInhalt(m, fenster.belegung, fenster.tag, kicker, k)
        }
    }
}

/** Mehrere Knoepfe im Blatt, ein Vorgang: Er gehoert dem, der zuletzt gesendet hat. Die anderen ruhen. */
@Stable
private class Knoepfe(val blatt: Blatt, uhr: () -> Instant) {
    val vorgang = blatt.vorgang

    /** Fuer einen Grund, dessen Knopf aus dem Bild gerollt ist. */
    val meldungen = SnackbarHostState()
    private val ruht = Knopfvorgang()
    private var wer by blatt.merken("wer") { "" }

    /** Die Uhr soll nicht unter dem Finger Knoepfe wegnehmen, auch nicht den mit einem Grund. Neu gilt sie mit dem naechsten Aufbau. */
    var jetzt by blatt.merken("jetzt", uhr)
        private set

    /** So viele Buchungen liegen einer Sperrung im Weg. Das Ja dazu gilt fuer einen Versuch und nur fuer das, was man vor sich hat. */
    var imWeg by blatt.merken<Int?>("imWeg") { null }

    init {
        if (vorgang.stand == Knopfstand.Ruhe) jetzt = uhr()
        if (!vorgang.gesperrt) imWeg = null
    }

    fun von(knopf: String): Knopfvorgang = if (wer == knopf) vorgang else ruht

    /**
     * Ohne Antwort gilt vielleicht schon, was der Knopf zuletzt gesendet hat, auch wenn die Eingabe wieder zurueck ist.
     * Und solange sein Grund dasteht, bleibt auch er.
     */
    fun offen(knopf: String): Boolean = von(knopf).run { haelt || stand is Knopfstand.Gescheitert }

    fun senden(knopf: String, arbeit: suspend () -> Knopfstand) {
        if (vorgang.gesperrt) return
        if (wer != knopf) {
            // Was noch niemand lesen konnte, schuetzt nur den Knopf, an dem es steht.
            vorgang.ungelesen = false
            vorgang.fehlerVerwerfen()
        }
        wer = knopf
        vorgang.senden(arbeit)
    }

    /** Eine Eingabe, die mit dem Stornieren nichts zu tun hat: Dessen Grund bleibt stehen. */
    fun <T> eingabe(setzen: (T) -> Unit): (T) -> Unit = {
        if (wer != "storno") vorgang.eingabe(setzen = setzen)(it) else if (!vorgang.gesperrt) setzen(it)
    }
}

private val BlattRand = 24.dp

/** Ob der Fuss mitrollt, und was die Anordnung dafuer wissen muss. */
@Stable
private class Fusslage {
    var rolltMit by mutableStateOf(false)
    var hoehe by mutableIntStateOf(0)

    /** Hoehe fuer das ganze Blatt. */
    var platz = 0
}

/**
 * Der Aufbau jedes Blatts (docs/design/stitch, "blatt-*"): oben rollt der
 * Inhalt, unten steht - durch eine Linie abgesetzt - der Fuss mit der einen
 * Hauptaktion und der Fussnote. Bliebe daneben kein Platz fuer ein Feld (grosse
 * Schrift, offene Tastatur), rollt er mit. Nach dem Absenden geht nur noch der Kopf mit ✕.
 */
@Composable
private fun ColumnScope.Geruest(
    k: Knoepfe,
    kopf: @Composable () -> Unit,
    fuss: (@Composable ColumnScope.() -> Unit)? = null,
    /** Der Fuss wurde zuletzt durch einen Tipp in ihm selbst hoeher. */
    amFuss: Boolean = false,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val lage = remember { Fusslage() }
    val inhaltRollt = rememberScrollState()
    val allesRollt = rememberScrollState()
    Box(Modifier.weight(1f, fill = false)) {
        Layout(
            contents = listOf(
                {
                    Column(
                        Modifier
                            .verticalScroll(inhaltRollt, enabled = !lage.rolltMit)
                            .padding(horizontal = BlattRand)
                            .padding(top = 4.dp, bottom = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(22.dp),
                    ) {
                        kopf()
                        Column(Modifier.eingabenStehen(k.vorgang), verticalArrangement = Arrangement.spacedBy(22.dp), content = inhalt)
                    }
                },
                {
                    if (fuss != null) Column {
                        Trenner()
                        Column(
                            Modifier.eingabenStehen(k.vorgang).padding(horizontal = BlattRand).padding(top = 16.dp, bottom = 16.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                            content = fuss,
                        )
                    }
                },
            ),
            modifier = Modifier
                .fillMaxWidth()
                .layout { messbar, grenzen ->
                    val standFest = !lage.rolltMit && lage.platz == grenzen.maxHeight
                    // Es rollt immer nur einer, der andere steht auf 0.
                    val stand = Snapshot.withoutReadObservation { inhaltRollt.value + allesRollt.value }
                    lage.platz = grenzen.maxHeight
                    val blatt = messbar.measure(grenzen)
                    val rollt = if (lage.rolltMit) allesRollt else inhaltRollt
                    // Wechselt der Fuss, bleibt stehen, was man angetippt hat: der Inhalt oder am Ende der Knopf.
                    val amKnopf = lage.rolltMit && standFest && (amFuss || k.imWeg != null || k.vorgang.stand is Knopfstand.Gescheitert)
                    val ziel = if (amKnopf) rollt.maxValue else stand
                    Snapshot.withoutReadObservation { rollt.dispatchRawDelta((ziel - rollt.value).toFloat()) }
                    layout(blatt.width, blatt.height) { blatt.place(0, 0) }
                }
                .verticalScroll(allesRollt, enabled = lage.rolltMit),
        ) { (oben, unten), grenzen ->
            val f = unten.firstOrNull()?.measure(grenzen)
            lage.hoehe = f?.height ?: 0
            val frei = lage.platz - lage.hoehe
            lage.rolltMit = f != null && frei < (48.dp + 22.sp.toDp() * 2).roundToPx()
            // Rollt alles, steht der Inhalt in voller Hoehe da und rollt selbst nicht.
            val hoechstens = if (lage.rolltMit) Int.MAX_VALUE - 1 else frei
            val i = oben.first().measure(Constraints.fitPrioritizingWidth(grenzen.minWidth, grenzen.maxWidth, 0, hoechstens))
            layout(grenzen.maxWidth, i.height + lage.hoehe) {
                i.place(0, 0)
                f?.place(0, i.height)
            }
        }
        SnackbarHost(
            k.meldungen,
            Modifier.align(Alignment.BottomCenter).offset { IntOffset(0, if (lage.rolltMit) 0 else -lage.hoehe) }.padding(12.dp),
        ) { RueckmeldungAusSnackbar(it) }
    }
}

@Composable
private fun Trenner() {
    Box(Modifier.fillMaxWidth().height(1.dp).background(TcmTheme.farben.line))
}

// ---- Kopf ---------------------------------------------------------------------------------

/**
 * Gross der Titel - die Uhrzeit, bei Umsetzen und Sperrung ein Wort -, daneben
 * die Marke ("Dein Spiel" gelb, "sucht 1" hellblau), darunter Platz und Tag,
 * rechts der runde Schliessen-Knopf.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlatzBlattKopf(
    kicker: String,
    titel: String,
    blatt: Blatt,
    marke: (@Composable () -> Unit)? = null,
) {
    val f = TcmTheme.farben
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    titel,
                    style = TcmSchrift.display(Schrift.gewichtFett, 34.sp, (-0.8).sp).copy(fontFeatureSettings = "tnum"),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                marke?.invoke()
            }
            Text(kicker, style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp), color = f.muted)
        }
        Rundknopf("Schließen", aus = blatt.laeuft, groesse = 44.dp, aktion = blatt::zurueck) {
            Icon(Icons.Filled.Close, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
        }
    }
}

/** Ein Hinweis vor dem Bestaetigen: was im Weg liegt. Rot, weil gleich etwas verdraengt wird. */
@Composable
fun Warnkasten(text: String) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(20.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .background(f.red.copy(alpha = if (TcmTheme.dunkel) 0.16f else 0.07f), form)
            .border(1.dp, f.red.copy(alpha = 0.35f), form)
            .padding(horizontal = 16.dp, vertical = 14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(Icons.Outlined.Info, contentDescription = null, tint = f.redInk, modifier = Modifier.size(20.dp))
        Text(text, style = TcmSchrift.text(Schrift.gewichtMittel, 14.5.sp), color = f.redInk)
    }
}

// ---- Wer spielt mit? ------------------------------------------------------------------------

/** Die erste Zeile der Spieler: der Bucher (oder du). */
private data class Kopfchip(val kuerzel: String, val name: String, val gelb: Boolean)

/**
 * Mitspieler durch Tippen finden - rund 300 Mitglieder sind als Auswahlliste
 * am Telefon unbenutzbar. Das Suchfeld steht immer da; Gaeste kommen ueber
 * einen eigenen Verweis: sie kosten Geld, und das soll eine bewusste
 * Handlung sein.
 *
 * @param umfang wie viele mitspielen, aus der Buchungsart: "1 weitere Person"
 * @param bucher beim bestehenden Spiel der Bucher, darunter je Person eine Zeile; null beim
 *   Buchen: wie im Entwurf alle Plaetze als Kreise nebeneinander, freie gestrichelt mit +
 */
@Composable
private fun Mitspieler(
    bucher: Kopfchip?,
    verzeichnis: List<Mitglied>,
    mitglieder: List<String>,
    gaeste: List<String>,
    maxWeitere: Int,
    umfang: String,
    gastgebuehrCents: Int,
    /** Zaehlt hoch, wenn der gesperrte Buchen-Knopf zur Suche schickt. */
    fokusAnfrage: Int = 0,
    /** Rechnet vom aktuellen Stand aus, nicht vom gezeichneten: Zwei Tipps koennen in dasselbe Bild fallen. */
    aendern: ((Besetzung) -> Besetzung) -> Unit,
) {
    val f = TcmTheme.farben
    val kreise = bucher == null
    val vorher = remember { mitglieder.toSet() }
    val gaesteVorher = remember { gaeste.size }
    var suche by remember { mutableStateOf("") }
    val fokus = remember { FocusRequester() }
    val voll = mitglieder.size + gaeste.size >= maxWeitere
    val frei = maxOf(maxWeitere - mitglieder.size - gaeste.size, 0)
    // Vorab gesucht: Mit einem continue in der Schleife hielte key() die Zeilen darunter nicht fest.
    val personen = mitglieder.mapNotNull { id -> verzeichnis.firstOrNull { it.id == id } }
    // Gaeste heissen oft gleich. Mit einer Nummer behaelt jeder seine Zeile, auch wenn davor einer geht.
    var nummern by remember { mutableStateOf(gaeste.indices.toList()) }
    var naechste by remember { mutableIntStateOf(gaeste.size) }
    fun mitgliedWeg(id: String) = aendern { it.copy(mitglieder = it.mitglieder - id) }
    fun gastWeg(nummer: Int) = aendern { b ->
        val weg = nummern.indexOf(nummer)
        nummern -= nummer
        b.copy(gaeste = b.gaeste.filterIndexed { i, _ -> i != weg })
    }
    fun dazu(neu: (Besetzung) -> Besetzung) = aendern { if (it.mitglieder.size + it.gaeste.size < maxWeitere) neu(it) else it }

    Column {
        if (kreise) {
            AbschnittKopf(
                "Spieler",
                zusatz = when (frei) {
                    0 -> null
                    1 -> "noch 1 frei"
                    else -> "noch $frei frei"
                },
                zusatzRechts = true,
                modifier = Modifier.padding(bottom = 12.dp),
            )
            Row(
                Modifier.randlos(BlattRand).horizontalScroll(rememberScrollState()).padding(horizontal = BlattRand, vertical = 2.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                SpielerKreis(KreisArt.DU, name = "bucht")
                for (mg in personen) {
                    key(mg.id) {
                        SpielerKreis(
                            KreisArt.ANDERE, Initialen.von(mg.vorname, mg.nachname), mg.vorname ?: mg.name,
                            label = "${mg.name} entfernen",
                        ) { mitgliedWeg(mg.id) }
                    }
                }
                gaeste.forEachIndexed { i, _ ->
                    val nummer = nummern[i]
                    key(nummer) { SpielerKreis(KreisArt.ANDERE, "G", "Gast", label = "Gast ${i + 1} entfernen") { gastWeg(nummer) } }
                }
                repeat(frei) {
                    SpielerKreis(KreisArt.FREI, name = "frei", label = "Freier Platz, Mitspieler suchen") {
                        runCatching { fokus.requestFocus() }
                    }
                }
            }
        } else {
            AbschnittKopf("Spieler", zusatz = umfang.ifEmpty { null }, zusatzRechts = true, modifier = Modifier.padding(bottom = 8.dp))
        }
        // Beim Buchen zeigen die Kreise oben schon alle.
        if (bucher != null) {
            Column {
                Spielerzeile(bucher.kuerzel, bucher.name, du = bucher.gelb)
                for (mg in personen) {
                    key(mg.id) {
                        Spielerzeile(
                            Initialen.von(mg.vorname, mg.nachname), mg.name, neu = mg.id !in vorher,
                            weg = { mitgliedWeg(mg.id) }, wegLabel = "${mg.name} entfernen",
                        )
                    }
                }
                gaeste.forEachIndexed { i, g ->
                    val nummer = nummern[i]
                    key(nummer) {
                        Spielerzeile("G", g, gast = true, neu = nummer >= gaesteVorher, weg = { gastWeg(nummer) }, wegLabel = "Gast ${i + 1} entfernen")
                    }
                }
            }
        }

        if (voll) {
            Leise("Für diese Spielform sind alle Plätze besetzt.", Modifier.padding(top = 10.dp))
        } else {
            if (kreise) {
                GrauesSuchfeld(suche, { suche = it }, Modifier.padding(top = 14.dp).focusRequester(fokus))
            } else {
                SuchFeld(
                    "Namen tippen …", suche, { suche = it },
                    Modifier.padding(top = 10.dp).focusRequester(fokus),
                    bedienName = "Mitspieler suchen",
                )
            }
            LaunchedEffect(fokusAnfrage) { if (fokusAnfrage > 0) runCatching { fokus.requestFocus() } }
            if (suche.isNotBlank()) {
                val treffer = PlaetzeLogik.treffer(suche, verzeichnis, mitglieder)
                Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (treffer.isEmpty()) {
                        Leise("Niemand gefunden.")
                    } else {
                        for (t in treffer) {
                            Box(
                                Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 48.dp)
                                    .clip(RoundedCornerShape(Radius.feld))
                                    .background(f.surf2)
                                    .clickable(role = Role.Button) {
                                        dazu { it.copy(mitglieder = (it.mitglieder + t.id).distinct()) }
                                        suche = ""
                                    }
                                    .padding(horizontal = 20.dp),
                                contentAlignment = Alignment.CenterStart,
                            ) {
                                Text(
                                    "${t.nachname ?: ""}, ${t.vorname ?: ""}",
                                    style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp),
                                    color = f.ink,
                                )
                            }
                        }
                    }
                }
            }
            // Der Gast als Verweis unter dem Suchfeld.
            Row(
                Modifier
                    .padding(top = 4.dp)
                    .heightIn(min = 44.dp)
                    .clip(Kapsel)
                    .clickable(role = Role.Button) {
                        dazu {
                            nummern = nummern.take(it.gaeste.size) + naechste++
                            it.copy(gaeste = it.gaeste + GAST)
                        }
                    }
                    .semantics {
                        contentDescription = if (gastgebuehrCents > 0) {
                            "Gast hinzufügen, ${Geld.formatCents(gastgebuehrCents)}"
                        } else {
                            "Gast hinzufügen"
                        }
                    }
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(Icons.Filled.Add, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(18.dp))
                if (kreise) {
                    Text(PlaetzeLogik.gastMitbringen(gastgebuehrCents), style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.blueInk)
                } else {
                    Text(PlaetzeLogik.gastText(gastgebuehrCents), style = TcmSchrift.display(Schrift.gewichtHalbfett, 15.sp), color = f.blueInk)
                }
            }
        }

        if (gaeste.isNotEmpty() && gastgebuehrCents > 0) {
            Leise(PlaetzeLogik.gastHinweis(gastgebuehrCents), Modifier.padding(top = 6.dp))
        }
    }
}

/** Eine Person als Zeile wie im Entwurf: Namenskreis (du gelb), Name, rechts das X zum Entfernen; Linie darunter. */
@Composable
private fun Spielerzeile(
    kuerzel: String,
    name: String,
    du: Boolean = false,
    gast: Boolean = false,
    neu: Boolean = false,
    weg: (() -> Unit)? = null,
    wegLabel: String? = null,
) {
    val f = TcmTheme.farben
    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .padding(end = if (weg == null) 0.dp else 0.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            NamensKreis(if (du) "" else kuerzel.ifEmpty { "?" }, if (du) KreisArt.DU else KreisArt.ANDERE, groesse = 38.dp)
            Text(
                name,
                style = Entwurf.body,
                color = if (gast) f.ink2 else f.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (neu) ZeichnenderHaken(f.greenInk, 18.dp, dauer = 220, verzug = 0)
            if (du) Text("hat gebucht", style = Entwurf.subheadline, color = f.ink2)
            if (weg != null) {
                Box(
                    Modifier
                        .size(44.dp)
                        .knopf(CircleShape, Color.Transparent, klein = true, haptik = false, aktion = weg)
                        .semantics { contentDescription = wegLabel ?: "Entfernen" },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Filled.Close, contentDescription = null, tint = f.muted, modifier = Modifier.size(18.dp))
                }
            }
        }
        Box(Modifier.fillMaxWidth().padding(start = 50.dp).height(1.dp).background(f.line))
    }
}

// ---- Buchen -------------------------------------------------------------------------------

@Composable
private fun ColumnScope.BuchenInhalt(m: PlaetzeModell, b: Fenster.Buchen, kicker: String, k: Knoepfe) {
    val blatt = k.blatt
    val v = k.vorgang
    var start by blatt.merken("start") { b.start }
    var art by blatt.merken("art") { m.arten.firstOrNull()?.schluessel ?: "einzel" }
    var mitglieder by blatt.merken("mitglieder") { listOf<String>() }
    var gaeste by blatt.merken("gaeste") { listOf<String>() }
    var sucht by blatt.merken("sucht") { false }
    var filter by blatt.merken("filter") { Suchfilter.OFFEN }
    var fokusAnfrage by remember { mutableIntStateOf(0) }
    var sperrOffen by blatt.merken("sperrOffen") { false }

    if (sperrOffen) {
        SperrAnsicht(m, b.platzId, b.platzName, b.tag, b.stunde, kicker, k) {
            blatt.vergessen("sperre")
            sperrOffen = false
        }
        return
    }

    val gewaehlt = m.arten.firstOrNull { it.schluessel == art }
    val info = gewaehlt?.info
    val dauer = gewaehlt?.dauerMinuten ?: 60
    val maxWeitere = maxOf((gewaehlt?.maxSpieler ?: 2) - 1, 0)
    val nochPlatz = mitglieder.size + gaeste.size < maxWeitere
    // Dahinter ist schon neu geladen: Die eigene Buchung soll die Zeit nicht noch im Blatt als vergeben zeigen.
    val startzeiten = blatt.fest(m.startzeiten(b, dauer, rememberJetzt(m)))
    val hinweis = if (start !in startzeiten) NICHT_FREI else PlaetzeLogik.buchenHinweis(info, mitglieder.size, gaeste.size, sucht)
    val haelften = (b.stunde until b.stunde + m.anzeige step maxOf(m.raster, 1)).toList()

    val frei = maxWeitere - mitglieder.size - gaeste.size
    Geruest(
        k,
        fuss = {
            // Ein Grund am Knopf sagt mehr als "nicht mehr frei".
            val warum = hinweis.takeIf { k.von("buchen").stand !is Knopfstand.Gescheitert }
            if (warum != null) Besetzungshinweis(warum)
            // Die eine Hauptaktion fest unten: "Platz 5 buchen", darunter die Regel zum Stornieren.
            KnopfGruppe(k.von("buchen"), inLeiste = true, meldungen = k.meldungen) { bild ->
                GrossKnopf(
                    PlaetzeLogik.buchenKnopf(b.platzName, sucht, frei),
                    gesperrt = hinweis != null,
                    beschreibung = PlaetzeLogik.buchenKnopf(b.platzName, false, 0) + (warum?.let { ". $it" } ?: ""),
                    beiGesperrt = if (maxWeitere == 0 || start !in startzeiten) null else { { fokusAnfrage++ } },
                    bild = bild,
                ) {
                    k.senden("buchen") {
                        val suche = sucht && nochPlatz
                        m.buchen(b.platzId, b.tag, start, art, mitglieder, gaeste, suche, if (suche) filter else Suchfilter.OFFEN)
                    }
                }
            }
            Fussnote("Stornieren geht bis Spielbeginn")
        },
        kopf = {
            // Kopf wie im Entwurf: blauer Kicker, die Zeit gross, darunter Platz und Tag; rechts rund ✕.
            EntwurfKopf(
                kicker = "Neue Buchung",
                titel = "${Zeit.minutesToTime(start)} – ${Zeit.minutesToTime(start + dauer)}",
                unterzeile = PlaetzeLogik.blattUnterzeile(b.platzName, b.tag),
                blatt = blatt,
            )
        },
    ) {
        Column {
            AbschnittKopf("Beginn", modifier = Modifier.padding(bottom = 12.dp))
            Segmente("Beginn", haelften.map { Segment(it, Zeit.minutesToTime(it), it !in startzeiten) }, start, v.eingabe { start = it })
        }
        Column {
            AbschnittKopf("Spielform", modifier = Modifier.padding(bottom = 12.dp))
            val wechsle: (String) -> Unit = v.eingabe { neu ->
                art = neu
                val besetzung = PlaetzeLogik.kuerze(mitglieder, gaeste, m.arten.firstOrNull { it.schluessel == neu }?.maxSpieler ?: 2)
                mitglieder = besetzung.mitglieder
                gaeste = besetzung.gaeste
            }
            if (m.arten.size <= 3) {
                // Je Spielform eine Karte mit so vielen Personen, wie mitspielen duerfen.
                Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    for (a in m.arten) {
                        SpielformKarte(a.name ?: a.schluessel, a.maxSpieler ?: 2, a.schluessel == art, Modifier.weight(1f)) { wechsle(a.schluessel) }
                    }
                }
            } else {
                Segmente("Spielform", m.arten.map { Segment(it.schluessel, it.name ?: it.schluessel) }, art, wechsle)
            }
        }

        // Sich selbst mitzunehmen weist die Datenbank ab - der Bucher zaehlt ohnehin mit.
        Mitspieler(
            bucher = null,
            verzeichnis = m.verzeichnis.filter { it.id != m.meineId },
            mitglieder = mitglieder,
            gaeste = gaeste,
            maxWeitere = maxWeitere,
            umfang = info?.let(Platzplan::otherPlayersLabel) ?: "",
            gastgebuehrCents = m.gastgebuehr,
            fokusAnfrage = fokusAnfrage,
            aendern = v.eingabe { tun ->
                val neu = tun(Besetzung(mitglieder, gaeste))
                mitglieder = neu.mitglieder
                gaeste = neu.gaeste
            },
        )

        if (nochPlatz) {
            SuchKarte(sucht, v.eingabe { sucht = it })
            if (sucht) SuchfilterKarte(filter, v.eingabe { filter = it })
        }

        // Sperren ist die Ausnahme, nicht der Regelfall: am Ende unter "Platzwart".
        if (m.darfPlaetze) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                AbschnittKopf("Platzwart")
                SperrenKarte(v.tipp { sperrOffen = true })
            }
        }
    }
}

// ---- Bausteine des Entwurfs ---------------------------------------------------------------

/** Kopf eines Blatts wie im Entwurf: blauer Kicker, gross der Titel, darunter grau die Unterzeile, rechts rund ✕. */
@Composable
private fun EntwurfKopf(kicker: String?, titel: String, unterzeile: String, blatt: Blatt, marke: (@Composable () -> Unit)? = null) {
    val f = TcmTheme.farben
    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            marke?.invoke()
            if (kicker != null) {
                Text(kicker.uppercase(), style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.blueInk)
            }
            Text(
                titel,
                style = Entwurf.schrift(40.sp, FontWeight.ExtraBold, (-0.8).sp).copy(fontFeatureSettings = "tnum", lineHeight = 46.sp),
                color = f.ink,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.semantics { heading() },
            )
            Text(unterzeile, style = Entwurf.schrift(17.sp), color = f.ink2)
        }
        RunderKnopf(Icons.Filled.Close, "Schließen", groesse = 34.dp, gesperrt = blatt.laeuft, aktion = blatt::zurueck)
    }
}

/** Eine Spielform als Karte: Personen-Symbole, Name, "2 Spieler"; gewaehlt hellblau mit blauem Rand. */
@Composable
private fun SpielformKarte(name: String, spieler: Int, gewaehlt: Boolean, modifier: Modifier, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(18.dp)
    val farbe = if (gewaehlt) f.blueInk else f.ink2
    Column(
        modifier
            .clip(form)
            .background(if (gewaehlt) f.blueSoft else f.bg)
            .border(if (gewaehlt) 2.dp else 1.dp, if (gewaehlt) f.blue else f.line2, form)
            .selectable(selected = gewaehlt, role = Role.RadioButton, onClick = aktion)
            .semantics(mergeDescendants = true) { contentDescription = "$name, $spieler Spieler" }
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            repeat(spieler.coerceIn(1, 4)) { Icon(Symbol.person, contentDescription = null, tint = farbe, modifier = Modifier.size(15.dp)) }
        }
        Text(name, style = Entwurf.headline, color = if (gewaehlt) f.blueInk else f.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text("$spieler Spieler", style = Entwurf.subheadline, color = farbe)
    }
}

/** Ein Platz im Spiel als Kreis mit Namen darunter; "frei" gestrichelt mit +, antippbar zum Suchen. */
@Composable
private fun SpielerKreis(art: KreisArt, text: String = "", name: String, label: String? = null, aktion: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Column(
        Modifier
            .widthIn(min = 50.dp)
            .then(
                if (aktion != null) {
                    Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .clickable(role = Role.Button, onClick = aktion)
                        .clearAndSetSemantics { contentDescription = label ?: name; role = Role.Button }
                } else {
                    Modifier.semantics(mergeDescendants = true) {}
                },
            ),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (art == KreisArt.FREI) {
            Box(Modifier.size(46.dp).gestrichelt(f.blue.mal(0.7f), 23.dp), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Add, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
            }
        } else {
            Box {
                NamensKreis(text, art, groesse = 46.dp)
                if (aktion != null && art == KreisArt.ANDERE) {
                    // Der Haken bestaetigt kurz die Wahl, danach zeigt das X, dass ein Tipp entfernt.
                    val still = ruhig()
                    var hakenVorbei by remember { mutableStateOf(still) }
                    LaunchedEffect(Unit) {
                        delay(1_000)
                        hakenVorbei = true
                    }
                    Box(Modifier.align(Alignment.BottomEnd).background(f.surf, CircleShape)) {
                        if (hakenVorbei) {
                            Icon(
                                Icons.Filled.Close, contentDescription = null, tint = f.ink2,
                                modifier = Modifier.padding(1.dp).size(16.dp).background(f.chip, CircleShape).padding(2.dp),
                            )
                        } else {
                            ZeichnenderHaken(f.greenInk, 18.dp, dauer = 220, verzug = 0)
                        }
                    }
                }
            }
        }
        Text(
            name,
            style = Entwurf.schrift(13.sp, if (art == KreisArt.FREI) FontWeight.SemiBold else FontWeight.Normal),
            color = if (art == KreisArt.FREI) f.blueInk else f.ink2,
            maxLines = 1,
        )
    }
}

/** Graues Suchfeld wie im Entwurf: Lupe, "Name suchen …". */
@Composable
private fun GrauesSuchfeld(wert: String, aendern: (String) -> Unit, modifier: Modifier = Modifier) {
    val f = TcmTheme.farben
    var fokus by remember { mutableStateOf(false) }
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .onFocusChanged { fokus = it.hasFocus }
            .feldRand(fokus, f.chip, 14.dp)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Search, contentDescription = null, tint = f.muted, modifier = Modifier.size(20.dp))
        Box(Modifier.weight(1f)) {
            Platzhalter("Name suchen …", wert.isEmpty(), fokus, Entwurf.body, zeilen = 2, stumm = true)
            BasicTextField(
                wert,
                aendern,
                singleLine = true,
                textStyle = Entwurf.body.copy(color = f.ink),
                cursorBrush = SolidColor(f.blue),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, autoCorrectEnabled = false),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Mitspieler suchen" },
            )
        }
    }
}

/** "Mitspieler gesucht" als Karte mit Schalter; eingeschaltet hellblau mit blauem Rand. */
@Composable
private fun SuchKarte(an: Boolean, wechsel: (Boolean) -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(Entwurf.karte)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(if (an) f.blueSoft else f.surf)
            .border(if (an) 2.dp else 1.dp, if (an) f.blue else f.line, form)
            .toggleable(an, role = Role.Switch, onValueChange = wechsel)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text("Mitspieler gesucht", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            Text(
                "Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.",
                style = Entwurf.schrift(14.sp),
                color = f.ink2,
            )
        }
        Switch(
            checked = an,
            onCheckedChange = null,
            colors = SwitchDefaults.colors(checkedTrackColor = f.blue, checkedThumbColor = f.onBrand),
        )
    }
}

/** "Stattdessen sperren" als Karte unter "Platzwart": Schloss im grauen Kreis, rechts der Pfeil. */
@Composable
private fun SperrenKarte(aktion: () -> Unit) {
    val f = TcmTheme.farben
    Karte(innen = 14.dp, aktion = aktion) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.size(36.dp).background(f.chip, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Lock, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Stattdessen sperren", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                Text("Nur mit Platzrechten", style = Entwurf.schrift(14.sp), color = f.ink2)
            }
            ZeilenPfeil()
        }
    }
}

/**
 * Den Block sperren statt buchen - eine eigene Ansicht des Blatts
 * (Entwurf "blatt-plaetze-sperren"). Gesperrt wird der ganze Anzeigeblock.
 * Zweistufig: liegen Buchungen im Weg, nennt der erste Versuch ihre Zahl,
 * erst der zweite verdraengt sie.
 */
@Composable
private fun ColumnScope.SperrAnsicht(
    m: PlaetzeModell,
    courtId: String,
    platzName: String,
    tag: String,
    stunde: Int,
    kicker: String,
    k: Knoepfe,
    zurueck: () -> Unit,
) {
    val v = k.vorgang
    // Vorgabe bleibt die Platzpflege; sonst die erste Kategorie.
    var art by k.blatt.merken("sperre.art") {
        m.blockungsarten.firstOrNull { it.schluessel == "platzpflege" }?.schluessel ?: m.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege"
    }
    var grund by k.blatt.merken("sperre.grund") { "" }
    val bis = stunde + m.anzeige

    Geruest(
        k,
        fuss = {
            VerdraengenGruppe("Sperren", k, zurueck = zurueck) { verdraengen ->
                m.sperren(courtId, tag, stunde, bis, art, grund, verdraengen) { k.imWeg = it }
            }
        },
        kopf = { PlatzBlattKopf(kicker, "${Zeit.minutesToTime(stunde)} – ${Zeit.minutesToTime(bis)}", k.blatt) },
    ) {
        Gruppe(flaeche = TcmTheme.farben.chip) {
            AuswahlZeile("Kategorie", m.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, art, v.eingabe {
                art = it
                k.imWeg = null
            }, erste = true)
            FeldZeile("Grund", grund, v.eingabe { grund = it }, platzhalter = "Freiwillig", bedienName = "Grund der Sperrung, freiwillig")
        }
        Leise("Gesperrt wird ${Zeit.minutesToTime(stunde)}–${Zeit.minutesToTime(bis)} Uhr auf $platzName.")
        k.imWeg?.let { Warnkasten(PlaetzeLogik.imWegText(it)) }
    }
}

/**
 * Sperren oder die Sperrung speichern. Liegen Buchungen im Weg, wird der Knopf zur roten Bestaetigung neben dem
 * neutralen "Doch nicht". Scheitert der Versuch, fragt der naechste neu: Vielleicht liegen inzwischen mehr im Weg.
 */
@Composable
private fun VerdraengenGruppe(
    titel: String,
    k: Knoepfe,
    gesperrt: Boolean = false,
    zurueck: () -> Unit,
    arbeit: suspend (verdraengen: Boolean) -> Knopfstand,
) {
    val n = k.imWeg
    KnopfGruppe(k.von("sperren"), inLeiste = true, meldungen = k.meldungen, rot = n != null) { bild ->
        NebeneinanderOderUntereinander { breite ->
            Hauptknopf(n?.let(PlaetzeLogik::verdraengenText) ?: titel, breite, rot = n != null, gesperrt = gesperrt, bild = bild) {
                k.senden("sperren") { arbeit(k.imWeg != null).also { if (it is Knopfstand.Gescheitert) k.imWeg = null } }
            }
            Nebenknopf("Doch nicht", breite, aktion = k.vorgang.tipp {
                k.imWeg = null
                zurueck()
            })
        }
    }
}

// ---- Bearbeiten, Mitspielen, Stornieren ----------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.VerwaltenInhalt(m: PlaetzeModell, b: TagesBelegung, tag: String, kicker: String, k: Knoepfe) {
    val f = TcmTheme.farben
    val blatt = k.blatt
    val vorgang = k.vorgang
    val vorher = remember(b) { b.spielerIds.orEmpty().filterNotNull() }
    val vorherGaeste = remember(b) { b.gaeste.orEmpty().filterNotNull() }
    var mitglieder by blatt.merken("mitglieder") { vorher }
    var gaeste by blatt.merken("gaeste") { vorherGaeste }
    var stornoOffen by blatt.merken("stornoOffen") { false }
    var umsetzOffen by blatt.merken("umsetzOffen") { false }
    var bearbeitenOffen by blatt.merken("bearbeitenOffen") { false }
    var grund by blatt.merken("grund") { "" }
    val jetzt = k.jetzt

    val v = Verwalten(b, m.darfPlaetze, jetzt)
    val art = m.arten.firstOrNull { it.schluessel == b.artSchluessel }
    val maxWeitere = maxOf((art?.maxSpieler ?: 4) - 1, 0)
    val geaendert = mitglieder.sorted() != vorher.sorted() || gaeste.sorted() != vorherGaeste.sorted()
    val bucher = Kopfchip(
        Initialen.ausName(b.bucherName),
        if (b.istEigene == true) "Du" else (b.bucherName ?: "Bucher"),
        gelb = b.istEigene == true,
    )

    val zeit = "${Zeit.minutesToTime(Zeit.minutesOf(b.beginn))} – ${Zeit.minutesToTime(Zeit.minutesOf(b.ende))}"

    // Umsetzen und Sperrung bearbeiten sind eigene Ansichten des Blatts.
    if (umsetzOffen && v.kannUmsetzen) {
        UmsetzAnsicht(m, b, tag, jetzt, "$kicker · $zeit", k) {
            blatt.vergessen("umsetzen")
            umsetzOffen = false
        }
        return
    }
    if (bearbeitenOffen && v.kannSperreAendern) {
        SperreBearbeiten(m, b, tag, "$kicker · $zeit", k) {
            blatt.vergessen("sperre")
            bearbeitenOffen = false
        }
        return
    }

    val speichernOffen = !v.nurStorno && v.darfVerwalten && (geaendert || k.offen("speichern"))
    val fussnote = b.istEigene == true && !v.nurStorno && !v.laeuftSchon
    val hatFuss = v.kannSperreAendern || v.kannMitspielen || speichernOffen || v.darfVerwalten || v.kannAustragen

    // Wie im Entwurf: die Marke ueber der Zeit, die Zeit gross, darunter Platz und Tag.
    val marke: (@Composable () -> Unit)? = when {
        // Gelb heisst "deins"; hellblau: hier wird noch jemand gesucht.
        b.istEigene == true && !v.nurStorno -> { { DeinMarker("Dein Spiel") } }
        b.binDabei == true -> { { DeinMarker("Du bist dabei") } }
        Verwalten.suchtText(b) != null -> { { MarkeKlein("Mitspieler gesucht") } }
        else -> null
    }

    Geruest(
        k,
        amFuss = stornoOffen,
        kopf = { EntwurfKopf(null, zeit, PlaetzeLogik.blattUnterzeile(kicker.substringBefore(" · "), tag), blatt, marke) },
        fuss = if (!hatFuss) {
            null
        } else {
            {
                if (v.kannSperreAendern && !stornoOffen) {
                    GrossKnopf("Sperrung bearbeiten", aktion = vorgang.tipp { bearbeitenOffen = true })
                }
                if (v.kannMitspielen) {
                    KnopfGruppe(k.von("mitspielen"), inLeiste = true, meldungen = k.meldungen) { bild ->
                        GrossKnopf("Mitspielen", bild = bild) { k.senden("mitspielen") { m.beitreten(b.belegungId) } }
                    }
                    Fussnote("Hier fehlt noch jemand. Ein Tipp genügt.")
                }
                if (speichernOffen && !stornoOffen) {
                    KnopfGruppe(k.von("speichern"), inLeiste = true, meldungen = k.meldungen) { bild ->
                        GrossKnopf("Mitspieler speichern", bild = bild) {
                            k.senden("speichern") { m.speichern(b.belegungId, mitglieder, gaeste) }
                        }
                    }
                }
                if (v.darfVerwalten || v.kannAustragen) {
                    if (!stornoOffen) {
                        // Erster Schritt: roter Text, noch keine rote Flaeche.
                        Gefahrverweis(v.stornoText(bestaetigen = false), vorgang.tipp { stornoOffen = true })
                    } else {
                        if (v.kannAustragen) {
                            Fussnote("Wenn du dich austrägst, wird die ganze Buchung storniert. Alle Beteiligten werden benachrichtigt.")
                        }
                        // Zweiter Schritt: rot gefuellt als Bestaetigung, daneben der neutrale Weg zurueck (U76).
                        KnopfGruppe(k.von("storno"), inLeiste = true, meldungen = k.meldungen, rot = true) { bild ->
                            NebeneinanderOderUntereinander { breite ->
                                Hauptknopf(
                                    v.stornoText(bestaetigen = true),
                                    breite,
                                    rot = true,
                                    gesperrt = v.grundNoetig && grund.isBlank(),
                                    bild = bild,
                                ) {
                                    k.senden("storno") {
                                        when {
                                            v.kannAustragen -> m.austragen(b.belegungId)
                                            v.serientermin -> m.terminAbsagen(b.belegungId, grund)
                                            v.nurStorno -> m.sperreAufheben(b.belegungId)
                                            else -> m.stornieren(b.belegungId, grund)
                                        }
                                    }
                                }
                                Nebenknopf("Abbrechen", breite, aktion = vorgang.tipp {
                                    stornoOffen = false
                                    grund = ""
                                })
                            }
                        }
                    }
                }
                if (fussnote) Fussnote("Stornieren geht bis Spielbeginn")
                if (v.kannAustragen && !stornoOffen) Fussnote("Austragen geht bis Spielbeginn")
            }
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Infozeile(v.untertitel)
            Verwalten.suchtText(b)?.let { MarkeKlein(it) }
            if (v.nurStorno && !v.serientermin) Platzplan.blockingLabel(b.titel, b.artName).grund?.let { Leise(it) }
            if (m.darfPlaetze && b.istEigene != true && !v.nurStorno) Leise("Du bearbeitest eine fremde Buchung mit Platzrechten.")
            if (v.nurStorno && !v.serientermin && b.artSchluessel == "platzpflege") {
                Vereinsbild(R.drawable.tcm_pflege, Modifier.clip(RoundedCornerShape(16.dp)), format = 3.5f)
            }
            if (v.laeuftSchon && !v.nurStorno) Leise("Die Spielzeit läuft bereits – Änderungen nur mit Platzrechten.")
        }

        if (!v.nurStorno && v.darfVerwalten) {
            Mitspieler(
                bucher = bucher,
                verzeichnis = m.verzeichnis.filter { it.id != b.bucherId },
                mitglieder = mitglieder,
                gaeste = gaeste,
                maxWeitere = maxWeitere,
                umfang = art?.let { Platzplan.otherPlayersLabel(it.info) } ?: "",
                gastgebuehrCents = m.gastgebuehr,
                aendern = k.eingabe { tun ->
                    val neu = tun(Besetzung(mitglieder, gaeste))
                    mitglieder = neu.mitglieder
                    gaeste = neu.gaeste
                },
            )
        }

        // Ohne Namen (TCM-120) keine Spielerliste: leere Felder heissen nicht, dass niemand spielt.
        if (!v.nurStorno && !v.darfVerwalten && !v.namenVerborgen) {
            // Fremdes Spiel wie im Entwurf: alle als Kreise nebeneinander, freie gestrichelt.
            val leute = (listOf(b.bucherName ?: "") + b.spieler.orEmpty().filterNotNull()).filter { it.isNotEmpty() }.distinct()
            Column {
                AbschnittKopf(
                    "Spieler",
                    zusatz = SpieleLogik.besetzungKurz(leute.size, b.frei ?: 0),
                    zusatzRechts = true,
                    modifier = Modifier.padding(bottom = 12.dp),
                )
                Row(
                    Modifier.randlos(BlattRand).horizontalScroll(rememberScrollState()).padding(horizontal = BlattRand, vertical = 2.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    for (n in leute) {
                        val du = b.istEigene == true && n == b.bucherName
                        SpielerKreis(if (du) KreisArt.DU else KreisArt.ANDERE, if (du) "" else Initialen.ausName(n), n.substringBefore(" "))
                    }
                    repeat(maxOf(b.frei ?: 0, 0)) { SpielerKreis(KreisArt.FREI, name = "frei") }
                }
            }
            // Wer nur mitspielen kann, sieht, an wen sich die Suche richtet.
            if (b.suchtMitspieler == true) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    AbschnittKopf("Gesucht")
                    FlowRow(
                        Modifier.semantics(mergeDescendants = true) {
                            contentDescription = PlaetzeLogik.nurFuerText(b.suchfilter) ?: "Gesucht: alle"
                        },
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        for (t in PlaetzeLogik.gesuchtKapseln(b.suchfilter)) {
                            Text(
                                t,
                                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                                color = f.blueInk,
                                modifier = Modifier
                                    .background(f.blueSoft, CircleShape)
                                    .heightIn(min = 34.dp)
                                    .padding(horizontal = 14.dp, vertical = 7.dp),
                            )
                        }
                    }
                }
            }
        }

        if (!v.nurStorno && v.darfVerwalten && ((b.frei ?: 0) > 0 || b.suchtMitspieler == true)) {
            Trenner()
            // Beides einzeln gespeichert: Der Haken am einen verspraeche sonst, das andere sei auch gespeichert.
            if (speichernOffen) Leise("Speichere zuerst die Mitspieler. Danach kannst du die Suche ändern.") else Ausschreiben(m, b, k)
        }

        // Umsetzen ist die Ausnahme, wenn ein Platz ausfaellt: eine Zeile, die in die eigene Ansicht fuehrt.
        if (v.kannUmsetzen && !stornoOffen && !speichernOffen) Verweiszeile("Umsetzen", vorgang.tipp { umsetzOffen = true })

        if (v.darfVerwalten && stornoOffen && v.grundFeld) {
            Gruppe(flaeche = TcmTheme.farben.chip) {
                FeldZeile(
                    "Grund",
                    grund,
                    vorgang.eingabe { grund = it },
                    erste = true,
                    platzhalter = when {
                        v.serientermin -> "z. B. Ferien"
                        v.grundNoetig -> "Erforderlich"
                        else -> "Freiwillig"
                    },
                )
            }
            if (!v.serientermin) GruppenFuss("Der Grund steht in der Nachricht an die Betroffenen.")
        }
    }
}

/** Was fuer ein Spiel das ist ("Doppel · gebucht von …"), mit Schlaeger davor, wie im Entwurf unter dem Kopf. */
@Composable
private fun Infozeile(text: String) {
    val f = TcmTheme.farben
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Symbol.tennisball, contentDescription = null, tint = f.ink2, modifier = Modifier.size(18.dp))
        Text(text, style = Entwurf.schrift(15.sp, FontWeight.Medium), color = f.ink2)
    }
}

/** Eine Zeile, die weiterfuehrt: Symbol im hellblauen Kreis, Titel, Pfeil. */
@Composable
private fun Verweiszeile(titel: String, aktion: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(16.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(form)
            .background(f.blueSoft)
            .clickable(role = Role.Button, onClick = aktion)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(Symbol.tauschen, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
        Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.blueInk, modifier = Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(22.dp))
    }
}

/** Der erste Schritt zum Stornieren: rot getoent wie im Entwurf - die Gefahr sieht man, bevor man liest. */
@Composable
private fun Gefahrverweis(text: String, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Box(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 50.dp)
            .knopf(Kapsel, f.red.copy(alpha = 0.1f), aktion = aktion),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Entwurf.headline, color = f.redInk)
    }
}

/**
 * "Mitspieler gesucht" einer bestehenden Buchung mit "Nur für …".
 * Abschalten geht sofort. Beim Einschalten klappt erst der Filter auf, und
 * "Suche starten" schreibt aus - das Blatt schliesst nach jeder gelungenen
 * Aktion, der Filter waere sonst nicht mehr einstellbar. Bei laufender Suche
 * steht der gespeicherte Filter da; geaendert wird er mit "Suche ändern".
 */
@Composable
private fun Ausschreiben(m: PlaetzeModell, b: TagesBelegung, k: Knoepfe) {
    val gesucht = b.suchtMitspieler == true
    val gespeichert = remember(b) { b.suchfilter }
    var an by k.blatt.merken("sucheAn") { gesucht }
    var filter by k.blatt.merken("filter") { gespeichert }

    val beenden = k.von("beenden")
    KnopfGruppe(beenden, meldungen = k.meldungen, mitKarte = false) {
        // Unterwegs steht der Schalter schon auf aus; scheitert es, springt er mit dem Grund darunter zurueck.
        GesuchtKarte(an && !beenden.laeuft, k.eingabe { neu ->
            // Nach "Suche starten" ohne Antwort laeuft sie vielleicht schon, nach dem Ausschalten vielleicht noch.
            if (!neu && (gesucht || k.offen("suche") || k.offen("beenden"))) k.senden("beenden") { m.sucheBeenden(b.belegungId) } else an = neu
        })
    }
    if (an) {
        SuchfilterKarte(filter, k.eingabe { filter = it })
        if (!gesucht || filter != gespeichert || k.offen("suche")) {
            KnopfGruppe(k.von("suche"), meldungen = k.meldungen) { bild ->
                Zweitknopf(if (gesucht) "Suche ändern" else "Suche starten", bild = bild) {
                    k.senden("suche") { m.sucheSpeichern(b.belegungId, filter, nurFilter = gesucht) }
                }
            }
        }
    }
}

// ---- Sperrung bearbeiten ----------------------------------------------------------------

/**
 * Zeit, Plaetze, Kategorie und Grund einer Sperrung - wie beim Sperren
 * zweistufig. Der Tag bleibt der des Plans.
 */
@Composable
private fun ColumnScope.SperreBearbeiten(
    m: PlaetzeModell,
    sperre: TagesBelegung,
    tag: String,
    kicker: String,
    k: Knoepfe,
    zurueck: () -> Unit,
) {
    val v = k.vorgang
    val zeit = remember(sperre) { Platzplan.sperrZeit(sperre) }
    var plaetze by k.blatt.merken("sperre.plaetze") { listOf(sperre.platzId) }
    var von by k.blatt.merken("sperre.von") { zeit.von }
    var bis by k.blatt.merken("sperre.bis") { zeit.bis }
    // Eine abgeschaltete Kategorie bleibt waehlbar, solange die Sperrung sie traegt.
    var art by k.blatt.merken("sperre.art") { sperre.artSchluessel ?: m.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege" }
    var grund by k.blatt.merken("sperre.grund") { Platzplan.nichtLeer(sperre.titel) ?: "" }

    val schritt = maxOf(m.raster, 1)
    val arten = buildList {
        val code = sperre.artSchluessel
        if (code != null && m.blockungsarten.none { it.schluessel == code }) add(code to (sperre.artName ?: code))
        addAll(m.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) })
    }

    Geruest(
        k,
        fuss = {
            VerdraengenGruppe("Änderungen speichern", k, gesperrt = plaetze.isEmpty(), zurueck = zurueck) { verdraengen ->
                m.sperreAendern(sperre.belegungId, plaetze, tag, von, bis, art, grund, verdraengen) { k.imWeg = it }
            }
        },
        kopf = { PlatzBlattKopf(kicker, "Sperrung bearbeiten", k.blatt) },
    ) {
        Column {
            GruppenKopf("Plätze")
            Gruppe(flaeche = TcmTheme.farben.chip) {
                m.plaetze.forEachIndexed { i, p ->
                    HakenZeile(p.name ?: p.kurzname ?: "", p.id in plaetze, v.tipp {
                        plaetze = if (p.id in plaetze) plaetze - p.id else plaetze + p.id
                        k.imWeg = null
                    }, erste = i == 0, mehrfach = true)
                }
            }
        }
        Column {
            Feldname("Zeit")
            NebeneinanderOderUntereinander(abstand = 12.dp) { breite ->
                Zeitschritt("Von", von, schritt, min = 0, max = bis - schritt, modifier = breite, wert = v.eingabe {
                    von = it
                    k.imWeg = null
                })
                Zeitschritt("Bis", bis, schritt, min = von + schritt, max = 24 * 60, modifier = breite, wert = v.eingabe {
                    bis = it
                    k.imWeg = null
                })
            }
        }
        Gruppe(flaeche = TcmTheme.farben.chip) {
            AuswahlZeile("Kategorie", arten, art, v.eingabe {
                art = it
                k.imWeg = null
            }, erste = true)
            FeldZeile("Grund", grund, v.eingabe { grund = it }, platzhalter = "Freiwillig", bedienName = "Grund der Sperrung, freiwillig")
        }
        k.imWeg?.let { Warnkasten(PlaetzeLogik.imWegText(it)) }
    }
}

/** Eine Uhrzeit mit Minus und Plus, im Raster des Plans. */
@Composable
private fun Zeitschritt(name: String, minute: Int, schritt: Int, min: Int, max: Int, modifier: Modifier = Modifier, wert: (Int) -> Unit) {
    Schrittfeld(
        name = name,
        wert = Zeit.minutesToTime(minute),
        wertLabel = "$name ${Zeit.minutesToTime(minute)} Uhr",
        wenigerLabel = "$name $schritt Minuten früher",
        mehrLabel = "$name $schritt Minuten später",
        wenigerAus = minute - schritt < min,
        mehrAus = minute + schritt > max,
        weniger = { wert(minute - schritt) },
        mehr = { wert(minute + schritt) },
        modifier = modifier,
    )
}

// ---- Umsetzen -----------------------------------------------------------------------------

/**
 * Wohin mit der Buchung? Eine eigene Ansicht des Blatts (Entwurf "blatt-umsetzen"): Tag, Platz und Beginn. Was waehlbar ist, rechnet
 * umsetzZiele aus der Belegung des Zieltags; fuer einen anderen Tag wird
 * day_schedule nachgeladen. Eine laufende Buchung wechselt nur den Platz.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColumnScope.UmsetzAnsicht(
    m: PlaetzeModell,
    b: TagesBelegung,
    planTag: String,
    jetzt: Instant,
    kicker: String,
    k: Knoepfe,
    zurueck: () -> Unit,
) {
    val f = TcmTheme.farben
    val v = k.vorgang
    var tag by k.blatt.merken("umsetzen.tag") { planTag }
    var andererTag by k.blatt.merken<Pair<String, List<TagesBelegung>>?>("umsetzen.andererTag") { null }
    var ladeFehler by k.blatt.merken<String?>("umsetzen.ladeFehler") { null }
    var platzWahl by k.blatt.merken<String?>("umsetzen.platz") { null }
    var minuteWahl by k.blatt.merken<Int?>("umsetzen.minute") { null }
    var gewaehltFuer by k.blatt.merken<String?>("umsetzen.gewaehltFuer") { null }
    var grund by k.blatt.merken("umsetzen.grund") { "" }

    // Nur der letzte Tag zaehlt, wenn schnell durch die Tage getippt wird. Jeder Tipp laedt neu, auch auf denselben.
    LaunchedEffect(tag, andererTag == null, ladeFehler == null) {
        if (tag == planTag || ladeFehler != null || andererTag?.first == tag) return@LaunchedEffect
        try {
            andererTag = tag to m.tagesplan(tag)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            ladeFehler = Meldung.aus(e).text
        }
    }

    val laeuftSchon = (Zeit.datum(b.beginn) ?: Instant.MIN) <= jetzt
    // Bis zum Wechsel steht das gewaehlte Ziel da, auch wenn dahinter schon neu geladen ist.
    val belegung = k.blatt.fest(
        when {
            tag == planTag -> m.belegung
            andererTag?.first == tag -> andererTag?.second
            else -> null
        },
    )
    val ziele = belegung?.let {
        Platzplan.umsetzZiele(b, tag, m.plaetze.map { p -> p.id }, m.oeffnung, m.schluss, m.raster, it, jetzt)
    }.orEmpty()
    val eigeneMinute = Zeit.minutesOf(b.beginn)
    fun zeitenAuf(platzId: String?) = ziele.filter { it.courtId == platzId }.map { it.minute }
    fun beginnAuf(platzId: String?) = zeitenAuf(platzId).let { frei -> listOf(minuteWahl, eigeneMinute).firstOrNull { it in frei } ?: frei.firstOrNull() }
    fun waehle(platzId: String, um: Int?) {
        platzWahl = platzId
        minuteWahl = um
        gewaehltFuer = tag
    }
    // Vorgewaehlt wird ein anderer Platz zur selben Zeit. Was man gewaehlt oder gesendet hat, wechselt aber nie von
    // selbst: Ist es nicht mehr frei, waehlt man neu.
    val vergeben = gewaehltFuer == tag && ziele.none { it.courtId == platzWahl && it.minute == minuteWahl }
    LaunchedEffect(vergeben, belegung == null) { if (vergeben && belegung != null) platzWahl = null }
    val mitZiel = m.plaetze.filter { p -> ziele.any { it.courtId == p.id } }
    val platz = if (vergeben) null else mitZiel.firstOrNull { it.id == platzWahl } ?: mitZiel.firstOrNull { it.id != b.platzId } ?: mitZiel.firstOrNull()
    val minute = beginnAuf(platz?.id)
    val dauer = Zeit.minutesOf(b.ende) - eigeneMinute
    val grundNoetig = b.istEigene != true
    val bereit = platz != null && minute != null && !(grundNoetig && grund.isBlank())
    // Der Tag der Buchung steht immer zur Wahl.
    val tage = (listOf(planTag) + m.tage).toSet().filter { it >= Zeit.berlinDay(jetzt) }.sorted()

    Geruest(
        k,
        fuss = {
            KnopfGruppe(k.von("umsetzen"), inLeiste = true, meldungen = k.meldungen) { bild ->
                NebeneinanderOderUntereinander { breite ->
                    Hauptknopf("Hierhin umsetzen", breite, gesperrt = !bereit, bild = bild) {
                        if (platz != null && minute != null) {
                            waehle(platz.id, minute)
                            k.senden("umsetzen") {
                                m.umsetzen(b.belegungId, platz.id, tag, minute, grund).also {
                                    // Vielleicht scheiterte es, weil dort jetzt belegt ist. Den Buchungstag laedt der Tab.
                                    if (it is Knopfstand.Gescheitert && tag != planTag) m.nachsehen(tag)?.let { neu -> andererTag = tag to neu }
                                }
                            }
                        }
                    }
                    Nebenknopf("Doch nicht", breite, aktion = v.tipp(zurueck))
                }
            }
        },
        kopf = { PlatzBlattKopf(kicker, "Umsetzen", k.blatt) },
    ) {
        if (laeuftSchon) {
            Leise("Die Buchung läuft schon – sie kann nur noch den Platz wechseln.")
        } else {
            Column {
                Feldname("Tag")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(tage) { t ->
                        TagKachel(t, aktiv = t == tag, aktion = v.tipp {
                            tag = t
                            andererTag = null
                            ladeFehler = null
                        })
                    }
                }
            }
        }

        when {
            ladeFehler != null -> Text(ladeFehler!!, style = TcmSchrift.text(Schrift.gewichtMittel, 14.sp), color = f.redInk)
            belegung == null -> Leise("Belegung wird geladen …")
            ziele.isEmpty() -> Leise("An diesem Tag ist kein Platz frei, auf den die Buchung passt.")
            else -> {
                Column {
                    GruppenKopf("Platz")
                    Gruppe(flaeche = TcmTheme.farben.chip) {
                        m.plaetze.forEachIndexed { i, p ->
                            HakenZeile(
                                p.name ?: p.kurzname ?: "",
                                p.id == platz?.id,
                                v.tipp { waehle(p.id, beginnAuf(p.id)) },
                                erste = i == 0,
                                aus = p !in mitZiel,
                            )
                        }
                    }
                }
                if (platz != null) Gruppe(flaeche = TcmTheme.farben.chip) {
                    val zeiten = zeitenAuf(platz.id).map { it to Zeit.minutesToTime(it) }
                    AuswahlZeile("Beginn", zeiten, minute, v.eingabe { waehle(platz.id, it) }, erste = true)
                }
            }
        }

        Gruppe(flaeche = TcmTheme.farben.chip) {
            FeldZeile(
                "Grund",
                grund,
                v.eingabe { grund = it },
                erste = true,
                platzhalter = if (grundNoetig) "z. B. Platz 3 steht unter Wasser" else "Freiwillig",
                bedienName = "Grund fürs Umsetzen",
            )
        }

        if (vergeben && ziele.isNotEmpty()) Leise(NICHT_FREI)
        // Was nach dem Umsetzen gilt, als Karte ueber dem Fuss.
        if (platz != null && minute != null) {
            val form = RoundedCornerShape(Radius.karte)
            Row(
                Modifier.fillMaxWidth().background(f.surf2, form).border(1.dp, f.line, form).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(Modifier.size(44.dp).background(f.blueSoft, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.Refresh, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
                }
                Text(
                    "Neu: ${platz.name ?: ""} · ${PlaetzeLogik.tagText(tag)} · ${Zeit.minutesToTime(minute)}–" +
                        "${Zeit.minutesToTime(minute + dauer)} Uhr. Bucher und Mitspieler werden benachrichtigt.",
                    style = TcmSchrift.text(Schrift.gewichtMittel, 14.5.sp),
                    color = f.ink,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}
