/*
 * Verwaltung -> Beitragsarten (TCM-134)
 *
 * Die aktiven Arten aus beitragsarten_uebersicht mit dem Jahrespreis und dem
 * Anteil im Eintrittsjahr (staffelText). Ein Tipp oeffnet das Blatt "Anteil
 * im Eintrittsjahr": Zeilen von Monat, bis Monat, Anteil in %; staffelFehler
 * prueft vor dem Speichern, beitragsstaffel_setzen ersetzt die ganze Staffel.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AuswahlZeile
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.Verweis
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Mitgliederdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.kern.Verwaltung
import kotlinx.coroutines.launch

@Composable
fun BeitragsartenBildschirm(wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { BeitragsartenModell(Mitgliederdaten(sitzung.client)) }
    var gewaehlt by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { m.erscheinen() }
    BeitragsartenAnsicht(m, wege, glocke = { Glocke() }) { gewaehlt = it.id }
    m.stand?.firstOrNull { it.id == gewaehlt }?.let { art ->
        VerwaltungFormFenster(schliessen = { gewaehlt = null }) { schutz, zu -> StaffelBlatt(m, art, schutz, zu) }
    }
}

@Composable
fun BeitragsartenAnsicht(m: BeitragsartenModell, wege: VerwaltungWege, glocke: @Composable () -> Unit = {}, oeffnen: (Beitragsart) -> Unit) {
    VerwaltungUnterseite(m, zurueckText = "Verwaltung", zurueck = wege.zurueck, titel = "Beitragsarten", unterzeile = "Anteil im Eintrittsjahr", glocke = glocke) { arten ->
        if (arten.isEmpty()) {
            LeerKarte(Symbol.euro, "Keine aktive Beitragsart.")
        } else {
            Karte {
                arten.forEachIndexed { i, a ->
                    if (i > 0) Trennlinie(14.dp)
                    KartenZeile(
                        titel = a.name ?: "",
                        unterzeile = MitgliederLogik.jahrespreis(a),
                        zweite = Verwaltung.staffelText(a.staffelZeilen),
                        aktionLabel = "Anteil im Eintrittsjahr bearbeiten",
                    ) { oeffnen(a) }
                }
            }
        }
    }
}

@Composable
fun StaffelBlatt(m: BeitragsartenModell, art: Beitragsart, schutz: (Boolean) -> Unit, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    val anfang = remember(art.id) { MitgliederLogik.staffelEingaben(art.staffelZeilen) }
    var zeilen by remember(art.id) { mutableStateOf(anfang) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val monate = (1..12).map { it to Verwaltung.monatsnamen[it - 1] }

    fun setze(i: Int, neu: StaffelEingabe) {
        zeilen = zeilen.toMutableList().also { it[i] = neu }
        fehler = null
    }

    FormBlatt(
        titel = "Anteil im Eintrittsjahr",
        geaendert = zeilen != anfang,
        laeuft = laeuft,
        knopf = "Speichern",
        knopfGesperrt = zeilen == anfang,
        schutz = schutz,
        speichern = {
            if (!laeuft) {
                laeuft = true
                scope.launch {
                    val f = m.staffelSpeichern(art, zeilen)
                    laeuft = false
                    if (f == null) zu() else fehler = f
                }
            }
        },
        zu = zu,
    ) {
        BlattKicker(art.name ?: "")
        fehler?.let { BlattFehler(it) }
        BlattNotiz(MitgliederLogik.STAFFEL_SATZ)
        zeilen.forEachIndexed { i, z ->
            Karte {
                AuswahlZeile("von Monat", monate, z.von, { setze(i, z.copy(von = it)) }, erste = true, gesperrt = laeuft)
                AuswahlZeile("bis Monat", monate, z.bis, { setze(i, z.copy(bis = it)) }, gesperrt = laeuft)
                Trennlinie(16.dp)
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    RahmenFeld(
                        "Anteil in %",
                        z.anteil,
                        { setze(i, z.copy(anteil = it.filter { c -> c.isDigit() || c == ',' || c == '.' }.take(5))) },
                        modifier = Modifier.weight(1f),
                        stil = FeldStil.GRAU,
                        tastatur = KeyboardOptions(keyboardType = KeyboardType.Number),
                        bedienName = "Anteil in Prozent, Zeile ${i + 1}",
                        gesperrt = laeuft,
                    )
                }
                Row(Modifier.fillMaxWidth().padding(start = 12.dp, bottom = 8.dp)) {
                    Verweis("Zeile entfernen", gesperrt = laeuft) {
                        zeilen = zeilen.filterIndexed { j, _ -> j != i }
                        fehler = null
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth()) {
            Verweis("Zeile hinzufügen", gesperrt = laeuft) {
                zeilen = zeilen + MitgliederLogik.neueZeile(zeilen)
                fehler = null
            }
        }
    }
}
