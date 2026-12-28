package de.tcmuckensturm.app.bildschirme.verein

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.navigation.compose.rememberNavController
import androidx.test.ext.junit.runners.AndroidJUnit4
import de.tcmuckensturm.app.theme.TcmTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class VereinTabTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    private lateinit var zustand: VereinZustand

    private fun zeige() {
        compose.runOnUiThread {
            compose.activity.setContent {
                TcmTheme { VereinTab(rememberNavController(), vereinOffen = true, zuTab = {}) { zustand = LocalVereinZustand.current } }
            }
        }
        compose.waitForIdle()
    }

    /** GetraenkeModell uebersteht den Wechsel zu Dunkel. Es legte sonst weiter in einen Korb, den niemand mehr sieht. */
    @Test
    fun derKorbUeberstehtDenNeuaufbau() {
        zeige()
        val vorher = zustand
        vorher.korb = mapOf("bier" to 2)
        compose.activityRule.scenario.recreate()
        zeige()
        assertEquals(mapOf("bier" to 2), zustand.korb)
        assertSame(vorher, zustand)
    }
}
