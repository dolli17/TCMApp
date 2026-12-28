package de.tcmuckensturm.app.push

import android.Manifest
import android.app.Application
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.daten.Antwort
import de.tcmuckensturm.app.daten.Pushdaten
import de.tcmuckensturm.app.start.LocalSitzung
import de.tcmuckensturm.app.start.Testsitzung
import de.tcmuckensturm.app.start.bis
import de.tcmuckensturm.app.start.bisText
import de.tcmuckensturm.app.start.zeigt
import de.tcmuckensturm.app.theme.TcmTheme
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf

/** Der Schalter zeigt, was der Server weiss - auch wenn dessen Antwort spaet oder gar nicht kommt. */
@RunWith(AndroidJUnit4::class)
class PushSchalterTest {
    @get:Rule val compose = createComposeRule()

    private val test by lazy { Testsitzung() }
    private val spaet = CountDownLatch(1)
    private var marke = "fcm-1"
    private var fcmBrichtAb = false
    private var seite by mutableStateOf(true)
    private val zentrale by lazy {
        val ordner = Files.createTempDirectory("schalter").toFile()
        val speicher = PreferenceDataStoreFactory.create(scope = test.scope) { File(ordner, "einstellungen.preferences_pb") }
        val quelle = object : Markenquelle {
            override suspend fun marke() = if (fcmBrichtAb) throw CancellationException("Task abgebrochen") else marke
            override suspend fun verwerfen() = Unit
        }
        PushZentrale(speicher, quelle, erlaubt = { true }, geraet = "Pixel")
    }

    @After
    fun schliessen() {
        spaet.countDown()
        test.schliessen()
    }

    private fun zeige() {
        shadowOf(ApplicationProvider.getApplicationContext<Application>()).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        compose.setContent {
            TcmTheme(dunkel = false) {
                CompositionLocalProvider(LocalSitzung provides test.sitzung) { if (seite) PushSchalter(zentrale = zentrale) }
            }
        }
    }

    private fun steht(an: Boolean) =
        compose.onNode(isToggleable()).fetchSemanticsNode().config[SemanticsProperties.ToggleableState] == ToggleableState(an)

    /** Die Arbeit laeuft weiter, die Uhr von Compose steht. */
    private fun ohneNeuesBild(arbeit: () -> Unit) {
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        arbeit()
        compose.mainClock.autoAdvance = true
    }

    /** Erst wenn `bedingung` gilt, und dann noch so lange, wie die App mit der Antwort zu tun haben kann. */
    private fun abwarten(bedingung: () -> Boolean = { true }) {
        val ende = System.currentTimeMillis() + 500
        compose.bis("abgewartet") {
            compose.mainClock.scheduler.runCurrent()
            bedingung() && System.currentTimeMillis() > ende
        }
    }

    private fun wartetAufAn() = compose.bis("Schalter an") { steht(an = true) }

    /** Der Server hatte das Geraet stillgelegt. Seine Antwort darauf kommt erst, als Push schon wieder an ist. */
    @Test
    fun spaeterStandVomOeffnen() {
        test.server.rpc("push_geraet_anmelden", Antwort.LEER)
        runBlocking { assertTrue(zentrale.anmelden(Pushdaten(test.client)).ok) }
        test.server.rpc("push_geraet_aktiv") {
            val erste = test.server.rpcs("push_geraet_aktiv").size == 1
            if (erste) check(spaet.await(20, TimeUnit.SECONDS))
            Antwort(200, "${!erste}")
        }
        zeige()
        compose.bis("Stand gefragt") { test.server.rpcs("push_geraet_aktiv").isNotEmpty() }
        compose.onNode(isToggleable()).performClick()
        wartetAufAn()
        spaet.countDown()
        abwarten()
        assertTrue(steht(an = true))
    }

    /** Dasselbe, bevor der Schalter neu gezeichnet wurde: Dann laeuft die Frage vom Oeffnen noch. */
    @Test
    fun spaeterStandVorDemNaechstenBild() {
        test.server.rpc("push_geraet_anmelden", Antwort.LEER)
        runBlocking { assertTrue(zentrale.anmelden(Pushdaten(test.client)).ok) }
        test.server.rpc("push_geraet_aktiv") {
            check(spaet.await(20, TimeUnit.SECONDS))
            Antwort(200, "false")
        }
        zeige()
        compose.bis("Stand gefragt") { test.server.rpcs("push_geraet_aktiv").isNotEmpty() }
        ohneNeuesBild {
            compose.onNode(isToggleable()).performSemanticsAction(SemanticsActions.OnClick)
            abwarten { test.server.rpcs("push_geraet_anmelden").size == 2 }
            spaet.countDown()
            abwarten()
        }
        compose.waitForIdle()
        assertTrue(steht(an = true))
    }

    /** Das Einschalten kam an, nur die Antwort nicht. */
    @Test
    fun ohneAntwortFragtErNach() {
        test.server.rpc("push_geraet_anmelden") { throw IOException("unexpected end of stream") }
        test.server.rpc("push_geraet_aktiv", "true")
        zeige()
        compose.onNode(isToggleable()).performClick()
        wartetAufAn()
    }

    /** Dasselbe, bevor der Schalter ueberhaupt neu gezeichnet wurde. */
    @Test
    fun ohneAntwortVorDemNaechstenBild() {
        test.server.rpc("push_geraet_anmelden") { throw IOException("unexpected end of stream") }
        test.server.rpc("push_geraet_aktiv", "true")
        zeige()
        ohneNeuesBild {
            compose.onNode(isToggleable()).performSemanticsAction(SemanticsActions.OnClick)
            abwarten { test.server.rpcs("push_geraet_anmelden").isNotEmpty() }
        }
        wartetAufAn()
    }

    /** Die alte Marke gilt, die neue lehnt der Server ab. Der Stand vom Oeffnen kommt mitten im Umschalten, als nur die neue gemerkt ist. */
    private fun neueMarkeWirdAbgelehnt() {
        test.server.rpc("push_geraet_anmelden", Antwort.LEER)
        runBlocking { assertTrue(zentrale.anmelden(Pushdaten(test.client)).ok) }
        test.server.rpc("push_geraet_aktiv") {
            check(spaet.await(20, TimeUnit.SECONDS))
            Antwort(200, "${"fcm-1" in it.text}")
        }
        test.server.rpc("push_geraet_anmelden") {
            spaet.countDown()
            Thread.sleep(300)
            Antwort(400, """{"code":"P0001","message":"Der Name des Geräts ist zu lang."}""")
        }
        marke = "fcm-2"
        zeige()
        compose.bis("Stand gefragt") { test.server.rpcs("push_geraet_aktiv").isNotEmpty() }
    }

    /** Der Grund bleibt stehen, und der Schalter zeigt die alte Marke. */
    private fun zeigtDieAlteMitGrund() {
        compose.bisText("Der Name des Geräts ist zu lang.")
        wartetAufAn()
        assertTrue(compose.zeigt("Der Name des Geräts ist zu lang."))
    }

    @Test
    fun ablehnungBleibtStehen() {
        neueMarkeWirdAbgelehnt()
        compose.onNode(isToggleable()).performClick()
        zeigtDieAlteMitGrund()
    }

    /** Dasselbe, wenn die App gleich nach dem Tippen in den Hintergrund geht: Dann laeuft die Frage vom Oeffnen weiter. */
    @Test
    fun ablehnungVorDemNaechstenBild() {
        neueMarkeWirdAbgelehnt()
        ohneNeuesBild {
            compose.onNode(isToggleable()).performSemanticsAction(SemanticsActions.OnClick)
            abwarten { test.server.rpcs("push_geraet_anmelden").size == 2 }
            abwarten()
        }
        zeigtDieAlteMitGrund()
    }

    /** Bricht Google das Holen der Marke ab, bleibt der Schalter bedienbar. */
    @Test
    fun abbruchVonFcmSperrtDenSchalterNicht() {
        test.server.rpc("push_geraet_anmelden", Antwort.LEER)
        zeige()
        fcmBrichtAb = true
        compose.onNode(isToggleable()).performClick()
        compose.waitForIdle()
        fcmBrichtAb = false
        compose.onNode(isToggleable()).performClick()
        wartetAufAn()
    }

    /** Das Ausschalten wartet noch auf die neue Marke, da ist die Seite schon zu. */
    @Test
    fun ausschaltenGiltAuchOhneSeite() {
        test.server.rpc("push_geraet_anmelden", Antwort.LEER)
        test.server.rpc("push_geraet_abmelden", Antwort.LEER)
        test.server.rpc("push_geraet_aktiv", "true")
        runBlocking { zentrale.anmelden(Pushdaten(test.client)) }
        zeige()
        wartetAufAn()
        test.server.rpc("push_geraet_anmelden") {
            check(spaet.await(20, TimeUnit.SECONDS))
            Antwort.LEER
        }
        marke = "fcm-2"
        test.scope.launch { zentrale.auffrischen(Pushdaten(test.client)) }
        compose.bis("neue Marke unterwegs") { test.server.rpcs("push_geraet_anmelden").size == 2 }
        compose.onNode(isToggleable()).performClick()
        compose.waitForIdle()
        seite = false
        compose.waitForIdle()
        spaet.countDown()
        compose.bis("neue Marke abgemeldet") { test.server.rpcs("push_geraet_abmelden").any { "fcm-2" in it.text } }
    }
}
