/*
 * Verwaltung, Segment "Mitglieder" (TCM-134), nur mit vollen Rechten
 *
 * Oben "Zu erledigen" - nur wenn pfand_hinweise etwas liefert: je Zeile der
 * Name, was zu tun ist und seit wann, rechts "Abhaken" mit Rueckfrage; ein
 * Tipp auf die Zeile oeffnet das Mitglied. Darunter die Einstiege "Alle
 * Mitglieder", "Beitragsarten" und "Rechtstexte". Den Web-Hinweis fuer alles
 * andere zeichnet VerwaltungInhalt darunter, wie in den anderen Segmenten.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.daten.PfandHinweis
import de.tcmuckensturm.app.theme.TcmTheme

@Composable
fun MitgliederSegment(m: MitgliederStartModell, wege: VerwaltungWege) {
    var frage by remember { mutableStateOf<PfandHinweis?>(null) }
    val hinweise = m.stand.orEmpty()
    // Wer weitergeht, findet "Hinweis abgehakt." bei der Rueckkehr nicht mehr vor.
    fun weiter(ziel: () -> Unit): () -> Unit = {
        m.meldungVergessen()
        ziel()
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        m.meldung?.let { MeldungZeile(it) }
        m.fehler?.let { FehlerKarte(it, laeuft = m.aktualisiert, erneut = m::vonHand) }
        if (hinweise.isNotEmpty()) {
            KleinKopf(MitgliederLogik.ZU_ERLEDIGEN, zusatz = "${hinweise.size}")
            Karte {
                hinweise.forEachIndexed { i, h ->
                    key(h.mitgliedschaftId) {
                        if (i > 0) Trennlinie(14.dp)
                        HinweisZeile(h, gesperrt = m.arbeitet, abhaken = { frage = h }, oeffnen = weiter { wege.zuMitglied(h.personId) })
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
        }
        Karte {
            EinstiegZeile(Symbol.personen2, "Alle Mitglieder", null, weiter(wege.zuMitgliedern))
            Trennlinie(62.dp)
            EinstiegZeile(Symbol.euro, "Beitragsarten", "Anteil im Eintrittsjahr", weiter(wege.zuBeitragsarten))
            Trennlinie(62.dp)
            EinstiegZeile(Symbol.schild, "Rechtstexte", "Satzung, Beitragsordnung, Datenschutz", weiter(wege.zuRechtstexten))
        }
    }
    frage?.let { h ->
        Rueckfrage(
            titel = "Hinweis abhaken?",
            nachricht = MitgliederLogik.abhakenText(MitgliederLogik.hinweisTitel(h), h.name),
            aktion = "Abhaken",
            gefahr = false,
            abbrechen = { frage = null },
            bestaetigen = {
                frage = null
                m.abhaken(h)
            },
        )
    }
}

/** Eine Zeile von "Zu erledigen": Name, was zu tun ist, seit wann; rechts "Abhaken". */
@Composable
private fun HinweisZeile(h: PfandHinweis, gesperrt: Boolean, abhaken: () -> Unit, oeffnen: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClickLabel = "Mitglied öffnen", onClick = oeffnen)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(h.name ?: "", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            Text(MitgliederLogik.hinweisZeile(h), style = Entwurf.schrift(14.sp), color = f.ink)
            Text(MitgliederLogik.seit(h.seit), style = Entwurf.schrift(13.sp), color = f.ink2)
        }
        KartenKnopf("Abhaken", gesperrt = gesperrt, bedienName = h.name?.let { "Hinweis zu $it abhaken" }, aktion = abhaken)
    }
}

/** Ein Einstieg in eine Unterseite: Symbol, Titel, grau die Unterzeile, Chevron. */
@Composable
private fun EinstiegZeile(symbol: ImageVector, titel: String, unterzeile: String?, aktion: () -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clickable(role = Role.Button, onClick = aktion)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(Modifier.size(34.dp).background(f.blueSoft, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
            Icon(symbol, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            if (unterzeile != null) Text(unterzeile, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
        ZeilenPfeil()
    }
}
