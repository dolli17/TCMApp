/*
 * Verwaltung -> Mitglied: die Blaetter "Schlüssel ausgeben" und
 * "Beitragsgemeinschaft bilden" (TCM-134)
 *
 * Gestaltet wie "Plätze sperren" (FormBlatt). Scheitert die Datenbank, bleibt
 * das Blatt offen und zeigt ihren Satz; klappt es, schliesst es und die
 * Meldung steht oben auf der Seite des Mitglieds.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.SchalterZeile
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.WahlKapseln
import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Oben im Blatt klein und blau: fuer wen es gilt. */
@Composable
internal fun BlattKicker(text: String) {
    Text(
        text.uppercase(),
        style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.8.sp),
        color = TcmTheme.farben.blueInk,
        modifier = Modifier.padding(top = 4.dp),
    )
}

// ---- Schluessel ausgeben ------------------------------------------------------------

@Composable
fun SchluesselBlatt(m: MitgliedModell, schutz: (Boolean) -> Unit, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    val stand = m.schluessel ?: return
    val pfandCent = m.stand?.akte?.pfandCent ?: 0
    var ohneForderung by remember { mutableStateOf(false) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    val schalter = MitgliederLogik.pfandSchalter(stand, pfandCent)

    FormBlatt(
        titel = "Schlüssel ausgeben",
        geaendert = false,
        laeuft = laeuft,
        knopf = "Ausgeben",
        knopfGesperrt = false,
        schutz = schutz,
        speichern = {
            if (!laeuft) {
                laeuft = true
                scope.launch {
                    val f = m.ausgeben(ohneForderung = schalter && ohneForderung)
                    laeuft = false
                    if (f == null) zu() else fehler = f
                }
            }
        },
        zu = zu,
    ) {
        BlattKicker(m.stand?.akte?.person?.name ?: "")
        fehler?.let { BlattFehler(it) }
        BlattNotiz(MitgliederLogik.pfandSatz(stand, pfandCent, schalter && ohneForderung))
        if (schalter) {
            Karte {
                SchalterZeile("Pfand schon vor der App bezahlt", ohneForderung, { ohneForderung = it }, erste = true, laeuft = laeuft)
            }
        }
    }
}

// ---- Beitragsgemeinschaft bilden ----------------------------------------------------

/**
 * Partner (nur Mitglieder, ohne die Person selbst), Beitragsart fuer Paare
 * (gibt es nur eine, ist sie gewaehlt) und der Schalter "Schon ab diesem
 * Jahr": an heisst p_angaben {korrektur: true}, aus faellt p_angaben weg.
 */
@Composable
fun GemeinschaftBlatt(m: MitgliedModell, schutz: (Boolean) -> Unit, zu: () -> Unit) {
    val scope = rememberCoroutineScope()
    var suche by remember { mutableStateOf("") }
    var treffer by remember { mutableStateOf<List<PersonZeile>>(emptyList()) }
    var partner by remember { mutableStateOf<PersonZeile?>(null) }
    var arten by remember { mutableStateOf<List<Beitragsart>?>(null) }
    var art by remember { mutableStateOf<String?>(null) }
    var korrektur by remember { mutableStateOf(false) }
    var fehler by remember { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        try {
            val a = m.paarArten()
            arten = a
            if (a.size == 1) art = a.single().id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            fehler = Meldung.aus(e).text
        }
    }
    // Verzoegert; eine neue Eingabe bricht die alte Suche ab, also gewinnt die neueste.
    LaunchedEffect(suche, partner) {
        if (partner != null || suche.isBlank()) {
            treffer = emptyList()
            return@LaunchedEffect
        }
        delay(300)
        treffer = try {
            m.partnerSuchen(suche)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            fehler = Meldung.aus(e).text
            emptyList()
        }
    }

    FormBlatt(
        titel = "Beitragsgemeinschaft bilden",
        geaendert = partner != null || suche.isNotEmpty() || korrektur,
        laeuft = laeuft,
        knopf = "Bilden",
        knopfGesperrt = partner == null || art == null,
        schutz = schutz,
        speichern = {
            val p = partner
            val a = art
            if (!laeuft && p != null && a != null) {
                laeuft = true
                scope.launch {
                    val f = m.bilden(p, a, korrektur)
                    laeuft = false
                    if (f == null) zu() else fehler = f
                }
            }
        },
        zu = zu,
    ) {
        BlattKicker(m.stand?.akte?.person?.name ?: "")
        fehler?.let { BlattFehler(it) }
        AbschnittTitel("Partner", verweis = if (partner != null) "Ändern" else null, verweisName = "Partner ändern") {
            partner = null
        }
        val p = partner
        if (p != null) {
            Karte { KartenZeile(p.name, unterzeile = p.nummer?.let { "Nr. $it" }) }
        } else {
            SuchFeld("Name oder E-Mail", suche, { suche = it }, bedienName = "Partner suchen")
            if (treffer.isNotEmpty()) {
                Karte {
                    treffer.take(8).forEachIndexed { i, t ->
                        if (i > 0) Trennlinie(14.dp)
                        KartenZeile(t.name, unterzeile = t.nummer?.let { "Nr. $it" }, aktionLabel = "Als Partner wählen") {
                            partner = t
                            suche = ""
                        }
                    }
                }
            }
        }
        AbschnittTitel("Beitragsart")
        val a = arten
        when {
            a == null -> BlattNotiz("Lädt …")
            a.isEmpty() -> BlattNotiz("Es gibt keine aktive Beitragsart für Paare.")
            else -> WahlKapseln(a.map { it.id to (it.name ?: "") }, art, { art = it })
        }
        Karte(Modifier.padding(top = 6.dp)) {
            SchalterZeile("Schon ab diesem Jahr", korrektur, { korrektur = it }, erste = true, laeuft = laeuft)
        }
        BlattNotiz(MitgliederLogik.gemeinschaftSatz(korrektur, m.heute))
    }
}
