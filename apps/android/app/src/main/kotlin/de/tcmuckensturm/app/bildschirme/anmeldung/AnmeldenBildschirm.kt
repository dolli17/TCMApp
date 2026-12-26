/*
 * Anmeldung (Entwurf AppLogin, docs/design/clubhaus)
 *
 * Wie apps/mobile/app/anmelden.tsx und AnmeldenBildschirm.swift der iOS-App.
 * Die Felder tragen die Autofill-Typen Benutzername/E-Mail und Passwort,
 * damit Google oder ein Passwortmanager gespeicherte Zugaenge anbietet. Nach
 * dem Anmelden wechselt die Weiche (Sitzung) den Bildschirm - sie kennt das
 * offene Onboarding und "Kein Zugang".
 *
 * "Passwort vergessen" liegt darueber; die Zurueck-Geste fuehrt zurueck.
 */

package de.tcmuckensturm.app.bildschirme.anmeldung

import androidx.compose.ui.unit.dp
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.RueckmeldungVisuals
import de.tcmuckensturm.app.bildschirme.rememberKnopfvorgang
import de.tcmuckensturm.app.start.LocalSitzung
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

@Composable
fun AnmeldenBildschirm() {
    val sitzung = LocalSitzung.current
    val email = rememberTextFieldState()
    val passwort = rememberTextFieldState()
    // Nach dem Erfolg bleibt der Knopf gesperrt: Gleich wechselt die Weiche den Bildschirm.
    val vorgang = rememberKnopfvorgang()
    var vergessenOffen by rememberSaveable { mutableStateOf(false) }

    // Wer weitertippt, korrigiert gerade. drop(1): nach dem Drehen bleibt der Fehler stehen.
    LaunchedEffect(vorgang) {
        snapshotFlow { email.text.toString() to passwort.text.toString() }.drop(1).collect { vorgang.fehlerVerwerfen() }
    }

    if (vergessenOffen) {
        BackHandler { vergessenOffen = false }
        PasswortVergessenBildschirm(zurueck = { vergessenOffen = false })
        return
    }

    AnmeldenInhalt(
        email = email,
        passwort = passwort,
        vorgang = vorgang,
        antrag = sitzung.umgebung.webLink("/antrag"),
        beimVergessen = {
            vorgang.fehlerVerwerfen()
            vergessenOffen = true
        },
        beimAnmelden = {
            val adresse = email.text.toString()
            val geheim = passwort.text.toString()
            // Zweimal anmelden tut nichts doppelt.
            vorgang.starten { sitzung.anmelden(adresse, geheim)?.let { Knopffehler(it.text, erneut = it.ohneAntwort) } }
        },
    )
}

/** Ohne Sitzung, damit die Screenshot-Tests ihn zeichnen koennen. */
@Composable
fun AnmeldenInhalt(
    email: TextFieldState,
    passwort: TextFieldState,
    vorgang: Knopfvorgang,
    /** Der Mitgliedsantrag im Web; ohne Adresse (lokal) bleibt die Zeile weg. */
    antrag: String?,
    beimVergessen: () -> Unit,
    beimAnmelden: () -> Unit,
) {
    // Wer waehrend des Anmeldens weggescrollt hat, liest den Fehler unten auf der Seite.
    val meldungen = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(vorgang.stand) { if (vorgang.stand !is Knopfstand.Gescheitert) meldungen.currentSnackbarData?.dismiss() }
    AnmeldeSeite(
        titel = "Willkommen zurück auf dem Platz.",
        unterzeile = "Melde dich mit deiner Vereins-E-Mail an.",
        anmeldungLaeuft = vorgang.gesperrt,
        meldungen = meldungen,
    ) {
        AnmeldeFeld(
            beschriftung = "E-Mail",
            zustand = email,
            inhaltsTyp = ContentType.Username + ContentType.EmailAddress,
            tastatur = KeyboardType.Email,
        )
        AnmeldeFeld(
            beschriftung = "Passwort",
            zustand = passwort,
            inhaltsTyp = ContentType.Password,
            passwort = true,
            absenden = ImeAction.Go,
            beimAbsenden = beimAnmelden,
        )

        Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            LeiserVerweis("Passwort vergessen?", aktion = beimVergessen)
            // Der Grund verraet bewusst nicht, ob die Adresse existiert.
            KnopfGruppe(vorgang, beiVerdeckt = { scope.launch { meldungen.showSnackbar(RueckmeldungVisuals(it, ok = false)) } }) { bild ->
                GrossKnopf("Anmelden", bild = bild, aktion = beimAnmelden)
            }
            if (antrag != null) AnmeldeFusszeile("Noch kein Mitglied?", "Antrag stellen", antrag, Modifier.padding(top = 40.dp))
        }
    }
}
