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
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.rememberKnopfvorgang
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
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
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.PasswortRegeln
import de.tcmuckensturm.app.start.PasswortTexte
import kotlinx.coroutines.flow.drop

@Composable
fun PasswortVergessenBildschirm(zurueck: () -> Unit) {
    val sitzung = LocalSitzung.current
    val email = rememberTextFieldState()
    // Wohin der Link geht. Das Feld kann schon etwas anderes sagen, wenn die Antwort kommt.
    var adresse by rememberSaveable { mutableStateOf("") }
    // Gespeichert, denn zum Lesen der E-Mail wechselt man die App.
    var unterwegs by rememberSaveable { mutableStateOf(false) }
    var feldfehler by rememberSaveable { mutableStateOf<String?>(null) }
    val vorgang = rememberKnopfvorgang(beiErfolg = { unterwegs = true })

    // Wer weitertippt, korrigiert gerade. drop(1): nach dem Drehen bleibt der Fehler stehen.
    LaunchedEffect(vorgang) {
        snapshotFlow { email.text.toString() }.drop(1).collect {
            feldfehler = null
            vorgang.fehlerVerwerfen()
        }
    }

    PasswortVergessenInhalt(
        email = email,
        gesendetAn = adresse.takeIf { unterwegs },
        feldfehler = feldfehler,
        vorgang = vorgang,
        zurueck = zurueck,
        nochmal = {
            unterwegs = false
            vorgang.freigeben()
        },
        absenden = {
            if (!vorgang.gesperrt) {
                val eingabe = email.text.toString().trim()
                feldfehler = PasswortRegeln.adressePruefen(eingabe)
                if (feldfehler != null) {
                    vorgang.fehlerVerwerfen()
                } else {
                    adresse = eingabe
                    vorgang.starten {
                        sitzung.passwortLinkAnfordern(eingabe)?.let { Knopffehler(if (it.ohneAntwort) PasswortTexte.LINK_OFFEN else it.text) }
                    }
                }
            }
        },
    )
}

@Composable
fun PasswortVergessenInhalt(
    email: TextFieldState,
    /** Nach dem Absenden die Adresse, sonst null. */
    gesendetAn: String?,
    /** Was an der Adresse nicht stimmt; steht am Feld. */
    feldfehler: String?,
    vorgang: Knopfvorgang,
    zurueck: () -> Unit,
    absenden: () -> Unit,
    nochmal: () -> Unit = {},
) {
    val f = TcmTheme.farben
    if (gesendetAn != null) {
        // Dieselbe Seite, ob es die Adresse gibt oder nicht.
        MittelSeite(
            titel = PasswortTexte.POSTFACH_TITEL,
            text = buildAnnotatedString {
                append("Wenn es zu ")
                withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = f.ink)) { append(gesendetAn) }
                append(" ein Konto gibt, ist die E-Mail unterwegs. ${PasswortTexte.SPAM}")
            },
            zurueck = zurueck,
            bild = { MittelBild.Postfach() },
        ) {
            GrossKnopf("Zurück zur Anmeldung", aktion = zurueck)
            LeiserVerweis("Noch einmal", aktion = nochmal)
        }
        return
    }
    val meldungen = remember { SnackbarHostState() }
    AnmeldeSeite(
        titel = PasswortTexte.VERGESSEN_TITEL,
        unterzeile = PasswortTexte.VERGESSEN_UNTERZEILE,
        stil = AnmeldeStil.LINKS,
        zurueck = zurueck,
        fuss = { KnopfGruppe(vorgang, inLeiste = true, meldungen = meldungen) { GrossKnopf("Link anfordern", bild = it, aktion = absenden) } },
        meldungen = meldungen,
    ) {
        AnmeldeFeld(
            beschriftung = "E-Mail",
            zustand = email,
            inhaltsTyp = ContentType.EmailAddress,
            tastatur = KeyboardType.Email,
            absenden = ImeAction.Send,
            beimAbsenden = absenden,
        )
        if (feldfehler != null) AnmeldeHinweis(feldfehler)
    }
}
