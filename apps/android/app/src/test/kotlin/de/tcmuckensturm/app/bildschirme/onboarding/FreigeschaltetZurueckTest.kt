package de.tcmuckensturm.app.bildschirme.onboarding

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.bildschirme.Knopfvorgang
import de.tcmuckensturm.app.push.PushSchalterAnsicht
import de.tcmuckensturm.app.theme.TcmTheme
import de.tcmuckensturm.kern.OnboardingSchrittKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Die Zurueck-Geste auf der Seite "freigeschaltet" fuehrt zum naechsten Schritt, statt die App zu schliessen. */
@RunWith(AndroidJUnit4::class)
class FreigeschaltetZurueckTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun zurueckFuehrtZumNaechstenSchritt() {
        val gefeiert = mutableListOf<OnboardingSchrittKey?>()
        compose.setContent {
            TcmTheme(dunkel = false) {
                OnboardingAnsicht(
                    stand = OnboardingStand(
                        OnboardingLaden.Da(OnboardingBeispiel.erwachsen),
                        OnboardingSchrittKey.EINWILLIGUNGEN,
                        freigeschaltet = true,
                        feiern = Knopfvorgang(),
                    ),
                    aktionen = OnboardingBeispiel.aktionen,
                    senden = { _, _, _ -> },
                    zurueck = {},
                    erneut = {},
                    webLink = { null },
                    abmelden = {},
                    pushSchalter = { PushSchalterAnsicht(an = false, beschreibung = it) },
                    gefeiert = { gefeiert += it },
                )
            }
        }
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
        assertEquals(listOf<OnboardingSchrittKey?>(null), gefeiert)
        assertFalse(compose.activity.isFinishing)
    }
}
