package de.tcmuckensturm.app.bildschirme.konto

import android.os.Looper
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.Blatt
import de.tcmuckensturm.app.bildschirme.ERNEUT_VERSUCHEN
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.bildschirme.rememberBlatt
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.Ergebnis
import de.tcmuckensturm.app.daten.Kontodaten
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.app.daten.Serverattrappe
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.daten.client
import de.tcmuckensturm.app.start.PasswortTexte
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.KontoLoeschen
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.Lk
import de.tcmuckensturm.kern.MeinProfil
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Was die Formulare des Kontos nach dem Absenden tun, mit gestellter Uhr. Den Haken selbst prueft BlattTest. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h1400dp-xxhdpi")
class KontoAblaufTest {
    @get:Rule val compose = createComposeRule()

    private var inhalt by mutableStateOf(KontoBeispiel.inhalt)
    private var offen by mutableStateOf(true)
    private var veraltet by mutableStateOf(false)
    private val antworten = mutableListOf<Pair<String, CompletableDeferred<Ergebnis>>>()
    private val gemeldet = mutableListOf<Pair<String, Boolean>>()
    private var nachgeladen = 0
    private var ladung: Job? = null
    private var geloescht = 0
    private var zu = 0
    private lateinit var blatt: Blatt

    /** Gesetzt: Die Absagen der Einwilligungen gehen wie in der App ueber dieses Modell. */
    private var modell: KontoModell? = null

    private var aktionen: KontoAktionen = object : KontoAktionen {
        private suspend fun frage(was: String) = CompletableDeferred<Ergebnis>().also { antworten += was to it }.await()
        override suspend fun speichereProfil(neu: Map<String, String>, alt: Map<String, String>) = frage("profil ${neu["notfall_name"]}")
        override suspend fun speichereTennis(lk: String, nuligaId: String) = frage("tennis")
        override suspend fun setzeMerkmal(code: String, option: String?, text: String?) = frage("$code=$text")
        override suspend fun entferneMerkmal(code: String, option: String?) = frage("$code weg")
        override suspend fun erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Boolean) = frage("mandat")
        override suspend fun passwortSpeichern(neu: String) = frage("passwort")
        override suspend fun kuendigen(grund: String?) = frage("kuendigen")
        override suspend fun kuendigungZuruecknehmen() = frage("zuruecknehmen")
        override suspend fun loeschHindernisse(): List<String> = emptyList()
        override suspend fun kontoLoeschen(bestaetigung: String, nachname: String) = frage("loeschen")
    }

    private fun zeige(art: KontoBlatt, mit: KontoInhalt = KontoBeispiel.inhalt, halter: ViewModelStoreOwner? = null) {
        inhalt = mit
        compose.setContent {
            CompositionLocalProvider(
                LocalViewModelStoreOwner provides (halter ?: LocalViewModelStoreOwner.current!!),
                LocalLifecycleOwner provides (halter as? LifecycleOwner ?: LocalLifecycleOwner.current),
            ) {
                TcmTheme(dunkel = false) {
                    if (offen) {
                        blatt = rememberBlatt({ text, gesehen -> gemeldet += text to gesehen }) {
                            zu++
                            offen = false
                        }
                        KontoBlattInhalt(
                            art, inhalt, "anna.meier@example.com",
                            remember(blatt) { modell?.mitMeldungDahinter(aktionen, blatt.vorgang) ?: aktionen }, blatt,
                            nachladen = {
                                nachgeladen++
                                ladung
                            },
                            erneut = {},
                            veraltet = veraltet,
                            geloescht = { geloescht++ },
                        )
                    } else {
                        Text("Dahinter")
                    }
                }
            }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    private fun warte(millis: Long) = compose.mainClock.advanceTimeBy(millis)
    private fun knopf(name: String): SemanticsNodeInteraction = compose.onNode(hasText(name) and hasClickAction())
    private fun feld(name: String): SemanticsNodeInteraction = compose.onNode(hasContentDescription(name))

    private fun tippe(name: String) {
        knopf(name).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
    }

    private fun schreibe(feld: String, text: String) {
        feld(feld).performTextReplacement(text)
        compose.waitForIdle()
        warte(64)
    }

    private fun antworte(r: Ergebnis) {
        compose.runOnUiThread { antworten.last().second.complete(r) }
        compose.waitForIdle()
        warte(32)
    }

    /** Bis der Grund nach dem roten Kreis am Knopf steht. */
    private fun ohneAntwort() {
        antworte(Ergebnis.fehler(KEIN_NETZ, ohneAntwort = true))
        warte(1_500)
    }

    // ---- Speichern -------------------------------------------------------------------

    @Test
    fun speichernLaedtGleichNeuUndBehaeltDasFormular() {
        zeige(KontoBlatt.NOTFALL)
        schreibe("Name", "Jule Meier")
        tippe("Speichern")
        antworte(Ergebnis.erfolg("Gespeichert."))
        assertEquals("nicht erst nach dem Haken", 1, nachgeladen)
        // Dahinter ist der neue Stand schon da; hier steht noch, was abgeschickt ist.
        inhalt = KontoBeispiel.inhalt.copy(profil = Abschnitt.Wert(KontoBeispiel.profil.copy(notfallName = "Vom Server")))
        warte(200)
        feld("Name").assertTextContains("Jule Meier")
        assertEquals(0, zu)
        warte(500)
        assertEquals(1, zu)
        assertEquals(listOf("Gespeichert." to true), gemeldet)
        assertEquals(1, nachgeladen)
    }

    /** Dahinter ist nach der fehlenden Antwort neu geladen. Der zweite Versuch schickt trotzdem dasselbe noch einmal. */
    @Test
    fun speichernOhneAntwortDarfManWiederholen() {
        zeige(KontoBlatt.NOTFALL)
        schreibe("Name", "Jule Meier")
        tippe("Speichern")
        ohneAntwort()
        assertEquals(1, nachgeladen)
        inhalt = KontoBeispiel.inhalt.copy(profil = Abschnitt.Wert(KontoBeispiel.profil.copy(notfallName = "Jule Meier")))
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        tippe(ERNEUT_VERSUCHEN)
        assertEquals(listOf("profil Jule Meier", "profil Jule Meier"), antworten.map { it.first })
        antworte(Ergebnis.erfolg("Gespeichert."))
        warte(700)
        assertEquals(1, zu)
    }

    @Test
    fun ablehnungLaedtNichtNeu() {
        zeige(KontoBlatt.NOTFALL)
        schreibe("Name", "Jule Meier")
        tippe("Speichern")
        antworte(Ergebnis.fehler("Dazu fehlt dir die Berechtigung."))
        warte(1_500)
        assertEquals(0, nachgeladen)
        compose.onNodeWithText("Dazu fehlt dir die Berechtigung.").assertExists()
        knopf("Speichern").assertIsEnabled()
    }

    /** Ohne Netz scheitert auch das Nachladen. Das Formular bleibt trotzdem stehen, sonst waeren Grund und Eingaben weg. */
    @Test
    fun gescheitertesNachladenNimmtDasFormularNicht() {
        zeige(KontoBlatt.TENNIS)
        schreibe(Lk.FELD_LABEL, "11,5")
        tippe("Speichern")
        ohneAntwort()
        inhalt = KontoBeispiel.inhalt.copy(profil = Abschnitt.Fehler(KEIN_NETZ))
        tippe(ERNEUT_VERSUCHEN)
        antworte(Ergebnis.fehler("Dazu fehlt dir die Berechtigung."))
        warte(1_500)
        compose.onNodeWithText("Dazu fehlt dir die Berechtigung.").assertExists()
        feld(Lk.FELD_LABEL).assertTextContains("11,5")
    }

    /** Gleich nach dem Speichern wieder geoeffnet: Auf dem alten Stand schriebe das Formular den alten Namen zurueck. */
    @Test
    fun neuGeoeffnetWartetDasFormularAufDenNeuenStand() {
        veraltet = true
        zeige(KontoBlatt.NOTFALL)
        feld("Name").assertDoesNotExist()
        inhalt = mitProfil { it.copy(notfallName = "Jule Meier") }
        veraltet = false
        compose.waitForIdle()
        warte(64)
        feld("Name").assertTextContains("Jule Meier")
        // Einmal offen, bleibt es stehen, auch waehrend sein eigenes Speichern nachlaedt.
        schreibe("Name", "Jule")
        veraltet = true
        compose.waitForIdle()
        warte(64)
        feld("Name").assertTextContains("Jule")
    }

    /** Ein Laden von vor der Aenderung bringt noch den alten Stand: Erst das danach zaehlt. */
    @Test
    fun erstDasLadenNachDerAenderungBringtDenNeuenStand() {
        val tore = List(2) { CountDownLatch(1) }
        val gefragt = AtomicInteger()
        val server = Serverattrappe().apply {
            rpc("mein_profil") {
                tore[gefragt.getAndIncrement()].await()
                Antwort.dbFehler("Nein.")
            }
        }
        val client = server.client()
        val modell = KontoModell(Kontodaten(client), Startdaten(client))
        fun bis(ist: () -> Boolean) = compose.waitUntil(5_000) {
            shadowOf(Looper.getMainLooper()).idle()
            ist()
        }
        compose.runOnUiThread { modell.laden(KontoModell.Art.STILL) }
        bis { gefragt.get() == 1 }
        compose.runOnUiThread { modell.geaendert() }
        bis { gefragt.get() == 2 }
        tore[0].countDown()
        bis { modell.zustand.value.inhalt != null }
        assertTrue(modell.zustand.value.veraltet)
        tore[1].countDown()
        bis { !modell.zustand.value.veraltet }
        runBlocking { client.close() }
    }

    /** Nur was abweicht, ist ein Entwurf. Alles andere folgt dem Stand, sonst schriebe das Formular Altes zurueck. */
    @Test
    fun wiederWieGespeichertIstKeineAenderung() {
        val alt = KontoBeispiel.profil
        zeige(KontoBlatt.TENNIS)
        schreibe(Lk.FELD_LABEL, "9,9")
        schreibe(Lk.FELD_LABEL, alt.lk!!)
        compose.runOnUiThread { blatt.zurueck() }
        compose.waitForIdle()
        assertEquals("ohne Rueckfrage", 1, zu)
        offen = true
        compose.waitForIdle()
        warte(64)
        schreibe(Lk.FELD_LABEL, "9,9")
        schreibe(Lk.FELD_LABEL, alt.lk!!)
        inhalt = mitProfil { it.copy(lk = "LK 3,3", nuligaId = "777") }
        compose.waitForIdle()
        warte(64)
        feld(Lk.FELD_LABEL).assertTextContains("LK 3,3")
        feld(KontoLogik.NULIGA_LABEL).assertTextContains("777")
    }

    @Test
    fun wiederWieGespeichertFolgtDemStand() {
        zeige(KontoBlatt.NOTFALL)
        schreibe("Name", "Jule Meier")
        schreibe("Name", KontoBeispiel.profil.notfallName!!)
        inhalt = mitProfil { it.copy(notfallName = "Vom Server") }
        compose.waitForIdle()
        warte(64)
        feld("Name").assertTextContains("Vom Server")
    }

    // ---- Wo Wiederholen etwas doppelt taete ------------------------------------------------

    private fun bleibtBeimNamen(name: String, satz: String) {
        ohneAntwort()
        assertEquals(1, antworten.size)
        compose.onNodeWithText(satz).assertExists()
        compose.onNodeWithText(ERNEUT_VERSUCHEN).assertDoesNotExist()
        knopf(name).assertIsEnabled()
        assertEquals(0, zu)
        assertTrue(gemeldet.isEmpty())
    }

    @Test
    fun mandatOhneAntwort() {
        zeige(KontoBlatt.MANDAT, KontoBeispiel.ohneMandat)
        schreibe("Kontoinhaber", "Anna Meier")
        schreibe("IBAN", "DE89 3704 0044 0532 0130 00")
        compose.onNode(isToggleable()).performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        val name = KontoLogik.mandatAktion(KontoBeispiel.ohneMandat).knopf!!
        tippe(name)
        bleibtBeimNamen(name, KontoLogik.MANDAT_OFFEN)
        assertEquals("ob es schon steht, zeigt die Bankseite", 1, nachgeladen)
    }

    @Test
    fun passwortOhneAntwort() {
        zeige(KontoBlatt.PASSWORT)
        schreibe("Neues Passwort", "tennis-2026")
        schreibe("Passwort wiederholen", "tennis-2026")
        tippe("Speichern")
        bleibtBeimNamen("Speichern", PasswortTexte.PASSWORT_OFFEN)
        assertEquals("dahinter steht nichts dazu", 0, nachgeladen)
    }

    /** Was schon hier auffaellt, geht nicht ins Netz und steht am Feld. */
    @Test
    fun passwortRegelnStehenAmFeld() {
        zeige(KontoBlatt.PASSWORT)
        schreibe("Neues Passwort", "tennis-2026")
        schreibe("Passwort wiederholen", "tennis-2027")
        tippe("Speichern")
        warte(1_500)
        assertEquals(0, antworten.size)
        compose.onNodeWithText(PasswortTexte.UNGLEICH).assertExists()
        schreibe("Passwort wiederholen", "tennis-2026")
        warte(300)
        compose.onNodeWithText(PasswortTexte.UNGLEICH).assertDoesNotExist()

        // "Zu kurz" haengt nicht an der Wiederholung.
        schreibe("Neues Passwort", "kurz")
        tippe("Speichern")
        warte(1_500)
        schreibe("Passwort wiederholen", "kurz")
        warte(300)
        compose.onNodeWithText(PasswortTexte.ZU_KURZ).assertExists()
        schreibe("Neues Passwort", "tennis-2026")
        warte(300)
        compose.onNodeWithText(PasswortTexte.ZU_KURZ).assertDoesNotExist()
    }

    @Test
    fun kuendigenOhneAntwort() {
        zeige(KontoBlatt.LOESCHEN)
        tippe(Kuendigung.ABSENDEN)
        tippe(Kuendigung.BESTAETIGEN)
        bleibtBeimNamen(Kuendigung.ABSENDEN, KontoLogik.KUENDIGEN_OFFEN)
    }

    /** Der Grund schickt zum Nachsehen: Er kommt erst, wenn dort der neue Stand steht. */
    @Test
    fun ohneAntwortKommtDerGrundErstNachDemNeuenStand() {
        val laeuft = Job()
        ladung = laeuft
        zeige(KontoBlatt.LOESCHEN)
        tippe(Kuendigung.ABSENDEN)
        tippe(Kuendigung.BESTAETIGEN)
        ohneAntwort()
        assertEquals(1, nachgeladen)
        compose.onNodeWithText(KontoLogik.KUENDIGEN_OFFEN).assertDoesNotExist()
        knopf(Kuendigung.ABSENDEN).assertIsNotEnabled()
        compose.runOnUiThread { laeuft.complete() }
        compose.waitForIdle()
        warte(1_500)
        compose.onNodeWithText(KontoLogik.KUENDIGEN_OFFEN).assertExists()
    }

    @Test
    fun zuruecknehmenOhneAntwort() {
        zeige(KontoBlatt.LOESCHEN, EINGEREICHT)
        tippe(Kuendigung.ZURUECKNEHMEN)
        tippe(Kuendigung.ZURUECKNEHMEN_BESTAETIGEN)
        bleibtBeimNamen(Kuendigung.ZURUECKNEHMEN, KontoLogik.ZURUECKNEHMEN_OFFEN)
    }

    @Test
    fun loeschenOhneAntwort() {
        zeige(KontoBlatt.LOESCHEN, OHNE_MITGLIEDSCHAFT)
        schreibe("Nachname", "Meier")
        tippe(KontoLoeschen.ABSENDEN)
        tippe(KontoLoeschen.BESTAETIGEN)
        bleibtBeimNamen(KontoLoeschen.ABSENDEN, KontoLogik.LOESCHEN_OFFEN)
        assertEquals("angemeldet bleibt man", 0, geloescht)
    }

    // ---- Kuendigung und Loeschen -------------------------------------------------------------

    /** Das Blatt bleibt und sagt, was gilt. Dass dahinter schon "eingereicht" steht, macht aus dem Knopf keinen anderen. */
    @Test
    fun nachDerKuendigungStehtDasErgebnisImBlatt() {
        zeige(KontoBlatt.LOESCHEN)
        tippe(Kuendigung.ABSENDEN)
        tippe(Kuendigung.BESTAETIGEN)
        antworte(Ergebnis.erfolg(Kuendigung.EINGEREICHT))
        inhalt = EINGEREICHT
        warte(300)
        knopf(Kuendigung.ABSENDEN).assertIsNotEnabled()
        compose.onNodeWithText(Kuendigung.ZURUECKNEHMEN).assertDoesNotExist()
        warte(400)
        compose.onNodeWithText(Kuendigung.EINGEREICHT).assertExists()
        compose.onNode(hasText(Kuendigung.ABSENDEN) and hasClickAction()).assertDoesNotExist()
        compose.onNode(hasText(Kuendigung.ZURUECKNEHMEN) and hasClickAction()).assertDoesNotExist()
        assertEquals(1, nachgeladen)
        assertEquals(0, zu)
        assertTrue(gemeldet.isEmpty())
    }

    /** Abgemeldet wird erst, wenn der Knopf es gezeigt hat: Sonst verschwaende die Seite unter dem Haken. */
    @Test
    fun geloeschtMeldetErstNachDemHakenAb() {
        zeige(KontoBlatt.LOESCHEN, OHNE_MITGLIEDSCHAFT)
        schreibe("Nachname", "Meier")
        tippe(KontoLoeschen.ABSENDEN)
        tippe(KontoLoeschen.BESTAETIGEN)
        antworte(Ergebnis.erfolg(KontoLoeschen.GELOESCHT))
        warte(450)
        assertEquals(0, geloescht)
        warte(200)
        assertEquals(1, geloescht)
        compose.onNodeWithText(KontoLoeschen.GELOESCHT).assertExists()
        warte(2_000)
        assertEquals(1, geloescht)
    }

    @Test
    fun geloeschtMeldetAuchAbWennJemandVorherSchliesst() {
        zeige(KontoBlatt.LOESCHEN, OHNE_MITGLIEDSCHAFT)
        schreibe("Nachname", "Meier")
        tippe(KontoLoeschen.ABSENDEN)
        tippe(KontoLoeschen.BESTAETIGEN)
        antworte(Ergebnis.erfolg(KontoLoeschen.GELOESCHT))
        warte(100)
        compose.runOnUiThread { blatt.zurueck() }
        compose.waitForIdle()
        warte(64)
        assertEquals(1, zu)
        assertEquals(1, geloescht)
        assertEquals(listOf(KontoLoeschen.GELOESCHT to false), gemeldet)
    }

    /** Ohne Stand weiss niemand, ob schon gekuendigt ist: Das Blatt bietet nichts an, bis er da ist. */
    @Test
    fun ohneStandLaesstSichNichtKuendigen() {
        veraltet = true
        zeige(KontoBlatt.LOESCHEN)
        fun ohneAngebot() {
            compose.onNodeWithText(Kuendigung.ABSENDEN).assertDoesNotExist()
            feld("Schließen").assertIsEnabled()
        }
        ohneAngebot()
        inhalt = KontoBeispiel.inhalt.copy(profil = Abschnitt.Fehler(KEIN_NETZ))
        veraltet = false
        compose.waitForIdle()
        warte(64)
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        ohneAngebot()
        inhalt = EINGEREICHT
        compose.waitForIdle()
        warte(64)
        knopf(Kuendigung.ZURUECKNEHMEN).assertIsEnabled()
    }

    // ---- Einwilligungen (TCM-172) -----------------------------------------------------------------

    @Test
    fun sichernBehaeltAndereEingaben() {
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"))
        schreibe("Trikotname", "MEIER")
        schreibe("Allergien", "Nüsse")
        compose.onAllNodesWithText("Sichern")[0].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        assertEquals("trikot=MEIER", antworten.single().first)
        // Auch waehrenddessen darf man weitertippen.
        schreibe("Allergien", "Nüsse, Bienen")
        inhalt = mitTexten("MEIER", "alt")
        antworte(Ergebnis.erfolg("Gespeichert."))
        warte(200)
        feld("Trikotname").assertTextContains("MEIER")
        feld("Allergien").assertTextContains("Nüsse, Bienen")
        assertEquals(1, nachgeladen)
        compose.onAllNodesWithText("Sichern")[0].assertIsNotEnabled()
        compose.onAllNodesWithText("Sichern")[1].assertIsEnabled()
    }

    @Test
    fun sichernFehlerStehtAmFeldUndBehaeltAlles() {
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"))
        schreibe("Trikotname", "MEIER")
        schreibe("Allergien", "Nüsse")
        compose.onAllNodesWithText("Sichern")[0].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        antworte(Ergebnis.fehler("Das ist zu lang."))
        warte(200)
        compose.onNodeWithText("Das ist zu lang.").assertExists()
        feld("Trikotname").assertTextContains("MEIER")
        feld("Allergien").assertTextContains("Nüsse")
        // Der andere Text hat damit nichts zu tun.
        schreibe("Allergien", "Pollen")
        compose.onNodeWithText("Das ist zu lang.").assertExists()
        schreibe("Trikotname", "MEI")
        warte(200)
        compose.onNodeWithText("Das ist zu lang.").assertDoesNotExist()
    }

    private fun sichern(nr: Int, r: Ergebnis) {
        compose.onAllNodesWithText("Sichern")[nr].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        antworte(r)
        warte(200)
    }

    /** Jede Einwilligung ist fuer sich gescheitert: Der Grund der einen verschwindet nicht mit der anderen. */
    @Test
    fun jedeEinwilligungBehaeltIhrenGrund() {
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"))
        schreibe("Trikotname", "MEIER")
        schreibe("Allergien", "Nüsse")
        sichern(0, Ergebnis.fehler("Das ist zu lang."))
        sichern(1, Ergebnis.fehler("Das geht nicht."))
        compose.onNodeWithText("Das ist zu lang.").assertExists()
        compose.onNodeWithText("Das geht nicht.").assertExists()
        sichern(1, Ergebnis.erfolg("Gespeichert."))
        compose.onNodeWithText("Das ist zu lang.").assertExists()
        compose.onNodeWithText("Das geht nicht.").assertDoesNotExist()
    }

    /** Vielleicht kam es an: Dann zeigt es der neue Stand und nicht mehr der Satz von vorhin. Kam es nicht an, bleibt er. */
    @Test
    fun ohneAntwortGiltDerGrundBisDasMerkmalSichAendert() {
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"))
        schreibe("Trikotname", "MEIER")
        schreibe("Allergien", "Nüsse")
        sichern(0, Ergebnis.fehler(KEIN_NETZ, ohneAntwort = true))
        inhalt = mitTexten("alt", "Nüsse")
        sichern(1, Ergebnis.erfolg("Gespeichert."))
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        inhalt = mitTexten("MEIER", "Nüsse")
        compose.waitForIdle()
        warte(200)
        compose.onNodeWithText(KEIN_NETZ).assertDoesNotExist()
        feld("Trikotname").assertTextContains("MEIER")
    }

    /** Umschalten darf man noch einmal. Neu geladen wird nicht: Ohne Netz stuende sonst nur noch der Ladefehler da. */
    @Test
    fun sichernOhneAntwortBehaeltAlles() {
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"))
        schreibe("Trikotname", "MEIER")
        compose.onAllNodesWithText("Sichern")[0].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        antworte(Ergebnis.fehler(KEIN_NETZ, ohneAntwort = true))
        warte(200)
        compose.onNodeWithText(KEIN_NETZ).assertExists()
        feld("Trikotname").assertTextContains("MEIER")
        assertEquals(0, nachgeladen)
        compose.onAllNodesWithText("Sichern")[0].assertIsEnabled()
    }

    /** Zurueck geht auch waehrend des Speicherns. Die Absage steht dann auf der Seite dahinter, ein Erfolg braucht keinen Satz. */
    @Test
    fun absageNachDemZurueckgehenStehtDahinter() {
        val server = Serverattrappe()
        val client = server.client()
        val modell = KontoModell(Kontodaten(client), Startdaten(client)).also { this.modell = it }
        val halter = object : ViewModelStoreOwner {
            override val viewModelStore = ViewModelStore()
        }
        fun sichernUndGehen() {
            offen = true
            compose.waitForIdle()
            warte(64)
            schreibe("Trikotname", "MEIER")
            compose.onAllNodesWithText("Sichern")[0].performSemanticsAction(SemanticsActions.OnClick)
            compose.waitForIdle()
            warte(64)
            feld("Zurück").performSemanticsAction(SemanticsActions.OnClick)
            compose.waitForIdle()
            warte(64)
            compose.onNodeWithText("Dahinter").assertExists()
            compose.runOnUiThread { halter.viewModelStore.clear() }
        }
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"), halter)
        sichernUndGehen()
        assertNull(modell.meldung.value)
        antworte(Ergebnis.fehler("Das ist zu lang."))
        assertEquals(false to "Das ist zu lang.", modell.meldung.value?.let { it.ok to it.text })
        assertEquals(1, antworten.size)

        modell.gemeldet()
        sichernUndGehen()
        antworte(Ergebnis.erfolg("Gespeichert."))
        assertEquals(2, antworten.size)
        assertNull(modell.meldung.value)
        compose.waitUntil { server.anfragen.isNotEmpty() }
        runBlocking { client.close() }
    }

    /** Die Seite blendet schon aus, da kommt die Absage: Dort laese sie niemand mehr. */
    @Test
    fun absageBeimAusblendenStehtDahinter() = beimAusblenden { modell, halter, _ ->
        compose.runOnUiThread {
            offen = false
            halter.viewModelStore.clear()
        }
        compose.waitForIdle()
        warte(64)
        assertEquals(false to "Das ist zu lang.", modell.meldung.value?.let { it.ok to it.text })
    }

    /** Nur ein anderer Tab: Kommt die Seite wieder, steht die Absage am Feld und nirgends sonst. */
    @Test
    fun absageImAnderenTabStehtNachDerRueckkehrAmFeld() = beimAusblenden { modell, _, leben ->
        compose.runOnUiThread { leben.currentState = Lifecycle.State.RESUMED }
        compose.waitForIdle()
        warte(200)
        compose.onNodeWithText("Das ist zu lang.").assertExists()
        feld("Trikotname").assertTextContains("MEIER")
        assertNull(modell.meldung.value)
    }

    private fun beimAusblenden(weiter: (KontoModell, ViewModelStoreOwner, LifecycleRegistry) -> Unit) {
        val client = Serverattrappe().client()
        val modell = KontoModell(Kontodaten(client), Startdaten(client)).also { this.modell = it }
        val halter = object : ViewModelStoreOwner, LifecycleOwner {
            override val viewModelStore = ViewModelStore()
            override val lifecycle = LifecycleRegistry(this)
        }
        compose.runOnUiThread { halter.lifecycle.currentState = Lifecycle.State.RESUMED }
        zeige(KontoBlatt.EINWILLIGUNGEN, mitTexten("alt", "alt"), halter)
        schreibe("Trikotname", "MEIER")
        compose.onAllNodesWithText("Sichern")[0].performSemanticsAction(SemanticsActions.OnClick)
        compose.waitForIdle()
        warte(64)
        compose.runOnUiThread { halter.lifecycle.currentState = Lifecycle.State.STARTED }
        compose.waitForIdle()
        antworte(Ergebnis.fehler("Das ist zu lang."))
        compose.onNodeWithText("Das ist zu lang.").assertDoesNotExist()
        assertNull(modell.meldung.value)
        weiter(modell, halter, halter.lifecycle)
        assertEquals(1, antworten.size)
        runBlocking { client.close() }
    }

    private fun mitProfil(neu: (MeinProfil) -> MeinProfil) = KontoBeispiel.inhalt.copy(profil = Abschnitt.Wert(neu(KontoBeispiel.profil)))

    private fun mitTexten(trikot: String, allergien: String) = KontoBeispiel.inhalt.copy(
        merkmale = Abschnitt.Wert(
            listOf("trikot" to ("Trikotname" to trikot), "allergien" to ("Allergien" to allergien)).map { (code, wert) ->
                MerkmalZeile(
                    code = code, name = wert.first, wertart = "text", textwert = wert.second, gesetztAm = "2026-05-01T10:00:00+00:00",
                    selbstAenderbar = true, darfIch = true,
                )
            },
        ),
    )

    private companion object {
        const val KEIN_NETZ = "Keine Verbindung zum Server."
        val EINGEREICHT = KontoBeispiel.inhalt.copy(
            profil = Abschnitt.Wert(
                KontoBeispiel.profil.copy(
                    mitgliedschaft = KontoBeispiel.profil.mitgliedschaft!!.copy(gekuendigtAm = "2026-10-01", ende = "2099-12-31"),
                ),
            ),
        )
        val OHNE_MITGLIEDSCHAFT = KontoBeispiel.inhalt.copy(
            profil = Abschnitt.Wert(KontoBeispiel.profil.copy(mitglied = false, mitgliedschaft = null)),
        )
    }
}
