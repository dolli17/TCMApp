/*
 * Verwaltung -> Mitglied -> eine Forderung (TCM-134)
 *
 * forderung_akte: Betrag, Stand, faellig ab und der Verlauf (wie
 * verlaufZeile im Web). Nur bei zahlung_zuruecknehmbar gibt es einen Knopf:
 * bei Stand "erlassen" "Erlass zurücknehmen", sonst "Zahlung zurücknehmen".
 * Das Blatt verlangt einen Grund (hoechstens 500 Zeichen).
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.GrossStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.daten.Mitgliederdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Geld

@Composable
fun ForderungBildschirm(id: String, wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { ForderungModell(Mitgliederdaten(sitzung.client), id) }
    var blatt by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { m.erscheinen() }
    ForderungAnsicht(m, wege, glocke = { Glocke() }, zuruecknehmen = { blatt = true })
    if (blattErlaubt(m) { blatt = false } && blatt) {
        VerwaltungFormFenster(schliessen = { blatt = false }) { schutz, zu -> ZuruecknehmenBlatt(m, schutz, zu) }
    }
}

@Composable
fun ForderungAnsicht(m: ForderungModell, wege: VerwaltungWege, glocke: @Composable () -> Unit = {}, zuruecknehmen: () -> Unit) {
    val f = TcmTheme.farben
    val a = m.stand
    VerwaltungUnterseite(
        m,
        zurueckText = "Zurück",
        zurueck = wege.zurueck,
        titel = a?.zeile?.bezeichnung ?: "",
        unterzeile = a?.person,
        glocke = glocke,
    ) { akte ->
        val z = akte.zeile
        Karte {
            KartenZeile("Betrag", wert = Geld.formatCents(z.betragCent), marke = MitgliederLogik.standText(z.stand) to MitgliederLogik.standTon(z.stand))
            Trennlinie(14.dp)
            KartenZeile("Fällig ab", wert = MitgliederLogik.datum(z.faelligAb))
            z.zeitraum?.let {
                Trennlinie(14.dp)
                KartenZeile("Zeitraum", wert = it)
            }
            akte.stornoGrund?.let {
                Trennlinie(14.dp)
                KartenText("Storniert: $it", farbe = f.ink2)
            }
        }
        // Schlug das Nachladen fehl, ist die Akte womoeglich alt: dann kein Knopf.
        if (akte.zahlungZuruecknehmbar && m.fehler == null) {
            GrossKnopf(MitgliederLogik.zuruecknehmenKnopf(z.stand), stil = GrossStil.ZWEIT, gesperrt = m.arbeitet, aktion = zuruecknehmen)
        }
        Box(Modifier.padding(top = 10.dp)) { KleinKopf("Verlauf") }
        Karte {
            akte.verlauf.forEachIndexed { i, v ->
                if (i > 0) Trennlinie(14.dp)
                val (titel, text, ton) = MitgliederLogik.verlaufZeile(v)
                VerlaufZeile(titel, text, ton)
            }
        }
    }
}

/** Eine Zeile im Verlauf: farbiger Punkt, Titel, darunter grau was geschah. */
@Composable
private fun VerlaufZeile(titel: String, text: String, ton: Ton) {
    val f = TcmTheme.farben
    val farbe = when (ton) {
        Ton.GRUEN -> f.green
        Ton.ROT -> f.red
        Ton.BLAU -> f.blue
        Ton.GELB -> f.gold
        Ton.GRAU -> f.muted
    }
    Row(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.padding(top = 7.dp).size(8.dp).background(farbe, CircleShape))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(titel, style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.ink)
            if (text.isNotEmpty()) Text(text, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
    }
}

/** Grund ist Pflicht, hoechstens 500 Zeichen; danach ist die Forderung wieder offen (ein Pfand ohne Schluessel storniert). */
@Composable
fun ZuruecknehmenBlatt(m: ForderungModell, schutz: (Boolean) -> Unit, zu: () -> Unit) {
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    val speichern = rememberBlattSpeichern(m) { f -> if (f == null) zu() else fehler = f }
    val senden = speichern.senden
    val laeuft = speichern.laeuft
    // Zahlung und Stand beim Oeffnen: Laedt die Seite nach einer Ablehnung eine
    // andere Buchung, nimmt ein zweiter Versuch trotzdem nur die gesehene zurueck.
    val zahlungBeimOeffnen by rememberSaveable { mutableStateOf(m.stand?.ruecknehmbareZahlungId) }
    val stand by rememberSaveable { mutableStateOf(m.stand?.zeile?.stand ?: "") }
    var grund by rememberSaveable { mutableStateOf("") }
    val titel = MitgliederLogik.zuruecknehmenKnopf(stand)
    FormBlatt(
        titel = titel,
        geaendert = grund.isNotEmpty(),
        laeuft = laeuft,
        knopf = titel,
        knopfGesperrt = grund.isBlank(),
        schutz = schutz,
        speichern = { senden { m.zuruecknehmen(grund, zahlungBeimOeffnen, stand) } },
        zu = zu,
    ) {
        BlattKicker(m.stand?.zeile?.bezeichnung ?: "")
        fehler?.let { BlattFehler(it) }
        RahmenFeld(
            "Grund",
            grund,
            { grund = it.take(MitgliederLogik.GRUND_HOECHSTENS) },
            stil = FeldStil.GRAU,
            bedienName = "Grund",
            gesperrt = laeuft,
        )
        BlattNotiz(MitgliederLogik.zuruecknehmenSatz(m.stand?.zeile?.art))
    }
}
