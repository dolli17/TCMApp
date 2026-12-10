/*
 * Kein Zugang mehr (B22)
 *
 * Wie apps/mobile/app/kein-zugang.tsx und KeinZugangBildschirm.swift der
 * iOS-App. Die Weiche hat schon abgemeldet (Sitzung.entscheiden); hier steht,
 * warum, und wie man den Vorstand erreicht.
 */

package de.tcmuckensturm.app.bildschirme.keinzugang

import de.tcmuckensturm.app.bildschirme.anmeldung.MittelSeite
import de.tcmuckensturm.app.bildschirme.anmeldung.MittelBild
import de.tcmuckensturm.app.bildschirme.anmeldung.LeiserVerweis
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.semantics.semantics
import androidx.compose.material3.Icon
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.sp
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.KeinZugang
import de.tcmuckensturm.kern.ZugangsGrund

@Composable
fun KeinZugangBildschirm(grund: ZugangsGrund) {
    val sitzung = LocalSitzung.current
    KeinZugangInhalt(
        grund = grund,
        // Der Kontakt steht im Impressum; ohne Adresse (lokal) fuehrt der Knopf zur Anmeldung.
        kontakt = sitzung.umgebung.webLink("/impressum#kontakt"),
        zurAnmeldung = sitzung::zurAnmeldung,
    )
}

@Composable
fun KeinZugangInhalt(grund: ZugangsGrund, kontakt: String?, zurAnmeldung: () -> Unit) {
    val f = TcmTheme.farben
    val links = LocalUriHandler.current
    MittelSeite(
        titel = KeinZugang.TITEL,
        text = AnnotatedString(KeinZugang.text(grund)),
        bild = { MittelBild.KeinZugang() },
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .padding(bottom = 6.dp)
                .background(f.blueSoft, RoundedCornerShape(16.dp))
                .padding(16.dp)
                .semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(Icons.Outlined.Info, contentDescription = null, tint = f.blueInk, modifier = Modifier.size(20.dp))
            Text(listOfNotNull(KeinZugang.kontakt(grund), "Du bist abgemeldet.").joinToString(" "), style = Entwurf.schrift(15.sp), color = f.ink)
        }
        // Pausiert: entscheiden die Eltern, nicht der Vorstand.
        if (kontakt != null && KeinZugang.kontakt(grund) != null) {
            GrossKnopf("Vorstand kontaktieren") { links.openUri(kontakt) }
            LeiserVerweis("Mit einem anderen Konto anmelden", aktion = zurAnmeldung)
        } else {
            GrossKnopf("Zur Anmeldung", aktion = zurAnmeldung)
        }
    }
}
