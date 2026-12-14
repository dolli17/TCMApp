/*
 * Was der Tab Verein ueber einen Bildschirm hinaus behaelt
 *
 * Wie VereinZustand in Bildschirme/Verein/VereinBildschirm.swift der iOS-App:
 * der gewaehlte Reiter (Getraenke, Veranstaltungen, Arbeitsdienst) (gemerkt unter tcm-verein-reiter, beim ersten Mal die
 * Getraenke) und der Getraenkekorb (U17). Der Korb uebersteht Reiter- und
 * Tab-Wechsel; wer mit vollem Korb geht, bekommt eine Erinnerung mit dem Weg
 * zurueck. Bewusst nur im Speicher - HauptTabs haelt den Zustand, mit dem
 * Abmelden ist er weg, und der Naechste auf dem Geraet erbt keinen Korb.
 *
 * VereinTab haengt das an die Tabs: stellt Zustand und LocalZuVerein bereit
 * und zeigt die Erinnerung, auch wenn schon ein anderer Tab offen ist.
 */

package de.tcmuckensturm.app.bildschirme.verein

import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import android.content.Context
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.core.content.edit
import androidx.navigation.NavHostController
import de.tcmuckensturm.app.bildschirme.Rueckfrage
import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.app.daten.Handeln
import de.tcmuckensturm.app.start.LocalSitzung
import androidx.compose.runtime.collectAsState
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.navigation.HauptTab
import de.tcmuckensturm.kern.Getraenke
import de.tcmuckensturm.kern.Getraenkekorb
import de.tcmuckensturm.kern.TerminPerson

/** Wohin ein Sprung in den Verein fuehrt (Home, Neuigkeiten, Glocke). */
sealed interface VereinZiel {
    data object Getraenke : VereinZiel

    data object Veranstaltungen : VereinZiel

    /** Der Reiter Arbeitsdienst; aus dem Konto fuehrt die Zeile "Arbeitsdienst" hierher. */
    data object Arbeitsdienst : VereinZiel

    data class Veranstaltung(val id: String) : VereinZiel
}

/** Wo der Reiter gemerkt wird - in der App SharedPreferences, in Tests eine Map. */
interface Reiterspeicher {
    fun lesen(): String?

    fun schreiben(wert: String)
}

class VereinZustand(private val speicher: Reiterspeicher) {
    /**
     * „Für“ (VereinFuer): die eigene Wahl des Tabs, ohne Speicher und ohne Umschalter; vorgewaehlt man selbst.
     * Der Kopf geht wie im Web an jeden Aufruf: auch getraenkekarte prueft die Mitgliedschaft.
     */
    val handeln = Handeln(ueberall = true)

    /** Waehlt eine Person unter „Für“; der Korb gehoert der vorigen und wandert nicht mit (wie iOS und Web). */
    suspend fun waehlen(id: String) {
        val vorher = handeln.handelndePerson?.id
        handeln.waehlen(id)
        if (handeln.handelndePerson?.id != vorher) korb = emptyMap()
    }

    /**
     * Von Home: Der Termin einer anderen Person oeffnet sich im Verein fuer sie („Für“),
     * ohne den Umschalter zu aendern (Entscheidung 13.12.2026). Ein eigener Termin aendert nichts.
     * Ueber waehlen, damit der Korb der vorigen Person nicht mitwandert.
     */
    suspend fun waehlenFuerTermin(person: TerminPerson) {
        HomeLogik.wechselZiel(person, handeln.handelndePerson?.id)?.let { waehlen(it) }
    }

    var reiter: VereinReiter by mutableStateOf(VereinReiter.aus(speicher.lesen()))
        private set

    var korb: Getraenkekorb by mutableStateOf(emptyMap())

    /** Die zuletzt geladene Karte - fuer die Erinnerung, auch wenn der Bildschirm weg ist. */
    var karte: List<Getraenk> by mutableStateOf(emptyList())

    /** Text der Rueckfrage "Noch nicht eingetragen", solange sie offen ist. */
    var erinnerung: String? by mutableStateOf(null)

    /** Fuer den Avatar im Kopf; laedt der Reiter, der gerade offen ist. */
    var name: MeinName? by mutableStateOf(null)

    val korbSumme: Pair<Int, Int>
        get() = Getraenke.basketSummary(karte, korb).let { it.count to it.totalCents }

    /** Reiter wechseln; wer die Getraenke mit vollem Korb verlaesst, wird erinnert. */
    fun wechsle(neu: VereinReiter) {
        if (reiter == VereinReiter.GETRAENKE && neu != VereinReiter.GETRAENKE) erinnereAnKorb()
        reiter = neu
        speicher.schreiben(neu.wert)
    }

    /** Stellt den Reiter fuer ein Ziel ein; die Navigation dorthin macht oeffne(nav, ...). */
    fun oeffne(ziel: VereinZiel) {
        wechsle(
            when (ziel) {
                VereinZiel.Getraenke -> VereinReiter.GETRAENKE
                VereinZiel.Arbeitsdienst -> VereinReiter.ARBEITSDIENST
                VereinZiel.Veranstaltungen, is VereinZiel.Veranstaltung -> VereinReiter.VERANSTALTUNGEN
            },
        )
    }

    /** Der Korb bleibt; die Rueckfrage bietet nur den Weg zurueck an. */
    fun erinnereAnKorb() {
        val (stueck, betrag) = korbSumme
        if (stueck > 0) erinnerung = VereinLogik.erinnerung(stueck, betrag)
    }

    companion object {
        const val REITER_SCHLUESSEL = "tcm-verein-reiter"
    }
}

/** Der Reiter in den SharedPreferences der App (kein Geheimnis, wie UserDefaults in iOS). */
private class Einstellungsspeicher(context: Context) : Reiterspeicher {
    private val prefs = context.getSharedPreferences("tcm-verein", Context.MODE_PRIVATE)

    override fun lesen(): String? = prefs.getString(VereinZustand.REITER_SCHLUESSEL, null)

    override fun schreiben(wert: String) = prefs.edit { putString(VereinZustand.REITER_SCHLUESSEL, wert) }
}

val LocalVereinZustand = staticCompositionLocalOf<VereinZustand> { error("VereinTab fehlt") }

/**
 * Springt in den Verein - wie `zuVerein` in der iOS-App. Home und Neuigkeiten
 * rufen `LocalZuVerein.current(VereinZiel.Veranstaltung(id))`.
 */
val LocalZuVerein = staticCompositionLocalOf<(VereinZiel) -> Unit> { {} }

/**
 * Haengt den Verein an die Tabs (HauptTabs): stellt den Zustand und
 * LocalZuVerein bereit und erinnert beim Tab-Wechsel an einen vollen Korb.
 */
@Composable
fun VereinTab(
    nav: NavHostController,
    vereinOffen: Boolean,
    zuTab: (HauptTab) -> Unit,
    inhalt: @Composable () -> Unit,
) {
    val context = LocalContext.current
    val zustand = remember { VereinZustand(Einstellungsspeicher(context.applicationContext)) }
    // ich() kommt aus der Sitzung; die Wahl „Für“ bleibt beim Tab. Vorschau und
    // Bildschirmfotos der Tabs haben keine Sitzung.
    if (!LocalInspectionMode.current) IchUebernehmen(zustand)
    val zuVerein: (VereinZiel) -> Unit = { ziel ->
        zustand.oeffne(ziel)
        zuTab(HauptTab.VEREIN)
        // Der Stapel des Tabs beginnt wieder bei der Liste, darueber hoechstens die eine Veranstaltung.
        nav.popBackStack(VereinStart, inclusive = false)
        if (ziel is VereinZiel.Veranstaltung) nav.navigate(VeranstaltungZiel(ziel.id))
    }

    var warOffen by remember { mutableStateOf(vereinOffen) }
    LaunchedEffect(vereinOffen) {
        if (warOffen && !vereinOffen && zustand.reiter == VereinReiter.GETRAENKE) zustand.erinnereAnKorb()
        warOffen = vereinOffen
    }

    CompositionLocalProvider(LocalVereinZustand provides zustand, LocalZuVerein provides zuVerein) {
        inhalt()
        zustand.erinnerung?.let { text ->
            Erinnerung(
                text = text,
                spaeter = { zustand.erinnerung = null },
                zuGetraenken = {
                    zustand.erinnerung = null
                    zuVerein(VereinZiel.Getraenke)
                },
            )
        }
    }
}

/** Die Rueckfrage "Noch nicht eingetragen" als Aktionsblatt von unten (in iOS ein Alert). */
@Composable
fun Erinnerung(text: String, spaeter: () -> Unit, zuGetraenken: () -> Unit) = Rueckfrage(
    titel = "Noch nicht eingetragen",
    nachricht = text,
    aktion = "Zu den Getränken",
    gefahr = false,
    abbrechenText = "Später",
    bestaetigen = zuGetraenken,
    abbrechen = spaeter,
)

/** Haelt ich() fuer „Für“ im Verein aktuell (VereinFuer). */
@Composable
private fun IchUebernehmen(zustand: VereinZustand) {
    val ich by LocalSitzung.current.handeln.ich.collectAsState()
    LaunchedEffect(ich) { zustand.handeln.ichSetzen(ich) }
}
