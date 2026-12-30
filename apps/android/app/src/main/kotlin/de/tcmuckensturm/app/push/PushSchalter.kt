/*
 * Der Schalter "Mitteilungen aufs Handy" (PushZeile in konto.tsx,
 * SchrittEinstellungen in onboarding.tsx, App/PushSchalter.swift in iOS)
 *
 * Das ist zugleich der Widerruf: ein zusaetzliches Ja/Nein in der Datenbank
 * waere eine Attrappe, denn abgeschaltet wird ohnehin ueber das Geraet oder
 * hier. Ein Fehlschlag steht als Satz darunter und haelt nichts anderes auf.
 * Erst hier fragt Android (ab 13) nach der Erlaubnis POST_NOTIFICATIONS.
 */

package de.tcmuckensturm.app.push

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import de.tcmuckensturm.app.TcmApp
import de.tcmuckensturm.app.bildschirme.SchalterZeile
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Pushdaten
import de.tcmuckensturm.app.daten.sitzungAbwarten
import de.tcmuckensturm.app.start.LocalSitzung
import kotlinx.coroutines.launch

const val PUSH_TITEL = "Mitteilungen aufs Handy"

/**
 * Mit Sitzung und PushZentrale. `symbol`: im Konto mit Symbol links, die
 * Meldung darunter; im Onboarding ohne, mit Erklaerung unter dem Titel.
 */
@Composable
fun PushSchalter(symbol: Boolean = false, beschreibung: String? = null, zentrale: PushZentrale = TcmApp.aus(LocalContext.current).push) {
    val context = LocalContext.current
    val sitzung = LocalSitzung.current
    val konto = remember(sitzung) { Pushdaten(sitzung.client) }
    val scope = rememberCoroutineScope()
    var an by remember { mutableStateOf(false) }
    var laeuft by remember { mutableStateOf(false) }
    var ergebnis by remember { mutableStateOf<Ergebnis?>(null) }

    /** Die offene Frage nach dem Stand beim Server, zuerst die beim Oeffnen; null, wenn wir ihn kennen. */
    var frage by remember { mutableStateOf<Any?>(Unit) }

    val schalten: (Boolean) -> Unit = { ziel ->
        laeuft = true
        // Was noch vom Oeffnen unterwegs ist, meint womoeglich schon die neue Marke, die der Server gleich ablehnt.
        if (frage != null) frage = Any()
        // Ausschalten laeuft auch ohne die Seite zu Ende. Einschalten endet mit ihr, sonst traefe es noch das naechste Konto.
        (if (ziel) scope else TcmApp.aus(context).appScope).launch {
            try {
                val r = if (ziel) zentrale.anmelden(konto) else zentrale.abmelden(konto)
                ergebnis = r
                if (r.ok) {
                    an = ziel
                    frage = null
                } else if (r.ohneAntwort) {
                    // Ob es doch geklappt hat, weiss nur der Server. Eine Absage dagegen aendert nichts.
                    frage = Any()
                }
            } finally {
                laeuft = false
            }
        }
    }
    val erlaubnis = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ja ->
        if (ja) {
            schalten(true)
        } else {
            laeuft = false
            ergebnis = Ergebnis.fehler(PushZentrale.OHNE_ERLAUBNIS)
        }
    }

    // Nie waehrend des Umschaltens: Da ist die neue Marke schon gemerkt, aber noch nicht angemeldet.
    LaunchedEffect(zentrale, frage, laeuft) {
        val meine = frage
        if (meine == null || laeuft) return@LaunchedEffect
        sitzung.client.sitzungAbwarten()
        val stand = zentrale.istAngemeldet(konto, sonst = an)
        if (meine != frage) return@LaunchedEffect
        // Hat es doch geklappt, gilt auch die Meldung ueber die fehlende Antwort nicht mehr.
        if (stand != an && ergebnis?.ohneAntwort == true) ergebnis = null
        an = stand
        frage = null
    }

    PushSchalterAnsicht(
        an = an,
        laeuft = laeuft,
        meldung = ergebnis?.meldung?.ifEmpty { null } ?: PushZentrale.NICHT_EINGERICHTET.takeUnless { zentrale.verfuegbar },
        gesperrt = !zentrale.verfuegbar,
        symbol = symbol,
        beschreibung = beschreibung,
    ) { ziel ->
        if (!laeuft) {
            ergebnis = null
            val fragen = ziel && Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            if (fragen) {
                laeuft = true
                erlaubnis.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                schalten(ziel)
            }
        }
    }
}

/** Ohne Sitzung und Geraet - so zeichnen ihn auch die Screenshot-Tests. */
@Composable
fun PushSchalterAnsicht(
    an: Boolean,
    laeuft: Boolean = false,
    meldung: String? = null,
    gesperrt: Boolean = false,
    symbol: Boolean = false,
    beschreibung: String? = null,
    umschalten: (Boolean) -> Unit = {},
) {
    // Eine Schalterzeile wie ueberall; in der Liste der Einstellungen mit blauer Kachel.
    SchalterZeile(
        PUSH_TITEL,
        an,
        umschalten,
        erste = true,
        beschreibung = if (symbol) meldung else meldung ?: beschreibung,
        gesperrt = gesperrt,
        laeuft = laeuft,
        symbol = if (symbol) Icons.Outlined.Notifications else null,
    )
}
