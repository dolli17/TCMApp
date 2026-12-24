/*
 * Leerzustand fuer Menschen ohne Mitgliedschaft (Paket A2)
 *
 * Wer angemeldet, aber kein Mitglied ist, kommt in die App. Buchen, Getraenke,
 * Veranstaltungen und Arbeitsdienst zeigen dann eine Karte mit dem Weg zum Antrag,
 * wie im Web (plan/page.tsx, verein/getraenke/page.tsx). Der Antrag selbst
 * oeffnet das Web (/antrag).
 */

package de.tcmuckensturm.app.bildschirme

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalUriHandler
import de.tcmuckensturm.app.start.LocalSitzung

object NurMitglieder {
    const val BUCHEN = "Plätze buchen können nur Mitglieder."
    const val GETRAENKE = "Getränke über die App gibt es für Mitglieder."
    const val VERANSTALTUNGEN = "Veranstaltungen ansehen können nur Mitglieder."
    const val ARBEITSDIENST = "Zum Arbeitsdienst anmelden können sich nur Mitglieder."

    /** Auf Home statt Buchen, Jetzt frei und Offene Spiele (TCM-97), wie apps/web/src/app/page.tsx. */
    const val HOME = "Plätze buchen und Getränke eintragen können nur Mitglieder."
    const val KNOPF = "Mitglied werden"
    const val PFAD = "/antrag"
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
