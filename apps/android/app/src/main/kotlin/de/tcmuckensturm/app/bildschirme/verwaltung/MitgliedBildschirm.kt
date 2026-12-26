/*
 * Verwaltung -> ein Mitglied (TCM-134)
 *
 * person_akte, person_finanzen, die Forderungen und die Beitragszuordnungen
 * der juengsten Mitgliedschaft (mitgliedschaften[0]). Abschnitte:
 *   Schluessel      Text und Knoepfe genau nach schluesselStand (Kern)
 *   Beitrag         aktuelle Beitragsart, Beitragsgemeinschaft bilden/aufloesen
 *   Bank & Mandat   Mandate; ein gesperrtes mit Grund und "Sperre aufheben"
 *   Forderungen     Liste; ein Tipp oeffnet das Detail mit Verlauf
 * Ausgeben und Bilden sind Blaetter (MitgliedBlaetter.kt), alles andere
 * Aktionen nach einer Rueckfrage. Nach jedem Schreiben laedt die Seite neu.
 */

package de.tcmuckensturm.app.bildschirme.verwaltung

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.BlattFenster
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.KleinKopf
import de.tcmuckensturm.app.bildschirme.LeerKarte
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.Trennlinie
import de.tcmuckensturm.app.bildschirme.nachrichten.Glocke
import de.tcmuckensturm.app.daten.MitgliedStand
import de.tcmuckensturm.app.daten.Mitgliederdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.SchluesselAktion
import de.tcmuckensturm.kern.VerwaltetesMandat

/** Die Blaetter der Seite. */
enum class MitgliedBlatt { SCHLUESSEL, GEMEINSCHAFT }

/**
 * Was nach einer Rueckfrage geschieht. Sie merkt sich beim Oeffnen, woran sie
 * handelt: Laedt die Seite inzwischen neu, gilt trotzdem das.
 */
private sealed interface MitgliedFrage {
    data class Zuruecknehmen(val mitgliedschaftId: String, val folge: String?) : MitgliedFrage

    /** `vor`: bei einer frueheren Mitgliedschaft "Mitgliedschaft bis …". */
    data class Abhaken(val hinweis: String, val art: String?, val mitgliedschaftId: String, val vor: String? = null) : MitgliedFrage

    data class Aufloesen(val gemeinschaftId: String) : MitgliedFrage

    data class Entsperren(val mandatId: String) : MitgliedFrage
}

@Composable
fun MitgliedBildschirm(personId: String, wege: VerwaltungWege) {
    val sitzung = LocalSitzung.current
    val m = viewModel { MitgliedModell(Mitgliederdaten(sitzung.client), personId) }
    var blatt by rememberSaveable { mutableStateOf<MitgliedBlatt?>(null) }
    LaunchedEffect(Unit) { m.erscheinen() }
    MitgliedAnsicht(m, wege, glocke = { Glocke() }, oeffnen = { blatt = it })
    if (blattErlaubt(m) { blatt = null }) blatt?.let { b ->
        BlattFenster(m::melden, weg = { blatt = null }) {
            when (b) {
                MitgliedBlatt.SCHLUESSEL -> SchluesselBlatt(m, it)
                MitgliedBlatt.GEMEINSCHAFT -> GemeinschaftBlatt(m, it)
            }
        }
    }
}

@Composable
fun MitgliedAnsicht(m: MitgliedModell, wege: VerwaltungWege, glocke: @Composable () -> Unit = {}, oeffnen: (MitgliedBlatt) -> Unit) {
    var frage by remember { mutableStateOf<MitgliedFrage?>(null) }
    val akte = m.stand?.akte
    VerwaltungUnterseite(
        m,
        zurueckText = "Zurück",
        zurueck = wege.zurueck,
        titel = akte?.person?.name ?: "",
        unterzeile = m.mitgliedschaft?.nummer?.let { "Nr. $it" },
        glocke = glocke,
    ) { s ->
        Schluessel(m, oeffnen) { frage = it }
        Beitrag(m, s, oeffnen) { frage = it }
        BankUndMandat(s, gesperrt = m.arbeitet) { frage = it }
        Forderungen(s, wege)
    }
    frage?.let { q ->
        val zu = { frage = null }
        when (q) {
            is MitgliedFrage.Zuruecknehmen -> Rueckfrage(
                titel = "Schlüssel zurücknehmen?",
                nachricht = q.folge,
                aktion = "Schlüssel zurücknehmen",
                gefahr = false,
                abbrechen = zu,
                bestaetigen = { zu(); m.zuruecknehmen(q.mitgliedschaftId) },
            )
            is MitgliedFrage.Abhaken -> Rueckfrage(
                titel = "Hinweis abhaken?",
                nachricht = MitgliederLogik.abhakenText(q.hinweis, q.vor),
                aktion = "Abhaken",
                gefahr = false,
                abbrechen = zu,
                bestaetigen = { zu(); m.abhaken(q.art, q.mitgliedschaftId) },
            )
            is MitgliedFrage.Aufloesen -> Rueckfrage(
                titel = "Beitragsgemeinschaft auflösen?",
                nachricht = MitgliederLogik.AUFLOESEN_TEXT,
                aktion = "Beitragsgemeinschaft auflösen",
                abbrechen = zu,
                bestaetigen = { zu(); m.aufloesen(q.gemeinschaftId) },
            )
            is MitgliedFrage.Entsperren -> Rueckfrage(
                titel = "Sperre aufheben?",
                nachricht = "Danach zieht der Verein wieder über dieses Mandat ein.",
                aktion = "Sperre aufheben",
                gefahr = false,
                abbrechen = zu,
                bestaetigen = { zu(); m.entsperren(q.mandatId) },
            )
        }
    }
}

/** Knoepfe unter einem Text in einer Karte, umbrechend. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Knoepfe(inhalt: @Composable () -> Unit) {
    FlowRow(
        Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, bottom = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) { inhalt() }
}

@Composable
private fun ColumnScope.Abschnitt(titel: String, zusatz: String? = null) {
    Box(Modifier.padding(top = 10.dp)) { KleinKopf(titel, zusatz = zusatz) }
}

// ---- Schluessel ---------------------------------------------------------------------

@Composable
private fun ColumnScope.Schluessel(m: MitgliedModell, oeffnen: (MitgliedBlatt) -> Unit, fragen: (MitgliedFrage) -> Unit) {
    val f = TcmTheme.farben
    Abschnitt("Schlüssel")
    val stand = m.schluessel
    val ms = m.mitgliedschaft
    if (stand == null || ms == null) {
        LeerKarte(Symbol.person, "Keine Mitgliedschaft")
        return
    }
    Karte {
        KartenText(stand.text)
        stand.hinweis?.let { KartenText(it, farbe = f.ink2) }
        if (stand.aktionen.isNotEmpty()) {
            Knoepfe {
                for (a in stand.aktionen) {
                    when (a) {
                        SchluesselAktion.ABHAKEN -> KartenKnopf("Abhaken", gesperrt = m.arbeitet) { fragen(MitgliedFrage.Abhaken(stand.hinweis ?: "", stand.hinweisArt, ms.id)) }
                        SchluesselAktion.AUSGEBEN -> KartenKnopf("Schlüssel ausgeben", gesperrt = m.arbeitet) { oeffnen(MitgliedBlatt.SCHLUESSEL) }
                        SchluesselAktion.ZURUECKNEHMEN -> KartenKnopf("Schlüssel zurücknehmen", gesperrt = m.arbeitet) { fragen(MitgliedFrage.Zuruecknehmen(ms.id, stand.folge)) }
                    }
                }
            }
        }
    }
    // Eine fruehere Mitgliedschaft mit offenem Hinweis (etwa nach Austritt und Wiedereintritt).
    for ((alt, s) in m.fruehereMitHinweis) key(alt.id) {
        val bis = MitgliederLogik.bisText(alt)
        Abschnitt("Schlüssel, $bis")
        Karte {
            KartenText(s.text)
            s.hinweis?.let { h ->
                KartenText(h, farbe = f.ink2)
                Knoepfe {
                    KartenKnopf("Abhaken", gesperrt = m.arbeitet, bedienName = "Hinweis zur $bis abhaken") {
                        fragen(MitgliedFrage.Abhaken(h, s.hinweisArt, alt.id, vor = bis))
                    }
                }
            }
        }
    }
}

// ---- Beitrag ------------------------------------------------------------------------

@Composable
private fun ColumnScope.Beitrag(m: MitgliedModell, s: MitgliedStand, oeffnen: (MitgliedBlatt) -> Unit, fragen: (MitgliedFrage) -> Unit) {
    val ms = m.mitgliedschaft ?: return
    Abschnitt("Beitrag")
    val z = MitgliederLogik.aktuelleZuordnung(s.zuordnungen, m.heute)
    Karte {
        if (z == null) {
            KartenZeile(MitgliederLogik.ohneZuordnung(s.zuordnungen))
        } else {
            KartenZeile(z.beitragsartName ?: "", unterzeile = MitgliederLogik.beitragText(z))
        }
        Trennlinie(14.dp)
        val partner = ms.partner
        when {
            partner != null -> {
                KartenText("Beitragsgemeinschaft mit ${partner.name}")
                Knoepfe { KartenKnopf("Beitragsgemeinschaft auflösen", KnopfArt.ROT, gesperrt = m.arbeitet) { ms.beitragsgemeinschaftId?.let { fragen(MitgliedFrage.Aufloesen(it)) } } }
            }
            ms.beitragsgemeinschaftId == null && !MitgliederLogik.beendet(ms, m.heute) -> {
                KartenText("Keine Beitragsgemeinschaft", farbe = TcmTheme.farben.ink2)
                Knoepfe { KartenKnopf("Beitragsgemeinschaft bilden", gesperrt = m.arbeitet) { oeffnen(MitgliedBlatt.GEMEINSCHAFT) } }
            }
            else -> KartenText("Keine Beitragsgemeinschaft", farbe = TcmTheme.farben.ink2)
        }
    }
}

// ---- Bank & Mandat ------------------------------------------------------------------

@Composable
private fun ColumnScope.BankUndMandat(s: MitgliedStand, gesperrt: Boolean, fragen: (MitgliedFrage) -> Unit) {
    Abschnitt("Bank & Mandat")
    val mandate = s.finanzen.mandate
    if (mandate.isEmpty()) {
        Karte { KartenText(Abrechnung.MANDAT_FEHLT, farbe = TcmTheme.farben.ink2) }
        return
    }
    Karte {
        mandate.forEachIndexed { i, md ->
            key(md.id) {
                if (i > 0) Trennlinie(14.dp)
                MandatZeile(md, s.finanzen.bankverbindungen.firstOrNull { it.id == md.bankverbindungId }?.ibanEnde)
                if (md.stand == "gesperrt") {
                    md.sperrgrund?.let { KartenText(it, farbe = TcmTheme.farben.ink2) }
                    Knoepfe { KartenKnopf("Sperre aufheben", gesperrt = gesperrt) { fragen(MitgliedFrage.Entsperren(md.id)) } }
                }
            }
        }
    }
}

@Composable
private fun MandatZeile(md: VerwaltetesMandat, ibanEnde: String?) {
    KartenZeile(
        titel = md.referenz,
        unterzeile = listOfNotNull(ibanEnde?.let { "IBAN •••• $it" }, "erteilt am ${MitgliederLogik.datum(md.erteiltAm)}").joinToString(" · "),
        marke = (Abrechnung.mandatsstand[md.stand] ?: md.stand) to MitgliederLogik.mandatTon(md.stand),
    )
}

// ---- Forderungen --------------------------------------------------------------------

@Composable
private fun ColumnScope.Forderungen(s: MitgliedStand, wege: VerwaltungWege) {
    Abschnitt("Forderungen", zusatz = "${s.forderungen.size}")
    if (s.forderungen.isEmpty()) {
        Karte { KartenText("Keine Forderungen", farbe = TcmTheme.farben.ink2) }
        return
    }
    Karte {
        s.forderungen.forEachIndexed { i, fz ->
            if (i > 0) Trennlinie(14.dp)
            KartenZeile(
                titel = fz.bezeichnung,
                unterzeile = Geld.formatCents(fz.betragCent),
                marke = MitgliederLogik.standText(fz.stand) to MitgliederLogik.standTon(fz.stand),
                aktionLabel = "Forderung öffnen",
            ) { wege.zuForderung(fz.id) }
        }
    }
}
