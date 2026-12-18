package de.tcmuckensturm.app.start

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.KeinZugang
import de.tcmuckensturm.kern.ZugangsGrund
import org.junit.Assert.assertEquals
import org.junit.Test

/** Dieselben Faelle wie StartLogikTests der iOS-App. */
class StartLogikTest {
    @Test
    fun ohneSitzungZurAnmeldung() {
        assertEquals(StartZiel.Anmelden, StartLogik.ziel(angemeldet = false, ich = null))
        assertEquals(StartZiel.Anmelden, StartLogik.ziel(angemeldet = false, ich = Ich(zugang = true)))
    }

    @Test
    fun mitZugangInDieTabs() {
        assertEquals(StartZiel.Tabs, StartLogik.ziel(true, Ich(zugang = true)))
        // Ohne Mitgliedschaft auch: Buchen und Getraenke zeigen dann den Weg zum Antrag.
        assertEquals(StartZiel.Tabs, StartLogik.ziel(true, Ich(zugang = true, mitglied = false)))
    }

    @Test
    fun offenesOnboarding() {
        assertEquals(StartZiel.Onboarding, StartLogik.ziel(true, Ich(zugang = true, onboardingOffen = true)))
        // Das Thekengeraet hat kein Onboarding.
        assertEquals(StartZiel.Tabs, StartLogik.ziel(true, Ich(zugang = true, theke = true, onboardingOffen = true)))
    }

    @Test
    fun keinZugangMitGrund() {
        for (grund in ZugangsGrund.entries) {
            assertEquals(StartZiel.KeinZugang(grund), StartLogik.ziel(true, Ich(zugang = false, grund = grund.wert)))
        }
        assertEquals(StartZiel.KeinZugang(ZugangsGrund.UNBEKANNT), StartLogik.ziel(true, Ich(zugang = false, grund = "admin")))
        assertEquals(StartZiel.KeinZugang(ZugangsGrund.UNBEKANNT), StartLogik.ziel(true, Ich(zugang = false)))
    }

    @Test
    fun keinZugangGehtDemOnboardingVor() {
        assertEquals(
            StartZiel.KeinZugang(ZugangsGrund.GESPERRT),
            StartLogik.ziel(true, Ich(zugang = false, grund = "gesperrt", onboardingOffen = true)),
        )
    }

    @Test
    fun lesefehlerInDieTabs() {
        assertEquals(StartZiel.Tabs, StartLogik.ziel(angemeldet = true, ich = null))
    }

    @Test
    fun nachAbmeldenZurAnmeldung() {
        assertEquals(StartZiel.Anmelden, StartLogik.nachAbmelden(StartZiel.Tabs))
        assertEquals(StartZiel.Anmelden, StartLogik.nachAbmelden(StartZiel.Onboarding))
        assertEquals(StartZiel.Anmelden, StartLogik.nachAbmelden(StartZiel.Laden))
    }

    @Test
    fun keinZugangBleibtNachAbmelden() {
        val ziel = StartZiel.KeinZugang(ZugangsGrund.GESPERRT)
        assertEquals(ziel, StartLogik.nachAbmelden(ziel))
    }

    @Test
    fun keinZugangTexteWieInCore() {
        assertEquals("Kein Zugang mehr", KeinZugang.TITEL)
        assertEquals("Der Verein hat deinen Zugang gesperrt.", KeinZugang.text(ZugangsGrund.GESPERRT))
        assertEquals("Mit diesem Konto ist im Moment keine Anmeldung möglich.", KeinZugang.text(ZugangsGrund.UNBEKANNT))
        assertEquals(
            "Wenn das nicht stimmt oder du wieder einsteigen möchtest, melde dich beim Vorstand.",
            KeinZugang.KONTAKT,
        )
        // Den frueheren Grund "pausiert" (Kinderzugang, TCM-128) gibt es nicht mehr.
        assertEquals(ZugangsGrund.UNBEKANNT, ZugangsGrund.aus("pausiert"))
    }
}
