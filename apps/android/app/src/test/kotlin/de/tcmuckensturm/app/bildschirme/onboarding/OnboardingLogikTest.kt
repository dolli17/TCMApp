package de.tcmuckensturm.app.bildschirme.onboarding

import de.tcmuckensturm.app.daten.Zustimmung
import de.tcmuckensturm.kern.MandatVorschau
import de.tcmuckensturm.kern.Profil
import de.tcmuckensturm.kern.OnboardingSchrittKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Die Ansichtslogik des Onboardings: Faelle aus OnboardingTests.swift (dort
 * aus daten.ts und onboarding.tsx). Die Schritte und was Pflicht ist, kommen
 * aus mein_onboarding; die App ordnet nur ein.
 */
class OnboardingLogikTest {
    @Test
    fun mobilKorrigiertGemeinsamenKontaktfehler() {
        val fehlt = Profil.Fehler("telefon", "Bitte Telefon oder Mobil angeben.")
        assertNull(OnboardingLogik.restfehler(fehlt, "mobil", "0171"))
        assertEquals(fehlt, OnboardingLogik.restfehler(fehlt, "mobil", " "))
        assertEquals(fehlt, OnboardingLogik.restfehler(fehlt, "ort", "Ort"))
    }

    private val gueltig = mapOf(
        "vorname" to "Nora", "nachname" to "Neumitglied", "titel" to "", "geburtsdatum" to "19.09.1992", "geschlecht" to "weiblich",
        "strasse" to "Hauptstr. 1", "plz" to "70372", "ort" to "Stuttgart", "telefon" to "", "mobil" to "0170 1234567",
    )
    private val kind = OnboardingBeispiel.kind

    @Test
    fun stammdatenGueltig() {
        assertEquals(OnboardingLogik.Pruefung.Ok("1992-09-19"), OnboardingLogik.pruefeStammdaten(gueltig, heute = "2026-10-29"))
    }

    @Test
    fun stammdatenNennenDasFeld() {
        val faelle = listOf(
            listOf("vorname", " ", "vorname", "Vorname fehlt."),
            listOf("nachname", "", "nachname", "Nachname fehlt."),
            listOf("geburtsdatum", "", "geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben."),
            listOf("geburtsdatum", "31.02.2000", "geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben."),
            listOf("geburtsdatum", "01.01.85", "geburtsdatum", "Das Geburtsdatum liegt in der Zukunft. Bitte das Jahr vierstellig angeben."),
            listOf("geburtsdatum", "01.01.1899", "geburtsdatum", "Bitte ein gültiges Geburtsdatum angeben."),
            listOf("geschlecht", "", "geschlecht", "Bitte das Geschlecht wählen."),
            listOf("strasse", "", "strasse", "Straße fehlt."),
            listOf("plz", "", "plz", "Postleitzahl fehlt."),
            listOf("ort", "", "ort", "Ort fehlt."),
            listOf("mobil", "", "telefon", "Bitte Telefon oder Mobil angeben."),
        )
        for ((feld, wert, erwartet, meldung) in faelle) {
            assertEquals(
                "$feld=$wert",
                OnboardingLogik.Pruefung.Fehler(Profil.Fehler(erwartet, meldung)),
                OnboardingLogik.pruefeStammdaten(gueltig + (feld to wert), heute = "2026-10-29"),
            )
        }
    }

    /** Die Werte des Enums geschlecht, nicht mehr male/female. */
    @Test
    fun geschlechter() {
        assertEquals(listOf("weiblich", "maennlich", "divers"), OnboardingLogik.geschlechter.map { it.first })
    }

    @Test
    fun stammdatenWerteAusDemProfil() {
        val w = OnboardingLogik.stammdatenWerte(kind.profil)
        assertEquals(OnboardingLogik.stammdatenFelder, w.keys.toList())
        assertEquals("19.09.2014", w["geburtsdatum"])
        assertEquals("maennlich", w["geschlecht"])
        assertEquals("", w["telefon"])
    }

    @Test
    fun datum() {
        assertEquals("29.09.2026", OnboardingLogik.isoZuDeutsch("2026-09-29"))
        assertEquals("29.09.2026", OnboardingLogik.isoZuDeutsch("2026-09-29T10:00:00+00:00"))
        assertEquals("", OnboardingLogik.isoZuDeutsch(null))
        assertEquals("2026-09-29", OnboardingLogik.deutschZuIso("29.09.2026"))
        assertEquals("2026-09-29", OnboardingLogik.deutschZuIso("29.9.26"))
        assertEquals("2026-09-29", OnboardingLogik.deutschZuIso(" 2026-09-29 "))
        assertNull(OnboardingLogik.deutschZuIso("29.02.2026"))
        assertNull(OnboardingLogik.deutschZuIso("29.09.026"))
        assertNull(OnboardingLogik.deutschZuIso("gestern"))
        // Datumswaehler: Mitternacht UTC hin und zurueck
        val ms = OnboardingLogik.millis("19.09.2014")!!
        assertEquals(1411084800000L, ms)
        assertEquals("19.09.2014", OnboardingLogik.deutsch(ms))
        assertNull(OnboardingLogik.millis("31.02.2014"))
    }

    @Test
    fun aktuellerSchritt() {
        // Ohne Wahl der erste offene Pflichtschritt, mit Wahl dieser.
        assertEquals(OnboardingLogik.Stelle(OnboardingSchrittKey.STAMMDATEN, 1), OnboardingLogik.aktuell(null, kind))
        assertEquals(6, OnboardingLogik.aktuell(OnboardingSchrittKey.TENNIS, kind).index)
        val einrichtung = OnboardingLogik.fortschritt(kind.schritte, 1)
        assertEquals("Konto einrichten · Schritt 2 von 5", einrichtung.titel)
        assertEquals(0.4f, einrichtung.anteil)
        val freiwillig = OnboardingLogik.fortschritt(kind.schritte, 5)
        assertEquals("Freiwillige Angaben · Schritt 1 von 3", freiwillig.titel)
        assertEquals(1f / 3, freiwillig.anteil)
        // Alles Pflichtige erledigt: der letzte Schritt vor der Freischaltung.
        val fertig = OnboardingBeispiel.erledigt(
            kind,
            OnboardingSchrittKey.STAMMDATEN, OnboardingSchrittKey.RECHTLICHES, OnboardingSchrittKey.NOTFALLKONTAKT, OnboardingSchrittKey.MANDAT,
        )
        assertEquals(OnboardingLogik.Stelle(OnboardingSchrittKey.MANDAT, 4), OnboardingLogik.aktuell(null, fertig))
    }

    /** Nach dem Mandat schaltet onboarding_abschliessen frei; danach kein Weg zurueck in die Pflicht. */
    @Test
    fun letzterVorAbschluss() {
        assertEquals(4, OnboardingLogik.letzterVorAbschluss(kind.schritte))
        assertEquals(0, OnboardingLogik.ersterErreichbarer(kind.schritte, freigeschaltet = false))
        assertEquals(5, OnboardingLogik.ersterErreichbarer(kind.schritte, freigeschaltet = true))
        // Ohne Mandat (etwa wenn kein Beitrag faellig ist) endet die Pflicht frueher.
        val ohneMandat = kind.schritte.filter { it.key != OnboardingSchrittKey.MANDAT }
        assertEquals(3, OnboardingLogik.letzterVorAbschluss(ohneMandat))
        // Nur freiwillige Schritte: alles ist nach der Freischaltung.
        val nurFreiwillig = kind.schritte.filter { it.key in setOf(OnboardingSchrittKey.TENNIS, OnboardingSchrittKey.EINSTELLUNGEN) }
        assertEquals(-1, OnboardingLogik.letzterVorAbschluss(nurFreiwillig))
        assertEquals(0, OnboardingLogik.ersterErreichbarer(nurFreiwillig, freigeschaltet = true))
    }

    /** Faellt der gewaehlte Schritt weg (anderes Geburtsdatum, anderer Beitrag), der erste. */
    @Test
    fun gewaehlterSchrittFaelltWeg() {
        val z = kind.copy(onboarding = kind.onboarding.copy(schritte = kind.schritte.filter { it.key != OnboardingSchrittKey.NOTFALLKONTAKT }))
        assertEquals(OnboardingLogik.Stelle(OnboardingSchrittKey.PASSWORT, 0), OnboardingLogik.aktuell(OnboardingSchrittKey.NOTFALLKONTAKT, z))
        // Ganz ohne Schritte: die Stammdaten.
        val leer = kind.copy(onboarding = kind.onboarding.copy(schritte = emptyList()))
        assertEquals(OnboardingSchrittKey.STAMMDATEN, OnboardingLogik.aktuell(null, leer).key)
    }

    /** Die Seite "freigeschaltet" nennt die freiwilligen Schritte nach dem Mandat. */
    @Test
    fun freiwilligeSchritte() {
        val f = OnboardingLogik.freiwillige(kind)
        assertEquals(listOf(OnboardingSchrittKey.EINWILLIGUNGEN, OnboardingSchrittKey.TENNIS, OnboardingSchrittKey.EINSTELLUNGEN), f.map { it.key })
        assertEquals("Fotos und Veröffentlichung", f[0].unterzeile)
        assertEquals("LK und nuLiga-ID", f[1].unterzeile)
        assertEquals("E-Mails und Mitteilungen", f[2].unterzeile)
        assertEquals("Freiwillige Angaben", OnboardingLogik.freiwillige(kind.copy(merkmale = emptyList()))[0].unterzeile)

    }

    @Test
    fun notfallAusDemProfil() {
        assertEquals(OnboardingLogik.Notfall("", "", ""), OnboardingLogik.notfall(kind.profil))
        val p = kind.profil.copy(notfallName = "Opa", notfallBeziehung = "Großvater")
        assertEquals(OnboardingLogik.Notfall("Opa", "", "Großvater"), OnboardingLogik.notfall(p))
    }

    @Test
    fun texte() {
        assertEquals("Ich akzeptiere die Satzung.", OnboardingLogik.zustimmungstext("satzung", "Satzung"))
        assertEquals(
            "Ich habe die Datenschutzerklärung zur Kenntnis genommen.",
            OnboardingLogik.zustimmungstext("datenschutz", "Datenschutzerklärung"),
        )
        assertEquals(
            "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Freiwillig – du kannst den Schritt überspringen.",
            OnboardingLogik.einleitung(OnboardingSchrittKey.NOTFALLKONTAKT),
        )
        // Nur die Texte, die das Web unter eigener Adresse zeigt (RECHTSTEXT_PFAD).
        assertEquals("/satzung", OnboardingLogik.rechtstextPfad("satzung"))
        assertEquals("/beitragsordnung", OnboardingLogik.rechtstextPfad("beitragsordnung"))
        assertEquals("/datenschutz", OnboardingLogik.rechtstextPfad("datenschutz"))
        assertEquals(null, OnboardingLogik.rechtstextPfad("hausordnung"))
        val d = Zustimmung("satzung", "Satzung", 1)
        assertEquals("Fassung 1", OnboardingLogik.fassung(d))
        assertEquals("Fassung – · bereits zugestimmt", OnboardingLogik.fassung(d.copy(fassung = null, offen = false)))
    }

    /**
     * N-d (Teil 22): Das Mandat laesst sich nur mit Vorschau, `moeglich` und
     * Mandatstext erteilen; sonst der Satz aus dem Web, der Knopf gesperrt.
     */
    @Test
    fun mandatEinrichtbarUndSatz() {
        val m = MandatVorschau(true, "aus der Datenbank")
        assertEquals("aus der Datenbank", OnboardingLogik.mandatstext(m))
        assertTrue(OnboardingLogik.mandatEinrichtbar(m))
        assertFalse(OnboardingLogik.mandatEinrichtbar(m.copy(moeglich = false)))
        assertFalse(OnboardingLogik.mandatEinrichtbar(m.copy(mandatstext = null)))
        assertFalse(OnboardingLogik.mandatEinrichtbar(m.copy(mandatstext = " ")))
        assertFalse(OnboardingLogik.mandatEinrichtbar(null))
        // Einen Text erfindet die App nicht.
        assertEquals("", OnboardingLogik.mandatstext(m.copy(mandatstext = " ")))
        assertEquals("", OnboardingLogik.mandatstext(null))
        assertEquals(
            "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand.",
            OnboardingLogik.LASTSCHRIFT_FEHLT,
        )
    }

    @Test
    fun mailbenachrichtigung() {
        val optionen = listOf("alle", "wichtige", "keine")
        assertEquals("wichtige", OnboardingLogik.mailWert(null, optionen))
        assertEquals("alle", OnboardingLogik.mailWert("alle", optionen))
        assertEquals("wichtige", OnboardingLogik.mailWert("quatsch", optionen))
        // Noch nichts gesetzt: speichern, auch wenn die Vorgabe bleibt.
        assertTrue(OnboardingLogik.mailSpeichern("wichtige", null))
        assertFalse(OnboardingLogik.mailSpeichern("alle", "alle"))
        assertTrue(OnboardingLogik.mailSpeichern("keine", "alle"))
    }
}
