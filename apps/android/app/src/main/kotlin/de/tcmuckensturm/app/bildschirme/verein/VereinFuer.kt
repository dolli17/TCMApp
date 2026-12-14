/*
 * „Für“ im Verein (Entscheidung 13.12.2026, docs/design/web.md Abschnitt 8)
 *
 * Getraenke, Veranstaltungen und Arbeitsdienst haengen nicht mehr am
 * Umschalter: der Tab hat seine eigene Wahl (VereinZustand.handeln, ohne
 * Speicher), vorgewaehlt ist man selbst. Oben steht die Zeile „Für“ mit
 * „Ich“ und den vertretenen Personen, wie im Web (FuerZeile). Alle Reiter
 * nehmen nur Personen mit Mitgliedschaft (buchbarePersonen): die RPCs dahinter
 * verlangen sie fuer die betroffene Person.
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
    /**
     * Wer in Frage kommt: auf allen Reitern dieselben Personen mit Mitgliedschaft
     * (buchbarePersonen, wie im Web). veranstaltungen_fuer_mich und die Anmeldung
     * verlangen die Mitgliedschaft der betroffenen Person.
     */
    fun kandidaten(ich: Ich): List<IchPerson> = IchLogik.buchbarePersonen(ich)

    /** Die gewaehlte Person, wenn sie in Frage kommt, sonst die erste (man selbst, wenn moeglich). */
    fun aktiv(ich: Ich, kandidaten: List<IchPerson>, gewaehlt: String?): IchPerson? =
        kandidaten.firstOrNull { it.id == (gewaehlt ?: ich.person?.id) } ?: kandidaten.firstOrNull()

    /** Vorname, wenn nicht man selbst gewaehlt ist; fuer Texte wie „Für Kai eintragen“. */
    fun andere(handeln: Handeln): String? = handeln.fuerAndere?.vorname
}

/**
 * Die Zeile „Für“ unter dem Kopf. Sorgt auch dafuer, dass eine Person gewaehlt
 * ist, die in Frage kommt (ein Elternteil ohne Mitgliedschaft
 * nimmt Getraenke fuer sein Kind). Ab zwei Personen sichtbar.
 */
@Composable
fun VereinFuer(
    handeln: Handeln,
    modifier: Modifier = Modifier,
    /** Die Wahl des Nutzers; im Tab VereinZustand.waehlen, das auch den Korb leert. */
    waehlen: suspend (String) -> Unit = handeln::waehlen,
) {
    val ich by handeln.ich.collectAsState()
    val gewaehlt by handeln.gewaehlt.collectAsState()
    val i = ich ?: return
    val liste = VereinFuerLogik.kandidaten(i)
    val aktiv = VereinFuerLogik.aktiv(i, liste, gewaehlt)
    val scope = rememberCoroutineScope()
    LaunchedEffect(aktiv?.id, gewaehlt) {
        // Auch die automatische Wahl ueber waehlen: im Tab leert sie den Korb der vorigen Person.
        if (aktiv != null && aktiv.id != (gewaehlt ?: i.person?.id)) waehlen(aktiv.id)
    }
    if (liste.size < 2 || aktiv == null) return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Für", style = Entwurf.subheadline, color = TcmTheme.farben.ink2)
        Segmente(
            "Für",
            liste.map { Segment(it.id, IchLogik.fuerText(i, it)) },
            aktiv.id,
            { id -> scope.launch { waehlen(id) } },
        )
    }
}
