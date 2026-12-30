package de.tcmuckensturm.kern

import java.time.Instant
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

/** Die Golden Files schreiben Zeitpunkte wie JavaScript mit "Z". Die Datenbank schreibt "+00:00", dafuer gibt es einen eigenen Leser. */
class ZeitTest {
    @Test
    fun `Zeitpunkte der Datenbank lesen sich wie die von JavaScript`() {
        assertEquals(Instant.ofEpochSecond(1_784_133_059), Zeit.datum("2026-07-15T16:30:59+00:00"))
        val texte = listOf(
            "2026-01-15T07:00:00", "2026-03-29T01:00:00", "2026-10-25T00:30:00", "2024-02-29T23:59:59", "2026-12-31T23:00:00",
            // Unsinn
            "2026-02-30T10:00:00", "2025-02-29T10:00:00", "2026-13-01T10:00:00", "2026-07-15T24:00:00", "2026-07-15T1x:00:00",
        )
        for (t in texte) assertEquals(Zeit.datum("${t}Z"), Zeit.datum("$t+00:00"), t)
    }
}
