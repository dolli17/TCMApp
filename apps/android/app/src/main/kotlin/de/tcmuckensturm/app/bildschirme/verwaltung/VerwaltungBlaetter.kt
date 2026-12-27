/*
 * Die Blaetter der Verwaltung (apps/mobile/src/components/verwaltung/plaetze,
 * Bildschirme/Verwaltung/VerwaltungBlaetter.swift)
 *
 * Plaetze sperren, Serie anlegen und eine Serie aendern oder beenden. Alle
 * drei zweistufig wie im Web: erst zaehlen bzw. die Vorschau, dann fragen,
 * dann verdraengen. Wer danach etwas aendert, muss neu pruefen - sonst
 * gaelte eine alte Zahl. Scheitert eine Aktion, bleibt das Blatt offen und
 * der Grund der Datenbank steht am Knopf; klappt sie, zeigt er den Haken, das
 * Blatt schliesst und die Meldung steht auf der Seite. Gestaltet wie in iOS:
 * ✕ links, der eine Knopf unten fest, Datum und Uhrzeit in grauen Feldern mit
 * Kalender und Uhr, Rueckfragen als Dialog.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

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
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.BlattSchutz
import de.tcmuckensturm.app.bildschirme.DatumFeld
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.GedeckelteSchrift
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopfaufschrift
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.SeiteMitLeiste
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.WahlKapseln
import de.tcmuckensturm.app.bildschirme.ZeitFeld
import de.tcmuckensturm.app.bildschirme.ZurueckKopf
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.ladezustand
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import de.tcmuckensturm.app.bildschirme.verein.Ladekreis
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.SerienTermin
import de.tcmuckensturm.app.daten.VerwaltungsStand
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Zeit
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester

/** Das Blatt als Bottom Sheet, ganz aufgezogen; Wischen und Zurueck schliessen es ohne Rueckfrage. */
@Composable
fun VerwaltungBlattFenster(m: VerwaltungModell, offen: VerwaltungBlatt) {
    BlattFenster(melden = { text, _ -> m.melden(text) }, weg = { if (m.blatt === offen) m.blatt = null }, schuetzt = false) { blatt ->
        VerwaltungBlattInhalt(m, offen, blatt)
    }
}

/** Der Inhalt eines Blatts, ohne das Sheet drumherum (auch fuer die Screenshot-Tests). */
@Composable
fun VerwaltungBlattInhalt(m: VerwaltungModell, offen: VerwaltungBlatt, blatt: Blatt) {
    val s = blatt.fest(m.stand) ?: return
    when (offen) {
        VerwaltungBlatt.Sperren -> SperrenBlatt(m, s, blatt)
        VerwaltungBlatt.SerieAnlegen -> SerieAnlegenBlatt(m, s, blatt)
        is VerwaltungBlatt.SerieAendern -> if (m.veraltet && !blatt.hatStand) {
            BlattOhneStand("Serie", "Änderung speichern", blatt, m.fehler, m.aktualisiert, m::vonHand)
        } else {
            // Angetippt war vielleicht noch der alte Stand. Ab hier bleibt sie, wie sie beim Oeffnen war.
            val serie by blatt.merken("serie") { s.serien.firstOrNull { it.id == offen.serie.id } ?: offen.serie }
            SerieBlatt(m, blatt.geladen(serie) { false }, blatt)
        }
    }
}

// ---- Bausteine --------------------------------------------------------------------------

/**
 * Rahmen eines Blatts wie FormBlatt in iOS: links rund ✕, mittig der Titel,
 * der Inhalt rollt, unten fest der eine Knopf, der Laden, Fehler und Haken
 * selbst zeigt. Mit Aenderungen fragt ✕ erst nach.
 */
@Composable
internal fun FormBlatt(
    titel: String,
    blatt: Blatt,
    geaendert: Boolean,
    knopf: String,
    knopfGesperrt: Boolean,
    speichern: () -> Unit,
    fussHinweis: String? = null,
    /** Auch die Zurueck-Taste fragt nach; gehoert zu [BlattFenster] mit `schuetzt`. */
    auchTaste: Boolean = true,
    /** Zeigt gerade ein anderer Knopf im Blatt dessen Vorgang, bekommt der untere einen eigenen, der ruht. */
    vorgang: Knopfvorgang = blatt.vorgang,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    BlattSchutz(blatt, geaendert, auchTaste = auchTaste)
    Column(Modifier.fillMaxWidth().background(f.bg).imePadding().navigationBarsPadding()) {
        // Das Kreuz schliesst nicht, solange gesendet wird: Die Antwort gehoert zu diesem Blatt.
        ZurueckKopf(titel, symbol = Icons.Outlined.Close, label = "Schließen", gesperrt = blatt.laeuft, aktion = blatt::zurueck, zeilen = 2)
        SeiteMitLeiste(
            leiste = {
                KnopfGruppe(vorgang, inLeiste = true) {
                    // Sendet der andere Knopf, nimmt dieser nichts an, sieht aber aus wie vorher.
                    val wartet = vorgang !== blatt.vorgang && blatt.vorgang.knopfZu
                    GrossKnopf(knopf, gesperrt = knopfGesperrt, laeuft = wartet && !knopfGesperrt, bild = it, aktion = speichern)
                }
                if (fussHinweis != null) {
                    Text(
                        fussHinweis,
                        style = Entwurf.footnote,
                        color = f.ink2,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    )
                }
            },
            modifier = Modifier.weight(1f, fill = false),
            fuellt = false,
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .eingabenStehen(blatt.vorgang)
                    .padding(horizontal = Entwurf.rand)
                    .padding(top = 8.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                content = inhalt,
            )
        }
    }
}

/**
 * Statt eines Formulars, das den alten Stand zurueckschriebe: Seit ihm hat ein Blatt davor etwas geaendert, und der
 * neue ist noch nicht da.
 */
@Composable
internal fun BlattOhneStand(titel: String, knopf: String, blatt: Blatt, fehler: String?, laeuft: Boolean, erneut: () -> Unit) =
    FormBlatt(titel, blatt, geaendert = false, knopf = knopf, knopfGesperrt = true, speichern = {}) {
        if (fehler != null) FehlerKarte(fehler, laeuft, erneut) else Ladekreis()
    }

/** Etwas im Formular liess sich nicht laden. */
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
private fun VonBis(von: String, bis: String, vorgang: Knopfvorgang, vonSetzen: (String) -> Unit, bisSetzen: (String) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        ZeitFeld("Von", von, vonSetzen, Modifier.weight(1f), vorgang)
        ZeitFeld("Bis", bis, bisSetzen, Modifier.weight(1f), vorgang)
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
private fun SperrenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, blatt: Blatt) {
    val v = blatt.vorgang
    val plaetze = stand.aktivePlaetze
    var gewaehlt by blatt.merken("plaetze") { listOf<String>() }
    // Vorgabe aus den Einstellungen, nicht fest eingetippt.
    var tag by rememberSaveable { mutableStateOf(heute(m)) }
    var von by rememberSaveable { mutableStateOf(stand.oeffnung) }
    var bis by rememberSaveable { mutableStateOf(stand.schluss) }
    var art by rememberSaveable { mutableStateOf(stand.blockungsarten.firstOrNull()?.schluessel ?: "platzpflege") }
    var grund by rememberSaveable { mutableStateOf("") }
    var kollisionen by blatt.merken<Int?>("kollisionen") { null }
    val alleGewaehlt = plaetze.isNotEmpty() && gewaehlt.size == plaetze.size

    // Eine Eingabe, bevor die Rueckfrage zu sehen ist, macht deren Zahl falsch. Dann wird neu geprueft.
    fun <W> setze(neu: (W) -> Unit): (W) -> Unit = v.eingabe {
        kollisionen = null
        neu(it)
    }

    fun absenden(verdraengen: Boolean) = v.senden {
        m.ausgang(m.quelle.sperre(gewaehlt, tag, von, bis, art, grund, verdraengen), "Die Plätze sind vielleicht schon gesperrt.") { kollisionen = it }
    }

    val alleSetzen = setze<Unit> { gewaehlt = if (alleGewaehlt) emptyList() else plaetze.map { it.id } }
    FormBlatt(
        titel = "Plätze sperren",
        blatt = blatt,
        geaendert = gewaehlt.isNotEmpty() || grund.isNotEmpty(),
        knopf = VerwaltungLogik.sperrenKnopf(plaetze.filter { it.id in gewaehlt }.map { VerwaltungLogik.platzChip(it.kurzname) }),
        knopfGesperrt = gewaehlt.isEmpty() || tag.isBlank(),
        speichern = { absenden(verdraengen = false) },
        auchTaste = false,
    ) {
        AbschnittTitel(
            "Plätze",
            verweis = if (alleGewaehlt) "Keinen" else "Alle",
            verweisName = if (alleGewaehlt) "Keinen Platz wählen" else "Alle Plätze wählen",
            aktion = { alleSetzen(Unit) },
        )
        KreisWahl(
            plaetze.map { Triple(it.id, VerwaltungLogik.platzChip(it.kurzname), it.name ?: "Platz ${VerwaltungLogik.platzChip(it.kurzname)}") },
            gewaehlt = { it in gewaehlt },
            mehrfach = true,
            tippen = setze { id -> gewaehlt = if (id in gewaehlt) gewaehlt - id else gewaehlt + id },
        )
        AbschnittTitel("Zeit")
        DatumFeld("Tag", tag, setze { tag = it }, anzeige = { d -> VerwaltungLogik.deutschZuIso(d)?.let(PlaetzeLogik::tagLang) ?: d }, vorgang = v)
        VonBis(von, bis, v, setze { von = it }, setze { bis = it })
        AbschnittTitel("Art")
        WahlKapseln(stand.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, art, setze { art = it })
        RahmenFeld("Grund", grund, setze { grund = it }, hinweis = "Freiwillig", stil = FeldStil.GRAU)
        BlattNotiz("Regen, Turnier, Platzpflege. Bestehende Buchungen werden erst nach Rückfrage verdrängt.")
    }
    kollisionen?.let { k ->
        VerdraengenFrage(
            k,
            ja = {
                // Null: Eine Eingabe hat die Frage schon zurueckgenommen, sie steht nur noch da.
                if (kollisionen != null) {
                    kollisionen = null
                    absenden(verdraengen = true)
                }
            },
            nein = { kollisionen = null },
        )
    }
}

// ---- Serie anlegen ----------------------------------------------------------------------

@Composable
private fun SerieAnlegenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, blatt: Blatt) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    var form by blatt.merken("form") {
        val heute = m.jetzt.atZone(Zeit.berlinZone).toLocalDate()
        SerienEingabe(
            courtId = stand.aktivePlaetze.firstOrNull()?.id ?: "",
            bookingTypeCode = stand.blockungsarten.firstOrNull()?.schluessel ?: "training",
            weekday = heute.dayOfWeek.value % 7,
            startTime = "18:30",
            endTime = "20:00",
            validFrom = VerwaltungLogik.isoZuDeutsch(heute.toString()),
            validTo = VerwaltungLogik.isoZuDeutsch(heute.plusDays(7).toString()),
            title = "",
        )
    }
    var vorschau by blatt.merken<List<SerienTermin>?>("vorschau") { null }
    var nachfragen by blatt.merken("nachfragen") { false }
    val ergebnis = remember { BringIntoViewRequester() }
    val kollisionen = vorschau.orEmpty().filter { it.belegungId != null }

    // Jede Aenderung macht die Vorschau ungueltig, und mit ihr die Rueckfrage dazu.
    fun <W> setze(neu: (W) -> SerienEingabe): (W) -> Unit = vorgang.eingabe {
        form = neu(it)
        vorschau = null
        nachfragen = false
    }

    // Die Vorschau aendert nichts und darf beliebig oft kommen.
    fun pruefen() = vorgang.senden {
        m.quelle.vorschau(form).fold(
            onSuccess = {
                vorschau = it
                // Aus "Vorschau" oder "Erneut versuchen" wird "3 Termine anlegen".
                Knopfstand.Umbenannt
            },
            onFailure = { Knopfstand.Gescheitert(Knopffehler(it.message ?: "", erneut = (it as? Meldung)?.ohneAntwort == true)) },
        )
    }

    fun anlegen(verdraengen: Boolean) = vorgang.senden {
        val e = m.quelle.legeSerieAn(form, verdraengen)
        // Der naechste Versuch beginnt mit einer neuen Vorschau. Kam die Serie doch an, liegt sie dort im Weg.
        if (!e.ok) vorschau = null
        m.ausgang(e, "Die Serie ist vielleicht schon angelegt.")
    }

    val v = vorschau
    val schritt = VerwaltungLogik.serienAktion(v)
    FormBlatt(
        titel = "Serie anlegen",
        blatt = blatt,
        geaendert = form.title.isNotEmpty(),
        knopf = if (v.isNullOrEmpty()) "Vorschau" else VerwaltungLogik.anlegenText(v.size, kollisionen.size),
        knopfGesperrt = form.title.isBlank() || schritt == VerwaltungLogik.SerienAktion.LEER,
        speichern = {
            // Angelegt wird nur, was gerade zu sehen ist. Kam vor dem naechsten Bild noch eine Eingabe, wird geprueft.
            when (if (vorschau === v) schritt else VerwaltungLogik.SerienAktion.PRUEFEN) {
                VerwaltungLogik.SerienAktion.PRUEFEN -> pruefen()
                VerwaltungLogik.SerienAktion.LEER -> Unit
                VerwaltungLogik.SerienAktion.NACHFRAGEN -> nachfragen = true
                VerwaltungLogik.SerienAktion.ANLEGEN -> anlegen(verdraengen = false)
            }
        },
        fussHinweis = if (v == null) "Erst die Vorschau zeigt, was im Weg liegt." else null,
        auchTaste = false,
    ) {
        RahmenFeld("Titel", form.title, setze { form.copy(title = it) }, hinweis = "z. B. Jugendtraining", stil = FeldStil.GRAU)
        AbschnittTitel("Art")
        WahlKapseln(stand.blockungsarten.map { it.schluessel to (it.name ?: it.schluessel) }, form.bookingTypeCode, setze { form.copy(bookingTypeCode = it) })
        AbschnittTitel("Platz")
        KreisWahl(
            stand.aktivePlaetze.map { Triple(it.id, VerwaltungLogik.platzChip(it.kurzname), it.name ?: VerwaltungLogik.platzChip(it.kurzname)) },
            gewaehlt = { it == form.courtId },
            tippen = setze { form.copy(courtId = it) },
        )
        AbschnittTitel("Wann")
        KreisWahl(
            VerwaltungLogik.wochentagWahl.map { (wert, kurz) -> Triple(wert, kurz, Zeit.wochentageLang[wert % 7]) },
            gewaehlt = { it == form.weekday },
            tippen = setze { form.copy(weekday = it) },
        )
        VonBis(form.startTime, form.endTime, vorgang, setze { form.copy(startTime = it) }, setze { form.copy(endTime = it) })
        AbschnittTitel("Zeitraum")
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            DatumFeld("Ab", form.validFrom, setze { form.copy(validFrom = it) }, Modifier.weight(1f), vorgang = vorgang)
            DatumFeld("Bis", form.validTo, setze { form.copy(validTo = it) }, Modifier.weight(1f), vorgang = vorgang)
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
                if (nachfragen) {
                    nachfragen = false
                    anlegen(verdraengen = true)
                }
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
private fun SerieBlatt(m: VerwaltungModell, serie: Serie, blatt: Blatt) {
    val f = TcmTheme.farben
    val v = blatt.vorgang
    val anfang = remember(serie.id) {
        listOf((serie.beginn ?: "").take(5), (serie.ende ?: "").take(5), serie.titel ?: "", VerwaltungLogik.isoZuDeutsch(serie.gueltigBis))
    }
    var von by rememberSaveable(serie.id) { mutableStateOf(anfang[0]) }
    var bis by rememberSaveable(serie.id) { mutableStateOf(anfang[1]) }
    var titel by rememberSaveable(serie.id) { mutableStateOf(anfang[2]) }
    var ende by rememberSaveable(serie.id) { mutableStateOf(anfang[3]) }
    var kollisionen by blatt.merken<Int?>("kollisionen") { null }
    var beendenFrage by blatt.merken("beendenFrage") { false }
    // Zwei Knoepfe, ein Vorgang: Er gehoert dem, der zuletzt gesendet hat.
    var beendet by blatt.merken("beendet") { false }
    // Beim Beenden fehlte einmal die Antwort: Ein Ende, das hier schon gewaehlt war, legte die Termine wieder an.
    var vielleichtZuEnde by blatt.merken("vielleichtZuEnde") { false }
    // Enden, die ohne Antwort hinausgingen: Eines davon gilt vielleicht schon. Leer hiess, es bleibt, wie es ist.
    var unbeantwortet by blatt.merken("unbeantwortet") { emptySet<String>() }
    val ruht = remember { Knopfvorgang() }
    val geaendert = listOf(von, bis, titel, ende) != anfang

    // Wie beim Sperren. Zu "Serie beenden" gehoert keine Eingabe: Dessen Grund bleibt stehen.
    fun <W> setze(neu: (W) -> Unit): (W) -> Unit = {
        if (!v.gesperrt) {
            if (!beendet) v.fehlerVerwerfen()
            kollisionen = null
            neu(it)
        }
    }

    fun senden(beenden: Boolean, vielleicht: String, aufruf: suspend () -> PlatzErgebnis) {
        if (v.knopfZu) return
        if (beenden != beendet) v.fehlerVerwerfen()
        beendet = beenden
        // Auch eine Frage nach dem Verdraengen, die noch offen ist, gehoerte zum Versuch davor.
        kollisionen = null
        v.senden {
            val e = aufruf()
            if (beenden && e.ohneAntwort) vielleichtZuEnde = true
            m.ausgang(e, vielleicht) { kollisionen = it }
        }
    }

    fun speichern(verdraengen: Boolean) = senden(beenden = false, "Die Änderung ist vielleicht schon gespeichert.") {
        // Leer bleibt das Ende, wie es ist. Hat jemand anderes die Serie beendet, legte das alte ihre Termine neu an.
        // Ging schon ein neues ohne Antwort hinaus, kommt das alte nur ausdruecklich zurueck. Auch verdraengt wird nur
        // bis dorthin: Hat jemand die Serie verlaengert, standen die Buchungen danach nicht in der Rueckfrage.
        val neue = unbeantwortet - ""
        val wieVorher = ende == anfang[3]
        val ausdruecklich = neue.isNotEmpty() || verdraengen
        val fremd = if (wieVorher && ausdruecklich) m.fremdesEnde(serie.id, neue + anfang[3], unbeantwortet.isNotEmpty()) else null
        val gueltigBis = if (wieVorher && !ausdruecklich) "" else ende
        fremd ?: m.quelle.aendereSerie(serie.id, von, bis, titel, gueltigBis, verdraengen).also {
            if (it.ohneAntwort) unbeantwortet += gueltigBis
        }
    }

    FormBlatt(
        titel = "Serie",
        blatt = blatt,
        geaendert = geaendert,
        knopf = "Änderung speichern",
        knopfGesperrt = (!geaendert && unbeantwortet.isEmpty()) || titel.isBlank() || vielleichtZuEnde,
        speichern = { speichern(verdraengen = false) },
        auchTaste = false,
        vorgang = if (beendet) ruht else v,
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
        RahmenFeld("Titel", titel, setze { titel = it }, stil = FeldStil.GRAU)
        VonBis(von, bis, v, setze { von = it }, setze { bis = it })
        DatumFeld("Läuft bis", ende, setze { ende = it }, vorgang = v)
        BlattNotiz("Vergangene Termine bleiben stehen. Geändert wird ab heute: die künftigen werden abgesagt und in der neuen Lage neu angelegt.")
        Karte {
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(14.dp)) {
                Text("Offene Termine", style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
                Text("${serie.kuenftige ?: 0}", style = Entwurf.body.copy(fontFeatureSettings = "tnum"), color = f.ink2)
            }
        }
        // Zerstoerendes am Ende, mit Rueckfrage.
        KnopfGruppe(if (beendet) v else ruht, rot = true) { bild ->
            val druck = rememberKnopfdruck(gesperrt = !beendet && v.knopfZu, vorgang = bild.vorgang)
            Box(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 50.dp)
                    .druckbar(druck) { beendenFrage = true }
                    .eintauchen(druck, CircleShape, f.red.copy(alpha = 0.1f), bild = bild, getoent = f.redInk)
                    .ladezustand(bild),
                contentAlignment = Alignment.Center,
            ) {
                Knopfaufschrift("Serie beenden", f.redInk, bild, stil = Entwurf.headline)
            }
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
                senden(beenden = true, "Die Serie ist vielleicht schon beendet.") { m.quelle.beendeSerie(serie.id) }
            },
        )
    }
    kollisionen?.let { k ->
        VerdraengenFrage(
            k,
            ja = {
                if (kollisionen != null) {
                    kollisionen = null
                    speichern(verdraengen = true)
                }
            },
            nein = { kollisionen = null },
        )
    }
}
