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
import de.tcmuckensturm.app.bildschirme.rememberKnopfvorgang
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.StartZiel
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first

@Composable
fun AnmeldenBildschirm() {
    val sitzung = LocalSitzung.current
    val email = rememberTextFieldState()
    val passwort = rememberTextFieldState()
    val vorgang = rememberKnopfvorgang()
    var vergessenOffen by rememberSaveable { mutableStateOf(false) }

    // Nach dem Erfolg bleibt der Knopf gesperrt, bis die Weiche wechselt. Frei wird er, wenn es doch bei der Anmeldung
    // bleibt: von "Kein Zugang" sofort zurueck, oder eine verspaetete Abmeldung hat die Sitzung gleich wieder beendet.
    LaunchedEffect(vorgang, vorgang.stand) {
        if (vorgang.stand == Knopfstand.Erfolg) {
            sitzung.anmeldungBereit.first { it }
            vorgang.freigeben()
        }
    }

    // Die Weiche blendet ueber, der Knopf ist dabei noch zu sehen.
    LaunchedEffect(vorgang) { sitzung.ziel.collect { vorgang.seiteGeht = it != StartZiel.Anmelden } }

    // Wer weitertippt, korrigiert gerade. drop(1): nach dem Drehen bleibt der Fehler stehen.
    LaunchedEffect(vorgang) {
        snapshotFlow { email.text.toString() to passwort.text.toString() }.drop(1).collect { vorgang.fehlerVerwerfen() }
    }

    if (vergessenOffen) {
        val zurueck = {
            // Lief die Anmeldung noch und ist inzwischen gescheitert: Der Fehler gehoert zu einer verlassenen Seite.
            vorgang.fehlerVerwerfen()
            vergessenOffen = false
        }
        BackHandler(onBack = zurueck)
        PasswortVergessenBildschirm(zurueck)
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
    val meldungen = remember { SnackbarHostState() }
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
            KnopfGruppe(vorgang, meldungen = meldungen) { GrossKnopf("Anmelden", bild = it, aktion = beimAnmelden) }
            if (antrag != null) AnmeldeFusszeile("Noch kein Mitglied?", "Antrag stellen", antrag, Modifier.padding(top = 40.dp))
        }
    }
}
