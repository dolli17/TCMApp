package de.tcmuckensturm.kern

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * Onboarding: Titel und naechster Schritt (onboarding.test.ts), der Leser
 * steht in LeserTest, die Titel prueft auch onboardingSchritte.json. Dazu die
 * IBAN (iban.test.ts), wie OnboardingTests.swift.
 */
class OnboardingTest {
    private fun schritt(k: String, pflicht: Boolean, erledigt: Boolean) =
        OnboardingSchritt(k, pflicht, erledigt, Onboarding.titel(k))

    @Test
    fun `Titel je Schluessel, unbekannt bleibt der Schluessel`() {
        assertEquals("Deine Daten", Onboarding.titel("stammdaten"))
        assertEquals("SEPA-Lastschriftmandat", Onboarding.titel("mandat"))
        assertEquals("Benachrichtigungen", Onboarding.titel("einstellungen"))
        assertEquals("neu", Onboarding.titel("neu"))
        assertEquals(OnboardingSchrittKey.entries.size, Onboarding.titel.size)
    }

    @Test
    fun naechsterPflichtschritt() {
        val o = MeinOnboarding(
            schritte = listOf(
                schritt("passwort", true, true),
                schritt("stammdaten", true, false),
                schritt("tennis", false, false),
            ),
        )
        assertEquals("stammdaten", Onboarding.naechsterPflichtschritt(o)?.schluessel)
        val fertig = o.copy(schritte = o.schritte.map { if (it.pflicht) it.copy(erledigt = true) else it })
        assertNull(Onboarding.naechsterPflichtschritt(fertig))
    }

    @Test
    fun `fehlende Stammdaten mit Feldern`() {
        val f = Onboarding.fehlendeStammdaten(MeinOnboarding(fehlendeStammdaten = listOf("Telefon", "PLZ", "Neu")))
        assertEquals(listOf("telefon", "mobil"), f[0].felder)
        assertEquals("Postleitzahl", f[1].bezeichnung)
        assertEquals(FehlendesStammdatum("Neu", "Neu", emptyList()), f[2])
    }

    @Test
    fun `Schluessel aus der Datenbank`() {
        assertEquals(OnboardingSchrittKey.MANDAT, OnboardingSchrittKey.aus("mandat"))
        assertNull(OnboardingSchrittKey.aus("sepa"))
        assertNull(OnboardingSchrittKey.aus(null))
        assertTrue(schritt("tennis", false, false).key == OnboardingSchrittKey.TENNIS)
        assertFalse(schritt("x", false, false).key != null)
    }

    @Test
    fun iban() {
        for (gut in listOf(
            "DE89370400440532013000", "DE89 3704 0044 0532 0130 00", "de89370400440532013000",
            "GB82WEST12345698765432", "AT611904300234573201", "CH9300762011623852957", "DE89-3704-0044-0532-0130-00",
        )) {
            assertTrue(Iban.istGueltig(gut), gut)
        }
        for (schlecht in listOf(
            "DE88370400440532013000", "DE00370400440532013000", "DE89370400440532010300",
            "DE8937040044053201300", "DE893704004405320130000", "", "keine iban", "1234567890",
        )) {
            assertFalse(Iban.istGueltig(schlecht), schlecht)
        }
        assertFalse(Iban.istGueltig(null))
        assertEquals("DE8937040044", Iban.normalisiert(" de89 3704-0044 "))
    }
}
