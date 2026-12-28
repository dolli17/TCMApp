package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.OnboardingSchrittKey
import de.tcmuckensturm.kern.Profil
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Der Onboarding-Assistent gegen nachgebaute Antworten: mein_onboarding lesen, je Schritt speichern, abschliessen. */
class OnboardingdatenServerTest : ServerTest() {
    private val daten by lazy { Onboardingdaten(client) }

    /** Kommt mit Status 200, aber nicht von der Datenbank. */
    private val SEITE = Antwort(200, "<html>Wartung</html>", "text/html")

    private val stammdaten = mapOf(
        "vorname" to " Max ", "nachname" to "Muster", "geburtsdatum" to "1985-05-03", "geschlecht" to "maennlich",
        "strasse" to "Am Platz 1", "plz" to "69469", "ort" to "Weinheim", "telefon" to "", "mobil" to "0170 1234567",
    )

    private fun onboarding() {
        server.rpc(
            "mein_onboarding",
            """
            {"person_id":"p1","abgeschlossen_am":null,
             "schritte":[{"schluessel":"passwort","pflicht":true,"erledigt":true},
                         {"schluessel":"stammdaten","pflicht":true,"erledigt":true},
                         {"schluessel":"rechtliches","pflicht":true,"erledigt":false},
                         {"schluessel":"spaeter_neu","pflicht":true,"erledigt":false},
                         {"schluessel":"einwilligungen","pflicht":false,"erledigt":false}],
             "mandat_vorschau":{"moeglich":true,"glaeubiger_name":"TC Muckensturm"},
             "mailbenachrichtigung":"alle"}
            """,
        )
        server.rpc("mein_profil", """{"id":"p1","vorname":"Max","nachname":"Muster","geburtsdatum":"2012-05-03"}""")
        server.rpc(
            "meine_zustimmungen",
            """[{"code":"satzung","titel":"Satzung","fassung":3,"offen":true},{"code":"datenschutz","titel":"Datenschutz","offen":false}]""",
        )
        server.rpc(
            "meine_merkmale",
            """
            [{"code":"foto","name":"Fotos","wertart":"ja_nein","einwilligung":true,"gesetzt_am":"2026-01-01","darf_ich":true},
             {"code":"trikot","name":"Trikot","wertart":"liste","einwilligung":false},
             {"code":"mailbenachrichtigung","wertart":"liste","optionen":[{"wert":"alle"},{"wert":"wichtige"},{"wert":"keine"}]}]
            """,
        )
    }

    @Test
    fun laden() = runBlocking {
        onboarding()
        val z = daten.laden()!!
        assertEquals("2012-05-03", z.profil.geburtsdatum)
        assertEquals(listOf("satzung", "datenschutz"), z.dokumente.map { it.code })
        assertFalse(z.dokumente[1].offen)
        assertTrue(z.mandat!!.moeglich)
        // Nur Einwilligungen ja/nein; gesetzt heisst: es gibt ein Datum.
        assertEquals(listOf(Einwilligung("foto", "Fotos", null, gesetzt = true, darfIch = true)), z.merkmale)
        assertEquals(listOf("alle", "wichtige", "keine"), z.mailOptionen.map { it.wert })
        assertEquals("alle", z.mail)
        // Unbekannte Schritte fallen weg; der naechste Pflichtschritt kommt aus der Datenbank.
        assertEquals(4, z.schritte.size)
        assertEquals(OnboardingSchrittKey.RECHTLICHES, z.naechsterPflichtschritt)
        assertTrue(z.erledigt(OnboardingSchrittKey.PASSWORT))
    }

    /** Der Assistent liest nur RPCs, keine Tabelle direkt (app-api.json, tabellen leer). */
    @Test
    fun ladenNurUeberRpcs() = runBlocking {
        onboarding()
        daten.laden()!!
        assertTrue(server.anfragen.none { it.pfad.startsWith("/rest/v1/") && it.rpc == null })
    }

    /** Ohne Person (Thekengeraet) gibt es keinen Assistenten. */
    @Test
    fun ladenOhnePerson() = runBlocking {
        onboarding()
        server.rpc("mein_onboarding", "null")
        assertNull(daten.laden())
        server.rpc("mein_onboarding", "{}")
        assertNull(daten.laden())
        // Eine Seite von davor heisst nicht "keine Person", und leere Stammdaten heisst sie auch nicht.
        for (rpc in listOf("mein_onboarding", "mein_profil")) {
            onboarding()
            server.rpc(rpc, SEITE)
            assertEquals(ALLGEMEIN, meldung { daten.laden() })
        }
    }

    @Test
    fun ladenFehler() = runBlocking {
        onboarding()
        server.rpc("mein_onboarding", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(ALLGEMEIN, meldung { daten.laden() })
        onboarding()
        server.rpc("meine_zustimmungen", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.laden() })
        server.ohneNetz = true
        assertEquals(KEINE_VERBINDUNG, meldung { daten.laden() })
    }

    @Test
    fun stammdaten() = runBlocking {
        server.rpc("onboarding_stammdaten_speichern", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Deine Daten sind gespeichert."), daten.speichereStammdaten(stammdaten))
        // Getrimmt; leer wird null.
        assertEquals(
            """{"p_daten":{"vorname":"Max","nachname":"Muster","geburtsdatum":"1985-05-03","geschlecht":"maennlich",""" +
                """"strasse":"Am Platz 1","plz":"69469","ort":"Weinheim","telefon":null,"mobil":"0170 1234567"}}""",
            server.rpcAnfrage("onboarding_stammdaten_speichern").parameter,
        )
    }

    @Test
    fun stammdatenPrueftVorDemAbsenden() = runBlocking {
        assertEquals(
            Ergebnis.fehler("Bitte ein Datum angeben.", "geburtsdatum"),
            daten.speichereStammdaten(stammdaten + ("geburtsdatum" to "1985")),
        )
        assertEquals(
            Ergebnis.fehler("Bitte ein Geschlecht wählen.", "geschlecht"),
            daten.speichereStammdaten(stammdaten + ("geschlecht" to "male")),
        )
        assertTrue(server.anfragen.isEmpty())

        server.rpc("onboarding_stammdaten_speichern", Antwort.dbFehler("Pflichtangaben fehlen: Geschlecht."))
        assertEquals(Ergebnis.fehler("Pflichtangaben fehlen: Geschlecht."), daten.speichereStammdaten(stammdaten))
    }

    @Test
    fun dokumente() = runBlocking {
        server.rpc("rechtstexte_zustimmen", Antwort.LEER)
        val texte = listOf(Zustimmung("satzung", "Satzung", 2), Zustimmung("datenschutz", "Datenschutz", 1))
        assertEquals(Ergebnis.erfolg("Zustimmung gespeichert."), daten.akzeptiereDokumente(texte))
        // Je Code die Fassung, die auf dem Bildschirm stand, in derselben Reihenfolge.
        assertEquals("""{"p_codes":["satzung","datenschutz"],"p_fassungen":[2,1]}""", server.rpcAnfrage("rechtstexte_zustimmen").parameter)
        // Nichts anzukreuzen: kein Aufruf, kein Satz.
        assertEquals(Ergebnis.erfolg(""), daten.akzeptiereDokumente(emptyList()))
        assertEquals(1, server.anfragen.size)
    }

    /** Gilt inzwischen eine neue Fassung, lehnt die Datenbank ab (23514); der Satz kommt zurueck. */
    @Test
    fun dokumenteMitNeuerFassung() = runBlocking {
        server.rpc("rechtstexte_zustimmen", Antwort.dbFehler("Inzwischen gilt eine neue Fassung. Bitte lies sie und stimme erneut zu.", code = "23514"))
        val r = daten.akzeptiereDokumente(listOf(Zustimmung("satzung", "Satzung", 1)))
        assertEquals(false, r.ok)
        assertTrue(r.meldung.isNotBlank())
    }

    @Test
    fun notfallkontakt() = runBlocking {
        server.rpc("person_aendern", Antwort.LEER)
        assertEquals(Ergebnis.erfolg("Notfallkontakt gespeichert."), daten.speichereNotfallkontakt("Erika", "0170 1", " Mutter "))
        // Ohne Angaben geht der Aufruf hinaus und leert den Kontakt; er ist fuer alle freiwillig.
        assertEquals(Ergebnis.erfolg("Notfallkontakt gespeichert."), daten.speichereNotfallkontakt("", "", ""))
        assertEquals(
            listOf(
                """{"p_aenderung":{"notfall_name":"Erika","notfall_telefon":"0170 1","notfall_beziehung":"Mutter"}}""",
                """{"p_aenderung":{"notfall_name":null,"notfall_telefon":null,"notfall_beziehung":null}}""",
            ),
            server.rpcs("person_aendern").map { it.parameter },
        )
        assertEquals(
            Ergebnis.fehler(Profil.NOTFALL_PAAR_TEXT, "notfall_name"),
            daten.speichereNotfallkontakt(" ", "0170 1", ""),
        )
        assertEquals(2, server.anfragen.size)

        // Einen Fehler der Datenbank gibt die App mit deren Satz weiter.
        server.rpc("person_aendern", Antwort.dbFehler("Diese Person gibt es nicht."))
        assertEquals(Ergebnis.fehler("Diese Person gibt es nicht."), daten.speichereNotfallkontakt("Erika", "0170 1", ""))
    }

    @Test
    fun mandat() = runBlocking {
        server.rpc("mandat_erteilen", "\"$KENNUNG\"")
        assertEquals(
            Ergebnis.erfolg("Das Mandat ist erteilt."),
            daten.erteileMandat("DE89 3704 0044 0532 0130 00", " Erika Muster ", bestaetigt = true),
        )
        assertEquals(
            """{"p_iban":"DE89370400440532013000","p_inhaber":"Erika Muster","p_zustimmung":true}""",
            server.rpcAnfrage("mandat_erteilen").parameter,
        )

        // Ohne ausdrueckliche Bestaetigung oder mit falscher IBAN geht nichts hinaus.
        assertEquals(
            Ergebnis.fehler("Bitte bestätige das Mandat ausdrücklich."),
            daten.erteileMandat("DE89370400440532013000", "", bestaetigt = false),
        )
        assertEquals(
            Ergebnis.fehler("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.", "iban"),
            daten.erteileMandat("DE89370400440532013001", "", bestaetigt = true),
        )
        assertEquals(1, server.anfragen.size)
    }

    @Test
    fun abschliessen() = runBlocking {
        server.rpc("onboarding_abschliessen", "\"2026-12-28T10:00:00.123456+00:00\"")
        assertEquals(Abschluss(Ergebnis.erfolg("Dein Konto ist freigeschaltet.")), daten.schliesseAb())
        server.rpc("onboarding_abschliessen", Antwort.dbFehler("Es fehlen noch Angaben."))
        assertEquals(Abschluss(Ergebnis.fehler("Es fehlen noch Angaben.")), daten.schliesseAb())
        // Bestaetigt ist es nur mit dem Zeitpunkt der Datenbank.
        for (keine in listOf(SEITE, Antwort.LEER)) {
            server.rpc("onboarding_abschliessen", keine)
            assertTrue(keine.text, daten.schliesseAb().ergebnis.let { !it.ok && it.ohneAntwort })
        }
        server.ohneNetz = true
        assertEquals(Abschluss(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true)), daten.schliesseAb())
    }

    @Test
    fun schreibfehlerOhneNetz() = runBlocking {
        server.ohneNetz = true
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.speichereStammdaten(stammdaten))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.akzeptiereDokumente(listOf(Zustimmung("satzung", "Satzung", 1))))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.erteileMandat("DE89370400440532013000", "", true))
        assertEquals(Ergebnis.fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.speichereTennis("", ""))
    }
}
