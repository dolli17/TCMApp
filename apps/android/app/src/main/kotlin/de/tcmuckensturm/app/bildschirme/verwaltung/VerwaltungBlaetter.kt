/*
 * Die Blaetter der Verwaltung (apps/mobile/src/components/verwaltung/plaetze,
 * Bildschirme/Verwaltung/VerwaltungBlaetter.swift)
 *
 * Plaetze sperren, Serie anlegen und eine Serie aendern oder beenden. Alle
 * drei zweistufig wie im Web: erst zaehlen bzw. die Vorschau, dann fragen,
 * dann verdraengen. Wer danach etwas aendert, muss neu pruefen - sonst
 * gaelte eine alte Zahl. Scheitert eine Aktion, bleibt das Blatt offen und
 * der Grund der Datenbank steht ueber dem Knopf; klappt sie, schliesst es
 * und die Meldung steht auf der Seite.
 *
 * Uhrzeit und Datum werden getippt wie in iOS und Expo (HH:MM, TT.MM.JJJJ),
 * mit einer Tastatur, die Punkt und Doppelpunkt hat.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.AuswahlZeile
import de.tcmuckensturm.app.bildschirme.DatumZeile
import de.tcmuckensturm.app.bildschirme.FeldZeile
import de.tcmuckensturm.app.bildschirme.Gruppe
import de.tcmuckensturm.app.bildschirme.GruppenFuss
import de.tcmuckensturm.app.bildschirme.GruppenKopf
import de.tcmuckensturm.app.bildschirme.HakenZeile
import de.tcmuckensturm.app.bildschirme.KopfLink
import de.tcmuckensturm.app.bildschirme.ZeitZeile
import de.tcmuckensturm.app.bildschirme.Hauptknopf
import de.tcmuckensturm.app.bildschirme.Hinweis
import de.tcmuckensturm.app.bildschirme.LeiserKnopf
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.konto.BlattKopf
import de.tcmuckensturm.app.bildschirme.konto.KontoGruppe
import de.tcmuckensturm.app.bildschirme.konto.KontoVerweis
import de.tcmuckensturm.app.bildschirme.plaetze.PlaetzeLogik
import de.tcmuckensturm.app.bildschirme.plaetze.Warnkasten
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.app.daten.Serie
import de.tcmuckensturm.app.daten.SerienTermin
import de.tcmuckensturm.app.daten.VerwaltungsStand
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Radius
import de.tcmuckensturm.app.ui.tokens.Schrift
import de.tcmuckensturm.kern.Zeit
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
        containerColor = f.gruppenGrund,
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
 * Rahmen eines Blatts: Kopf, Unterzeile, Inhalt zum Rollen; die Tastatur schiebt mit.
 * Mit `fuss` stehen die Knoepfe unten fest, mit feiner Linie abgesetzt.
 */
@Composable
private fun BlattRahmen(
    titel: String,
    unterzeile: String? = null,
    zu: () -> Unit,
    fuss: (@Composable ColumnScope.() -> Unit)? = null,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    Column(Modifier.fillMaxWidth().background(f.gruppenGrund).imePadding().navigationBarsPadding()) {
        Column(
            Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(start = Abstand.rand, end = Abstand.rand, bottom = if (fuss != null) Abstand.rand else 32.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            BlattKopf(titel, zu)
            if (unterzeile != null) {
                Text(unterzeile, style = TcmSchrift.text(Schrift.gewichtNormal, 14.sp).copy(lineHeight = 20.sp), color = f.ink2)
            }
            inhalt()
        }
        if (fuss != null) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(f.line))
            Column(
                Modifier.fillMaxWidth().padding(horizontal = Abstand.rand).padding(top = 14.dp, bottom = 14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                content = fuss,
            )
        }
    }
}

/** Abschnitt mit Kopf, die Zeilen in einer Gruppe, darunter optional ein Fusstext (Section in iOS). */
@Composable
private fun Abschnitt(
    titel: String? = null,
    fuss: String? = null,
    rechts: KopfLink? = null,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    Column {
        if (titel != null) GruppenKopf(titel, rechts)
        Gruppe(inhalt = inhalt)
        if (fuss != null) GruppenFuss(fuss)
    }
}

/** Von und Bis als zwei Zeitzeilen (VonBis in iOS). */
@Composable
private fun VonBis(von: String, bis: String, vonSetzen: (String) -> Unit, bisSetzen: (String) -> Unit, erste: Boolean = false) {
    ZeitZeile("Von", von, vonSetzen, erste = erste)
    ZeitZeile("Bis", bis, bisSetzen)
}

/** Die Wochentage fuer die Auswahl, lang geschrieben ("Dienstag"). */
private val wochentage = VerwaltungLogik.wochentagWahl.map { (wert, _) -> wert to Zeit.wochentageLang[wert % 7] }

/** Die Folgen vor dem Bestaetigen: was im Weg liegt (Folgen in Formular.tsx). */
@Composable
private fun Folgen(text: String, zeilen: List<String> = emptyList()) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(Radius.karte)
    Column(
        Modifier
            .fillMaxWidth()
            .background(f.surf2, form)
            .border(1.dp, f.line2, form)
            .padding(14.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(text, style = TcmSchrift.display(Schrift.gewichtHalbfett, 14.sp), color = f.ink)
        for (z in zeilen) {
            Text(z, style = TcmSchrift.text(Schrift.gewichtNormal, 13.5.sp).copy(fontFeatureSettings = "tnum"), color = f.ink)
        }
    }
}

/** Der Tag von heute in Berlin, deutsch geschrieben. */
private fun heute(m: VerwaltungModell): String = VerwaltungLogik.isoZuDeutsch(Zeit.berlinDay(m.jetzt))

// ---- Plaetze sperren --------------------------------------------------------------------

private const val ALLE = "__alle"

@Composable
private fun SperrenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    val plaetze = stand.aktivePlaetze
    var gewaehlt by remember { mutableStateOf(listOf<String>()) }
    // Vorgabe aus den Einstellungen, nicht fest eingetippt.
    var tag by rememberSaveable { mutableStateOf(heute(m)) }
    var von by rememberSaveable { mutableStateOf(stand.oeffnung) }
    var bis by rememberSaveable { mutableStateOf(stand.schluss) }
    var art by rememberSaveable { mutableStateOf(stand.blockungsarten.firstOrNull()?.code ?: "platzpflege") }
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

    val k = kollisionen
    BlattRahmen(
        titel = "Plätze sperren",
        unterzeile = "Regen, Turnier, Platzpflege. Bestehende Buchungen werden erst nach Rückfrage verdrängt.",
        zu = zu,
        fuss = {
            if (k != null) {
                Hauptknopf(PlaetzeLogik.verdraengenText(k), rot = true, gesperrt = laeuft) { absenden(verdraengen = true) }
                LeiserKnopf("Doch nicht") { kollisionen = null }
            } else {
                Hauptknopf(
                    if (laeuft) "Wird gesperrt…" else "Sperren",
                    // Der Grund ist freiwillig; was die Sperrung ist, sagt die Art.
                    gesperrt = laeuft || gewaehlt.isEmpty() || tag.isBlank(),
                ) { absenden(verdraengen = false) }
            }
        },
    ) {
        // Die Plaetze als Zeilen mit Haken; "Alle" / "Keinen" rechts im Kopf.
        Abschnitt(
            "Plätze",
            rechts = KopfLink(
                if (alleGewaehlt) "Keinen" else "Alle",
                label = if (alleGewaehlt) "Keinen Platz wählen" else "Alle Plätze wählen",
            ) {
                geaendert { gewaehlt = if (alleGewaehlt) emptyList() else plaetze.map { it.id } }
            },
        ) {
            plaetze.forEachIndexed { i, p ->
                HakenZeile(
                    p.name ?: VerwaltungLogik.platzChip(p.shortName),
                    p.id in gewaehlt,
                    { geaendert { gewaehlt = if (p.id in gewaehlt) gewaehlt - p.id else gewaehlt + p.id } },
                    erste = i == 0,
                    mehrfach = true,
                )
            }
        }
        Abschnitt("Zeit") {
            DatumZeile("Tag", tag, { geaendert { tag = it } }, erste = true)
            VonBis(von, bis, { geaendert { von = it } }, { geaendert { bis = it } })
        }
        Abschnitt("Art") {
            AuswahlZeile("Kategorie", stand.blockungsarten.map { it.code to (it.name ?: it.code) }, art, { geaendert { art = it } }, erste = true)
            FeldZeile("Grund", grund, { grund = it }, platzhalter = "Freiwillig")
        }

        fehler?.let { Hinweis(it) }
        if (k != null) Warnkasten(PlaetzeLogik.imWegText(k))
    }
}

// ---- Serie anlegen ----------------------------------------------------------------------

@Composable
private fun SerieAnlegenBlatt(m: VerwaltungModell, stand: VerwaltungsStand, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    var form by remember {
        val heute = heute(m)
        mutableStateOf(
            SerienEingabe(
                courtId = stand.aktivePlaetze.firstOrNull()?.id ?: "",
                bookingTypeCode = stand.blockungsarten.firstOrNull()?.code ?: "training",
                weekday = 2,
                startTime = "18:30",
                endTime = "20:00",
                validFrom = heute,
                validTo = heute,
                title = "",
            ),
        )
    }
    var vorschau by remember { mutableStateOf<List<SerienTermin>?>(null) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val kollisionen = vorschau.orEmpty().filter { it.conflictBookingId != null }

    // Jede Aenderung macht die Vorschau ungueltig.
    fun setze(neu: SerienEingabe) {
        form = neu
        vorschau = null
    }

    fun pruefen() {
        if (laeuft) return
        laeuft = true
        scope.launch {
            m.quelle.vorschau(form)
                .onSuccess {
                    vorschau = it
                    fehler = null
                }
                .onFailure { fehler = it.message }
            laeuft = false
        }
    }

    fun anlegen(verdraengen: Boolean) {
        if (laeuft) return
        laeuft = true
        scope.launch {
            val e = m.quelle.legeSerieAn(form, verdraengen)
            laeuft = false
            if (e.ok) m.erledigt(e) else fehler = e.meldung
        }
    }

    BlattRahmen(titel = "Serie anlegen", zu = zu) {
        Abschnitt {
            FeldZeile("Titel", form.title, { setze(form.copy(title = it)) }, erste = true, platzhalter = "etwa Jugendtraining")
            AuswahlZeile(
                "Art",
                stand.blockungsarten.map { it.code to (it.name ?: it.code) },
                form.bookingTypeCode,
                { setze(form.copy(bookingTypeCode = it)) },
            )
            AuswahlZeile(
                "Platz",
                stand.aktivePlaetze.map { it.id to (it.name ?: VerwaltungLogik.platzChip(it.shortName)) },
                form.courtId,
                { setze(form.copy(courtId = it)) },
            )
        }
        Abschnitt("Wann") {
            AuswahlZeile("Wochentag", wochentage, form.weekday, { setze(form.copy(weekday = it)) }, erste = true)
            VonBis(form.startTime, form.endTime, { setze(form.copy(startTime = it)) }, { setze(form.copy(endTime = it)) })
        }
        Abschnitt("Zeitraum") {
            DatumZeile("Ab", form.validFrom, { setze(form.copy(validFrom = it)) }, erste = true)
            DatumZeile("Bis", form.validTo, { setze(form.copy(validTo = it)) })
        }

        fehler?.let { Hinweis(it) }
        val v = vorschau
        if (v != null) {
            Folgen(
                VerwaltungLogik.vorschauText(v.size, kollisionen.size),
                kollisionen.map { VerwaltungLogik.kollisionsZeile(it.startsAt, it.conflictMemberName, it.conflictKind) },
            )
            Hauptknopf(
                if (laeuft) "Wird angelegt…" else VerwaltungLogik.anlegenText(v.size, kollisionen.size),
                gesperrt = laeuft,
            ) { anlegen(verdraengen = kollisionen.isNotEmpty()) }
        } else {
            Hauptknopf(
                if (laeuft) "Wird geprüft…" else "Vorschau",
                gesperrt = laeuft || form.title.isBlank(),
            ) { pruefen() }
        }
    }
}

// ---- Serie aendern oder beenden ---------------------------------------------------------

/**
 * Platz und Wochentag lassen sich nicht aendern: wer die aendert, meint
 * eine andere Serie und legt sie besser neu an.
 */
@Composable
private fun SerieBlatt(m: VerwaltungModell, serie: Serie, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    var von by rememberSaveable(serie.id) { mutableStateOf((serie.startTime ?: "").take(5)) }
    var bis by rememberSaveable(serie.id) { mutableStateOf((serie.endTime ?: "").take(5)) }
    var titel by rememberSaveable(serie.id) { mutableStateOf(serie.title ?: "") }
    var ende by rememberSaveable(serie.id) { mutableStateOf(VerwaltungLogik.isoZuDeutsch(serie.validTo)) }
    var kollisionen by remember { mutableStateOf<Int?>(null) }
    var beendenFrage by remember { mutableStateOf(false) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }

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

    BlattRahmen(
        titel = serie.title ?: "Serie",
        unterzeile = VerwaltungLogik.serienUnterzeile(serie.courtName, serie.weekday, serie.typeName),
        zu = zu,
    ) {
        Abschnitt(
            fuss = "Vergangene Termine bleiben stehen. Geändert wird ab heute: die künftigen werden abgesagt und in der neuen Lage neu angelegt.",
        ) {
            FeldZeile("Titel", titel, { titel = it }, erste = true)
            VonBis(von, bis, { von = it }, { bis = it })
            DatumZeile("Läuft bis", ende, { ende = it })
        }

        fehler?.let { Hinweis(it) }
        val k = kollisionen
        if (k != null) {
            Folgen(PlaetzeLogik.imWegText(k))
            Hauptknopf(PlaetzeLogik.verdraengenText(k), rot = true, kompakt = true, gesperrt = laeuft) { speichern(verdraengen = true) }
        } else {
            Hauptknopf(
                if (laeuft) "Wird gespeichert…" else "Änderung speichern",
                gesperrt = laeuft || titel.isBlank(),
            ) { speichern(verdraengen = false) }
        }
        LeiserKnopf("Abbrechen", aktion = zu)

        // Zerstoerendes am Ende, mit Rueckfrage als Aktionsblatt (Regel 4).
        KontoGruppe(Modifier.padding(top = Abstand.s)) {
            KontoVerweis("Serie beenden", rot = true) { if (!laeuft) beendenFrage = true }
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
}
