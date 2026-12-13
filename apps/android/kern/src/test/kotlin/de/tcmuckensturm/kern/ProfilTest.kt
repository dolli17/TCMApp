package de.tcmuckensturm.kern

import java.time.LocalDate
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

/**
 * Stammdaten (schemas.test.ts, profil.test.ts), Tennis (tennisAngaben.test.ts)
 * sowie Kuendigung und Konto loeschen (kontoloeschung.test.ts), wie KontoTests.swift.
 */
class ProfilTest {
    private val heute = LocalDate.parse("2026-12-10")
    private val gueltig = mapOf(
        "vorname" to "Anna", "nachname" to "Meier", "titel" to "", "telefon" to "",
        "mobil" to "0170 1234567", "strasse" to "Bahnhofstr. 20", "plz" to "70376", "ort" to "Stuttgart",
    )

    private fun mit(feld: String, wert: String) = gueltig + (feld to wert)

    private fun pruefen(w: Map<String, String?>) = Profil.pruefen(w, heute)

    @Test
    fun `nimmt vollstaendigen Datensatz an`() {
        assertNull(pruefen(gueltig))
        assertNull(pruefen(gueltig + listOf("mobil", "strasse", "plz", "ort").associateWith { "" }))
    }

    @Test
    fun `besteht auf Vor- und Nachname`() {
        assertEquals(Profil.Fehler("vorname", "Der Vorname fehlt oder ist zu lang."), pruefen(mit("vorname", "   ")))
        assertEquals(Profil.Fehler("nachname", "Der Nachname fehlt oder ist zu lang."), pruefen(mit("nachname", "a".repeat(101))))
    }

    @Test
    fun laengen() {
        assertNull(pruefen(mit("telefon", "1".repeat(50))))
        assertEquals(Profil.Fehler("telefon", "Höchstens 50 Zeichen."), pruefen(mit("telefon", "1".repeat(51))))
        assertEquals("Höchstens 200 Zeichen.", pruefen(mit("strasse", "a".repeat(201)))?.meldung)
        assertEquals("Höchstens 20 Zeichen.", pruefen(mit("plz", "1".repeat(21)))?.meldung)
    }

    @Test
    fun `Auswahl, Datum und Staatsangehoerigkeit`() {
        assertNull(pruefen(mit("geschlecht", "divers") + ("anrede" to "keine")))
        assertEquals("Bitte ein Geschlecht wählen.", pruefen(mit("geschlecht", "female"))?.meldung)
        assertEquals("Bitte eine Anrede wählen.", pruefen(mit("anrede", "Herr"))?.meldung)
        assertNull(pruefen(mit("geburtsdatum", "2010-02-28")))
        assertEquals("Bitte ein Datum angeben.", pruefen(mit("geburtsdatum", "2010-02-30"))?.meldung)
        assertEquals("Das Geburtsdatum liegt in der Zukunft.", pruefen(mit("geburtsdatum", "2026-12-11"))?.meldung)
        assertNull(pruefen(mit("staatsangehoerigkeit", "de")))
        assertEquals(
            "Die Staatsangehörigkeit braucht zwei Buchstaben, etwa DE.",
            pruefen(mit("staatsangehoerigkeit", "DEU"))?.meldung,
        )
    }

    @Test
    fun `Notfallkontakt nur als Paar`() {
        assertEquals(
            Profil.Fehler("notfall_telefon", Profil.NOTFALL_PAAR_TEXT),
            pruefen(mit("notfall_name", "Eva")),
        )
        assertEquals("notfall_name", pruefen(mit("notfall_telefon", "0711 1"))?.feld)
        assertNull(pruefen(gueltig + mapOf("notfall_name" to "Eva", "notfall_telefon" to "0711 1")))
    }

    @Test
    fun `erster Fehler in Schema-Reihenfolge`() {
        assertEquals("vorname", pruefen(mit("plz", "1".repeat(30)) + ("vorname" to ""))?.feld)
    }

    @Test
    fun profilAenderung() {
        assertEquals(emptyMap<String, String?>(), Profil.profilAenderung(mit("ort", " Stuttgart "), gueltig))
        assertEquals(mapOf("ort" to "Ludwigsburg"), Profil.profilAenderung(mit("ort", "  Ludwigsburg "), gueltig))
        // Leer wird null: person_aendern leert dann das Feld.
        assertEquals(mapOf("mobil" to null), Profil.profilAenderung(mit("mobil", ""), gueltig))
        assertEquals(mapOf("staatsangehoerigkeit" to "AT"), Profil.profilAenderung(mapOf("staatsangehoerigkeit" to "at"), gueltig))
        // Fehlt ein Feld in der Eingabe, bleibt es unberuehrt.
        assertEquals(emptyMap<String, String?>(), Profil.profilAenderung(mapOf("vorname" to "Anna"), gueltig))
        // Ein Notfallfeld zieht das andere mit.
        val bisher = gueltig + mapOf("notfall_name" to "Eva", "notfall_telefon" to "0711 1")
        assertEquals(
            mapOf("notfall_name" to "Eva Meier", "notfall_telefon" to "0711 1"),
            Profil.profilAenderung(mapOf("notfall_name" to "Eva Meier"), bisher),
        )
    }

    @Test
    fun speichern() {
        assertEquals(Profil.Speichern.NichtsGeaendert, Profil.speichern(gueltig, gueltig))
        assertEquals(Profil.Speichern.Senden(mapOf("ort" to "Ulm")), Profil.speichern(mit("ort", "Ulm"), gueltig))
        assertEquals("vorname", (Profil.speichern(mit("vorname", ""), gueltig) as Profil.Speichern.Fehlerhaft).fehler.feld)
    }

    @Test
    fun tennis() {
        assertEquals(Profil.Tennis.Ok("LK14,5", "123"), Profil.tennisEingabePruefen(" lk 14.5 ", " 123 "))
        assertEquals(Profil.Tennis.Ok("LK3,0", null), Profil.tennisEingabePruefen("3", ""))
        assertEquals(Profil.Tennis.Ok(null, null), Profil.tennisEingabePruefen(null, null))
        assertEquals(Profil.Tennis.Ok("LK14,5", null), Profil.tennisEingabePruefen("14,50", null))
        assertEquals(Profil.Tennis.Fehler(Lk.TEXT_BEREICH), Profil.tennisEingabePruefen("26", null))
        assertEquals(Profil.Tennis.Fehler(Lk.TEXT_BEREICH), Profil.tennisEingabePruefen("gut", null))
        assertEquals(Profil.Tennis.Fehler(Lk.TEXT_NACHKOMMA), Profil.tennisEingabePruefen("14,55", null))
        assertEquals(Profil.Tennis.Fehler(Profil.NULIGA_ID_FEHLER), Profil.tennisEingabePruefen(null, "1".repeat(41)))
        assertEquals("LK14,5 · nuLiga 123", Profil.tennisKurzfassung("LK14,5", "123"))
        assertEquals("Noch keine Angaben", Profil.tennisKurzfassung(" ", null))
    }

    @Test
    fun `Kuendigung pruefen`() {
        assertEquals(Kuendigung.Eingabe.Ok(null), Kuendigung.pruefen("   "))
        assertEquals(Kuendigung.Eingabe.Ok(null), Kuendigung.pruefen(null))
        assertEquals(Kuendigung.Eingabe.Ok("Ich ziehe weg."), Kuendigung.pruefen("  Ich ziehe weg. "))
        assertEquals(Kuendigung.Eingabe.Ok("a".repeat(500)), Kuendigung.pruefen("a".repeat(500)))
        assertEquals(Kuendigung.Eingabe.Fehler(Kuendigung.GRUND_ZU_LANG), Kuendigung.pruefen("a".repeat(501)))
    }

    @Test
    fun `Kuendigung Stand`() {
        val heute = "2026-12-10"
        assertNull(Kuendigung.stand(null, heute))
        val laeuft = MeineMitgliedschaft(beginn = "2020-01-01")
        assertEquals(Kuendigung.Stand(Kuendigung.StandArt.LAEUFT, "Nicht gekündigt", false, true), Kuendigung.stand(laeuft, heute))
        val eingereicht = laeuft.copy(ende = "2026-12-31", gekuendigtAm = "2026-12-01T10:00:00Z")
        assertEquals(
            Kuendigung.Stand(
                Kuendigung.StandArt.EINGEREICHT,
                "Kündigung zum 31.12.2026 eingereicht, der Vorstand bestätigt sie noch", true, false,
            ),
            Kuendigung.stand(eingereicht, heute),
        )
        val bestaetigt = eingereicht.copy(kuendigungBestaetigtAm = "2026-12-05T10:00:00Z")
        assertEquals("Kündigung zum 31.12.2026 vom Vorstand bestätigt", Kuendigung.stand(bestaetigt, heute)?.text)
        assertEquals("Mitgliedschaft endet am 31.12.2026", Kuendigung.stand(laeuft.copy(ende = "2026-12-31"), heute)?.text)
        // Das Ende ist der letzte Tag: am 31.12. laeuft sie noch.
        assertEquals(Kuendigung.StandArt.BESTAETIGT, Kuendigung.stand(bestaetigt, "2026-12-31")?.stand)
        assertEquals("Mitgliedschaft beendet am 31.12.2026", Kuendigung.stand(bestaetigt, "2027-01-01")?.text)
    }

    @Test
    fun `Konto loeschen pruefen`() {
        assertNull(KontoLoeschen.pruefen("  meier ", "Meier"))
        assertEquals(KontoLoeschen.BESTAETIGUNG_FALSCH, KontoLoeschen.pruefen("Meyer", "Meier"))
        assertEquals(KontoLoeschen.BESTAETIGUNG_FALSCH, KontoLoeschen.pruefen(null, "Meier"))
    }
}
