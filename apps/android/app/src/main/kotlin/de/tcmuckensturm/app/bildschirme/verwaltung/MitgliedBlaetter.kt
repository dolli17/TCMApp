/*
 * Verwaltung -> Mitglied: die Blaetter "Schlüssel ausgeben" und
 * "Beitragsgemeinschaft bilden" (TCM-134)
 *
 * Gestaltet wie "Plätze sperren" (FormBlatt). Scheitert die Datenbank, bleibt
 * das Blatt offen und ihr Satz steht am Knopf; klappt es, schliesst es nach dem
 * Haken.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.SchalterZeile
import de.tcmuckensturm.app.bildschirme.SuchFeld
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.Verweis
import de.tcmuckensturm.app.bildschirme.WahlKapseln
import de.tcmuckensturm.app.daten.Beitragsart
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.PersonZeile
import de.tcmuckensturm.app.theme.TcmTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay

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

/**
 * Die Mitgliedschaft beim Oeffnen des Blatts (uebersteht Drehung und
 * Prozessende). Gibt es nach einem Neuladen eine neuere, gehoeren Saetze und
 * Schalter nicht mehr zu ihr: Das Blatt schliesst mit einem Satz oben. Nicht,
 * solange es speichert oder der Haken steht: Dann schliesst es ohnehin, und der
 * Satz ueberschriebe die Erfolgsmeldung.
 */
@Composable
private fun rememberMitgliedschaftBeimOeffnen(m: MitgliedModell, blatt: Blatt): String {
    val id = rememberSaveable { m.mitgliedschaft?.id ?: "" }
    val veraltet = m.veraltet(id)
    val gesperrt = blatt.vorgang.gesperrt
    LaunchedEffect(veraltet, gesperrt) {
        if (veraltet && !gesperrt) {
            m.blattVeraltet()
            blatt.schliessen()
        }
    }
    return id
}

// ---- Schluessel ausgeben ------------------------------------------------------------

@Composable
fun SchluesselBlatt(m: MitgliedModell, blatt: Blatt) {
    val v = blatt.vorgang
    val mitgliedschaftId = rememberMitgliedschaftBeimOeffnen(m, blatt)
    val (stand, pfandCent, name) =
        blatt.fest(m.schluessel?.let { Triple(it, m.stand?.akte?.pfandCent ?: 0, m.stand?.akte?.person?.name ?: "") }) ?: return
    var ohneForderung by rememberSaveable { mutableStateOf(false) }
    val schalter = MitgliederLogik.pfandSchalter(stand, pfandCent)

    FormBlatt(
        titel = "Schlüssel ausgeben",
        blatt = blatt,
        geaendert = false,
        knopf = "Ausgeben",
        knopfGesperrt = false,
        speichern = { v.senden { m.ausgeben(mitgliedschaftId, ohneForderung = schalter && ohneForderung) } },
    ) {
        BlattKicker(name)
        BlattNotiz(MitgliederLogik.pfandSatz(stand, pfandCent, schalter && ohneForderung))
        if (schalter) {
            Karte {
                SchalterZeile("Pfand schon vor der App bezahlt", ohneForderung, v.eingabe { ohneForderung = it }, erste = true)
            }
        }
    }
}

// ---- Beitragsgemeinschaft bilden ----------------------------------------------------

/** Der gewaehlte Partner uebersteht eine Drehung (als Liste von Texten). */
private val PartnerSpeicher = listSaver<PersonZeile?, String?>(
    save = { p -> if (p == null) emptyList() else listOf(p.id, p.vorname, p.nachname, p.nummer, p.stand) },
    restore = { l -> if (l.size < 5) null else PersonZeile(l[0] ?: "", l[1], l[2], l[3], l[4]) },
)

/**
 * Partner (nur Mitglieder, ohne die Person selbst), Beitragsart fuer Paare
 * (gibt es nur eine, ist sie gewaehlt) und der Schalter "Schon ab diesem
 * Jahr": an heisst p_angaben {korrektur: true}, aus faellt p_angaben weg.
 */
@Composable
fun GemeinschaftBlatt(m: MitgliedModell, blatt: Blatt) {
    val v = blatt.vorgang
    val mitgliedschaftId = rememberMitgliedschaftBeimOeffnen(m, blatt)
    val name = blatt.fest(m.stand?.akte?.person?.name ?: "")
    // Die Eingaben ueberstehen eine Drehung; Treffer und Arten laedt das Blatt neu.
    var suche by rememberSaveable { mutableStateOf("") }
    // null: noch keine Antwort auf die Suche.
    var treffer by remember { mutableStateOf<List<PersonZeile>?>(null) }
    var suchFehler by remember { mutableStateOf<String?>(null) }
    var partner by rememberSaveable(stateSaver = PartnerSpeicher) { mutableStateOf<PersonZeile?>(null) }
    var arten by remember { mutableStateOf<List<Beitragsart>?>(null) }
    var artenFehler by remember { mutableStateOf<String?>(null) }
    var artenVersuch by remember { mutableIntStateOf(0) }
    var art by rememberSaveable { mutableStateOf<String?>(null) }
    var korrektur by rememberSaveable { mutableStateOf(false) }

    // Scheitert das Laden, gibt es "Noch einmal".
    LaunchedEffect(artenVersuch) {
        artenFehler = null
        try {
            val a = m.paarArten()
            arten = a
            if (a.size == 1) art = a.single().id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            artenFehler = Meldung.aus(e).text
        }
    }
    // Verzoegert; eine neue Eingabe bricht die alte Suche ab, also gewinnt die neueste.
    LaunchedEffect(suche, partner) {
        if (partner != null || suche.isBlank()) {
            treffer = null
            suchFehler = null
            return@LaunchedEffect
        }
        delay(300)
        treffer = try {
            m.partnerSuchen(suche).also { suchFehler = null }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            suchFehler = Meldung.aus(e).text
            null
        }
    }

    FormBlatt(
        titel = "Beitragsgemeinschaft bilden",
        blatt = blatt,
        geaendert = partner != null || suche.isNotEmpty() || korrektur,
        knopf = "Bilden",
        knopfGesperrt = partner == null || art == null,
        speichern = {
            val p = partner
            val a = art
            if (p != null && a != null) v.senden { m.bilden(mitgliedschaftId, p, a, korrektur) }
        },
    ) {
        BlattKicker(name)
        AbschnittTitel("Partner", verweis = if (partner != null) "Ändern" else null, verweisName = "Partner ändern", aktion = v.tipp { partner = null })
        val p = partner
        if (p != null) {
            Karte { KartenZeile(p.name, unterzeile = p.nummer?.let { "Nr. $it" }) }
        } else {
            SuchFeld("Name oder E-Mail", suche, v.eingabe { suche = it }, bedienName = "Partner suchen")
            suchFehler?.let { BlattFehler(it) }
            val liste = treffer.orEmpty()
            if (treffer?.isEmpty() == true && suchFehler == null) BlattNotiz("Niemand gefunden.")
            if (liste.isNotEmpty()) {
                Karte {
                    liste.take(8).forEachIndexed { i, t ->
                        if (i > 0) Trennlinie(14.dp)
                        val waehlen = v.tipp {
                            partner = t
                            suche = ""
                        }
                        KartenZeile(t.name, unterzeile = t.nummer?.let { "Nr. $it" }, aktionLabel = "Als Partner wählen", aktion = waehlen)
                    }
                }
                if (liste.size > 8) BlattNotiz(MitgliederLogik.MEHR_TREFFER)
            }
        }
        AbschnittTitel("Beitragsart")
        val a = arten
        when {
            artenFehler != null -> {
                BlattFehler(artenFehler ?: "")
                Row(Modifier.fillMaxWidth()) { Verweis("Noch einmal") { artenVersuch++ } }
            }
            a == null -> BlattNotiz("Lädt …")
            a.isEmpty() -> BlattNotiz("Es gibt keine aktive Beitragsart für Paare.")
            else -> WahlKapseln(a.map { it.id to (it.name ?: "") }, art, v.eingabe { art = it })
        }
        Karte(Modifier.padding(top = 6.dp)) {
            SchalterZeile("Schon ab diesem Jahr", korrektur, v.eingabe { korrektur = it }, erste = true)
        }
        BlattNotiz(MitgliederLogik.gemeinschaftSatz(korrektur, m.heute))
    }
}
