/*
 * Die Blaetter der Verwaltung (apps/mobile/src/components/verwaltung/plaetze,
 * Bildschirme/Verwaltung/VerwaltungBlaetter.swift)
 *
 * Plaetze sperren, Serie anlegen und eine Serie aendern oder beenden. Alle
 * drei zweistufig wie im Web: erst zaehlen bzw. die Vorschau, dann fragen,
 * dann verdraengen. Wer danach etwas aendert, muss neu pruefen - sonst
 * gaelte eine alte Zahl. Scheitert eine Aktion, bleibt das Blatt offen und
 * der Grund der Datenbank steht im Formular; klappt sie, schliesst es und
 * die Meldung steht auf der Seite. Gestaltet wie in iOS: ✕ links, der eine
 * Knopf unten fest, Datum und Uhrzeit in grauen Feldern mit Kalender und
 * Uhr, Rueckfragen als Dialog.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.DatumFeld
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.FussLeiste
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.GrossStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.WahlKapseln
import de.tcmuckensturm.app.bildschirme.ZeitFeld
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.SerienTermin
import de.tcmuckensturm.app.daten.VerwaltungsStand
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.kern.Zeit
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import java.util.UUID
import kotlinx.coroutines.launch

/** Das Blatt als Bottom Sheet, ganz aufgezogen; die Zurueck-Geste schliesst es. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun VerwaltungBlattFenster(m: VerwaltungModell, blatt: VerwaltungBlatt) {
    val f = TcmTheme.farben
    val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    // Erst zuschieben, dann entfernen - sonst springt das Blatt weg.
    val schliessen: () -> Unit = { scope.launch { zustand.hide() }.invokeOnCompletion { m.blatt = null } }
    ModalBottomSheet(
        onDismissRequest = { m.blatt = null },
        sheetState = zustand,
        containerColor = f.bg,
        shape = RoundedCornerShape(topStart = Radius.blatt, topEnd = Radius.blatt),
        dragHandle = { BottomSheetDefaults.DragHandle(color = f.line2) },
    ) {
        VerwaltungBlattInhalt(m, blatt, schliessen)
    }
}

/** Der Inhalt eines Blatts, ohne das Sheet drumherum (auch fuer die Screenshot-Tests). */
@Composable
fun VerwaltungBlattInhalt(m: VerwaltungModell, blatt: VerwaltungBlatt, zu: () -> Unit) {
    val s = m.stand ?: return
    when (blatt) {
        VerwaltungBlatt.Sperren -> SperrenBlatt(m, s, zu)
        VerwaltungBlatt.SerieAnlegen -> SerieAnlegenBlatt(m, s, zu)
        is VerwaltungBlatt.SerieAendern -> SerieBlatt(m, blatt.serie, zu)
    }
}

// ---- Bausteine --------------------------------------------------------------------------

/**
 * Rahmen eines Blatts wie FormBlatt in iOS: links rund ✕, mittig der Titel,
 * der Inhalt rollt, unten fest der eine Knopf. Mit Aenderungen fragt ✕ erst nach.
 */
@Composable
internal fun FormBlatt(
    titel: String,
    geaendert: Boolean,
    laeuft: Boolean,
    knopf: String,
    knopfGesperrt: Boolean,
    knopfStil: GrossStil = GrossStil.HAUPT,
    speichern: () -> Unit,
    fussHinweis: String? = null,
    /**
     * Mit Angabe schuetzt das Blatt Eingaben: Es meldet, ob Wischen es
     * schliessen darf, und die Zurueck-Taste fragt wie das ✕ erst nach.
     */
    schutz: ((Boolean) -> Unit)? = null,
    zu: () -> Unit,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    var verwerfen by remember { mutableStateOf(false) }
    if (schutz != null) {
        LaunchedEffect(geaendert, laeuft) { schutz(geaendert || laeuft) }
        BackHandler(enabled = geaendert || laeuft) { if (!laeuft) verwerfen = true }
    }
    Column(Modifier.fillMaxWidth().background(f.bg).imePadding().navigationBarsPadding()) {
        ZurueckKopf(
            titel,
            symbol = Icons.Outlined.Close,
            label = "Schließen",
            // Mit Schutz schliesst das Kreuz nicht, solange gespeichert wird: die Antwort gehoert zu diesem Blatt.
            aktion = { if (schutz != null && laeuft) Unit else if (geaendert) verwerfen = true else zu() },
            zeilen = 2,
        )
        Column(
            Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Entwurf.rand)
                .padding(top = 8.dp, bottom = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            content = inhalt,
        )
        FussLeiste {
            GrossKnopf(knopf, stil = knopfStil, laeuft = laeuft, gesperrt = knopfGesperrt || laeuft, aktion = speichern)
            if (fussHinweis != null) {
                Text(
                    fussHinweis,
                    style = Entwurf.footnote,
                    color = f.ink2,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                )
            }
        }
    }
    if (verwerfen) {
        Rueckfrage(
            titel = "Änderungen verwerfen?",
            aktion = "Verwerfen",
            abbrechenText = "Weiter bearbeiten",
            abbrechen = { verwerfen = false },
            bestaetigen = {
                verwerfen = false
                zu()
            },
        )
    }
}

/** Speichern eines Blatts: `laeuft` sperrt das Blatt, `senden` startet es. */
internal class BlattSpeichern(val laeuft: Boolean, val senden: (aufruf: suspend () -> String?) -> Unit)

/**
 * Speichern aus einem Blatt (SeitenModell.blattSpeichern): Die Kennung
 * uebersteht eine Drehung, so holt genau dieses Blatt die Antwort ab, auch
 * wiederhergestellt. Ein anders geoeffnetes Blatt trifft sie nicht; kommt das
 * Blatt nicht wieder, steht eine Ablehnung oben auf der Seite.
 *
 * Ein Erfolg bleibt liegen, bis das Blatt wirklich weg ist: Wird es beim
 * Zuschieben wiederhergestellt (etwa eine Drehung vor schliessen()), bleibt
 * es gesperrt und schliesst gleich wieder, statt ein zweites Speichern zu
 * erlauben.
 */
@Composable
internal fun rememberBlattSpeichern(m: SeitenModell<*>, fertig: (fehler: String?) -> Unit): BlattSpeichern {
    val kennung = rememberSaveable { UUID.randomUUID().toString() }
    DisposableEffect(m, kennung) {
        m.blattZeigt(kennung)
        onDispose { m.blattWeg(kennung) }
    }
    val nachher by rememberUpdatedState(fertig)
    val antwort = m.blattAntwort?.takeIf { it.blatt == kennung }
    LaunchedEffect(antwort) {
        if (antwort != null) {
            if (antwort.fehler != null) m.blattAntwortAbgeholt(antwort)
            nachher(antwort.fehler)
        }
    }
    val senden = remember(m, kennung) { { aufruf: suspend () -> String? -> m.blattSpeichern(kennung, aufruf) } }
    return BlattSpeichern(laeuft = m.blattLaeuft || (antwort != null && antwort.fehler == null), senden = senden)
}

/** Fehler der Datenbank als rote Flaeche im Formular. */
@Composable
internal fun BlattFehler(text: String) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .background(f.red.copy(alpha = 0.1f), RoundedCornerShape(16.dp))
            .padding(14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Assertive },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
        Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = f.redInk)
    }
}

/** Ueberschrift eines Abschnitts im Blatt, rechts optional ein blauer Verweis. */
@Composable
internal fun AbschnittTitel(titel: String, verweis: String? = null, verweisName: String? = null, aktion: (() -> Unit)? = null) {
    val f = TcmTheme.farben
    Row(Modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(titel, style = Entwurf.schrift(21.sp, FontWeight.Bold, (-0.3).sp), color = f.ink, modifier = Modifier.weight(1f).semantics { heading() })
        if (verweis != null && aktion != null) {
            Text(
                verweis,
                style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
                color = f.blueInk,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = aktion)
                    .semantics { contentDescription = verweisName ?: verweis }
                    .padding(horizontal = 4.dp, vertical = 8.dp),
            )
        }
    }
}

/** Grauer Satz unter einem Abschnitt. */
@Composable
internal fun BlattNotiz(text: String) {
    Text(text, style = Entwurf.schrift(14.sp), color = TcmTheme.farben.ink2)
}

/** Von und Bis als zwei graue Felder nebeneinander. */
@Composable
private fun VonBis(von: String, bis: String, vonSetzen: (String) -> Unit, bisSetzen: (String) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        ZeitFeld("Von", von, vonSetzen, Modifier.weight(1f))
        ZeitFeld("Bis", bis, bisSetzen, Modifier.weight(1f))
    }
}

/** Runde Knoepfe wie im Entwurf ("1 2 3 …", "Mo Di …"): gewaehlt blau gefuellt. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun <W> KreisWahl(optionen: List<Triple<W, String, String>>, gewaehlt: (W) -> Boolean, mehrfach: Boolean = false, tippen: (W) -> Unit) {
    val f = TcmTheme.farben
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for ((wert, text, name) in optionen) {
            val an = gewaehlt(wert)
            Box(
                Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(if (an) f.blue else f.surf)
                    .border(1.dp, if (an) f.blue else f.line2, CircleShape)
                    .then(
                        if (mehrfach) {
                            Modifier.toggleable(an, role = Role.Checkbox) { tippen(wert) }
                        } else {
                            Modifier.selectable(an, role = Role.RadioButton) { tippen(wert) }
                        },
                    )
                    .semantics { contentDescription = name },
                contentAlignment = Alignment.Center,
            ) {
                GedeckelteSchrift {
                    Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (an) f.onBrand else f.ink, maxLines = 1)
                }
            }
        }
    }
}

/** Was die Vorschau findet: gruen ohne Kollision, sonst rot mit den Terminen im Weg. */
@Composable
private fun Folgen(text: String, ok: Boolean, zeilen: List<String> = emptyList()) {
    val f = TcmTheme.farben
    Column(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(
                if (ok) Icons.Filled.CheckCircle else Icons.Filled.Warning,
                contentDescription = null,
                tint = if (ok) f.greenInk else f.redInk,
                modifier = Modifier.size(18.dp),
            )
            Text(text, style = Entwurf.schrift(15.sp, FontWeight.SemiBold), color = if (ok) f.greenInk else f.redInk)
        }
        for (z in zeilen) {
            Text(z, style = Entwurf.subheadline.copy(fontFeatureSettings = "tnum"), color = f.ink)
        }
    }
}

/** Die Rueckfrage vor dem Verdraengen (confirmationDialog in iOS). */
@Composable
private fun VerdraengenFrage(kollisionen: Int, ja: () -> Unit, nein: () -> Unit) {
    Rueckfrage(
        titel = PlaetzeLogik.imWegText(kollisionen),
        aktion = PlaetzeLogik.verdraengenText(kollisionen),
        abbrechenText = "Doch nicht",
        abbrechen = nein,
        bestaetigen = ja,
    )
}

/** Der Tag von heute in Berlin, deutsch geschrieben. */
private fun heute(m: VerwaltungModell): String = VerwaltungLogik.isoZuDeutsch(Zeit.berlinDay(m.jetzt))

// ---- Plaetze sperren --------------------------------------------------------------------

@Composable
private fun SperrenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    val plaetze = stand.aktivePlaetze
    var gewaehlt by remember { mutableStateOf(listOf<String>()) }
    // Vorgabe aus den Einstellungen, nicht fest eingetippt.
    var tag by rememberSaveable { mutableStateOf(heute(m)) }
    var von by rememberSaveable { mutableStateOf(stand.oeffnung) }
    var bis by rememberSaveable { mutableStateOf(stand.schluss) }
    var art by rememberSaveable { mutableStateOf(stand.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege") }
    var grund by rememberSaveable { mutableStateOf("") }
    var kollisionen by remember { mutableStateOf<Int?>(null) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val alleGewaehlt = plaetze.isNotEmpty() && gewaehlt.size == plaetze.size

    // Jede Aenderung macht eine alte Kollisionszahl ungueltig.
    fun geaendert(setze: () -> Unit) {
        setze()
        kollisionen = null
    }

    fun absenden(verdraengen: Boolean) {
        if (laeuft) return
        laeuft = true
        scope.launch {
            val e = m.quelle.sperre(gewaehlt, tag, von, bis, art, grund, verdraengen)
            laeuft = false
            if (e.ok) {
                m.erledigt(e)
            } else {
                kollisionen = e.kollisionen
                fehler = if (e.kollisionen == null) e.meldung else null
            }
        }
    }

    FormBlatt(
        titel = "Plätze sperren",
        geaendert = gewaehlt.isNotEmpty() || grund.isNotEmpty(),
        laeuft = laeuft,
        knopf = VerwaltungLogik.sperrenKnopf(plaetze.filter { it.id in gewaehlt }.map { VerwaltungLogik.platzChip(it.kurzname) }),
        knopfGesperrt = gewaehlt.isEmpty() || tag.isBlank(),
        speichern = { absenden(verdraengen = false) },
        zu = zu,
    ) {
        fehler?.let { BlattFehler(it) }
        AbschnittTitel(
            "Plätze",
            verweis = if (alleGewaehlt) "Keinen" else "Alle",
            verweisName = if (alleGewaehlt) "Keinen Platz wählen" else "Alle Plätze wählen",
        ) { geaendert { gewaehlt = if (alleGewaehlt) emptyList() else plaetze.map { it.id } } }
        KreisWahl(
            plaetze.map { Triple(it.id, VerwaltungLogik.platzChip(it.kurzname), it.name ?: "Platz ${VerwaltungLogik.platzChip(it.kurzname)}") },
            gewaehlt = { it in gewaehlt },
            mehrfach = true,
        ) { id -> geaendert { gewaehlt = if (id in gewaehlt) gewaehlt - id else gewaehlt + id } }
        AbschnittTitel("Zeit")
        DatumFeld("Tag", tag, { geaendert { tag = it } }, anzeige = { d -> VerwaltungLogik.deutschZuIso(d)?.let(PlaetzeLogik::tagLang) ?: d })
        VonBis(von, bis, { geaendert { von = it } }, { geaendert { bis = it } })
        AbschnittTitel("Art")
        WahlKapseln(stand.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, art, { geaendert { art = it } })
        RahmenFeld("Grund", grund, { grund = it }, platzhalter = "Freiwillig", stil = FeldStil.GRAU, bedienName = "Grund")
        BlattNotiz("Regen, Turnier, Platzpflege. Bestehende Buchungen werden erst nach Rückfrage verdrängt.")
    }
    kollisionen?.let { k -> VerdraengenFrage(k, ja = { absenden(verdraengen = true) }, nein = { kollisionen = null }) }
}

// ---- Serie anlegen ----------------------------------------------------------------------

@Composable
private fun SerieAnlegenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, zu: () -> Unit) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    var form by remember {
        val heute = m.jetzt.atZone(Zeit.berlinZone).toLocalDate()
        mutableStateOf(
            SerienEingabe(
                courtId = stand.aktivePlaetze.firstOrNull()?.id ?: "",
                bookingTypeCode = stand.blockungsarten.firstOrNull()?.schluessel ?: "training",
                weekday = heute.dayOfWeek.value % 7,
                startTime = "18:30",
                endTime = "20:00",
                validFrom = VerwaltungLogik.isoZuDeutsch(heute.toString()),
                validTo = VerwaltungLogik.isoZuDeutsch(heute.plusDays(7).toString()),
                title = "",
            ),
        )
    }
    var vorschau by remember { mutableStateOf<List<SerienTermin>?>(null) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    var nachfragen by remember { mutableStateOf(false) }
    val ergebnis = remember { BringIntoViewRequester() }
    val kollisionen = vorschau.orEmpty().filter { it.belegungId != null }

    // Jede Aenderung macht die Vorschau ungueltig.
    fun setze(neu: SerienEingabe) {
        form = neu
        vorschau = null
        nachfragen = false
        fehler = null
    }

    fun pruefen() {
        if (laeuft) return
        laeuft = true
        val eingabe = form
        scope.launch {
            val antwort = m.quelle.vorschau(eingabe)
            laeuft = false
            if (form != eingabe) return@launch
            antwort
                .onSuccess {
                    vorschau = it
                    fehler = null
                }
                .onFailure { fehler = it.message }
        }
    }

    fun anlegen(verdraengen: Boolean) {
        if (laeuft) return
        laeuft = true
        val eingabe = form
        scope.launch {
            val e = m.quelle.legeSerieAn(eingabe, verdraengen)
            laeuft = false
            if (e.ok) m.erledigt(e) else {
                vorschau = null
                fehler = e.meldung
            }
        }
    }

    val v = vorschau
    val schritt = VerwaltungLogik.serienAktion(v)
    FormBlatt(
        titel = "Serie anlegen",
        geaendert = form.title.isNotEmpty(),
        laeuft = laeuft,
        knopf = if (v.isNullOrEmpty()) "Vorschau" else VerwaltungLogik.anlegenText(v.size, kollisionen.size),
        knopfGesperrt = form.title.isBlank() || schritt == VerwaltungLogik.SerienAktion.LEER,
        speichern = {
            when (schritt) {
                VerwaltungLogik.SerienAktion.PRUEFEN -> pruefen()
                VerwaltungLogik.SerienAktion.LEER -> Unit
                VerwaltungLogik.SerienAktion.NACHFRAGEN -> nachfragen = true
                VerwaltungLogik.SerienAktion.ANLEGEN -> anlegen(verdraengen = false)
            }
        },
        fussHinweis = if (v == null) "Erst die Vorschau zeigt, was im Weg liegt." else null,
        zu = zu,
    ) {
        fehler?.let { BlattFehler(it) }
        RahmenFeld("Titel", form.title, { setze(form.copy(title = it)) }, platzhalter = "etwa Jugendtraining", stil = FeldStil.GRAU, bedienName = "Titel")
        AbschnittTitel("Art")
        WahlKapseln(stand.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, form.bookingTypeCode, { setze(form.copy(bookingTypeCode = it)) })
        AbschnittTitel("Platz")
        KreisWahl(
            stand.aktivePlaetze.map { Triple(it.id, VerwaltungLogik.platzChip(it.kurzname), it.name ?: VerwaltungLogik.platzChip(it.kurzname)) },
            gewaehlt = { it == form.courtId },
        ) { setze(form.copy(courtId = it)) }
        AbschnittTitel("Wann")
        KreisWahl(
            VerwaltungLogik.wochentagWahl.map { (wert, kurz) -> Triple(wert, kurz, Zeit.wochentageLang[wert % 7]) },
            gewaehlt = { it == form.weekday },
        ) { setze(form.copy(weekday = it)) }
        VonBis(form.startTime, form.endTime, { setze(form.copy(startTime = it)) }, { setze(form.copy(endTime = it)) })
        AbschnittTitel("Zeitraum")
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            DatumFeld("Ab", form.validFrom, { setze(form.copy(validFrom = it)) }, Modifier.weight(1f))
            DatumFeld("Bis", form.validTo, { setze(form.copy(validTo = it)) }, Modifier.weight(1f))
        }
        if (v != null) {
            LaunchedEffect(v) { ergebnis.bringIntoView() }
            Column(Modifier.bringIntoViewRequester(ergebnis)) {
                AbschnittTitel("Vorschau")
                Folgen(
                    VerwaltungLogik.vorschauText(v.size, kollisionen.size),
                    ok = schritt == VerwaltungLogik.SerienAktion.ANLEGEN,
                    zeilen = kollisionen.map { VerwaltungLogik.kollisionsZeile(it.beginn, it.belegtVon, it.sorte) },
                )
            }
        } else {
            // Wie im Entwurf: in einem Satz, was angelegt wird.
            Row(
                Modifier.fillMaxWidth().background(f.blueSoft, RoundedCornerShape(16.dp)).padding(14.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(Symbol.kalender, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
                Text(VerwaltungLogik.serienSatz(form, stand.aktivePlaetze), style = Entwurf.schrift(15.sp), color = f.ink)
            }
        }
    }
    if (nachfragen && schritt == VerwaltungLogik.SerienAktion.NACHFRAGEN) {
        Rueckfrage(
            titel = PlaetzeLogik.imWegText(kollisionen.size),
            aktion = PlaetzeLogik.verdraengenText(kollisionen.size),
            abbrechenText = "Doch nicht",
            abbrechen = { nachfragen = false },
            bestaetigen = {
                nachfragen = false
                anlegen(verdraengen = true)
            },
        )
    }
}

// ---- Serie aendern oder beenden ---------------------------------------------------------

/**
 * Platz und Wochentag lassen sich nicht aendern: wer die aendert, meint
 * eine andere Serie und legt sie besser neu an.
 */
@Composable
private fun SerieBlatt(m: VerwaltungModell, serie: Serie, zu: () -> Unit) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    val anfang = remember(serie.id) {
        listOf((serie.beginn ?: "").take(5), (serie.ende ?: "").take(5), serie.titel ?: "", VerwaltungLogik.isoZuDeutsch(serie.gueltigBis))
    }
    var von by rememberSaveable(serie.id) { mutableStateOf(anfang[0]) }
    var bis by rememberSaveable(serie.id) { mutableStateOf(anfang[1]) }
    var titel by rememberSaveable(serie.id) { mutableStateOf(anfang[2]) }
    var ende by rememberSaveable(serie.id) { mutableStateOf(anfang[3]) }
    var kollisionen by remember { mutableStateOf<Int?>(null) }
    var beendenFrage by remember { mutableStateOf(false) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val geaendert = listOf(von, bis, titel, ende) != anfang

    fun ausfuehren(aufruf: suspend () -> PlatzErgebnis, mitKollisionen: Boolean) {
        if (laeuft) return
        laeuft = true
        scope.launch {
            val e = aufruf()
            laeuft = false
            when {
                e.ok -> m.erledigt(e)
                mitKollisionen -> {
                    kollisionen = e.kollisionen
                    fehler = if (e.kollisionen == null) e.meldung else null
                }
                else -> fehler = e.meldung
            }
        }
    }

    fun speichern(verdraengen: Boolean) =
        ausfuehren({ m.quelle.aendereSerie(serie.id, von, bis, titel, ende, verdraengen) }, mitKollisionen = true)

    // Jede Aenderung macht eine alte Kollisionszahl ungueltig.
    fun zuruecksetzend(setze: (String) -> Unit): (String) -> Unit = {
        setze(it)
        kollisionen = null
    }

    FormBlatt(
        titel = "Serie",
        geaendert = geaendert,
        laeuft = laeuft,
        knopf = "Änderung speichern",
        knopfGesperrt = !geaendert || titel.isBlank(),
        speichern = { speichern(verdraengen = false) },
        zu = zu,
    ) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                serie.titel ?: "Serie",
                style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).copy(lineHeight = 34.sp),
                color = f.ink,
                modifier = Modifier.semantics { heading() },
            )
            Text(VerwaltungLogik.serienUnterzeile(serie.platzName, serie.wochentag, serie.artName), style = Entwurf.schrift(16.sp), color = f.ink2)
        }
        fehler?.let { BlattFehler(it) }
        RahmenFeld("Titel", titel, { titel = it }, stil = FeldStil.GRAU, bedienName = "Titel")
        VonBis(von, bis, zuruecksetzend { von = it }, zuruecksetzend { bis = it })
        DatumFeld("Läuft bis", ende, zuruecksetzend { ende = it })
        BlattNotiz("Vergangene Termine bleiben stehen. Geändert wird ab heute: die künftigen werden abgesagt und in der neuen Lage neu angelegt.")
        Karte {
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(14.dp)) {
                Text("Offene Termine", style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
                Text("${serie.kuenftige ?: 0}", style = Entwurf.body.copy(fontFeatureSettings = "tnum"), color = f.ink2)
            }
        }
        // Zerstoerendes am Ende, mit Rueckfrage.
        Box(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 50.dp)
                .clip(CircleShape)
                .background(f.red.copy(alpha = 0.1f))
                .clickable(enabled = !laeuft, role = Role.Button) { beendenFrage = true },
            contentAlignment = Alignment.Center,
        ) {
            Text("Serie beenden", style = Entwurf.headline, color = f.redInk)
        }
    }
    if (beendenFrage) {
        Rueckfrage(
            titel = "Serie beenden?",
            nachricht = "Vergangene Termine bleiben stehen, die künftigen werden abgesagt.",
            aktion = "${serie.kuenftige ?: 0} Termine absagen",
            abbrechenText = "Doch nicht",
            abbrechen = { beendenFrage = false },
            bestaetigen = {
                beendenFrage = false
                ausfuehren({ m.quelle.beendeSerie(serie.id) }, mitKollisionen = false)
            },
        )
    }
    kollisionen?.let { k -> VerdraengenFrage(k, ja = { speichern(verdraengen = true) }, nein = { kollisionen = null }) }
}
