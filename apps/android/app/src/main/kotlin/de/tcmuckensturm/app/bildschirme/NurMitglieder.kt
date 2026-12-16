/*
 * Leerzustand fuer Menschen ohne Mitgliedschaft (Paket A2)
 *
 * Wer angemeldet, aber kein Mitglied ist, kommt in die App. Buchen und
 * Getraenke zeigen dann statt des Inhalts eine Karte mit dem Weg zum Antrag,
 * wie im Web (plan/page.tsx, verein/getraenke/page.tsx). Massgeblich ist die
 * handelnde Person; der Antrag selbst oeffnet das Web (/antrag).
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalUriHandler
import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik

object NurMitglieder {
    const val BUCHEN = "Plätze buchen können nur Mitglieder."
    const val GETRAENKE = "Getränke über die App gibt es für Mitglieder."

    /** Auf Home statt Buchen, Jetzt frei und Offene Spiele (TCM-97), wie apps/web/src/app/page.tsx. */
    const val HOME = "Plätze buchen und Getränke eintragen können nur Mitglieder."
    const val KNOPF = "Mitglied werden"
    const val PFAD = "/antrag"

    /** Ob die handelnde Person Mitglied ist; ohne Antrag von ich() null (dann zeigt der Bildschirm seinen Inhalt). */
    fun istMitglied(ich: Ich?, gewaehlt: String?): Boolean? {
        val i = ich ?: return null
        return IchLogik.gewaehltePerson(i, gewaehlt)?.mitglied ?: i.mitglied
    }
}

/** Ob die handelnde Person Mitglied ist, aus dem Stand des Umschalters. */
@Composable
fun handeltAlsMitglied(handeln: Handeln): Boolean? {
    val ich by handeln.ich.collectAsState()
    val gewaehlt by handeln.gewaehlt.collectAsState()
    return NurMitglieder.istMitglied(ich, gewaehlt)
}

/** Die Karte mit "Mitglied werden"; oeffnet /antrag im Web. */
@Composable
fun NurFuerMitglieder(text: String) {
    val sitzung = LocalSitzung.current
    val uri = LocalUriHandler.current
    NurFuerMitgliederAnsicht(text, sitzung.umgebung.webLink(NurMitglieder.PFAD)) { uri.openUri(it) }
}

/** Ohne Sitzung, fuer die Bildschirmfotos. Ohne Adresse (lokal) fehlt der Knopf. */
@Composable
fun NurFuerMitgliederAnsicht(text: String, link: String?, oeffnen: (String) -> Unit) {
    LeerKarte(
        symbol = Symbol.personPlus,
        titel = text,
        knopf = link?.let { NurMitglieder.KNOPF },
        aktion = link?.let { l -> { oeffnen(l) } },
    )
}
