package de.tcmuckensturm.kern

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * TCM-111: Ida (minderjaehrig, eigener Zugang, Onboarding offen) blieb im
 * Schritt „Deine Daten“ haengen: jedes „Weiter“ endete mit „Deine Daten
 * ändert dein Elternteil.“ (private.darf_selbst). Dieselben Faelle wie
 * wartetAufElternteil in packages/core/src/onboarding.test.ts (Web, TCM-111).
 */
class WartetAufElternteilTest {
    private val idaId = "00000000-0000-4000-a000-000000000014"
    private val evaId = "00000000-0000-4000-a000-000000000007"
    private val vorgabe = listOf("plaetze_buchen", "getraenke", "veranstaltungen")
    private val ida = MeinOnboarding(
        personId = idaId,
        minderjaehrig = true,
        offeneRechtstexte = listOf("beitragsordnung", "datenschutz", "satzung"),
    )

    private fun wartet(o: MeinOnboarding = ida, wer: String? = idaId, erlaubt: List<String> = vorgabe) =
        Onboarding.wartetAufElternteil(o, wer, erlaubt)

    @Test fun `Kind, Einstellung wie ausgeliefert`() = assertTrue(wartet())

    @Test fun `Einstellung nicht lesbar`() = assertTrue(wartet(erlaubt = emptyList()))

    @Test fun `darf Daten aendern und Einwilligungen geben`() =
        assertFalse(wartet(erlaubt = vorgabe + listOf("daten_aendern", "einwilligungen")))

    @Test fun `darf Daten aendern, Rechtstexte offen`() = assertTrue(wartet(erlaubt = listOf("daten_aendern")))

    @Test fun `darf Daten aendern, keine Rechtstexte offen`() =
        assertFalse(wartet(ida.copy(offeneRechtstexte = emptyList()), erlaubt = listOf("daten_aendern")))

    @Test fun `nur Einwilligungen erlaubt`() =
        assertTrue(wartet(ida.copy(offeneRechtstexte = emptyList()), erlaubt = listOf("einwilligungen")))

    @Test fun `Onboarding abgeschlossen`() =
        assertFalse(wartet(ida.copy(abgeschlossenAm = "2026-12-15T10:00:00Z"), erlaubt = emptyList()))

    @Test fun volljaehrig() = assertFalse(wartet(ida.copy(minderjaehrig = false), erlaubt = emptyList()))

    @Test fun `Elternteil richtet das Konto des Kindes ein`() = assertFalse(wartet(wer = evaId, erlaubt = emptyList()))

    @Test fun `ohne angemeldete Person nie`() = assertFalse(wartet(wer = null, erlaubt = emptyList()))

    @Test fun texte() {
        assertEquals("Dein Elternteil richtet dein Konto ein", Onboarding.ELTERNTEIL_TITEL)
        assertEquals("Noch einmal prüfen", Onboarding.ELTERNTEIL_PRUEFEN)
        assertEquals("Dein Konto ist noch nicht eingerichtet.", Onboarding.ELTERNTEIL_NOCH_OFFEN)
    }
}
