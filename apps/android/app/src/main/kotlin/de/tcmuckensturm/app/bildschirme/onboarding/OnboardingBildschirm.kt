/*
 * Onboarding nach dem ersten Login (apps/mobile/app/onboarding.tsx,
 * Bildschirme/Onboarding/OnboardingBildschirm.swift der iOS-App)
 *
 * Derselbe Assistent wie im Web, in der Expo-App und in iOS: Reihenfolge,
 * Titel und welche Schritte Pflicht sind, kommen aus kern/Onboarding.kt
 * (onboardingSchritte), was erledigt ist, aus mein_onboarding(). Gespeichert
 * wird je Schritt ueber die Onboarding-RPCs (daten/Onboardingdaten.kt); die
 * Datenbank prueft alles noch einmal selbst.
 *
 * Nach dem letzten Schritt vor den freiwilligen ruft der Assistent
 * onboarding_abschliessen() - dann ist das Konto freigeschaltet. Einwilligungen, Tennis und Benachrichtigungen
 * folgen danach, lassen sich ueberspringen und bleiben im Konto erreichbar.
 * Fertig (oder kein Mitglied, etwa der Kiosk) geht es ueber
 * Sitzung.onboardingVerlassen() in die Tabs.
 *
 * Erreichbar bleiben waehrenddessen nur Abmelden, Datenschutz und Impressum
 * und die Rechtstexte selbst - alles uebrige sperren Weiche und Datenbank.
 * Die Zurueck-Geste geht einen Schritt zurueck, solange es einen gibt.
 *
 * Der Stand lebt im OnboardingModell (ViewModel), damit er eine neu
 * gebaute Activity (etwa nach dem Wechsel auf dunkles System) uebersteht.
 */

package de.tcmuckensturm.app.bildschirme.onboarding

import de.tcmuckensturm.app.bildschirme.anmeldung.MittelSeite
import de.tcmuckensturm.app.bildschirme.anmeldung.MittelBild
import de.tcmuckensturm.app.bildschirme.anmeldung.LeiserVerweis
import de.tcmuckensturm.app.bildschirme.schalterFarben
import de.tcmuckensturm.app.bildschirme.ZeilenPfeil
import de.tcmuckensturm.app.bildschirme.Symbol
import de.tcmuckensturm.app.bildschirme.RunderKnopf
import de.tcmuckensturm.app.bildschirme.Karte
import de.tcmuckensturm.app.bildschirme.GrossKnopf
import de.tcmuckensturm.app.bildschirme.FehlerKarte
import de.tcmuckensturm.app.bildschirme.Entwurf
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.draw.clip
import androidx.compose.material3.Switch
import androidx.compose.material3.Icon
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.border
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Hinweis
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.Kicker
import de.tcmuckensturm.app.daten.Abschluss
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Onboardingdaten
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.Sitzung
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.Onboarding
import de.tcmuckensturm.kern.OnboardingSchrittKey
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

// ---- Was die Schritte brauchen ----------------------------------------------

/** Alles, was der Assistent liest und schreibt; im Test ohne Netz ersetzbar (wie KontoAktionen). */
interface OnboardingAktionen {
    /** Wirft eine Meldung; null ohne Mitglied. */
    suspend fun laden(): OnboardingZustand?
    suspend fun schliesseAb(): Abschluss
    suspend fun speichereStammdaten(werte: Map<String, String>): Ergebnis
    suspend fun akzeptiereDokumente(codes: List<String>): Ergebnis
    suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String): Ergebnis
    suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean): Ergebnis
    suspend fun speichereTennis(lk: String, nuligaId: String): Ergebnis
    suspend fun setzeMerkmal(code: String, option: String): Ergebnis
    suspend fun entferneMerkmal(code: String): Ergebnis

    /** null bei Erfolg, sonst der Text fuer die Anzeige. */
    suspend fun passwortSpeichern(neu: String): String?
}

/** Im Betrieb: Onboardingdaten, Merkmale ueber Kontodaten, das Passwort ueber die Sitzung. */
class SitzungsOnboarding(private val sitzung: Sitzung) : OnboardingAktionen {
    private val daten = Onboardingdaten(sitzung.client, sitzung.handeln)
    private val konto = Kontodaten(sitzung.client, sitzung.handeln)

    override suspend fun laden() = daten.laden()
    override suspend fun schliesseAb() = daten.schliesseAb()
    override suspend fun speichereStammdaten(werte: Map<String, String>) = daten.speichereStammdaten(werte)
    override suspend fun akzeptiereDokumente(codes: List<String>) = daten.akzeptiereDokumente(codes)
    override suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String) =
        daten.speichereNotfallkontakt(name, telefon, beziehung)
    override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) =
        daten.erteileMandat(iban, kontoinhaber, bestaetigt)
    override suspend fun speichereTennis(lk: String, nuligaId: String) = daten.speichereTennis(lk, nuligaId)
    override suspend fun setzeMerkmal(code: String, option: String) = konto.setzeMerkmal(code, option = option)
    override suspend fun entferneMerkmal(code: String) = konto.entferneMerkmal(code)
    override suspend fun passwortSpeichern(neu: String) = sitzung.passwortSpeichern(neu)
}

// ---- Stand und Ablauf -------------------------------------------------------

sealed interface OnboardingLaden {
    data object Laeuft : OnboardingLaden
    data class Fehler(val text: String) : OnboardingLaden
    data class Da(val zustand: OnboardingZustand) : OnboardingLaden
}

data class OnboardingStand(
    val laden: OnboardingLaden = OnboardingLaden.Laeuft,
    /** Der gewaehlte Schritt; null heisst: der erste offene Pflichtschritt. */
    val schritt: OnboardingSchrittKey? = null,
    /** In dieser Sitzung freigeschaltet: die freiwilligen Schritte folgen noch, obwohl abgeschlossen_am schon gesetzt ist. */
    val freigeschaltet: Boolean = false,
    val hinweis: Ergebnis? = null,
    /** Gerade freigeschaltet: die Seite "freigeschaltet" mit den freiwilligen Schritten. */
    val feiern: Boolean = false,
    /** "Noch einmal prüfen" laeuft (TCM-111). */
    val prueft: Boolean = false,
    /** Geprueft, und das Elternteil ist noch nicht fertig: Onboarding.ELTERNTEIL_NOCH_OFFEN. */
    val nochOffen: Boolean = false,
)

class OnboardingModell(
    private val aktionen: OnboardingAktionen,
    /** Fertig oder kein Mitglied: Sitzung.onboardingVerlassen(). */
    private val verlassen: () -> Unit,
) : ViewModel() {
    private val _stand = MutableStateFlow(OnboardingStand())
    val stand: StateFlow<OnboardingStand> = _stand.asStateFlow()
    private var gestartet = false

    /** Beim ersten Erscheinen; eine neu gebaute Activity laedt nicht noch einmal. */
    fun starten() {
        if (gestartet) return
        gestartet = true
        erstesLaden()
    }

    fun erstesLaden() {
        _stand.update { it.copy(laden = OnboardingLaden.Laeuft) }
        viewModelScope.launch {
            try {
                val zustand = aktionen.laden()
                // Kein Mitglied (etwa der Kiosk) oder schon fertig: in die Tabs.
                if (zustand == null || (zustand.abgeschlossenAm != null && !_stand.value.freigeschaltet)) {
                    verlassen()
                } else {
                    _stand.update { it.copy(laden = OnboardingLaden.Da(zustand)) }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _stand.update { it.copy(laden = OnboardingLaden.Fehler(Meldung.aus(e).text)) }
            }
        }
    }

    /** Weg von der Seite "freigeschaltet": zum naechsten Schritt oder zum angetippten. */
    fun gefeiert(zu: OnboardingSchrittKey? = null) {
        _stand.update { it.copy(feiern = false, schritt = zu ?: it.schritt) }
    }

    fun zurueck(zu: OnboardingSchrittKey) {
        _stand.update { it.copy(schritt = zu, hinweis = null) }
    }

    /**
     * Nach dem Speichern eines Schritts: neu laden, beim Verlassen des Mandats
     * freischalten, dann zum naechsten Schritt. Der Zustand wird neu gelesen,
     * weil sich mit dem Geburtsdatum die Schritte aendern koennen. Laeuft im
     * Modell weiter, auch wenn der Schritt, der es ausloeste, schon weg ist.
     */
    suspend fun weiter(von: OnboardingSchrittKey): Ergebnis = viewModelScope.async { weiterIntern(von) }.await()

    private suspend fun weiterIntern(aktuell: OnboardingSchrittKey): Ergebnis {
        val neu = try {
            aktionen.laden()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return Ergebnis.fehler(Meldung.aus(e).text)
        }
        if (neu == null) {
            verlassen()
            return Ergebnis.erfolg("")
        }
        _stand.update { it.copy(laden = OnboardingLaden.Da(neu), hinweis = null) }

        val liste = neu.schritte
        val hier = liste.indexOfFirst { it.key == aktuell }.coerceAtLeast(0)
        val grenze = OnboardingLogik.letzterVorAbschluss(liste)

        if (!_stand.value.freigeschaltet && hier >= grenze) {
            val abschluss = aktionen.schliesseAb()
            if (!abschluss.ergebnis.ok) {
                // Die Datenbank nennt, was fehlt; der Assistent springt zum ersten offenen Pflichtschritt.
                val ziel = neu.naechsterPflichtschritt ?: return abschluss.ergebnis
                _stand.update { it.copy(schritt = ziel, hinweis = abschluss.ergebnis) }
                return Ergebnis.erfolg("")
            }
            _stand.update { it.copy(freigeschaltet = true, feiern = hier + 1 < liste.size) }
        }

        if (hier + 1 >= liste.size) {
            verlassen()
            return Ergebnis.erfolg("")
        }
        _stand.update { it.copy(schritt = liste[hier + 1].key) }
        return Ergebnis.erfolg("")
    }

    /**
     * "Noch einmal prüfen" (TCM-111): Hat das Elternteil das Konto des Kindes
     * eingerichtet, geht es in die App; sonst bleibt der Hinweis mit dem Satz,
     * dass es noch nicht eingerichtet ist.
     */
    fun pruefen() {
        if (_stand.value.prueft) return
        _stand.update { it.copy(prueft = true, nochOffen = false, hinweis = null) }
        viewModelScope.launch {
            try {
                val zustand = aktionen.laden()
                if (zustand == null || zustand.abgeschlossenAm != null) {
                    _stand.update { it.copy(prueft = false) }
                    verlassen()
                } else {
                    _stand.update {
                        it.copy(laden = OnboardingLaden.Da(zustand), prueft = false, nochOffen = zustand.wartetAufElternteil)
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _stand.update { it.copy(prueft = false, hinweis = Ergebnis.fehler(Meldung.aus(e).text)) }
            }
        }
    }

    /** Der Umschalter hat gewechselt: das Onboarding der anderen Person von vorn. */
    fun personGewechselt() {
        _stand.update { OnboardingStand() }
        erstesLaden()
    }
}

/** Was jeder Schritt braucht (SchrittEigenschaften in onboarding.tsx). */
class OnboardingKontext(
    val zustand: OnboardingZustand,
    val aktionen: OnboardingAktionen,
    val weiter: suspend () -> Ergebnis,
    val zurueck: (() -> Unit)?,
    val ueberspringen: (suspend () -> Ergebnis)?,
    val letzter: Boolean,
    /** "/satzung" -> Adresse im Web; ohne Basisadresse (lokal) null. */
    val webLink: (String) -> String?,
    /** "Mitteilungen aufs Handy" mit Erklaerung; in den Screenshot-Tests ohne Geraet. */
    val pushSchalter: @Composable (beschreibung: String) -> Unit,
)

// ---- Bildschirm -------------------------------------------------------------

@Composable
fun OnboardingBildschirm() {
    val sitzung = LocalSitzung.current
    val scope = rememberCoroutineScope()
    val aktionen = remember(sitzung) { SitzungsOnboarding(sitzung) }
    val modell = viewModel { OnboardingModell(aktionen) { sitzung.onboardingVerlassen() } }
    val stand by modell.stand.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) { modell.starten() }
    LaunchedEffect(sitzung) { sitzung.handeln.wechsel.collect { modell.personGewechselt() } }

    OnboardingAnsicht(
        stand = stand,
        aktionen = aktionen,
        weiter = modell::weiter,
        zurueck = modell::zurueck,
        erneut = modell::erstesLaden,
        webLink = sitzung.umgebung::webLink,
        // Sitzung.abmelden meldet vorher das Geraet fuer Push ab - wie im Konto.
        abmelden = { scope.launch { sitzung.abmelden() } },
        pushSchalter = { PushSchalter(symbol = true, beschreibung = it) },
        gefeiert = modell::gefeiert,
        verlassen = sitzung::onboardingVerlassen,
        pruefen = modell::pruefen,
    )
}

/** Der Assistent ohne Sitzung und Netz - so zeichnen ihn auch die Screenshot-Tests. */
@Composable
fun OnboardingAnsicht(
    stand: OnboardingStand,
    aktionen: OnboardingAktionen,
    weiter: suspend (OnboardingSchrittKey) -> Ergebnis,
    zurueck: (OnboardingSchrittKey) -> Unit,
    erneut: () -> Unit,
    webLink: (String) -> String?,
    abmelden: () -> Unit,
    pushSchalter: @Composable (String) -> Unit,
    /** Weg von der Seite "freigeschaltet"; null heisst: der naechste Schritt. */
    gefeiert: (OnboardingSchrittKey?) -> Unit = {},
    verlassen: () -> Unit = {},
    /** "Du handelst für …" mit "Zurück zu mir"; in den Screenshot-Tests leer. */
    hinweisZeile: @Composable () -> Unit = {},
    /** "Noch einmal prüfen", wenn ein Kind auf sein Elternteil wartet (TCM-111). */
    pruefen: () -> Unit = {},
) {
    val fuss: @Composable () -> Unit = { OnboardingFusszeile(webLink) }
    when (val laden = stand.laden) {
        OnboardingLaden.Laeuft -> Box(
            Modifier.fillMaxSize().background(TcmTheme.farben.bg),
            contentAlignment = Alignment.Center,
        ) {
            CircularProgressIndicator(color = TcmTheme.farben.blue)
        }
        is OnboardingLaden.Fehler ->
            OnboardingRahmen(OnboardingLogik.KICKER, "Das hat nicht geklappt", fusszeile = fuss, abmelden = abmelden) {
                FehlerKarte(laden.text, erneut = erneut)
            }
        is OnboardingLaden.Da -> if (stand.feiern) {
            // Zurueck geht zum naechsten Schritt, nicht aus der App.
            BackHandler { gefeiert(null) }
            FreigeschaltetSeite(
                OnboardingLogik.freiwillige(laden.zustand),
                weiter = { gefeiert(null) },
                oeffnen = { gefeiert(it) },
                ueberspringen = verlassen,
            )
        } else if (OnboardingLogik.zeigtWarten(laden.zustand, stand.schritt)) {
            ElternteilRichtetEin(stand, pruefen, fusszeile = fuss, abmelden = abmelden)
        } else {
            val zustand = laden.zustand
            val schritte = zustand.schritte
            val (aktuell, index) = OnboardingLogik.aktuell(stand.schritt, zustand)
            val info = schritte[index]
            val erster = OnboardingLogik.ersterErreichbarer(schritte, stand.freigeschaltet)
            val zurueckZu: (() -> Unit)? =
                if (index > erster) schritte[index - 1].key?.let { vorher -> { zurueck(vorher) } } else null
            val kontext = OnboardingKontext(
                zustand = zustand,
                aktionen = aktionen,
                weiter = { weiter(aktuell) },
                zurueck = zurueckZu,
                ueberspringen = if (info.pflicht) null else ({ weiter(aktuell) }),
                letzter = index == schritte.size - 1,
                webLink = webLink,
                pushSchalter = pushSchalter,
            )
            BackHandler(enabled = zurueckZu != null) { zurueckZu?.invoke() }

            OnboardingRahmen(
                kicker = OnboardingLogik.kopfKicker(index, schritte.size),
                titel = info.titel,
                fortschritt = OnboardingLogik.fortschritt(schritte, index),
                fusszeile = fuss,
                abmelden = abmelden,
                zurueck = zurueckZu,
            ) {
                Text(
                    OnboardingLogik.einleitung(aktuell, zustand.minderjaehrig),
                    style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp),
                    color = TcmTheme.farben.ink2,
                )
                hinweisZeile()
                stand.hinweis?.let { Hinweis(it.meldung, ok = it.ok) }
                // Je Schritt ein frisches Formular.
                key(aktuell) {
                    when (aktuell) {
                        OnboardingSchrittKey.PASSWORT -> SchrittPasswort(kontext)
                        OnboardingSchrittKey.STAMMDATEN -> SchrittStammdaten(kontext)
                        OnboardingSchrittKey.RECHTLICHES -> SchrittRechtliches(kontext)
                        OnboardingSchrittKey.NOTFALLKONTAKT -> SchrittNotfallkontakt(kontext)
                        OnboardingSchrittKey.MANDAT -> SchrittMandat(kontext)
                        OnboardingSchrittKey.EINWILLIGUNGEN -> SchrittEinwilligungen(kontext)
                        OnboardingSchrittKey.TENNIS -> SchrittTennis(kontext)
                        OnboardingSchrittKey.EINSTELLUNGEN -> SchrittEinstellungen(kontext)
                    }
                }
            }
        }
    }
}

// ---- Kind wartet auf sein Elternteil (TCM-111) -------------------------------

/**
 * Statt der Schritte, deren Formulare die Datenbank fuer ein Kind ohnehin
 * abweist („Deine Daten ändert dein Elternteil.“): ein ruhiger Hinweis im
 * Rahmen des Assistenten, oben "Abmelden", unten "Noch einmal prüfen". Wie
 * OnboardingWartet im Web.
 */
@Composable
private fun ElternteilRichtetEin(
    stand: OnboardingStand,
    pruefen: () -> Unit,
    fusszeile: @Composable () -> Unit,
    abmelden: () -> Unit,
) {
    val f = TcmTheme.farben
    OnboardingRahmen(OnboardingLogik.KICKER, "${Onboarding.ELTERNTEIL_TITEL}.", fusszeile = fusszeile, abmelden = abmelden) {
        Text(Onboarding.ELTERNTEIL_TEXT, style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp), color = f.ink2)
        stand.hinweis?.let { Hinweis(it.meldung, ok = it.ok) }
        val platz = LocalFussplatz.current
        val knoepfe: @Composable () -> Unit = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                GrossKnopf(Onboarding.ELTERNTEIL_PRUEFEN, laeuft = stand.prueft) { pruefen() }
                Text(
                    if (stand.nochOffen && !stand.prueft) Onboarding.ELTERNTEIL_NOCH_OFFEN else "",
                    style = Entwurf.subheadline,
                    color = f.ink2,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )
            }
        }
        val aktuell by rememberUpdatedState(knoepfe)
        DisposableEffect(platz) {
            platz?.inhalt = { aktuell() }
            onDispose { platz?.inhalt = null }
        }
    }
}

// ---- Rahmen -----------------------------------------------------------------

/** Wohin die Knoepfe eines Schritts wandern: in den festen Fuss des Rahmens. */
class Fussplatz {
    var inhalt by mutableStateOf<(@Composable () -> Unit)?>(null)
}

val LocalFussplatz = compositionLocalOf<Fussplatz?> { null }

/**
 * Wie OnboardingRahmen in iOS: oben rund Zurueck, die Fortschrittslinie und
 * "Abmelden"; darunter blau der Kicker und gross der Titel. Der Inhalt
 * rollt, die Knoepfe des Schritts stehen unten fest.
 */
@Composable
fun OnboardingRahmen(
    kicker: String,
    titel: String,
    fortschritt: List<OnboardingLogik.Fortschritt>? = null,
    fusszeile: @Composable () -> Unit = {},
    abmelden: (() -> Unit)? = null,
    zurueck: (() -> Unit)? = null,
    inhalt: @Composable ColumnScope.() -> Unit,
) {
    val f = TcmTheme.farben
    val platz = remember { Fussplatz() }
    val schritt = kicker.substringAfterLast(" · ")
    Column(
        Modifier
            .fillMaxSize()
            .background(f.bg)
            // Statusleiste, Navigationsleiste und Tastatur (adjustResize, Edge-to-Edge)
            .safeDrawingPadding(),
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = Entwurf.rand, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (zurueck != null) {
                Box(Modifier.offset(x = (-6).dp)) {
                    RunderKnopf(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, "Zurück", groesse = 36.dp, aktion = zurueck)
                }
            }
            val anteil = fortschritt?.takeIf { it.size > 1 }?.let { liste ->
                (liste.indexOf(OnboardingLogik.Fortschritt.JETZT).coerceAtLeast(0) + 1).toFloat() / liste.size
            }
            if (anteil != null) {
                Box(
                    Modifier
                        .weight(1f)
                        .height(6.dp)
                        .background(f.blueSoft, Kapsel)
                        .clearAndSetSemantics { contentDescription = schritt },
                ) {
                    Box(Modifier.fillMaxWidth(anteil).height(6.dp).background(f.blue, Kapsel))
                }
            } else {
                Spacer(Modifier.weight(1f))
            }
            if (abmelden != null) {
                Box(
                    Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = abmelden).padding(horizontal = 4.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("Abmelden", style = Entwurf.schrift(16.sp, FontWeight.SemiBold), color = f.ink)
                }
            }
        }
        Column(
            Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Entwurf.rand)
                .padding(top = 8.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(kicker.uppercase(), style = Entwurf.schrift(13.sp, FontWeight.Bold, 0.6.sp), color = f.blueInk)
                Text(
                    titel,
                    style = Entwurf.schrift(30.sp, FontWeight.ExtraBold, (-0.6).sp).copy(lineHeight = 35.sp),
                    color = f.ink,
                    modifier = Modifier.semantics { heading() },
                )
            }
            CompositionLocalProvider(LocalFussplatz provides platz) { inhalt() }
            fusszeile()
        }
        platz.inhalt?.let { knoepfe ->
            Box(Modifier.fillMaxWidth().height(1.dp).background(f.line))
            Box(Modifier.padding(horizontal = Entwurf.rand).padding(top = 12.dp, bottom = 8.dp)) { knoepfe() }
        }
    }
}

/** Datenschutz und Impressum; "Abmelden" steht oben rechts. */
@Composable
private fun OnboardingFusszeile(webLink: (String) -> String?) {
    val links = LocalUriHandler.current
    Row(
        Modifier.fillMaxWidth().padding(top = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterHorizontally),
    ) {
        webLink("/datenschutz")?.let { Verweis("Datenschutz") { links.openUri(it) } }
        webLink("/impressum")?.let { Verweis("Impressum") { links.openUri(it) } }
    }
}

@Composable
private fun Verweis(text: String, aktion: () -> Unit) {
    Box(
        Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = aktion).padding(horizontal = 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Entwurf.footnote, color = TcmTheme.farben.muted)
    }
}

// ---- Bausteine --------------------------------------------------------------

/**
 * Weiter und Ueberspringen; Zurueck steht oben im Kopf. Ein Fehler beim
 * Speichern bleibt hier stehen; geht es weiter, verschwindet der Schritt ohnehin.
 */
@Composable
fun OnboardingKnoepfe(
    k: OnboardingKontext,
    weiterText: String = "Weiter",
    gesperrt: Boolean = false,
    speichern: suspend () -> Ergebnis,
) {
    val f = TcmTheme.farben
    val scope = rememberCoroutineScope()
    var laeuft by remember { mutableStateOf(false) }
    var meldung by remember { mutableStateOf<String?>(null) }

    val los: (suspend () -> Ergebnis) -> Unit = los@{ tun ->
        if (laeuft) return@los
        laeuft = true
        meldung = null
        scope.launch {
            val r = tun()
            laeuft = false
            if (!r.ok) meldung = r.meldung
        }
    }

    val speichernJetzt by rememberUpdatedState(speichern)
    val knoepfe: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            meldung?.let {
                Row(
                    Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Assertive },
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(Icons.Filled.Warning, contentDescription = null, tint = f.redInk, modifier = Modifier.size(18.dp))
                    Text(it, style = Entwurf.subheadline, color = f.redInk)
                }
            }
            GrossKnopf(weiterText, laeuft = laeuft, gesperrt = gesperrt) { los { speichernJetzt() } }
            k.ueberspringen?.let { ueberspringen ->
                Box(
                    Modifier
                        .heightIn(min = 48.dp)
                        .clickable(enabled = !laeuft, role = Role.Button) { los(ueberspringen) }
                        .padding(horizontal = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("Überspringen", style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.blueInk)
                }
            }
        }
    }
    // Im Rahmen stehen die Knoepfe unten fest; ohne Rahmen (Tests einzelner Schritte) am Ende des Inhalts.
    val platz = LocalFussplatz.current
    if (platz == null) {
        knoepfe()
    } else {
        val aktuell by rememberUpdatedState(knoepfe)
        DisposableEffect(platz) {
            platz.inhalt = { aktuell() }
            onDispose { platz.inhalt = null }
        }
    }
}

/** Ein Schalter als Karte: fett die Beschriftung, darunter die Erklaerung. Die ganze Karte schaltet. */
@Composable
fun OnboardingSchalter(
    label: String,
    an: Boolean,
    umschalten: (Boolean) -> Unit,
    beschreibung: String? = null,
    gesperrt: Boolean = false,
) {
    val f = TcmTheme.farben
    val form = RoundedCornerShape(Entwurf.karte)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(form)
            .background(f.surf)
            .border(1.dp, f.line, form)
            .toggleable(an, enabled = !gesperrt, role = Role.Switch, onValueChange = umschalten)
            .padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(label, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
            if (!beschreibung.isNullOrEmpty()) Text(beschreibung, style = Entwurf.schrift(14.sp), color = f.ink2)
        }
        Switch(checked = an, onCheckedChange = null, enabled = !gesperrt, colors = schalterFarben())
    }
}

// ---- Freigeschaltet ---------------------------------------------------------

/** Nach dem Mandat: das Konto ist frei, die freiwilligen Schritte als Karten. */
@Composable
fun FreigeschaltetSeite(
    schritte: List<OnboardingLogik.Freiwillig>,
    weiter: () -> Unit,
    oeffnen: (OnboardingSchrittKey) -> Unit,
    ueberspringen: () -> Unit,
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    LaunchedEffect(Unit) { haptik.performHapticFeedback(HapticFeedbackType.Confirm) }
    MittelSeite(
        titel = OnboardingLogik.FREIGESCHALTET_TITEL,
        text = AnnotatedString(OnboardingLogik.FREIGESCHALTET_TEXT),
        bild = { MittelBild.Freigeschaltet() },
        mitte = {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    OnboardingLogik.nochSchritte(schritte.size),
                    style = Entwurf.schrift(19.sp, FontWeight.Bold),
                    color = f.ink,
                    modifier = Modifier.padding(top = 18.dp).semantics { heading() },
                )
                for (s in schritte) {
                    Karte(aktion = { oeffnen(s.key) }) {
                        Row(
                            Modifier.fillMaxWidth().padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Box(Modifier.size(40.dp).background(f.blueSoft, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
                                Icon(
                                    when (s.key) {
                                        OnboardingSchrittKey.EINWILLIGUNGEN -> Icons.Filled.Check
                                        OnboardingSchrittKey.TENNIS -> Symbol.tennisball
                                        else -> Symbol.glocke
                                    },
                                    contentDescription = null,
                                    tint = f.blueInk,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(s.titel, style = Entwurf.schrift(17.sp, FontWeight.SemiBold), color = f.ink)
                                Text(s.unterzeile, style = Entwurf.schrift(14.sp), color = f.ink2)
                            }
                            ZeilenPfeil()
                        }
                    }
                }
            }
        },
    ) {
        GrossKnopf("Weiter", aktion = weiter)
        LeiserVerweis("Überspringen", aktion = ueberspringen)
    }
}
