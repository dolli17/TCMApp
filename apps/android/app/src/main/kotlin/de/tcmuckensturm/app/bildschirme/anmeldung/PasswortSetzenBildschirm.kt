/*
 * Passwort festlegen
 *
 * Ziel des Links aus der E-Mail (Einladung, Passwort vergessen), wie
 * apps/mobile/app/passwort-setzen.tsx und PasswortSetzenBildschirm.swift der
 * iOS-App. Den Link loest Sitzung ein; dieser Bildschirm zeigt nur, was
 * Sitzung.passwort meldet. Nach dem Speichern geht es in die Weiche, die
 * Zurueck-Geste verwirft den Link.
 *
 * Wie im Web steht ueber den Feldern, fuer welches Konto das Passwort gilt.
 */

package de.tcmuckensturm.app.bildschirme.anmeldung

import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.AnnotatedString
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.start.PasswortZustand
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.launch

@Composable
fun PasswortSetzenBildschirm(zustand: PasswortZustand) {
    val sitzung = LocalSitzung.current
    val scope = rememberCoroutineScope()
    val passwort = rememberTextFieldState()
    val wiederholung = rememberTextFieldState()
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    var laeuft by rememberSaveable { mutableStateOf(false) }
    var vergessenOffen by rememberSaveable { mutableStateOf(false) }

    if (vergessenOffen) {
        BackHandler { vergessenOffen = false }
        PasswortVergessenBildschirm(zurueck = sitzung::passwortSchliessen)
        return
    }
    BackHandler(onBack = sitzung::passwortSchliessen)

    PasswortSetzenInhalt(
        zustand = zustand,
        passwort = passwort,
        wiederholung = wiederholung,
        fehler = fehler,
        laeuft = laeuft,
        neuerLink = { vergessenOffen = true },
        schliessen = sitzung::passwortSchliessen,
        fortfahren = sitzung::linkBestaetigen,
        speichern = {
            if (!laeuft) {
                fehler = PasswortRegeln.pruefen(passwort.text.toString(), wiederholung.text.toString())
                if (fehler == null) {
                    laeuft = true
                    scope.launch {
                        val meldung = sitzung.passwortSpeichern(passwort.text.toString())
                        laeuft = false
                        // Ohne Fehler in die Weiche: sie kennt das offene Onboarding und "Kein Zugang".
                        if (meldung != null) fehler = meldung else sitzung.passwortSchliessen()
                    }
                }
            }
        },
    )
}

@Composable
fun PasswortSetzenInhalt(
    zustand: PasswortZustand,
    passwort: TextFieldState,
    wiederholung: TextFieldState,
    fehler: String?,
    laeuft: Boolean,
    neuerLink: () -> Unit,
    schliessen: () -> Unit,
    fortfahren: () -> Unit,
    speichern: () -> Unit,
) {
    val f = TcmTheme.farben
    if (zustand is PasswortZustand.Fehler) {
        MittelSeite(
            titel = PasswortTexte.fehlerTitel(zustand.text),
            text = AnnotatedString(zustand.text),
            bild = { MittelBild.Abgelaufen() },
        ) {
            GrossKnopf("Neuen Link anfordern", aktion = neuerLink)
            LeiserVerweis("Zur Anmeldung", aktion = schliessen)
        }
        return
    }
    val bereit = zustand as? PasswortZustand.Bereit
    AnmeldeSeite(
        titel = PasswortTexte.SETZEN_TITEL,
        unterzeile = bereit?.konto?.let { "Für $it" } ?: PasswortTexte.SETZEN_UNTERZEILE,
        stil = AnmeldeStil.LINKS,
        fuss = if (bereit != null) {
            { GrossKnopf("Passwort festlegen", laeuft = laeuft, aktion = speichern) }
        } else {
            null
        },
    ) {
        if (bereit == null) {
            Box(Modifier.fillMaxWidth().heightIn(min = 80.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = f.muted)
            }
        } else {
            AnmeldeFeld(
                beschriftung = "Neues Passwort",
                zustand = passwort,
                inhaltsTyp = ContentType.NewPassword,
                passwort = true,
                etikett = true,
            )
            AnmeldeFeld(
                beschriftung = "Noch einmal",
                bedienName = "Passwort wiederholen",
                zustand = wiederholung,
                inhaltsTyp = ContentType.NewPassword,
                passwort = true,
                absenden = ImeAction.Go,
                beimAbsenden = speichern,
                etikett = true,
            )
            if (fehler != null) AnmeldeHinweis(fehler)
            Text(PasswortTexte.SETZEN_UNTERZEILE, style = Entwurf.footnote, color = f.ink2)
        }
    }

    if (zustand is PasswortZustand.Rueckfrage) {
        // Wer daneben tippt, bricht ab - wie "Abbrechen".
        Rueckfrage(
            titel = PasswortTexte.RUECKFRAGE_TITEL,
            nachricht = PasswortTexte.rueckfrage(zustand.email),
            aktion = "Fortfahren",
            bestaetigen = fortfahren,
            abbrechen = schliessen,
        )
    }
}
