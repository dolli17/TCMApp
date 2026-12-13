/*
 * „Für“ im Verein (Entscheidung 13.12.2026, docs/design/web.md Abschnitt 8)
 *
 * Getraenke, Veranstaltungen und Arbeitsdienst haengen nicht mehr am
 * Umschalter: der Tab hat seine eigene Wahl (VereinZustand.handeln, ohne
 * Speicher), vorgewaehlt ist man selbst. Oben steht die Zeile „Für“ mit
 * „Ich“ und den vertretenen Personen, wie im Web (FuerZeile). Die Getraenke
 * nehmen nur Personen mit Mitgliedschaft (buchbarePersonen), Veranstaltungen
 * und Arbeitsdienst jede vertretene Person (handelbarePersonen).
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.plaetze.Segment
import de.tcmuckensturm.app.bildschirme.plaetze.Segmente
import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import kotlinx.coroutines.launch

/** Vorname der Person unter „Für“, wenn es nicht man selbst ist; fuer Texte wie „Kai ist angemeldet“. */
val LocalFuerName = compositionLocalOf<String?> { null }

object VereinFuerLogik {
    /** Wer auf dem Reiter in Frage kommt. */
    fun kandidaten(ich: Ich, reiter: VereinReiter): List<IchPerson> =
        if (reiter == VereinReiter.GETRAENKE) IchLogik.buchbarePersonen(ich) else IchLogik.handelbarePersonen(ich)

    /** Die gewaehlte Person, wenn sie in Frage kommt, sonst die erste (man selbst, wenn moeglich). */
    fun aktiv(ich: Ich, kandidaten: List<IchPerson>, gewaehlt: String?): IchPerson? =
        kandidaten.firstOrNull { it.id == (gewaehlt ?: ich.person?.id) } ?: kandidaten.firstOrNull()

    /** Vorname, wenn nicht man selbst gewaehlt ist; fuer Texte wie „Für Kai eintragen“. */
    fun andere(handeln: Handeln): String? = handeln.fuerAndere?.vorname
}

/**
 * Die Zeile „Für“ unter dem Kopf. Sorgt auch dafuer, dass eine Person gewaehlt
 * ist, die auf dem Reiter in Frage kommt (ein Elternteil ohne Mitgliedschaft
 * nimmt Getraenke fuer sein Kind). Ab zwei Personen sichtbar.
 */
@Composable
fun VereinFuer(handeln: Handeln, reiter: VereinReiter, modifier: Modifier = Modifier) {
    val ich by handeln.ich.collectAsState()
    val gewaehlt by handeln.gewaehlt.collectAsState()
    val i = ich ?: return
    val liste = VereinFuerLogik.kandidaten(i, reiter)
    val aktiv = VereinFuerLogik.aktiv(i, liste, gewaehlt)
    val scope = rememberCoroutineScope()
    LaunchedEffect(aktiv?.id, gewaehlt) {
        if (aktiv != null && aktiv.id != (gewaehlt ?: i.person?.id)) handeln.waehlen(aktiv.id)
    }
    if (liste.size < 2 || aktiv == null) return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Für", style = Entwurf.subheadline, color = TcmTheme.farben.ink2)
        Segmente(
            "Für",
            liste.map { Segment(it.id, IchLogik.fuerText(i, it)) },
            aktiv.id,
            { id -> scope.launch { handeln.waehlen(id) } },
        )
    }
}
