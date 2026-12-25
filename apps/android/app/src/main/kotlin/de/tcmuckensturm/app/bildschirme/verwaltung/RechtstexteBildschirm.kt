/*
 * Verwaltung -> Rechtstexte (TCM-134)
 *
 * Gruppen aus rechtstextGruppen(rechtstexte_uebersicht()): Satzung,
 * Beitragsordnung, Datenschutz immer, weitere Codes danach. Je Text die
 * geltende Fassung ("Fassung 2 · gültig ab 01.10.2026", zustimmungenText),
 * ohne Text "Noch kein Text", darunter die frueheren Fassungen. Jede Fassung
 * laesst sich lesen (RechtstextBildschirm). "Neue Fassung" gibt es immer,
 * "Text bearbeiten" nur an der geltenden Fassung mit `aenderbar`.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.WahlKapseln
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.daten.Mitgliederdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.RechtstextGruppe
import de.tcmuckensturm.kern.Verwaltung

/** Welches Formular offen ist: eine neue Fassung oder den geltenden Text bearbeiten. */
enum class FassungArt { NEU, BEARBEITEN }

@Composable
fun RechtstexteBildschirm(wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { RechtstexteModell(Mitgliederdaten(sitzung.client)) }
    // "code|NEU" - gespeichert, damit das Formular eine Drehung uebersteht.
    var formular by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { m.erscheinen() }
    RechtstexteAnsicht(m, wege, glocke = { Glocke() }) { g, art -> formular = "${g.code}|${art.name}" }
    if (blattErlaubt(m) { formular = null }) formular?.let { wert ->
        val (code, art) = wert.split("|")
        m.stand?.firstOrNull { it.code == code }?.let { g ->
            VerwaltungFormFenster(schliessen = { formular = null }) { schutz, zu -> FassungBlatt(m, g, FassungArt.valueOf(art), schutz, zu) }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RechtstexteAnsicht(
    m: RechtstexteModell,
    wege: VerwaltungWege,
    glocke: @Composable () -> Unit = {},
    formular: (RechtstextGruppe, FassungArt) -> Unit,
) {
    val f = TcmTheme.farben
    VerwaltungUnterseite(
        m,
        zurueckText = "Verwaltung",
        zurueck = wege.zurueck,
        titel = "Rechtstexte",
        unterzeile = "Satzung, Beitragsordnung, Datenschutz",
        glocke = glocke,
    ) { gruppen ->
        for (g in gruppen) {
            Box(Modifier.padding(top = 10.dp)) { KleinKopf(g.name, zusatz = "gilt für ${Verwaltung.kreisText[g.giltFuer] ?: g.giltFuer}") }
            Karte {
                val aktiv = g.aktiv
                if (aktiv == null) {
                    KartenText("Noch kein Text", farbe = f.ink2)
                } else {
                    KartenZeile(
                        titel = aktiv.titel,
                        unterzeile = MitgliederLogik.fassungText(aktiv),
                        zweite = Verwaltung.zustimmungenText(aktiv.zustimmungen),
                        marke = "gilt" to Ton.GRUEN,
                        aktionLabel = "Lesen",
                    ) { wege.zuRechtstext(aktiv.id) }
                }
                FlowRow(
                    Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, top = 4.dp, bottom = 14.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    KartenKnopf("Neue Fassung", bedienName = "${g.name}: Neue Fassung") { formular(g, FassungArt.NEU) }
                    if (aktiv?.aenderbar == true) KartenKnopf("Text bearbeiten", bedienName = "${g.name}: Text bearbeiten") { formular(g, FassungArt.BEARBEITEN) }
                }
                if (g.fruehere.isNotEmpty()) {
                    for (alt in g.fruehere) {
                        Trennlinie(0.dp)
                        KartenZeile(
                            titel = MitgliederLogik.fassungText(alt),
                            unterzeile = Verwaltung.zustimmungenText(alt.zustimmungen),
                            marke = "früher" to Ton.GRAU,
                            aktionLabel = "Lesen",
                        ) { wege.zuRechtstext(alt.id) }
                    }
                }
            }
        }
    }
}

// ---- Lesen --------------------------------------------------------------------------

/** Eine Fassung zum Lesen; das Modell kommt von der Seite Rechtstexte. */
@Composable
fun RechtstextBildschirm(id: String, wege: VerwaltungWege, modellOwner: ViewModelStoreOwner) {
    val sitzung = LocalSitzung.current
    val m = viewModel(viewModelStoreOwner = modellOwner) { RechtstexteModell(Mitgliederdaten(sitzung.client)) }
    LaunchedEffect(Unit) { if (m.stand == null) m.erscheinen() }
    RechtstextAnsicht(m, id, wege, glocke = { Glocke() })
}

@Composable
fun RechtstextAnsicht(m: RechtstexteModell, id: String, wege: VerwaltungWege, glocke: @Composable () -> Unit = {}) {
    val fassung = m.fassung(id)
    VerwaltungUnterseite(
        m,
        zurueckText = "Rechtstexte",
        zurueck = wege.zurueck,
        titel = fassung?.titel ?: "",
        unterzeile = fassung?.let { MitgliederLogik.fassungText(it) },
        glocke = glocke,
        mitMeldung = false,
    ) { _ ->
        if (fassung != null) {
            Karte(innen = 16.dp) { MarkdownText(fassung.textMd, ohneTitel = true) }
        }
    }
}

/**
 * Der Text eines Rechtstexts: Ueberschriften, Aufzaehlungen und **fett**
 * (wie MarkdownText im Web). Alles geht als Text durch, kein HTML.
 */
@Composable
fun MarkdownText(md: String, ohneTitel: Boolean = false) {
    val f = TcmTheme.farben
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for (block in MitgliederLogik.markdown(md, ohneTitel)) {
            when (block) {
                is MdBlock.Ueberschrift -> Text(
                    fettText(block.text),
                    style = if (block.ebene <= 2) Entwurf.schrift(20.sp, FontWeight.Bold) else Entwurf.schrift(17.sp, FontWeight.Bold),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
                is MdBlock.Liste -> Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (punkt in block.punkte) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("•", style = Entwurf.body, color = f.ink2)
                            Text(fettText(punkt), style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
                        }
                    }
                }
                is MdBlock.Absatz -> Text(fettText(block.zeilen.joinToString("\n")), style = Entwurf.body, color = f.ink)
            }
        }
    }
}

private fun fettText(text: String) = buildAnnotatedString {
    for ((teil, fett) in MitgliederLogik.fett(text)) {
        if (fett) withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(teil) } else append(teil)
    }
}

// ---- Neue Fassung / Text bearbeiten -------------------------------------------------

/**
 * "Neue Fassung": Titel, Text und "Gilt für", vorbelegt mit der geltenden
 * Fassung; "Veröffentlichen" fragt erst nach. "Text bearbeiten": Titel und
 * Text der geltenden Fassung, "Speichern". Ungespeicherte Eingaben gehen
 * weder mit ✕ noch mit Wischen oder Zurueck verloren.
 */
@Composable
fun FassungBlatt(m: RechtstexteModell, g: RechtstextGruppe, art: FassungArt, schutz: (Boolean) -> Unit, zu: () -> Unit) {
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    val speichern = rememberBlattSpeichern(m) { f -> if (f == null) zu() else fehler = f }
    val senden = speichern.senden
    val laeuft = speichern.laeuft
    val aktiv = g.aktiv
    // Stand und Fassung beim Oeffnen, gespeichert: Nach einer Drehung zaehlt weiter der Stand, auf dem
    // die Eingaben beruhen. Hat inzwischen jemand anderes den Text geaendert, lehnt rechtstext_aendern ab.
    val anfangTitel by rememberSaveable(g.code, art) { mutableStateOf(aktiv?.titel ?: g.name) }
    val anfangText by rememberSaveable(g.code, art) { mutableStateOf(aktiv?.textMd ?: "") }
    val anfangKreis by rememberSaveable(g.code, art) { mutableStateOf(g.giltFuer) }
    val anfang = Triple(anfangTitel, anfangText, anfangKreis)
    val fassungBeimOeffnen by rememberSaveable(g.code, art) { mutableStateOf(aktiv?.fassung) }
    val idBeimOeffnen by rememberSaveable(g.code, art) { mutableStateOf(aktiv?.id) }
    var titel by rememberSaveable(g.code, art) { mutableStateOf(anfang.first) }
    var text by rememberSaveable(g.code, art) { mutableStateOf(anfang.second) }
    var kreis by rememberSaveable(g.code, art) { mutableStateOf(anfang.third) }
    var frage by remember { mutableStateOf(false) }
    val neu = art == FassungArt.NEU
    val geaendert = Triple(titel, text, kreis) != anfang

    fun absenden() {
        senden { if (neu) m.anlegen(g.code, titel, text, kreis) else m.aendern(idBeimOeffnen ?: "", fassungBeimOeffnen, titel, text) }
    }

    FormBlatt(
        titel = if (neu) "Neue Fassung" else "Text bearbeiten",
        geaendert = geaendert,
        laeuft = laeuft,
        knopf = if (neu) "Veröffentlichen" else "Speichern",
        knopfGesperrt = titel.isBlank() || text.isBlank() || (aktiv != null && !geaendert),
        schutz = schutz,
        speichern = { if (neu) frage = true else absenden() },
        zu = zu,
    ) {
        BlattKicker(g.name)
        fehler?.let { BlattFehler(it) }
        RahmenFeld(
            "Titel",
            titel,
            { titel = it.take(MitgliederLogik.TITEL_HOECHSTENS) },
            stil = FeldStil.GRAU,
            gesperrt = laeuft,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
        )
        RahmenFeld(
            "Text",
            text,
            { text = it },
            stil = FeldStil.GRAU,
            // Ein Schloss naehme dem Text Breite; er braeche beim Senden neu um.
            bedienbar = !laeuft,
            tastatur = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            zeilen = 1..Int.MAX_VALUE,
        )
        BlattNotiz(MitgliederLogik.MD_HILFE)
        if (neu) {
            AbschnittTitel("Gilt für")
            // Kapseln brechen bei grosser Schrift um (WahlFelder schneidet ab).
            WahlKapseln(Verwaltung.kreisText.toList(), kreis, { kreis = it }, gesperrt = laeuft)
            BlattNotiz(MitgliederLogik.FASSUNG_SATZ)
        } else {
            BlattNotiz(MitgliederLogik.BEARBEITEN_SATZ)
        }
    }
    if (frage) {
        Rueckfrage(
            titel = "Neue Fassung veröffentlichen?",
            nachricht = MitgliederLogik.FASSUNG_SATZ,
            aktion = "Veröffentlichen",
            gefahr = false,
            abbrechen = { frage = false },
            bestaetigen = {
                frage = false
                absenden()
            },
        )
    }
}
