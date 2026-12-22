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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.start.LocalSitzung
import kotlinx.coroutines.launch

@Composable
fun AnmeldenBildschirm() {
    val sitzung = LocalSitzung.current
    val scope = rememberCoroutineScope()
    val email = rememberTextFieldState()
    val passwort = rememberTextFieldState()
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    var laeuft by remember { mutableStateOf(false) }
    var vergessenOffen by rememberSaveable { mutableStateOf(false) }

    if (vergessenOffen) {
        BackHandler { vergessenOffen = false }
        PasswortVergessenBildschirm(zurueck = { vergessenOffen = false })
        return
    }

    AnmeldenInhalt(
        email = email,
        passwort = passwort,
        fehler = fehler,
        laeuft = laeuft,
        antrag = sitzung.umgebung.webLink("/antrag"),
        beimVergessen = { vergessenOffen = true },
        beimAnmelden = {
            if (!laeuft) {
                fehler = null
                laeuft = true
                scope.launch {
                    fehler = sitzung.anmelden(email.text.toString(), passwort.text.toString())
                    if (fehler != null) laeuft = false
                }
            }
        },
    )
}

/** Ohne Sitzung, damit die Screenshot-Tests ihn zeichnen koennen. */
@Composable
fun AnmeldenInhalt(
    email: TextFieldState,
    passwort: TextFieldState,
    fehler: String?,
    laeuft: Boolean,
    /** Der Mitgliedsantrag im Web; ohne Adresse (lokal) bleibt die Zeile weg. */
    antrag: String?,
    beimVergessen: () -> Unit,
    beimAnmelden: () -> Unit,
) {
    AnmeldeSeite(
        titel = "Willkommen zurück auf dem Platz.",
        unterzeile = "Melde dich mit deiner Vereins-E-Mail an.",
        anmeldungLaeuft = laeuft,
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
        // Die Meldung verraet bewusst nicht, ob die Adresse existiert.
        if (fehler != null) AnmeldeHinweis(fehler)

        Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            LeiserVerweis("Passwort vergessen?", aktion = beimVergessen)
            GrossKnopf("Anmelden", laeuft = laeuft, aktion = beimAnmelden)
            if (antrag != null) AnmeldeFusszeile("Noch kein Mitglied?", "Antrag stellen", antrag, Modifier.padding(top = 40.dp))
        }
    }
}
