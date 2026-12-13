/*
 * Umschalter und Hinweis "Du handelst für …"
 *
 * Wie PersonUmschalter.tsx und HandelnHinweis im Web (apps/web/src/lib/person.ts):
 * Wer fuer Kinder handeln oder fuer andere zahlen darf, waehlt oben im Tab
 * Konto die Person (Entscheidung von Lucas, 10.12.2026). Zur Wahl stehen
 * abrechnungsPersonen aus dem Kern; wer nur zahlt, steht unter "Nur
 * Abrechnung" und aendert nur die Abrechnung, nicht fuer wen gehandelt wird
 * (handelnKopf ignoriert eine solche Wahl).
 *
 * Die Wahl haelt `Handeln` (daten/Handeln.kt) und merkt sie im DataStore.
 * Ist eine andere Person gewaehlt, steht in Plaetze, Verein, Konto und
 * Onboarding die Zeile "Du handelst für {vorname}" mit "Zurück zu mir".
 * Lehnt die Datenbank den Kopf ab, setzt `Handeln` auf die eigene Person
 * zurueck; die Zeile zeigt dann einmal den Satz der Datenbank.
 *
 * Neuer Baustein (docs/umbau/20-apps.md: der einzige); die Ansichten ohne
 * Sitzung zeichnen auch die Screenshot-Tests.
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import kotlinx.coroutines.launch

/** Eine Zeile im Umschalter. */
data class UmschalterEintrag(val id: String, val text: String, val nurAbrechnung: Boolean)

object UmschalterLogik {
    const val TITEL = "Für wen?"
    const val NUR_ABRECHNUNG = "Nur Abrechnung"
    const val ZURUECK = "Zurück zu mir"

    /** Die Personen in der Reihenfolge des Kerns; leer, wenn es nichts zu waehlen gibt. */
    fun eintraege(ich: Ich?): List<UmschalterEintrag> {
        if (ich == null || IchLogik.abrechnungsPersonen(ich).size < 2) return emptyList()
        return IchLogik.abrechnungsPersonen(ich).map {
            UmschalterEintrag(it.id, IchLogik.umschalterText(ich, it), it.art == "zahler")
        }
    }

    /** Die gewaehlte Zeile: eine erlaubte Wahl, sonst die eigene Person (erste Zeile). */
    fun gewaehlt(eintraege: List<UmschalterEintrag>, wahl: String?): UmschalterEintrag? =
        eintraege.firstOrNull { it.id == wahl } ?: eintraege.firstOrNull()

    fun hinweis(vorname: String): String = "Du handelst für $vorname"
}

// ---- Mit Sitzung ----------------------------------------------------------------

/** Oben im Tab Konto; ohne andere Personen nichts. */
@Composable
fun HandelnUmschalter(handeln: Handeln) {
    val ich by handeln.ich.collectAsStateWithLifecycle()
    val wahl by handeln.gewaehlt.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val eintraege = UmschalterLogik.eintraege(ich)
    if (eintraege.isEmpty()) return
    UmschalterAnsicht(eintraege, UmschalterLogik.gewaehlt(eintraege, wahl)?.id) { id -> scope.launch { handeln.waehlen(id) } }
}

/**
 * "Du handelst für Lena" mit "Zurück zu mir", nur wenn eine andere Person
 * gewaehlt ist. Hat die Datenbank den Kopf abgelehnt, steht einmal ihr Satz da.
 */
@Composable
fun HandelnHinweis(handeln: Handeln, modifier: Modifier = Modifier) {
    val ich by handeln.ich.collectAsStateWithLifecycle()
    val wahl by handeln.gewaehlt.collectAsStateWithLifecycle()
    val abgelehnt by handeln.abgelehnt.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val andere = ich?.let { i ->
        IchLogik.gewaehltePerson(i, wahl)?.takeIf { p -> i.person != null && p.id != i.person?.id }
    }
    when {
        abgelehnt != null -> HandelnAbgelehntAnsicht(abgelehnt!!, modifier) { handeln.abgelehntGezeigt() }
        andere != null -> HandelnHinweisAnsicht(andere.vorname, modifier) { scope.launch { handeln.zurueckZuMir() } }
    }
}

// ---- Ansichten ------------------------------------------------------------------

/** Die Kapsel mit der gewaehlten Person; Tippen oeffnet das Blatt mit allen. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UmschalterAnsicht(
    eintraege: List<UmschalterEintrag>,
    gewaehlt: String?,
    /** In den Screenshot-Tests offen gezeichnet. */
    offenAnfangs: Boolean = false,
    waehlen: (String) -> Unit,
) {
    val f = TcmTheme.farben
    var offen by rememberSaveable { mutableStateOf(offenAnfangs) }
    val aktuell = UmschalterLogik.gewaehlt(eintraege, gewaehlt) ?: return
    Row(
        Modifier
            .widthIn(max = 260.dp)
            .heightIn(min = 40.dp)
            .clip(CircleShape)
            .background(f.surf)
            .border(1.dp, f.line, CircleShape)
            .clickable(role = Role.Button) { offen = true }
            .semantics(mergeDescendants = true) { contentDescription = "${UmschalterLogik.TITEL} ${aktuell.text}" }
            .padding(start = 14.dp, end = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(Symbol.person, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(18.dp))
        Text(
            aktuell.text,
            style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
            color = f.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        Icon(Icons.Outlined.KeyboardArrowDown, contentDescription = null, tint = f.muted, modifier = Modifier.size(20.dp))
    }
    if (offen) {
        val zustand = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(
            onDismissRequest = { offen = false },
            sheetState = zustand,
            containerColor = androidx.compose.ui.graphics.Color.Transparent,
            dragHandle = null,
        ) {
            UmschalterListe(eintraege, aktuell.id) {
                offen = false
                waehlen(it)
            }
        }
    }
}

/** Der Inhalt des Blatts: erst wer handeln kann, dann "Nur Abrechnung". */
@Composable
fun UmschalterListe(eintraege: List<UmschalterEintrag>, gewaehlt: String?, waehlen: (String) -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Column(
        Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = Abstand.gruppenRand, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.fillMaxWidth().clip(form).background(f.surf).padding(vertical = 6.dp)) {
            Text(
                UmschalterLogik.TITEL,
                style = Entwurf.schrift(13.sp, FontWeight.SemiBold),
                color = f.muted,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp).semantics { heading() },
            )
            val handeln = eintraege.filterNot { it.nurAbrechnung }
            val zahlen = eintraege.filter { it.nurAbrechnung }
            handeln.forEach { UmschalterZeile(it, it.id == gewaehlt, waehlen) }
            if (zahlen.isNotEmpty()) {
                Text(
                    UmschalterLogik.NUR_ABRECHNUNG.uppercase(),
                    style = Entwurf.schrift(12.sp, FontWeight.Bold, 0.6.sp),
                    color = f.ink2,
                    modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp).semantics { heading() },
                )
                zahlen.forEach { UmschalterZeile(it, it.id == gewaehlt, waehlen) }
            }
        }
    }
}

@Composable
private fun UmschalterZeile(e: UmschalterEintrag, an: Boolean, waehlen: (String) -> Unit) {
    val f = TcmTheme.farben
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .clickable(role = Role.RadioButton) { waehlen(e.id) }
            .semantics { selected = an }
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(e.text, style = Entwurf.body, color = f.ink, modifier = Modifier.weight(1f))
        if (an) Icon(Icons.Filled.Check, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
    }
}

/** Die Zeile "Du handelst für Lena · Zurück zu mir". */
@Composable
fun HandelnHinweisAnsicht(vorname: String, modifier: Modifier = Modifier, zurueck: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Row(
        modifier
            .fillMaxWidth()
            .clip(form)
            .background(f.blueSoft)
            .semantics { liveRegion = LiveRegionMode.Polite }
            .padding(start = 14.dp, end = 6.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            UmschalterLogik.hinweis(vorname),
            style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
            color = f.blueInk,
            modifier = Modifier.weight(1f),
        )
        Text(
            UmschalterLogik.ZURUECK,
            style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
            color = f.blueInk,
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = zurueck)
                .padding(horizontal = 10.dp, vertical = 12.dp),
        )
    }
}

/** Der Satz der Datenbank nach einem abgelehnten Kopf; "OK" blendet ihn aus. */
@Composable
fun HandelnAbgelehntAnsicht(satz: String, modifier: Modifier = Modifier, ok: () -> Unit) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(14.dp)
    Row(
        modifier
            .fillMaxWidth()
            .clip(form)
            .background(f.red.copy(alpha = 0.1f))
            .semantics { liveRegion = LiveRegionMode.Assertive }
            .padding(start = 14.dp, end = 6.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(satz, style = Entwurf.subheadline, color = f.redInk, modifier = Modifier.weight(1f).padding(vertical = 8.dp))
        Text(
            "OK",
            style = Entwurf.schrift(15.sp, FontWeight.SemiBold),
            color = f.redInk,
            modifier = Modifier
                .heightIn(min = 44.dp)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = ok)
                .padding(horizontal = 14.dp, vertical = 12.dp),
        )
    }
}
