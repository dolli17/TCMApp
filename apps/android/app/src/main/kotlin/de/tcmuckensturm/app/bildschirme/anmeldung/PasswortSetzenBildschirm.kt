/*
 * Passwort festlegen
 *
 * Ziel des Links aus der E-Mail (Einladung, Passwort vergessen), wie
 * apps/mobile/app/passwort-setzen.tsx und PasswortSetzenBildschirm.swift der
 * iOS-App. Den Link loest Sitzung ein; dieser Bildschirm zeigt nur, was
 * Sitzung.passwort meldet. Nach dem Speichern zeigt der Knopf den Haken, dann
 * geht es in die Weiche; die Zurueck-Geste verwirft den Link.
 *
 * Wie im Web steht ueber den Feldern, fuer welches Konto das Passwort gilt.
 */

package de.tcmuckensturm.app.bildschirme.anmeldung

import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattAblauf
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.rememberKnopfvorgang
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.AnnotatedString
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.start.PasswortZustand
import de.tcmuckensturm.app.theme.TcmTheme
import kotlinx.coroutines.flow.drop

@Composable
fun PasswortSetzenBildschirm(zustand: PasswortZustand) {
    val sitzung = LocalSitzung.current
    val passwort = rememberTextFieldState()
    val wiederholung = rememberTextFieldState()
    var feldfehler by rememberSaveable { mutableStateOf<String?>(null) }
    val vorgang = rememberKnopfvorgang()
    val blatt = remember(vorgang) { Blatt(vorgang) }
    val runde = remember { sitzung.linkRunde.value }
    // Nach dem Haken in die Weiche: sie kennt das offene Onboarding und "Kein Zugang". Ein inzwischen geoeffneter
    // neuer Link bleibt offen, und ueber ihm steht nichts vom alten.
    val gilt = { sitzung.linkRunde.value == runde }
    BlattAblauf(blatt, melden = { text, gesehen -> if (gilt()) sitzung.melden(Hinweis(ok = true, text, still = gesehen)) }) {
        if (gilt()) sitzung.passwortSchliessen()
    }
    var vergessenOffen by rememberSaveable { mutableStateOf(false) }

    // Wer weitertippt, korrigiert gerade. drop(1): nach dem Drehen bleibt der Fehler stehen.
    LaunchedEffect(vorgang) {
        var bisher = passwort.text.toString()
        snapshotFlow { passwort.text.toString() to wiederholung.text.toString() }.drop(1).collect { (neu, _) ->
            // "Zu kurz" haengt nicht an der Wiederholung.
            if (neu != bisher || feldfehler != PasswortTexte.ZU_KURZ) feldfehler = null
            bisher = neu
            vorgang.fehlerVerwerfen()
        }
    }

    if (vergessenOffen) {
        BackHandler { vergessenOffen = false }
        PasswortVergessenBildschirm(zurueck = sitzung::passwortSchliessen)
        return
    }
    // Solange gespeichert wird, bleibt die Seite: Sonst waere offen, welches Passwort gilt.
    BackHandler { if (vorgang.gesperrt) blatt.schliessen() else sitzung.passwortSchliessen() }

    PasswortSetzenInhalt(
        zustand = zustand,
        passwort = passwort,
        wiederholung = wiederholung,
        feldfehler = feldfehler,
        vorgang = vorgang,
        neuerLink = { vergessenOffen = true },
        schliessen = sitzung::passwortSchliessen,
        fortfahren = sitzung::linkBestaetigen,
        speichern = {
            if (!vorgang.gesperrt) {
                val neu = passwort.text.toString()
                feldfehler = PasswortRegeln.pruefen(neu, wiederholung.text.toString())
                if (feldfehler != null) {
                    vorgang.fehlerVerwerfen()
                } else {
                    vorgang.senden {
                        sitzung.passwortSpeichern(neu)
                            ?.let { Knopffehler(if (it.ohneAntwort) PasswortTexte.PASSWORT_OFFEN else it.text, ohneAntwort = it.ohneAntwort) }
                            ?.let(Knopfstand::Gescheitert)
                            ?: Knopfstand.Geschafft(PasswortTexte.GESPEICHERT)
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
    /** Was an den Eingaben nicht stimmt; steht an den Feldern. */
    feldfehler: String?,
    vorgang: Knopfvorgang,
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
    val meldungen = remember { SnackbarHostState() }
    AnmeldeSeite(
        titel = PasswortTexte.SETZEN_TITEL,
        unterzeile = bereit?.konto?.let { "Für $it" } ?: PasswortTexte.SETZEN_UNTERZEILE,
        stil = AnmeldeStil.LINKS,
        fuss = if (bereit != null) {
            { KnopfGruppe(vorgang, inLeiste = true, meldungen = meldungen) { GrossKnopf("Passwort festlegen", bild = it, aktion = speichern) } }
        } else {
            null
        },
        meldungen = meldungen,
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
                vorgang = vorgang,
            )
            AnmeldeFeld(
                beschriftung = "Noch einmal",
                bedienName = "Passwort wiederholen",
                zustand = wiederholung,
                inhaltsTyp = ContentType.NewPassword,
                passwort = true,
                vorgang = vorgang,
                absenden = ImeAction.Go,
                beimAbsenden = speichern,
            )
            if (feldfehler != null) AnmeldeHinweis(feldfehler)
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
