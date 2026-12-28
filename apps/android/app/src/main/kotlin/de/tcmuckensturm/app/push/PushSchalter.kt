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
import de.tcmuckensturm.app.daten.Pushdaten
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
    var meldung by remember { mutableStateOf<String?>(null) }

    val schalten: (Boolean) -> Unit = { ziel ->
        laeuft = true
        // Ausschalten laeuft auch ohne die Seite zu Ende. Einschalten endet mit ihr, sonst traefe es noch das naechste Konto.
        (if (ziel) scope else TcmApp.aus(context).appScope).launch {
            val r = if (ziel) zentrale.anmelden(konto) else zentrale.abmelden(konto)
            laeuft = false
            meldung = r.meldung.ifEmpty { null }
            if (r.ok) an = ziel
        }
    }
    val erlaubnis = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ja ->
        if (ja) {
            schalten(true)
        } else {
            laeuft = false
            meldung = PushZentrale.OHNE_ERLAUBNIS
        }
    }

    // Auch nach dem Umschalten: Ob es ohne Antwort geklappt hat, weiss nur der Server. Umschalten bricht die Frage ab.
    LaunchedEffect(zentrale, laeuft) {
        val stand = if (laeuft) an else zentrale.istAngemeldet(konto, sonst = an)
        // Hat es doch geklappt, gilt auch die Meldung vom Fehlschlag nicht mehr.
        if (stand != an) meldung = null
        an = stand
    }

    PushSchalterAnsicht(
        an = an,
        laeuft = laeuft,
        meldung = meldung ?: PushZentrale.NICHT_EINGERICHTET.takeUnless { zentrale.verfuegbar },
        gesperrt = !zentrale.verfuegbar,
        symbol = symbol,
        beschreibung = beschreibung,
    ) { ziel ->
        if (!laeuft) {
            meldung = null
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
