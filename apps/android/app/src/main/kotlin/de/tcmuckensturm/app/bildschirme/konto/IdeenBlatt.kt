/*
 * Ideen & Fehler (TCM-103): das Blatt zum Einreichen
 *
 * Aufbau wie das Blatt zum Anmelden fuer eine Veranstaltung
 * (AnmeldeBlattInhalt, docs/verein-anmeldeblatt-hell.png): blauer Kicker,
 * grosser Titel, rundes ✕, Felder als graue Kaesten, unten fest der grosse
 * Knopf. Oben das Segment "Idee | Fehler"; Titel und Knopf folgen ihm
 * ("Idee vorschlagen"/"Idee senden", "Fehler melden"/"Fehler senden").
 *
 * Die App prueft nur, dass der Titel nicht leer ist. Lehnt die Datenbank ab
 * (zu kurz, zu lang, 5 Meldungen in 24 Stunden …), bleibt das Blatt offen und
 * zeigt ihren Satz am Knopf. Klappt es, zeigt der Knopf den Haken, das Blatt
 * schliesst, und der Bildschirm darunter sagt Danke.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.BlattSchutz
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FeldStil
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.RahmenFeld
import de.tcmuckensturm.app.bildschirme.ReiterWahl
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.SeiteMitLeiste
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.mitTrennung
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import de.tcmuckensturm.app.theme.TcmTheme

/** Was das Blatt zum Senden aufruft: Art, Titel, Beschreibung (leer heisst keine). */
typealias Einreichen = suspend (RueckmeldungsArt, String, String?) -> Schreibergebnis<String>

/** Mit Eingaben fragen Zurueck und ✕ erst nach, beim Wischen springt es zurueck. */
@Composable
fun EinreichenBlatt(art: RueckmeldungsArt, senden: Einreichen, melden: (text: String, gesehen: Boolean) -> Unit, weg: () -> Unit) {
    BlattFenster(melden, weg, griff = TcmTheme.farben.ink2) { EinreichenBlattInhalt(art, senden, it) }
}

/** Der Inhalt des Blatts, ohne das Blatt selbst - so zeichnen ihn auch die Bildschirmfotos. */
@Composable
fun EinreichenBlattInhalt(start: RueckmeldungsArt, senden: Einreichen, blatt: Blatt) {
    val f = TcmTheme.farben
    val vorgang = blatt.vorgang
    var art by rememberSaveable { mutableStateOf(start) }
    var titel by rememberSaveable { mutableStateOf("") }
    var beschreibung by rememberSaveable { mutableStateOf("") }
    BlattSchutz(blatt, ungesichert = titel.isNotEmpty() || beschreibung.isNotEmpty(), titel = "Eingaben verwerfen?")

    val absenden: () -> Unit = {
        val gesendet = art
        vorgang.senden {
            when (val r = senden(gesendet, titel.trim(), beschreibung.trim().ifEmpty { null })) {
                is Schreibergebnis.Ok -> Knopfstand.Geschafft(IdeenLogik.danke(gesendet))
                is Schreibergebnis.Fehler ->
                    Knopfstand.Gescheitert(Knopffehler(if (r.ohneAntwort) IdeenLogik.offen(gesendet) else r.meldung, ohneAntwort = r.ohneAntwort))
            }
        }
    }

    SeiteMitLeiste(
        leiste = {
            KnopfGruppe(vorgang, inLeiste = true) {
                GrossKnopf(IdeenLogik.knopf(art), gesperrt = !IdeenLogik.kannSenden(titel), bild = it, aktion = absenden)
            }
        },
        modifier = Modifier.imePadding(),
        fuellt = false,
    ) {
        Column(
            Modifier
                .padding(horizontal = 20.dp)
                .padding(top = 12.dp, bottom = 20.dp),
        ) {
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("NEU", style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.blueInk)
                    Text(
                        IdeenLogik.blattTitel(art),
                        style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).mitTrennung(),
                        color = f.ink,
                        modifier = Modifier.semantics { heading() },
                    )
                }
                // Waehrend des Sendens nicht: Es saehe aus, als sei damit alles abgebrochen.
                RunderKnopf(Icons.Filled.Close, "Schließen", groesse = 36.dp, farbe = f.ink2, gesperrt = blatt.laeuft, aktion = blatt::zurueck)
            }
            Spacer(Modifier.height(20.dp))
            Column(Modifier.eingabenStehen(vorgang), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                ReiterWahl(
                    RueckmeldungsArt.entries.map { it to it.label },
                    art,
                    Modifier.padding(bottom = 6.dp),
                    beschriftung = "Art",
                    wahl = vorgang.eingabe { art = it },
                )
                val gross = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences)
                RahmenFeld(
                    "Titel",
                    titel,
                    vorgang.eingabe { titel = it },
                    hinweis = IdeenLogik.hinweisTitel(art),
                    stil = FeldStil.GRAU,
                    tastatur = gross,
                )
                RahmenFeld(
                    "Beschreibung (freiwillig)",
                    beschreibung,
                    vorgang.eingabe { beschreibung = it },
                    hinweis = IdeenLogik.hinweisBeschreibung(art),
                    stil = FeldStil.GRAU,
                    tastatur = gross,
                    zeilen = 4..Int.MAX_VALUE,
                )
            }
            Text(
                IdeenLogik.HINWEIS,
                style = Entwurf.footnote,
                color = f.ink2,
                modifier = Modifier.padding(top = 12.dp, start = 2.dp, end = 2.dp),
            )
        }
    }
}
