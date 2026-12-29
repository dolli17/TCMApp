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
import de.tcmuckensturm.app.bildschirme.ruhig
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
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
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.draw.clip
import androidx.compose.material3.Switch
import androidx.compose.material3.Icon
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
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import de.tcmuckensturm.app.bildschirme.Abschluss
import de.tcmuckensturm.app.bildschirme.Ansage
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.BlattAblauf
import de.tcmuckensturm.app.bildschirme.Hinweis
import de.tcmuckensturm.app.bildschirme.Kapsel
import de.tcmuckensturm.app.bildschirme.KnopfGruppe
import de.tcmuckensturm.app.bildschirme.Knopfaufschrift
import de.tcmuckensturm.app.bildschirme.Knopffehler
import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.bildschirme.RueckmeldungAusSnackbar
import de.tcmuckensturm.app.bildschirme.SeiteMitLeiste
import de.tcmuckensturm.app.bildschirme.druckbar
import de.tcmuckensturm.app.bildschirme.eingabenStehen
import de.tcmuckensturm.app.bildschirme.eintauchen
import de.tcmuckensturm.app.bildschirme.ladezustand
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis as Rueckmeldung
import de.tcmuckensturm.app.bildschirme.rememberKnopfdruck
import de.tcmuckensturm.app.daten.Abschluss as Freischaltung
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.OnboardingZustand
import de.tcmuckensturm.app.daten.Onboardingdaten
import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.app.push.PushSchalter
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.Sitzung
import de.tcmuckensturm.app.start.StartZiel
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.OnboardingSchrittKey
import kotlin.coroutines.cancellation.CancellationException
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
    suspend fun schliesseAb(): Freischaltung
    suspend fun speichereStammdaten(werte: Map<String, String>): Ergebnis
    suspend fun akzeptiereDokumente(texte: List<Zustimmung>): Ergebnis
    suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String): Ergebnis
    suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean): Ergebnis
    suspend fun speichereTennis(lk: String, nuligaId: String): Ergebnis
    suspend fun setzeMerkmal(code: String, option: String): Ergebnis
    suspend fun entferneMerkmal(code: String): Ergebnis

    suspend fun passwortSpeichern(neu: String): Ergebnis
}

/** Im Betrieb: Onboardingdaten, Merkmale ueber Kontodaten, das Passwort ueber die Sitzung. */
class SitzungsOnboarding(private val sitzung: Sitzung) : OnboardingAktionen {
    private val daten = Onboardingdaten(sitzung.client)
    private val konto = Kontodaten(sitzung.client)

    override suspend fun laden() = daten.laden()
    override suspend fun schliesseAb() = daten.schliesseAb()
    override suspend fun speichereStammdaten(werte: Map<String, String>) = daten.speichereStammdaten(werte)
    override suspend fun akzeptiereDokumente(texte: List<Zustimmung>) = daten.akzeptiereDokumente(texte)
    override suspend fun speichereNotfallkontakt(name: String, telefon: String, beziehung: String) =
        daten.speichereNotfallkontakt(name, telefon, beziehung)
    override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) =
        daten.erteileMandat(iban, kontoinhaber, bestaetigt)
    override suspend fun speichereTennis(lk: String, nuligaId: String) = daten.speichereTennis(lk, nuligaId)
    override suspend fun setzeMerkmal(code: String, option: String) = konto.setzeMerkmal(code, option = option)
    override suspend fun entferneMerkmal(code: String) = konto.entferneMerkmal(code)
    override suspend fun passwortSpeichern(neu: String) =
        sitzung.passwortSpeichern(neu)?.let { Ergebnis.fehler(it.text, "passwort".takeUnless { _ -> it.ohneAntwort }, it.ohneAntwort) }
            ?: Ergebnis.erfolg("")
}

// ---- Stand und Ablauf -------------------------------------------------------

sealed interface OnboardingLaden {
    data object Laeuft : OnboardingLaden
    data class Fehler(val text: String) : OnboardingLaden
    data class Da(val zustand: OnboardingZustand) : OnboardingLaden
}

/**
 * Die Vorgaenge hinter "Weiter" und "Überspringen". Jeder Schritt bekommt beim Betreten neue, damit er weder Laden noch
 * Grund vom vorigen erbt.
 */
@Stable
class Schrittknoepfe {
    internal val blatt = Blatt()
    val weiter: Knopfvorgang get() = blatt.vorgang
    val ueberspringen = Knopfvorgang()

    /** Der Schritt ist bestaetigt gespeichert, danach kam kein neuer Stand: Offen ist nur noch der Rest. */
    var gesichert by mutableStateOf(false)
        internal set

    /** Der Schritt ist gespeichert, und den Haken dazu gibt es erst mit dem Rest. */
    var hakenOffen by mutableStateOf(false)
        internal set

    internal fun beenden() {
        weiter.beenden()
        ueberspringen.beenden()
    }
}

data class OnboardingStand(
    val laden: OnboardingLaden = OnboardingLaden.Laeuft,
    /** Der gewaehlte Schritt; null heisst: der erste offene Pflichtschritt. */
    val schritt: OnboardingSchrittKey? = null,
    /** In dieser Sitzung freigeschaltet: die freiwilligen Schritte folgen noch, obwohl abgeschlossen_am schon gesetzt ist. */
    val freigeschaltet: Boolean = false,
    val hinweis: Ergebnis? = null,
    /** Gerade freigeschaltet, von diesem Vorgang: die Seite "freigeschaltet" mit den freiwilligen Schritten. */
    val feiern: Knopfvorgang? = null,
    val knoepfe: Schrittknoepfe = Schrittknoepfe(),
)

class OnboardingModell(
    private val aktionen: OnboardingAktionen,
    /** Was die Tabs noch sagen muessen, wenn es dort weitergeht. */
    private val melden: (Rueckmeldung) -> Unit = {},
    /** Fertig oder kein Mitglied: Sitzung.onboardingVerlassen(). */
    private val verlassen: () -> Unit,
) : ViewModel() {
    private val _stand = MutableStateFlow(OnboardingStand())
    val stand: StateFlow<OnboardingStand> = _stand.asStateFlow()
    private var gestartet = false
    private var beendet = false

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

    /**
     * Der Stand, auf dem ein Versuch aufbaut, neu gelesen: Der vorige kam vielleicht an, auch wenn die Antwort fehlte,
     * oder im Web ging es inzwischen weiter. Geht das nicht, scheitert der Versuch, bevor er etwas sendet. Zu sehen ist
     * der neue Stand erst mit dem Ergebnis. Eine Antwort ohne Person sagt hier nichts: Im Schritt gibt es eine.
     */
    suspend fun nachsehen(): OnboardingZustand {
        val neu = checkNotNull(aktionen.laden()) { "keine Person" }
        zeigen(neu)
        return neu
    }

    /** Auch fuer das, was seit dem [nachsehen] bestaetigt gespeichert ist: Der naechste Versuch baut darauf auf. */
    fun zeigen(neu: OnboardingZustand) = _stand.update { it.copy(laden = OnboardingLaden.Da(neu)) }

    /** Wie [nachsehen], aber null, wenn es nicht geht. */
    suspend fun neuLaden(): OnboardingZustand? = try {
        nachsehen()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    /** Weg von der Seite "freigeschaltet": zum naechsten Schritt oder zum angetippten. */
    fun gefeiert(zu: OnboardingSchrittKey? = null) = wechseln { it.copy(feiern = null, schritt = zu ?: it.schritt) }

    /** Solange gesendet wird, bleibt der Schritt: Die Antwort gehoert zu ihm. Steht der Haken, geht es sofort. */
    fun zurueck(zu: OnboardingSchrittKey) {
        val s = _stand.value
        val haken = s.knoepfe.weiter
        if (haken.laeuft || s.knoepfe.ueberspringen.laeuft || haken.abschluss != null) return
        val bestaetigt = haken.bestaetigt
        haken.abschliessen(Abschluss.VERLASSEN)
        // Gerade freigeschaltet: In die Pflichtschritte fuehrt kein Weg zurueck, der Haken fuehrte schon weiter.
        if (!bestaetigt || s.freigeschaltet) {
            wechseln { it.copy(schritt = zu, hinweis = Ergebnis.erfolg("Gespeichert.").takeIf { _ -> bestaetigt }) }
        }
    }

    private fun wechseln(neu: (OnboardingStand) -> OnboardingStand) = _stand.update { neu(it).copy(knoepfe = Schrittknoepfe()) }

    /**
     * Ein Tipp auf "Weiter" speichert erst (`speichern` nennt den Fehler oder null), einer auf "Überspringen" geht
     * gleich weiter. `haken`: Der Knopf zeigt den Erfolg, bevor es weitergeht.
     */
    fun senden(von: OnboardingSchrittKey, haken: Boolean, speichern: (suspend () -> Knopffehler?)?) {
        val knoepfe = _stand.value.knoepfe
        val vorgang = if (speichern != null) knoepfe.weiter else knoepfe.ueberspringen
        val anderer = if (speichern != null) knoepfe.ueberspringen else knoepfe.weiter
        if (beendet || anderer.gesperrt) return
        anderer.fehlerVerwerfen()
        // Der neue Stand nennt vielleicht einen anderen offenen Schritt. Gewechselt wird erst mit dem Ergebnis.
        _stand.update { it.copy(schritt = von) }
        vorgang.senden {
            var gespeichert = false
            val ergebnis = try {
                val fehler = speichern?.invoke()
                gespeichert = speichern != null && fehler == null
                fehler?.let(Knopfstand::Gescheitert) ?: weiter(von, vorgang, haken)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val m = Meldung.aus(e)
                if (gespeichert) knoepfe.gesichert = true
                Knopfstand.Gescheitert(Knopffehler(m.text, erneut = m.ohneAntwort, ohneAntwort = m.ohneAntwort))
            }
            if (ergebnis !is Knopfstand.Gescheitert) return@senden ergebnis
            // "Gespeichert." vom Schritt davor laese sich neben dem Grund wie das Ergebnis von diesem.
            _stand.update { it.copy(hinweis = it.hinweis?.takeUnless(Ergebnis::ok)) }
            // Hinter "Erneut versuchen" uebersprange, wer inzwischen etwas eingetragen hat, und verloere es.
            if (speichern == null) return@senden Knopfstand.Gescheitert(Knopffehler(ergebnis.fehler.text))
            // Scheiterte schon das Speichern, gilt auch ein Haken nicht mehr, der von frueher noch aussteht.
            knoepfe.hakenOffen = gespeichert && haken
            if (!gespeichert) return@senden ergebnis
            // Das Mandat steht, nur die Freischaltung nicht: Ein Teil hat geklappt, also ohne roten Kreis.
            if (haken) ergebnis.copy(ergebnis.fehler.run { Knopffehler(text, erneut, ohneAntwort = ohneAntwort, sofort = true) }) else ergebnis
        }
    }

    /**
     * Nach dem Speichern eines Schritts: neu laden, beim Verlassen des Mandats freischalten, dann zum naechsten
     * Schritt. Der Zustand wird neu gelesen, weil sich mit dem Geburtsdatum die Schritte aendern koennen.
     */
    private suspend fun weiter(von: OnboardingSchrittKey, vorgang: Knopfvorgang, haken: Boolean): Knopfstand {
        val neu = aktionen.laden()
        if (neu == null) {
            verlassen()
            return Knopfstand.Erfolg
        }
        val liste = neu.schritte
        val hier = liste.indexOfFirst { it.key == von }.coerceAtLeast(0)
        val schaltetFrei = !_stand.value.freigeschaltet && hier >= OnboardingLogik.letzterVorAbschluss(liste)
        if (schaltetFrei) {
            val abschluss = aktionen.schliesseAb().ergebnis
            if (!abschluss.ok) {
                // Die Datenbank nennt, was fehlt; der Assistent springt zum ersten offenen Pflichtschritt.
                val ziel = neu.naechsterPflichtschritt?.takeUnless { it == von || abschluss.ohneAntwort }
                if (ziel == null) {
                    // Der neue Stand sagt selbst, was gilt: Das Mandat kann inzwischen widerrufen sein.
                    _stand.update { it.copy(laden = OnboardingLaden.Da(neu)) }
                    _stand.value.knoepfe.gesichert = false
                    return Knopfstand.Gescheitert(abschluss.grund())
                }
                wechseln { it.copy(laden = OnboardingLaden.Da(neu), schritt = ziel, hinweis = abschluss) }
                return Knopfstand.Erfolg
            }
        }
        val naechster = liste.getOrNull(hier + 1)?.key
        val text = if (schaltetFrei) OnboardingLogik.FREIGESCHALTET_TITEL else OnboardingLogik.EINGERICHTET
        val wechsel = wechsel@{
            // Der Haken kann noch enden, wenn schon das naechste Konto da ist.
            if (beendet) return@wechsel
            _stand.update { it.copy(laden = OnboardingLaden.Da(neu)) }
            when {
                // Jemand ging im letzten Schritt zurueck: Dann bleibt das Onboarding offen, und zurueck() sagt, was gilt.
                vorgang.abschluss == Abschluss.VERLASSEN && !schaltetFrei -> Unit
                naechster == null -> {
                    if (haken || schaltetFrei) melden(Rueckmeldung(ok = true, text, still = vorgang.abschluss == Abschluss.GESEHEN))
                    verlassen()
                }
                else -> wechseln {
                    it.copy(
                        schritt = naechster,
                        hinweis = null,
                        freigeschaltet = it.freigeschaltet || schaltetFrei,
                        feiern = vorgang.takeIf { schaltetFrei },
                    )
                }
            }
        }
        // Ist das Mandat inzwischen widerrufen, bestaetigt es kein Haken mehr; freigeschaltet ist das Konto trotzdem.
        if (haken && (von != OnboardingSchrittKey.MANDAT || neu.erledigt(von))) return Knopfstand.Geschafft(text, danach = wechsel)
        wechsel()
        return Knopfstand.Erfolg
    }

    /** Ab dem Tipp geht nichts mehr hinaus, und auch ein Haken fuehrt nirgends mehr hin. Drehen haelt das Abmelden nicht auf. */
    fun abmelden(abmelden: suspend () -> Unit) {
        onCleared()
        viewModelScope.launch { abmelden() }
    }

    override fun onCleared() {
        beendet = true
        _stand.value.knoepfe.beenden()
    }
}

/** Was jeder Schritt braucht (SchrittEigenschaften in onboarding.tsx). */
class OnboardingKontext(
    val zustand: OnboardingZustand,
    val aktionen: OnboardingAktionen,
    val knoepfe: Schrittknoepfe,
    /** Nichts mehr zu speichern: Der Schritt war schon erledigt oder ist es seit einem Versuch, dessen Rest scheiterte. */
    val erledigt: Boolean,
    /** [OnboardingModell.senden] fuer diesen Schritt. */
    val senden: (haken: Boolean, speichern: (suspend () -> Knopffehler?)?) -> Unit,
    val freiwillig: Boolean,
    val letzter: Boolean,
    /** "/satzung" -> Adresse im Web; ohne Basisadresse (lokal) null. */
    val webLink: (String) -> String?,
    /** "Mitteilungen aufs Handy" mit Erklaerung; in den Screenshot-Tests ohne Geraet. */
    val pushSchalter: @Composable (beschreibung: String) -> Unit,
    /** [OnboardingModell.nachsehen] */
    val nachsehen: suspend () -> OnboardingZustand,
    /** [OnboardingModell.neuLaden] */
    val neuLaden: suspend () -> OnboardingZustand?,
    /** [OnboardingModell.zeigen] */
    val zeigen: (OnboardingZustand) -> Unit,
) {
    val vorgang: Knopfvorgang get() = knoepfe.weiter
}

/**
 * Warum es nicht geklappt hat. `offen`: was ohne Antwort zuerst zu pruefen ist. Ohne Angabe ergibt ein zweiter Versuch
 * denselben Stand, und der Knopf laedt dazu ein.
 */
internal fun Ergebnis.grund(offen: String? = null) =
    Knopffehler(offen.takeIf { ohneAntwort } ?: meldung, erneut = ohneAntwort && offen == null, feld = feld, ohneAntwort = ohneAntwort)

/** Fuer Schritte ohne mehr als das: null, wenn gespeichert ist. */
internal fun Ergebnis.fehler(offen: String? = null): Knopffehler? = if (ok) null else grund(offen)

// ---- Bildschirm -------------------------------------------------------------

@Composable
fun OnboardingBildschirm() {
    val sitzung = LocalSitzung.current
    val aktionen = remember(sitzung) { SitzungsOnboarding(sitzung) }
    val modell = viewModel {
        OnboardingModell(
            aktionen,
            // Nicht ueber der Anmeldung und nicht ueber einem Link, der inzwischen offen ist.
            melden = { if (sitzung.ziel.value == StartZiel.Onboarding && sitzung.passwort.value == null) sitzung.melden(it) },
            verlassen = sitzung::onboardingVerlassen,
        )
    }
    val stand by modell.stand.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) { modell.starten() }

    // Die Eingaben der Schritte ueberstehen einen Neuaufbau (retain) - aber nur beim selben Konto.
    key(modell) {
        OnboardingAnsicht(
            stand = stand,
            aktionen = aktionen,
            senden = modell::senden,
            zurueck = modell::zurueck,
            erneut = modell::erstesLaden,
            webLink = sitzung.umgebung::webLink,
            // Sitzung.abmelden meldet vorher das Geraet fuer Push ab - wie im Konto.
            abmelden = { modell.abmelden(sitzung::abmelden) },
            pushSchalter = { PushSchalter(symbol = true, beschreibung = it) },
            gefeiert = modell::gefeiert,
            verlassen = sitzung::onboardingVerlassen,
            nachsehen = modell::nachsehen,
            neuLaden = modell::neuLaden,
            zeigen = modell::zeigen,
        )
    }
}

/** Der Assistent ohne Sitzung und Netz - so zeichnen ihn auch die Screenshot-Tests. */
@Composable
fun OnboardingAnsicht(
    stand: OnboardingStand,
    aktionen: OnboardingAktionen,
    senden: (OnboardingSchrittKey, haken: Boolean, speichern: (suspend () -> Knopffehler?)?) -> Unit,
    zurueck: (OnboardingSchrittKey) -> Unit,
    erneut: () -> Unit,
    webLink: (String) -> String?,
    abmelden: () -> Unit,
    pushSchalter: @Composable (String) -> Unit,
    nachsehen: suspend () -> OnboardingZustand = { (stand.laden as OnboardingLaden.Da).zustand },
    neuLaden: suspend () -> OnboardingZustand? = { null },
    zeigen: (OnboardingZustand) -> Unit = {},
    /** Weg von der Seite "freigeschaltet"; null heisst: der naechste Schritt. */
    gefeiert: (OnboardingSchrittKey?) -> Unit = {},
    verlassen: () -> Unit = {},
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
            OnboardingRahmen(OnboardingLogik.KICKER, "Das hat nicht geklappt", fusszeile = fuss, abmelden = abmelden, mitKnoepfen = false) {
                FehlerKarte(laden.text, erneut = erneut)
            }
        is OnboardingLaden.Da -> if (stand.feiern != null) {
            // Zurueck geht zum naechsten Schritt, nicht aus der App.
            BackHandler { gefeiert(null) }
            FreigeschaltetSeite(
                OnboardingLogik.freiwillige(laden.zustand),
                vorgang = stand.feiern,
                weiter = { gefeiert(null) },
                oeffnen = { gefeiert(it) },
                ueberspringen = verlassen,
            )
        } else {
            val knoepfe = stand.knoepfe
            // Was der eigene Versuch neu liest, zeigt der Schritt erst mit dessen Ergebnis.
            val zustand = knoepfe.blatt.fest(laden.zustand)
            BlattAblauf(knoepfe.blatt, melden = { _, _ -> }, weg = {})
            val schritte = zustand.schritte
            val (aktuell, index) = OnboardingLogik.aktuell(stand.schritt, zustand)
            val info = schritte[index]
            val erster = OnboardingLogik.ersterErreichbarer(schritte, stand.freigeschaltet)
            val zurueckZu: (() -> Unit)? =
                if (index > erster) schritte[index - 1].key?.let { vorher -> { zurueck(vorher) } } else null
            val kontext = OnboardingKontext(
                zustand = zustand,
                aktionen = aktionen,
                knoepfe = knoepfe,
                erledigt = zustand.erledigt(aktuell) || knoepfe.gesichert,
                senden = { haken, speichern -> senden(aktuell, haken, speichern) },
                freiwillig = !info.pflicht,
                letzter = index == schritte.size - 1,
                webLink = webLink,
                pushSchalter = pushSchalter,
                nachsehen = nachsehen,
                neuLaden = neuLaden,
                zeigen = zeigen,
            )
            // Auch vom ersten Schritt aus nicht aus der App, solange gesendet wird.
            BackHandler(enabled = zurueckZu != null || knoepfe.weiter.laeuft || knoepfe.ueberspringen.laeuft) { zurueckZu?.invoke() }

            val fortschritt = OnboardingLogik.fortschritt(schritte, index)
            OnboardingRahmen(
                kicker = fortschritt.titel,
                titel = info.titel,
                fortschritt = fortschritt.anteil,
                fusszeile = fuss,
                abmelden = abmelden,
                zurueck = zurueckZu,
            ) {
                if (aktuell != OnboardingSchrittKey.PASSWORT || !kontext.erledigt) {
                    Text(
                        OnboardingLogik.einleitung(aktuell),
                        style = Entwurf.schrift(16.sp).copy(lineHeight = 22.sp),
                        color = TcmTheme.farben.ink2,
                    )
                }
                stand.hinweis?.let { Hinweis(it.meldung, ok = it.ok) }
                // Je Schritt ein frisches Formular.
                key(aktuell) {
                    Column(
                        Modifier.eingabenStehen(knoepfe.weiter).eingabenStehen(knoepfe.ueberspringen),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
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
}

// ---- Rahmen -----------------------------------------------------------------

/** Wohin die Knoepfe eines Schritts wandern: in den festen Fuss des Rahmens. */
class Fussplatz {
    var inhalt by mutableStateOf<(@Composable () -> Unit)?>(null)

    /** Fuer den Grund, wenn die Leiste mitscrollt und der Knopf gerade nicht zu sehen ist. */
    val meldungen = SnackbarHostState()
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
    fortschritt: Float? = null,
    fusszeile: @Composable () -> Unit = {},
    abmelden: (() -> Unit)? = null,
    zurueck: (() -> Unit)? = null,
    mitKnoepfen: Boolean = true,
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
            if (fortschritt != null) {
                val anteil by animateFloatAsState(
                    fortschritt, tween(if (ruhig()) 0 else 180), label = "Schritt",
                )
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
        val seite: @Composable ColumnScope.() -> Unit = {
            Column(
                Modifier.padding(horizontal = Entwurf.rand).padding(top = 8.dp, bottom = 24.dp),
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
        }
        if (mitKnoepfen) {
            Box(Modifier.weight(1f)) {
                // Zum Knopf hat man vielleicht ans Ende gescrollt; der naechste Schritt beginnt oben.
                val scroll = key(titel) { rememberScrollState() }
                SeiteMitLeiste({ Box(Modifier.wieDerInhalt()) { platz.inhalt?.invoke() } }, scroll = scroll, inhalt = seite)
                SnackbarHost(platz.meldungen, Modifier.align(Alignment.BottomCenter).padding(12.dp)) { RueckmeldungAusSnackbar(it) }
            }
        } else {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), content = seite)
        }
    }
}

/** Die Knoepfe sind so breit wie der Inhalt, die Leiste hat 4 dp mehr Rand. Oben zaehlt ihre Linie hier mit. */
private fun Modifier.wieDerInhalt(): Modifier = layout { messbar, grenzen ->
    val mehr = 4.dp.roundToPx()
    val p = messbar.measure(grenzen.copy(minWidth = 0, maxWidth = grenzen.maxWidth + 2 * mehr))
    val linie = 1.dp.roundToPx()
    layout(grenzen.maxWidth, p.height + linie) { p.place(-mehr, linie) }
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
 * Weiter und Ueberspringen; Zurueck steht oben im Kopf. Jeder zeigt nur, was er selbst tut, gesperrt sind sie zusammen;
 * grau wird der andere dafuer nicht.
 * `haken`: Der Erfolg ist am Knopf zu sehen, bevor es weitergeht.
 */
@Composable
fun OnboardingKnoepfe(
    k: OnboardingKontext,
    weiterText: String = "Weiter",
    gesperrt: Boolean = false,
    haken: Boolean = false,
    speichern: suspend () -> Knopffehler?,
) {
    val f = TcmTheme.farben
    // Im Rahmen stehen die Knoepfe unten fest; ohne Rahmen (Tests einzelner Schritte) am Ende des Inhalts.
    val platz = LocalFussplatz.current
    val knoepfe: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            // Vorn, weil die Karte hinter "Überspringen" weiter hinausragt, als die beiden auseinanderstehen.
            KnopfGruppe(k.vorgang, Modifier.zIndex(1f), inLeiste = true, meldungen = platz?.meldungen) { bild ->
                GrossKnopf(weiterText, gesperrt = gesperrt, laeuft = k.knoepfe.ueberspringen.gesperrt && !gesperrt, bild = bild) {
                    k.senden(haken, speichern)
                }
            }
            if (k.freiwillig) {
                KnopfGruppe(k.knoepfe.ueberspringen, inLeiste = true, meldungen = platz?.meldungen) { bild ->
                    val druck = rememberKnopfdruck(k.vorgang.gesperrt, haptik = false, vorgang = bild.vorgang)
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        Box(
                            Modifier
                                .heightIn(min = 48.dp)
                                .druckbar(druck) { k.senden(false, null) }
                                .eintauchen(druck, Kapsel, Color.Transparent, bild = bild, getoent = f.blueInk)
                                .ladezustand(bild)
                                .padding(horizontal = 8.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Knopfaufschrift("Überspringen", f.blueInk, bild, stil = Entwurf.schrift(17.sp, FontWeight.SemiBold))
                        }
                    }
                }
            }
        }
    }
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
    /** Der Vorgang, der freigeschaltet hat. War sein Haken schon zu spueren, bleibt es dabei. */
    vorgang: Knopfvorgang,
    weiter: () -> Unit,
    oeffnen: (OnboardingSchrittKey) -> Unit,
    ueberspringen: () -> Unit,
) {
    val f = TcmTheme.farben
    val haptik = LocalHapticFeedback.current
    LifecycleResumeEffect(vorgang) {
        vorgang.spueren(haptik)
        onPauseOrDispose {}
    }
    Ansage(OnboardingLogik.FREIGESCHALTET_TITEL.takeIf { vorgang.angesagt != vorgang.nummer }) { vorgang.angesagt = vorgang.nummer }
    MittelSeite(
        titel = OnboardingLogik.FREIGESCHALTET_TITEL,
        text = AnnotatedString(OnboardingLogik.FREIGESCHALTET_TEXT),
        bild = { MittelBild.Freigeschaltet() },
        mitte = {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    "Freiwillige Angaben",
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
        LeiserVerweis("Direkt zum Start", aktion = ueberspringen)
    }
}
