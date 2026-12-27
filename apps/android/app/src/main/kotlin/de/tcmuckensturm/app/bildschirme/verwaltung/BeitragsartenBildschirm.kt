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
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.AuswahlZeile
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattFenster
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

@Composable
fun BeitragsartenBildschirm(wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { BeitragsartenModell(Mitgliederdaten(sitzung.client)) }
    var gewaehlt by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { m.erscheinen() }
    BeitragsartenAnsicht(m, wege, glocke = { Glocke() }) { gewaehlt = it.id }
    if (blattErlaubt(m) { gewaehlt = null }) m.stand?.firstOrNull { it.id == gewaehlt }?.let { art ->
        BlattFenster(m::melden, weg = { gewaehlt = null }) { StaffelBlatt(m, art, it) }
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

/**
 * Die Zeilen der Staffel als ein Text "von;bis;anteil|…", damit sie eine
 * Drehung ueberstehen - auch leer (listSaver speicherte eine leere Liste gar
 * nicht, danach standen die alten Zeilen wieder da).
 */
private val StaffelSpeicher = Saver<List<StaffelEingabe>, String>(
    save = { l -> l.joinToString("|") { "${it.von};${it.bis};${it.anteil.replace("|", "")}" } },
    restore = { t ->
        if (t.isEmpty()) emptyList() else t.split("|").map { z -> z.split(";", limit = 3).let { StaffelEingabe(it[0].toInt(), it[1].toInt(), it.getOrElse(2) { "" }) } }
    },
)

@Composable
fun StaffelBlatt(m: BeitragsartenModell, art: Beitragsart, blatt: Blatt) {
    if (m.veraltet && !blatt.hatStand) {
        BlattOhneStand("Anteil im Eintrittsjahr", "Speichern", blatt, m.fehler, m.aktualisiert, m::vonHand)
        return
    }
    blatt.geladen(art) { false }
    val v = blatt.vorgang
    // Anfang und Zeilen ueberstehen eine Drehung.
    val anfang by rememberSaveable(art.id, stateSaver = StaffelSpeicher) { mutableStateOf(MitgliederLogik.staffelEingaben(art.staffelZeilen)) }
    var zeilen by rememberSaveable(art.id, stateSaver = StaffelSpeicher) { mutableStateOf(anfang) }
    val pruefung = MitgliederLogik.staffelPruefen(zeilen)
    val ende = remember { BringIntoViewRequester() }
    var hinzugefuegt by remember { mutableStateOf(false) }
    val monate = (1..12).map { it to Verwaltung.monatsnamen[it - 1] }

    fun <W> setze(i: Int, neu: StaffelEingabe.(W) -> StaffelEingabe): (W) -> Unit = v.eingabe { wert ->
        zeilen = zeilen.toMutableList().also { it[i] = it[i].neu(wert) }
    }

    FormBlatt(
        titel = "Anteil im Eintrittsjahr",
        blatt = blatt,
        geaendert = zeilen != anfang,
        knopf = "Speichern",
        knopfGesperrt = zeilen == anfang || pruefung != null,
        speichern = { v.senden { m.staffelSpeichern(art, zeilen) } },
    ) {
        BlattKicker(blatt.fest(art.name ?: ""))
        zeilen.forEachIndexed { i, z ->
            Karte {
                AuswahlZeile("von Monat", monate, z.von, setze(i) { copy(von = it) }, erste = true, vorgang = v)
                AuswahlZeile("bis Monat", monate, z.bis, setze(i) { copy(bis = it) }, vorgang = v)
                Trennlinie(16.dp)
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    RahmenFeld(
                        "Anteil in %",
                        z.anteil,
                        setze(i) { copy(anteil = it.filter { c -> c.isDigit() || c == ',' || c == '.' }.take(5)) },
                        modifier = Modifier.weight(1f),
                        stil = FeldStil.GRAU,
                        tastatur = KeyboardOptions(keyboardType = KeyboardType.Number),
                        bedienName = "Anteil in Prozent, Zeile ${i + 1}",
                    )
                }
                Row(Modifier.fillMaxWidth().padding(start = 12.dp, bottom = 8.dp)) {
                    Verweis("Zeile entfernen", bedienName = "Zeile ${i + 1} entfernen", aktion = v.tipp { zeilen = zeilen.filterIndexed { j, _ -> j != i } })
                }
            }
        }
        Column(Modifier.fillMaxWidth().bringIntoViewRequester(ende), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            val neu = MitgliederLogik.neueZeile(zeilen)
            if (neu != null) {
                val hinzufuegen = v.tipp {
                    zeilen = zeilen + neu
                    hinzugefuegt = true
                }
                Verweis("Zeile hinzufügen", aktion = hinzufuegen)
            } else if (pruefung == null) {
                BlattNotiz("Alle Monate sind vergeben. Kürze zuerst einen Zeitraum, um eine Zeile hinzuzufügen.")
            }
            BlattNotiz(MitgliederLogik.STAFFEL_SATZ)
            if (pruefung != null) {
                BlattNotiz(pruefung)
            } else {
                BlattNotiz(Verwaltung.staffelText(MitgliederLogik.staffel(zeilen)))
            }
            if (hinzugefuegt) {
                LaunchedEffect(Unit) {
                    ende.bringIntoView()
                    hinzugefuegt = false
                }
            }
        }
    }
}
