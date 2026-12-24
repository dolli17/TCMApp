/*
 * Passwort vergessen
 *
 * Wie apps/mobile/app/passwort-vergessen.tsx und
 * PasswortVergessenBildschirm.swift der iOS-App. Fordert den Link an; er
 * fuehrt auf <SITE_URL>/passwort-setzen (App Link) und oeffnet die App, sonst
 * das Web. Lokal ohne Web nimmt er das eigene Schema (Umgebung).
 */

package de.tcmuckensturm.app.bildschirme.anmeldung

import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

@Composable
fun PasswortVergessenBildschirm(zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val scope = rememberCoroutineScope()
    val email = rememberTextFieldState()
    var meldung by rememberSaveable { mutableStateOf<String?>(null) }
    var fehler by rememberSaveable { mutableStateOf<String?>(null) }
    var laeuft by rememberSaveable { mutableStateOf(false) }

    // Wer weitertippt, korrigiert gerade. drop(1): nach dem Drehen bleibt der Fehler stehen.
    LaunchedEffect(email) {
        snapshotFlow { email.text.toString() }.drop(1).collect { fehler = null }
    }

    PasswortVergessenInhalt(
        email = email,
        meldung = meldung,
        fehler = fehler,
        laeuft = laeuft,
        zurueck = zurueck,
        nochmal = { meldung = null },
        absenden = {
            if (!laeuft) {
                meldung = null
                fehler = PasswortRegeln.adressePruefen(email.text.toString())
                if (fehler == null) {
                    laeuft = true
                    scope.launch {
                        val stoerung = sitzung.passwortLinkAnfordern(email.text.toString())
                        laeuft = false
                        if (stoerung != null) fehler = stoerung else meldung = PasswortTexte.UNTERWEGS
                    }
                }
            }
        },
    )
}

@Composable
fun PasswortVergessenInhalt(
    email: TextFieldState,
    meldung: String?,
    fehler: String?,
    laeuft: Boolean,
    zurueck: () -> Unit,
    absenden: () -> Unit,
    nochmal: () -> Unit = {},
) {
    val f = TcmTheme.farben
    if (meldung != null) {
        // Dieselbe Seite, ob es die Adresse gibt oder nicht.
        val adresse = email.text.toString().trim()
        MittelSeite(
            titel = PasswortTexte.POSTFACH_TITEL,
            text = buildAnnotatedString {
                if (adresse.isEmpty()) {
                    append("${PasswortTexte.UNTERWEGS} ${PasswortTexte.SPAM}")
                } else {
                    append("Wenn es zu ")
                    withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = f.ink)) { append(adresse) }
                    append(" ein Konto gibt, ist die E-Mail unterwegs. ${PasswortTexte.SPAM}")
                }
            },
            zurueck = zurueck,
            bild = { MittelBild.Postfach() },
        ) {
            GrossKnopf("Zurück zur Anmeldung", aktion = zurueck)
            LeiserVerweis("Noch einmal", aktion = nochmal)
        }
        return
    }
    AnmeldeSeite(
        titel = PasswortTexte.VERGESSEN_TITEL,
        unterzeile = PasswortTexte.VERGESSEN_UNTERZEILE,
        stil = AnmeldeStil.LINKS,
        zurueck = zurueck,
        fuss = { GrossKnopf("Link anfordern", laeuft = laeuft, aktion = absenden) },
    ) {
        AnmeldeFeld(
            beschriftung = "E-Mail",
            zustand = email,
            inhaltsTyp = ContentType.EmailAddress,
            tastatur = KeyboardType.Email,
            absenden = ImeAction.Send,
            beimAbsenden = absenden,
            etikett = true,
        )
        if (fehler != null) AnmeldeHinweis(fehler)
    }
}
