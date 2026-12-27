/*
 * Zeigt den Bildschirm, den die Weiche gewaehlt hat
 *
 * Wie StartAnsicht in App/TCMuckensturmApp.swift der iOS-App. Ein offener
 * Link aus der E-Mail geht vor, bis das Passwort steht. Die Sitzung steht den
 * Bildschirmen ueber LocalSitzung zur Verfuegung.
 */

package de.tcmuckensturm.app.start

import de.tcmuckensturm.app.bildschirme.anmeldung.Rechtliches
import de.tcmuckensturm.app.bildschirme.anmeldung.LocalRechtliches
import de.tcmuckensturm.app.bildschirme.VereinsLogo
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import de.tcmuckensturm.app.bildschirme.Entwurf
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.anmeldung.AnmeldenBildschirm
import de.tcmuckensturm.app.bildschirme.anmeldung.PasswortSetzenBildschirm
import de.tcmuckensturm.app.bildschirme.keinzugang.KeinZugangBildschirm
import de.tcmuckensturm.app.bildschirme.konto.MeldungZeigen
import de.tcmuckensturm.app.bildschirme.onboarding.OnboardingBildschirm
import de.tcmuckensturm.app.navigation.HauptTabs
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.theme.ErscheinungsbildSpeicher
import de.tcmuckensturm.app.theme.TcmSchrift
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.app.ui.tokens.Abstand
import de.tcmuckensturm.app.ui.tokens.Schrift

/** Die Sitzung fuer alle Bildschirme unter der Weiche. */
val LocalSitzung = staticCompositionLocalOf<Sitzung> { error("Keine Sitzung - nur unter StartAnsicht verfuegbar") }

@Composable
fun StartAnsicht(sitzung: Sitzung) {
    val context = LocalContext.current
    val speicher = remember { ErscheinungsbildSpeicher.fuer(context) }
    val erscheinungsbild by speicher.wahl.collectAsStateWithLifecycle(Erscheinungsbild.SYSTEM)
    val ziel by sitzung.ziel.collectAsStateWithLifecycle()
    val passwort by sitzung.passwort.collectAsState()
    val linkRunde by sitzung.linkRunde.collectAsState()
    val meldung by sitzung.meldung.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }

    val rechtliches = remember(sitzung) {
        val datenschutz = sitzung.umgebung.webLink("/datenschutz")
        val impressum = sitzung.umgebung.webLink("/impressum")
        if (datenschutz != null && impressum != null) Rechtliches(datenschutz, impressum) else null
    }

    CompositionLocalProvider(LocalSitzung provides sitzung, LocalRechtliches provides rechtliches) {
        TcmTheme(dunkel = erscheinungsbild.dunkel(isSystemInDarkTheme())) {
            val offen = passwort
            if (offen != null) {
                // Ein neuer Link beginnt von vorn, ohne Eingaben und Antworten des alten.
                key(linkRunde) { PasswortSetzenBildschirm(offen) }
            } else {
                Crossfade(targetState = ziel, label = "Weiche") { aktuell ->
                    when (aktuell) {
                        // Derselbe Grund wie beim Start (Theme.TCM), damit nichts aufblitzt.
                        StartZiel.Laden -> Box(
                            Modifier.fillMaxSize().background(TcmTheme.farben.bg),
                            contentAlignment = Alignment.Center,
                        ) {
                            // Wie in iOS: der Ball aus dem Logo hüpft.
                            VereinsLogo(laden = true)
                        }
                        StartZiel.Anmelden -> AnmeldenBildschirm()
                        is StartZiel.KeinZugang -> KeinZugangBildschirm(aktuell.grund)
                        StartZiel.Onboarding -> ImKonto("onboarding", sitzung.konto) { OnboardingBildschirm() }
                        StartZiel.Tabs -> ImKonto("tabs", sitzung.konto) { HauptTabs() }
                    }
                }
            }
            // Was gerade noch dasteht, gehoert nicht ueber einen neuen Link.
            LaunchedEffect(linkRunde, offen != null) { if (offen != null) snackbar.currentSnackbarData?.dismiss() }
            // Ueber den Tabs, damit es auf jeder Seite passt, auf der es nach dem Passwort weitergeht.
            Box(Modifier.fillMaxSize().navigationBarsPadding().padding(bottom = 72.dp), contentAlignment = Alignment.BottomCenter) {
                MeldungZeigen(meldung, aktiv = true, snackbar = snackbar, gemeldet = sitzung::gemeldet)
                SnackbarHost(snackbar, Modifier.padding(Entwurf.rand)) { RueckmeldungAusSnackbar(it) }
            }
        }
    }
}

/** Statt eines Absturzes: welcher Wert fehlt und wie man ihn setzt. */
@Composable
fun KonfigurationFehlt(fehler: Throwable?) {
    val beschreibung = when (fehler) {
        is Umgebung.Fehler.Fehlt -> "In der Build-Konfiguration fehlt ${fehler.schluessel}."
        is Umgebung.Fehler.Ungueltig -> "${fehler.schluessel} in der Build-Konfiguration ist keine gültige Adresse."
        else -> "Die Umgebung ließ sich nicht lesen."
    }
    Column(
        Modifier
            .fillMaxSize()
            .background(TcmTheme.farben.bg)
            .safeDrawingPadding()
            .padding(Abstand.rand),
        verticalArrangement = Arrangement.spacedBy(Abstand.m, Alignment.CenterVertically),
    ) {
        Text("Konfiguration fehlt", style = TcmSchrift.display(Schrift.gewichtFett, 26.sp), color = TcmTheme.farben.ink)
        Text(beschreibung, style = TcmSchrift.text(Schrift.gewichtNormal, 16.sp), color = TcmTheme.farben.ink)
        Text(
            "Für „lokal“: apps/android/lokal.properties aus lokal.properties.example anlegen und neu bauen (siehe apps/android/README.md).",
            style = TcmSchrift.text(Schrift.gewichtNormal, 14.sp),
            color = TcmTheme.farben.ink2,
        )
    }
}
